"""Crisp 2400x60 top-bar strips for the worker HUD (red / silver / jade), continuous 回纹 meander relief."""
"""生成工人 HUD 顶栏三套皮肤（红漆 / 银石 / 青玉）的高清回纹带 2400x60。

用法（需 pillow + numpy：uv venv temp/uivenv --python 3.12 && uv pip install pillow numpy）：
    ./temp/uivenv/bin/python tools/ui/gen_topbar.py            # 仅生成到 temp/topbar/
    ./temp/uivenv/bin/python tools/ui/gen_topbar.py --install  # 同时安装到 client/ui/assets/

安装映射：
    temp/topbar/red_top.png    -> client/ui/assets/worker/bar.png
    temp/topbar/silver_top.png -> client/ui/assets/hud/top.png 与 opening/silver_top.png
    temp/topbar/jade_top.png   -> client/ui/assets/opening/jade_top.png
安装后运行 godot --headless --path client --import 刷新导入缓存。
"""
import sys
from pathlib import Path
from PIL import Image, ImageFilter
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "temp" / "topbar"

W, H = 2400, 60
SS = 3

def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)

def build_height(period=60.0, stroke=3.8, top=16.0, bot=44.0):
    w, h = W * SS, H * SS
    S = SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    hm = np.zeros((h, w), np.float32)

    def seg(x0, y0, x1, y1, thick, val=1.0):
        # axis-aligned rounded rectangle stroke segment in supersampled px
        t = thick * S * 0.5
        X0, X1 = min(x0, x1) * S, max(x0, x1) * S
        Y0, Y1 = min(y0, y1) * S, max(y0, y1) * S
        dx = np.maximum(np.maximum(X0 - xx, xx - X1), 0)
        dy = np.maximum(np.maximum(Y0 - yy, yy - Y1), 0)
        d = np.sqrt(dx * dx + dy * dy)
        cov = np.clip(t + 0.5 * S - d, 0.0, 1.0)
        hm[:] = np.maximum(hm, cov * val)

    def diamond(cx, cy, rx, ry, val=1.0):
        d = np.abs(xx - cx * S) / (rx * S) + np.abs(yy - cy * S) / (ry * S)
        cov = np.clip((1.0 - d) * min(rx, ry) * S + 0.5, 0.0, 1.0)
        hm[:] = np.maximum(hm, cov * val)

    # continuous baseline (slight inner rail) + meander hooks
    seg(-10, bot, W + 10, bot, stroke * 0.95, 1.0)      # lower rail
    seg(-10, top, W + 10, top, stroke * 0.8, 0.92)      # upper rail
    n = int(np.ceil(W / period)) + 2
    for i in range(-1, n):
        cx = i * period + period * 0.5
        # squared spiral hook rising from the lower rail
        seg(cx - 12, bot, cx - 12, top, stroke, 1.0)
        seg(cx - 12, top, cx + 12, top, stroke, 1.0)
        seg(cx + 12, top, cx + 12, bot - 8, stroke, 1.0)
        seg(cx + 12, bot - 8, cx - 4, bot - 8, stroke, 1.0)
        seg(cx - 4, bot - 8, cx - 4, top + 8, stroke, 1.0)
        seg(cx - 4, top + 8, cx + 4, top + 8, stroke * 0.9, 0.95)
        # keystone stud between hooks
        gx = cx + period * 0.5
        seg(gx - 4, 30, gx + 4, 30, stroke * 0.9, 0.0)
        diamond(gx, 30, 3.4, 4.4, 0.9)

    # top & bottom rim lines
    seg(-10, 6.5, W + 10, 6.5, 2.6, 1.0)
    seg(-10, 52.0, W + 10, 52.0, 2.4, 1.0)
    return hm

def render_strip(palette, hm):
    w, h = W * SS, H * SS
    S = SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    pil = Image.fromarray(np.clip(hm * 255, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(radius=1.15 * S))
    hb = np.asarray(pil).astype(np.float32) / 255.0
    gy, gx = np.gradient(hb)
    bevel = np.clip(0.5 + (-gx - gy) * 38.0, 0.0, 1.0)
    mask = np.clip(hb * 1.25, 0.0, 1.0)

    v = yy / h
    bg_top, bg_mid, bg_bot = [np.array(c, np.float32) for c in palette["bg"]]
    t1 = smoothstep(0.0, 0.5, v); t2 = smoothstep(0.5, 1.0, v)
    bg = np.where((v < 0.5)[..., None], bg_top + (bg_mid - bg_top) * t1[..., None],
                  bg_mid + (bg_bot - bg_mid) * t2[..., None])
    rng = np.random.default_rng(20261227)
    noise = rng.normal(0.0, 1.0, (H, W)).astype(np.float32)
    nimg = Image.fromarray(np.clip(noise * 40 + 128, 0, 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    nimg = nimg.filter(ImageFilter.GaussianBlur(radius=1.0 * S))
    grain = (np.asarray(nimg).astype(np.float32) - 128.0) / 128.0
    bg = bg + grain[..., None] * palette.get("grain", 5.0)
    edge_dark = palette.get("edge_dark", 0.36)
    shade = 1.0 - edge_dark * (smoothstep(0.0, 0.08, v) * (1 - smoothstep(0.08, 0.24, v))
                              + (1 - smoothstep(0.88, 1.0, v)) * smoothstep(0.74, 0.92, v))
    bg = bg * shade[..., None]

    lo = np.array(palette["motif_dark"], np.float32)
    hi = np.array(palette["motif_light"], np.float32)
    mot = lo + (hi - lo) * bevel[..., None]
    mot = mot + np.array(palette.get("motif_glint", [22, 15, 5]), np.float32) * (smoothstep(0.80, 1.0, bevel)[..., None])
    out = bg * (1 - mask[..., None]) + mot * mask[..., None]
    # Calm horizontal band behind the text labels so they always read clearly.
    center_dim = palette.get("center_dim", 0.0)
    if center_dim > 0.0:
        band = smoothstep(0.16, 0.32, v) * (1.0 - smoothstep(0.68, 0.84, v))
        out = out * (1.0 - center_dim * band[..., None])
    edge = np.minimum(yy, h - 1 - yy)
    out = out * (0.55 + 0.45 * np.clip(edge / (1.6 * S), 0.0, 1.0))[..., None]
    out = np.clip(out, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGB").resize((W, H), Image.LANCZOS)

PALETTES = {
    "red": dict(bg=[(56, 23, 16), (38, 17, 12), (22, 11, 8)], motif_dark=(72, 44, 20), motif_light=(150, 106, 54),
                grain=5.0, edge_dark=0.40, center_dim=0.46),
    "silver": dict(bg=[(234, 222, 198), (216, 201, 170), (176, 158, 126)], motif_dark=(138, 108, 66), motif_light=(238, 224, 190),
                   grain=4.0, edge_dark=0.32, center_dim=0.14),
    "jade": dict(bg=[(214, 227, 204), (190, 207, 180), (150, 168, 140)], motif_dark=(84, 108, 82), motif_light=(228, 236, 208),
                 grain=4.0, edge_dark=0.32, center_dim=0.14),
}

INSTALL = {
    "red": ["worker/bar.png"],
    "silver": ["hud/top.png", "opening/silver_top.png"],
    "jade": ["opening/jade_top.png"],
}

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    hm = build_height()
    install = "--install" in sys.argv[1:]
    for name, pal in PALETTES.items():
        img = render_strip(pal, hm)
        target = OUT / f"{name}_top.png"
        img.save(target)
        print(name, img.size, target.relative_to(ROOT))
        if install:
            for rel in INSTALL[name]:
                dest = ROOT / "client" / "ui" / "assets" / rel
                dest.write_bytes(target.read_bytes())
                print("  installed ->", dest.relative_to(ROOT))
