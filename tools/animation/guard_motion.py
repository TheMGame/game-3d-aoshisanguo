"""Paired axes and spear with tall shield. Targets in metres (left, up, forward)."""

from dataclasses import replace
from math import cos, pi, radians, sin

from archer_native import TO_BLENDER, UP, mounted_pose
from mathutils import Matrix, Quaternion, Vector
from troop_steps import pose_curve, stance, walk_pose

# Right and left wrist targets with heading and elevation, then torso turn and lean.
# The spear targets the grip itself to keep the butt planted when standing at rest.
AXES = (-0.39, 0.92, 0.18, -9, 39, 0.39, 0.95, 0.18, 10, 44, -5, 5)
# 301494–501. Drop the right blade through the first opening, cock the other
# elbow and reverse the torso. The two edges stay on separate sides of the face.
HIGH_GUARD = (-0.48, 1.52, 0.01, -9, 134, 0.43, 1.15, 0.32, 12, 65, -27, -3)
CLEAVE = [
    HIGH_GUARD,
    (-0.45, 1.31, 0.41, -13, 79, 0.42, 1.33, 0.23, 14, 89, -6, 6),
    (-0.32, 0.99, 0.54, -3, 27, 0.45, 1.50, 0.08, 13, 121, 22, 16),
    (-0.26, 0.88, 0.38, 7, 9, 0.48, 1.58, -0.02, 10, 140, 31, 10),
    (-0.37, 1.08, 0.29, -13, 50, 0.44, 1.30, 0.42, 11, 78, 3, 6),
    (-0.41, 1.31, 0.18, -14, 90, 0.29, 0.95, 0.52, -2, 24, -22, 17),
    (-0.46, 1.52, 0.04, -12, 126, 0.28, 0.88, 0.38, -6, 7, -30, 11),
    (-0.48, 1.55, -0.03, -9, 141, 0.37, 1.02, 0.32, 6, 38, -31, 3),
    HIGH_GUARD,
]
# 301558–563. One sweeping cut down the rider's flank, the other axe held clear.
RIDE_CLEAVE = [
    (-0.46, 1.32, 0.21, -12, 77, 0.48, 1.64, 0.04, 11, 125, 24, -3),
    (-0.47, 1.42, 0.17, -14, 90, 0.51, 1.22, 0.46, 12, 50, 1, 10),
    (-0.49, 1.39, 0.11, -18, 87, 0.46, 0.96, 0.28, 8, -20, -19, 21),
    (-0.50, 1.28, 0.10, -18, 73, 0.48, 1.05, 0.41, 10, 13, -15, 16),
    (-0.48, 1.17, 0.16, -18, 48, 0.53, 1.26, 0.33, 21, 68, -2, 7),
    (-0.44, 1.19, 0.22, -15, 54, 0.49, 1.57, 0.13, 21, 108, 17, 2),
    (-0.46, 1.32, 0.21, -12, 77, 0.48, 1.64, 0.04, 11, 125, 24, -3),
]
# 303374–378 and 303414–418. The shield closes before the right shoulder
# drives forward. Low mounted thrust with the pole outside the horse's neck.
THRUST = [
    (-0.348, 0.99, -0.05, 9, 0, 0.22, 1.09, 0.30, 33, 89, -20, 5),
    (-0.358, 0.97, -0.21, 10, 4, 0.15, 1.15, 0.39, 15, 94, -32, 2),
    (-0.30, 1.06, 0.45, 10, 1, 0.32, 1.13, 0.20, 43, 91, 24, 17),
    (-0.31, 1.01, 0.32, 9, 0, 0.31, 1.09, 0.23, 42, 88, 15, 13),
    (-0.35, 0.95, 0.06, 8, -2, 0.27, 1.07, 0.27, 39, 86, -7, 7),
    (-0.348, 0.99, -0.05, 9, 0, 0.22, 1.09, 0.30, 33, 89, -20, 5),
]
RIDE_THRUST = [
    (-0.41, 1.12, 0.00, 5, -5, 0.43, 1.25, 0.24, 55, 97, -13, 5),
    (-0.43, 1.12, -0.10, 5, -8, 0.40, 1.30, 0.30, 44, 98, -22, 4),
    (-0.41, 1.13, 0.38, 6, -14, 0.46, 1.27, 0.16, 64, 94, 17, 18),
    (-0.41, 1.12, 0.35, 6, -14, 0.46, 1.25, 0.17, 63, 95, 16, 16),
    (-0.41, 1.12, 0.16, 5, -10, 0.44, 1.25, 0.21, 60, 96, 2, 10),
    (-0.41, 1.12, 0.00, 5, -5, 0.43, 1.25, 0.24, 55, 97, -13, 5),
]
SPEAR_GRIP = 0.205
SHIELD_GRIP = Vector((0, 0.091, 0.50))


def _idle_axes(action, tick, ticks):
    group = 17 if action == "idle" else int(action[-2:])
    rest = {
        17: AXES,
        18: (-0.33, 1.14, 0.32, -10, 70, 0.34, 1.19, 0.33, 5, 74, -11, 5),
        19: (-0.53, 1.03, 0.20, -25, 51, 0.53, 1.03, 0.20, 25, 51, 0, 5),
        20: (-0.38, 1.19, 0.32, 17, 42, 0.39, 0.95, 0.29, -6, 38, 11, 5),
        21: (-0.43, 1.35, 0.13, -21, 87, 0.40, 0.88, 0.14, 9, 21, 9, 3),
        22: (-0.42, 1.17, 0.24, -19, 59, 0.45, 0.91, 0.17, 9, 36, 7, 4),
        23: (-0.41, 0.85, 0.08, -18, 9, 0.41, 0.85, 0.08, 18, 9, 0, 4),
        24: (-0.39, 0.96, 0.23, -9, 35, 0.57, 1.12, 0.21, 26, 57, 12, 5),
    }[group]
    # The two-axe salute appears in groups 17, 19 and 22 only.
    lift = 0
    start = ticks[1] - 9
    if tick > start:
        values = [(0,), (0.53,), (1,), (0.88,), (0.49,), (0,), (0,)]
        lift = pose_curve(values, tick, [start, *ticks[1:]])[0]
    crest = 1 if group in (17, 19, 22) else 0.14
    row = list(rest)
    for i, sign in ((0, -1), (5, 1)):
        weight = lift * crest * (0.71 if (group == 17 and i == 0) or (group == 22 and i == 5) else 1)
        row[i] += (sign * 0.49 - row[i]) * weight
        row[i + 1] += (1.60 - row[i + 1]) * weight
        row[i + 2] += (0.11 - row[i + 2]) * weight
        row[i + 4] += (121 - row[i + 4]) * weight
    row[11] -= 9 * crest * lift
    return row


def _idle_spear(action, tick, ticks):
    # The rear three-quarter set repeats a six-drawing weight shift three
    # times with different pauses. Pivot the shaft about its grounded point.
    count = 4 if action == "idle" else 6
    shift = 0
    for i in range(0, len(ticks) - 1, count):
        start, end = max(ticks[i], ticks[i + 1] - 6), ticks[i + count]
        if start < tick < end:
            if count == 4:
                shift = pose_curve([(0,), (0.7,), (1,), (0.86,), (0,)], tick, [start, *ticks[1:]])[0]
            else:
                shift = sin(pi * (tick - start) / (end - start)) ** 2
    return _plant_spear(90 if action == "idle_alt18" else 87, shift)


def _plant_spear(pitch, shift):
    pitch -= 5 * shift
    length = 0.842 + SPEAR_GRIP
    return (
        -0.345, 0.005 + length * sin(radians(pitch)), 0.19 + length * cos(radians(pitch)), 0, pitch,
        0.30 - 0.058 * shift, 1.035 + 0.06 * shift, 0.22 + 0.053 * shift, 59 - 14 * shift, 88,
        -10 + 7 * shift, 4,
    )


def sample(unit, action, tick, ticks):
    axes = unit.primary == "axe_1"
    model = "axeman" if axes else "gold_spearman"
    phase = tick / ticks[-1]
    wave = sin(2 * pi * phase)
    riding = action.startswith("mounted")
    body = mounted_pose() if riding else stance(model, action)
    if action.endswith("attack"):
        rows = (RIDE_CLEAVE if riding else CLEAVE) if axes else (RIDE_THRUST if riding else THRUST)
        row = pose_curve(rows, tick, ticks)
        if not riding:
            height = 0.836 - max(0, row[11]) * 0.0024
            body = replace(body, hips=(row[10] * 0.00065, height, -0.045 + 0.0048 * row[11]))
    elif action in ("walk", "run"):
        running = action == "run"
        body = walk_pose(model, phase, running)
        rise = body.hips[1] - 0.846
        if axes:
            def swing(side):
                t = side * wave
                return (side * (0.397 + 0.021 * t), 0.915 + rise - 0.073 * t + 0.047 * running,
                        0.17 - (0.223 if running else 0.151) * t, 11 * side, 35 - 19 * t + 11 * running)
            row = (*swing(-1), *swing(1), 11 * wave, body.lean)
        else:
            row = (-0.35, 1.085 + rise, 0.205 + 0.062 * wave, 2, 68 - 5 * wave - 11 * running,
                   0.31, 1.045 + rise, 0.221 - 0.067 * wave, 57 + 5 * wave, 88, -9 + 7 * wave, body.lean)
    elif action in ("mounted_idle", "mounted_walk"):
        rise = 0.013 * sin(4 * pi * phase)
        body = replace(body, hips=(0, 0.99 + rise, -0.025))
        if axes:
            row = (-0.49, 1.14 + rise, 0.21, -14, 41, 0.49, 1.14 + rise, 0.21, 14, 41, 0, 6)
        else:
            row = (-0.42, 1.16 + rise, 0.12, -4, 46, 0.44, 1.20 + rise, 0.22, 58, 93, -7, 4)
    elif action == "hit":
        t = phase * phase * (3 - 2 * phase)
        if axes:
            start = AXES
            end = (-0.60, 1.30, -0.03, -23, 105, 0.63, 1.34, 0.03, 25, 94, -11, -28)
        else:
            start = _plant_spear(87, 0)
            end = (-0.50, 1.09, -0.16, -14, 116, 0.50, 1.195, 0.08, 67, 99, -13, -29)
        row = tuple(a + (b - a) * t for a, b in zip(start, end))
        body = replace(body, hips=(0, body.hips[1] - 0.077 * t, -0.023 - 0.07 * t))
    else:
        row = _idle_axes(action, tick, ticks) if axes else _idle_spear(action, tick, ticks)
        body = replace(body, hips=(0.006 * wave, body.hips[1] + 0.004 * wave, -0.023))
        row = (*row[:11], row[11] - wave)
    body = replace(body, turn=row[10], lean=row[11], heading=row[10] * 0.14, bank=0, arrow=False)
    return body, tuple(row[:5]), tuple(row[5:10]), 0.0


def _palm(name, side):
    radius, tilt = {"spear": (0.026, 26), "shield": (0.017, 12)}.get(name, (0.030, 12))
    offset = (radius + 0.006) * (1 if side == "Left" else -1)
    return Vector((offset, 0.046 if name.startswith("axe") else 0.056, -0.009)), radians(tilt), radius


def fit_grips(arm, body, unit):
    """Bend the pads around each actual handle rather than curling into a flat palm."""
    for side, name in (("Right", unit.primary), ("Left", unit.secondary)):
        sign = 1 if side == "Left" else -1
        centre, tilt, radius = _palm(name, side)
        rotate = Quaternion((1, 0, 0), tilt).to_matrix()
        hand = arm.data.bones[side + "Hand"]
        inverse = hand.matrix_local.inverted()
        group = body.vertex_groups[hand.name].index
        shape = body.data.shape_keys.key_blocks[side + "Grip"]
        for vertex in body.data.vertices:
            shape.data[vertex.index].co = vertex.co
            if not any(g.group == group and g.weight > 0.25 for g in vertex.groups):
                continue
            p = inverse @ vertex.co
            q = rotate @ (p - centre)
            if p.z > 0.026 and sign * p.x > 0.026 and p.y > -0.028:
                # Fold the thumb around the far side and oppose the fingers.
                # It points back over the cuff at rest. Keep the thumb on
                # the hand bone even when the palm rotates away from the cuff.
                for weight in vertex.groups:
                    weight.weight = float(weight.group == group)
                wrap = min(1, (sign * p.x - 0.026) / 0.018)
                pad = Vector((sign * (radius + 0.009), 0.008 + p.y, 0.013 + 0.53 * p.z))
                q = q.lerp(pad, wrap)
            elif p.y > 0.020:
                # Low-poly fingers have only a knuckle and a tip. Allow for
                # the chord between them so the shaft cannot split the fist.
                thickness = max(0.006, min(0.024, 0.014 - 0.44 * sign * p.x))
                arc = min(2.38, max(0, (p.y - 0.025) * 27))
                pad = Vector((-sign * cos(arc), sin(arc), 0)) * (radius + thickness)
                pad.z = 0.83 * q.z
                q = q.lerp(pad, min(1, (p.y - 0.020) / 0.022))
            shape.data[vertex.index].co = hand.matrix_local @ (centre + rotate.transposed() @ q)


def _hold(arm, world, api, side, name, key, action):
    sign = 1 if side == "Left" else -1
    palm, tilt, _ = _palm(name, side)
    target = TO_BLENDER @ Vector(key[:3])
    axes = api.weapon_axes(*key[3:])
    lift = min(1, max(0, (key[1] - 1.20) / 0.36))
    shoulder = world[side + "Shoulder"]
    clavicle = Quaternion((0, 1, 0), -sign * radians(13) * lift)
    world[side + "Shoulder"] = api.frame(clavicle @ shoulder.to_quaternion(), shoulder.translation)
    if name == "spear":
        # The arm rolls round the shaft on the thrust. Keep the hand on the
        # same section of the wood while the elbow moves out past the armour.
        if action.endswith("attack"):
            pole = Vector((-0.30, 0.4 if action.startswith("mounted") else 0.8, 1.0))
        elif action.startswith("idle") or action == "hit":
            pole = Vector((-0.30, -0.28, -1.0))
        else:
            pole = Vector((-1, 0.76, -0.66))
        shaft = axes @ UP
        reference = axes @ Vector((0.38, -1, 0))
        heading = reference
        for _ in range(5):
            y = (heading - shaft * heading.dot(shaft)).normalized()
            wrist = Matrix((y.cross(shaft), y, shaft)).transposed().to_quaternion() @ Quaternion((1, 0, 0), tilt)
            center = api.solve_hand(arm, world, side, target, wrist, palm, pole=pole)
            forearm = world["RightHand"].translation - world["RightLowerArm"].translation
            heading = forearm.normalized() + reference * 0.18
        handle = Vector((0, 0, SPEAR_GRIP))
    else:
        if name == "shield":
            pole = Vector((0.98, 0.48, -0.98))
            handle = SHIELD_GRIP
        else:
            cut = min(1, max(0, (90 - key[4]) / 70)) if action.endswith("attack") else 0
            pole = Vector((sign * 0.54, 0.72, -0.82)).lerp(Vector((sign, -0.12, 0.48)), cut)
            handle = api.HANDLE[name]
        api.solve_hand(arm, world, side, target, palm=Vector(), pole=pole)
        lower, hand = world[side + "LowerArm"], world[side + "Hand"]
        forearm = (hand.translation - lower.translation).normalized()
        twist = radians(129) if name == "shield" else pi
        rotation = axes @ Quaternion(UP, twist) @ Quaternion((1, 0, 0), tilt)
        delta = (rotation @ Vector((0, 1, 0))).rotation_difference(forearm)
        if delta.angle > radians(27):
            correction = Quaternion(delta.axis, delta.angle - radians(27))
            rotation = correction @ rotation
            axes = correction @ axes
        guide = rotation @ hand.to_quaternion().inverted() @ lower.to_quaternion()
        aligned = (guide @ Vector((0, 1, 0))).rotation_difference(forearm) @ guide
        world[side + "LowerArm"] = api.frame(aligned, lower.translation)
        world[side + "Hand"] = api.frame(rotation, hand.translation)
        center = world[side + "Hand"] @ palm
    return api.frame(axes, center - axes @ handle)


def solve(arm, world, unit, body, primary, secondary, relaxation, action, api):
    right = _hold(arm, world, api, "Right", unit.primary, primary, action)
    left = _hold(arm, world, api, "Left", unit.secondary, secondary, action)
    return world, {unit.primary: right, unit.secondary: left}
