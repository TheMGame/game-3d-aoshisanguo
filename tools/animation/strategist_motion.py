"""智力武将. Wrist targets in metres (left, up, forward), angles in degrees."""

from dataclasses import replace
from itertools import accumulate
from math import cos, pi, radians, sin

import bmesh
import bpy
import numpy as np
from archer_native import FPS, UP, Pose, mounted_pose
from mathutils import Matrix, Quaternion, Vector

SCALE = 0.88
# Weapon-side wrist, blade yaw/elevation, free palm, shoulder turn, lean, hip height/depth.
# Groups 25–32: gather behind the right shoulder, lead with the elbow, cut past the knee.
GUARD = (-0.29, 1.10, 0.33, -6, 73, 0.30, 1.01, 0.15, -7, 2, 0.894, -0.095)
ATTACK = [
    GUARD,
    (-0.37, 1.43, 0.29, -14, 98, 0.32, 1.05, 0.18, -18, -3, 0.888, -0.13),
    (-0.47, 1.60, 0.03, 12, 157, 0.34, 1.12, 0.22, -32, -6, 0.899, -0.15),
    (-0.48, 1.72, 0.05, 22, 132, 0.36, 1.11, 0.20, -24, -4, 0.896, -0.12),
    (-0.43, 1.64, 0.32, -12, 91, 0.37, 1.06, 0.10, -4, 4, 0.870, -0.065),
    (-0.34, 1.25, 0.69, -8, 30, 0.36, 0.98, 0.00, 20, 13, 0.844, -0.012),
    (-0.14, 0.90, 0.56, 12, -27, 0.35, 0.96, -0.06, 32, 18, 0.835, 0.018),
]
REINS = (0.16, 1.091, 0.285)
RIDE = (-0.26, 1.22, 0.36, -8, 78, *REINS, -6, 3, 0.99, -0.06)
MOUNTED_ATTACK = [
    RIDE,
    (-0.45, 1.63, 0.17, 9, 126, *REINS, -22, -4, 1.00, -0.07),
    (-0.46, 1.48, 0.49, -14, 54, *REINS, -8, 6, 0.99, -0.055),
    (-0.39, 1.00, 0.48, -15, -22, *REINS, 19, 21, 0.97, -0.03),
    (-0.37, 1.15, 0.57, -14, 24, *REINS, 12, 14, 0.97, -0.04),
    (-0.29, 1.21, 0.41, -10, 69, *REINS, -2, 5, 0.99, -0.055),
]
RAISE = [
    (-0.29, 1.04, 0.32, -12, 39, 0.29, 1.01, 0.14, -10, 3, 0.901, -0.095),
    (-0.33, 1.42, 0.49, -9, 61, 0.32, 1.00, 0.13, -2, 1, 0.899, -0.085),
    (-0.34, 1.83, 0.19, 12, 112, 0.32, 0.94, 0.07, 10, -4, 0.919, -0.095),
]
RECOIL = (-0.68, 1.34, 0.04, -14, 81, 0.64, 1.51, 0.06, -10, -30, 0.835, -0.156)
COMBAT = {"attack": ATTACK, "mounted_attack": MOUNTED_ATTACK, "sword_raise": RAISE, "mounted_sword_raise": RAISE}


def sheathed(action):
    return action.startswith("idle") or action in ("walk", "mounted_idle")


def equipment(action):
    return ["scabbard", "sheathed_sword" if sheathed(action) else "sword"]


def subdivide_front(mesh):
    # The gold-bordered panel had triangles spanning both the thigh and shin.
    # Add bend lines to the panel and its lining, preserving the baked UVs.
    for _ in range(3):
        edges = [
            e
            for e in mesh.edges
            if e.calc_length() > 0.105
            and all(0.08 < v.co.z < 0.96 and v.co.y < -0.085 and abs(v.co.x) < 0.28 for v in e.verts)
        ]
        if not edges:
            break
        bmesh.ops.subdivide_edges(mesh, edges=edges, cuts=1, use_grid_fill=True)
        bmesh.ops.triangulate(mesh, faces=[f for f in mesh.faces if len(f.verts) > 3])


def fit_robe(verts, bones, weights):
    """Separate wide cuffs from the skirt and keep the central panel continuous."""
    index = {bone.name: i for i, bone in enumerate(bones)}
    x, _, z = verts.T
    for side, sign in (("Left", 1), ("Right", -1)):
        # The broad sleeve extends past the waist. Its inside edge is nearer
        # the thigh than the wrist, but should never follow the leg.
        mask = (sign * x > 0.285) & (z > 0.75) & (z < 1.135)
        wrist = index[side + "Hand"]
        rest = np.array(bones[wrist].matrix_local)
        u, v, w = ((verts[mask] - rest[:3, 3]) @ rest[:3, :3]).T
        hand = np.clip((v + 0.044) / 0.074, 0, 1) * np.clip((0.093 - np.hypot(u, w)) / 0.018, 0, 1)
        arm = np.clip((-v - 0.173) / 0.155, 0, 1)
        weights[:, mask] = 0
        weights[wrist, mask] = hand
        weights[index[side + "LowerArm"], mask] = 1 - hand - arm
        weights[index[side + "UpperArm"], mask] = arm

    # The front overlap, embroidery and lining must bend by the same amount
    # across their separate surfaces. Leave the boots on the original skin.
    hem = (z > 0.095) & ((z < 0.75) | ((z < 0.80) & (np.abs(x) < 0.26)))
    left = 0.5 + 0.47 * np.tanh(x[hem] / 0.18)
    thigh = np.clip((z[hem] - 0.28) / 0.32, 0, 1)
    panel = np.clip((0.23 - np.abs(x[hem])) / 0.105, 0, 1) * np.clip((-0.06 - verts[hem, 1]) / 0.055, 0, 1)
    amount = 0.78 + 0.22 * panel
    weights[:, hem] *= 1 - amount
    for side, influence in (("Left", left), ("Right", 1 - left)):
        weights[index[side + "UpperLeg"], hem] += amount * influence * thigh
        weights[index[side + "LowerLeg"], hem] += amount * influence * (1 - thigh)


def tracks(action, ticks):
    return [(t, sample(action, t, ticks)) for t in range(ticks[-1] + 1)], [t / FPS for t in ticks[:-1]]


def native_ticks(action):
    if action.startswith("idle"):
        if action in ("idle_alt18", "idle_alt19", "idle_alt20"):
            holds = [4]
        else:
            holds = [50] + [4] * 7 if action in ("idle_alt22", "idle_alt23", "idle_alt24") else [80, 4]
    else:
        holds = {
            "walk": [2] * 8,
            "mounted_idle": [4] * 7,
            "attack": [4, 3, 3, 3, 3, 3, 4],
            "mounted_attack": [5, 3, 3, 3, 3, 5],
            "hit": [4],
        }.get(action, [6, 6, 20])
    return [0, *accumulate(holds)]


def _walk(phase):
    # Right foot contacts on drawing 3, left on 7. Travel backwards at constant
    # velocity under load. On the return swing the toe clears the robe hem.
    def ankle(side):
        p = (phase + side * 0.25) % 1
        swing = max(0, 2 * p - 1)
        stride = 1 - 4 * p + 4 * swing * swing * (3 - 2 * swing)
        return side * 0.116, 0.100 + 0.094 * sin(pi * swing) ** 2, 0.191 * stride - 0.018

    step = sin(2 * pi * phase)
    lift = cos(4 * pi * phase)
    hips = (0.027 * cos(2 * pi * phase), 0.897 + 0.017 * lift, -0.102)
    body = Pose(hips=hips, turn=-2 - 8 * step, lean=5 - 1.3 * lift, left_foot=ankle(1), right_foot=ankle(-1))
    wrist = (-0.317, 0.832 + 0.075 * step**2 - 0.108 * step, 0.115 - 0.273 * step)
    return body, wrist, ()


def _idle(action, tick, ticks):
    phase = tick / ticks[-1]
    breath = 0.5 - 0.5 * cos(2 * pi * phase) if ticks[-1] > 10 else 0
    # The lateral views show a small acknowledgement. In the front views
    # the white cuff crosses the chest twice, after a long still hold.
    if action in ("idle", "idle_alt21"):
        centre = ticks[1]
        width = min(12, centre) if tick < centre else ticks[-1] - centre
        gesture = 0.5 + 0.5 * cos(pi * min(1, abs(tick - centre) / width))
        across = 0.07
    elif action in ("idle_alt22", "idle_alt23", "idle_alt24"):
        start = ticks[1] - (ticks[2] - ticks[1])
        gesture = sin(2 * pi * max(0, tick - start) / (ticks[-1] - start)) ** 2
        across = 0.29
    else:
        gesture = across = 0
    body = Pose(
        hips=(0.006 * breath, 0.913 + 0.005 * breath, -0.097),
        turn=-4 + 10 * gesture,
        lean=2 - 1.5 * breath + 2 * gesture,
        left_foot=(0.131, 0.100, 0.05),
        right_foot=(-0.135, 0.100, -0.084),
    )
    wrist = (
        -0.295 + across * gesture**1.6,
        0.834 + 0.008 * breath + 0.438 * gesture,
        0.107 + 0.263 * sin(gesture * pi * 0.64),
    )
    return body, wrist, ()


def _combat(action, tick, ticks):
    riding = action.startswith("mounted")
    if action == "hit":
        rows = [GUARD, RECOIL, RECOIL]
        ticks = [0, ticks[-1] * 0.75, ticks[-1]]
    else:
        rows = COMBAT[action]
        if len(rows) != len(ticks) - 1:
            raise ValueError(f"Unexpected drawing count for {action}")
        # Let the arm start its recovery during the last drawing so consecutive
        # strikes don't snap straight from full extension back to guard.
        end = {
            "mounted_attack": RIDE,
            "attack": (-0.20, 0.996, 0.513, 4, -9, 0.33, 0.97, 0.04, 21, 12, 0.86, -0.024),
        }
        rows = rows + [end.get(action, rows[-1])]
    # Monotone cubic through each drawing. The shoulder leads the blade without
    # stopping on each key or swinging beyond the high and low extremes.
    i = next((i for i, end in enumerate(ticks[1:]) if tick <= end), len(rows) - 2)
    t = (tick - ticks[i]) / (ticks[i + 1] - ticks[i])

    def slope(a, b):
        return 2 * a * b / (a + b) if a * b > 0 else 0

    def curve(a, b, c, d):
        return (
            b
            + t * t * (3 - 2 * t) * (c - b)
            + t * (1 - t) * ((1 - t) * slope(b - a, c - b) - t * slope(c - b, d - c))
        )

    row = [curve(*v) for v in zip(rows[max(i - 1, 0)], rows[i], rows[i + 1], rows[min(i + 2, len(rows) - 1)])]
    turn, lean, height, depth = row[8:]
    if riding:
        if action.endswith("raise"):
            row[1] += 0.08
            row[5:8] = REINS
            height, depth = 0.99, -0.06
        body = mounted_pose()
    elif action == "attack":
        body = Pose(left_foot=(0.155, 0.100, 0.158), right_foot=(-0.161, 0.100, -0.172))
    else:
        body = Pose(left_foot=(0.14, 0.100, 0.060), right_foot=(-0.14, 0.100, -0.093))
    body = replace(body, hips=(0.001 * turn, height, depth), lean=lean, turn=turn)
    return body, tuple(row[:5]), tuple(row[5:8])


def sample(action, tick, ticks):
    phase = tick / ticks[-1]
    if action.startswith("idle"):
        body, right, left = _idle(action, tick, ticks)
    elif action == "walk":
        body, right, left = _walk(phase)
    elif action == "mounted_idle":
        rise = 0.012 * sin(4 * pi * phase)
        body = replace(mounted_pose(), hips=(0, 0.99 + rise, -0.06), lean=4 + 1.5 * cos(4 * pi * phase), turn=-4)
        right, left = (-0.16, 1.091, 0.285), REINS
    else:
        body, right, left = _combat(action, tick, ticks)
    body = replace(body, arrow=False, heading=body.turn * 0.17, bank=0)
    return body, right, left, 0


def curl(p, centre, shaft, distal):
    """Close the four fingertips over the winding and oppose the thumb."""
    if p.z > 0.035 and p.y < 0.020 and p.x < 0:
        wrap = min(1, (p.z - 0.035) / 0.028)
        return p + Vector((-0.010, 0.061, -0.025)) * wrap
    distance = p.y - 0.039 - 0.12 * p.z
    if distance <= 0:
        return p
    radius = max(0.014, 0.021 + 0.45 * p.x)
    arc = min(3.52, distance / 0.020)
    offset = shaft * (0.85 * (p - centre).dot(shaft)) + distal * (radius * sin(arc))
    bent = centre + offset + Vector((radius * cos(arc), 0, 0))
    return p.lerp(bent, min(1, distance / 0.017))


def elbow_pole(action, wrist):
    if action == "mounted_idle":
        return Vector((-0.85, 0.35, -0.70))
    if action.startswith("idle"):
        return Vector((-0.59, 0.55, -0.80))
    if action not in ("attack", "mounted_attack"):
        return None
    # Carry the elbow forward and outside the body before the wrist descends.
    if action == "mounted_attack":
        extend = min(1, max(0, (95 - wrist[4]) / 80))
        return Vector((-0.28, 0.75, -0.8)).lerp(Vector((-0.70, -0.25, 0.58)), extend)
    extend = min(1, max(0, (76 - wrist[4]) / 65))
    return Vector((-0.28, 0.75, -0.80)).lerp(Vector((-0.86, -0.56, 0.12)), extend)


def drape_sleeves(world, action):
    # The low corner of each cuff lies on the inner side of the bind arm.
    # Roll it below the forearm without moving the palm or the sword.
    left = 48 if action.startswith("idle") or action == "walk" else 26
    right = -32 if sheathed(action) or action == "mounted_sword_raise" else 0
    for side, roll in (("Left", left), ("Right", right)):
        name = side + "LowerArm"
        world[name] = world[name] @ Matrix.Rotation(radians(roll), 4, "Y")


def align_grip(world, blade, palm, mount, handle):
    """Keep the grip rigid in the hand. Allow the blade to roll with the arm."""
    lower = world["RightLowerArm"]
    hand = world["RightHand"]
    forearm = (hand.translation - lower.translation).normalized()
    tip = blade @ UP
    # Near extension the two axes can be almost parallel. Keep the normal
    # in the plane of the cut rather than letting the wrist flip through it.
    reference = blade @ Vector((1, 0, 0))
    side = tip.cross(forearm)
    side = (side + reference * max(0, 0.80 - side.dot(reference))).normalized()
    grip = Matrix((side, tip.cross(side), tip)).transposed().to_quaternion()
    rotation = grip @ mount
    # Limit radial/ulnar deviation at the end of the cut. Preserve blade length
    # and contact by rotating the entire hand and sword about the wrist.
    axis = rotation @ Vector((0, 1, 0))
    delta = axis.rotation_difference(forearm)
    if delta.angle > radians(32):
        correction = Quaternion(delta.axis, delta.angle - radians(32))
        rotation = correction @ rotation
        grip = correction @ grip
    local = hand.to_quaternion().inverted() @ lower.to_quaternion()
    guide = rotation @ local
    aligned = (guide @ Vector((0, 1, 0))).rotation_difference(forearm) @ guide
    world["RightLowerArm"] = Matrix.LocRotScale(lower.translation, aligned, None)
    world["RightHand"] = Matrix.LocRotScale(hand.translation, rotation, None)
    weapon = grip @ Quaternion((1, 0, 0), pi)
    centre = world["RightHand"] @ palm
    return Matrix.LocRotScale(centre - weapon @ (SCALE * handle), weapon, None)


def add_scabbard(arm, props):
    belt = bpy.data.objects.new("ScabbardAnchor", None)
    bpy.context.collection.objects.link(belt)
    belt.parent = arm
    belt.parent_type = "BONE"
    belt.parent_bone = "Hips"
    sword = bpy.data.objects.new("SheathedAnchor", None)
    bpy.context.collection.objects.link(sword)
    sword.parent = belt
    sword.location = (0, 0.0015, -0.5843)
    sword.scale = (SCALE,) * 3
    props["scabbard"] = {"file": "scabbard.glb", "anchor": belt.name}
    props["sheathed_sword"] = {"file": "sword.glb", "anchor": sword.name}
    return belt


def belt_mount(arm, fall_tick):
    """Left belt slide, relative to the pelvis bone tail, in Blender space."""
    # The suspension pivots as the body falls, settling along the thigh.
    angle = {0: 57, 4: 57, 8: 34, 12: 6, 15: 8, 18: 21, 21: 20, 27: 24, 39: 24}[fall_tick]
    rest = Matrix.LocRotScale(
        Vector((0.214, -0.138, 1.055)), Quaternion(UP, radians(-9)) @ Quaternion((1, 0, 0), radians(angle)), None
    )
    hip = arm.data.bones["Hips"]
    return Matrix.Translation((0, -hip.length, 0)) @ hip.matrix_local.inverted() @ rest


def scabbard_contact(arm, world):
    pelvis = world["Hips"] @ Matrix.Translation((0, arm.data.bones["Hips"].length, 0))
    return pelvis @ belt_mount(arm, 0) @ Vector((0.035, 0.021, -0.028))
