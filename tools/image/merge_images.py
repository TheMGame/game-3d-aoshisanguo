"""把多张图片合并成一张（横向并排 / 纵向堆叠）。

用法::

    python tools/image/merge_images.py <图片1> <图片2> [...] [-o 输出文件] [--direction horizontal|vertical]

示例::

    python tools/image/merge_images.py "a.png" "b.png"
    python tools/image/merge_images.py "a.png" "b.png" -o out.png --gap 40 --align center
"""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image


def parse_color(text: str) -> tuple[int, int, int]:
    """把 ``#RRGGBB`` 或 ``RRGGBB`` 解析成 RGB 三元组。"""
    value = text.lstrip("#")
    if len(value) != 6:
        raise argparse.ArgumentTypeError(f"颜色格式应为 #RRGGBB，收到：{text}")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def merge(images: list[Image.Image], direction: str, gap: int, align: str, bg: tuple[int, int, int]) -> Image.Image:
    count = len(images)

    if direction == "horizontal":
        width = sum(im.width for im in images) + gap * (count - 1)
        height = max(im.height for im in images)
    else:
        width = max(im.width for im in images)
        height = sum(im.height for im in images) + gap * (count - 1)

    canvas = Image.new("RGB", (width, height), bg)

    offset = 0
    for im in images:
        if direction == "horizontal":
            if align == "start":
                top = 0
            elif align == "end":
                top = height - im.height
            else:
                top = (height - im.height) // 2
            canvas.paste(im, (offset, top))
            offset += im.width + gap
        else:
            if align == "start":
                left = 0
            elif align == "end":
                left = width - im.width
            else:
                left = (width - im.width) // 2
            canvas.paste(im, (left, offset))
            offset += im.height + gap

    return canvas


def main() -> None:
    parser = argparse.ArgumentParser(description="把多张图片合并成一张。")
    parser.add_argument("images", nargs="+", type=Path, help="要合并的图片，至少两张，按给定顺序排列")
    parser.add_argument("-o", "--out", type=Path, default=None, help="输出文件（默认：首张图同级的 <名称>_merged.png）")
    parser.add_argument("--direction", choices=["horizontal", "vertical"], default="horizontal", help="排列方向（默认横向并排）")
    parser.add_argument("--gap", type=int, default=0, help="图片之间的间隔像素（默认 0）")
    parser.add_argument("--align", choices=["start", "center", "end"], default="center", help="垂直于排列方向的对齐方式（默认居中）")
    parser.add_argument("--bg", type=parse_color, default=(255, 255, 255), help="背景色 #RRGGBB（默认白色）")
    args = parser.parse_args()

    if len(args.images) < 2:
        parser.error("至少需要两张图片")

    loaded = [Image.open(p).convert("RGB") for p in args.images]
    result = merge(loaded, args.direction, args.gap, args.align, args.bg)

    out = args.out or args.images[0].parent / f"{args.images[0].stem}_merged.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    result.save(out)

    print(
        f"合并 {len(loaded)} 张（{args.direction}）-> {result.width}x{result.height}，输出到 {out}"
    )


if __name__ == "__main__":
    main()
