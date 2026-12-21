"""Decode the academy's UI resources from a local Dragon Throne install.

Run from the project root with an optional installation directory. Pass
--verify to compare the installed resources to the project's PNG pixels.
The Godot editor handles texture imports when it next opens the project.
"""

import argparse
import json
from pathlib import Path
from struct import unpack_from

import numpy as np
from import_all import ROOT, Sprites
from PIL import Image

SOURCE = (
    ROOT
    / "sanguo-three-kingdoms-research/original/Dragon Throne - Battle of Red Cliffs"
)
DEST = ROOT / "client/ui/assets/academy"
TOPICS = ROOT / "client/data/mvp/academy_research.json"

# ACT.LIB research commands (0x5A6D4A..0x5A6F4E) and appointment on the lord panel.
# The common HUD already contains 8222/8225/303462 (worker/back, stop, edge),
# the three command backgrounds and 30260..30263 (skirmish officer icons).
BUTTONS = {
    "group_1": 8270,
    "group_2": 8271,
    "group_3": 8272,
    "group_4": 8274,
    "upgrade": 8259,
    "confirm": 8221,
    "appoint": 8223,
}
PANEL = {
    "prev": 30001,
    "next": 30002,
    "pending": 30015,
    "officer": 8374,
    "intellect": 130728,
    "extra": 8386,
    "inset": 303463,
    "demolish": 130720,
    # 0x48B760 / 0x48BD28 crop the shared quote background and borders.
    "tooltip_bg": 303571,
    "tooltip_side": 303572,
    "tooltip_edge": 303573,
    # 0x48B7CA uses the gold pile or 8420 + resource ID.
    "cost_gold": 8370,
    "cost_wood": 8422,
    "cost_iron": 8423,
    "cost_food": 8424,
}


def resources():
    yield from BUTTONS.items()
    yield from PANEL.items()
    # 0x481650 indexes the SCIENCE.LIB item itself, not the family or rank.
    catalog = json.loads(TOPICS.read_text(encoding="utf-8"))
    for item in catalog["items"]:
        index = int(item["id"].removeprefix("TECH-ITEM-"))
        yield f"topic_{index:02d}", 30100 + index


def decode(sprites: Sprites, resource_id: int) -> Image.Image:
    """Decode skipped/literal XBM runs, preserving transparency and native dimensions."""
    bank, number = divmod(resource_id, 100000)
    raw = sprites.blob(f"res{bank:02d}", number)
    if not raw or raw[:4] != b"xbm\0":
        raise ValueError(f"Missing XBM resource {resource_id}")
    width, height, mode = unpack_from("<3I", raw, 20)
    alpha_size, data_size = unpack_from("<II", raw, 40)
    data = memoryview(raw)[64:]
    if mode != 0x11010 or alpha_size or len(data) != height * 4 + data_size:
        raise ValueError(f"Unsupported XBM format in resource {resource_id}")
    pixels = np.zeros((height, width), dtype="<u2")
    alpha = np.zeros((height, width), dtype="u1")
    for y, pos in enumerate(unpack_from(f"<{height}I", data)):
        x = 0
        literal = False
        while x < width:
            (size,) = unpack_from("<H", data, pos)
            pos += 2
            end = x + size // 2
            if size % 2 or end > width:
                raise ValueError(f"Invalid span in resource {resource_id}, row {y}")
            if literal:
                pixels[y, x:end] = np.frombuffer(data, "<u2", end - x, pos)
                alpha[y, x:end] = 255
                pos += size
            literal = not literal
            x = end
    r, g, b = pixels >> 11, (pixels >> 5) & 63, pixels & 31
    # Match the worker HUD's integer conversion from RGB565 to RGB888.
    rgba = np.stack((r * 255 // 31, g * 255 // 63, b * 255 // 31, alpha), axis=-1)
    return Image.fromarray(rgba.astype("uint8"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("install", type=Path, nargs="?", default=SOURCE)
    parser.add_argument("--output", type=Path, default=DEST)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    sprites = Sprites(args.install)
    if not args.verify:
        args.output.mkdir(parents=True, exist_ok=True)
    images = dict(resources())
    for name, number in images.items():
        expected = decode(sprites, number)
        path = args.output / f"{name}.png"
        if args.verify:
            with Image.open(path) as actual:
                if (
                    actual.size != expected.size
                    or actual.convert("RGBA").tobytes() != expected.tobytes()
                ):
                    raise ValueError(f"Unexpected pixels in {path}")
        else:
            expected.save(path)
    print(
        f"{'Verified' if args.verify else 'Extracted'} {len(images)} academy images in {args.output}"
    )


if __name__ == "__main__":
    main()
