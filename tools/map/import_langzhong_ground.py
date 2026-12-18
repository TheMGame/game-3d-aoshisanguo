"""Compose the locally installed Langzhong ground into a private Godot preview cache."""
import argparse
import struct
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image

from import_skirmish import MAPS


def compose(install, map_name="small17_langzhong_128"):
    data = (install / "Res/adv.lib").read_bytes()
    count, = struct.unpack_from("<I", data)
    offsets = (*struct.unpack_from(f"<{count}I", data, 4), len(data))

    @lru_cache(None)
    def tile(index):
        raw = data[offsets[index]:offsets[index + 1]]
        if raw[:4] != b"xbm\0" or struct.unpack_from("<II", raw, 20) != (32, 32):
            raise ValueError(f"Unexpected tile {index}")
        mode, = struct.unpack_from("<I", raw, 28)
        payload = raw[64:]
        if mode == 0x1010:
            return np.frombuffer(payload, dtype="<u2").reshape(32, 32), None
        if mode != 0x11010:
            raise ValueError(f"Unknown tile encoding {mode}")
        pixels = np.zeros((32, 32), dtype="<u2")
        mask = np.zeros((32, 32), dtype=bool)
        for y, pos in enumerate(struct.unpack_from("<32I", payload)):
            x = 0
            literal = False
            while x < 32:
                size, = struct.unpack_from("<H", payload, pos)
                pos += 2
                end = x + size // 2
                if size % 2 or end > 32:
                    raise ValueError(f"Invalid span in tile {index}")
                if literal:
                    pixels[y, x:end] = np.frombuffer(payload, "<u2", end - x, pos)
                    mask[y, x:end] = True
                    pos += size
                literal = not literal
                x = end
        return pixels, mask

    raw = (install / "SCNS/multi" / (map_name + ".map")).read_bytes()
    w, h = struct.unpack_from("<HH", raw, 34)
    if (w, h) != (128, 128):
        raise ValueError("Unexpected map dimensions")
    grid = np.zeros((h*32, w*32), dtype="<u2")
    for i, (base, cover, _, _) in enumerate(struct.iter_unpack("<4H", raw[550:550+w*h*8])):
        y, x = divmod(i, w)
        target = grid[y*32:(y+1)*32, x*32:(x+1)*32]
        for index in (base, cover):
            if index != 65535:
                pixels, mask = tile(index)
                np.copyto(target, pixels, where=True if mask is None else mask)
    red, green, blue = grid >> 11, (grid >> 5) & 63, grid & 31
    return Image.fromarray(np.stack(((red << 3) | (red >> 2), (green << 2) | (green >> 4),
                                     (blue << 3) | (blue >> 2)), axis=-1).astype("uint8"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("install", type=Path)
    parser.add_argument("output", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--map", default=MAPS[0], choices=MAPS)
    mode.add_argument("--multi03", action="store_true", help="Write all five surfaces into the output directory")
    args = parser.parse_args()
    for name in MAPS if args.multi03 else (args.map,):
        output = args.output
        if args.multi03:
            output /= "langzhong-native-ground.png" if name == MAPS[0] else name + "-ground.png"
        with compose(args.install, name) as picture:
            output.parent.mkdir(parents=True, exist_ok=True)
            picture.save(output, format="PNG", compress_level=2)
            print(picture.size, output)
