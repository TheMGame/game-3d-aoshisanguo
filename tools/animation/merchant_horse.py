"""Pack horse, tack, lead and four-beat walk in Blender space (+Z up, -Y forward)."""

from math import cos, pi, sin, sqrt

import bpy
from mathutils import Matrix, Vector

from charpipe import mesh_ops

OFFSET = Vector((0.91, 1.14, 0))
RING = OFFSET + Vector((-0.080, -0.887, 1.215))
# Shoulder/hip, carpus/hock and fetlock on the asymmetric standing mesh.
LEGS = {
    "ForeL": ((.15, -.33, .85), (.16, -.32, .43), (.13, -.31, .127)),
    "ForeR": ((-.14, -.35, .86), (-.15, -.33, .43), (-.16, -.30, .127)),
    "HindL": ((.14, .48, .86), (.14, .72, .43), (.14, .74, .135)),
    "HindR": ((-.15, .45, .86), (-.16, .61, .43), (-.16, .59, .135)),
}


def smooth(a, b, x):
    t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def control_bones(arm, names):
    # Each control is keyed in stage space. Its bind matrix is the identity.
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    for name in names:
        b = arm.data.edit_bones.new(name)
        b.tail = (0, .1, 0)
    bpy.ops.object.mode_set(mode="OBJECT")


def skin(obj, arm, weights):
    obj.parent = arm
    obj.modifiers.new("Skin", "ARMATURE").object = arm
    for v in obj.data.vertices:
        for name, value in weights(v.co, v.index).items():
            if value > 0:
                group = obj.vertex_groups.get(name) or obj.vertex_groups.new(name=name)
                group.add([v.index], value, "REPLACE")


def solid(name, rgb):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = .84
    return mat


def cords(name, paths, radius, mat):
    """Tube rings, including one vertex ring for each attachment on the lead."""
    verts, faces = [], []
    for path in paths:
        pts = list(map(Vector, path))
        normal = Vector((0, 0, 1))
        for i, p in enumerate(pts):
            axis = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if abs(axis.dot(normal)) > .99:
                normal = Vector((1, 0, 0))
            side = axis.cross(normal).normalized()
            normal = side.cross(axis)
            start = len(verts)
            for j in range(6):
                a = 2 * pi * j / 6
                verts.append(p + radius * (normal * cos(a) + side * sin(a)))
                if i:
                    k = start + j
                    n = start + (j + 1) % 6
                    faces.append((k - 6, n - 6, n, k))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def horse_weights(p, _):
    x, y, z = p - OFFSET
    # Below the rump there is a narrow gap between the long tail and the
    # left hock. Do not interpolate across that gap when the hock swings.
    if z < .57:
        tail = float(z > .33 and y > .812)
    else:
        tail = smooth(.755, .814, y) * smooth(1.14, .85, z)
    if tail:
        return {"Tail": tail, "Saddle": 1 - tail}
    if z >= .98:
        neck = smooth(.98, 1.28, z) * smooth(-.08, -.39, y)
        head = smooth(-.52, -.74, y)
        return {"Muzzle": head, "Mane": neck * (1 - head), "Saddle": (1 - neck) * (1 - head)}
    # Keep the barrel on the saddle. Fade into the limbs at the actual
    # shoulder and haunch, with a rigid sternum between the two forelegs.
    fore = y < .1
    leg = ("Fore" if fore else "Hind") + ("L" if x > 0 else "R")
    if fore:
        socket = smooth(-.13, -.245, y) * (1 - smooth(.54, .70, z) * smooth(-.41, -.56, y))
    else:
        socket = smooth(.285, .445, y) * (1 - smooth(.60, .76, z) * smooth(.62, .79, y))
    side = smooth(.006, .134 if fore else .067, abs(x))
    amount = smooth(.90, .53, z) * socket * (1 - smooth(.50, .596, z) * (1 - side))
    lower = smooth(.54, .32, z)
    hoof = smooth(.18, .075, z)
    return {"Saddle": 1 - amount, leg: amount * (1 - lower),
            leg + "Shin": amount * (lower - hoof), leg + "Hoof": amount * hoof}


def rig_horse(arm, horse, bale):
    names = ["Saddle", "Mane", "Muzzle", "Tail", "ReinHand", "ReinEnd"]
    for leg in LEGS:
        names.extend([leg, leg + "Shin", leg + "Hoof"])
    control_bones(arm, names)
    horse.data.transform(Matrix.Translation(OFFSET))
    skin(horse, arm, horse_weights)
    # Two cloth packs ride either side of the spine.
    for i, sign in enumerate((-1, 1)):
        pack = bale.copy()
        bpy.context.collection.objects.link(pack)
        pack.data = bale.data.copy()
        pack.name = ("NearPack", "FarPack")[i]
        pack.data.transform(Matrix.Translation(OFFSET + Vector((sign * .18, .12, 1.085)))
                            @ Matrix.Rotation(sign * .56, 4, "Y") @ Matrix.Rotation(pi / 2, 4, "Z"))
        skin(pack, arm, lambda p, i: {"Saddle": 1})
    bpy.data.objects.remove(bale, do_unlink=True)
    leather = solid("Halter leather", (.16, .056, .018))
    nose = [(.01 + .097 * cos(a * pi / 8), -.876 + .097 * sin(a * pi / 8),
             1.234 + .034 * sin(a * pi / 8)) for a in range(17)]
    cheek = [(s * .107 + .01, -.869, 1.235) for s in (-1, 1)]
    crown = [cheek[0], (-.098, -.72, 1.37), (-.095, -.64, 1.498), (.02, -.633, 1.534),
             (.132, -.64, 1.493), (.138, -.72, 1.37), cheek[1]]
    bridle = cords("Halter", [nose, crown], .016, leather)
    bridle.data.transform(Matrix.Translation(OFFSET))
    skin(bridle, arm, lambda p, i: {"Muzzle": 1})
    # Blend endpoint translations along a slack cord. No per-frame node updates.
    rope = cords("Lead", [[(t, .3*t, -.60*t*(1-t)) for t in (i/16 for i in range(17))]],
                 .012, solid("Braided hemp", (.54, .28, .085)))
    skin(rope, arm, lambda p, i: {"ReinHand": 1 - (i//6)/16, "ReinEnd": (i//6)/16})


def pivot(point, angle, axis="X"):
    return Matrix.Translation(point) @ Matrix.Rotation(angle, 4, axis) @ Matrix.Translation(-point)


def stride(phase, step, lift):
    # Constant ground speed through contact, smooth return during swing.
    phase %= 1
    if phase < .60:
        return step * (.5 - phase/.60), 0
    u = (phase - .60) / .40
    return step * (smooth(0, 1, u) - .5), lift * sin(pi * u) ** 2


def animate_horse(world, hand, phase, moving, nod):
    a = 2*pi*phase
    bob = .012 * sin(2*a) if moving else .004 * sin(a)
    sway = .017 * sin(a) if moving else .007 * sin(a)
    base = Matrix.Translation((sway, 0, bob))
    world["Saddle"] = base
    world["Tail"] = base @ pivot(OFFSET + Vector((0, .79, 1.03)), .17*sin(a), "Y")
    world["Mane"] = base @ pivot(OFFSET + Vector((0, -.30, 1.05)), nod)
    world["Muzzle"] = world["Mane"] @ pivot(OFFSET + Vector((0, -.65, 1.41)), nod * .56)
    world["ReinHand"] = Matrix.Translation(hand)
    world["ReinEnd"] = Matrix.Translation(world["Muzzle"] @ RING - Vector((1, .3, 0)))
    for leg, offset in zip(LEGS, (.25, .75, 0, .5)):
        top, mid, ankle = [OFFSET + Vector(p) for p in LEGS[leg]]
        travel, height = stride(phase+offset, .40, .115) if moving else (0, 0)
        root = base @ top
        foot = ankle + Vector((0, -travel, height))
        # Solve each knee in the sagittal plane, keeping the hoof level in stance.
        ray = foot - root
        direction = ray.normalized()
        upper, lower = (mid - top).length, (ankle - mid).length
        reach = (upper**2 - lower**2 + ray.length_squared) / (2 * ray.length)
        bend = Vector((0, -1 if leg.startswith("Fore") else 1, 0))
        bend = (bend - direction * bend.dot(direction)).normalized()
        joint = root + direction * reach + bend * sqrt(max(0, upper**2 - reach**2))
        for key, u, v, start, end in ((leg, top, mid, root, joint),
                                     (leg+"Shin", mid, ankle, joint, foot)):
            rot = (v-u).rotation_difference(end-start).to_matrix().to_4x4()
            world[key] = Matrix.Translation(start) @ rot @ Matrix.Translation(-u)
        world[leg+"Hoof"] = Matrix.Translation(foot - ankle)
