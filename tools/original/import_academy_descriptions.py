"""Export Simplified Chinese academy text from a local Dragon Throne install.

Run with an optional installation directory, or pass --verify to check the
committed table. SCIENCE.LIB holds three independent string references per
item. The order of the language files is different from both the icon order
and the family/level order used for research.
"""

import argparse
import json
import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (
    ROOT
    / "sanguo-three-kingdoms-research/original/Dragon Throne - Battle of Red Cliffs"
)
CATALOG = ROOT / "client/data/mvp/academy_research.json"
DEST = CATALOG.with_name("academy_descriptions.json")
MESSAGES = {
    "appoint": 10,
    "confirm": 15,
    "research": 18,
    "stop": 26,
    "back": 48,
    "upgrade": 49,
    "group_1": 633,
    "group_2": 634,
    "group_3": 635,
    "group_4": 637,
    "level": 666,
    "empty": 0x100000 + 12,
    "upgrade_required": 0x100000 + 13,
    "officer": 0x100000 + 309,
    "appointed": 0x100000 + 355,
    "research_complete": 0x100000 + 357,
    "tech_complete": 0x100000 + 358,
    "upgrade_complete": 0x100000 + 359,
    "gold_shortage": 0x100000 + 372,
    "upgrading": 0x100000 + 413,
    "officer_required": 0x100000 + 414,
    "upgrade_tip": 0x600000 + 83,
}


def text_reader(data: Path):
    # Despite the file stem the supplied edition stores Simplified Chinese.
    short = (data / "chinesetaiwan.txs").read_bytes()
    long = (data / "chinesetaiwan.txd").read_bytes()
    short_cp, first, second = struct.unpack_from("<3I", short)
    long_cp, biographies, histories = struct.unpack_from("<3I", long)
    if short_cp != 1200 or long_cp != 1200:
        raise ValueError("Expected UTF-16LE string tables")

    def text(ref: int) -> str:
        group, index = divmod(ref, 0x100000)
        if group == 0 and index < first:
            offset = 24 + 128 * index
            raw = short[offset : offset + 128]
        elif group == 1 and index < second:
            offset = 24 + 128 * first + 256 * index
            raw = short[offset : offset + 256]
        elif group == 6 and index < histories:
            offset, size = struct.unpack_from(
                "<II", long, 28 + 8 * (biographies + index)
            )
            raw = long[offset : offset + size]
            if len(raw) != size or not raw.endswith(b"\0\0"):
                raise ValueError(f"Broken description at {ref:#x}")
        else:
            raise ValueError(f"Unknown academy text reference {ref:#x}")
        value = raw.decode("utf-16le").partition("\0")[0].strip()
        if not value:
            raise ValueError(f"Missing academy text at {ref:#x}")
        return value

    return text


def extract(data: Path) -> dict:
    text = text_reader(data)
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    library = (data / "SCIENCE.LIB").read_bytes()
    index = (data / "SCIENCE.INX").read_bytes()
    names = {
        int(row["id"].removeprefix("TECH-ITEM-")): row["name"]
        for row in catalog["items"]
    }
    items = {}
    for number, name, effect, description in struct.iter_unpack("<B3I", library[20:]):
        if number not in names:
            continue  # SCIENCE.LIB also contains four unused entries.
        if text(name) != names[number]:
            raise ValueError(f"Catalog name differs from SCIENCE.LIB item {number}")
        items[str(number)] = {
            "name": text(name),
            "effect": text(effect),
            "description": text(description),
        }

    # Each 26-byte family record holds three item IDs and three modifiers.
    # The original stable-speed hints (39, 40) say 20%, but both data tables
    # use 25. Preserve the original wording separately from simulation values.
    seen = set()
    for family in catalog["families"]:
        start = 20 + 26 * family["ordinal"]
        for slot, choice in enumerate(family["choices"]):
            number = index[start + slot]
            expected = None if number == 255 else f"TECH-ITEM-{number:02d}"
            if choice != expected:
                raise ValueError(
                    f"Unexpected SCIENCE.INX slot {family['ordinal']}/{slot}"
                )
            if choice is None:
                continue
            seen.add(number)
            (value,) = struct.unpack_from("<H", index, start + 17 + slot * 2)
            effect = items[str(number)]["effect"]
            if (
                value != family["modifiers"][slot]
                or "一二三"[slot] + "级" not in effect
            ):
                raise ValueError(f"Unexpected research level or modifier for {choice}")
            shown = 20 if number in (39, 40) else value
            if any(int(n) != shown for n in re.findall(r"[+＋](\d+)", effect)):
                raise ValueError(f"Unexpected effect text for {choice}")
    if seen != names.keys() or len(items) != len(names):
        raise ValueError("SCIENCE.LIB, SCIENCE.INX and the project catalog disagree")
    messages = {key: text(ref) for key, ref in MESSAGES.items()}
    # Replace the original engine's colour tags and substitution with a Godot format slot.
    messages["research_complete"] = messages["research_complete"].replace(
        "&102&000&199", "%s"
    )
    return {"items": items, "messages": messages}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("install", type=Path, nargs="?", default=SOURCE)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    table = extract(args.install / "DATA")
    if args.verify:
        if json.loads(DEST.read_text(encoding="utf-8")) != table:
            raise ValueError(f"Unexpected academy text in {DEST}")
    else:
        DEST.write_text(
            json.dumps(table, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
    print(f"{len(table['items'])} projects, {len(table['messages'])} academy messages")


if __name__ == "__main__":
    main()
