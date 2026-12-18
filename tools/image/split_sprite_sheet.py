"""把精灵图（角色动画序列帧）按帧拆分成单张图片。

针对「多帧横向/网格排列、帧与帧之间用一条均匀（通常偏白）的分隔线隔开」的图，
自动检测分隔线并按分隔线切分；也可以用 ``--cols`` / ``--rows`` 强制按等分网格切分。

用法::

    python tools/image/split_sprite_sheet.py <图片或目录> [-o 输出目录] [--cols N] [--rows N]

示例::

    python tools/image/split_sprite_sheet.py ".asset/素材参考/新素材图片/角色动画/刀兵/d51c5313-65ca-451a-8e33-155b14246f6c.png"
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".bmp", ".webp"}


def most_common_color(arr: np.ndarray) -> np.ndarray:
    """返回出现次数最多的颜色，通常就是整张图的底色。"""
    colors, counts = np.unique(arr.reshape(-1, 3), axis=0, return_counts=True)
    return colors[counts.argmax()].astype(np.float64)


def axis_stats(arr: np.ndarray, axis: int) -> tuple[np.ndarray, np.ndarray]:
    """按列（axis=0）或按行（axis=1）统计颜色标准差与平均亮度。"""
    std = arr.std(axis=axis).max(axis=-1)
    brightness = arr.mean(axis=axis).mean(axis=-1)
    return std, brightness


def separator_runs(
    std: np.ndarray, brightness: np.ndarray, bg_brightness: float,
    flat_tol: float, bright_margin: float,
) -> list[tuple[int, int]]:
    """找出一整条都均匀、且比底色更亮的分隔线区间（帧的分界处）。"""
    flag = (std <= flat_tol) & (brightness >= bg_brightness + bright_margin)
    runs: list[tuple[int, int]] = []
    start = None
    for i, on in enumerate(flag):
        if on and start is None:
            start = i
        elif not on and start is not None:
            runs.append((start, i - 1))
            start = None
    if start is not None:
        runs.append((start, len(flag) - 1))
    return runs


def split_axis(
    length: int, runs: list[tuple[int, int]], forced: int, margin: int = 1,
) -> list[tuple[int, int]]:
    """返回该方向上每一段的 [起始, 结束] 闭区间。"""
    if forced:  # 强制等分
        edges = [round(i * length / forced) for i in range(forced + 1)]
        return [(edges[i], edges[i + 1] - 1) for i in range(forced)]

    if not runs:  # 没检测到分隔线，整条视为一帧
        return [(0, length - 1)]

    segments: list[tuple[int, int]] = []
    prev = 0
    for start, end in runs:  # 分隔线（含边缘抗锯齿）不包含进任何一帧
        if start - margin > prev:
            segments.append((prev, start - margin - 1))
        prev = end + margin + 1
    if prev < length:
        segments.append((prev, length - 1))
    return segments


def split_image(
    path: Path, out_dir: Path, cols: int | None, rows: int | None,
) -> list[Path]:
    img = Image.open(path).convert("RGB")
    arr = np.asarray(img, dtype=np.float64)
    height, width = arr.shape[:2]

    bg = most_common_color(arr)
    bg_brightness = float(bg.mean())

    col_std, col_bri = axis_stats(arr, axis=0)
    row_std, row_bri = axis_stats(arr, axis=1)

    col_runs = separator_runs(col_std, col_bri, bg_brightness, flat_tol=6.0, bright_margin=15.0)
    row_runs = separator_runs(row_std, row_bri, bg_brightness, flat_tol=6.0, bright_margin=15.0)

    col_segments = split_axis(width, col_runs, forced=cols or 0)
    row_segments = split_axis(height, row_runs, forced=rows or 0)

    out_dir.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []
    index = 0
    for y0, y1 in row_segments:
        for x0, x1 in col_segments:
            frame = img.crop((x0, y0, x1 + 1, y1 + 1))
            index += 1
            dest = out_dir / f"{path.stem}_{index:02d}.png"
            frame.save(dest)
            written.append(dest)

    print(
        f"[{path.name}] {width}x{height} -> {len(row_segments)} 行 x {len(col_segments)} 列"
        f" = {len(written)} 帧，输出到 {out_dir}"
    )
    return written


def collect_inputs(target: Path) -> list[Path]:
    if target.is_dir():
        return sorted(p for p in target.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES)
    return [target]


def main() -> None:
    parser = argparse.ArgumentParser(description="按分隔线拆分精灵图 / 角色动画序列帧图。")
    parser.add_argument("input", type=Path, help="要拆分的图片，或包含多张图片的目录")
    parser.add_argument("-o", "--out", type=Path, default=None, help="输出目录（默认：输入同级 <名称>_frames/）")
    parser.add_argument("--cols", type=int, default=None, help="强制按列等分（不自动检测分隔线）")
    parser.add_argument("--rows", type=int, default=None, help="强制按行等分（不自动检测分隔线）")
    args = parser.parse_args()

    files = collect_inputs(args.input)
    if not files:
        parser.error(f"没有找到可处理的图片：{args.input}")

    for path in files:
        out_dir = args.out or path.parent / f"{path.stem}_frames"
        split_image(path, out_dir, cols=args.cols, rows=args.rows)


if __name__ == "__main__":
    main()
