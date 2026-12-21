"""刀兵. The right hand cuts in an arc while the round shield covers the left ribs."""

from dataclasses import replace
from math import cos, pi, radians, sin

from archer_native import TO_BLENDER, UP, mounted_pose
from mathutils import Quaternion, Vector
from troop_steps import pose_curve, stance, walk_pose

# Wrist positions (left, up, forward), saber heading/elevation, shield heading/
# elevation, chest turn and lean. Angles over 90 carry the blade behind the head.
GUARD = (-0.31, 0.815, 0.105, 8, 12, 0.28, 1.095, 0.237, 56, 87, -12, 4)
# 302708–713: the shield closes toward the centre before the sword comes down.
# The last interval starts the recovery while both feet remain planted.
CUT = [
    (-0.46, 1.52, 0.03, -7, 144, 0.22, 1.14, 0.31, 31, 88, -17, 0),
    (-0.48, 1.56, -0.11, -16, 155, 0.18, 1.18, 0.37, 24, 91, -27, -4),
    (-0.44, 1.58, -0.17, -21, 163, 0.13, 1.23, 0.40, 15, 94, -36, -6),
    (-0.47, 1.62, 0.18, -8, 111, 0.24, 1.18, 0.31, 32, 91, -12, 3),
    (-0.37, 1.15, 0.58, -8, 42, 0.36, 1.10, 0.14, 56, 86, 23, 14),
    (-0.15, 0.79, 0.46, 11, -14, 0.38, 1.08, 0.04, 67, 83, 36, 21),
    (-0.24, 0.84, 0.31, 9, 13, 0.32, 1.08, 0.17, 55, 86, 15, 12),
]
# 302756–760: the shorter mounted stroke sweeps down past the right knee.
RIDE_CUT = [
    (-0.55, 1.46, 0.18, -12, 109, 0.33, 1.18, 0.28, 48, 89, -12, 2),
    (-0.47, 1.67, 0.02, -6, 143, 0.36, 1.21, 0.30, 45, 92, -25, -4),
    (-0.52, 1.58, 0.25, -12, 109, 0.35, 1.23, 0.30, 46, 90, -8, 5),
    (-0.51, 1.15, 0.52, -9, 12, 0.38, 1.19, 0.23, 57, 87, 15, 17),
    (-0.47, 0.95, 0.18, -15, -39, 0.40, 1.19, 0.17, 63, 85, 23, 23),
    (-0.39, 1.06, 0.37, -7, -8, 0.35, 1.17, 0.24, 55, 88, 6, 10),
]
# The recoil opens the shield arm while the saber hand falls back past the hip.
RECOIL = (-0.46, 0.747, -0.24, -18, -5, 0.54, 1.32, 0.02, 61, 107, -13, -28)


def sample(action, tick, ticks):
    phase = tick / ticks[-1]
    body = mounted_pose() if action.startswith("mounted") else stance("swordsman", action)
    if action in ("attack", "mounted_attack"):
        row = pose_curve(CUT if action == "attack" else RIDE_CUT, tick, ticks)
        if action == "attack":
            # Load the rear leg, then transfer weight through the planted lead foot.
            body = replace(body, hips=(row[10] * 0.0007, 0.835 - row[11] * 0.002, -0.034 + row[10] * 0.0018))
    elif action == "hit":
        row = pose_curve([GUARD, RECOIL, RECOIL], tick, [0, ticks[-1] * 0.78, ticks[-1]])
        retreat = (4 - row[11]) / 32
        body = replace(body, hips=(0, 0.866 - 0.068 * retreat, -0.023 - 0.071 * retreat))
    elif action in ("walk", "run"):
        # Drawings 3 and 7 show the high and low extremes. The shield follows
        # the opposite shoulder and stays upright through both footfalls.
        swing = sin(2 * pi * phase)
        body = walk_pose("swordsman", phase, action == "run")
        rise = body.hips[1] - 0.847
        row = (
            -0.321 + 0.026 * swing,
            0.80 + 0.054 * swing**2 + 0.069 * swing + rise,
            0.072 + 0.244 * swing,
            5 + 13 * swing,
            9 + 32 * swing,
            0.288,
            1.082 + rise,
            0.236 - 0.052 * swing,
            54 + 8 * swing,
            87 - 3 * swing,
            -7 + 9 * swing,
            body.lean,
        )
    elif action == "mounted_idle":
        rise = 0.014 * sin(4 * pi * phase)
        body = replace(body, hips=(0, 0.99 + rise, -0.025))
        row = (-0.42, 1.13 + rise, 0.23, -9, 34, 0.36, 1.16 + rise, 0.25, 56, 89, -9, 5)
    else:
        breath = 0.5 - 0.5 * cos(2 * pi * phase)
        # After the long hold the hand dips and returns once per four drawings.
        start = ticks[1] - (ticks[2] - ticks[1])
        cycle = max(0, (tick - start) / (ticks[-1] - start)) * (2 if action == "idle" else 1)
        flick = sin(2 * pi * cycle)
        across = 1.0 if action == "idle_alt18" else 0.0
        row = (
            -0.31,
            0.815 + 0.011 * breath + 0.067 * across,
            0.105 - 0.054 * flick + 0.102 * across,
            8 + 16 * across,
            12 - 12 * flick + 7 * across,
            0.28 - 0.04 * across,
            1.095 + 0.015 * breath,
            0.237 + 0.053 * across + 0.023 * flick,
            56 - 14 * across,
            87,
            -12 - 3 * flick,
            4 - 1.5 * breath,
        )
    body = replace(body, turn=row[10], lean=row[11], heading=row[10] * 0.15, bank=0, arrow=False)
    return body, row[:5], row[5:10], 0.0


def _hold(arm, world, api, side, name, key, pole):
    # Raise the clavicle under the shoulder plate as the arm goes overhead.
    lift = min(1, max(0, (key[1] - 1.19) / 0.38))
    if lift:
        shoulder = world[side + "Shoulder"]
        angle = radians(14 if side == "Right" else -14) * lift
        rotation = Quaternion((0, 1, 0), angle) @ shoulder.to_quaternion()
        world[side + "Shoulder"] = api.frame(rotation, shoulder.translation)
    # Pose the wrist first. Resolving the blade and hand separately makes the
    # knuckles turn back into the forearm during the high guard.
    wrist = TO_BLENDER @ Vector(key[:3])
    api.solve_hand(arm, world, side, wrist, palm=Vector(), pole=pole)
    lower, hand = world[side + "LowerArm"], world[side + "Hand"]
    forearm = (hand.translation - lower.translation).normalized()
    axes = api.weapon_axes(*key[3:])
    # Fingers wrap around the vertical grip behind the shield, thumb up.
    # The rim faces diagonally out even when the left forearm points forward.
    handle = axes @ Quaternion(UP, radians(-51)) if name == "shield" else axes
    palm, rotation = api.wrist_for_weapon(side, "saber", handle)
    delta = (rotation @ Vector((0, 1, 0))).rotation_difference(forearm)
    if delta.angle > radians(27):
        correction = Quaternion(delta.axis, delta.angle - radians(27))
        rotation = correction @ rotation
        axes = correction @ axes
    guide = rotation @ hand.to_quaternion().inverted() @ lower.to_quaternion()
    aligned = (guide @ Vector((0, 1, 0))).rotation_difference(forearm) @ guide
    world[side + "LowerArm"] = api.frame(aligned, lower.translation)
    world[side + "Hand"] = api.frame(rotation, hand.translation)
    prop = api.prop_rotation(name, axes)
    center = world[side + "Hand"] @ palm
    return api.frame(prop, center - prop @ api.HANDLE[name])


def solve(arm, world, body, primary, secondary, relaxation, action, api):
    pole = Vector((-0.30, 0.53, -0.77))
    if action.endswith("attack"):
        cut = min(1, max(0, (96 - primary[4]) / 83))
        pole = Vector((-0.42, 0.86, -0.75)).lerp(Vector((-0.82, -0.16, 0.48)), cut)
    saber = _hold(arm, world, api, "Right", "saber", primary, pole)
    shield = _hold(arm, world, api, "Left", "shield", secondary, Vector((0.98, 0.46, -0.96)))
    return world, {"saber": saber, "shield": shield}
