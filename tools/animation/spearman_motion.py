"""枪兵: right-hand march and one-handed cavalry thrust, left hand guiding on foot."""

from dataclasses import replace
from math import cos, pi, radians, sin

from archer_native import TO_BLENDER, UP, mounted_pose
from mathutils import Matrix, Quaternion, Vector
from troop_steps import pose_curve, stance, walk_pose

# Right palm (left, up, forward), shaft yaw and elevation, distance to the
# left palm, shoulder turn, lean, hip height and depth. The rear hand drives
# a fixed point of the shaft through the sliding grip of the forward hand.
THRUST = [
    (-0.254, 0.926, -0.130, 11, -4, 0.44, -48, 5, 0.811, -0.038),
    (-0.262, 0.929, -0.191, 11, -5, 0.46, -53, 3, 0.817, -0.071),
    (-0.271, 0.937, -0.237, 11, -6, 0.48, -55, 2, 0.814, -0.091),
    (-0.263, 0.928, -0.187, 10, -4, 0.47, -53, 4, 0.805, -0.064),
    (-0.249, 0.925, -0.074, 9, -1, 0.41, -47, 8, 0.798, -0.003),
    (-0.215, 0.943, 0.235, 7, 3, 0.314, -41, 17, 0.783, 0.089),
    (-0.227, 0.940, 0.178, 8, 2, 0.341, -42, 14, 0.788, 0.070),
]
RIDE = (-0.302, 1.040, 0.032, 9, -5, 0, -12, 3, 0.985, -0.045)
RIDE_THRUST = [
    RIDE,
    (-0.319, 1.052, -0.15, 9, -7, 0, -26, 0, 0.990, -0.070),
    (-0.316, 1.065, -0.10, 9, -8, 0, -22, 5, 0.986, -0.050),
    (-0.285, 1.095, 0.33, 8, -6, 0, 11, 16, 0.961, 0.022),
    (-0.289, 1.084, 0.26, 8, -6, 0, 8, 12, 0.966, 0.012),
]


def sample(action, tick, ticks):
    phase = tick / ticks[-1]
    wave = sin(2 * pi * phase)
    body = stance("spearman", action)
    left = (0.297, 0.812, 0.056)
    gap = 0
    if action in ("walk", "run"):
        body = walk_pose("spearman", phase, action == "run")
        right = (-0.308, 0.928 + 0.015 * cos(4 * pi * phase), 0.132 + 0.072 * wave, 4, 34 + 4 * wave)
        left = (0.297, 0.784 + 0.058 * wave**2, 0.053 - 0.177 * wave)
    elif action == "idle":
        # Group 17: after the long rest the soldier rocks the pole about its planted butt.
        start = ticks[1] - 4
        shift = sin(pi * max(0, tick - start) / (ticks[-1] - start)) ** 2
        pitch = 82 + 5 * shift
        right = (-0.314, 0.008 + 1.125 * sin(radians(pitch)), 0.127 + 1.125 * cos(radians(pitch)), 0, pitch)
        body = replace(
            body, turn=-4 + 4 * shift, lean=2 + wave, hips=(0.005 * wave, 0.850 - 0.003 * wave, -0.025)
        )
    elif action == "hit":
        recoil = phase**2 * (3 - 2 * phase)
        body = replace(
            body,
            hips=(0, 0.846 - 0.076 * recoil, -0.04 - 0.110 * recoil),
            turn=-12 * recoil,
            lean=2 - 35 * recoil,
        )
        right = (
            -0.317 - 0.025 * recoil,
            0.925 - 0.054 * recoil,
            0.167 - 0.338 * recoil,
            -6 - 10 * recoil,
            21 - 44 * recoil,
        )
        left = (0.311 + 0.19 * recoil, 1.01 + 0.375 * recoil, 0.234 - 0.256 * recoil)
    else:
        if action == "attack":
            row = pose_curve(THRUST, tick, ticks)
        else:
            # Groups 9 and 33: the rider keeps his left hand on the reins.
            body = mounted_pose()
            left = (0.16, 1.091, 0.285)
            if action == "mounted_idle":
                row = list(RIDE)
                row[8] += 0.014 * wave
                row[1] += 0.016 * wave
                row[4] += 2 * wave
            else:
                row = pose_curve(RIDE_THRUST, tick, ticks)
        right = tuple(row[:5])
        gap, turn, lean, height, depth = row[5:]
        body = replace(body, turn=turn, lean=lean, hips=(0, height, depth))
    body = replace(body, bank=0, heading=body.turn * 0.12, carry_phase=None, arrow=False)
    return body, right, left, gap


# The diagonal of the palm is measured from the wrist on the shared archer rig.
PALMS = {"Right": (-0.026, 27), "Left": (0.029, 18)}


def fit_grips(arm, body):
    """Wrap the existing grip shapes around the 38 mm shaft, keeping the thumb opposed."""
    for side, (offset, tilt) in PALMS.items():
        sign = -1 if side == "Right" else 1
        bone = arm.data.bones[side + "Hand"]
        group = body.vertex_groups[bone.name].index
        shape = body.data.shape_keys.key_blocks[side + "Grip"]
        centre = Vector((offset, 0.070, 0))
        across = Quaternion((1, 0, 0), radians(tilt)).to_matrix()
        inverse = bone.matrix_local.inverted()
        for vertex in body.data.vertices:
            if not any(g.group == group and g.weight > 0.25 for g in vertex.groups):
                # The second shape may inherit finger deltas from the first.
                shape.data[vertex.index].co = vertex.co
                continue
            p = inverse @ vertex.co
            q = across @ (p - centre)
            if p.z > 0.024 and sign * p.x > 0.022:
                q.x = sign * max(abs(q.x), 0.021)
            elif q.y > 0:
                # Compress the finger pads toward the pole, preserving their profile.
                radius = max(0.021, 0.029 - 0.45 * sign * p.x)
                angle = min(3.42, q.y / 0.026)
                q.x = -sign * radius * cos(angle)
                q.y = radius * sin(angle)
            elif q.y > -0.021:
                q.x = -sign * max((0.021**2 - q.y**2) ** 0.5, -sign * q.x)
            shape.data[vertex.index].co = bone.matrix_local @ (centre + across.transposed() @ q)


def _grip(arm, world, side, target, axes, api, action):
    """Solve elbow flexion and palm roll together around the pole through the curled fingers."""
    shaft = axes @ UP
    offset, tilt = PALMS[side]
    palm = Vector((offset, 0.070, 0))
    if side == "Right":
        if action in ("walk", "run", "idle"):
            pole = Vector((-1, 0.78, -0.93))
        elif action == "attack":
            # Draw the elbow back and below the pauldron before extending.
            pole = Vector((-1, 1.12, 0.39))
        elif action.startswith("mounted"):
            pole = Vector((-1, 0.70, 0.52))
        else:
            pole = Vector((-1, 0.25, 0.85))
        reference = axes @ Vector((0.28, -1, 0))
    else:
        pole = Vector((0.76, 0.47, -0.72))
        reference = axes @ Vector((-1, 0.14, 0))
    # The shaft crosses the palm diagonally. Preserve its tilt in the hand
    # while letting the wrist roll towards the solved forearm.
    across = Quaternion((1, 0, 0), radians(tilt))
    direction = reference
    for _ in range(5):
        y = (direction - shaft * direction.dot(shaft)).normalized()
        wrist = Matrix((y.cross(shaft), y, shaft)).transposed().to_quaternion() @ across
        centre = api.solve_hand(arm, world, side, target, wrist, palm, pole=pole)
        fore = world[side + "Hand"].translation - world[side + "LowerArm"].translation
        direction = fore.normalized() + reference * 0.16
    return centre


def _shaft(api, axes, right, action):
    # The actual shaft centre in halberd.glb drifts 12.5 mm per metre.
    # Align its centreline, keeping the hook down during the thrust.
    # The guard falls with his hand still on the same section of the shaft.
    grip = 0.284 if action in ("idle", "hit") else -0.18
    rotation = axes @ Quaternion((1, 0, 0), radians(0.716))
    handle = Vector((0.0002, -0.0044 + 0.0125 * grip, grip))
    return api.frame(rotation, right - rotation @ handle)


def solve(arm, world, body, primary, secondary, relaxation, action, api):
    axes = api.weapon_axes(*primary[3:])
    right = _grip(arm, world, "Right", TO_BLENDER @ Vector(primary[:3]), axes, api, action)
    if action == "attack":
        # The fourth pose channel carries the distance between the two palms.
        _grip(arm, world, "Left", right + relaxation * (axes @ UP), axes, api, action)
    else:
        api.solve_hand(arm, world, "Left", TO_BLENDER @ Vector(secondary), tucked=True)
    return world, {"halberd": _shaft(api, axes, right, action)}


def fall_grip(arm, world, tick, api):
    """Keep the butt clear of the chest until the fingers release on tick 12."""
    x, y, z, yaw, pitch = {
        8: (-0.425, 0.905, -0.305, -20, -16),
        12: (-0.55, 0.68, -0.65, -25, -9),
    }[tick]
    axes = api.weapon_axes(yaw, pitch)
    right = _grip(arm, world, "Right", TO_BLENDER @ Vector((x, y, z)), axes, api, "hit")
    return _shaft(api, axes, right, "hit")
