"""模型预处理（在 Blender 里运行）：减面 + 拆分配件，不绑定骨骼。

产出给人工绑定或继续处理用：
  <output>/<名称>.blend     身体和所有配件，各自独立物体，贴图已打包
  <output>/fbx/<物体>.fbx    每个物体单独一份 FBX（贴图内嵌）
  <glb_output>/<物体>.glb    每个物体单独一份 glb，给 Godot 用（config 里有 glb_output 时）
  <output>/<名称>_prepare.json  面数统计
  <output>/preview.png       检查图

用法：tools/character/prepare.sh <角色名>（读 configs/<角色名>/prepare.json）

config 里三类内容都可选：
  body    人形身体：按身高归一化，脸和手多分面数
  props   配件文件，一个文件里多件时按 x 坐标拆开
  models  整体模型（建筑等）：按最大边长缩放，原点在底部中心，不拆分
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

from charpipe import mesh_ops, props, rig_humanoid  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", ".."))


def _repo_path(p):
    full = os.path.normpath(os.path.join(REPO, p))
    if not full.startswith(REPO + os.sep):
        raise ValueError(f"路径必须在仓库内: {p}")
    return full


def _export_fbx(obj, path):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.fbx(
        filepath=path, use_selection=True, object_types={"MESH"},
        apply_scale_options="FBX_SCALE_UNITS", axis_forward="-Y", axis_up="Z",
        path_mode="COPY", embed_textures=True, mesh_smooth_type="FACE",
    )


def _export_glb(obj, path):
    """单个物体一个 glb，不带骨骼和动作。"""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True,
        export_animations=False, export_skins=False, export_materials="EXPORT",
        export_image_format="JPEG", export_image_quality=90,
        export_cameras=False, export_lights=False, export_extras=False,
    )


def _preview(objs, out_png, height, with_back=True):
    """身体正面、背面 + 配件一排，贴图着色。with_back=False 时（没有身体）只排一排。"""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 1600, 700
    sc.world = sc.world or bpy.data.worlds.new("World")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.55, 0.5, 1)
    sun = bpy.data.objects.new("PreviewSun", bpy.data.lights.new("PreviewSun", "SUN"))
    sc.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    sun.data.energy = 3
    cam = bpy.data.objects.new("PreviewCam", bpy.data.cameras.new("PreviewCam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    # 临时把物体排成一排拍照，拍完放回原点
    body, rest = objs[0], objs[1:]
    bw = mesh_ops.world_bbox(body)
    body_w = bw[1].x - bw[0].x
    x0 = 0.0
    body.location.x = x0
    back = None
    if with_back:
        back = body.copy()
        sc.collection.objects.link(back)
        back.rotation_euler.z = math.pi
        back.location.x = x0 + body_w * 1.05
        x = x0 + body_w * 1.6
    else:
        x = x0 + body_w * 0.55 + 0.1
    for o in rest:
        mn, mx = mesh_ops.world_bbox(o)
        o.location.x = x - mn.x
        x += (mx.x - mn.x) + 0.1
    left, right = x0 - body_w * 0.55, x
    aspect = sc.render.resolution_x / sc.render.resolution_y
    cam.data.ortho_scale = max((right - left) * 1.04, height * 1.12 * aspect)
    d = Vector((0.0, -1, 0.12)).normalized()
    cam.location = Vector(((left + right) / 2, 0, height * 0.5)) + d * 8
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    for o in objs:
        o.location = (0, 0, 0)
    for o in (back, sun, cam):
        if o is not None:
            bpy.data.objects.remove(o, do_unlink=True)


def _prepare_static(mcfg, tex_dir):
    """整体模型：缩放到最大水平边长 size_m，底部中心为原点，减面，只留固有色贴图。"""
    objs = mesh_ops.import_model(_repo_path(mcfg["source"]))
    obj = objs[0]
    if len(objs) > 1:
        mesh_ops.select_only(obj)
        for o in objs[1:]:
            o.select_set(True)
        bpy.ops.object.join()
    obj.name = obj.data.name = mcfg["name"]
    src_img = mesh_ops.find_base_color_image(obj)
    obj["source_tris"] = mesh_ops.tri_count(obj)
    mn, mx = mesh_ops.world_bbox(obj)
    s = mcfg["size_m"] / max(mx.x - mn.x, mx.y - mn.y)
    c = (mn + mx) / 2
    obj.data.transform(Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-c.x, -c.y, -mn.z))))
    obj.data.update()
    mesh_ops.cleanup(obj, mcfg["size_m"] * 1e-5)
    mesh_ops.reset_normals(obj)
    src_tris = obj["source_tris"]
    low = props.decimate_or_rebake(obj, mcfg["target_tris"], tex_dir, mcfg["name"],
                                   bake_size=mcfg["texture_size"], voxel_frac=mcfg.get("voxel_frac", 0.003),
                                   allow_rebake=mcfg.get("rebake", False))
    if not low.get("baked"):
        mat = mesh_ops.make_lowpoly_material(mcfg["name"], src_img, mcfg["texture_size"], tex_dir)
        mesh_ops.assign_material(obj, mat)
    low["source_tris"] = src_tris
    return low


def _decimate_part(part, start, cap, label, name, max_dev=0.008):
    """头、手这类细节部位直接减面，先给 start 面。形状偏差（占该部位尺寸）超过 max_dev 时逐步加面，最多 cap 面：
    有的 AI 模型头部小孔洞多，减到 1500 面五官就塌了，2500 面才稳。"""
    src = mesh_ops.tri_count(part)
    cap = min(src, cap)
    t = min(cap, start)
    while True:
        low = part.copy()
        low.data = part.data.copy()
        bpy.context.scene.collection.objects.link(low)
        mesh_ops.decimate(low, t)
        dev = props.surface_deviation(part, low)
        print(f"{label} {name}: {mesh_ops.tri_count(low)} 面（原 {src}），形状偏差 {dev * 100:.2f}%")
        if dev <= max_dev or t >= cap:
            break
        bpy.data.objects.remove(low, do_unlink=True)
        t = min(cap, round(t * 1.25))
    name_ = part.name
    bpy.data.objects.remove(part, do_unlink=True)
    low.name = name_
    return low


def _hand_mask(lm, H, up=0.08):
    """面中心 → 是否属于手：A 字站姿下手腕外侧、往下 15% 身高以内，往上多带 up（占身高）的小臂，和手臂重叠。
    不用「手腕到指尖」的胶囊：检测出的指尖是最外侧那根手指，下垂的其它指尖会漏在外面，跟着身体重建成尖刺。"""
    def fn(c):
        m = np.zeros(len(c), bool)
        for side, sign in (("Left", 1.0), ("Right", -1.0)):
            w = lm[side + "Wrist"]
            m |= (sign * c[:, 0] > sign * w[0] - 0.06 * H) & (c[:, 2] < w[2] + up * H) & (c[:, 2] > w[2] - 0.15 * H)
        return m
    return fn


def _report_body(name, high, low):
    print(f"BODY {name}: {mesh_ops.tri_count(low)} 面，形状偏差 {props.surface_deviation(high, low) * 100:.2f}%")


def _remesh_body(body, bcfg, name, tex_dir):
    """重建并减面整个身体，保留完整表面，从高模投射颜色。"""
    height = bcfg["height_m"]
    voxel = bcfg.get("voxel_frac", 0.004) * height
    target = bcfg["target_tris"]
    detail = bcfg["whole_mesh_remesh"]
    cut = detail["head_min_z"] * height
    hand_x = detail["hand_min_x"] * height
    hand_bottom, hand_top = (value * height for value in detail["hand_z_range"])

    def decimate_details(obj):
        points = np.array([vertex.co[:] for vertex in obj.data.vertices])
        x, _, z = points.T
        hands = (np.abs(x) > hand_x) & (z > hand_bottom) & (z < hand_top)
        ids = np.flatnonzero((z > cut) | hands)
        group = obj.vertex_groups.new(name="Head and hands")
        group.add(ids.tolist(), 1.0, "REPLACE")
        mesh_ops.decimate(obj, target, group.name, bcfg.get("protect_share", 0.3))
        obj.vertex_groups.clear()

    low = props.remesh(body, voxel, target, decimate_fn=decimate_details)
    low.data.validate()
    props.unwrap(low, (lambda points: points[:, 2] > cut, bcfg.get("head_uv_scale", 3.0)))
    props.bake_basecolor(body, low, name, tex_dir, bcfg["texture_size"],
                         extrusion=voxel * 2, max_ray=voxel * 7)
    _report_body(name, body, low)
    bpy.data.objects.remove(body, do_unlink=True)
    low.name = name
    low.data.name = name
    return low


def _reduce_body_parts(body, bcfg, name, tex_dir, overrides):
    H = bcfg["height_m"]
    mesh_ops.cleanup(body, H * 1e-5)
    mesh_ops.reset_normals(body)

    # 头部（脖子以上）和双手单独直接减面，分 head_share / hand_share 的面数：AI 生成模型的身体常要走体素重建，
    # 头部一起重建的话，脸和头盔护颊之间的缝会被填掉，五官糊成一片。
    # 头部从脖子往下多切 3% 身高，和身体在领口处重叠，蒙皮转头时不露缝。
    # 头盔护颊垂到肩上时，「上半身最窄处」会落到脸中间，脖子高度最多取到身高的 82%。
    lm = rig_humanoid.detect_landmarks(body, overrides)
    cut = float(min(lm["neck_z"], 0.82 * H) - 0.03 * H)
    target = bcfg["target_tris"]
    high = body.copy()
    high.data = body.data.copy()
    bpy.context.scene.collection.objects.link(high)
    head_fn = lambda c: c[:, 2] > cut  # noqa: E731
    hand_fn = _hand_mask(lm, H)
    detail_fn = lambda c: head_fn(c) | hand_fn(c)  # noqa: E731
    head = mesh_ops.split_off(body, head_fn)
    head = _decimate_part(head, round(target * bcfg.get("head_share", 0.3)), target // 2, "HEAD", name)
    # 手也单独直接减面：跟着身体做体素重建的话，手指会被削成尖三角
    hands = mesh_ops.split_off(body, hand_fn)
    parts = [head]
    if hands:
        hands = _decimate_part(hands, round(target * bcfg.get("hand_share", 0.1)), round(target * 0.2),
                               "HANDS", name)
        parts.append(hands)
    rest_target = target - sum(mesh_ops.tri_count(o) for o in parts)
    # 身体（体素重建）切到手腕往上 6% 处，比手的部分（8%）短一截：重建后的面很大，
    # 按面中心切的话，边上的大三角会伸进手里，在手背上露出破面
    rest_hand_fn = _hand_mask(lm, H, up=0.06)
    rest, rest_high, voxel = props.reduce_mesh(body, rest_target, name, voxel_frac=bcfg.get("voxel_frac", 0.004),
                                               remesh_src=high,
                                               remesh_keep=lambda c: ~(head_fn(c) | rest_hand_fn(c)))
    bpy.data.objects.remove(rest_high, do_unlink=True)
    # 记下哪些面是直接减面的细节部位（带原 UV），烘焙时用原贴图换到新 UV
    for o in parts:
        o.data.attributes.new("is_detail", "BOOLEAN", "FACE").data.foreach_set(
            "value", [True] * len(o.data.polygons))
    low = mesh_ops.join([rest] + parts)
    low.name = low.data.name = name
    # 体素重建偶尔留下重复面，导出 glb 时会被悄悄删掉，先清掉，面数统计才准
    n0 = len(low.data.polygons)
    low.data.validate()
    if len(low.data.polygons) != n0:
        print(f"BODY {name}: 清掉 {n0 - len(low.data.polygons)} 个重复或无效的面")
    is_detail = [False] * len(low.data.polygons)
    low.data.attributes["is_detail"].data.foreach_get("value", is_detail)
    is_detail = np.array(is_detail, bool)
    low.data.attributes.remove(low.data.attributes["is_detail"])
    # 贴图默认从原模型烘焙到新 UV（"texture": "bake"），头部 UV 放大 head_uv_scale 倍，
    # 脸在 512 贴图上也能看清五官；"resample" 沿用原 UV、只缩小原贴图（减面会把脸扯歪，
    # 身体走了体素重建时不可用）。
    if voxel or bcfg.get("texture", "bake") == "bake":
        props.unwrap(low, (head_fn, bcfg.get("head_uv_scale", 3.0)))
        # 头和手是直接减面，带着原 UV，用原贴图换到新 UV；身体走了体素重建时从原模型投射取色
        rest_region = (~is_detail, voxel * 2, voxel * 6) if voxel else (~is_detail, "self")
        props.bake_basecolor(high, low, name, tex_dir, bcfg["texture_size"],
                             regions=[rest_region, (is_detail, "self")])
    else:
        mat = mesh_ops.make_lowpoly_material(
            name, mesh_ops.find_base_color_image(high), bcfg["texture_size"], tex_dir
        )
        mesh_ops.assign_material(low, mat)
    _report_body(name, high, low)
    bpy.data.objects.remove(high, do_unlink=True)
    return low


def main(cfg_path, with_preview=True):
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    name = cfg["name"]
    out_dir = _repo_path(cfg["output"])
    fbx_dir = os.path.join(out_dir, "fbx")
    tex_dir = os.path.join(out_dir, "textures")
    os.makedirs(fbx_dir, exist_ok=True)
    mesh_ops.reset_scene()
    report = {"name": name, "objects": {}}

    objs = []
    H = 0.0
    bcfg = cfg.get("body")
    if bcfg:
        body = mesh_ops.import_model(_repo_path(bcfg["source"]))[0]
        body.name = body.data.name = name
        src_img = mesh_ops.find_base_color_image(body)
        src_tris = mesh_ops.tri_count(body)
        H = bcfg["height_m"]
        mesh_ops.normalize_height(body, H)
        overrides = cfg.get("rig", {}).get("overrides")
        if bcfg.get("whole_mesh_remesh", False):
            low = _remesh_body(body, bcfg, name, tex_dir)
        else:
            low = _reduce_body_parts(body, bcfg, name, tex_dir, overrides)
        body = low
        tris = mesh_ops.tri_count(body)
        report["objects"][name] = {"source_tris": src_tris, "tris": tris,
                                   "texture": bcfg["texture_size"], "source_texture": list(src_img.size)}
        objs.append(body)

    for mcfg in cfg.get("models", []):
        obj = _prepare_static(mcfg, tex_dir)
        report["objects"][obj.name] = {"source_tris": obj["source_tris"], "tris": mesh_ops.tri_count(obj),
                                       "texture": mcfg["texture_size"], "source": mcfg["source"]}
        del obj["source_tris"]
        objs.append(obj)
    for i, src in enumerate(cfg.get("props", [])):
        got = props.import_props(_repo_path(src["file"]), src["parts_by_x"], src.get("texture_size", 512),
                                 tex_dir, name=src.get("material", f"{name}_props{i}"))
        for pname, obj in got.items():
            pcfg = next(c for c in src["parts_by_x"] if c["name"] == pname)
            tex = pcfg.get("bake_size", 512) if pcfg.get("method") == "remesh_bake" else src.get("texture_size", 512)
            report["objects"][pname] = {"tris": mesh_ops.tri_count(obj), "texture": tex, "source": src["file"]}
            objs.append(obj)

    glb_dir = _repo_path(cfg["glb_output"]) if cfg.get("glb_output") else None
    if glb_dir:
        os.makedirs(glb_dir, exist_ok=True)
    for o in objs:
        _export_fbx(o, os.path.join(fbx_dir, f"{o.name}.fbx"))
        if glb_dir:
            _export_glb(o, os.path.join(glb_dir, f"{o.name}.glb"))
    # 清掉导入时带进来、已不再使用的原始材质和 2K/4K 贴图
    bpy.data.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    bpy.ops.file.pack_all()
    if with_preview:
        h = H or max((mesh_ops.world_bbox(o)[1] - mesh_ops.world_bbox(o)[0]).z for o in objs)
        _preview(objs, os.path.join(out_dir, "preview.png"), h, with_back=bool(bcfg))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, f"{name}.blend"))
    with open(os.path.join(out_dir, f"{name}_prepare.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
    print("REPORT", json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        raise SystemExit("用法: blender -b --python prepare_model.py -- <config.json> [--no-preview]")
    main(os.path.abspath(argv[0]), with_preview="--no-preview" not in argv)
