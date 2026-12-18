"""Bake the 57 harvestable tree IDs and three brush IDs as one 3D library.

Run python tools/map/build_tree_library.py, then let Godot import the result.
Requires NumPy and Pillow. Generates all vertex and material data from scratch.
Reference names and proportions: docs/original-reference/models-summary.md,
the supplied tree studies, and the project's Multi03 object reference images.
"""

from __future__ import annotations

import json
import re
import struct
from math import cos, pi, sin, tau
from pathlib import Path
from random import Random

import numpy as np
from tree_sprays import atlas

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "client/assets/environment/vegetation/tree_library.glb"

# The original names are numbered. Species here are art-direction choices for
# those silhouettes. Spring/summer and autumn appearances are separate meshes.
OLD = [
    "elm",
    "oak",
    "gold",
    "broadleaf",
    "oak",
    "elm",
    "broadleaf",
    "elm",
    "elm",
    "gold",
]
NEW = [
    "elm",
    "elm",
    "oak",
    "broadleaf",
    "snag",
    "snag",
    "ochre",
    "red",
    "red",
    "elm",
    "elm",
    "broadleaf",
    "broadleaf",
    "gold",
    "gold",
    "oak",
    "oak",
] + ["willow"] * 6
OLD_IDS = [9, 10, 11, 12, 13, 14, 15, 33, 45, 46, *range(61, 71)]
NEW_IDS = [*range(187, 193), 207, 212, 213, *range(223, 237)]
SPECIES = dict(zip(OLD_IDS, OLD * 2)) | dict(zip(NEW_IDS, NEW))
SPECIES.update({k: "bamboo" for k in range(193, 199)})
SPECIES.update({k: "canes" for k in range(199, 207)})
SPECIES.update({k: "brush" for k in range(208, 211)})
UP = np.array([0.0, 1.0, 0.0])
X = np.array([1.0, 0.0, 0.0])


def unit(v):
    return v / max(np.linalg.norm(v), 1e-7)


def radial(a):
    return np.array([cos(a), 0.0, sin(a)])


def along(chain, t):
    index = min(int((len(chain) - 1) * t), len(chain) - 2)
    return chain[index] + (chain[index + 1] - chain[index]) * (
        (len(chain) - 1) * t - index
    )


def tone(color, brightness=1):
    return tuple(np.clip(np.asarray(color) * brightness, 0, 1))


class Tree:
    def __init__(self, code, width, height):
        self.code = code
        self.kind = SPECIES[code]
        self.culms = 0
        self.random = Random(83571 + code)
        self.rand = self.random.uniform
        self.positions, self.normals, self.uv, self.colors, self.indices = (
            [],
            [],
            [],
            [],
            [],
        )
        if self.kind in ("bamboo", "canes"):
            self.bamboo()
        elif self.kind == "brush":
            for j in range(19):
                a = j * 2.4
                self.spray(
                    [0.0, 0.0, 0.0],
                    radial(a) * self.rand(0.12, 0.5) + UP * self.rand(0.45, 1.1),
                    0.64,
                    5,
                    (0.87, 0.96, 0.77),
                )
        else:
            self.branch_tree()
        self.ground()
        # Measure the entire canopy. Use one horizontal scale for both axes.
        # A 30° camera projects a world unit to about 33 pixels in the reference.
        points = np.array(self.positions)
        h = height / 31.5
        w = width / 33.5
        extent = np.ptp(points, axis=0)
        by = h / points[:, 1].max()
        bx = w / (0.5 * (extent[0] + extent[2]))
        self.positions = points * [bx, by, bx]
        normals = np.array(self.normals) / [bx, by, bx]
        self.normals = normals / np.linalg.norm(normals, axis=1)[:, None]

    def vertex(self, v, n, uv, color, tile):
        self.positions.append(v)
        self.normals.append(n)
        self.uv.append(
            (
                (tile % 4 + 0.012 + 0.976 * uv[0]) / 4,
                (tile // 4 + 0.012 + 0.976 * uv[1]) / 4,
            )
        )
        self.colors.append(color)

    def tube(self, chain, sizes, sides, tint=(1.0, 1.0, 1.0), cane=False):
        r = self.rand
        angle = r(0, tau)
        ridge = [r(0.81, 1.18) for _ in range(sides)]
        for i, (p, rad) in enumerate(zip(chain, sizes)):
            axis = unit(chain[min(i + 1, len(chain) - 1)] - chain[max(i - 1, 0)])
            if i == 0:
                u = np.cross(axis, X if abs(axis[0]) < 0.95 else UP)
            u = unit(u - axis * np.dot(u, axis))
            v = np.cross(axis, u)
            for j in range(sides + 1):
                a = tau * j / sides + angle
                n = u * cos(a) + v * sin(a)
                point = p + n * rad * ridge[j % sides]
                val = min(1.0, 0.66 + p[1] * 0.44) * r(0.69, 1.19)
                if cane:
                    val = min(1.0, 0.68 + i * 0.05)
                if i == 0:
                    self.vertex(point, n, (j / sides, 1), tone(tint, val), int(cane))
                else:
                    self.vertex(
                        point,
                        n,
                        (j / sides, 0 if cane else 1 - i / (len(chain) - 1)),
                        tone(tint, val),
                        int(cane),
                    )
                    if j:
                        d = len(self.positions) - 1
                        b = d - sides - 1
                        self.indices.extend([b - 1, b, d, d, d - 1, b - 1])
            if cane and 0 < i < len(chain) - 1:
                # Restart the texture at each physical internode.
                for j in range(sides + 1):
                    k = len(self.positions) - sides - 1
                    self.vertex(
                        self.positions[k],
                        self.normals[k],
                        (j / sides, 1),
                        self.colors[k],
                        1,
                    )
        last = len(self.positions) - sides - 1
        for j in range(1, sides - 1):
            self.indices.extend([last, last + j, last + j + 1])

    def spray(self, base, length, width, tile, color, bend=0.0):
        # A leaf spray has its own world-space direction and attachment. It
        # remains fixed on the twig as the camera rotates or the tree falls.
        base = np.asarray(base)
        direction = unit(length)
        side = unit(np.cross(direction, UP))
        if np.linalg.norm(side) < 0.1:
            side = X
        # Asymmetric, slightly folded leaves with upward-biased canopy normals.
        side = unit(side + self.rand(-0.78, 0.78) * np.cross(side, direction))
        normal = unit(0.76 * UP + direction * 0.42)
        k = len(self.positions)
        for i, t in enumerate([0, 0.52, 1] if bend else [0, 1]):
            center = base + length * t + UP * (4 * t * (1 - t) * bend)
            tint = tone(color, 0.63 + t * 0.48)
            for j in [-1, 1]:
                self.vertex(
                    center + side * j * width * 0.5,
                    unit(normal + side * j * 0.31),
                    ((j + 1) / 2, 1 - t),
                    tint,
                    tile,
                )
            if i:
                self.indices.extend([k, k + 1, k + 2, k + 2, k + 1, k + 3])
                k += 2

    def ground(self):
        for i in range(12):
            vec = radial(i * 2.4)
            radius = self.rand(0.14, 0.39)
            self.spray(
                vec * radius,
                vec * 0.23 + UP * self.rand(0.19, 0.32),
                0.38,
                2,
                (0.62, 0.66, 0.53),
            )

    def leaf_group(self, base, size, angle, level):
        r = self.rand
        tile = (
            3
            if self.kind in ("red", "gold") or self.kind == "ochre" and r(0, 1) < 0.55
            else self.random.randrange(4, 8)
        )
        if self.kind == "red":
            tint = (1.0, r(0.045, 0.26), 0.24)
        elif self.kind in ("ochre", "gold"):
            tint = (r(0.62, 0.91), r(0.63, 0.91), 0.88)
        elif self.kind == "oak":
            tint = (r(0.58, 0.97), r(0.42, 0.69), r(0.62, 1.0))
        else:
            tint = (r(0.52, 1.0), r(0.59, 0.91), r(0.77, 1.0))
        # The sky-facing outer leaves are warmer and brighter than the inner ones.
        for j in range(7):
            vec = radial(angle + j * 2.4)
            dy = r(-0.68, -0.42) if j < 4 else r(0.35, 0.92)
            direction = unit(vec + UP * dy) if j < 6 else unit(UP + vec * 0.32)
            length = size * r(0.85, 1.18)
            color = tone(tint, (0.30 + level * 0.80) * (1 + dy * 0.63))
            self.spray(
                base, direction * length, size * r(1.13, 1.52), tile, color, 0.08 * size
            )

    def willow_group(self, tip, angle, size):
        r = self.rand
        for j in range(11):
            vec = radial(angle + j * 2.4)
            length = r(0.37, 1.18) * size
            spread = vec * length
            shoulder = tip + spread * 0.67 + UP * r(0.31, 0.66)
            top = tip + spread + UP * r(0.13, 0.34)
            end = top - UP * r(0.42, 0.86) + spread * 0.13
            reach = end[1] * r(0.38, 0.86)
            chain = [
                tip,
                shoulder,
                top,
                end,
                end - UP * reach * 0.5 + vec * 0.07,
                end - UP * reach + vec * 0.06,
            ]
            side = unit(np.cross(vec, UP))
            k = len(self.positions)
            color = tone((0.70, 0.66, 0.41), r(0.49, 1.04))
            tile = self.random.randrange(12, 16)
            for i, (p, t) in enumerate(zip(chain, [0, 0.14, 0.25, 0.49, 0.74, 1.0])):
                for sign in [-1, 1]:
                    n = unit(UP + vec * (0.4 + t) + sign * side * 0.13)
                    self.vertex(
                        p + side * sign * size * 0.37,
                        n,
                        ((sign + 1) * 0.5, 1.0 - t),
                        tone(color, 1.06 - 0.40 * t),
                        tile,
                    )
                if i:
                    self.indices.extend([k, k + 1, k + 2, k + 2, k + 1, k + 3])
                    k += 2
            self.spray(tip, shoulder - tip + UP * 0.28, 0.75 * size, 10, color, 0.10)
            self.spray(shoulder, vec * 0.50 - UP * 0.48, 0.67 * size, 11, color, 0.22)

    def branch_tree(self):
        r = self.rand
        dead = self.kind == "snag"
        willow = self.kind == "willow"
        oak = self.kind == "oak"
        legacy = self.code in OLD_IDS
        pyramid = self.code in (10, 13, 14, 46, 62, 65, 66, 70, 225, 226, 227, 228, 229)
        straight = self.code in (190, 213) or pyramid
        lean = radial(r(0, tau))
        reach = r(0.12, 0.43) if not straight else 0.09
        width = 0.19 if oak or willow else 0.15
        if straight:
            width = 0.126
        tint = (0.92, 0.94, 0.99) if dead else (1.0, 0.97, 0.94)
        height = 3.58 if not willow else 2.66
        if self.code in (189, 231, 234):
            reach = 0.65
        trunk = [
            lean * reach * dx + UP * dy * height + radial(1.72 * i) * r(0, 0.052)
            for i, (dx, dy) in enumerate(
                [
                    (0, -0.017),
                    (0.05, 0.05),
                    (0.21, 0.21),
                    (0.42, 0.34),
                    (0.15, 0.47),
                    (-0.36, 0.60),
                    (-0.09, 0.77),
                    (0.48, 0.91),
                    (0.65, 1.0),
                ]
            )
        ]
        trunk[0] = UP * -0.063
        if self.code in (231, 234):
            trunk = [point * 0.64 for point in trunk]
        self.tube(
            trunk,
            [width * t for t in [1.69, 1.22, 1.0, 0.89, 0.78, 0.61, 0.43, 0.31, 0.091]],
            10,
            tint,
        )
        for j in range(7):
            vec = radial(tau * j / 7 + r(-0.13, 0.13))
            self.tube(
                [
                    along(trunk, 0.23),
                    vec * width * 1.25 + UP * 0.12,
                    vec * width * r(2.32, 3.0) + UP * 0.045,
                    vec * width * r(3.19, 4.1) - UP * 0.029,
                ],
                [width * 0.64, width * 0.57, width * 0.29, 0.006],
                5,
                tint,
            )
        start = 0.27 if willow or dead else 0.35 if oak else 0.40
        if pyramid:
            start = 0.27
        elif straight:
            start = 0.64 if self.code == 190 else 0.53
        if willow:
            self.willow_branches(trunk, width, tint)
            return
        count = (
            8 if dead or self.code == 207 else 13 if pyramid else 11 if legacy else 9
        )
        for j in range(count):
            tier = j / count
            angle = j * 2.4 + r(-0.30, 0.30)
            vec = radial(angle)
            side = radial(angle + pi / 2)
            base = along(trunk, start + (0.98 - start) * tier)
            radius = ((1.35 if oak else 1.19) * (1 - 0.57 * tier**2)) * r(0.68, 1.13)
            rise = r(0.56, 1.13)
            if pyramid:
                radius *= 1.08 - 0.53 * tier
                rise = r(0.26, 0.59)
            if self.code == 189:
                radius = 2.06 if j == 0 else radius * 0.76
                rise = 0.48 if j == 0 else rise
            if self.code in (12, 64, 230) and j < 2:
                radius = 1.22
                rise = 1.85
            tip = base + vec * radius + UP * rise
            elbow = (
                base
                + vec * (radius * 0.59)
                + UP * rise * r(0.36, 0.87)
                + side * r(-0.22, 0.26)
            )
            chain = [
                base,
                base + vec * radius * 0.19 + UP * rise * 0.22,
                elbow,
                (elbow + tip) * 0.5 + side * 0.047,
                tip,
            ]
            thickness = width * (0.58 - 0.39 * tier)
            self.tube(
                chain, [thickness * w for w in [1, 0.86, 0.62, 0.38, 0.1]], 6, tint
            )
            length = (0.72 if oak or legacy else 0.62) * r(0.79, 1.17)
            if self.code in (190, 207):
                length *= 0.87
            if not dead:
                self.leaf_group(tip, length, angle, tier)
            for index in range(2):
                root = along(chain, [0.42, 0.68, 0.86][index])
                arm = radial(angle + (-1 if index == 0 else 1) * r(0.63, 1.55))
                end = root + arm * r(0.31, 0.69) + UP * r(0.25, 0.72)
                middle = root * 0.5 + end * 0.5 + vec * r(-0.15, 0.15) - UP * 0.07
                self.tube(
                    [root, middle, end],
                    [thickness * 0.53, thickness * 0.29, 0.007],
                    4,
                    tint,
                )
                if dead:
                    for k in range(3):
                        branch = along([root, middle, end], r(0.46, 0.98))
                        twig = radial(angle + r(-2.8, 2.8))
                        self.tube(
                            [
                                branch,
                                branch + twig * 0.12 + UP * 0.16,
                                branch + twig * r(0.15, 0.29) + UP * r(0.24, 0.48),
                            ],
                            [0.015, 0.010, 0.003],
                            3,
                            tint,
                        )
                else:
                    self.leaf_group(
                        end, length * r(0.70, 0.97), angle, 0.24 + tier * 0.77
                    )
        if not dead:
            self.leaf_group(trunk[-1], 0.68 if not pyramid else 0.49, 0.0, 1.0)

    def willow_branches(self, trunk, width, tint):
        # Split and arch away from the central leader, leaving windows between
        # the hanging shoots. The first and fourth silhouettes are forked.
        count = [2, 4, 3, 2, 4, 3][self.code - 231]
        for j in range(count):
            angle = j * tau / count + self.rand(-0.31, 0.30)
            vec = radial(angle)
            base = along(
                trunk, self.rand(0.65, 0.91) if count == 2 else self.rand(0.32, 0.61)
            )
            spread = vec * self.rand(1.03, 1.53)
            shoulder = base + spread * 0.54 + UP * self.rand(0.58, 0.86)
            crown = spread + UP * self.rand(2.48, 3.27)
            if self.code == 236 and j == 0:
                crown += UP * 0.73
            self.tube(
                [
                    base,
                    base + (shoulder - base) * 0.55,
                    shoulder,
                    crown - UP * 0.46,
                    crown,
                ],
                [width * 0.66, width * 0.59, width * 0.46, width * 0.35, width * 0.14],
                6,
                tint,
            )
            self.willow_group(crown, angle, self.rand(0.92, 1.10))
        if count != 2:
            self.willow_group(trunk[-1] + UP * 0.20, 1.58, 0.9)

    def bamboo(self):
        r = self.rand
        small = self.kind == "bamboo"
        n = (
            [4, 5, 3, 3, 6, 6][self.code - 193]
            if small
            else [4, 4, 3, 3, 5, 4, 1, 1][self.code - 199]
        )
        self.culms = n
        autumn = self.code in (194, 196)
        for i in range(n):
            angle = tau * i / n + r(-0.35, 0.35)
            vec = radial(angle)
            height = r(2.3, 2.83) if small else r(3.92, 4.57)
            start = vec * (0 if n == 1 else r(0.085, 0.25) if small else r(0.20, 0.53))
            slope = r(0.12, 0.52)
            rings = 7 if small else 10
            radius = 0.041 if small else 0.052
            culm = [
                start
                + UP * (t * height - 0.044)
                + vec * slope * (t * t)
                + radial(angle + 1.1) * t * 0.18
                for t in np.linspace(0, 1, rings + 1)
            ]
            tint = (1.0, 0.61, 0.45) if autumn else (0.97, 0.96, 0.87)
            self.tube(
                culm,
                [radius * (1.2 - 0.65 * t) for t in np.linspace(0, 1, rings + 1)],
                6,
                tint,
                True,
            )
            for j in range(8):
                p = along(
                    culm, (0.34 if small else 0.71) + j * (0.093 if small else 0.041)
                )
                axis = radial(angle + 2.4 * j)
                length = r(0.42, 0.64) if small else r(0.57, 0.94)
                end = p + axis * 0.36 * length + UP * 0.23 * length
                self.tube([p, end], [0.017, 0.004], 3, tint)
                for k in range(3):
                    arm = radial(angle + 2.4 * j + (k - 1) * 0.78)
                    color = tone(tint, r(0.54, 0.94) + 0.027 * j)
                    self.spray(
                        end,
                        length * (arm * 0.88 + UP * r(-0.68, 0.12)),
                        length * 0.85,
                        self.random.randrange(8, 12),
                        color,
                        length * 0.23,
                    )


class Library:
    def __init__(self):
        self.blob = bytearray()
        self.doc = {
            "asset": {"version": "2.0", "generator": "tools/map/build_tree_library.py"},
            "accessors": [],
            "bufferViews": [],
            "nodes": [],
            "meshes": [],
            "scene": 0,
            "scenes": [{"nodes": []}],
            "materials": [
                {
                    "name": "Grove",
                    "doubleSided": True,
                    "alphaMode": "MASK",
                    "alphaCutoff": 0.365,
                    "pbrMetallicRoughness": {
                        "baseColorTexture": {"index": 0},
                        "metallicFactor": 0,
                        "roughnessFactor": 0.99,
                    },
                }
            ],
            "textures": [{"source": 0}],
        }
        self.doc["images"] = [
            {
                "bufferView": self.view(atlas()),
                "mimeType": "image/png",
                "name": "tree_sprays",
            }
        ]

    def view(self, data):
        views = self.doc["bufferViews"]
        views.append(
            {"buffer": 0, "byteOffset": len(self.blob), "byteLength": len(data)}
        )
        self.blob.extend(data)
        self.blob.extend(b"\0" * (-len(data) % 4))
        return len(views) - 1

    def attribute(self, data, n, element, dtype, bounds=False):
        data = np.array(data, dtype=dtype)
        acc = {
            "bufferView": self.view(data.tobytes()),
            "componentType": element,
            "count": len(data),
            "type": "SCALAR" if n == 1 else f"VEC{n}",
        }
        if bounds:
            acc.update(
                {"min": data.min(axis=0).tolist(), "max": data.max(axis=0).tolist()}
            )
        if element == 5121:
            acc["normalized"] = True
        self.doc["accessors"].append(acc)
        return len(self.doc["accessors"]) - 1

    def add(self, tree):
        name = f"Tree_{tree.code:03}_{tree.kind}"
        primitive = {
            "material": 0,
            "mode": 4,
            "attributes": {
                "POSITION": self.attribute(tree.positions, 3, 5126, "<f4", True),
                "NORMAL": self.attribute(tree.normals, 3, 5126, "<f4"),
                "TEXCOORD_0": self.attribute(tree.uv, 2, 5126, "<f4"),
                "COLOR_0": self.attribute(
                    np.column_stack([tree.colors, np.ones(len(tree.colors))]) * 255,
                    4,
                    5121,
                    "u1",
                ),
            },
            "indices": self.attribute(tree.indices, 1, 5123, "<u2"),
        }
        self.doc["scenes"][0]["nodes"].append(len(self.doc["nodes"]))
        self.doc["nodes"].append(
            {
                "name": name,
                "mesh": len(self.doc["meshes"]),
                "extras": {"model_id": tree.code, "culms": tree.culms},
            }
        )
        self.doc["meshes"].append({"name": name, "primitives": [primitive]})

    def save(self):
        self.doc["buffers"] = [{"byteLength": len(self.blob)}]
        header = json.dumps(self.doc, separators=(",", ":")).encode()
        header += b" " * (-len(header) % 4)
        length = len(header) + len(self.blob) + 28
        data = (
            struct.pack("<4sIIII", b"glTF", 2, length, len(header), 0x4E4F534A)
            + header
            + struct.pack("<I4s", len(self.blob), b"BIN\0")
            + self.blob
        )
        DEST.write_bytes(data)


if __name__ == "__main__":
    summary = (ROOT / "docs/original-reference/models-summary.md").read_text(
        encoding="utf8"
    )
    dims = {
        int(m[1]): (int(m[2]), int(m[3]))
        for m in re.finditer(
            r"\x60MODEL-(\d+)\x60 \| [^|]+ \| 3[01] \|.*\| (\d+)x(\d+) \|", summary
        )
    }
    assert set(dims) == set(SPECIES)
    lib = Library()
    counts = []
    for code in sorted(SPECIES):
        tree = Tree(code, *dims[code])
        counts.append(len(tree.indices) // 3)
        lib.add(tree)
    lib.save()
    print(
        f"{len(SPECIES)} variants, {min(counts)} to {max(counts)} triangles. {DEST.stat().st_size:,} bytes."
    )
