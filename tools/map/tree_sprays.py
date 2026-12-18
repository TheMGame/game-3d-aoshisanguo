"""Procedural material for build_tree_library.py. No input images or sprite sheets."""

from io import BytesIO
from math import cos, pi, sin
from random import Random

import numpy as np
from PIL import Image, ImageDraw

# The first two tiles are strips wrapped around trunks and bamboo internodes.
# Row 2 contains broadleaf sprays, row 3 bamboo, row 4 trailing willow shoots.
S = 384


def wood(cane=False):
    rng = np.random.default_rng(154 + int(cane))
    y, x = np.indices((S, S)) / S

    def rng_phase():
        return rng.uniform(0, 6.283)

    noise = rng.normal(0, 1, (S, S))
    if cane:
        scale = 1.0 + noise * 0.035 + 0.08 * np.cos(x * 27 + np.sin(y * 7) * 0.4)
        scale += 0.13 * np.sin(y * pi) + 0.19 * np.cos(x * 7)
        scale = np.where(y < 0.07, scale * 0.55, scale)
        scale += np.where((y > 0.07) & (y < 0.13), 0.62, 0)
        scale -= np.where((y > 0.13) & (y < 0.21), 0.32, 0)
        base = [130, 156, 46]
    else:
        u = (
            x
            + 0.017 * np.sin(11 * y + np.sin(19 * x))
            + 0.003 * np.sin(51 * y + np.sin(x * 61))
        )
        scale = 0.93 + noise * 0.086
        for freq, size in [(7, 0.21), (17, 0.19), (34, 0.20), (57, 0.14), (126, 0.11)]:
            v = (
                (u * freq + 0.5 * np.sin(y * 17 + x * 6 + rng_phase()) + rng_phase())
                * 2
                * pi
            )
            scale += np.sin(v) * size - (np.cos(v) * 0.5 + 0.5) ** 12 * size
        scale += np.where(y > 0.85, (y - 0.85) * -1.0, 0)
        base = [158, 132, 101]
    pixels = np.clip(scale[:, :, None] * base, 0, 255).astype(np.uint8)
    return Image.fromarray(pixels).convert("RGBA")


def spray(tile):
    r = Random(1379 + 1247 * tile)
    unif = r.uniform
    tile_image = Image.new("RGBA", (S, S), (130, 150, 77, 0))
    draw = ImageDraw.Draw(tile_image)
    bamboo = 8 <= tile < 12
    willow = tile >= 12
    grass = tile == 2
    autumn = tile == 3
    colors = (
        ([106, 129, 47] if not bamboo else [121, 149, 56])
        if not autumn
        else [186, 132, 61]
    )
    if willow:
        colors = [125, 155, 47]
    if grass:
        colors = [137, 161, 53]
    if tile in (5, 6):
        colors = [135, 145, 45] if tile == 5 else [86, 130, 51]

    def leaf(x, y, angle, length, width, shade):
        ux, uy = cos(angle) * length, sin(angle) * length
        curve = unif(-0.78, 0.78)
        light = unif(0.66, 1.38) * shade
        hue = unif(-20, 31)

        def color(value):
            return tuple(
                int(max(0, min(255, (c + tint) * light * value)))
                for c, tint in zip(colors, [hue, 0, -hue * 0.31])
            ) + (255,)

        sides = (-1, 1) if sin(angle * 2) < 0 else (1, -1)
        for side, lum in zip(sides, (0.73, 1.17)):
            points = []
            for t in (0, 0.22, 0.48, 0.7, 0.88, 1):
                spread = width * sin(pi * t) ** (
                    0.57 if not (grass or bamboo or willow) else 0.82
                )
                offset = (curve + side) * spread
                px, py = x + ux * t - uy * offset, y + uy * t + ux * offset
                points.append((px, py))
            draw.polygon(points, fill=color(lum))
        draw.line([(x, y), (x + ux * 0.9, y + uy * 0.9)], fill=color(1.27), width=1)
        draw.line([points[2], points[3]], fill=color(1.42), width=1)

    if willow:
        for branch in range(5):
            start = 0.5 + (branch - 2) * 0.066
            x, y = S * start, S * 0.985
            amplitude = unif(8, 17)
            freq = unif(3.5, 7.5)
            for i in range(1, 24):
                t = i / 23.0
                tx = S * (start + 0.094 * (branch - 2) * t) + sin(t * freq) * amplitude
                ty = S * (1 - t * (0.95 - 0.14 * abs(branch - 2)))
                draw.line([(x, y), (tx, ty)], fill=(89, 99, 27), width=2)
                x, y = tx, ty
                direction = 1 if i % 2 else -1
                leaf(
                    x,
                    y,
                    -pi / 2 + direction * unif(0.52, 1.13),
                    unif(38, 61) * min(1, (24 - i) / 4),
                    unif(0.14, 0.24),
                    1.13 - 0.26 * t,
                )
    elif grass:
        for i in range(32):
            leaf(
                unif(128, 247),
                unif(365, 382),
                unif(-2.38, -0.76),
                unif(144, 350),
                unif(0.021, 0.054),
                unif(0.5, 1.2),
            )
    elif bamboo:
        for i in range(9):
            p = i / 8
            angle = -pi * 0.5 + (p - 0.5) * 1.95 + unif(-0.13, 0.13)
            length = unif(90, 137) + 84 * (1 - abs(p - 0.5) * 2)
            tx = S * 0.5 + cos(angle) * length
            ty = S * 0.96 + sin(angle) * length
            draw.line([(S * 0.5, S * 0.98), (tx, ty)], fill=(85, 110, 28), width=3)
            for k in range(5):
                amount = 0.39 + 0.14 * k
                x = S * 0.5 * (1 - amount) + tx * amount
                y = S * 0.96 * (1 - amount) + ty * amount
                leaf(
                    x,
                    y,
                    angle + (-1 if k % 2 else 1) * unif(0.26, 0.75),
                    min(unif(86, 153), 335 - abs(x - S * 0.5) * 1.82),
                    unif(0.061, 0.10),
                    0.70 + amount * 0.42,
                )
    else:
        groups = []
        for branch in range(8):
            angle = (branch / 8 - 0.5) * 2.43 - pi / 2 + unif(-0.14, 0.14)
            length = unif(0.87, 1.07) * (262 - 27 * abs(branch - 4))
            root = (S * 0.50, S * 0.97)
            x, y = root
            for j in range(1, 6):
                t = j / 5
                tx = root[0] + cos(angle) * length * t + unif(-9, 9)
                ty = (
                    root[1]
                    + sin(angle) * length * t
                    - 25 * abs(cos(angle))
                    + unif(-10, 10)
                )
                draw.line(
                    [(x, y), (tx, ty)], fill=(87, 72, 35), width=4 if j < 3 else 2
                )
                x, y = tx, ty
                if j > 1:
                    groups.append((x, y, t))
        for x, y, t in groups:
            light = 0.55 + t * 0.53 + unif(-0.06, 0.10)
            for j in range(6):
                angle = j * 0.91 + unif(-0.22, 0.22)
                length = min(unif(27, 59), x - 3, S - x - 3, y - 3, S - y - 3)
                if length > 5:
                    leaf(x, y, angle, length, unif(0.18, 0.32), light)
    return tile_image


def atlas():
    sheet = Image.new("RGBA", (4 * S, 4 * S))
    for i in range(16):
        tile = wood(i == 1) if i < 2 else spray(i)
        sheet.paste(tile, (S * (i % 4), S * (i // 4)))
    png = BytesIO()
    sheet.save(png, format="PNG")
    return png.getvalue()
