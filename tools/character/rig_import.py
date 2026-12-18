"""导入外部绑定好骨骼的角色（在 Blender 里运行），接上通用动作库，导出给 Godot。

适用于用 UniRig 等工具或手工绑好骨骼和蒙皮的 glb / fbx：
  导入 → 骨骼改名为 Godot 人形骨骼名 → 整理骨骼朝向 → 站姿改为双臂下垂、两腿收拢
  → 加道具挂点 → 摆放配件 → 生成动作 → 导出

产出（config 的 output 目录）：
  <model_file>         身体 + 骨架 + 全部动作（不含配件）
  <名称>.json          动作列表、每个动作显示哪些配件、配件挂在哪根骨骼上及相对位置
配件仍是各自独立的 glb（prepare_model.py 的产出），Godot 端按 json 挂到骨骼上。
检查图在 temp/character/<名称>/。

用法：tools/character/rig_import.sh <角色名> [--no-preview]（读 configs/<角色名>/rig.json）
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

from charpipe import anim_lib, anims_humanoid, ik_grip, mesh_ops, preview, rig_humanoid  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))

# Blender（Z 向上）→ glTF / Godot（Y 向上）
TO_YUP = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))

# 每根骨骼的尾部指向哪根子骨骼的头部；没有列出的末端骨骼沿上一节方向延长
TAIL_TO = {
    "Hips": "Spine", "Spine": "Chest", "Chest": "UpperChest", "UpperChest": "Neck", "Neck": "Head",
}
for _s in ("Left", "Right"):
    TAIL_TO.update({
        _s + "Shoulder": _s + "UpperArm", _s + "UpperArm": _s + "LowerArm", _s + "LowerArm": _s + "Hand",
        _s + "UpperLeg": _s + "LowerLeg", _s + "LowerLeg": _s + "Foot", _s + "Foot": _s + "Toes",
    })
    for _f, _segs in (("Thumb", ("Metacarpal", "Proximal", "Distal")),
                      ("Index", ("Proximal", "Intermediate", "Distal")),
                      ("Middle", ("Proximal", "Intermediate", "Distal")),
                      ("Ring", ("Proximal", "Intermediate", "Distal")),
                      ("Little", ("Proximal", "Intermediate", "Distal"))):
        TAIL_TO[_s + _f + _segs[0]] = _s + _f + _segs[1]
        TAIL_TO[_s + _f + _segs[1]] = _s + _f + _segs[2]


def _repo_path(p):
    full = os.path.normpath(os.path.join(REPO, p))
    if not full.startswith(REPO + os.sep):
        raise ValueError(f"路径必须在仓库内: {p}")
    return full


def import_rigged(path):
    """导入后只留骨架和一个蒙皮网格（去掉 glTF 导入时生成的骨骼显示用球体和空物体）。"""
    if path.lower().endswith(".fbx"):
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        bpy.ops.import_scene.gltf(filepath=path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    meshes = [o for o in bpy.data.objects
              if o.type == "MESH" and any(m.type == "ARMATURE" for m in o.modifiers)]
    if len(meshes) != 1:
        raise RuntimeError(f"需要正好一个蒙皮网格，实际 {len(meshes)} 个")
    mesh = meshes[0]
    for o in list(bpy.data.objects):
        if o not in (arm, mesh):
            if o.type == "EMPTY":
                for c in o.children:
                    mw = c.matrix_world.copy()
                    c.parent = None
                    c.matrix_world = mw
            bpy.data.objects.remove(o, do_unlink=True)
    for pb in arm.pose.bones:
        pb.custom_shape = None
    if any(abs(a - b) > 1e-5 for r1, r2 in zip(arm.matrix_world, Matrix()) for a, b in zip(r1, r2)):
        raise RuntimeError("骨架物体带有变换，请在 Blender 里先应用变换再导出")
    return arm, mesh


def rename_bones(arm, mesh, bone_map):
    missing = [k for k in bone_map if k not in arm.data.bones]
    if missing:
        raise RuntimeError(f"骨骼不存在: {missing}")
    for old, new in bone_map.items():
        arm.data.bones[old].name = new
    # 改骨骼名时 Blender 会同步改顶点组名，这里核对一下
    names = {b.name for b in arm.data.bones}
    stale = [g.name for g in mesh.vertex_groups if g.name not in names]
    if stale:
        raise RuntimeError(f"顶点组没有对应的骨骼: {stale}")


def rebuild_bone_axes(arm, H):
    """glTF 导入的骨骼全部朝上，尾部改为指向子骨骼，并统一 roll。

    只改静止姿势下的骨骼朝向，网格处于静止姿势，不受影响。
    """
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    fwd = Vector((0, -1, 0))
    order = sorted(eb, key=lambda b: len(b.parent_recursive))
    for b in order:
        child = TAIL_TO.get(b.name)
        if b.name == "Head":
            b.tail = b.head + Vector((0, 0, max(H - b.head.z, 0.05 * H)))
        elif b.name.endswith("Hand"):
            mid = eb[b.name.replace("Hand", "MiddleProximal")]
            b.tail = b.head + (mid.head - b.head).normalized() * 0.065 * H
        elif b.name.endswith("Toes"):
            b.tail = b.head + Vector((0, -0.045 * H, 0))
        elif child and child in eb:
            if (eb[child].head - b.head).length > 1e-4:
                b.tail = eb[child].head
        elif b.parent is not None:
            d = (b.head - b.parent.head)
            seg = d.length if d.length > 1e-4 else 0.01 * H
            b.tail = b.head + d.normalized() * seg * 0.8
        b.use_connect = False
    for b in eb:
        b.align_roll(fwd if abs(b.vector.normalized().dot(fwd)) < 0.9 else Vector((0, 0, 1)))
    bpy.ops.object.mode_set(mode="OBJECT")


def fit_grip_points(arm):
    """把 *HandProp 挂点移到握拳时拳心的位置（四指根部和指尖的中点），工具柄才会落在手心里。"""
    fist = {}
    for side in ("Left", "Right"):
        fist.update(anims_humanoid.fist(side))
    pbs = sorted((arm.pose.bones[n] for n in fist if n in arm.pose.bones),
                 key=lambda pb: len(pb.parent_recursive))
    for pb in pbs:
        q = anim_lib._arm_quat(fist[pb.name])
        rig_humanoid.set_armature_space_rotation(pb, q)
    bpy.context.view_layer.update()
    centers = {}
    for side in ("Left", "Right"):
        pts = []
        for f in anims_humanoid.FINGERS:
            pts.append(arm.pose.bones[side + f + "Proximal"].head)
            pts.append(arm.pose.bones[side + f + "Distal"].tail)
        centers[side] = sum(pts, Vector()) / len(pts)  # 手骨未动，姿势坐标即静止坐标
    anim_lib.clear_pose(arm)
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    for side, c in centers.items():
        b = arm.data.edit_bones[side + "HandProp"]
        d = b.tail - b.head
        b.head = c
        b.tail = c + d
        b.align_roll(Vector((0, 0, 1)))
    bpy.ops.object.mode_set(mode="OBJECT")


def _smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def reweight_shoulders(mesh, arm, regions, H):
    """重算肩膀一圈的权重：躯干 → 锁骨 → 上臂，沿锁骨到肩关节的方向平滑过渡。

    外部绑定工具（UniRig）常把肩膀顶部和后背整块给躯干、锁骨几乎没有权重，
    手臂一举高肩膀就被扯烂。regions: {"LeftUpperArm": [内半径, 外半径]}（占身高比例），
    内半径以内完全用新权重，到外半径线性过渡回原权重。返回改动的顶点数。
    """
    changed = 0
    for ua_name, (r0, r1) in regions.items():
        ua = arm.data.bones[ua_name]
        sh = ua.parent                      # 锁骨
        torso = sh.parent.name              # UpperChest / Chest
        s0 = arm.matrix_world @ sh.head_local
        s1 = arm.matrix_world @ ua.head_local
        axis = s1 - s0
        L2 = axis.dot(axis)
        for v in mesh.data.vertices:
            p = mesh.matrix_world @ v.co
            d = (p - s1).length
            m = 1.0 if d <= r0 * H else max(0.0, 1.0 - (d - r0 * H) / ((r1 - r0) * H))
            if m <= 0.0:
                continue
            t = (p - s0).dot(axis) / L2
            w_ua = _smoothstep(0.55, 1.35, t)
            w_sh = _smoothstep(-0.1, 0.6, t) * (1 - w_ua)
            new = {ua.name: w_ua, sh.name: w_sh, torso: 1 - w_ua - w_sh}
            orig = {mesh.vertex_groups[g.group].name: g.weight for g in v.groups}
            mixed = {n: (1 - m) * orig.get(n, 0.0) + m * new.get(n, 0.0) for n in set(orig) | set(new)}
            top = sorted(mixed.items(), key=lambda kv: -kv[1])[:4]
            tot = sum(w for _, w in top) or 1.0
            for n in orig:
                mesh.vertex_groups[n].remove([v.index])
            for n, w in top:
                if w > 1e-4:
                    if n not in mesh.vertex_groups:
                        mesh.vertex_groups.new(name=n)
                    mesh.vertex_groups[n].add([v.index], w / tot, "REPLACE")
            changed += 1
    return changed


def _verts(obj):
    return np.array([obj.matrix_world @ v.co for v in obj.data.vertices])


def _group_verts(mesh, names, min_w=0.5):
    idx = {mesh.vertex_groups[n].index for n in names if n in mesh.vertex_groups}
    out = []
    for v in mesh.data.vertices:
        if any(g.group in idx and g.weight >= min_w for g in v.groups):
            out.append(mesh.matrix_world @ v.co)
    return np.array(out)


def place_on_head(hat, mesh, arm, H):
    """斗笠：水平居中于头顶，向下放到内壁刚好碰到头为止。"""
    head = _group_verts(mesh, ["Head"])
    hv = _verts(hat)  # 原点在底部中心
    cx, cy = head[:, 0].mean(), head[:, 1].mean()
    cell = 0.01 * H
    under = {}
    for x, y, z in hv:
        k = (round((x + cx) / cell), round((y + cy) / cell))
        under[k] = min(under.get(k, 1e9), z)
    lift = -1e9
    for x, y, z in head:
        k = (round(x / cell), round(y / cell))
        if k in under:
            lift = max(lift, z - under[k])
    lift = lift if lift > -1e8 else head[:, 2].max() - 0.05 * H
    return Matrix.Translation((cx, cy, lift + 0.004 * H))


def place_on_back(basket, mesh, H):
    """背篓：篓身贴住后背（背带不算），上沿在肩膀下方一点。"""
    V = _verts(mesh)
    torso = V[(np.abs(V[:, 0]) < 0.07 * H) & (V[:, 2] > 0.55 * H) & (V[:, 2] < 0.8 * H)]
    back_y = torso[:, 1].max()
    B = _verts(basket)
    z0, z1 = B[:, 2].min(), B[:, 2].max()
    # 篓身取中下部，避开上面的背带
    body = B[(B[:, 2] > z0 + 0.15 * (z1 - z0)) & (B[:, 2] < z0 + 0.55 * (z1 - z0))]
    top_z = 0.8 * H
    return Matrix.Translation((0, back_y - body[:, 1].min() + 0.005 * H, top_z - (z1 - z0)))


def load_prop(path, name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    obj = next(o for o in new if o.type == "MESH")
    for o in new:
        if o is not obj:
            bpy.data.objects.remove(o, do_unlink=True)
    obj.name = name
    obj.parent = None
    obj.matrix_world = Matrix()
    return obj


def place_props(cfg, arm, mesh, H):
    """按静止姿势摆放配件，返回 {配件: (物体, 骨骼, 世界矩阵)}。"""
    out = {}
    for pname, pc in cfg.get("props", {}).items():
        obj = load_prop(_repo_path(pc["file"]), pname)
        bone = arm.data.bones[pc["bone"]]
        place = pc.get("place")
        if place == "in_hand":
            # 配件文件里柄朝 +Z、刃口朝前；挂点骨骼 +Y 沿柄、+Z 为刃口
            m = arm.matrix_world @ bone.matrix_local @ Matrix.Rotation(math.radians(-90), 4, "X")
        elif place == "on_head":
            m = place_on_head(obj, mesh, arm, H)
        elif place == "on_back":
            m = place_on_back(obj, mesh, H)
        else:
            m = Matrix(pc["matrix"]) if "matrix" in pc else Matrix()
        obj.matrix_world = m
        # 预览用：挂到骨骼上随动作移动
        obj.parent = arm
        obj.parent_type = "BONE"
        obj.parent_bone = bone.name
        bpy.context.view_layer.update()
        obj.matrix_world = m
        out[pname] = (obj, bone.name, m.copy())
    return out


def _xform_json(m):
    """Blender 世界矩阵 → Godot 模型空间的 Transform3D（basis 三列 + origin）。"""
    g = TO_YUP @ m @ TO_YUP.inverted()
    cols = [[round(g[r][c], 6) for r in range(3)] for c in range(3)]
    return {"basis": cols, "origin": [round(g[r][3], 6) for r in range(3)]}


def main(cfg_path, with_preview=True):
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    name = cfg["name"]
    out_dir = _repo_path(cfg["output"])
    work_dir = os.path.join(REPO, "temp", "character", name)
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(work_dir, exist_ok=True)
    H = cfg["height_m"]

    mesh_ops.reset_scene()
    bpy.context.scene.render.fps = anims_humanoid.FPS
    bpy.context.scene.render.fps_base = 1.0
    arm, mesh = import_rigged(_repo_path(cfg["source"]))
    arm.name = arm.data.name = f"{name}_rig"
    mesh.name = name
    rename_bones(arm, mesh, cfg["bone_map"])
    rebuild_bone_axes(arm, H)

    rcfg = cfg.get("rig", {})
    if rcfg.get("reweight"):
        print("REWEIGHT verts:", reweight_shoulders(mesh, arm, rcfg["reweight"], H))
    rig_humanoid.rest_to_neutral(mesh, arm, rcfg.get("arm_down_deg", 8.0), rcfg.get("leg_out_deg", 2.0))
    mesh_ops.reset_normals(mesh)
    rig_humanoid.add_prop_bones(arm, {"H": H})
    fit_grip_points(arm)
    props = place_props(cfg, arm, mesh, H)

    actions = []
    grip = cfg.get("grip", {})
    action_props = cfg.get("action_props", {})
    for aname in cfg["animations"]:
        spec = anims_humanoid.get(aname)
        if aname in grip:
            anims_humanoid.with_grip(spec, grip[aname])
        anim_lib.build_action(arm, spec)
        ap = action_props.get(aname) or []
        actions.append({
            "name": aname,
            "loop": spec["loop"],
            "frames": spec["keys"][-1][0],
            "fps": spec["fps"],
            "seconds": round(spec["keys"][-1][0] / spec["fps"], 3),
            "props": [ap] if isinstance(ap, str) else ap,
            "drop_props": cfg.get("drop_props", {}).get(aname, {}),
        })
    if cfg.get("two_hand_grip"):
        grips = {}
        for aname, pref in cfg["two_hand_grip"].items():
            tool = next(p for p in action_props.get(aname, [])
                        if cfg["props"][p].get("place") == "in_hand")
            # 配件文件里柄朝 +Z、原点在握持点：最高点就是工具头
            head = max(v.co.z for v in props[tool][0].data.vertices)
            grips[aname] = (pref, head)
        ik_grip.bake_two_hand_grip(arm, grips, H)
    arm.animation_data.action = None
    anim_lib.clear_pose(arm)

    glb = os.path.join(out_dir, cfg["model_file"])
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    mesh.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=glb, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=False, export_animations=True, export_animation_mode="ACTIONS",
        export_force_sampling=True, export_optimize_animation_size=True,
        export_skins=True, export_all_influences=False, export_def_bones=False,
        export_image_format="JPEG", export_image_quality=90, export_materials="EXPORT",
        export_extras=False, export_cameras=False, export_lights=False,
    )

    img = mesh_ops.find_base_color_image(mesh)
    report = {
        "name": name,
        "model": cfg["model_file"],
        "source": cfg["source"],
        "height_m": H,
        "tris": mesh_ops.tri_count(mesh),
        "texture_size": img.size[0] if img else 0,
        "bones": len(arm.data.bones),
        "deform_bones": sum(1 for b in arm.data.bones if b.use_deform),
        "budget": cfg.get("budget", {}),
        "glb_bytes": os.path.getsize(glb),
        "actions": actions,
        "props": {k: {"file": os.path.relpath(_repo_path(cfg["props"][k]["file"]), out_dir), "bone": b, "rest": _xform_json(m)}
                  for k, (o, b, m) in props.items()},
    }
    with open(os.path.join(out_dir, f"{name}.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(work_dir, f"{name}_rigged.blend"))

    if with_preview:
        preview.render_rig_check(os.path.join(work_dir, "rig.png"), H)
        rows = [(a["name"], [round(a["frames"] * i / 5) for i in range(6)]) for a in actions]
        preview.render_frames(os.path.join(work_dir, "actions.png"), rows, H, action_props=action_props)
    print("REPORT", json.dumps({k: v for k, v in report.items() if k not in ("props",)}, ensure_ascii=False))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        raise SystemExit("用法: blender -b --python rig_import.py -- <config.json> [--no-preview]")
    main(os.path.abspath(argv[0]), with_preview="--no-preview" not in argv)
