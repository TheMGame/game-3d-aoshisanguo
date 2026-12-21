"""Ground contacts for the saber, polearm and bow rigs, in metres at native scale."""

from dataclasses import replace
from math import cos, pi, radians, sin, sqrt

import bpy
from archer_native import TO_BLENDER, UP, Pose
from mathutils import Matrix, Quaternion, Vector

# Ankle-to-sole height, rest pelvis, half step. The bow and polearm share a body.
FIT = {
    "swordsman": (0.094, 0.884, 0.211),
    "spearman": (0.095, 0.867, 0.199),
    "archer": (0.095, 0.867, 0.191),
    "axeman": (0.094, 0.884, 0.209),
    "gold_spearman": (0.094, 0.883, 0.205),
    "crossbowman": (0.094, 0.885, 0.202),
    "defender": (0.100, 0.936, 0.219),
    "mystic": (0.100, 0.936, 0.210),
    "warrior": (0.100, 0.936, 0.222),
}
RUN_STRIDE = 2.16


def gait_properties(unit, action):
    """Metres travelled per cycle at unit mesh scale, for RTS playback."""
    if unit in FIT and action in ("walk", "run"):
        return {"stride": RUN_STRIDE if action == "run" else 4 * FIT[unit][2]}
    return {}


def melee_module(weapon):
    if weapon == "saber":
        import swordsman_motion

        return swordsman_motion
    if weapon == "halberd":
        import spearman_motion

        return spearman_motion
    raise ValueError(weapon)


def native_ticks(weapon, action):
    """Corresponding source holds for builds without the sprite directory."""
    saber = weapon == "saber"
    holds = {
        "idle": [80] + [4] * (7 if saber else 3),
        "idle_alt18": [80, 4, 4, 4],
        "walk": [2] * 8,
        "run": [2] * 8,
        "attack": [4 if saber else 5] * 6,
        "mounted_idle": [4] * 7,
        "mounted_attack": [5, 5, 4, 4, 6] if saber else [4] * 4,
        "hit": [4],
    }
    ticks = [0]
    for hold in holds[action]:
        ticks.append(ticks[-1] + hold)
    return ticks


def pose_curve(rows, tick, ticks):
    """Monotone cubic through the drawings, optionally ending with a recovery key."""
    i = next(j for j, end in enumerate(ticks[1:]) if tick <= end)
    if i == len(rows) - 1:
        return rows[-1]
    t = (tick - ticks[i]) / (ticks[i + 1] - ticks[i])

    def slope(a, b):
        return 2 * a * b / (a + b) if a * b > 0 else 0

    def curve(a, b, c, d):
        return (
            b
            + t * t * (3 - 2 * t) * (c - b)
            + t * (1 - t) * ((1 - t) * slope(b - a, c - b) - t * slope(c - b, d - c))
        )

    return tuple(
        curve(*v) for v in zip(rows[max(i - 1, 0)], rows[i], rows[i + 1], rows[min(i + 2, len(rows) - 1)])
    )


def stance(unit, action):
    sole, pelvis, _ = FIT[unit]
    width, spread = {"attack": (0.157, 0.198), "shoot": (0.194, 0.126)}.get(action, (0.14, 0.087))
    return Pose(
        hips=(0, pelvis - 0.018, -0.023),
        arrow=False,
        heading=0,
        bank=0,
        left_foot=(width, sole, spread - 0.021),
        right_foot=(-width, sole, -spread - 0.021),
    )


def _pitch(p):
    # Heel down, flat support, toe-off, swing, heel strike.
    for start, end, low, high in (
        (0, 0.125, 9, 0),
        (0.125, 0.39, 0, 0),
        (0.39, 0.56, 0, -17),
        (0.56, 0.91, -17, 9),
        (0.91, 1, 9, 9),
    ):
        if p <= end:
            return radians(low + (high - low) * (0.5 - 0.5 * cos(pi * (p - start) / (end - start))))


def _run_pitch(p):
    # Roll off the toes, then lift the heel under the hamstrings.
    angles = (6, 0, 0, -3, -12, -34, -54, -66, -70, -62, -49, -32, -16, -3, 6, 8, 6)
    i = int(p * 16)
    return radians(angles[i] + (angles[i + 1] - angles[i]) * (p * 16 - i))


def _run_position(p):
    # Ground contact lasts 5/16 of a cycle. Match the horizontal velocity
    # on both ends of the airborne arc and carry the knee through first.
    stance = 5 / 16
    landing = 0.235
    if p <= stance:
        return landing - RUN_STRIDE * p, 0
    u = (p - stance) / (1 - stance)
    depth = landing + RUN_STRIDE * (u * u * (3 - 2 * u) - p)
    rise = 0.23 * sin(pi * u) ** 1.5 * (1.4 - 1.05 * u)
    return depth, rise


def walk_pose(unit, phase, running=False):
    sole, pelvis, half = FIT[unit]

    def ankle(side):
        p = (phase - side * 0.25) % 1
        if running:
            stride, clearance = _run_position(p)
            pitch = _run_pitch(p)
            # The front edge of the boot becomes the pivot at steep toe-off.
            clearance += min(0.016, max(0, -pitch - radians(12)) * 0.036)
        else:
            swing = max(0, 2 * p - 1)
            # Constant velocity relative to the root throughout support. Smooth
            # return with matching velocities at lift-off and touchdown.
            stride = half * (1 - 4 * p + 4 * swing * swing * (3 - 2 * swing))
            pitch = _pitch(p)
            clearance = 0.084 * sin(pi * swing) ** 2
        pivot = 0.135 if pitch < 0 else (-0.097 if unit == "swordsman" and side < 0 else -0.08)
        rise = max(0, sole * (cos(pitch) - 1) - pivot * sin(pitch) - 0.002)
        roll = pivot * (1 - cos(pitch)) - sole * sin(pitch)
        return (0.098 * side, sole + rise + clearance, stride + roll - 0.022)

    hips = (-0.026 * cos(2 * pi * phase), pelvis - 0.037 + 0.014 * cos(4 * pi * phase), -0.022)
    if running:
        height = pelvis - 0.016 + 0.047 * cos(4 * pi * (phase - 0.152))
        hips = (-0.017 * cos(2 * pi * phase), height, -0.022)
    return Pose(
        hips=hips,
        lean=(13 if running else 6) - cos(4 * pi * phase),
        turn=7 * sin(2 * pi * phase),
        arrow=False,
        heading=0,
        bank=0,
        left_foot=ankle(1),
        right_foot=ankle(-1),
    )


def ground_pose(arm, pose):
    """Lower the pelvis before IK if either foot is beyond the leg's reach."""
    bones = arm.data.bones
    tilt = Quaternion(UP, radians(0.30 * pose.turn)) @ Quaternion((1, 0, 0), radians(0.25 * pose.lean))
    root = TO_BLENDER @ Vector(pose.hips)
    height = root.z
    for side, target in (("Left", pose.left_foot), ("Right", pose.right_foot)):
        thigh = bones[side + "UpperLeg"]
        offset = tilt @ (thigh.head_local - bones["Hips"].head_local)
        delta = TO_BLENDER @ Vector(target) - root - offset
        reach = thigh.length + bones[side + "LowerLeg"].length - 0.001
        limit = sqrt(max(0, reach**2 - delta.x**2 - delta.y**2))
        height = min(height, target[1] + limit - offset.z)
    return replace(pose, hips=(pose.hips[0], height, pose.hips[2]))


def roll_feet(world, phase, running=False):
    for side, sign in (("Left", 1), ("Right", -1)):
        p = (phase - sign * 0.25) % 1
        pitch = _run_pitch(p) if running else _pitch(p)
        pivot = Matrix.Translation(world[side + "Foot"].translation)
        roll = pivot @ Matrix.Rotation(-pitch, 4, "X") @ pivot.inverted()
        for part in ("Foot", "Toes"):
            world[side + part] = roll @ world[side + part]


def relax_hand(arm, world, side, solve_hand, tick=0):
    """Maintain the wrist target, relaxing the grip once the weapon has fallen."""
    sign = 1 if side == "Left" else -1
    pole = Vector((sign, -0.86, 0.16)) if tick >= 15 else None
    solve_hand(arm, world, side, world[side + "Hand"].translation, palm=Vector(), pole=pole)


def ground_fall(arm, body_name, settle, end):
    # Interpolating rotations across ground contact can lower the heel
    # below the floor even when both neighbouring poses clear it.
    body = bpy.data.objects[body_name]
    hip = arm.pose.bones["Hips"]
    vertical = hip.bone.matrix_local.to_3x3().inverted() @ UP
    positions = []
    for tick in range(settle + 1):
        bpy.context.scene.frame_set(tick)
        mesh = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
        floor = min(v.co.z for v in mesh.data.vertices)
        lower = -0.014 if tick >= 17 else 0.0
        positions.append(hip.location.copy() + vertical * max(lower, 0.001 - floor))
    positions.extend([positions[-1]] * (end - settle))
    for tick, position in enumerate(positions):
        hip.location = position
        hip.keyframe_insert(data_path="location", frame=tick, group=hip.name)
