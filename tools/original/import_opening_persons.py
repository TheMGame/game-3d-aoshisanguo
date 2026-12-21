"""Generate the skirmish roster from the supplied STORYMAN.TBL."""
import argparse
import json
from pathlib import Path
from struct import unpack_from

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / "sanguo-three-kingdoms-research/original"
          / "Dragon Throne - Battle of Red Cliffs/DATA/STORYMAN.TBL")
DEST = ROOT / "client/data/mvp/opening_persons.json"


def roster(data: bytes) -> list[list]:
    stride = 3318
    count, = unpack_from("<I", data)
    if count < 364 or len(data) != 8 + count * stride:
        raise ValueError("Unexpected STORYMAN.TBL layout")
    result, groups = [], {}
    for person in range(40, 364):
        start = 8 + person * stride
        if data[start + 252]:
            continue
        name = data[start:start + 128].split(b"\0", 1)[0].decode("gbk")
        key, = unpack_from("<H", data, start + 256)
        # Keep the existing exclusion group IDs in first-seen order.
        group = groups.setdefault(key, len(groups))
        intelligence, strength, leadership = unpack_from("<3H", data, start + 272)
        loyalty = data[start + 266]  # 0x601CFE, copied to the general's initial loyalty.
        result.append([person, name, data[start + 253], group, intelligence, strength, leadership, loyalty])
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?", default=SOURCE)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    rows = roster(args.source.read_bytes())
    if args.verify:
        if rows != json.loads(DEST.read_text(encoding="utf-8")):
            raise SystemExit("Opening roster differs from STORYMAN.TBL")
    else:
        lines = [json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in rows]
        DEST.write_bytes(("[\n" + ",\n".join(lines) + "\n]\n").encode("utf-8"))
    print(f"{len(rows)} eligible generals")
