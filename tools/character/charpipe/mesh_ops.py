"""网格导入、归一化、清理、减面、贴图压缩。

约定：Blender 世界坐标 Z 向上，角色面朝 -Y，角色左手在 +X。
"""
import os

import bmesh
import bpy
from mathutils import Matrix, Vector


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_model(path):
    """导入 fbx / glb / gltf，只留网格，变换应用到顶点上。"""
    before = set(bpy.data.objects)
    ext = os.path.splitext(path)[1].lower()
    if ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        raise ValueError(f"不支持的模型格式: {path}")
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == "MESH"]
    # glb 的网格常挂在带旋转的空物体下面：先解除父子关系并保留世界变换，再删空物体
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    for o in new:
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    for o in meshes:
        apply_transform(o)
        o.rotation_mode = "XYZ"  # glb 导入默认是四元数，统一成欧拉角
    return meshes


import_fbx = import_model  # 旧名字


def select_only(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply_transform(obj):
    select_only(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def world_bbox(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    return mn, mx


def normalize_height(obj, height_m):
    """缩放到指定身高，脚底落在 z=0，水平居中。"""
    mn, mx = world_bbox(obj)
    s = height_m / (mx.z - mn.z)
    c = (mn + mx) / 2
    m = Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-c.x, -c.y, -mn.z)))
    obj.data.transform(m)
    obj.data.update()


def cleanup(obj, merge_dist):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_dist)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=merge_dist * 0.1)
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def tri_count(obj):
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def reset_normals(obj):
    """清掉导入的自定义法线并改为平滑着色。

    自定义法线在减面后不会重新计算，会让低模出现大片硬棱角。
    """
    select_only(obj)
    if obj.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    for p in obj.data.polygons:
        p.use_smooth = True
    for e in obj.data.edges:
        e.use_edge_sharp = False
    obj.data.update()


def _region_tris(obj, group_name):
    """顶点全部在组内（权重 > 0.5）的三角面数。"""
    gi = obj.vertex_groups[group_name].index
    inside = set()
    for v in obj.data.vertices:
        for g in v.groups:
            if g.group == gi and g.weight > 0.5:
                inside.add(v.index)
    obj.data.calc_loop_triangles()
    return sum(1 for t in obj.data.loop_triangles if all(i in inside for i in t.vertices))


def _decimate_region(obj, group_name, invert, region_target):
    """只减组内（invert=True 时为组外）的面，使该区域约为 region_target 面。"""
    for _ in range(4):
        total = tri_count(obj)
        region = _region_tris(obj, group_name)
        if invert:
            region = total - region
        if region <= region_target * 1.03:
            return
        select_only(obj)
        mod = obj.modifiers.new("decimate", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = (total - region + region_target) / total
        mod.use_collapse_triangulate = True
        mod.vertex_group = group_name
        mod.invert_vertex_group = invert
        mod.vertex_group_factor = 10.0
        bpy.ops.object.modifier_apply(modifier=mod.name)


def decimate(obj, target_tris, protect_group=None, protect_share=0.3):
    """塌陷减面到 target_tris。

    protect_group：顶点组名（权重 1 = 脸、手等细节区域）。该区域固定分到
    protect_share 比例的面数预算，其余部位分剩下的，避免细节被平均削掉。
    """
    cur = tri_count(obj)
    if cur <= target_tris:
        return cur
    if protect_group:
        _decimate_region(obj, protect_group, False, target_tris * protect_share)
        _decimate_region(obj, protect_group, True, target_tris * (1 - protect_share))
    for _ in range(4):
        cur = tri_count(obj)
        if cur <= target_tris * 1.03:
            break
        select_only(obj)
        mod = obj.modifiers.new("decimate", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = target_tris / cur
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    tri = obj.modifiers.new("tri", "TRIANGULATE")
    select_only(obj)
    bpy.ops.object.modifier_apply(modifier=tri.name)
    return tri_count(obj)


def split_off(obj, face_mask_fn):
    """把 face_mask_fn(面中心 Nx3) 为 True 的面分离成新物体并返回；没有这样的面时返回 None。"""
    import bmesh
    import numpy as np

    select_only(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    bm = bmesh.from_edit_mesh(obj.data)
    centers = np.array([f.calc_center_median() for f in bm.faces])
    mask = face_mask_fn(centers)
    for f, m in zip(bm.faces, mask):
        f.select_set(bool(m))
    bmesh.update_edit_mesh(obj.data)
    before = set(bpy.data.objects)
    if mask.any():
        bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    new = [o for o in bpy.data.objects if o not in before]
    return new[0] if new else None


def join(objs):
    """合并成一个物体（objs[0]），返回它。"""
    select_only(objs[0])
    for o in objs[1:]:
        o.select_set(True)
    if len(objs) > 1:
        bpy.ops.object.join()
    return objs[0]


def split_loose_parts(obj):
    select_only(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")
    return [o for o in bpy.context.selected_objects if o.type == "MESH"]


def find_base_color_image(obj):
    for slot in obj.material_slots:
        m = slot.material
        if not m or not m.use_nodes:
            continue
        for n in m.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                link = n.inputs["Base Color"].links
                if link and link[0].from_node.type == "TEX_IMAGE":
                    return link[0].from_node.image
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image:
                return n.image
    return None


def make_lowpoly_material(name, src_image, size, out_dir, roughness=0.9):
    """把固有色贴图缩到 size，生成只用一张贴图的简化材质。

    RTS 镜头距离下法线、粗糙度、金属度贴图看不出差别，普通单位不保留。
    """
    os.makedirs(out_dir, exist_ok=True)
    tmp = src_image.copy()
    if tmp.size[0] != size or tmp.size[1] != size:
        tmp.scale(size, size)
    path = os.path.join(out_dir, f"{name}_basecolor.png")
    tmp.filepath_raw = path
    tmp.file_format = "PNG"
    tmp.save()
    bpy.data.images.remove(tmp)
    # 复制出来的图片还带着原图的打包数据，从缩小后的文件重新加载
    img = bpy.data.images.load(path)
    img.name = f"{name}_basecolor"
    img.pack()

    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def assign_material(obj, mat):
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    # 合并过的网格材质编号可能大于 0，不清零的话导出 glb 时这些面会丢
    obj.data.polygons.foreach_set("material_index", [0] * len(obj.data.polygons))
    obj.data.update()
