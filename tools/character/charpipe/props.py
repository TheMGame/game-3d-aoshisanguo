"""手持道具：从模型文件拆分、摆正、减面；没有模型的道具生成简易占位模型。

道具局部坐标（与 rig_humanoid 的 *HandProp 骨骼对齐）：
  原点 = 握持点，+Y = 沿柄指向工具头，+Z = 刃口朝向。
"""
import math

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

from . import mesh_ops


def _orient_matrix(obj, grip_frac, blade_sign):
    V = np.array([v.co[:] for v in obj.data.vertices])
    c = V.mean(axis=0)
    _, _, vt = np.linalg.svd(V - c, full_matrices=False)
    axis = vt[0]
    t = (V - c) @ axis
    L = t.max() - t.min()

    def spread(mask):
        P = V[mask] - c
        perp = P - np.outer(P @ axis, axis)
        return np.linalg.norm(perp, axis=1).max()

    lo = t < t.min() + 0.2 * L
    hi = t > t.max() - 0.2 * L
    if spread(lo) > spread(hi):
        axis, t = -axis, -t
        lo, hi = hi, lo
    # 刃口方向：工具头部相对柄轴线的偏移
    handle_mid = (t > t.min() + 0.3 * L) & (t < t.max() - 0.3 * L)
    Pm = V[handle_mid] - c
    line_c = (Pm - np.outer(Pm @ axis, axis)).mean(axis=0)
    Ph = V[hi] - c
    perp_h = Ph - np.outer(Ph @ axis, axis) - line_c
    off = perp_h.mean(axis=0)
    if np.linalg.norm(off) > 0.02 * L:
        blade = off / np.linalg.norm(off)
    else:
        _, _, vt2 = np.linalg.svd(perp_h, full_matrices=False)
        blade = vt2[0]
    blade = blade - axis * (blade @ axis)
    blade /= np.linalg.norm(blade)
    blade *= blade_sign
    x = np.cross(axis, blade)
    R = Matrix((x.tolist(), axis.tolist(), blade.tolist()))  # 行向量：新坐标轴
    grip = c + line_c + axis * (t.min() + grip_frac * L)
    return R.to_4x4() @ Matrix.Translation(-Vector(grip)), L


def _group_by_x(islands, n):
    """把连通块按 x 方向的投影区间分组：区间相交（或间隙很小）的属于同一件道具。

    AI 生成的模型里一件武器常由几百个碎块组成（枪头、枪杆、缨子各自独立），
    所以不能只取最大的几个连通块。分出的组多于 n 时，丢掉顶点最少的（碎屑）。
    返回按 x 从小到大排列、已合并成单个物体的 n 件道具。
    """
    boxes = []
    for o in islands:
        mn, mx = mesh_ops.world_bbox(o)
        boxes.append((mn.x, mx.x, o))
    boxes.sort(key=lambda b: b[0])
    span = boxes[-1][1] - boxes[0][0]
    gap = span * 0.01
    groups = []
    for lo, hi, o in boxes:
        if groups and lo <= groups[-1]["hi"] + gap:
            groups[-1]["objs"].append(o)
            groups[-1]["hi"] = max(groups[-1]["hi"], hi)
        else:
            groups.append({"lo": lo, "hi": hi, "objs": [o]})
    if len(groups) < n:
        raise RuntimeError(f"只分出 {len(groups)} 件道具，配置里有 {n} 件")
    groups.sort(key=lambda g: -sum(len(o.data.vertices) for o in g["objs"]))
    for g in groups[n:]:
        for o in g["objs"]:
            bpy.data.objects.remove(o, do_unlink=True)
    groups = sorted(groups[:n], key=lambda g: g["lo"])
    parts = []
    for g in groups:
        head = g["objs"][0]
        if len(g["objs"]) > 1:
            mesh_ops.select_only(head)
            for o in g["objs"][1:]:
                o.select_set(True)
            bpy.ops.object.join()
        parts.append(head)
    return parts


def import_props(path, parts_cfg, tex_size, out_dir, name="props"):
    """parts_cfg: 按 x 坐标从小到大排列的道具配置列表。"""
    objs = mesh_ops.import_model(path)
    src = objs[0]
    if len(objs) > 1:
        mesh_ops.select_only(src)
        for o in objs[1:]:
            o.select_set(True)
        bpy.ops.object.join()
    image = mesh_ops.find_base_color_image(src)
    mat = mesh_ops.make_lowpoly_material(name, image, tex_size, out_dir, roughness=0.8)
    parts = _group_by_x(mesh_ops.split_loose_parts(src), len(parts_cfg))
    # 只要其中几件时（例如从旧文件补一件），用 skip 占位，处理完删掉
    for obj, cfg in zip(parts, parts_cfg):
        if cfg.get("skip"):
            bpy.data.objects.remove(obj, do_unlink=True)
    pairs = [(o, c) for o, c in zip(parts, parts_cfg) if not c.get("skip")]
    parts = [o for o, _ in pairs]
    parts_cfg = [c for _, c in pairs]
    result = {}
    for obj, cfg in zip(parts, parts_cfg):
        obj.name = obj.data.name = cfg["name"]
        mesh_ops.apply_transform(obj)
        orient = cfg.get("orient", "tool")
        if orient == "keep":
            # 保持原朝向，原点放到底部中心，按 size_m（最大边长）缩放
            mn, mx = mesh_ops.world_bbox(obj)
            s = cfg["size_m"] / max(mx - mn) if cfg.get("size_m") else 1.0
            c = (mn + mx) / 2
            obj.data.transform(Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-c.x, -c.y, -mn.z))))
        else:
            m, L = _orient_matrix(obj, cfg.get("grip", 0.15), cfg.get("blade_sign", 1))
            obj.data.transform(Matrix.Scale(cfg["length_m"] / L, 4) @ m)
            if cfg.get("rotate_deg"):
                obj.data.transform(Matrix.Rotation(math.radians(cfg["rotate_deg"]), 4, "Y"))
            if orient == "upright":
                # 柄朝 +Z、刃口朝前（-Y），方便在 Blender 里手动挂到手骨上
                obj.data.transform(Matrix.Rotation(math.radians(90), 4, "X"))
        obj.matrix_world = Matrix()
        mesh_ops.cleanup(obj, 1e-5)
        if cfg.get("method") == "remesh_bake":
            obj.data.materials.clear()
            obj.data.materials.append(mat)
            low = remesh_bake(obj, cfg, out_dir)
            bpy.data.objects.remove(obj, do_unlink=True)
            low.name = low.data.name = cfg["name"]
            result[cfg["name"]] = low
            continue
        mesh_ops.reset_normals(obj)
        low = decimate_or_rebake(obj, cfg.get("target_tris", 300), out_dir, cfg["name"], bake_size=tex_size)
        if not low.get("baked"):
            mesh_ops.assign_material(obj, mat)
        result[cfg["name"]] = low
    return result


def surface_deviation(high, low, samples=4000):
    """原模型顶点到低模表面距离的 95 分位，除以模型最大边长。用来发现减面把形状减坏的情况。"""
    from mathutils.bvhtree import BVHTree

    bvh = BVHTree.FromObject(low, bpy.context.evaluated_depsgraph_get())
    verts = high.data.vertices
    step = max(1, len(verts) // samples)
    d = sorted((bvh.find_nearest(high.matrix_world @ verts[i].co)[3] or 0.0)
               for i in range(0, len(verts), step))
    mn, mx = mesh_ops.world_bbox(high)
    return d[int(len(d) * 0.95)] / max(mx - mn)


def reduce_mesh(obj, target_tris, name, voxel_frac=0.004, decimate_fn=None, allow_rebake=True, max_dev=0.01,
                remesh_src=None, remesh_keep=None):
    """减面，不处理贴图。先直接塌陷减面；减不到目标（超过 15%），或形状偏差超过 max_dev（占最大边长）时，
    改用体素重建外壳再减面。allow_rebake=False 时只做直接减面（建筑：薄墙、薄片重建后会破）。

    返回 (low, high, voxel)：high 是减面前的副本（烘焙用，调用方负责删除）；
    voxel 为 None 表示直接减面成功、low 就是 obj 且保留原 UV，否则 low 是没有 UV 的新物体，obj 已删除。
    remesh_src / remesh_keep 见 remesh。
    """
    high = obj.copy()
    high.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(high)
    if decimate_fn:
        decimate_fn(obj)
    else:
        mesh_ops.decimate(obj, target_tris)
    got = mesh_ops.tri_count(obj)
    dev = surface_deviation(high, obj)
    print(f"DECIMATE {name}: {got} 面（目标 {target_tris}），形状偏差 {dev * 100:.2f}%")
    if not allow_rebake or (got <= target_tris * 1.15 and dev <= max_dev):
        return obj, high, None
    mn, mx = mesh_ops.world_bbox(high)
    voxel = max(mx - mn) * voxel_frac
    print(f"REBAKE {name}: 改用体素重建，体素 {voxel:.4f}")
    low = remesh(high, voxel, target_tris, decimate_fn, remesh_src, remesh_keep)
    got2 = mesh_ops.tri_count(low)
    dev2 = surface_deviation(high, low)
    print(f"REBAKE {name}: {got2} 面，形状偏差 {dev2 * 100:.2f}%")
    # 重建也不一定更好（面数超了，或偏差更大），这时留直接减面的结果
    if got <= target_tris * 1.15 and (got2 > target_tris * 1.15 or dev2 >= dev):
        print(f"REBAKE {name}: 不如直接减面，保留直接减面结果")
        bpy.data.objects.remove(low, do_unlink=True)
        return obj, high, None
    bpy.data.objects.remove(obj, do_unlink=True)
    low.name = low.data.name = name
    return low, high, voxel


def decimate_or_rebake(obj, target_tris, out_dir, name, bake_size=512, voxel_frac=0.004, decimate_fn=None,
                       allow_rebake=True, max_dev=0.01, bake=False, uv_boost=None):
    """reduce_mesh 之后处理贴图：走了体素重建，或 bake=True 时，重新展 UV、从原模型烘焙固有色
    （减面会把原 UV 拉歪，画在贴图上的细节会被扯掉，烘焙是按表面投影，不受影响）。
    uv_boost 见 unwrap。

    返回低模物体。没烘焙时就是 obj 本身，材质由调用方处理（low.get("baked") 为假）。
    """
    low, high, voxel = reduce_mesh(obj, target_tris, name, voxel_frac, decimate_fn, allow_rebake, max_dev)
    if voxel or bake:
        unwrap(low, uv_boost)
        if voxel:
            bake_basecolor(high, low, name, out_dir, bake_size, extrusion=voxel * 2, max_ray=voxel * 6)
        else:
            bake_basecolor(high, low, name, out_dir, bake_size,
                           regions=[(np.ones(len(low.data.polygons), bool), "self")])
    bpy.data.objects.remove(high, do_unlink=True)
    return low


def _uv_islands(bm, uv):
    """按 UV 连通（共享边且两侧 UV 相同）把面分组，返回每个面的岛编号。"""
    parent = list(range(len(bm.faces)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for e in bm.edges:
        if len(e.link_loops) != 2:
            continue
        l1, l2 = e.link_loops
        # 两个面在这条边上方向相反：l1 的起点对应 l2 的下一个点
        if (l1[uv].uv - l2.link_loop_next[uv].uv).length < 1e-6 and \
                (l1.link_loop_next[uv].uv - l2[uv].uv).length < 1e-6:
            a, b = find(l1.face.index), find(l2.face.index)
            if a != b:
                parent[a] = b
    return [find(i) for i in range(len(bm.faces))]


def unwrap(low, uv_boost=None):
    """智能展 UV 并紧凑排布。uv_boost=(mask_fn, k)：大多数面满足 mask_fn 的岛先放大 k 倍再排布，
    这些区域在贴图上分到 k² 倍的像素。"""
    # 原 UV 留作 orig_uv（自烘焙时从原贴图取色用），新 UV 叫 bake_uv
    uvs = low.data.uv_layers
    while len(uvs) > 1:
        uvs.remove(uvs[-1])
    if len(uvs):
        uvs[0].name = "orig_uv"
        uvs.active_index = 0
        uvs[0].active_render = True
    uvs.active = uvs.new(name="bake_uv")
    mesh_ops.select_only(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003)
    if uv_boost:
        mask_fn, k = uv_boost
        bm = bmesh.from_edit_mesh(low.data)
        bm.faces.ensure_lookup_table()
        uv = bm.loops.layers.uv.active
        isl = _uv_islands(bm, uv)
        centers = np.array([f.calc_center_median() for f in bm.faces])
        hit = mask_fn(centers)
        votes = {}
        for i, h in zip(isl, hit):
            v = votes.setdefault(i, [0, 0])
            v[0] += int(h)
            v[1] += 1
        boost = {i for i, (a, n) in votes.items() if a * 2 > n}
        loops = {}
        for f, i in zip(bm.faces, isl):
            if i in boost:
                loops.setdefault(i, []).extend(f.loops)
        for ls in loops.values():
            c = sum((l[uv].uv for l in ls), Vector((0, 0))) / len(ls)
            for l in ls:
                l[uv].uv = c + (l[uv].uv - c) * k
        bmesh.update_edit_mesh(low.data)
    bpy.ops.uv.pack_islands(rotate=True, margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_basecolor(high, low, name, out_dir, size, extrusion=0.0, max_ray=0.0, regions=None):
    """把固有色烘焙到 low 的 bake_uv 上（unwrap 生成），生成单贴图材质并赋给 low。

    regions：[(面掩码, extrusion, max_ray), ...] 或 [(面掩码, "self"), ...]，分几次烘焙到同一张图。
      数值：从 high 投射取色。体素重建的部位只能这样，和原表面有偏差，要投得远一些。
      "self"：直接减面的部位还带着原 UV（orig_uv），用自己的原贴图换到新 UV 上，不投射，
              不会打到头盔护颊、也不会因为离原表面太远取不到色。
    不给 regions 时整体从 high 投射（extrusion、max_ray）。
    """
    import os

    # 烘焙固有色时金属度会让颜色变黑（Cycles 的漫反射颜色 = 固有色 × (1 - 金属度)），先清零
    srcs = {s.material for o in (high, low) for s in o.material_slots if s.material}
    for m in srcs:
        if m.use_nodes:
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    for link in list(n.inputs["Metallic"].links):
                        m.node_tree.links.remove(link)
                    n.inputs["Metallic"].default_value = 0.0

    # 先按两倍分辨率烘焙，存盘前缩小，边缘更干净
    img = bpy.data.images.new(f"{name}_basecolor", size * 2, size * 2)
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    bsdf.inputs["Metallic"].default_value = 0.0
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.nodes.active = tex

    if not regions:
        regions = [(np.ones(len(low.data.polygons), bool), extrusion, max_ray)]
    sc = bpy.context.scene
    prev_engine = sc.render.engine
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 4
    for i, (mask, *ray) in enumerate(regions):
        if not np.any(mask):
            continue
        part = low.copy()
        part.data = low.data.copy()
        bpy.context.scene.collection.objects.link(part)
        bm = bmesh.new()
        bm.from_mesh(part.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f, m in zip(bm.faces, mask) if not m], context="FACES")
        bm.to_mesh(part.data)
        bm.free()
        uvs = part.data.uv_layers
        uvs.active = uvs["bake_uv"]
        # 后几次只补自己的区域，外扩边距要小于 UV 岛间距，不然会盖掉前面烘好的像素
        sc.render.bake.margin = 8 if i == 0 else 2
        sc.render.bake.use_clear = i == 0
        bpy.ops.object.select_all(action="DESELECT")
        part.select_set(True)
        bpy.context.view_layer.objects.active = part
        added = []
        if ray[0] == "self":
            uvs["orig_uv"].active_render = True
            sc.render.bake.use_selected_to_active = False
            for slot in part.material_slots:
                m = slot.material
                if m and m.use_nodes and m not in [a[0] for a in added]:
                    t = m.node_tree.nodes.new("ShaderNodeTexImage")
                    t.image = img
                    m.node_tree.nodes.active = t
                    added.append((m, t))
        else:
            mesh_ops.assign_material(part, mat)
            sc.render.bake.use_selected_to_active = True
            sc.render.bake.cage_extrusion, sc.render.bake.max_ray_distance = ray
            high.select_set(True)
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
        for m, t in added:
            m.node_tree.nodes.remove(t)
        bpy.data.objects.remove(part, do_unlink=True)
    sc.render.bake.use_clear = True
    sc.render.engine = prev_engine

    mesh_ops.assign_material(low, mat)
    uvs = low.data.uv_layers
    if "orig_uv" in uvs:
        uvs.remove(uvs["orig_uv"])
    uvs["bake_uv"].active_render = True
    uvs.active = uvs["bake_uv"]
    img.scale(size, size)
    os.makedirs(out_dir, exist_ok=True)
    img.filepath_raw = os.path.join(out_dir, f"{name}_basecolor.png")
    img.file_format = "PNG"
    img.save()
    img.pack()
    low["baked"] = True


def remesh(high, voxel, target_tris, decimate_fn=None, src=None, keep_fn=None):
    """体素重建外壳再减面，返回没有 UV 的新物体。用于编织的斗笠、背篓，
    以及 AI 生成模型里布满小孔洞（拓扑亏格很高）、塌陷减面减不下去的情况。

    src / keep_fn：从 src（默认 high）重建，再只保留 keep_fn(面中心) 为 True 的面。
    只要模型的一部分时用：体素重建靠封闭体积判断内外，直接重建切开的网格（例如切掉头部，
    脖子留下大开口）会退化成贴着表面的双层薄壳。
    """
    src = src or high
    low = src.copy()
    low.data = src.data.copy()
    bpy.context.scene.collection.objects.link(low)
    mesh_ops.select_only(low)
    rm = low.modifiers.new("remesh", "REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = voxel
    rm.use_smooth_shade = True
    bpy.ops.object.modifier_apply(modifier=rm.name)
    if keep_fn:
        drop = mesh_ops.split_off(low, lambda c: ~keep_fn(c))
        if drop:
            bpy.data.objects.remove(drop, do_unlink=True)
    if decimate_fn:
        decimate_fn(low)
    else:
        mesh_ops.decimate(low, target_tris)
    mesh_ops.reset_normals(low)
    return low


def remesh_bake(high, cfg, out_dir):
    """配置了 method: remesh_bake 的配件：体素重建 → 减面 → 展 UV → 从原高模烘焙固有色。返回新的低模物体。
    cfg: name、voxel_m（体素尺寸，默认 0.008）、target_tris、bake_size（贴图边长，默认 512）。
    """
    voxel = cfg.get("voxel_m", 0.008)
    low = remesh(high, voxel, cfg.get("target_tris", 500))
    unwrap(low)
    bake_basecolor(high, low, cfg["name"], out_dir, cfg.get("bake_size", 512), extrusion=voxel * 2, max_ray=voxel * 6)
    return low


# ---- 占位道具 ----

_PLACEHOLDER_COLORS = {
    "wood": (0.42, 0.27, 0.13, 1),
    "iron": (0.32, 0.33, 0.35, 1),
    "cloth": (0.62, 0.52, 0.36, 1),
}


def _flat_mat(key):
    name = "placeholder_" + key
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = _PLACEHOLDER_COLORS[key]
    bsdf.inputs["Roughness"].default_value = 0.85
    bsdf.inputs["Metallic"].default_value = 0.4 if key == "iron" else 0.0
    return m


def _box(bm, center, size, mat_index):
    geom = bmesh.ops.create_cube(bm, size=1.0)
    verts = geom["verts"]
    bmesh.ops.scale(bm, vec=Vector(size), verts=verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_index


def _handle(bm, y0, y1, r, mat_index):
    geom = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=r, radius2=r, depth=y1 - y0)
    verts = geom["verts"]
    bmesh.ops.rotate(bm, verts=verts, cent=Vector(), matrix=Matrix.Rotation(math.radians(-90), 3, "X"))
    bmesh.ops.translate(bm, vec=Vector((0, (y0 + y1) / 2, 0)), verts=verts)
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_index


def make_placeholder(kind, name):
    bm = bmesh.new()
    mats = ["wood", "iron"]
    if kind == "hammer":
        _handle(bm, -0.04, 0.3, 0.012, 0)
        _box(bm, (0, 0.3, 0), (0.05, 0.05, 0.12), 1)
    elif kind == "axe":
        _handle(bm, -0.08, 0.72, 0.014, 0)
        _box(bm, (0, 0.66, 0.05), (0.015, 0.1, 0.12), 1)
    elif kind == "pickaxe":
        _handle(bm, -0.08, 0.78, 0.014, 0)
        _box(bm, (0, 0.76, 0.0), (0.03, 0.035, 0.42), 1)
        for v in bm.verts:
            if v.co.y > 0.73 and abs(v.co.z) > 0.15:
                v.co.y -= 0.03
    elif kind == "sack":
        mats = ["cloth"]
        bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=1.0)
        bmesh.ops.scale(bm, vec=Vector((0.22, 0.13, 0.13)), verts=bm.verts)
    else:
        raise ValueError(f"未知占位道具类型: {kind}")
    bmesh.ops.triangulate(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for k in mats:
        me.materials.append(_flat_mat(k))
    for p in me.polygons:
        p.use_smooth = False
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def attach(obj, arm, bone_name, offset=None):
    """把道具挂到骨骼上：道具原点对齐骨骼头，坐标轴对齐骨骼（静止姿势下）。"""
    obj.parent = arm
    obj.parent_type = "BONE"
    obj.parent_bone = bone_name
    bpy.context.view_layer.update()
    bone = arm.data.bones[bone_name]
    m = arm.matrix_world @ bone.matrix_local
    if offset is not None:
        m = m @ Matrix.Translation(Vector(offset))
    obj.matrix_world = m
