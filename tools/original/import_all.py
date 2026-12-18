"""Import every original scene, mission and model table into local client data.

The output directory is generated from a locally installed copy and is not checked in.
Usage (from the project root):
    python tools/original/import_all.py "<install dir>"            # write client/data/original
    python tools/original/import_all.py "<install dir>" --verify   # rebuild in memory and compare
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import math
import shutil
import struct
import sys
from collections import Counter
from functools import lru_cache
from pathlib import Path

import numpy as np
import pefile
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "client/data/original"
HANDOFF = ROOT / "sanguo-three-kingdoms-research/handoff/data"
VERSION = "dt-5f31d5ac6080a546"
EXE_SHA256 = "5f31d5ac6080a54649580ef6ce30cdb748e72919a54475a0342b8c3f8bf58444"
ATLAS_COLUMNS = 96
TILE = 32
PITCH = math.radians(30.0)
# Cost slots in MODEL.MDL +4..+16. Class 121 (辎重车) uses food instead of grain in slot 2.
COST_KEYS = ("gold", "grain", "wood", "iron")
HANDOFF_COPIES = ("persons", "skills", "technology", "missions")


class ImportError_(Exception):
    pass


def check(test, message):
    if not test:
        raise ImportError_(message)


def text(raw: bytes, encoding="gbk") -> str:
    return raw.split(b"\0", 1)[0].decode(encoding, errors="replace")


def i32(raw, at):
    return struct.unpack_from("<i", raw, at)[0]


def dumps(data) -> str:
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n"


# ---------------------------------------------------------------- sprites

class Sprites:
    """Reads sprite groups from spr.dll and measures image bounds from res??.dll in memory."""

    def __init__(self, install: Path):
        self.install = install
        self._tables = {}

    def _table(self, name):
        if name not in self._tables:
            path = self.install / "Res" / (name + ".dll")
            pe = pefile.PE(str(path), fast_load=True)
            pe.parse_data_directories(directories=[2])
            rcdata = next(e for e in pe.DIRECTORY_ENTRY_RESOURCE.entries if e.id == 10)
            rows = {}
            for r in rcdata.directory.entries:
                key = r.id if r.id is not None else str(r.name)
                rows[key] = r.directory.entries[0].data.struct
            self._tables[name] = (pe, rows)
        return self._tables[name]

    def blob(self, name, rid):
        pe, rows = self._table(name)
        row = rows.get(rid, rows.get(str(rid)))
        if row is None:
            return None
        return pe.get_data(row.OffsetToData, row.Size)

    @lru_cache(None)
    def groups(self, ref):
        b = self.blob("spr", ref)
        if b is None:
            return None
        at = 4
        out = []
        for _ in range(struct.unpack_from("<I", b)[0]):
            count, _duration, stride = struct.unpack_from("<3i", b, at)
            if stride != 7:
                return None
            at += 12
            out.append([struct.unpack_from("<7i", b, at + 28 * i) for i in range(count)])
            at += 28 * count
        return out if at == len(b) else None

    @lru_cache(None)
    def bounds(self, image_id):
        """Return (canvas, ink box, bright box) with RGB565 brightness threshold ~64/255."""
        b = self.blob("res%02d" % (image_id // 100000), image_id % 100000)
        if b is None or b[:4] != b"xbm\0":
            return None
        w, h = struct.unpack_from("<II", b, 20)
        alpha_size, color_size = struct.unpack_from("<II", b, 40)
        data = memoryview(b)[64 + alpha_size:]
        if len(data) != 4 * h + color_size:
            return None
        ink = [w, h, -1, -1]
        bright = [w, h, -1, -1]
        for y, (pos,) in enumerate(struct.iter_unpack("<I", data[:4 * h])):
            x = 0
            literal = False
            while x < w:
                count, = struct.unpack_from("<H", data, pos)
                pos += 2
                if count % 2 or x + count // 2 > w:
                    return None
                n = count // 2
                if literal and n:
                    ink = [min(ink[0], x), min(ink[1], y), max(ink[2], x + n), max(ink[3], y + 1)]
                    colors = np.frombuffer(data, "<u2", n, pos)
                    lit = np.nonzero(((colors >> 11) >= 8) | (((colors >> 5) & 63) >= 16) | ((colors & 31) >= 8))[0]
                    if lit.size:
                        bright = [min(bright[0], x + int(lit[0])), min(bright[1], y),
                                  max(bright[2], x + int(lit[-1]) + 1), max(bright[3], y + 1)]
                    pos += count
                x += n
                literal = not literal
        return [w, h], (ink if ink[2] >= 0 else None), (bright if bright[2] >= 0 else None)

    def measure(self, ref, composite: bool):
        """Registered union of group 0 (all layers for structures, first frame for actors)."""
        grouped = self.groups(ref)
        if not grouped or not grouped[0]:
            return None
        frames = grouped[0] if composite else grouped[0][:1]
        ink, bright = None, None
        for typ, _delay, image, dx, dy, ax, ay in frames:
            if typ != 0:
                continue
            got = self.bounds(image)
            if got is None:
                continue
            canvas, a, c = got
            if (ax, ay) == (-1, -1):
                ax, ay = canvas[0] // 2, canvas[1] // 2
            ox, oy = dx - ax, dy - ay
            for box, which in ((a, "ink"), (c, "bright")):
                if box is None:
                    continue
                moved = [box[0] + ox, box[1] + oy, box[2] + ox, box[3] + oy]
                cur = ink if which == "ink" else bright
                cur = moved if cur is None else [min(cur[0], moved[0]), min(cur[1], moved[1]),
                                                 max(cur[2], moved[2]), max(cur[3], moved[3])]
                if which == "ink":
                    ink = cur
                else:
                    bright = cur
        if ink is None:
            return None
        bright = bright or ink
        return dict(ink_size=[ink[2] - ink[0], ink[3] - ink[1]],
                    bright_size=[bright[2] - bright[0], bright[3] - bright[1]],
                    groups=len(grouped), frames_measured=len(frames))


# ---------------------------------------------------------------- models

def read_models(install: Path, sprites: Sprites):
    raw = (install / "DATA/MODEL.MDL").read_bytes()
    at = 4
    models = []
    for index in range(i32(raw, 0)):
        size = i32(raw, at)
        check(size in (324, 364, 1780) and at + size <= len(raw), f"MODEL.MDL record {index} boundary")
        data = raw[at:at + size]
        cls = i32(data, 148)
        cost_words = struct.unpack_from("<4i", data, 4)
        keys = list(COST_KEYS)
        if cls == 121:
            keys[1] = "food"
        cost = {k: v for k, v in zip(keys, cost_words) if v}
        model = dict(id=f"MODEL-{index:03}", index=index, name=text(data[84:116]), class_index=cls,
                     hp=i32(data, 156), cost=cost, sprite=i32(data, 160), record_size=size,
                     field_a=list(struct.unpack_from("<6i", data, 4)),
                     field_b=[i32(data, 148), i32(data, 152), i32(data, 156)])
        provenance = dict(hp="ORIGINAL", cost="ORIGINAL", name="ORIGINAL")
        geometry = None
        if size == 1780:
            w, h = struct.unpack_from("<ii", data, 172)
            x, y = struct.unpack_from("<ii", data, 1532)
            if w > 0 and h > 0:
                check(x >= 0 and y >= 0 and x + w <= 32 and 180 + 64 * (y + h - 1) + 2 * (x + w) <= 1212,
                      f"mask {index}")
                ax, ay = struct.unpack_from("<ii", data, 0x4BC)
                rows = []
                for j in range(h):
                    line = ""
                    for k in range(w):
                        v = data[180 + 64 * (y + j) + 2 * (x + k)]
                        line += "J" if v & 132 == 132 else "M" if v & 128 else "."
                    rows.append(line)
                geometry = dict(width=w, height=h, origin_offset=[x - ax, y - ay], anchor=[ax, ay],
                                mask_origin=[x, y], mask_rows=rows)
                provenance["geometry"] = "ORIGINAL"
            if cls == 30:
                model["wood_capacity"] = data[0x62C]
                provenance["wood_capacity"] = "ORIGINAL"
        model["geometry"] = geometry
        measured = sprites.measure(model["sprite"], composite=cls < 100) if model["sprite"] > 0 else None
        depth = geometry["height"] if geometry else 1
        if measured:
            height_px = measured["bright_size"][1]
            placeholder = max(0.3, (height_px / TILE - depth * math.sin(PITCH)) / math.cos(PITCH))
            provenance["placeholder_height"] = "DERIVED"
        else:
            placeholder = 1.0
            provenance["placeholder_height"] = "PLACEHOLDER"
        model["sprite_bounds"] = measured
        model["placeholder"] = dict(width=geometry["width"] if geometry else 1, depth=depth,
                                    height=round(placeholder, 3))
        model["provenance"] = provenance
        models.append(model)
        at += size
    check(at == len(raw), "MODEL.MDL trailing bytes")
    return models


# ---------------------------------------------------------------- scenes and missions

def init_records(blob: bytes):
    check(len(blob) >= 14 and blob[:4] == b"Init", "bad .int header")
    at = 14
    for _ in range(i32(blob, 10)):
        check(at + 60 <= len(blob), "short .int record")
        words = struct.unpack_from("<15i", blob, at)
        length = 4 * (2 + words[1])
        check(60 <= length <= len(blob) - at, "truncated .int record")
        yield at, list(words), blob[at + 60:at + length]
        at += length
    check(at == len(blob), "trailing .int bytes")


def project_object(serial, words, tail, models, width, height):
    model_index = words[4]
    check(0 <= model_index < len(models), f"unknown model {model_index}")
    model = models[model_index]
    cls = words[0]
    x, y = words[12], words[13]
    if cls == 200:
        at, unit = [x / 32, y / 32], "1/32_cell"
    else:
        at, unit = [x + 0.5, y + 0.5], "cell"
    row = dict(i=serial, model=model["id"], cls=cls, origin=[x, y], unit=unit, at=at, words=words)
    if tail:
        row["tail"] = tail.hex()
    if cls == 9 and len(tail) == 4:
        row["record_reserve"] = struct.unpack("<i", tail)[0]
    if cls == 30 and "wood_capacity" in model:
        row["capacity"] = model["wood_capacity"]
    row["inside"] = 0 <= at[0] < width and 0 <= at[1] < height
    return row


def read_scenes(install: Path, models, tile_count):
    scenes = {}
    used_tiles = set()
    files = {p.name.lower(): p for p in (install / "SCNS").rglob("*") if p.is_file()}
    for path in sorted((install / "SCNS").rglob("*.map"), key=lambda p: p.as_posix().lower()):
        blob = path.read_bytes()
        check(blob.startswith(b"sanmap\0"), f"{path.name}: map magic")
        w, h = struct.unpack_from("<HH", blob, 34)
        check(len(blob) == 550 + 8 * w * h, f"{path.name}: map extent")
        cells = blob[550:]
        arr = np.frombuffer(cells, "<u2").reshape(-1, 4)
        base, cover, flags = arr[:, 0], arr[:, 1], arr[:, 2]
        check(int(base[base != 0xFFFF].max(initial=0)) < tile_count, f"{path.name}: base tile outside atlas")
        check(int(cover[cover != 0xFFFF].max(initial=0)) < tile_count, f"{path.name}: cover tile outside atlas")
        used_tiles.update(np.unique(base[base != 0xFFFF]).tolist())
        used_tiles.update(np.unique(cover[cover != 0xFFFF]).tolist())
        walk = ((flags & 0x8000) == 0) & ((flags & 15) != 0)
        scn_path = path.with_suffix(".scn")
        links = {}
        if scn_path.exists():
            scn = scn_path.read_bytes()
            links = dict(title=text(scn[0:64]), map=text(scn[64:128]), library=text(scn[128:192]),
                         init=text(scn[192:256]), nodes=text(scn[256:320]))
        init_path = files.get(links.get("init", "").lower()) or path.with_suffix(".int")
        check(init_path.exists(), f"{path.name}: missing .int")
        objects = []
        for serial, (_, words, tail) in enumerate(init_records(init_path.read_bytes())):
            objects.append(project_object(serial, words, tail, models, w, h))
        rel = path.relative_to(install).as_posix()
        stem = path.stem
        check(stem.lower() not in {k.lower() for k in scenes}, f"duplicate scene stem {stem}")
        scenes[stem] = dict(
            id=stem, file=rel, folder=path.parent.relative_to(install).as_posix(), width=w, height=h,
            links=links, init_file=init_path.relative_to(install).as_posix(),
            cell_format="u16 base_tile, u16 cover_tile (0xFFFF none), u16 flags, u16 reserved; row-major",
            cells_b64=base64.b64encode(cells).decode("ascii"),
            stats=dict(walkable_cells=int(walk.sum()), cover_cells=int((cover != 0xFFFF).sum()),
                       flag_values={f"0x{k:04X}": int(v) for k, v in Counter(flags.tolist()).most_common(8)}),
            objects=objects,
            source_sha256=hashlib.sha256(blob).hexdigest())
    return scenes, used_tiles


def read_missions(install: Path, models, scenes):
    by_lower = {k.lower(): k for k in scenes}
    missions = {}
    for path in sorted((install / "LEVS").rglob("*.tsk"), key=lambda p: p.as_posix().lower()):
        blob = path.read_bytes()
        slots = []
        for j in range(9):
            name = text(blob[3575 + 64 * j:3575 + 64 * (j + 1)], "ascii")
            stem = name[:-4] if name.lower().endswith(".scn") else name
            slots.append(dict(slot=j, name=name, scene=by_lower.get(stem.lower())))
        init_path = next((p for p in path.parent.iterdir() if p.name.lower() == path.with_suffix(".int").name.lower()), None)
        objects = []
        if init_path is not None:
            for serial, (_, words, tail) in enumerate(init_records(init_path.read_bytes())):
                slot = words[8]
                scene_id = slots[slot]["scene"] if 0 <= slot < 9 else None
                size = (scenes[scene_id]["width"], scenes[scene_id]["height"]) if scene_id else (0, 0)
                row = project_object(serial, words, tail, models, *size)
                row["slot"] = slot
                row["scene"] = scene_id
                objects.append(row)
        used = sorted({o["slot"] for o in objects})
        campaign = path.stem.split("_")[0].lower() if "_" in path.stem and not path.stem.lower().startswith("multi") else (
            "multi" if path.parent.name.lower() == "multi" else path.stem.lower())
        missions[path.stem] = dict(id=path.stem, file=path.relative_to(install).as_posix(), group=campaign,
                                   slots=slots, slots_with_objects=used, objects=objects,
                                   init_file=init_path.relative_to(install).as_posix() if init_path else None,
                                   tsk_size=len(blob), source_sha256=hashlib.sha256(blob).hexdigest())
    return missions


# ---------------------------------------------------------------- ground atlas

def read_atlas(install: Path):
    data = (install / "Res/adv.lib").read_bytes()
    count, = struct.unpack_from("<I", data)
    offsets = (*struct.unpack_from(f"<{count}I", data, 4), len(data))
    rows = math.ceil(count / ATLAS_COLUMNS)
    atlas = np.zeros((rows * TILE, ATLAS_COLUMNS * TILE, 4), dtype=np.uint8)
    means = []
    failures = []
    for index in range(count):
        raw = data[offsets[index]:offsets[index + 1]]
        pixels = np.zeros((TILE, TILE), dtype="<u2")
        mask = np.zeros((TILE, TILE), dtype=bool)
        ok = raw[:4] == b"xbm\0" and struct.unpack_from("<II", raw, 20) == (TILE, TILE)
        if ok:
            mode, = struct.unpack_from("<I", raw, 28)
            payload = raw[64:]
            if mode == 0x1010:
                pixels[:] = np.frombuffer(payload, dtype="<u2", count=TILE * TILE).reshape(TILE, TILE)
                mask[:] = True
            elif mode == 0x11010:
                try:
                    for y, pos in enumerate(struct.unpack_from(f"<{TILE}I", payload)):
                        x = 0
                        literal = False
                        while x < TILE:
                            size, = struct.unpack_from("<H", payload, pos)
                            pos += 2
                            end = x + size // 2
                            if size % 2 or end > TILE:
                                raise ValueError("span")
                            if literal:
                                pixels[y, x:end] = np.frombuffer(payload, "<u2", end - x, pos)
                                mask[y, x:end] = True
                                pos += size
                            literal = not literal
                            x = end
                except (ValueError, struct.error):
                    ok = False
            else:
                ok = False
        if not ok:
            failures.append(index)
            means.append(None)
            continue
        r, g, b = pixels >> 11, (pixels >> 5) & 63, pixels & 31
        rgb = np.stack(((r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)), axis=-1).astype(np.uint8)
        cy, cx = divmod(index, ATLAS_COLUMNS)
        target = atlas[cy * TILE:(cy + 1) * TILE, cx * TILE:(cx + 1) * TILE]
        target[..., :3] = rgb
        target[..., 3] = np.where(mask, 255, 0)
        if mask.any():
            mean = rgb[mask].mean(axis=0)
            means.append("%02x%02x%02x" % tuple(int(v) for v in mean))
        else:
            means.append(None)
    return dict(count=count, columns=ATLAS_COLUMNS, tile=TILE, failures=failures, means=means), atlas


# ---------------------------------------------------------------- assembly

def build(install: Path):
    exe = install / "dragonthrone.exe"
    check(exe.exists(), f"dragonthrone.exe not found under {install}")
    digest = hashlib.sha256(exe.read_bytes()).hexdigest()
    check(digest == EXE_SHA256, f"unexpected executable {digest}; this importer is bound to {VERSION}")
    sprites = Sprites(install)
    atlas_info, atlas = read_atlas(install)
    models = read_models(install, sprites)
    scenes, used_tiles = read_scenes(install, models, atlas_info["count"])
    missions = read_missions(install, models, scenes)
    bad_tiles = sorted(set(atlas_info["failures"]) & used_tiles)
    check(not bad_tiles, f"scenes use undecodable tiles {bad_tiles[:10]}")
    catalog = dict(
        source_version=VERSION, exe_sha256=EXE_SHA256,
        conventions=dict(world_unit="1 original cell", pixels_per_cell=TILE, axis="cell (x,y) -> Godot (x,0,y)",
                         ground_anchor="cell centre (x+0.5, y+0.5)", class_200_anchor="(x/32, y/32)",
                         placeholder_height="max(0.3,(bright_h/32 - mask_rows*sin30)/cos30)",
                         walkable="flags & 0x8000 == 0 and flags & 0xF != 0 (initial mask only)"),
        models=models,
        scenes=[dict(id=s["id"], folder=s["folder"], width=s["width"], height=s["height"],
                     objects=len(s["objects"]), title=s["links"].get("title", ""),
                     nodes=s["links"].get("nodes", "")) for s in scenes.values()],
        missions=[dict(id=m["id"], group=m["group"], objects=len(m["objects"]),
                       scenes=[sl["scene"] for sl in m["slots"]], slots_with_objects=m["slots_with_objects"])
                  for m in missions.values()],
        ground_atlas=dict(file="ground_atlas.png", count=atlas_info["count"], columns=atlas_info["columns"],
                          tile=atlas_info["tile"], undecodable=atlas_info["failures"],
                          tiles_used=len(used_tiles), means=atlas_info["means"]))
    outside = Counter()
    for s in scenes.values():
        for o in s["objects"]:
            if not o["inside"]:
                outside[f"scene:{o['cls']}"] += 1
    for m in missions.values():
        for o in m["objects"]:
            if o["scene"] and not o["inside"]:
                outside[f"mission:{o['cls']}"] += 1
    report = dict(source_version=VERSION, models=len(models), scenes=len(scenes),
                  scene_sizes=dict(Counter(f"{s['width']}x{s['height']}" for s in scenes.values())),
                  scene_objects=sum(len(s["objects"]) for s in scenes.values()),
                  missions=len(missions), mission_objects=sum(len(m["objects"]) for m in missions.values()),
                  unresolved_mission_slots=sorted({sl["name"] for m in missions.values() for sl in m["slots"]
                                                   if sl["scene"] is None}),
                  objects_outside_bounds=dict(outside),
                  models_with_geometry=sum(1 for m in models if m["geometry"]),
                  models_with_sprite_bounds=sum(1 for m in models if m["sprite_bounds"]),
                  atlas_tiles=atlas_info["count"], atlas_tiles_used=len(used_tiles),
                  atlas_undecodable=len(atlas_info["failures"]))
    files = {"catalog.json": dumps(catalog), "import_report.json": json.dumps(report, ensure_ascii=False, indent=2) + "\n"}
    for s in scenes.values():
        files[f"scenes/{s['id']}.json"] = dumps(s)
    for m in missions.values():
        files[f"missions/{m['id']}.json"] = dumps(m)
    buffer = io.BytesIO()
    Image.fromarray(atlas, "RGBA").save(buffer, format="PNG", compress_level=6)
    return files, buffer.getvalue(), report


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("install", type=Path)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--verify", action="store_true", help="compare a fresh import with the existing output")
    args = parser.parse_args()
    try:
        files, atlas_png, report = build(args.install)
    except ImportError_ as error:
        raise SystemExit(f"import failed: {error}")
    out = args.output
    if args.verify:
        mismatched = [name for name, content in files.items()
                      if not (out / name).exists() or (out / name).read_text(encoding="utf-8") != content]
        atlas_path = out / "ground_atlas.png"
        if not atlas_path.exists():
            mismatched.append("ground_atlas.png")
        else:
            with Image.open(atlas_path) as saved, Image.open(io.BytesIO(atlas_png)) as fresh:
                if saved.tobytes() != fresh.tobytes():
                    mismatched.append("ground_atlas.png")
        if mismatched:
            raise SystemExit(f"{len(mismatched)} generated files differ, e.g. {mismatched[:5]}")
        print(f"verified {len(files) + 1} files: {report['scenes']} scenes, {report['missions']} missions, "
              f"{report['models']} models")
        return
    if out.exists():
        for sub in ("scenes", "missions"):
            shutil.rmtree(out / sub, ignore_errors=True)
    for name, content in files.items():
        path = out / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    (out / "ground_atlas.png").write_bytes(atlas_png)
    # Keep the Godot editor from importing generated files; runtime code reads them directly.
    (out / ".gdignore").write_text("", encoding="utf-8")
    copied = []
    for name in HANDOFF_COPIES:
        source = HANDOFF / f"{name}.json"
        if source.exists():
            (out / "handoff").mkdir(exist_ok=True)
            shutil.copyfile(source, out / "handoff" / f"{name}.json")
            copied.append(name)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    print(f"wrote {len(files) + 1} files to {out}; copied handoff tables: {', '.join(copied) or 'none'}")


if __name__ == "__main__":
    sys.exit(main())
