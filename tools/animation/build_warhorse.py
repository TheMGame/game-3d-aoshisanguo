"""Build the shared riding horse from the unladen mesh used by the merchant."""

import sys
from math import cos, pi, sin, sqrt
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "character")]
from build_infantry_motion import ASSETS, FPS, keys_transform, stash
from merchant_horse import (
    LEGS,
    OFFSET,
    animate_horse,
    control_bones,
    cords,
    horse_weights,
    skin,
    solid,
)
from riding import REST, WALK, gallop_back, pitch_at
from troop_steps import pose_curve


# Fetlock position along the horse, hoof clearance and hoof roll in radians,
# every two ticks from touchdown. The contact keys advance at the same rate
# on all four legs. During recovery the knees fold before the toes reach out.
FORE = [
    (-.625, 0, 0), (-.465, 0, 0), (-.305, 0, 0), (-.145, 0, 0), (.015, 0, 0),
    (.153, .090, .48), (.168, .194, .94), (.076, .286, 1.20), (-.082, .331, 1.25),
    (-.254, .346, 1.06), (-.474, .318, .66), (-.684, .245, .13),
    (-.822, .159, -.32), (-.759, .064, -.20),
]
HIND = [
    (.089, 0, 0), (.249, 0, 0), (.409, 0, 0), (.569, 0, 0), (.729, 0, 0),
    (.882, .042, .33), (1.017, .125, .72), (1.055, .202, .96), (.968, .254, 1.04),
    (.805, .270, .92), (.573, .256, .71), (.320, .212, .48),
    (.107, .149, .20), (.002, .072, -.07),
]
# Touchdown tick and distance between each sole and the bind-pose floor.
CONTACT = {"HindR": (23, .015), "HindL": (27, .016), "ForeR": (0, .001), "ForeL": (7, 0)}


def gallop(tick):
    saddle = gallop_back(tick)
    a = 2 * pi * tick / WALK
    mane = saddle @ pitch_at(Vector((0, -.30, 1.05)), .087 * sin(a - .88))
    world = {
        "Saddle": saddle,
        "Mane": mane,
        "Muzzle": mane @ pitch_at(Vector((0, -.65, 1.41)), -.056 * sin(a - 1.25)),
        "Tail": saddle @ pitch_at(Vector((0, .79, 1.03)), .60 + .13 * sin(a - 1.36)),
    }
    for leg, (contact, sole) in CONTACT.items():
        fore = leg.startswith("Fore")
        curve = FORE if fore else HIND
        t = (tick - contact) % WALK
        # Wrap the two neighbours as well, keeping the tangent across frame 0.
        y, lift, roll = pose_curve([curve[-1], *curve, *curve[:2]], t, range(-2, WALK + 4, 2))
        top, mid, ankle = map(Vector, LEGS[leg])
        foot = Vector((ankle.x, y, ankle.z - sole + lift))
        root = saddle @ top
        upper, lower = (mid - top).length, (ankle - mid).length
        ray = foot - root
        direction = ray.normalized()
        # Let the shoulder and hip glide as the leg reaches, without
        # stretching the cannon bone or snapping a straight knee backwards.
        excess = ray.length - upper - lower
        root += direction * (.5 * (excess + sqrt(excess**2 + .026**2)))
        distance = (foot - root).length
        reach = (upper**2 - lower**2 + distance**2) / (2 * distance)
        bend = Vector((0, -1 if fore else 1, 0))
        bend = (bend - direction * bend.dot(direction)).normalized()
        joint = root + direction * reach + bend * sqrt(max(0, upper**2 - reach**2))
        for key, u, v, start, end in (
            (leg, top, mid, root, joint), (leg + "Shin", mid, ankle, joint, foot)
        ):
            rot = (v - u).rotation_difference(end - start).to_matrix().to_4x4()
            world[key] = Matrix.Translation(start) @ rot @ Matrix.Translation(-u)
        world[leg + "Hoof"] = Matrix.Translation(foot - ankle) @ pitch_at(ankle, roll)
    return world


def panel(arm, name, rows, material, thickness):
    cols = len(rows[0])
    faces = []
    for i in range(len(rows) - 1):
        for j in range(cols - 1):
            k = i * cols + j
            faces.append((k, k + 1, k + 1 + cols, k + cols))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([p for row in rows for p in row], [], faces)
    mesh.materials.append(material)
    for face in mesh.polygons:
        face.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    solidify = obj.modifiers.new("Thickness", "SOLIDIFY")
    solidify.thickness = thickness
    solidify.offset = 0
    bpy.ops.object.modifier_apply(modifier=solidify.name)
    skin(obj, arm, lambda p, i: {"Saddle": 1})


def tack(arm):
    leather = solid("Oiled hide", (0.090, 0.027, 0.009))
    red = solid("Madder saddle cloth", (0.205, 0.022, 0.009))
    gold = solid("Brass edging", (0.54, 0.28, 0.073))
    gold.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 0.52

    def strap(name, paths, radius, material, joint="Saddle"):
        obj = cords(name, paths, radius, material)
        skin(obj, arm, lambda p, i: {joint: 1})

    # Curved blanket over the barrel, with a longer rear skirt and bound hem.
    cloth = []
    for i in range(17):
        v = i / 16
        y = -0.14 + 0.61 * v
        height = 1.182 + 0.063 * (2 * v - 1) ** 2
        row = []
        for j in range(-12, 13):
            a = j * pi / 24
            x = (0.269 + 0.016 * v) * sin(a)
            z = height - (0.33 + 0.09 * v) * (1 - cos(a))
            row.append((x, y, z))
        cloth.append(row)
    panel(arm, "Saddlecloth", cloth, red, 0.014)
    edging = [cloth[0], cloth[-1]] + [[r[j] for r in cloth] for j in (0, -1, 1, -2)]
    strap("Binding", edging, 0.009, gold)
    seat = []
    for i in range(17):
        v = i / 16
        y = -0.078 + 0.402 * v
        z = 1.226 + (2 * v - 1) ** 4 * 0.085
        seat.append([(0.166 * j / 9, y, z - 0.12 * (j / 9) ** 2) for j in range(-9, 10)])
    panel(arm, "Saddle", seat, leather, 0.049)
    strap("Pommel", [seat[0], seat[-1]], 0.025, leather)
    strap("Saddle trim", [[(x, y, z + 0.022) for x, y, z in r] for r in (seat[0], seat[-1])], 0.006, gold)
    girth = [
        [(0.27 * sin(i * pi / 24), y, 0.892 - 0.269 * cos(i * pi / 24)) for i in range(-19, 20)]
        for y in (0.003, 0.036)
    ]
    strap("Girth", girth, 0.021, leather)
    nose = [
        (0.01 + 0.101 * cos(a * pi / 12), -0.876 + 0.099 * sin(a * pi / 12), 1.234 + 0.034 * sin(a * pi / 12))
        for a in range(25)
    ]
    crown = [
        (-0.10, -0.875, 1.226),
        (-0.109, -0.736, 1.378),
        (-0.098, -0.64, 1.498),
        (0.02, -0.638, 1.55),
        (0.135, -0.64, 1.50),
        (0.146, -0.736, 1.378),
        (0.12, -0.875, 1.226),
    ]
    strap("Bridle", [nose, crown], 0.014, leather, "Muzzle")
    rings = [
        [
            (s * 0.114 + 0.01, -0.864 + 0.036 * cos(i * pi / 10), 1.229 + 0.036 * sin(i * pi / 10))
            for i in range(21)
        ]
        for s in (-1, 1)
    ]
    strap("Bit rings", rings, 0.007, gold, "Muzzle")
    # Loop the reins over the pommel so they clear both hands during a two-handed attack.
    lines = []
    for s in (-1, 1):
        lines.append(
            [
                (s * 0.114 + 0.01, -0.865, 1.229),
                (s * 0.15, -0.732, 1.163),
                (s * 0.16, -0.56, 1.174),
                (s * 0.174, -0.38, 1.308),
                (s * 0.175, -0.27, 1.438),
                (s * 0.16, -0.204, 1.477),
                (s * 0.114, -0.104, 1.371),
                (0, -0.078, 1.33),
            ]
        )
    reins = cords("Reins", lines, 0.008, leather)

    def weights(p, index):
        t = min(1, (index // 6 % len(lines[0])) / 5)
        return {"Muzzle": 1 - t, "Saddle": t}

    skin(reins, arm, weights)


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
    bpy.ops.import_scene.gltf(filepath=str(ASSETS / "merchant_horse/merchant_horse.glb"))
    horse = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    for obj in list(bpy.context.scene.objects):
        if obj != horse:
            bpy.data.objects.remove(obj, do_unlink=True)
    horse.name = "Horse"
    bpy.context.view_layer.objects.active = horse
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    arm = bpy.data.objects.new("RidingRig", bpy.data.armatures.new("RidingRig"))
    bpy.context.collection.objects.link(arm)
    names = ["Saddle", "Mane", "Muzzle", "Tail"]
    for leg in LEGS:
        names.extend([leg, leg + "Shin", leg + "Hoof"])
    control_bones(arm, names)
    skin(horse, arm, lambda p, i: horse_weights(p + OFFSET, i))
    tack(arm)
    for name, length in [("march", WALK), ("stand", REST)]:
        arm.animation_data_create().action = bpy.data.actions.new(name)
        previous = {}
        for tick in range(length + 1):
            if name == "march":
                world = gallop(tick)
            else:
                phase = tick / length
                world = {}
                animate_horse(world, Vector(), phase, False, 0.014 * sin(phase * 2 * pi))
                for key in names:
                    world[key] = Matrix.Translation(-OFFSET) @ world[key] @ Matrix.Translation(OFFSET)
            for key in names:
                keys_transform(arm.pose.bones[key], world[key], tick, previous)
        stash(arm, name)
    folder = ASSETS / "warhorse"
    folder.mkdir(exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(folder / "warhorse.glb"),
        export_format="GLB",
        export_animation_mode="NLA_TRACKS",
        export_frame_range=False,
        export_image_format="JPEG",
        export_image_quality=92,
    )


if __name__ == "__main__":
    build()
