"""Bake the merchant, his pack horse and the porter with Blender 5.2.

Run the two character prepare configs first. See tools/character/README.md.
"""

import json
import sys
from math import cos, pi, sin
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE), str(ROOT / "tools/character")]

from archer_native import FPS, Pose, add_hand_shapes, falling_keys, set_pose, stash
from build_infantry_motion import fit_weights, keys_transform, local_matrices, solve_hand
from charpipe import mesh_ops, props, rig_humanoid
from merchant_horse import animate_horse, control_bones, cords, rig_horse, skin, smooth, solid, stride

ASSETS = ROOT / "client/assets/characters"
PREPARED = ROOT / ".asset/lowpoly/characters"
SPRITES = ROOT / ".asset/素材参考/原版图片导出/其他对象与特效/马匹动物与路人"
MOUNT = ["PackHorse", "NearPack", "FarPack", "Halter", "Lead"]
STAFF = ["Hat", "Staff"]
CARAVAN = ["Hat", *MOUNT]
# Clip, title, length in ticks, loop, visible meshes, notes.
MERCHANT = [
    ("idle", "拄杖候客", 90, True, STAFF, "补作 · 驻足环顾"),
    ("walk", "持杖行走", 32, True, STAFF, "商人 2003 · 0–7 组 · 8 帧"),
    ("lead_horse", "牵马赶路", 32, True, STAFF + MOUNT, "商人行走 · 补作牵绳与商马慢步"),
    ("lead_idle", "驻马等候", 96, True, CARAVAN, "商马 7 · 8–15 组待机参考 · 补作驻马"),
    ("greet", "招呼客人", 54, False, CARAVAN, "补作 · 扬手招呼"),
    ("show_goods", "展示货样", 60, False, CARAVAN + ["Parcel"], "补作 · 展开手臂展示布包"),
    ("trade", "成交付钱", 72, False, CARAVAN + ["Payment"], "补作 · 收购货物、递钱、点头致意"),
    ("hit", "受惊退缩", 21, False, STAFF, "受袭反馈 · 补作"),
    ("death", "倒地", 39, False, STAFF, "通用倒地动作适配"),
]
PORTER = [
    ("idle", "扶担歇脚", 36, True, ["Yoke"], "挑担的 2034 · 8–15 组 · 5 帧"),
    ("walk", "挑担行走", 48, True, ["Yoke"], "挑担的 2034 · 0–7 组 · 8 帧"),
    ("put_down", "卸担", 54, False, ["Yoke"], "补作 · 屈膝卸担"),
    ("rest", "守货", 84, True, ["Yoke"], "补作 · 货担落地"),
    ("pick_up", "起担", 54, False, ["Yoke"], "补作 · 起身上肩"),
]


def accessory(name, label, triangles, pixels):
    path = ASSETS / ("merchant_horse" if name == "merchant_horse" else "merchant/props")
    obj = mesh_ops.import_model(str(path / (name + ".glb")))[0]
    obj.name = obj.data.name = label
    mesh_ops.cleanup(obj, .00004)
    mesh_ops.reset_normals(obj)
    high = obj.copy()
    high.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(high)
    mesh_ops.decimate(obj, triangles)
    props.unwrap(obj)
    props.bake_basecolor(high, obj, label, str(PREPARED / "merchant/gear"), pixels,
                         extrusion=.008, max_ray=.045)
    bpy.data.objects.remove(high, do_unlink=True)
    return obj


def payment():
    """A tied string of square-holed coins hanging from the merchant's hand."""
    tie = cords("Payment", [[(0, 0, .025), (0, -.025, -.073), (0, -.04, -.158)]],
                .006, solid("Cord", (.36, .038, .015)))
    brass = solid("Brass", (.81, .44, .075))
    mesh = bmesh.new()
    mesh.from_mesh(tie.data)
    tie.data.materials.append(brass)
    for i in range(5):
        z = -.063 - .018*i
        y = -.024 - .004*i
        rings = []
        for r, dz in ((.042, .007), (.010, .007), (.010, -.007), (.042, -.007)):
            row = []
            for j in range(16):
                a = j*pi/8
                u, v = cos(a), sin(a)
                radius = r if r > .01 else r/max(abs(u), abs(v))
                row.append(mesh.verts.new((radius*u, y+radius*v, z+dz+radius*v*.32)))
            rings.append(row)
        for outer, inner in zip(rings, rings[1:]+rings[:1]):
            for j in range(16):
                mesh.faces.new((outer[j-1], outer[j], inner[j], inner[j-1])).material_index = 1
    mesh.to_mesh(tie.data)
    mesh.free()
    return tie


def rig(person, porter):
    # Remove disconnected flakes left inside the scanned clothes by voxel remeshing.
    mesh = bmesh.new()
    mesh.from_mesh(person.data)
    seen = set()
    debris = []
    for v in mesh.verts:
        if v in seen:
            continue
        component = [v]
        seen.add(v)
        for vertex in component:
            for edge in vertex.link_edges:
                other = edge.other_vert(vertex)
                if other not in seen:
                    seen.add(other)
                    component.append(other)
        if len(component) < 12:
            debris.extend(component)
    bmesh.ops.delete(mesh, geom=debris, context="VERTS")
    mesh.to_mesh(person.data)
    mesh.free()
    # Measured inside the supplied A poses, after scaling both figures to 1.70 m.
    marks = {"H": 1.7, "Pelvis": (0, .02, .867), "SpineBase": (0, 0, 1.01),
             "ChestBase": (0, .01, 1.214), "NeckBase": (0, .019, 1.359),
             "HeadBase": (0, .018, 1.429), "HeadTop": (0, .018, 1.69)}
    for side, sign in (("Left", 1), ("Right", -1)):
        for joint, (x, y, z) in {
            "Shoulder": (.192, .035, 1.283),
            "Elbow": (.343, .050, 1.104) if porter else (.345, .018, 1.117),
            "Wrist": (.439, -.046, .930) if porter else (.465, -.073, .992),
            "HandTip": (.481, -.066, .784) if porter else (.546, -.100, .86),
            "Hip": (.107, .025, .815), "Knee": (.142, .022, .46),
            "Ankle": (.17, .043, .102), "Ball": (.19, -.069, .036), "ToeTip": (.21, -.137, .028)
        }.items():
            marks[side+joint] = np.array([sign*x, y, z])
    arm = rig_humanoid.build_armature(marks, "PorterRig" if porter else "MerchantRig")
    fit_weights(person, arm, smooth_robe=not porter)
    rig_humanoid.stabilize_head_weights(person, arm)
    add_hand_shapes(arm)
    if porter:
        control_bones(arm, ["Pole"])
        skin(accessory("carry_yoke", "Yoke", 1500, 512), arm, lambda p, i: {"Pole": 1})
    else:
        control_bones(arm, ["Cane", "Goods"])
        hat = accessory("merchant_hat", "Hat", 760, 512)
        hat.data.transform(Matrix.Translation((0, .027, 1.645)) @ Matrix.Rotation(-.245, 4, "X")
                           @ Matrix.Rotation(pi/2, 4, "Z"))
        skin(hat, arm, lambda p, i: {"Head": 1})
        skin(accessory("walking_staff", "Staff", 156, 128), arm, lambda p, i: {"Cane": 1})
        parcel = accessory("cloth_bale", "Parcel", 380, 256)
        bale = parcel.copy()
        bale.data = parcel.data.copy()
        bpy.context.collection.objects.link(bale)
        parcel.data.transform(Matrix.Scale(.45, 4))
        skin(parcel, arm, lambda p, i: {"Goods": 1})
        skin(payment(), arm, lambda p, i: {"Goods": 1})
        rig_horse(arm, accessory("merchant_horse", "PackHorse", 5600, 1024), bale)
    return arm


def pulse(t, start, peak, hold, end):
    return smooth(start, peak, t) * (1 - smooth(hold, end, t))


def step_body(t, moving, lean, yaw, nod, crouch):
    phase = 2*pi*t
    sway = sin(phase)
    bounce = -.023*cos(2*phase) if moving else .006*sway
    hip = (.845 if moving else .86) + bounce - .40*crouch
    hips = ((.027 if moving else .009)*sway - .09*crouch, hip, -.026 - .145*crouch)
    feet = []
    for sign in (1, -1):
        travel, lift = stride(t + (.5 if sign == -1 else 0), .40, .095) if moving else (.052*sign, 0)
        feet.append((sign*(.118 if moving else .152), .103 + lift, travel - .043))
    pose = Pose(hips=hips, lean=lean, turn=yaw, bank=0, heading=yaw*.6 + nod,
                left_foot=feet[0], right_foot=feet[1], carry_phase=0)
    return pose


def calculate(arm, action, t, porter):
    moving = action in ("walk", "lead_horse")
    phase = 2*pi*t
    swing = cos(phase) if moving else 0
    shift = sin(phase)
    greet = pulse(t, 0, .28, .62, .96) if action == "greet" else 0
    offer = pulse(t, 0, .39, .62, .96) if action in ("trade", "show_goods") else 0
    bow = pulse(t, .34, .53, .66, .93) if action == "trade" else 0
    recoil = pulse(t, 0, .23, .35, 1) if action == "hit" else 0
    lower = {"put_down": t, "pick_up": 1-t, "rest": 1.0}.get(action, 0)
    crouch = pulse(lower, .12, .53, .63, .99)
    lean = (8 if porter else 4) + 15*bow - 18*recoil + 22*crouch + 1.6*shift
    yaw = -5*swing + 13*offer - 16*recoil - 11*crouch
    look = 3*shift if moving else 13*shift
    pose = step_body(t, moving, lean, yaw, look, crouch)
    world = set_pose(arm, pose, Quaternion())
    chest = world["Chest"] @ arm.data.bones["Chest"].matrix_local.inverted()
    head = world["Head"]
    world["Head"] = head @ Matrix.Rotation((.26*bow - .15*recoil + .025*shift), 4, "X")

    def reach(side, target):
        solve_hand(arm, world, side, Vector(target), tucked=True)
        hand = arm.data.bones[side+"Hand"]
        return world[hand.name] @ Vector((.014 if side == "Left" else -.014, hand.length*.61, 0))

    if porter:
        shoulder = chest @ Vector((-.195, .032, 1.367))
        shoulder.x -= .19*smooth(.03, .39, lower)
        shoulder.z += .046*pulse(lower, 0, .14, .25, .43)
        load = shoulder.lerp(Vector((-.54, .01, .819)), smooth(.23, .57, lower))
        tilt = (.07 if moving else .033) * sin(phase+.1) * (1-smooth(.1, .5, lower))
        pole = Matrix.Translation(load) @ Matrix.Rotation(tilt, 4, "X")
        world["Pole"] = pole
        release = smooth(.63, .95, lower)
        grip = pole @ Vector((0, -.294, .003))
        reach("Right", grip.lerp(Vector((-.303, -.094, .84)), release))
        reach("Left", (.265, -.10 - .142*swing - .32*crouch, .85 + .04*abs(swing) - .135*crouch))
        return world, (.98 - .79*release, .22)

    # Plant the stick with the opposite foot. Place the mesh at the solved palm.
    travel, lift = stride(t, .40, .106) if moving else (0, 0)
    right = Vector((-.33, -.204 - .53*travel, .931 + lift + .18*recoil))
    if action in ("lead_idle", "trade", "show_goods", "greet"):
        right = Vector((-.26, -.155, .885)).lerp(Vector((-.12, -.546, 1.118)), offer)
        if action == "show_goods":
            right += Vector((-.17 + .12*shift, .12, .145))*offer
        right = right.lerp(Vector((-.40+.087*sin(phase*3), -.28, 1.519)), greet)
    cane = reach("Right", right)
    world["Cane"] = Matrix.Translation(cane) @ Matrix.Rotation(-travel*.51 + recoil*.68, 4, "X")
    if action == "trade":
        world["Goods"] = Matrix.Translation(cane) @ Matrix.Rotation(.24*sin(phase*2), 4, "X")
    else:
        world["Goods"] = Matrix.Translation(cane + Vector((0, -.036, .025))) @ Matrix.Rotation(-.18, 4, "Z")
    if action in ("idle", "walk", "hit"):
        goal = (.288, -.11 + .153*swing - .15*recoil, .88 + abs(swing)*.04 + .18*recoil)
    else:
        goal = (.429 + .022*shift, -.105 - .036*swing, 1.02 + .025*shift)
    hand = reach("Left", goal)
    animate_horse(world, hand, t, moving, .046*sin(2*phase) if moving else .053*(1-cos(phase)))
    return world, (.25 if action in ("greet", "lead_idle", "show_goods") else .98,
                   .96 if action not in ("idle", "walk", "hit") else .18)


def falling(arm, previous, tick, pose):
    # The cane leaves the hand during the fall and comes to rest beside the figure.
    world = set_pose(arm, pose, Quaternion()) if tick > 4 else {}
    settle = smooth(4, 18, tick)
    cane = Matrix.Translation(Vector((-.57, .22, .034))) @ Matrix.Rotation(pi/2, 4, "X")
    previous["Cane"] = previous["Cane"].lerp(cane, settle)
    previous.update(world)
    return previous, (1-settle, .18)


def timings(porter, action, length):
    group = {"walk": 0, "lead_horse": 0, "idle": 8 if porter else None}.get(action)
    if group is None:
        return list(range(length+1))
    source = SPRITES / ("挑担的" if porter else "商人") / "帧组索引.json"
    data = json.loads(source.read_text(encoding="utf8"))
    ticks = [0]
    for f in data["groups"][group]["frames"]:
        ticks.append(ticks[-1] + f["raw_fields"][1])
    if ticks[-1] != length:
        raise ValueError(f"Unexpected source duration: {ticks}")
    return ticks[:-1]


def build(unit):
    porter = unit == "merchant_porter"
    folder = ASSETS / unit
    folder.mkdir(exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(PREPARED / unit / (unit + ".blend")))
    body = bpy.data.objects[unit]
    arm = rig(body, porter)
    bpy.context.scene.render.fps = FPS
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
    shapes = body.data.shape_keys
    actions = []
    for name, label, duration, loop, visible, note in PORTER if porter else MERCHANT:
        for owner in (arm, shapes):
            owner.animation_data_create().action = bpy.data.actions.new(name + "_" + owner.name)
        last = {}
        if name == "death":
            initial, _ = calculate(arm, "idle", 0, False)
            samples = [(tick, *falling(arm, initial.copy(), tick, p)) for tick, p in falling_keys()]
        else:
            samples = [(i, *calculate(arm, name, i/duration, porter)) for i in range(duration+1)]
        for tick, world, grip in samples:
            for key, mat in local_matrices(arm, world).items():
                keys_transform(arm.pose.bones[key], mat, tick, last, key == "Hips" or key not in body.vertex_groups)
            for side, value in zip(("Right", "Left"), grip):
                shape = shapes.key_blocks[side+"Grip"]
                shape.value = value
                shape.keyframe_insert(data_path="value", frame=tick)
        for owner in (arm, shapes):
            stash(owner, name)
        times = timings(porter, name, duration)
        info = dict(name=name, label=label, reference=note, duration=duration/FPS,
                    frames=len(times), frame_step=1/FPS, loop=loop,
                    direction=5 if "PackHorse" in visible else 6, props=visible)
        if len(times) != duration + 1:
            info["frame_times"] = [i/FPS for i in times]
        actions.append(info)
    model = unit + "_rigged.glb"
    bpy.ops.export_scene.gltf(filepath=str(folder / model), export_format="GLB",
                              export_animation_mode="NLA_TRACKS", export_frame_range=False,
                              export_optimize_animation_keep_anim_object=True,
                              export_image_format="JPEG", export_image_quality=90)
    stats = {o.name: mesh_ops.tri_count(o) for o in arm.children if o.type == "MESH"}
    data = dict(model=model, triangles=stats, actions=actions,
                props={key: {} for key in stats if key != unit})
    (folder / (unit+".json")).write_text(json.dumps(data, ensure_ascii=False, indent=2)+"\n", encoding="utf8")
    print(unit, stats)


if __name__ == "__main__":
    for unit in ("merchant", "merchant_porter"):
        build(unit)
