"""角色构建流程（在 Blender 里运行）：

  导入 → 归一化身高 → 清理 → 拟合骨架 → 减面 → 压缩贴图 → 蒙皮
  → 站姿改为双臂下垂 → 道具 → 生成动作 → 导出 glb + 元数据 + 检查图

用法：tools/character/build.sh <角色名> [--no-preview]（读 configs/<角色名>/build.json）
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

from charpipe import anim_lib, anims_humanoid, ik_grip, mesh_ops, preview, props, rig_humanoid  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))


def _repo_path(p):
    full = os.path.normpath(os.path.join(REPO, p))
    if not full.startswith(REPO + os.sep):
        raise ValueError(f"路径必须在仓库内: {p}")
    return full


def main(cfg_path, with_preview=True):
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    name = cfg["name"]
    out_dir = _repo_path(cfg["output"])
    work_dir = os.path.join(REPO, "temp", "character", name)
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(work_dir, exist_ok=True)
    report = {"name": name}

    mesh_ops.reset_scene()
    # 动作按 30fps 编写，glTF 导出按场景帧率换算时间
    bpy.context.scene.render.fps = anims_humanoid.FPS
    bpy.context.scene.render.fps_base = 1.0
    bcfg = cfg["body"]
    body = mesh_ops.import_fbx(_repo_path(bcfg["source"]))
    if len(body) > 1:
        mesh_ops.select_only(body[0])
        for o in body[1:]:
            o.select_set(True)
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active if len(body) > 1 else body[0]
    body.name = body.data.name = name
    src_image = mesh_ops.find_base_color_image(body)
    report["source_tris"] = mesh_ops.tri_count(body)
    report["source_texture"] = list(src_image.size) if src_image else None

    H = bcfg["height_m"]
    mesh_ops.normalize_height(body, H)
    mesh_ops.cleanup(body, H * 1e-5)

    rcfg = cfg.get("rig", {})
    lm = rig_humanoid.detect_landmarks(body, rcfg.get("overrides"))
    arm = rig_humanoid.build_armature(lm, name=f"{name}_rig")

    mesh_ops.reset_normals(body)
    protect = rig_humanoid.make_protect_group(body, lm)
    tris = mesh_ops.decimate(body, bcfg["target_tris"], protect, bcfg.get("protect_share", 0.3))
    body.vertex_groups.remove(body.vertex_groups[protect])
    mat = mesh_ops.make_lowpoly_material(name, src_image, bcfg["texture_size"], work_dir)
    mesh_ops.assign_material(body, mat)

    report["unweighted_fallback_verts"] = rig_humanoid.skin(body, arm)
    rig_humanoid.rest_to_neutral(body, arm, rcfg.get("arm_down_deg", 8.0))
    rig_humanoid.add_prop_bones(arm, lm)

    # 道具
    prop_objs = {}
    pcfg = cfg.get("props", {})
    for src in pcfg.get("sources", []):
        prop_objs.update(props.import_props(
            _repo_path(src["file"]), src["parts_by_x"], src.get("texture_size", 512), work_dir,
            name=f"{name}_props"))
    for pname, kind in pcfg.get("placeholders", {}).items():
        prop_objs[pname] = props.make_placeholder(kind, pname)
    attach_info = {}
    for pname, obj in prop_objs.items():
        spec = pcfg.get("attach", {}).get(pname, {"bone": "RightHandProp"})
        if spec.get("bone") == "Chest" and spec.get("at") == "right_shoulder":
            props.attach(obj, arm, "Chest")
            sh = Vector(lm["RightShoulder"])
            obj.matrix_world = Matrix.Translation(sh + Vector((0.0, 0.03 * H, 0.08 * H)))
        else:
            props.attach(obj, arm, spec["bone"])
        attach_info[pname] = spec["bone"]

    # 动作
    actions = []
    for aname in cfg["animations"]:
        spec = anims_humanoid.get(aname)
        act = anim_lib.build_action(arm, spec)
        actions.append({
            "name": aname,
            "loop": spec["loop"],
            "frames": spec["keys"][-1][0],
            "fps": spec["fps"],
            "seconds": round(spec["keys"][-1][0] / spec["fps"], 3),
            "prop": cfg.get("action_props", {}).get(aname),
        })
    two_hand = cfg.get("two_hand_grip", {})
    if two_hand:
        ik_grip.bake_left_hand_grip(arm, two_hand, H)
    arm.animation_data.action = None
    anim_lib.clear_pose(arm)

    # 统计
    report["tris"] = tris
    report["prop_tris"] = {k: mesh_ops.tri_count(o) for k, o in prop_objs.items()}
    report["bones"] = len(arm.data.bones)
    report["deform_bones"] = sum(1 for b in arm.data.bones if b.use_deform)
    report["texture_size"] = bcfg["texture_size"]
    report["height_m"] = H
    report["budget"] = cfg.get("budget", {})
    report["actions"] = actions
    report["props"] = attach_info
    report["placeholder_props"] = sorted(pcfg.get("placeholders", {}).keys())
    report["landmarks"] = {k: [round(float(x), 4) for x in v] if hasattr(v, "__len__") else round(float(v), 4)
                           for k, v in lm.items()}

    # 导出
    glb = os.path.join(out_dir, f"{name}.glb")
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.export_scene.gltf(
        filepath=glb,
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_optimize_animation_size=True,
        export_skins=True,
        export_all_influences=False,
        export_def_bones=False,
        export_image_format="JPEG",
        export_image_quality=90,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
        export_extras=False,
        export_cameras=False,
        export_lights=False,
    )
    report["glb_bytes"] = os.path.getsize(glb)
    with open(os.path.join(out_dir, f"{name}.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(work_dir, f"{name}.blend"))

    if with_preview:
        preview.render_rig_check(os.path.join(work_dir, "rig.png"), H)
        rows = []
        for a in actions:
            n = a["frames"]
            rows.append((a["name"], [round(n * i / 5) for i in range(6)]))
        preview.render_frames(os.path.join(work_dir, "actions.png"), rows, H,
                              action_props=cfg.get("action_props", {}))

    print("REPORT", json.dumps({k: v for k, v in report.items() if k != "landmarks"}, ensure_ascii=False))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        raise SystemExit("用法: blender -b --python build_character.py -- <config.json> [--no-preview]")
    main(os.path.abspath(argv[0]), with_preview="--no-preview" not in argv)
