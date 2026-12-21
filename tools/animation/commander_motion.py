"""General motion in character space (+X left, +Z forward), keyed to the directional drawings."""

from dataclasses import replace
from math import cos, pi, radians, sin

from archer_native import TO_BLENDER, UP, mounted_pose
from mathutils import Matrix, Quaternion, Vector
from troop_steps import pose_curve, stance, walk_pose

RIG = {"spear": "warrior", "guandao": "defender", "staff": "mystic"}

# Weapon palm xyz, azimuth, elevation, sliding grip interval, chest rotation,
# forward lean and pelvis depth. Last key eases out of the strike.
ATTACK = {
    # 401184–188: draw the point over the shoulder, gather the shaft
    # upright, drive through the lead knee, then recover with the point raised.
    "spear": [
        (-0.039, 1.102, 0.540, 133, 31, 0.345, 16, -1, -0.019),
        (-0.133, 1.087, 0.436, 86, 72, 0.301, -4, 1, -0.091),
        (-0.301, 1.032, 0.323, 10, 4, 0.326, -38, 24, 0.130),
        (-0.297, 1.025, 0.389, 9, 12, 0.302, -34, 26, 0.146),
        (-0.269, 1.031, 0.279, 16, 36, 0.364, -30, 13, 0.050),
        (-0.266, 1.057, 0.266, 23, 41, 0.374, -25, 8, 0.011),
    ],
    # 400940–946: carry the blade behind the shoulder before the overhead
    # arc. The front hand guides the cut and the rear hand brakes it low.
    "guandao": [
        (-0.045, 1.118, 0.559, 130, 28, 0.367, 15, 2, -0.015),
        (-0.041, 1.224, 0.551, 140, 37, 0.372, 21, -3, -0.055),
        (-0.079, 1.312, 0.383, 122, 78, 0.295, 16, -7, -0.069),
        (-0.285, 1.244, 0.451, 26, 42, 0.299, -21, 9, 0.030),
        (-0.414, 1.071, 0.439, 25, -24, 0.316, -29, 23, 0.128),
        (-0.395, 1.008, 0.393, 26, -33, 0.289, -30, 27, 0.127),
        (-0.393, 1.014, 0.367, 25, -33, 0.283, -31, 26, 0.111),
        (-0.384, 1.047, 0.338, 25, -28, 0.300, -32, 20, 0.087),
    ],
    "staff": [
        (0.373, 1.147, 0.247, -38, 68, 0, -10, 8, -0.047),
        (0.416, 1.377, 0.247, -28, 114, 0, -28, -4, -0.081),
        (0.476, 1.086, 0.388, -3, 7, 0, -11, 12, 0.037),
        (0.473, 1.051, 0.328, -4, -8, 0, -1, 15, 0.058),
        (0.449, 1.115, 0.286, -8, 39, 0, 7, 9, 0.002),
        (0.443, 1.105, 0.259, -14, 53, 0, 6, 7, -0.021),
    ],
}
# Leave the centre of the mounts free for the horse's withers and neck.
RIDE = {
    "spear": (-0.390, 1.113, 0.092, 5, 43, 0, -14, 4, -0.046),
    "guandao": (-0.407, 1.111, 0.074, 5, 19, 0, -11, 4, -0.047),
    "staff": (0.396, 1.171, 0.229, -6, 82, 0, 6, 6, -0.042),
}
CHARGE = {
    # 401246–251: lower the point alongside the neck on the third
    # drawing, lift through the thrust, return upright by the last.
    "spear": [
        (-0.550, 1.231, 0.195, 3, 92, 0, -12, 4, -0.045),
        (-0.556, 1.239, 0.184, 6, 59, 0, -22, 2, -0.080),
        (-0.559, 1.067, 0.475, 7, -23, 0, 19, 25, -0.028),
        (-0.559, 1.079, 0.523, 9, -7, 0, 24, 27, -0.022),
        (-0.552, 1.112, 0.342, 6, 37, 0, 4, 15, -0.038),
        (-0.554, 1.191, 0.217, 4, 86, 0, -14, 7, -0.051),
        (-0.550, 1.231, 0.195, 3, 92, 0, -12, 4, -0.045),
    ],
    # 400982–986: raise the hand first, let the heavy blade trail,
    # then fold forwards to finish outside the horse's shoulder.
    "guandao": [
        (-0.548, 1.345, 0.215, 3, 76, 0, -12, 3, -0.042),
        (-0.562, 1.623, 0.261, -7, 116, 0, -23, -7, -0.076),
        (-0.563, 1.469, 0.465, 5, 47, 0, -6, 7, -0.043),
        (-0.565, 1.118, 0.511, 8, -9, 0, 15, 21, -0.023),
        (-0.569, 1.022, 0.326, 4, -45, 0, 16, 27, -0.021),
        (-0.563, 1.034, 0.303, 4, -43, 0, 14, 23, -0.027),
    ],
    "staff": [
        RIDE["staff"],
        (0.418, 1.249, 0.242, 3, 99, 0, -14, 3, -0.057),
        (0.493, 1.392, 0.260, -10, 108, 0, -25, 0, -0.058),
        (0.487, 1.126, 0.396, -4, 7, 0, -5, 14, 0.014),
        (0.452, 1.113, 0.319, -6, 24, 0, 3, 9, -0.010),
        (0.381, 1.201, 0.296, -3, 47, 0, 4, 7, -0.026),
    ],
}
# Gestures: palm, weapon angle, free palm and torso lean.
GESTURES = {
    "spear_lift": [
        (-0.390, 1.113, 0.204, 4, 84, 0.353, 0.853, 0.108, 3),
        (-0.398, 1.048, 0.192, 6, 49, 0.419, 1.061, 0.108, 8),
        (-0.393, 0.958, 0.103, 8, 18, 0.465, 1.179, 0.061, 17),
        (-0.383, 1.256, 0.402, 7, 56, 0.459, 1.094, 0.067, 2),
    ],
    "spear_raise": [
        (-0.382, 1.116, 0.189, 3, 84, 0.360, 0.912, 0.166, 3),
        (-0.400, 1.278, 0.279, 4, 88, 0.371, 0.960, 0.207, 2),
        (-0.387, 1.490, 0.347, 7, 92, 0.404, 1.031, 0.213, 0),
        (-0.374, 1.652, 0.361, 8, 98, 0.454, 1.089, 0.170, -3),
        (-0.395, 1.267, 0.261, 4, 87, 0.385, 0.982, 0.155, 2),
        (-0.382, 1.116, 0.189, 3, 84, 0.360, 0.912, 0.166, 3),
    ],
    "staff_invoke": [
        (0.371, 1.164, 0.233, -22, 71, -0.354, 0.924, 0.133, 4),
        (0.279, 1.141, 0.391, -47, 32, -0.369, 1.044, 0.245, 7),
        (0.178, 1.147, 0.488, -70, 16, -0.422, 1.139, 0.297, 9),
        (0.236, 1.279, 0.513, -72, 12, -0.450, 1.206, 0.328, 9),
        (0.379, 1.460, 0.442, -34, 49, -0.516, 1.167, 0.264, 2),
        (0.404, 1.627, 0.299, -8, 91, -0.527, 1.111, 0.141, -5),
    ],
    "staff_sweep": [
        (0.210, 1.103, 0.445, -21, 68, -0.181, 1.057, 0.427, 15),
        (0.161, 1.174, 0.467, -16, 76, -0.121, 1.099, 0.455, 13),
        (0.126, 1.233, 0.465, -8, 83, -0.102, 1.155, 0.479, 9),
        (0.141, 1.312, 0.475, 4, 90, -0.129, 1.217, 0.492, 6),
        (0.282, 1.379, 0.428, 14, 98, -0.328, 1.292, 0.412, 3),
        (0.663, 1.409, 0.158, 8, 99, -0.641, 1.391, 0.158, -2),
    ],
    "staff_salute": [
        (0.578, 1.276, 0.298, -11, 83, -0.554, 1.224, 0.343, 18),
        (0.527, 1.240, 0.414, -31, 52, -0.452, 1.179, 0.402, 23),
        (0.384, 1.129, 0.486, -65, 13, -0.332, 1.091, 0.437, 28),
        (0.255, 1.100, 0.485, -87, 1, -0.231, 1.102, 0.501, 21),
        (0.235, 1.363, 0.508, -89, 1, -0.235, 1.371, 0.516, 8),
        (0.227, 1.656, 0.333, -90, 0, -0.232, 1.656, 0.333, -7),
    ],
}


def _blade_raise(body, mounted, tick, ticks):
    # Groups 49 and 57 share timing but have different grips. Load the
    # shoulders, drive up, then let the weight settle during the long hold.
    # Palm xyz, yaw, elevation, chest rotation, inclination and hip height.
    if mounted:
        rows = [
            (-.373, 1.128, .336, 89, -3, -5, 6, .990),
            (-.379, 1.100, .356, 89, -2, -6, 9, .982),
            (-.391, 1.405, .492, 90,  2, -2, 5, .995),
            (-.382, 1.992, .154, 90,  1,  1, -3, 1.004),
            (-.379, 1.961, .129, 90,  0,  0, -2, .990),
            (-.383, 1.974, .138, 90,  1,  1, -3, .995),
            (-.380, 1.966, .142, 90,  0,  0, -2, .990),
        ]
    else:
        rows = [
            (-.409, 1.088, .225, -14, 83, -6,  4, .896),
            (-.431, 1.045, .223, -20, 81, -9,  7, .857),
            (-.451, 1.350, .384, -46, 98, -2,  2, .886),
            (-.368, 1.876, .208, -60, 111, 10, -6, .928),
            (-.374, 1.836, .214, -60, 108,  8, -4, .911),
            (-.369, 1.851, .206, -60, 110,  9, -5, .919),
            (-.373, 1.841, .212, -60, 109,  8, -4, .915),
        ]
    row = pose_curve(rows, tick, [0, 2, ticks[1], ticks[2], ticks[2] + 4, ticks[-1] - 9, ticks[-1]])
    turn, lean, height = row[5:]
    body = replace(body, turn=turn, lean=lean, hips=(0, height, -.042 if mounted else -.031),
                   heading=turn * .22, bank=0, arrow=False, carry_phase=None)
    return body, row[:5], (.215, height + .098, .080), .765 if mounted else 0


def uses_support(unit, action):
    if action == "mounted_blade_raise":
        return True
    if action == "attack":
        return unit.primary in ("spear", "guandao")
    if not action.startswith("idle"):
        return False
    group = 17 if action == "idle" else int(action.removeprefix("idle_alt"))
    return group in {"spear": (18, 20, 22, 24), "guandao": (17, 22, 23, 24), "staff": ()}[unit.primary]


def _idle(unit, action, tick, ticks, body):
    group = 17 if action == "idle" else int(action.removeprefix("idle_alt"))
    first = ticks[1] - 5
    t = max(0, tick - first) / (ticks[-1] - first)
    pulse = sin(pi * t) ** 2
    breath = sin(2 * pi * tick / ticks[-1])
    turn, lean = -5, 3 + breath
    left = (0.363, 0.856, 0.151)
    gap = 0
    if unit.primary == "staff":
        # The staff and open sleeve rise together in the six-frame beckoning gesture.
        wide = (0.17, 0.13, 0.24, 0.10, 0.16, 0.21, 0.246, 0.08)[group - 17]
        palm = (
            0.392 + wide * pulse,
            1.113 + 0.269 * pulse,
            0.242 + 0.064 * pulse,
            -8 - 16 * pulse,
            84 + 20 * pulse,
        )
        left = (-0.339 - wide * pulse, 0.913 + 0.603 * pulse, 0.151 + 0.170 * pulse)
        turn, lean = 7 - 12 * pulse, 7 - 11 * pulse + breath
    elif uses_support(unit, action):
        reverse = unit.primary == "spear" or group in (22, 23)
        angle = {17: 8, 18: 18, 20: 24, 22: 32, 23: 18, 24: 12}[group]
        rest = 1.221 if reverse else 1.036
        palm = (
            -0.274,
            rest + 0.042 * pulse,
            0.359 + 0.017 * breath,
            -86 + 4 * pulse if reverse else 84 - 7 * pulse,
            angle + 7 * pulse,
        )
        gap = -0.456 if reverse else 0.489
        turn += 5 * pulse
    else:
        cycles = 2 if unit.primary == "guandao" and group in (18, 19, 20) else 1
        rock = sin(pi * cycles * t) ** 2
        palm = (-0.406, 1.118 + 0.023 * rock, 0.232 + 0.041 * rock, 9, 84 + 5 * rock)
        if unit.primary == "spear":
            left = (0.368 + 0.058 * pulse, 0.851 + 0.754 * pulse, 0.154 + 0.207 * pulse)
            turn -= 9 * pulse
        else:
            left = (0.324 + 0.060 * rock, 0.960 + 0.158 * rock, 0.158 + 0.011 * rock)
    body = replace(body, turn=turn, lean=lean, hips=(0.008 * breath, 0.908 + 0.005 * breath, -0.027))
    return body, palm, left, gap


def sample(unit, action, tick, ticks):
    if action == "mounted_walk":
        action = "mounted_idle"
    kind = RIG[unit.primary]
    phase = tick / ticks[-1]
    step = sin(2 * pi * phase)
    mounted = action.startswith("mounted_")
    body = mounted_pose() if mounted else stance(kind, action)
    if action in ("blade_raise", "mounted_blade_raise"):
        return _blade_raise(body, mounted, tick, ticks)
    gap = 0
    if action.startswith("idle"):
        body, palm, free, gap = _idle(unit, action, tick, ticks, body)
    elif action in ("walk", "run"):
        body = walk_pose(kind, phase, action == "run")
        run = action == "run"
        bob = body.hips[1] - 0.9
        if unit.primary == "staff":
            palm = (0.401, 1.184 + bob, 0.258 - 0.102 * step, -5, 82 + 13 * step)
            free = (-0.394, (1.065 if run else 0.842) + 0.073 * step**2, 0.179 + 0.189 * step)
            body = replace(body, lean=body.lean + 5)
        else:
            angle = 43 if unit.primary == "spear" else 21
            palm = (-0.401, 1.021 + bob, 0.141 + 0.109 * step, 5, angle + 4 * step)
            free = (0.382, (1.059 if run else 0.839) + 0.073 * step**2, 0.142 - 0.202 * step)
    elif action == "hit":
        recoil = phase**2 * (3 - 2 * phase)
        body = replace(
            body,
            lean=3 - 34 * recoil,
            turn=-10 * recoil,
            hips=(0, 0.894 - 0.098 * recoil, -0.035 - 0.127 * recoil),
        )
        if unit.primary == "staff":
            palm = (
                0.467 + 0.033 * recoil,
                1.153 + 0.244 * recoil,
                0.194 - 0.185 * recoil,
                -5,
                83 + 20 * recoil,
            )
            free = (-0.357 - 0.160 * recoil, 0.906 + 0.165 * recoil, 0.106 - 0.202 * recoil)
        else:
            pitch = 31 if unit.primary == "spear" else 72
            palm = (
                -0.446 - 0.067 * recoil,
                1.088 - 0.043 * recoil,
                0.219 - 0.194 * recoil,
                5,
                pitch + 8 * recoil,
            )
            free = (0.371 + 0.185 * recoil, 0.990 + 0.381 * recoil, 0.203 - 0.054 * recoil)
    elif action in ("attack", "mounted_attack", "mounted_idle"):
        if action == "mounted_idle":
            row = list(RIDE[unit.primary])
            row[1] += 0.017 * step
            row[4] += 3 * step
        else:
            row = pose_curve((CHARGE if mounted else ATTACK)[unit.primary], tick, ticks)
        palm, gap = row[:5], row[5]
        turn, lean, depth = row[6:]
        if mounted and unit.primary == "staff":
            depth = min(-0.033, depth)
            lean = min(11, lean)
            turn = max(-12, turn)
        if mounted:
            height = 0.99
        elif unit.primary == "staff":
            height = 0.873 - 0.037 * sin(pi * phase)
        else:
            # Load both knees under the strike, with the feet kept planted.
            height = 0.887 - 0.099 * sin(pi * phase) ** 2
        body = replace(body, turn=turn, lean=lean, hips=(0, height, depth))
        free = (-0.479, 0.971 + 0.211 * sin(pi * phase), 0.298)
    else:
        name = action.removeprefix("mounted_")
        row = pose_curve(GESTURES[name], tick, ticks)
        x, y, z, yaw, pitch = row[:5]
        free = row[5:8]
        if mounted:
            y += 0.05
            if unit.primary == "staff":
                yaw = min(7, max(-9, yaw))
        palm = (x, y, z, yaw, pitch)
        body = replace(
            body,
            lean=row[8],
            turn=(-4 if unit.primary != "staff" else 5),
            hips=(0, 0.99 if mounted else 0.885, -0.031),
        )
    x, y, z, yaw, pitch = palm
    if mounted:
        free = ((-0.16 if unit.primary == "staff" else 0.16), 1.09, 0.285)
        if unit.primary == "staff":
            x = max(x, 0.568 if action.startswith("mounted_staff") else 0.554)
            if action.startswith("mounted_staff"):
                y = min(1.56, y)
            z = min(z, 0.304 if action.startswith("mounted_staff") else 0.402)
            if action == "mounted_staff_salute":
                pitch = 76 + 0.17 * pitch
                yaw = -9
            if action == "mounted_staff_invoke":
                pitch = 68 + 0.29 * pitch
                yaw = -11
        else:
            x = min(x, -0.584 if action.endswith(("lift", "raise")) else -0.546)
    elif unit.primary == "spear" and not gap:
        x = min(x, -0.511)
    elif unit.primary == "staff" and action in ("walk", "run"):
        x = 0.494
    elif action == "staff_sweep":
        z += 0.043
        pitch += 15
    palm = (x, y, z, yaw, pitch)
    return replace(body, arrow=False, bank=0, heading=body.turn * 0.12, carry_phase=None), palm, free, gap


# Local palm centre and diagonal angle through the curled fingers.
def _palm(unit, side):
    sign = 1 if side == "Left" else -1
    angle = 19 if unit.primary == "staff" else 22 if sign < 0 else 13
    return Vector((sign * 0.032, 0.056, 0)), Quaternion((1, 0, 0), radians(angle))


def fit_grips(arm, body, unit):
    """Rebuild the two independent hand shapes around the supplied handles."""
    for side in ("Left", "Right"):
        bone = arm.data.bones[side + "Hand"]
        group = body.vertex_groups[bone.name].index
        shape = body.data.shape_keys.key_blocks[side + "Grip"]
        centre, rotation = _palm(unit, side)
        inverse = bone.matrix_local.inverted()
        sign = 1 if side == "Left" else -1
        radius = 0.028 if unit.primary == "staff" else 0.026
        for v in body.data.vertices:
            shape.data[v.index].co = v.co
            if not any(g.group == group and g.weight > 0.30 for g in v.groups):
                continue
            p = inverse @ v.co
            q = rotation @ (p - centre)
            if q.y > 0:
                depth = max(radius, 0.033 - 0.38 * sign * p.x)
                a = min(3.24, q.y / 0.024)
                q.x = -sign * depth * cos(a)
                q.y = depth * sin(a)
            elif q.y > -radius:
                q.x = -sign * max((radius**2 - q.y**2) ** 0.5, -sign * q.x)
            shape.data[v.index].co = bone.matrix_local @ (centre + rotation.inverted() @ q)


def _grip(arm, world, unit, side, target, axes, action, api):
    shaft = axes @ UP
    sign = 1 if side == "Left" else -1
    palm, tilt = _palm(unit, side)
    if action.startswith("idle"):
        if not uses_support(unit, action):
            v, w = -0.4, -1.75
        elif (side == "Right") == (unit.primary == "spear" or action in ("idle_alt22", "idle_alt23")):
            v, w = 1.45, -1.75
        else:
            v, w = -0.5, 1.15
    elif action in ("attack", "mounted_attack") and unit.primary == "staff":
        f = max(0, min(1, (shaft.z - 0.1) * 1.25))
        v, w = (
            (-0.7 + 2.1 * f, 0.36 - 2.4 * f)
            if action.startswith("mounted")
            else (-0.5 + 1.4 * f, 1.4 - 1.7 * f)
        )
    elif action == "attack":
        # Keep the guiding elbow outside the cuirass. As the blade falls,
        # lift the back elbow clear of the haft and extend the front arm.
        if unit.primary == "spear":
            v, w = (-0.48, -0.16) if sign < 0 else (2.25, -2.4)
        else:
            f = max(0, min(1, -shaft.y * 1.3))
            v, w = (-0.48, -0.16 + 1.12 * f) if sign < 0 else (2.25 - 2.8 * f, -2.4 + 1.82 * f)
    elif action == "mounted_attack":
        v, w = (-0.15, -2.35) if unit.primary == "spear" else (-0.65, -2.4)
    elif action.startswith("mounted_staff"):
        v, w = (-0.5, -1.65)
    elif action == "blade_raise":
        v, w = 2.9, -2.3
    elif action == "mounted_blade_raise":
        v, w = 0, -1.25
    elif action in ("mounted_spear_raise", "mounted_spear_lift", "mounted_idle"):
        v, w = (-0.5, -1.78) if unit.primary == "staff" else (1, -2.35)
    elif action == "hit":
        v, w = (0.85, 0.38) if unit.primary == "spear" else (0.68, -1.57)
    elif action in ("walk", "run") and unit.primary == "guandao":
        v, w = 1.42, 0.25
    elif action == "staff_invoke":
        v, w = 1.57, 0.66
    elif action == "staff_salute":
        v, w = -0.1, -0.83
    elif action == "spear_lift":
        v, w = 1.6, -0.55
    else:
        v, w = 1.2, -1.7
    pole = Vector((sign, v, w))
    ref = Vector((-0.6 * sign, -1, -0.48))
    direction = ref
    for _ in range(5):
        y = (direction - shaft * direction.dot(shaft)).normalized()
        wrist = Matrix((y.cross(shaft), y, shaft)).transposed().to_quaternion() @ tilt
        contact = api.solve_hand(arm, world, side, target, wrist, palm, pole=pole)
        fore = world[side + "Hand"].translation - world[side + "LowerArm"].translation
        direction = fore.normalized() + ref * 0.14
    return contact


def solve(arm, world, unit, body, primary, secondary, relaxation, action, api):
    if action == "mounted_walk":
        action = "mounted_idle"
    target = TO_BLENDER @ Vector(primary[:3])
    axes = api.weapon_axes(*primary[3:])
    main = unit.primary
    if action in ("blade_raise", "mounted_blade_raise"):
        # Elevate the clavicle with the arm instead of locking the shoulder
        # and making the wrist absorb the last part of the reach.
        lift = max(0, min(1, (target.z - 1.24) / .60))
        for side, sign in [("Right", 1), ("Left", -1)]:
            if sign > 0 or action == "mounted_blade_raise":
                bone = world[side + "Shoulder"]
                rotation = Quaternion((0, 1, 0), sign * .43 * lift)
                world[side + "Shoulder"] = api.frame(rotation @ bone.to_quaternion(), bone.translation)
    elif action.startswith("mounted"):
        # Cant upright shafts away from the rider's knees, keeping the attack
        # plane parallel to the horse as the point comes level.
        normal = -1 if main == "staff" else 1
        angle = 19 if main == "guandao" and action == "mounted_attack" else 11 if main == "spear" else 6
        cant = radians(angle * normal) * (axes @ UP).z ** 2
        axes = Quaternion((0, 1, 0), cant) @ axes
    first = _grip(arm, world, unit, unit.primary_side, target, axes, action, api)
    if uses_support(unit, action):
        support = first + relaxation * (axes @ UP)
        _grip(arm, world, unit, unit.support_side, support, axes, action, api)
    else:
        sign = 1 if unit.support_side == "Left" else -1
        pole = None
        if action.startswith("mounted"):
            pole = Vector((-1, -0.48, -0.15)) if sign < 0 else Vector((1.35, 0.46, -0.69))
        if action == "hit":
            pole = Vector((0.50 * sign, 0.85, -1.10))
        if action == "blade_raise":
            pole = Vector((1, 1.72, -.16))
        api.solve_hand(arm, world, unit.support_side, TO_BLENDER @ Vector(secondary), tucked=True, pole=pole)
    # The guandao haft drifts 12 mm per metre. Keep the cutting edge down.
    rotation = api.prop_rotation(main, axes)
    if main == "guandao":
        rotation = rotation @ Quaternion((1, 0, 0), radians(0.69))
    handle = api.GENERAL_HANDLES[main]
    return world, {main: api.frame(rotation, first - rotation @ handle)}
