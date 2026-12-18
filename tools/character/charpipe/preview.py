"""渲染检查图：骨架拟合图、每个动作的关键帧拼图。"""
import math
import os

import bpy
from mathutils import Vector


def _setup(res=320):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "TEXTURE"
    sc.display.shading.show_shadows = False
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.render.film_transparent = False
    sc.world = sc.world or bpy.data.worlds.new("World")
    sc.world.color = (0.25, 0.3, 0.25)
    cam = sc.camera
    if cam is None:
        cam = bpy.data.objects.new("PreviewCam", bpy.data.cameras.new("PreviewCam"))
        sc.collection.objects.link(cam)
        sc.camera = cam
    cam.data.type = "ORTHO"
    return sc, cam


def _aim(cam, target, yaw_deg, pitch_deg, dist, ortho):
    yaw, pitch = math.radians(yaw_deg), math.radians(pitch_deg)
    # yaw=0 时从角色正前方（-Y）看
    d = Vector((math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    cam.location = target + d * dist
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    cam.data.ortho_scale = ortho


def _ground(size=4.0):
    if "PreviewGround" in bpy.data.objects:
        return
    bpy.ops.mesh.primitive_plane_add(size=size)
    g = bpy.context.active_object
    g.name = "PreviewGround"
    m = bpy.data.materials.new("PreviewGround")
    m.diffuse_color = (0.35, 0.42, 0.3, 1)
    g.data.materials.append(m)


def render_frames(out_png, frames_by_row, height, views=((35, 20),), res=256, action_props=None):
    """frames_by_row: [(action, [frame, ...]), ...]，每行一个动作。拼成一张图。

    action_props: {动作名: 道具名或道具名列表}，每行只显示该动作用到的道具。
    """
    import numpy as np

    sc, cam = _setup(res)
    _ground()
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    prop_objs = [o for o in bpy.data.objects if o.parent == arm and o.parent_type == "BONE"]
    action_props = action_props or {}
    tiles = []
    tmp = os.path.join(os.path.dirname(out_png), "_tile.png")
    for act_name, frames in frames_by_row:
        row = []
        act = bpy.data.actions[act_name]
        arm.animation_data.action = act
        shown = action_props.get(act_name) or []
        shown = [shown] if isinstance(shown, str) else shown
        for o in prop_objs:
            o.hide_render = o.name not in shown
        for yaw, pitch in views:
            for f in frames:
                sc.frame_set(int(f))
                _aim(cam, Vector((0, 0, height * 0.45)), yaw, pitch, 6, height * 1.6)
                sc.render.filepath = tmp
                bpy.ops.render.render(write_still=True)
                img = bpy.data.images.load(tmp)
                px = np.array(img.pixels[:]).reshape(res, res, 4)
                bpy.data.images.remove(img)
                row.append(px)
        tiles.append(np.concatenate(row, axis=1))
    width = max(t.shape[1] for t in tiles)
    tiles = [np.pad(t, ((0, 0), (0, width - t.shape[1]), (0, 0))) for t in tiles]
    sheet = np.concatenate(tiles[::-1], axis=0)  # Blender 图像原点在左下
    img = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0], alpha=True)
    img.pixels = sheet.ravel()
    img.filepath_raw = out_png
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    os.remove(tmp)


def render_rig_check(out_png, height, res=512):
    """骨架拟合检查：半透明网格 + 骨骼，正面和侧面。"""
    import bmesh

    sc, cam = _setup(res)
    sc.display.shading.color_type = "OBJECT"
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and o.parent_type != "BONE"]
    hidden = [o for o in bpy.data.objects if o.type == "MESH" and o.parent_type == "BONE"]
    for o in hidden:
        o.hide_render = True
    for o in meshes:
        o.color = (0.85, 0.85, 0.85, 1)
    # 渲染器不画骨架，用细棱锥网格代替骨骼
    bm = bmesh.new()
    r = height * 0.008
    for b in arm.data.bones:
        h = arm.matrix_world @ b.head_local
        t = arm.matrix_world @ b.tail_local
        axis = (t - h).normalized()
        side = axis.orthogonal().normalized() * r
        up = axis.cross(side).normalized() * r
        base = h + (t - h) * 0.15
        vs = [bm.verts.new(h), bm.verts.new(t)] + [bm.verts.new(base + s) for s in (side, up, -side, -up)]
        for i in range(4):
            a, c = vs[2 + i], vs[2 + (i + 1) % 4]
            bm.faces.new((vs[0], a, c))
            bm.faces.new((vs[1], c, a))
    me = bpy.data.meshes.new("RigSticks")
    bm.to_mesh(me)
    bm.free()
    sticks = bpy.data.objects.new("RigSticks", me)
    sticks.color = (1, 0.1, 0.1, 1)
    sc.collection.objects.link(sticks)
    sc.display.shading.show_xray = True
    sc.display.shading.xray_alpha = 0.55
    base, ext = os.path.splitext(out_png)
    for tag, yaw in (("front", 0), ("side", 90)):
        _aim(cam, Vector((0, 0, height / 2)), yaw, 0, 6, height * 1.15)
        sc.render.filepath = f"{base}_{tag}{ext}"
        bpy.ops.render.render(write_still=True)
    sc.display.shading.show_xray = False
    bpy.data.objects.remove(sticks, do_unlink=True)
    for o in meshes:
        o.color = (1, 1, 1, 1)
    for o in hidden:
        o.hide_render = False
