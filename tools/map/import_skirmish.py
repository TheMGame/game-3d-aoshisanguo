"""Extract Multi03 playfield facts from a local Dragon Throne installation."""
import argparse
import json
import struct
from pathlib import Path

MAPS = ("small17_langzhong_128", "multi03_128(4)", "small08_hefei_128",
        "small21_mianzhu_128", "small28_wanchen2_128")
SLOT_TO_MAP = (2, 0, 3, 4)


def objects(path):
    raw = path.read_bytes()
    assert raw.startswith(b"Init")
    count, = struct.unpack_from("<I", raw, 10)
    offset = 14
    for _ in range(count):
        header = struct.unpack_from("<15i", raw, offset)
        size = (header[1] + 2) * 4
        assert size >= 60
        yield header, raw[offset + 60:offset + size]
        offset += size
    assert offset == len(raw)


def read_map(folder, name):
    data = (folder / (name + ".map")).read_bytes()
    width, height = struct.unpack_from("<HH", data, 34)
    assert (width, height) == (128, 128) and len(data) == 550 + width * height * 8
    cells = [tile[2] for tile in struct.iter_unpack("<4H", data[550:])]
    # The game clears byte 4 if the top bit of byte 5 is set before any mask lookup.
    # A nonempty low nibble is a starting mask class. It does not specify a material or height.
    flags = "".join("." if not (v & 0x8000) and v & 15 else "~" if v == 48 else "#" for v in cells)
    result = {"ground": [flags[i:i+width] for i in range(0, len(flags), width)],
              "trees": [], "mines": [], "walls": [], "gates": [], "cities": [], "villages": []}
    for row, extra in objects(folder / (name + ".int")):
        kind, model, x, y = row[0], row[4], row[12], row[13]
        if kind == 30:
            result["trees"].append([x, y])
        elif kind == 9:
            result["mines"].append([x, y, struct.unpack("<i", extra)[0]])
        elif model in (49, 50, 52):
            result["walls"].append([x, y, model])
        elif model == 51:
            result["gates"].append([x, y])
        elif model == 145 and kind == 51:
            result["villages"].append([x, y])
        elif model == 48:
            result["cities"].append([x, y, row[5]])
    return result


def verify_model_costs(path, scenario):
    raw = path.read_bytes()
    count, = struct.unpack_from("<I", raw)
    models = {}
    offset = 4
    for _ in range(count):
        size, = struct.unpack_from("<I", raw, offset)
        if size < 0xa0 or offset + size > len(raw):
            raise ValueError(f"Invalid MODEL.MDL record at {offset}")
        name = raw[offset + 0x54:offset + 0x74].split(b"\0", 1)[0].decode("gbk", errors="replace")
        fields = struct.unpack_from("<4I", raw, offset + 4)
        hp, = struct.unpack_from("<I", raw, offset + 0x9c)
        cost = {key: value for key, value in zip(("gold", "grain", "wood", "iron"), fields) if value}
        models.setdefault(name, (cost, hp))
        offset += size
    if offset != len(raw):
        raise ValueError("Unexpected trailing bytes in MODEL.MDL")
    kinds = ("worker", "swordsman", "spearman", "archer", "arch", "office", "warehouse",
             "house", "farm", "workshop", "barracks", "spear_barracks", "bow_barracks")
    for kind in kinds:
        entry = scenario["units"].get(kind) or scenario["buildings"][kind]
        if models[entry["label"]] != (entry["cost"], entry["hp"]):
            raise ValueError(f"{entry['label']} differs from MODEL.MDL")
    print(f"Verified {len(kinds)} sets of costs and hit points against MODEL.MDL")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("installation", type=Path)
    parser.add_argument("--verify", action="store_true", help="Compare checked-in map and scenario to the installation without writing files")
    args = parser.parse_args()
    maps = [read_map(args.installation / "SCNS/multi", name) for name in MAPS]
    for row, _ in objects(args.installation / "LEVS/multi/multi03(4).int"):
        slot = row[8]
        region = maps[SLOT_TO_MAP[slot]]
        region[{7: "office", 37: "arch"}[row[4]]] = list(row[12:14])
    dest = Path(__file__).resolve().parents[2] / "client/data/mvp/multi03.json"
    if args.verify:
        if json.loads(dest.read_text(encoding="utf-8")) != maps:
            raise SystemExit("Saved layout differs from Multi03")
        scenario = json.loads(dest.with_name("mission.json").read_text(encoding="utf-8"))
        if scenario.get("layout") == "res://data/mvp/multi03.json":
            for entry in scenario["setup"]:
                region = maps[entry["map"]]
                point = [int(v) for v in entry["at"]]
                if entry["kind"] == "village":
                    assert point in region["villages"]
                else:
                    assert point == region[entry["kind"]]
        verify_model_costs(args.installation / "DATA/MODEL.MDL", scenario)
        print("Verified four city maps, battlefield and placed buildings against Multi03")
    else:
        dest.write_text(json.dumps(maps, separators=(",", ":")) + "\n", encoding="utf-8")
