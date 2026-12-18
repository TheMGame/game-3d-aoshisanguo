"""Export human- and AI-readable Markdown reference tables from client/data/original/."""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ORIG = ROOT / "client/data/original"
OUT = ROOT / "docs/original-reference"


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    cat = json.loads((ORIG / "catalog.json").read_text(encoding="utf-8"))
    rep = json.loads((ORIG / "import_report.json").read_text(encoding="utf-8"))

    # 1. models-summary.md
    lines = [
        "# 原版模型与数值总表（MODEL.MDL · 273 条）",
        "",
        f"- 来源版本：`{cat['source_version']}`（`DATA/MODEL.MDL` + 精灵亮色尺寸实测）",
        "- 所有耐久/费用/掩模/木材储量均为 `ORIGINAL`；占位高度由原版精灵亮色高度推导（`DERIVED`）。",
        "- 完整逐格掩模（`M`/`J`/`.`）与原始偏移字段在本地生成目录 `client/data/original/catalog.json`。",
        "",
        "| 模型 ID | 名称 | 类别 | 耐久(HP) | 费用 | 掩模外框(格) | 占格数 | 精灵亮色(px) | 木材储量 |",
        "|---|---|---:|---:|---|---|---:|---|---:|",
    ]
    for m in cat["models"]:
        g = m.get("geometry")
        box = f"{g['width']}x{g['height']}" if g else "-"
        marked = sum(r.count("M") + r.count("J") for r in g["mask_rows"]) if g else 0
        cost = ", ".join(f"{k}:{v}" for k, v in m["cost"].items()) if m["cost"] else "-"
        sb = m.get("sprite_bounds")
        spx = f"{sb['bright_size'][0]}x{sb['bright_size'][1]}" if sb else "-"
        wood = str(m["wood_capacity"]) if "wood_capacity" in m else "-"
        lines.append(
            f"| `{m['id']}` | {m['name']} | {m['class_index']} | {m['hp']} | {cost} | {box} | {marked or '-'} | {spx} | {wood} |"
        )
    (OUT / "models-summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    # 2. maps-and-missions.md
    mlines = [
        "# 原版地图（91 张）与任务（37 个）索引",
        "",
        f"- 来源版本：`{cat['source_version']}`",
        f"- 地图规模：128×128 共 **{rep['scene_sizes']['128x128']}** 张，256×256 共 **{rep['scene_sizes']['256x256']}** 张",
        f"- 对象总数：场景对象 **{rep['scene_objects']}** 个，任务附加对象 **{rep['mission_objects']}** 个（0 越界）",
        f"- 地表图块：`adv.lib` 共 **{rep['atlas_tiles']}** 块，实际引用 **{rep['atlas_tiles_used']}** 块，0 解码失败",
        "",
        "## 37 个任务（.tsk）与关联场景槽",
        "",
        "| 任务 ID | 分组 | 任务对象数 | 关联场景（槽 0..8 有效项） |",
        "|---|---|---:|---|",
    ]
    for ms in cat["missions"]:
        sc = [f"{i}:`{s}`" for i, s in enumerate(ms["scenes"]) if s]
        mlines.append(f"| `{ms['id']}` | {ms['group']} | {ms['objects']} | " + ", ".join(sc) + " |")
    mlines += [
        "",
        "## 91 张场景地图（.map / .int）",
        "",
        "| 场景 ID | 原版目录 | 尺寸 | 初始对象数 | 节点表 |",
        "|---|---|---|---:|---|",
    ]
    for s in cat["scenes"]:
        mlines.append(f"| `{s['id']}` | `{s['folder']}` | {s['width']}×{s['height']} | {s['objects']} | `{s['nodes'] or '-'}` |")
    (OUT / "maps-and-missions.md").write_text("\n".join(mlines) + "\n", encoding="utf-8")
    print(f"wrote {OUT / 'models-summary.md'} and {OUT / 'maps-and-missions.md'}")


if __name__ == "__main__":
    main()
