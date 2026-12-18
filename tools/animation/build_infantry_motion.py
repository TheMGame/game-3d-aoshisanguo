"""Build infantry native clips with Blender --background --python this_file [-- unit ...]."""

import argparse
import heapq
import json
import struct
import sys
from dataclasses import replace
from math import cos, pi, radians, sin, sqrt
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE), str(ROOT / "tools/character")]
import itertools

from archer_native import (
    FPS,
    TO_BLENDER,
    UP,
    add_arrow,
    add_hand_shapes,
    falling_keys,
    set_pose,
    stash,
)
from charpipe import rig_humanoid
from general_poses import IDLES, SEQUENCES, SPECIALS
from infantry_poses import ATTACK, IDLE_LABELS, MOUNT_ATTACK, UNITS, armed_pose

ASSETS = ROOT / "client/assets/characters"
SPRITES = ROOT / ".asset/素材参考/原版图片导出"
GROUND = SPRITES / "其他对象与特效/战斗特效与其他对象/地面尸体"
IDENTITY = Quaternion()
# Measured distances along each supplied mesh's shaft in its local +Z (Blender).
GRIP_HEIGHT = {
    "spear": 0.00,
    "halberd": 0.00,
    "crossbow": 0.165,
}
FALL_ROLL = {
    "staff": 16,
    "guandao": -18,
    "sword": 14,
    "spear": -12,
    "halberd": -5,
    "saber": 11,
    "crossbow": 8,
    "axe_1": 22,
}

# Centre of the wrapped portion of each mesh (Blender model space). The
# curved saber grip and both axe hafts are offset from their mesh origins.
HANDLE = {
    "saber": Vector((0.0005, -0.014, 0.022)),
    "shield": Vector((0.0, 0.072, 0.30)),
    "axe_1": Vector((0.0, 0.008, 0.154)),
    "axe_2": Vector((0.0, 0.005, 0.154)),
}


GENERAL_HANDLES = {
    "staff": Vector((-0.0009, 0.0008, 0)),
    "spear": Vector((0, 0.001, 0)),
    "guandao": Vector((0, -0.007, 0)),
    "sword": Vector((0.0005, -0.002, 0.80)),
}


def palm_frame(name, side):
    radius, knuckle = (0.019, 0.055) if name in ("saber", "shield") else (0.030, 0.044)
    if name in GENERAL_HANDLES:
        radius, knuckle = (0.022 if name == "sword" else 0.025), 0.051
    sign = 1 if side == "Left" else -1
    shaft = Vector((0, 0.22, 1)).normalized()
    distal = Vector((0, shaft.z, -shaft.y))
    centre = Vector((sign * (radius - 0.005), 0, 0)) + distal * knuckle
    return centre, shaft, distal, radius


def wrap_fingers(body, bone, name, side):
    centre, shaft, distal, radius = palm_frame(name, side)
    sign = 1 if side == "Left" else -1
    group = body.vertex_groups[bone.name].index
    shape = body.data.shape_keys.key_blocks[side + "Grip"]
    inverse = bone.matrix_local.inverted()
    for vertex in body.data.vertices:
        if not any(g.group == group and g.weight > 0.25 for g in vertex.groups):
            continue
        p = inverse @ vertex.co
        travel = (p - centre).dot(distal)
        shape.data[vertex.index].co = vertex.co
        if travel <= 0:
            continue
        # Remove the gentle curl already sculpted into the fingertips before
        # bending around the handle; retain the thickness of the finger pads.
        distance = max(radius * 0.76, sign * (centre.x - p.x) + min(0.020, travel * 0.35))
        angle = min(travel / (radius + 0.005), 3.05)
        p = centre + shaft * (p - centre).dot(shaft) + distal * (distance * sin(angle))
        p.x -= sign * distance * cos(angle)
        shape.data[vertex.index].co = bone.matrix_local @ p


def frame(rotation, location):
    m = rotation.to_matrix().to_4x4()
    m.translation = location
    return m


def fit_weights(body, arm, smooth_robe=False):
    """Propagate inner bone seeds along the welded surface across sleeve/armour seams."""
    verts = np.array([v.co[:] for v in body.data.vertices])
    bones = list(arm.data.bones)
    scores = []
    for bone in bones:
        head = np.array(bone.head_local)
        length = np.array(bone.tail_local) - head
        u = np.clip(((verts - head) @ length) / (length @ length), 0.12, 0.88)
        centre = head + u[:, None] * length
        distance = np.linalg.norm(verts - centre, axis=1)
        side = np.sign(head[0])
        if bone.name.endswith(("UpperArm", "LowerArm", "Hand")):
            # Exclude the skirt from the arm seeds even where cloth and cuff
            # are closer together than the thickness of the arm.
            distance += np.maximum(0, centre[:, 0] * side - 0.058 - verts[:, 0] * side) * 4
        scores.append(distance)
    costs = np.array(scores)
    best = costs.min(axis=0)
    neighbours = [[] for _ in verts]
    for edge in body.data.edges:
        i, j = edge.vertices
        length = np.linalg.norm(verts[i] - verts[j])
        neighbours[i].append((j, length))
        neighbours[j].append((i, length))
    for i, row in enumerate(costs):
        seeds = np.where(row <= best + 0.012)[0]
        queue = [(row[j], j) for j in seeds]
        heapq.heapify(queue)
        dist = np.full(len(verts), np.inf)
        dist[seeds] = row[seeds]
        while queue:
            cost, j = heapq.heappop(queue)
            if cost > dist[j]:
                continue
            for k, length in neighbours[j]:
                candidate = cost + length
                if candidate < dist[k]:
                    dist[k] = candidate
                    heapq.heappush(queue, (candidate, k))
        costs[i] = dist
    weights = np.exp(-32 * (costs - costs.min(axis=0)))
    if smooth_robe:
        # A long robe bridges the legs. Damp abrupt changes between the two thigh
        # influences across adjacent triangles so the cloth moves as one surface.
        smooth = weights / weights.sum(axis=0)
        edges = np.asarray([edge.vertices[:] for edge in body.data.edges])
        a, b = np.vstack((edges, edges[:, ::-1])).T
        count = np.bincount(a, minlength=len(verts)).clip(1)
        amount = (
            np.clip((verts[:, 2] - 0.12) / 0.14, 0, 1) * np.clip((0.96 - verts[:, 2]) / 0.12, 0, 1)
        ) * 0.73
        for _ in range(6):
            average = np.stack(
                [np.bincount(a, weights=row[b], minlength=len(verts)) / count for row in smooth]
            )
            smooth += (average - smooth) * amount
        weights = smooth
    groups = [body.vertex_groups.new(name=b.name) for b in bones]
    for v, w in enumerate(weights.T):
        top = w.argsort()[-4:]
        total = sum(w[top])
        for i in top:
            if w[i] / total > 0.0001:
                groups[i].add([v], w[i] / total, "REPLACE")
    body.parent = arm
    modifier = body.modifiers.new("Infantry skin", "ARMATURE")
    modifier.object = arm


def archer_spearman_landmarks(body):
    """Fit the common archer and spearman body in Blender space, in metres."""
    marks = rig_humanoid.detect_landmarks(body, {"neck_z": 0.817, "crotch_z": 0.47})
    # The helmet, shoulder pads and skirt skew the surface slice centres.
    for name, height in (
        ("Pelvis", 0.867), ("SpineBase", 1.003), ("ChestBase", 1.214),
        ("NeckBase", 1.346), ("HeadBase", 1.414),
    ):
        marks[name] = np.array([0.0, 0.025, height])
    for side, sign in (("Left", 1), ("Right", -1)):
        for joint, (x, y, z) in {
            "Shoulder": (0.187, 0.018, 1.270),
            "Elbow": (0.280, 0.019, 1.075),
            "Wrist": (0.354, -0.032, 0.899),
            "HandTip": (0.387, -0.049, 0.763),
            "Hip": (0.124, 0.028, 0.810),
            "Knee": (0.148, 0.021, 0.469),
            "Ankle": (0.167, 0.038, 0.094),
            "Ball": (0.179, -0.072, 0.034),
            "ToeTip": (0.195, -0.125, 0.026),
        }.items():
            marks[side + joint] = np.array([sign * x, y, z])
    marks["HeadTop"][:2] = marks["HeadBase"][:2]
    return marks


def rig_unit(folder):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(folder / (folder.name + ".glb")))
    (body,) = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    rig_humanoid.mesh_ops.select_only(body)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00001)
    bm.to_mesh(body.data)
    bm.free()
    if folder.name == "spearman":
        marks = archer_spearman_landmarks(body)
    else:
        marks = rig_humanoid.detect_landmarks(
            body,
            {
                "neck_z": 0.814,
                "crotch_z": 0.48,
                "shoulder_z": 0.748,
                "shoulder_x": 0.116,
                "hip_x": 0.078,
                "hand_len": 0.068,
            },
        )
        verts = np.array([v.co[:] for v in body.data.vertices])
        for name in [
            "Pelvis",
            "SpineBase",
            "ChestBase",
            "NeckBase",
            "HeadBase",
            "HeadTop",
            "LeftShoulder",
            "RightShoulder",
            "LeftHip",
            "RightHip",
        ]:
            x, _y, z = marks[name]
            band = verts[(np.abs(verts[:, 2] - z) < 0.038) & (np.abs(verts[:, 0] - x) < 0.075)]
            if len(band) > 4:
                marks[name][1] = np.mean(np.percentile(band[:, 1], [5, 95]))
    arm = rig_humanoid.build_armature(marks, folder.name.title().replace("_", "") + "Rig")
    fit_weights(body, arm, UNITS[folder.name].source in IDLES)
    rig_humanoid.stabilize_head_weights(body, arm)
    if any(not v.groups for v in body.data.vertices):
        raise ValueError(f"{folder.name} has unweighted vertices")
    add_hand_shapes(arm)
    unit = UNITS[folder.name]
    for side, name in ((unit.primary_side, unit.primary), (unit.support_side, unit.secondary)):
        if unit.source in IDLES and (side == unit.primary_side or unit.primary not in ("sword", "staff")):
            wrap_fingers(body, arm.data.bones[side + "Hand"], unit.primary, side)
        elif name in HANDLE and (name != "shield" or unit.primary == "saber"):
            wrap_fingers(body, arm.data.bones[side + "Hand"], name, side)
    return arm, body


def weapon_axes(yaw, pitch):
    yaw, pitch = radians(yaw), radians(pitch)
    x = Vector((cos(yaw), sin(yaw), 0))
    z = Vector((sin(yaw) * cos(pitch), -cos(yaw) * cos(pitch), sin(pitch)))
    return Matrix((x, z.cross(x), z)).transposed().to_quaternion()


def solve_hand(arm, world, side, contact, wrist_rotation=None, palm=None, *, tucked=False):
    """Solve to the palm centre, preserving relaxed forearm/wrist alignment."""
    bones = arm.data.bones
    upper, lower, hand = [bones[side + s] for s in ("UpperArm", "LowerArm", "Hand")]
    sign = 1 if side == "Left" else -1
    if palm is None:
        palm = Vector((0.014 * sign, hand.length * 0.61, 0))
    shoulder = world[upper.parent.name]
    origin = shoulder @ (upper.parent.matrix_local.inverted() @ upper.head_local)
    target = contact if wrist_rotation is None else contact - wrist_rotation @ palm
    ray = target - origin
    axis = ray.normalized()
    elbow_pole = Vector((0.28 * sign, 0.75, -0.80)) if tucked else Vector((sign, -0.36, -0.65))
    outward = (elbow_pole - axis * axis.dot(elbow_pole)).normalized()
    # Preserve the hand's bind bend relative to the forearm, solving the two
    # links to a point inside the fingers rather than stopping at the wrist.
    distal = lower.matrix_local.inverted() @ (
        hand.matrix_local @ palm if wrist_rotation is None else hand.head_local
    )
    a, b = upper.length, distal.length
    distance = min(max(ray.length, abs(a - b) + 0.001), a + b - 0.0002)
    along = (a * a - b * b + distance * distance) / (2 * distance)
    centre = origin + axis * along
    radius = sqrt(max(0, a * a - along * along))
    elbow = centre + outward * radius
    # A folded arm can flip inside the cuirass when its hand approaches
    # its own shoulder. Constrain the elbow to the outside of the torso.
    lateral = Vector((sign, 0, 0))
    outside = (lateral - axis * lateral.dot(axis)).normalized()
    limit = min(0.22, (centre + outside * radius).x * sign)
    if elbow.x * sign < limit - 0.001:
        lo, hi = 0.0, 1.0
        for _ in range(10):
            mid = (lo + hi) / 2
            trial = centre + outward.lerp(outside, mid).normalized() * radius
            if trial.x * sign < limit - 0.001:
                lo = mid
            else:
                hi = mid
        elbow = centre + outward.lerp(outside, hi).normalized() * radius

    def aim(bone, start, end, local, guide):
        q = (guide @ local).rotation_difference((end - start).normalized()) @ guide
        return frame(q, start)

    parent_delta = shoulder.to_quaternion() @ upper.parent.matrix_local.to_quaternion().inverted()
    ua = aim(upper, origin, elbow, Vector((0, 1, 0)), parent_delta @ upper.matrix_local.to_quaternion())
    guide = ua.to_quaternion() @ upper.matrix_local.to_quaternion().inverted()
    lower_guide = guide @ lower.matrix_local.to_quaternion()
    if wrist_rotation is not None:
        lower_guide = (
            wrist_rotation @ hand.matrix_local.to_quaternion().inverted() @ lower.matrix_local.to_quaternion()
        )
    la = aim(lower, elbow, origin + axis * distance, distal, lower_guide)
    wrist = la @ lower.matrix_local.inverted() @ hand.matrix_local
    if wrist_rotation is not None:
        wrist = frame(wrist_rotation, wrist.translation)
    world.update({upper.name: ua, lower.name: la, hand.name: wrist})
    return wrist @ palm


def prop_at(key, grip_height, centre=None):
    rotation = weapon_axes(*key[3:])
    point = TO_BLENDER @ Vector(key[:3]) if centre is None else centre
    return frame(rotation, point - rotation @ Vector((0, 0, grip_height)))


def prop_rotation(name, axes):
    if name == "sword":
        # This mesh has the pommel at +Y in glTF, with the blade extending toward -Y.
        return axes @ Quaternion((1, 0, 0), pi)
    if name in ("saber", "guandao"):
        # The cutting edge faces +Y in the mesh. Roll it toward the cut
        # without reversing the weapon along its shaft or turning the wrist.
        return axes @ Quaternion(UP, pi)
    return axes


def wrist_for_weapon(side, name, axes):
    palm, shaft, distal, _ = palm_frame(name, side)
    mount = Matrix((Vector((-1, 0, 0)), -distal, shaft)).transposed().to_quaternion()
    if name == "shield":
        mount = Matrix((-distal, Vector((1, 0, 0)), shaft)).transposed().to_quaternion()
    return palm, axes @ mount.inverted()


def grasp_weapon(arm, world, side, name, key, handle=None, *, tucked=False):
    axes = weapon_axes(*key[3:])
    palm, wrist = wrist_for_weapon(side, name, axes)
    centre = solve_hand(arm, world, side, TO_BLENDER @ Vector(key[:3]), wrist, palm, tucked=tucked)
    rotation = prop_rotation(name, axes)
    return frame(rotation, centre - rotation @ (HANDLE[name] if handle is None else handle))


def resting_prop(name, ground, side):
    # Lay flat along the side visible in the first ground sprite. Height is set
    # from the lowest transformed vertex of the actual prop, including the blade.
    heading = {
        "staff": -16,
        "guandao": 24,
        "sword": -32,
        "halberd": -38,
        "spear": 36,
        "crossbow": 65,
        "saber": 48,
        "shield": -14,
        "axe_1": -39,
        "axe_2": 41,
    }[name]
    rotation = prop_rotation(name, weapon_axes(heading, 0))
    if name.startswith("axe") or name in ("saber", "halberd", "guandao", "sword"):
        rotation = rotation @ Quaternion(UP, pi / 2)
    p = Vector((side * (0.60 if name != "shield" else 0.66), 0.40, 0))
    z = ground @ np.array(rotation.to_matrix())[2]
    p.z = 0.008 - float(z.min())
    if name == "crossbow":
        p.y += 0.20
    return frame(rotation, p)


def uses_support(unit, action):
    if unit.primary in ("sword", "staff"):
        return False
    if action.startswith("idle"):
        group = 17 if action == "idle" else int(action.removeprefix("idle_alt"))
        return IDLES[unit.source][group - 17][1] in ("guard", "carry", "level", "tilt")
    return action in ("walk", "attack", "mounted_attack", "mounted_idle") or "lift" in action


def free_hand_contact(arm, world, side, body, action):
    """Place the empty palm just short of full reach beside the moving shoulder."""
    bones = arm.data.bones
    upper, lower, hand = [bones[side + part] for part in ("UpperArm", "LowerArm", "Hand")]
    shoulder = upper.parent
    origin = world[shoulder.name] @ (shoulder.matrix_local.inverted() @ upper.head_local)
    opposite_foot = body.right_foot if side == "Left" else body.left_foot
    swing = 0.78 * opposite_foot[2] if action == "walk" else 0.0
    sign = 1 if side == "Left" else -1
    direction = Vector((0.18 * sign, -0.09 - swing, -1)).normalized()
    reach = upper.length + lower.length + hand.length * 0.60
    return origin + direction * (reach * 0.976)


def motion_state(arm, unit, body, primary, secondary, relaxation, action):
    world = set_pose(arm, body, IDENTITY)
    main = unit.primary
    carrying = action.startswith("idle") or action == "walk"
    if action in ("attack", "mounted_attack") and main in ("crossbow", "spear", "halberd"):
        for name, fraction in (("Neck", 0.36), ("Head", 0.84)):
            turn = Quaternion(UP, radians(primary[3] * fraction))
            world[name] = frame(turn @ world[name].to_quaternion(), world[name].translation)
    two_handed = main == "crossbow" or (
        main == "halberd" and action in ("attack", "mounted_attack", "mounted_idle")
    )
    grip = TO_BLENDER @ Vector(primary[:3])
    general = unit.source in IDLES
    if general:
        two_handed = uses_support(unit, action)
        if two_handed:
            # Keep the support-side elbow ahead of the breastplate even with a vertical shaft.
            x, y, z, yaw, pitch = primary
            upright = max(0, sin(radians(pitch)))
            primary = (x + 0.15 * upright, y - 0.075 * upright, max(z, 0.30) + 0.045 * upright, yaw, pitch)
            if main == "guandao" and action in ("attack", "mounted_attack"):
                # The overhand cut crosses a deep shoulder guard at its apex.
                x, y, z, yaw, pitch = primary
                primary = (x + 0.03, y - 0.035, z + 0.11, yaw, min(pitch, 88))
            grip = TO_BLENDER @ Vector(primary[:3])
    if two_handed:
        shaft = weapon_axes(*primary[3:]) @ UP
        spacing = 0.235 if main == "crossbow" else 0.29
        # Keep both palms in reach as the body lunges. In grip space each
        # shoulder defines a sphere, offset by its contact on the shaft.
        for _ in range(10 if general else 3):
            for side, gap in (("Left", spacing), ("Right", 0)):
                bones = arm.data.bones
                base = bones[side + "Shoulder"]
                upper = bones[side + "UpperArm"]
                centre = world[base.name] @ (base.matrix_local.inverted() @ upper.head_local) - shaft * gap
                radius = upper.length + bones[side + "LowerArm"].length + bones[side + "Hand"].length * 0.48
                if general:
                    palm, wrist = wrist_for_weapon(side, main, weapon_axes(*primary[3:]))
                    centre += wrist @ palm
                    radius = upper.length + bones[side + "LowerArm"].length - 0.001
                ray = grip - centre
                if ray.length > radius:
                    grip = centre + ray.normalized() * radius
    if general:
        primary = (*(TO_BLENDER.inverted() @ grip), *primary[3:])
        handle = GENERAL_HANDLES[main]
        primary_prop = grasp_weapon(arm, world, unit.primary_side, main, primary, handle)
        right = primary_prop @ handle
    elif main in HANDLE:
        primary_prop = grasp_weapon(arm, world, "Right", main, primary)
    else:
        right = solve_hand(arm, world, "Right", grip, tucked=main == "halberd" and carrying)
        primary_prop = prop_at(primary, GRIP_HEIGHT[main], right)
    props = {main: primary_prop}
    if two_handed:
        distance = spacing
        bones = arm.data.bones
        shoulder = world["LeftShoulder"] @ (
            bones["LeftShoulder"].matrix_local.inverted() @ bones["LeftUpperArm"].head_local
        )
        reach = bones["LeftUpperArm"].length + bones["LeftLowerArm"].length + bones["LeftHand"].length * 0.56
        if general:
            palm, wrist = wrist_for_weapon("Left", main, weapon_axes(*primary[3:]))
            shoulder += wrist @ palm
            reach = bones["LeftUpperArm"].length + bones["LeftLowerArm"].length - 0.001
        shaft = primary_prop.to_3x3().col[2].normalized()
        along = (shoulder - right).dot(shaft)
        gap = (right + along * shaft - shoulder).length
        span = sqrt(max(0, reach**2 - gap**2))
        distance = min(max(distance, along - span), along + span)
        support = right + distance * shaft
        if general:
            # Align the support palm with the shaft already positioned by the main hand.
            support_key = (*(TO_BLENDER.inverted() @ support), *primary[3:])
            grasp_weapon(arm, world, "Left", main, support_key, GENERAL_HANDLES[main])
        else:
            solve_hand(arm, world, "Left", support)
    elif unit.secondary:
        if main == "saber":
            pitch = secondary[4] if action == "mounted_attack" else 83
            props["shield"] = grasp_weapon(arm, world, "Left", "shield", (*secondary[:4], pitch), tucked=carrying)
        elif unit.secondary == "shield":
            left = solve_hand(arm, world, "Left", TO_BLENDER @ Vector(secondary[:3]), tucked=carrying)
            rotation = weapon_axes(76, secondary[4] if action == "mounted_attack" else 83)
            props["shield"] = frame(rotation, left - rotation @ Vector((0, 0.068, 0.50)))
        else:
            props["axe_2"] = grasp_weapon(arm, world, "Left", unit.secondary, secondary)
    else:
        side = unit.support_side
        contact = TO_BLENDER @ Vector(secondary[:3])
        if relaxation:
            contact = contact.lerp(free_hand_contact(arm, world, side, body, action), relaxation)
        solve_hand(arm, world, side, contact, tucked=True)
    return world, props


def clip_list(unit):
    general = unit.source in IDLES
    ids = [("idle", IDLES[unit.source][0][0] if general else "持械待机", 17, True)]
    for group in unit.alternate_idles:
        label = IDLES[unit.source][group - 17][0] if general else IDLE_LABELS[unit.primary][group]
        ids.append((f"idle_alt{group}", label, group, True))
    clips = ids + [
        ("walk", "持械步行", 0, True),
        ("attack", unit.attack, 25, False),
        ("mounted_idle", "骑姿持械", 9, True),
        ("mounted_attack", "骑姿" + unit.attack, 33, False),
    ]
    for i, (name, label) in enumerate(SPECIALS.get(unit.source, ())):
        clips.append((name, label, 49 + 8 * i, False))
    clips.sort(key=lambda clip: clip[0].startswith("mounted"))
    return clips + [
        ("hit", "后仰姿势", 41, False),
        ("death", "倒地", 41, False),
    ]


def read_source(folder, unit):
    groups = json.loads((folder / "帧组索引.json").read_text(encoding="utf8"))["groups"]
    expected = 49 + 8 * len(SPECIALS.get(unit.source, ()))
    if len(groups) != expected or any(
        not (folder / f["file"]).is_file() for g in groups for f in g["frames"]
    ):
        raise ValueError(f"Incomplete directional reference in {folder}")
    return groups


def tracks_for_source(unit, action, frames, loop):
    ticks = 0
    keys = []
    times = []
    ids = list(dict.fromkeys(f["file"] for f in frames))
    for f in frames:
        i = ids.index(f["file"])
        state = armed_pose(unit, action, i, len(ids))
        keys.append((ticks, state))
        times.append(ticks / FPS)
        hold = f["raw_fields"][1]
        if hold > 10:
            keys.append((ticks + hold - 4, state))
        ticks += hold
    keys.append((ticks, keys[0][1] if loop else keys[-1][1]))
    return keys, times


def tracks_for_native_timing(unit, action, loop):
    sequence = SEQUENCES.get(unit.source, {}).get(action)
    if sequence:
        count = len(sequence.split())
    elif action in ("attack", "mounted_attack"):
        count = len((MOUNT_ATTACK if action.startswith("mounted") else ATTACK)[unit.primary])
    else:
        count = {"walk": 8, "hit": 1}.get(action, 6)
    step = 3 if action == "walk" else 12 if loop else 5
    keys = [(i * step, armed_pose(unit, action, i, count)) for i in range(count)]
    times = [tick / FPS for tick, _ in keys]
    keys.append((count * step, keys[0][1] if loop else keys[-1][1]))
    return keys, times


def blend_state(a, b, t):
    body = a[0]
    values = {}
    for field in ("hips", "left_foot", "right_foot"):
        values[field] = tuple(Vector(getattr(body, field)).lerp(Vector(getattr(b[0], field)), t))
    for field in ("turn", "lean"):
        values[field] = getattr(body, field) * (1 - t) + getattr(b[0], field) * t
    lerp = lambda p, q: tuple(x * (1 - t) + y * t for x, y in zip(p, q))
    relaxation = a[3] * (1 - t) + b[3] * t
    return replace(body, **values), lerp(a[1], b[1]), lerp(a[2], b[2]), relaxation


def fall_motion(arm, unit, landings):
    start = motion_state(arm, unit, *armed_pose(unit, "idle", 0, 4), "idle")
    hit = motion_state(arm, unit, *armed_pose(unit, "hit", 0, 1), "hit")
    release = {}
    result = [(0, *start), (4, *hit)]
    for tick, pose in falling_keys()[2:]:
        pitch, roll = pose.fall_angles
        roll = roll + FALL_ROLL[unit.primary] * min((tick - 4) / 14, 1)
        settle = min(max((tick - 10) / 8, 0), 1)
        # Back armour, helmet depth and boot length differ between the meshes.
        extra_pitch, hip_drop, ankle_lift = {
            "staff": (16, 0.042, 0.024),
            "guandao": (12, 0.040, 0.036),
            "sword": (18, 0.063, 0.028),
            "crossbow": (-1, 0.006, 0.012),
            "halberd": (11, 0.034, 0.009),
            "spear": (10, 0.035, 0.029),
            "saber": (11, 0.034, 0.008),
            "axe_1": (13, 0.036, 0.026),
        }[unit.primary]

        if unit.source == "攻击武将":
            extra_pitch, hip_drop, ankle_lift = 6, -0.010, 0.014
        boot_offset = Vector((0, ankle_lift * settle, 0))

        pose = replace(
            pose,
            fall_angles=(pitch + extra_pitch * settle, roll),
            heading=0,
            bank=40,
            hips=(pose.hips[0], pose.hips[1] - hip_drop * settle, pose.hips[2]),
            left_foot=tuple(Vector(pose.left_foot) + boot_offset),
            right_foot=tuple(Vector(pose.right_foot) + boot_offset),
        )
        if pose.grounded_hands:
            spread = FALL_ROLL[unit.primary] * 0.004
            pose = replace(
                pose,
                grip=(pose.grip[0] + spread, *pose.grip[1:]),
                free_hand=(pose.free_hand[0], pose.free_hand[1], pose.free_hand[2] + spread),
            )
        if unit.source in IDLES and tick >= 15:
            # The first ground group sets the final spread of boots and arms.
            left, right, elbows = {
                "异人武将": (0.22, -0.13, 0.12),
                "攻击武将": (0.30, -0.24, 0.14),
                "防御武将": (0.18, -0.16, 0.09),
                "智力武将": (0.15, -0.12, 0.17),
            }[unit.source]
            pose = replace(
                pose,
                left_foot=(left, *pose.left_foot[1:]),
                right_foot=(right, *pose.right_foot[1:]),
                grip=(pose.grip[0] - elbows, *pose.grip[1:]),
                free_hand=(pose.free_hand[0] + elbows, pose.free_hand[1], pose.free_hand[2] + 0.20),
            )
        world = set_pose(arm, pose, IDENTITY)
        if unit.source in IDLES and tick >= 8:
            for side, sign in (("Left", 1), ("Right", -1)):
                hand = arm.data.bones[side + "Hand"]
                palm = Vector((0.014 * sign, hand.length * 0.61, 0))
                contact = world[hand.name] @ palm
                contact.x = sign * max(0.50, sign * contact.x)
                solve_hand(arm, world, side, contact)
        if unit.secondary == "shield" and unit.primary == "spear" and tick in (12, 15):
            solve_hand(
                arm, world, "Left", Vector((0.46, 0.50 if tick == 12 else 0.64, 0.62 if tick == 12 else 0.23))
            )
        props = {}
        for name, original in hit[1].items():
            hand = unit.weapon_side(name) + "Hand"
            held = world[hand] @ hit[0][hand].inverted() @ original
            if tick == 12:
                release[name] = held
            if tick > 12:
                t = min((tick - 12) / 10, 1)
                held = release[name].lerp(landings[name], t)
                held.translation.z += 0.13 * sin(pi * t)
            props[name] = held
        result.append((tick, world, props))
    return result


def floor_shapes(arm, body, fall):
    """Let low sections of capes and long sleeves settle on the floor during the fall."""
    bones = list(arm.data.bones)
    indices = {bone.name: i for i, bone in enumerate(bones)}
    vertices = list(body.data.vertices)
    points = np.array([(*v.co, 1.0) for v in vertices])
    # Fixed four-influence skin, matching the exported glTF.
    joints = np.zeros((len(points), 4), dtype=int)
    weights = np.zeros((len(points), 4))
    for v in vertices:
        for slot, group in enumerate(v.groups):
            joints[v.index, slot] = indices[body.vertex_groups[group.group].name]
            weights[v.index, slot] = group.weight
    weights /= weights.sum(axis=1, keepdims=True)
    shapes = {}
    for tick, world, _ in fall:
        if tick < 12 or tick > 27:
            continue
        transforms = np.array([np.array(world[b.name] @ b.matrix_local.inverted()) for b in bones])
        skin = np.einsum("vi,vijk->vjk", weights, transforms[joints])
        height = np.einsum("vi,vi->v", skin[:, 2], points)
        low = np.flatnonzero(height < 0.006)
        if not len(low):
            continue
        shape = body.shape_key_add(name=f"GroundContact{tick}", from_mix=False)
        for i in low:
            push = np.linalg.solve(skin[i, :3, :3], [0, 0, 0.006 - height[i]])
            shape.data[int(i)].co = points[i, :3] + push
        shapes[tick] = shape
    return shapes


def local_matrices(arm, world):
    local = {}
    for b in arm.data.bones:
        rest = b.matrix_local
        posed = world[b.name]
        if b.parent:
            rest = b.parent.matrix_local.inverted() @ rest
            posed = world[b.parent.name].inverted() @ posed
        local[b.name] = rest.inverted() @ posed
    return local


def keys_transform(owner, mat, tick, previous, position=True):
    rot = mat.to_quaternion()
    if owner.name in previous:
        rot.make_compatible(previous[owner.name])
    previous[owner.name] = rot.copy()
    owner.rotation_mode = "QUATERNION"
    owner.rotation_quaternion = rot
    owner.keyframe_insert(data_path="rotation_quaternion", frame=tick)
    if position:
        owner.location = mat.translation
        owner.keyframe_insert(data_path="location", frame=tick)


def geometry(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + size])
    prim = doc["meshes"][0]["primitives"][0]
    a = doc["accessors"][prim["attributes"]["POSITION"]]
    view = doc["bufferViews"][a["bufferView"]]
    points = np.frombuffer(
        raw,
        dtype="<f4",
        count=a["count"] * 3,
        offset=size + 28 + view.get("byteOffset", 0) + a.get("byteOffset", 0),
    ).reshape(-1, 3)
    return points @ np.array(TO_BLENDER).T


def build(unit_id, native_timing=False):
    unit = UNITS[unit_id]
    folder = ASSETS / unit_id
    if not native_timing:
        groups = read_source(SPRITES / "角色动画" / unit.source, unit)
        corpse = json.loads((GROUND / "帧组索引.json").read_text(encoding="utf8"))["groups"][unit.corpse][
            "frames"
        ][0]["file"]
        if not (GROUND / corpse).is_file():
            raise FileNotFoundError(corpse)
    arm, body = rig_unit(folder)
    bpy.context.scene.render.fps = FPS
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
    props, anchors, landings = {}, {}, {}
    for name in filter(None, (unit.primary, unit.secondary)):
        anchor = bpy.data.objects.new(name.title() + "Anchor", None)
        bpy.context.collection.objects.link(anchor)
        anchor.parent = arm
        anchor.parent_type = "BONE"
        anchor.parent_bone = unit.weapon_side(name) + "Hand"
        props[name] = {"file": name + ".glb", "anchor": anchor.name}
        if name == "shield" and unit.primary == "saber" and not native_timing:
            props[name]["file"] = "shield_with_grip.tscn"
        anchors[name] = anchor
        landings[name] = resting_prop(
            name, geometry(folder / (name + ".glb")), -1 if unit.weapon_side(name) == "Right" else 1
        )
    bolt = None
    if unit.primary == "crossbow":
        quiver = json.loads((ASSETS / "archer/archer.json").read_text(encoding="utf8"))["props"]["Quiver"]
        props["Quiver"] = {**quiver, "file": "../archer/quiver.glb"}
        bolt = add_arrow()
        bolt.name = "Bolt"
        bolt.parent = anchors["crossbow"]
        bolt.location = (0, -0.042, 0.22)
        bolt.rotation_euler.y = pi / 2
        props["Bolt"] = {}
    fall = fall_motion(arm, unit, landings)
    ground_shapes = floor_shapes(arm, body, fall) if unit.source in IDLES else {}
    actions = []
    for name, label, group, loop in clip_list(unit):
        owners = [arm, *anchors.values(), body.data.shape_keys]
        if bolt:
            owners.append(bolt)
        for owner in owners:
            owner.animation_data_create().action = bpy.data.actions.new(name + "_" + owner.name)
        previous = {}
        reference = f"{unit.source} · 骨骼动画"
        if not native_timing:
            frames = groups[group]["frames"]
            reference = f"{unit.source} · 第 {group} 组 · {frames[0]['file']}"
        if name == "death":
            samples = fall
            times = [i / FPS for i in range(samples[-1][0] + 1)]
            if not native_timing:
                reference += f" · 地面尸体第 {unit.corpse} 组 {corpse}"
        else:
            if native_timing:
                keys, times = tracks_for_native_timing(unit, name, loop)
            else:
                keys, times = tracks_for_source(unit, name, frames, loop)
            samples = []
            for (t0, a), (t1, b) in itertools.pairwise(keys):
                # Static source holds only need their endpoints keyed.
                for t in [t0] if a == b else range(t0, t1):
                    state = blend_state(a, b, (t - t0) / (t1 - t0))
                    samples.append((t, *motion_state(arm, unit, *state, name)))
            samples.append((keys[-1][0], *motion_state(arm, unit, *keys[-1][1], name)))
        for tick, world, matrices in samples:
            for bn, mat in local_matrices(arm, world).items():
                keys_transform(arm.pose.bones[bn], mat, tick, previous, bn == "Hips")
            for prop, mat in matrices.items():
                anchor = anchors[prop]
                hand = arm.data.bones[anchor.parent_bone]
                tail = Matrix.Translation((0, -hand.length, 0))
                local = tail @ world[hand.name].inverted() @ mat
                keys_transform(anchor, local, tick, previous)
            if name == "death" or tick == 0:
                for shape_tick, shape in ground_shapes.items():
                    shape.value = float(name == "death" and shape_tick == min(27, tick))
                    shape.keyframe_insert(data_path="value", frame=tick)
            for side in ("Right", "Left"):
                grip = body.data.shape_keys.key_blocks[side + "Grip"]
                gripping = (
                    side == "Right"
                    or unit.secondary
                    or unit.primary == "crossbow"
                    or name in ("mounted_idle", "mounted_attack", "attack")
                )
                if unit.source in IDLES:
                    gripping = side == unit.primary_side or uses_support(unit, name)
                grip.value = (1 if gripping else 0.20) * (
                    max(0.12, 1 - (tick - 12) / 8) if name == "death" and tick > 12 else 1
                )
                grip.keyframe_insert(data_path="value", frame=tick)
            if bolt:
                fired = name in ("attack", "mounted_attack") and tick >= round(times[3] * FPS)
                bolt.scale = (0.001,) * 3 if fired or name == "death" else (0.70,) * 3
                bolt.keyframe_insert(data_path="scale", frame=tick)
        if name == "death":
            # Once released, keep props on their own trajectory even between
            # the sparse body poses. The mount itself stays parented to the hand.
            released = next(matrices for t, _, matrices in samples if t == 12)
            for tick in range(13, samples[-1][0] + 1):
                bpy.context.scene.frame_set(tick)
                for prop, anchor in anchors.items():
                    hand = arm.pose.bones[anchor.parent_bone]
                    t = min((tick - 12) / 10, 1)
                    dropped = released[prop].lerp(landings[prop], t)
                    dropped.translation.z += 0.13 * sin(pi * t)
                    local = Matrix.Translation((0, -hand.length, 0)) @ hand.matrix.inverted() @ dropped
                    keys_transform(anchor, local, tick, previous)
        for owner in owners:
            stash(owner, name)
        actions.append(
            dict(
                name=name,
                label=label,
                reference=reference,
                duration=samples[-1][0] / FPS,
                frames=len(times),
                frame_times=times,
                frame_step=1 / FPS,
                loop=loop,
                direction=7,
                section="骑姿" if name.startswith("mounted") else "受击与倒地" if group == 41 else "步战",
                props=list(props),
                **({"missing_props": ["坐骑"]} if name.startswith("mounted") else {}),
            )
        )
    model = unit_id + "_rigged.glb"
    export_properties = bpy.ops.export_scene.gltf.get_rna_type().properties
    merge_tracks = "export_merge_animation" in export_properties
    bpy.ops.export_scene.gltf(
        filepath=str(folder / model),
        export_format="GLB",
        export_animation_mode="ACTIONS" if ground_shapes and merge_tracks else "NLA_TRACKS",
        **({"export_merge_animation": "NLA_TRACK"} if merge_tracks else {}),
        export_frame_range=False,
        export_optimize_animation_keep_anim_object=True,
        export_all_influences=False,
    )
    (folder / (unit_id + ".json")).write_text(
        json.dumps(
            {"model": model, "actions": actions, "props": props, "extra_animation_library": "dg_common.res"},
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf8",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native-timing", action="store_true", help="Bake authored poses without sprite references")
    parser.add_argument("units", nargs="*", metavar="UNIT")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else [])
    for target in args.units or UNITS:
        build(target, args.native_timing)
