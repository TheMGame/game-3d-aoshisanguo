"""Build the wall and wall-tower meshes used by the city scenes."""

import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image


DECK = 4.85
HALF_WIDTH = 3.2
U_REPEAT = 4.8
V_REPEAT = {"Masonry": 2.4, "Paving": 3.6, "Coping": 1.8}
STONE = "Masonry"
PAVING = "Paving"
COPING = "Coping"

surfaces = {name: [[], [], [], [], []] for name in V_REPEAT}
views, accessors, meshes = [], [], []
binary = bytearray()


def quad(a, b, c, d, facing, material=STONE, shade=1.0):
    points = np.array([a, b, c, d], dtype=float)
    normal = np.cross(points[1] - points[0], points[2] - points[0])
    area = np.linalg.norm(normal)
    if area < 1e-7:
        # An arch panel becomes a triangle at the crown.
        normal = np.cross(points[2] - points[0], points[3] - points[0])
        area = np.linalg.norm(normal)
        if area < 1e-7:
            return
    normal /= area
    if np.dot(normal, facing) < 0:
        points = points[::-1]
        normal *= -1
    if abs(normal[1]) > 0.8:
        uv = points[:, [0, 2]]
    else:
        uv = points[:, [0 if abs(normal[2]) > 0.5 else 2, 1]]
    vertices, normals, uvs, colors, indices = surfaces[material]
    first = len(vertices)
    vertices.extend(points)
    normals.extend([normal] * 4)
    uvs.extend(uv / (U_REPEAT, V_REPEAT[material]))
    light = shade * np.interp(points[:, 1], [-0.14, 3.1], [0.68, 1.0])
    colors.extend((value,) * 3 for value in light)
    for triangle in ((0, 1, 2), (0, 2, 3)):
        p, q, r = points[list(triangle)]
        if np.linalg.norm(np.cross(q - p, r - p)) > 1e-7:
            indices.extend(first + i for i in triangle)


def block(l, r, f, b, low, high, material=STONE, top=None, shade=1.0):
    quad((l, high, f), (r, high, f), (r, high, b), (l, high, b),
         (0, 1, 0), top or material, shade)
    for x, normal in [(l, -1), (r, 1)]:
        quad((x, low, f), (x, low, b), (x, high, b), (x, high, f),
             (normal, 0, 0), material, shade)
    for z, normal in [(f, -1), (b, 1)]:
        quad((l, low, z), (r, low, z), (r, high, z), (l, high, z),
             (0, 0, normal), material, shade)


def body(l, r, f, b, deck_shade=1.0):
    # The battered base and the raised string course make the deck thickness legible.
    foot = 0.36
    quad((l, DECK, f), (r, DECK, f), (r, DECK, b), (l, DECK, b),
         (0, 1, 0), PAVING, deck_shade)
    for x, normal in [(l, -1), (r, 1)]:
        quad((x, -0.14, f - foot), (x, -0.14, b + foot),
             (x, DECK, b), (x, DECK, f), (normal, 0, 0))
    for z, sign in [(f, -1), (b, 1)]:
        quad((l, -0.14, z + sign * foot), (r, -0.14, z + sign * foot),
             (r, DECK, z), (l, DECK, z), (0, 0, sign))
        block(l, r, z - 0.13, z + 0.13, DECK - 0.19, DECK - 0.035, COPING)


def merlon(l, r, f, b, base):
    block(l, r, f, b, base, base + 0.35)
    inset = min((r - l) * 0.18, 0.1)
    block(l + inset, r - inset, f + 0.045, b - 0.045, base + 0.35, base + 0.64)
    block(l + inset - 0.035, r - inset + 0.035, f + 0.012, b - 0.012,
          base + 0.64, base + 0.75, COPING)


def parapet(l, r, f, b, base, across=False, battlements=True):
    block(l, r, f, b, base, base + 0.29)
    block(l, r, f - (0 if across else 0.034), b + (0 if across else 0.034),
          base + 0.29, base + 0.37, COPING)
    if battlements:
        start, end = (f, b) if across else (l, r)
        count = max(1, round((end - start) / 1.49))
        step = (end - start) / count
        for i in range(count):
            mid = start + (i + 0.5) * step
            a, c = mid - 0.28 * step, mid + 0.28 * step
            if across:
                merlon(l, r, a, c, base + 0.37)
            else:
                merlon(a, c, f, b, base + 0.37)


def wall(l, r, battlements=True):
    body(l, r, -HALF_WIDTH, HALF_WIDTH)
    parapet(l, r, -HALF_WIDTH, -HALF_WIDTH + 0.37, DECK, battlements=False)
    parapet(l, r, HALF_WIDTH - 0.49, HALF_WIDTH, DECK, battlements=battlements)


def tower():
    l, r = -2.48, 2.48
    f, b = -3.43, 3.66
    roof = DECK + 2.58
    wall(-5.0, l)
    wall(r, 5.0)
    body(l, r, f, b, deck_shade=0.76)
    spring = DECK + 0.61
    radius, rise = 1.96, 1.44
    block(l, r, f, -radius, DECK, roof - 0.15)
    # Recessed openings on the outward face terminate in masonry behind the jambs.
    block(l, r, radius, b - 0.41, DECK, roof - 0.15, shade=0.72)
    slot_edges = [l, -1.24, -0.70, 0.70, 1.24, r]
    for a, c in zip(slot_edges[::2], slot_edges[1::2]):
        block(a, c, b - 0.41, b, DECK, roof - 0.15)
    for a, c in zip(slot_edges[1::2], slot_edges[2::2]):
        block(a, c, b - 0.41, b, DECK, DECK + 0.45)
        for t0, t1 in zip(np.linspace(0, np.pi, 9)[:-1], np.linspace(0, np.pi, 9)[1:]):
            x0, x1 = (a + c) / 2 + (c - a) / 2 * np.cos([t0, t1])
            y0, y1 = DECK + 1.25 + 0.23 * np.sin([t0, t1])
            quad((x0, y0, b), (x1, y1, b), (x1, roof - 0.15, b),
                 (x0, roof - 0.15, b), (0, 0, 1))
            quad((x0, y0, b), (x1, y1, b), (x1, y1, b - 0.41),
                 (x0, y0, b - 0.41), (0, -1, 0), shade=0.78)
        for x, sign in [(a, 1), (c, -1)]:
            quad((x, DECK + 0.45, b), (x, DECK + 1.25, b),
                 (x, DECK + 1.25, b - 0.41), (x, DECK + 0.45, b - 0.41),
                 (sign, 0, 0), shade=0.78)
    arch_steps = np.linspace(0, np.pi, 15)
    for t0, t1 in zip(arch_steps[:-1], arch_steps[1:]):
        angles = [t0, t1]
        z0, z1 = radius * np.cos(angles)
        y0, y1 = spring + rise * np.sin(angles)
        for x, sign in [(l, -1), (r, 1)]:
            quad((x, y0, z0), (x, y1, z1), (x, roof - 0.15, z1),
                 (x, roof - 0.15, z0), (sign, 0, 0))
            lip = x + sign * 0.045
            outer_z = (radius + 0.22) * np.cos(angles)
            outer_y = spring + (rise + 0.22) * np.sin(angles)
            quad((lip, y0, z0), (lip, y1, z1),
                 (lip, outer_y[1], outer_z[1]), (lip, outer_y[0], outer_z[0]),
                 (sign, 0, 0), COPING, 0.83)
        quad((l, y0, z0), (r, y0, z0), (r, y1, z1), (l, y1, z1),
             (0, -1, 0), shade=0.60)
    for x in (l, r):
        lip = x + (-0.045 if x == l else 0.045)
        for z, sign in [(-radius, -1), (radius, 1)]:
            block(min(x, lip), max(x, lip), min(z, z + sign * 0.22),
                  max(z, z + sign * 0.22), DECK, spring, COPING, shade=0.83)
    block(l - 0.085, r + 0.085, f - 0.085, b + 0.085, roof - 0.15, roof,
          COPING, PAVING)
    for z in (f, b - 0.46):
        parapet(l, r, z, z + 0.46, roof)
    for x in (l, r - 0.46):
        parapet(x, x + 0.46, f + 0.46, b - 0.46, roof, across=True)


def store(data, component_type=None, kind=None):
    start = len(binary)
    payload = data if isinstance(data, bytes) else data.tobytes()
    binary.extend(payload)
    binary.extend(b"\0" * (-len(binary) % 4))
    views.append(dict(buffer=0, byteOffset=start, byteLength=len(payload)))
    if component_type is None:
        return len(views) - 1
    info = dict(bufferView=len(views) - 1, componentType=component_type,
                count=len(data), type=kind)
    if kind == "VEC3":
        info.update(min=data.min(0).tolist(), max=data.max(0).tolist())
    accessors.append(info)
    return len(accessors) - 1


def finish(name):
    primitives = []
    for material, arrays in enumerate(surfaces.values()):
        *attributes, indices = arrays
        if not indices:
            continue
        attrs = {key: store(np.asarray(values, "<f4"), 5126, kind)
                 for key, values, kind in zip(
                     ("POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0"),
                     attributes, ("VEC3", "VEC3", "VEC2", "VEC3"))}
        primitives.append(dict(attributes=attrs, material=material,
                               indices=store(np.asarray(indices, "<u2"), 5123, "SCALAR")))
        for array in arrays:
            array.clear()
    meshes.append(dict(name=name, primitives=primitives))


def stone_maps(seed, rows, columns, tint, mortar, variation):
    """Periodic joints with individual stone colors and shallow relief."""
    size = 512
    rng = np.random.default_rng(seed)
    y, x = np.indices((size, size), dtype=float) / size
    warp = np.sin(2 * np.pi * (x * 13 + y * 7)) + 0.55 * np.sin(2 * np.pi * (x * 27 - y * 19))
    course = ((y + 0.00165 * warp) % 1.0) * rows
    row = course.astype(int) % rows
    shifted = (x + (row % 2) * 0.5 / columns + 0.00145 * warp) % 1.0
    joint_u = np.empty_like(x)
    tone = np.empty_like(x)
    for i in range(rows):
        breaks = np.linspace(0, 1, columns + 1)
        breaks[1:-1] += rng.uniform(-0.21, 0.21, columns - 1) / columns
        select = row == i
        u = shifted[select]
        stone = np.minimum(np.searchsorted(breaks, u, side="right") - 1, columns - 1)
        joint_u[select] = np.minimum(u - breaks[stone], breaks[stone + 1] - u) * size
        tone[select] = rng.normal(0, variation, columns)[stone]
    row_fraction = course % 1.0
    joint_v = np.minimum(row_fraction, 1.0 - row_fraction) * size / rows
    joint = np.minimum(joint_u, joint_v)
    edge = np.exp(-((joint / mortar) ** 1.6))
    grain = rng.normal(0, 2.9, x.shape)
    for frequency, amplitude in [(3, 9), (9, 6.2), (27, 5.1), (61, 3.2)]:
        field = Image.fromarray(rng.integers(0, 256, (frequency, frequency), dtype="uint8"))
        tiles = Image.new("L", (3 * frequency, 3 * frequency))
        for a in range(3):
            for b in range(3):
                tiles.paste(field, (a * frequency, b * frequency))
        smooth = tiles.resize((3 * size, 3 * size), Image.Resampling.BICUBIC)
        grain += (np.asarray(smooth.crop((size, size, 2 * size, 2 * size)), float) / 128 - 1) * amplitude
    bright_edge = 7 * np.exp(-((joint_v - mortar * 1.72) / 1.24) ** 2) * (row_fraction < 0.5)
    value = tone + grain - 41 * edge + bright_edge
    rgb = np.clip(value[:, :, None] + np.asarray(tint), 0, 255).astype("uint8")
    height = (1 - edge) * (2.0 + tone * 0.018) + grain * 0.022
    dx = np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    dy = np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    normal = np.stack((-dx, dy, np.full_like(dx, 2.7)), axis=2)
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    normal_rgb = np.clip(normal * 127.5 + 127.5, 0, 255).astype("uint8")
    return rgb, normal_rgb


def main():
    wall(-2.24, 2.24)
    finish("Wall")
    tower()
    finish("Tower")
    wall(-2.24, 2.24, battlements=False)
    finish("Approach")
    images, textures, materials = [], [], []
    palettes = [(12, 9, (108, 102, 91), 2.15, 7.5),
                (6, 6, (122, 119, 107), 1.8, 5.0),
                (8, 7, (99, 102, 97), 1.85, 5.5)]
    for index, (name, palette) in enumerate(zip(surfaces, palettes)):
        for suffix, pixels in zip(("stone", "normal"), stone_maps(index + 10, *palette)):
            data = io.BytesIO()
            kind = "PNG" if suffix == "normal" else "JPEG"
            Image.fromarray(pixels).save(data, kind, quality=94)
            textures.append(dict(source=len(images)))
            images.append(dict(name=f"Wall{name}_{suffix}", bufferView=store(data.getvalue()),
                               mimeType=f"image/{kind.lower()}"))
        materials.append(dict(name=name, normalTexture=dict(index=2 * index + 1, scale=0.65),
                              pbrMetallicRoughness=dict(baseColorTexture=dict(index=2 * index),
                                                       roughnessFactor=0.96, metallicFactor=0)))
    gltf = dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=list(range(len(meshes))))],
                nodes=[dict(name=m["name"], mesh=i) for i, m in enumerate(meshes)],
                meshes=meshes, materials=materials, images=images, textures=textures,
                accessors=accessors, bufferViews=views, buffers=[dict(byteLength=len(binary))])
    doc = json.dumps(gltf, separators=(",", ":")).encode()
    doc += b" " * (-len(doc) % 4)
    out = Path(__file__).resolve().parents[2] / "client/assets/buildings/wall_segment/wall_masonry_repaired.glb"
    header = struct.pack("<4sIIII", b"glTF", 2, len(doc) + len(binary) + 28, len(doc), 0x4e4f534a)
    out.write_bytes(header + doc + struct.pack("<II", len(binary), 0x004e4942) + binary)


if __name__ == "__main__":
    main()
