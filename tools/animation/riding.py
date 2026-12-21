"""Shared horse and rider coordinates in Blender space. +Z up, -Y forward."""

from math import cos, pi, sin

import numpy as np
from mathutils import Matrix, Vector

MOUNT = "../warhorse/warhorse.glb"
WALK = 28
REST = 28
CAPES = {"DefenderRig", "WarriorRig", "MysticRig"}


def cape_factor(vertices):
    """The three long white mantles are welded to the back of each robe."""
    x, y, z = vertices[:, :3].T
    edge = 0.068 + np.maximum(0, 0.9 - z) * 0.082
    return (
        np.clip((y - edge) / 0.052, 0, 1)
        * np.clip((1.23 - z) / 0.32, 0, 1)
        * np.clip((z - 0.10) / 0.095, 0, 1)
        * np.clip((0.55 - np.abs(x) - np.maximum(0, z - 0.56) * 0.64) / 0.09, 0, 1)
    )


def cape_weights(vertices, bones, weights):
    index = {b.name: i for i, b in enumerate(bones)}
    factor = cape_factor(vertices)
    weights /= weights.sum(axis=0)
    weights *= 1 - factor
    weights[index["Hips"]] += factor * 0.85
    weights[index["Spine"]] += factor * 0.15


def pitch_at(point, angle):
    return Matrix.Translation(point) @ Matrix.Rotation(angle, 4, "X") @ Matrix.Translation(-point)


def gallop_back(tick):
    # One compression on the forelegs and one rise into suspension per stride.
    # Rotate about the seat so both separately exported rigs follow the same arc.
    a = 2 * pi * tick / WALK
    shift = Vector((0.009 * sin(a), 0.011 * sin(a + 0.6), 0.046 * cos(a + 1.48)))
    return Matrix.Translation(shift) @ pitch_at(Vector((0, 0.12, 1.22)), 0.071 * sin(a - 0.33))


def seat(world, action, tick, props=None):
    moving = action == "mounted_walk"
    a = 2 * pi * tick / (WALK if moving else REST)
    offset = Vector((0, 0.081, 0.386))
    if not moving:
        offset += Vector((0.007 * sin(a), 0, 0.004 * sin(a)))
        for matrix in world.values():
            matrix.translation += offset
        if props:
            for matrix in props.values():
                matrix.translation += offset
        return
    # Fold at the waist to absorb the landing. Arms and held equipment move
    # together, while the pelvis and legs remain fitted to the saddle.
    base = gallop_back(tick) @ Matrix.Translation(offset)
    torso = base @ pitch_at(world["Spine"].translation, 0.20 - 0.081 * sin(a - 0.74))
    gaze = torso @ pitch_at(world["Neck"].translation, -0.15)
    for name, matrix in world.items():
        transform = torso
        if name == "Hips" or name.endswith(("Leg", "Foot", "Toes")):
            transform = base
        elif name in ("Head", "Neck"):
            transform = gaze
        world[name] = transform @ matrix
    if props:
        for name, matrix in props.items():
            props[name] = torso @ matrix


def fit_seated_cloth(arm, body, world, shape):
    """Drape the split skirts over the horse, using the actual four-weight skin.

    Work in the mounted rest pose and invert the skinning transform back
    into a single corrective shape. Foot and arm clips keep their own fit.
    """
    bones = list(arm.data.bones)
    matrices = np.array([np.array(world[b.name] @ b.matrix_local.inverted()) for b in bones])
    skin = np.zeros((len(body.data.vertices), 4, 4))
    indices = {b.name: i for i, b in enumerate(bones)}
    for v in body.data.vertices:
        for weight in v.groups:
            index = indices[body.vertex_groups[weight.group].name]
            skin[v.index] += matrices[index] * weight.weight
    skin /= skin[:, 3:4, 3:4]
    vertices = np.array([(*v.co, 1.0) for v in body.data.vertices])
    x, y, z = np.einsum("vij,vj->vi", skin, vertices)[:, :3].T
    # The cloth crosses the seat in the middle and hangs down beside the
    # barrel. Use the original lateral coordinate for the central folds.
    central = np.abs(x) < 0.31
    mask = central & (z < 1.29) & (y > -0.26) & (y < 0.41) & (vertices[:, 2] < 1.0)
    center = np.maximum(0, 1 - np.abs(x) / 0.23)
    width = 0.276
    top = 1.238 + np.clip((0.025 - y) * 0.33, 0, 0.1)
    angle = np.arctan2(np.abs(x) / width, np.maximum(0.0, z - 0.915) / 0.325 + center**3)
    push_x = np.maximum(0, width * np.sin(angle) - np.abs(x))
    push_z = np.maximum(0, (top - 0.915) * np.cos(angle) + 0.915 - z)
    push_z *= np.minimum(1, np.cos(angle) * 5)
    for i in np.flatnonzero(mask):
        dx = np.sign(x[i]) * push_x[i]
        dz = push_z[i]
        if abs(dx) + dz < 0.001:
            continue
        delta = np.linalg.lstsq(skin[i, :3, :3], [dx, 0, dz], rcond=0.1)[0]
        # Prevent a thin, heavily blended hem from folding back through itself.
        delta *= min(1, 0.27 / max(np.linalg.norm(delta), 0.001))
        shape.data[int(i)].co = vertices[i, :3] + delta
    if arm.name not in CAPES:
        return
    # Sweep the lower mantle back across the croup instead of folding it
    # up against the shins when the knees bend.
    amount = np.minimum(1, cape_factor(vertices) * 2.5)
    for i in np.flatnonzero(amount > 0):
        u, v, h = vertices[i, :3]
        trailing = max(0, 0.94 - h)
        # Draw the cape into longitudinal folds on the sides of the croup.
        # The same arc length covers less depth near the two outer corners.
        spread = min(1, abs(u) / 0.40)
        back = 0.165 + v * 0.67 + trailing * (0.58 - 0.23 * spread)
        high = max(h + 0.48, 1.33 - spread**2 * (0.20 + 0.25 * trailing))
        high += 0.015 * sin(48 * u)
        across = 0.305 * np.tanh(u / 0.223) + 0.065 * u
        delta = np.linalg.lstsq(skin[i, :3, :3], [across - x[i], back - y[i], high - z[i]], rcond=0.1)[0]
        current = np.array(shape.data[int(i)].co)
        shape.data[int(i)].co = current + amount[i] * (vertices[i, :3] + delta - current)
    # Relax irregularly spaced triangles in the fitted pose, keeping the
    # seam at the shoulders pinned to the tunic.
    points = np.array([(*v.co, 1.0) for v in shape.data])
    target = np.einsum("vij,vj->vi", skin, points)[:, :3]
    edges = np.asarray([edge.vertices[:] for edge in body.data.edges])
    a, b = np.vstack((edges, edges[:, ::-1])).T
    count = np.bincount(a, minlength=len(points)).clip(1)
    blend = np.clip((vertices[:, 1] - 0.04) / 0.08, 0, 1) * np.clip((1.1 - vertices[:, 2]) / 0.3, 0, 1)
    blend *= np.clip((vertices[:, 2] - 0.095) / 0.05, 0, 1)
    for _ in range(5):
        avg = np.stack([np.bincount(a, weights=row[b], minlength=len(points)) / count for row in target.T]).T
        target += (avg - target) * (0.50 * blend[:, None])
    for i in np.flatnonzero(blend > 0):
        rhs = target[i] - [x[i], y[i], z[i]]
        shape.data[int(i)].co = vertices[i, :3] + np.linalg.lstsq(skin[i, :3, :3], rhs, rcond=0.1)[0]
