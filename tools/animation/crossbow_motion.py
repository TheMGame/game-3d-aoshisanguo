"""弩兵. The trigger, support hand and bolt all move in the stock's frame."""

from dataclasses import replace
from math import cos, pi, sin

from archer_native import FPS, TO_BLENDER, mounted_pose
from mathutils import Matrix, Vector
from troop_steps import pose_curve, stance, walk_pose

# Crossbow-local metres, measured from the butt along +Z. Keep the support
# hand behind the string and on the underside of the fore-end.
TRIGGER = Vector((-0.036, -0.018, 0.185))
SUPPORT = Vector((0.010, -0.021, 0.387))
PALMS = {"Right": Vector((-0.024, 0.053, 0)), "Left": Vector((0.025, 0.053, 0))}

# Rear palm (left, up, forward), azimuth, elevation, torso turn and lean.
READY = (-0.157, 1.055, 0.270, 34, -13, -13, 4)
RIDE = (-0.163, 1.356, 0.293, 30, 8, -15, 4)
AIM = (-0.084, 1.333, 0.268, 0, 0, -31, 7)
RIDE_AIM = (-0.084, 1.465, 0.268, 0, 0, -31, 7)


def _shoot(mounted, tick, ticks):
    # Drawings 3 and 4 hold the sight line through the actual release.
    # Let the butt come back a little *after* the bolt has departed.
    start, sight = (RIDE, RIDE_AIM) if mounted else (READY, AIM)
    rows = [
        start,
        (-0.123, 1.418, 0.302, 10, 5, -24, 6) if mounted else (-0.122, 1.212, 0.302, 12, -5, -23, 6),
        sight,
        sight,
        (-0.087, sight[1] + 0.009, 0.252, 0, 1.8, -32, 6),
        (-0.143, 1.375, 0.283, 20, 5, -22, 5) if mounted else (-0.144, 1.136, 0.288, 20, -10, -22, 5),
        start,
    ]
    return pose_curve(rows, tick, [*ticks[:4], ticks[3] + 2, *ticks[4:]])


def sample(unit, action, tick, ticks):
    phase = tick / ticks[-1]
    wave = sin(2 * pi * phase)
    mounted = action.startswith("mounted")
    body = mounted_pose() if mounted else stance("crossbowman", "shoot" if action == "attack" else action)
    loose = (0.370, 0.812, 0.118)
    release = 0
    if action in ("attack", "mounted_attack"):
        row = _shoot(mounted, tick, ticks)
    elif action in ("walk", "run"):
        running = action == "run"
        body = walk_pose("crossbowman", phase, running)
        # Carry the weight close to the breastplate. The right arm comes
        # forward with the left boot while the muzzle lags behind the step.
        bob = body.hips[1] - 0.85
        row = (
            -0.174 + body.hips[0], 1.084 + 0.5 * bob, 0.314 + 0.028 * wave + 0.024 * running,
            38 + 5 * wave, 18 - 2 * cos(4 * pi * phase), body.turn - 11, body.lean,
        )
    elif action == "mounted_idle":
        row = list(RIDE)
        row[1] += 0.012 * wave
        row[4] += 1.5 * wave
    elif action == "hit":
        release = phase
        recoil = (-0.504, 0.985, 0.048, -30, -37, -14, -30)
        row = tuple(a + (b - a) * release for a, b in zip(READY, recoil))
        body = replace(body, hips=(0, 0.867 - 0.084 * release, -0.023 - 0.072 * release))
        loose = (0.470, 1.326, 0.107)
    elif action == "idle":
        # Group 17: let the left hand go, lower the stock beside the right
        # thigh, rest there for the two long drawings, then take the weight.
        low = (-0.345, 0.820, 0.185, -8, -63, 2, 8, 1)
        rows = [
            (*READY, 0), (*READY, 0),
            (-0.277, 0.915, 0.258, 5, -37, -5, 6, 0.79),
            low, low, low,
            (-0.238, 0.976, 0.280, 18, -31, -7, 6, 0.42),
            (*READY, 0),
        ]
        times = [0, ticks[1] - 9, *ticks[1:4], ticks[4] - 7, *ticks[4:]]
        *row, release = pose_curve(rows, tick, times)
        row[1] += 0.009 * sin(4 * pi * phase)
    elif action == "idle_alt18":
        shift = (-0.161, 1.109, 0.301, 39, -7, -18, 7)
        row = list(pose_curve([READY, READY, shift, shift, READY, READY], tick, [0, ticks[1] - 6, *ticks[1:]]))
        row[1] += 0.009 * wave
    else:
        raise ValueError(action)
    body = replace(body, turn=row[5], lean=row[6], heading=0, bank=0, arrow=False)
    return body, tuple(row[:5]), loose, release


def fit_grips(arm, body, unit):
    """Fit the quiver and both grips on the crossbowman's welded body mesh."""
    # The upper quiver sits above the collar. The generic neck weights
    # otherwise swivel the feathers with the head and shear the case.
    quiver = [v.index for v in body.data.vertices if v.co.y > 0.128 and v.co.z > 1.12]
    for group in body.vertex_groups:
        group.remove(quiver)
    body.vertex_groups["Chest"].add(quiver, 1.0, "REPLACE")
    for side, palm in PALMS.items():
        sign = 1 if side == "Left" else -1
        bone = arm.data.bones[side + "Hand"]
        group = body.vertex_groups[bone.name].index
        shape = body.data.shape_keys.key_blocks[side + "Grip"]
        inverse = bone.matrix_local.inverted()
        for vertex in body.data.vertices:
            shape.data[vertex.index].co = vertex.co
            if not any(g.group == group and g.weight > 0.25 for g in vertex.groups):
                continue
            p = inverse @ vertex.co
            if p.y <= palm.y:
                continue
            radius = max(0.022, 0.030 - 0.42 * sign * p.x)
            angle = (p.y - palm.y) / 0.029
            p.x = palm.x - sign * radius * cos(angle)
            p.y = palm.y + radius * sin(angle)
            shape.data[vertex.index].co = bone.matrix_local @ p


def _hold(arm, world, side, contact, inward, pole, api):
    # Roll the forearm toward the underside of the stock, then recompute
    # the elbow with the palm offset. This avoids bending the wrist to aim.
    palm = PALMS[side]
    api.solve_hand(arm, world, side, contact, palm=palm, pole=pole)
    for _ in range(4):
        fore = world[side + "Hand"].translation - world[side + "LowerArm"].translation
        y = fore.normalized()
        z = inward.cross(y).normalized()
        wrist = Matrix((y.cross(z), y, z)).transposed().to_quaternion()
        centre = api.solve_hand(arm, world, side, contact, wrist, palm, pole=pole)
    return centre


def solve(arm, world, unit, body, primary, secondary, relaxation, action, api):
    axes = api.weapon_axes(*primary[3:])
    grip = TO_BLENDER @ Vector(primary[:3])
    right = _hold(
        arm, world, "Right", grip, axes @ Vector((-1, -0.26, 0)), Vector((-1, 0.64, -0.77)), api
    )
    stock = api.frame(axes, right - axes @ TRIGGER)
    target = (stock @ SUPPORT).lerp(TO_BLENDER @ Vector(secondary), relaxation)
    # As the fingers open, arc the wrist clear of the belt and the limb.
    arc = (0.141, -0.163, 0.038) if action == "hit" else (0.100, -0.076, 0.086)
    target += Vector(arc) * sin(pi * relaxation)
    inward = (axes @ Vector((-0.55, 1, 0))).lerp(Vector((-1, 0, 0.12)), relaxation)
    _hold(arm, world, "Left", target, inward, Vector((0.59, 0.21, -1)), api)
    return world, {"crossbow": stock}


def left_grip(action, tick, times):
    if action == "idle":
        start = round(times[1] * FPS)
        end = round(times[5] * FPS)
        opening = min(1, max(0, (tick - start + 9) / 6), max(0, (end + 5 - tick) / 6))
    elif action in ("hit", "death"):
        opening = min(1, tick / 3)
    else:
        opening = 0
    return 1 - 0.84 * opening


def setup_bolt(bolt):
    # The supplied arrow points along -X. Seat it on top of the +Y rail.
    bolt.rotation_euler.y = pi / 2
    bolt.location = (0, 0.027, 0.302)


def key_bolt(bolt, action, tick, release):
    fired = action in ("attack", "mounted_attack") and tick >= release
    # Retract the rendered length from the nock end on the handoff to
    # the game's projectile. The point never travels back into the stock.
    bolt.location.z = 0.80 if fired else 0.302
    bolt.scale = (0.0001 if fired or action == "death" else 0.666,) * 3
    bolt.keyframe_insert(data_path="location", frame=tick)
    bolt.keyframe_insert(data_path="scale", frame=tick)
