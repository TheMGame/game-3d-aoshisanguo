# UI asset pipeline used for the "gilded lacquer" UI refresh.
# Inputs are the AI-generated masters in temp/gen/ (git-ignored); outputs go to client/ui/assets/.
# Requires Pillow + numpy:  uv venv temp/uivenv --python 3.12 && uv pip install pillow numpy
# Usage:  ./temp/uivenv/bin/python tools/ui/uiprocess.py large farm stats buildings market arsenal ship_temple rites academy tiny
#!/usr/bin/env python3
"""Process generated UI art into game-ready textures."""
import os, sys, math
from collections import deque
import numpy as np
from PIL import Image, ImageFilter, ImageEnhance, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ASSETS = os.path.join(ROOT, "client/ui/assets")
GEN = os.path.join(ROOT, "temp/gen")
MASTERS = os.path.join(ROOT, "temp/masters")
os.makedirs(MASTERS, exist_ok=True)


def save_png(img, rel_path, optimize=True):
    out = os.path.join(ASSETS, rel_path)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out, "PNG", optimize=optimize)
    return out


def dilate(mask, iterations=1):
    m = mask.copy()
    for _ in range(iterations):
        p = np.pad(m, 1, mode="constant", constant_values=False)
        m = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:] \
            | p[:-2, :-2] | p[:-2, 2:] | p[2:, :-2] | p[2:, 2:]
    return m


def key_cell(cell_img, t_hard=46.0, t_soft=120.0):
    """Remove a flat studio background connected to the cell border."""
    a = np.asarray(cell_img.convert("RGB")).astype(np.float32)
    h, w, _ = a.shape
    corners = np.concatenate([
        a[:8, :8].reshape(-1, 3), a[:8, -8:].reshape(-1, 3),
        a[-8:, :8].reshape(-1, 3), a[-8:, -8:].reshape(-1, 3)])
    bg = np.median(corners, axis=0)
    d = np.sqrt(((a - bg[None, None, :]) ** 2).sum(axis=2))
    hard = d < t_hard
    visited = np.zeros((h, w), bool)
    dq = deque()
    for x in range(w):
        for y in (0, h - 1):
            if hard[y, x] and not visited[y, x]:
                visited[y, x] = True
                dq.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if hard[y, x] and not visited[y, x]:
                visited[y, x] = True
                dq.append((y, x))
    while dq:
        y, x = dq.popleft()
        if y > 0 and hard[y - 1, x] and not visited[y - 1, x]:
            visited[y - 1, x] = True; dq.append((y - 1, x))
        if y < h - 1 and hard[y + 1, x] and not visited[y + 1, x]:
            visited[y + 1, x] = True; dq.append((y + 1, x))
        if x > 0 and hard[y, x - 1] and not visited[y, x - 1]:
            visited[y, x - 1] = True; dq.append((y, x - 1))
        if x < w - 1 and hard[y, x + 1] and not visited[y, x + 1]:
            visited[y, x + 1] = True; dq.append((y, x + 1))
    alpha = np.ones((h, w), np.float32)
    alpha[visited] = 0.0
    fringe = dilate(visited, 2) & ~visited
    # A fringe pixel is background-like only if it is still within the soft distance.
    soft = fringe & (d < t_soft)
    alpha[soft] = np.clip((d[soft] - t_hard) / (t_soft - t_hard), 0.0, 1.0)
    # Second ring, fainter.
    soft2 = dilate(visited, 3) & ~visited & ~soft & (d < t_hard * 1.5)
    alpha[soft2] = np.clip((d[soft2] - t_hard) / (t_soft - t_hard) * 0.5, 0.0, 0.5)
    rgb = a.copy()
    # Unmix background from semi-transparent edge pixels.
    semi = (alpha > 0.02) & (alpha < 0.999)
    if semi.any():
        al = np.maximum(alpha[semi], 0.08)[:, None]
        rgb[semi] = np.clip((a[semi] - (1.0 - al) * bg[None, :]) / al, 0, 255)
    # Global magenta despill for surviving pinkish fringe.
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    excess = np.minimum(r, b) - g
    spill = (excess > 22) & (np.minimum(r, b) > 110) & (alpha > 0.0)
    if spill.any():
        cut = (excess[spill] - 14) * 0.65
        rgb[..., 0][spill] = np.clip(r[spill] - cut, 0, 255)
        rgb[..., 2][spill] = np.clip(b[spill] - cut, 0, 255)
    out = np.dstack([np.clip(rgb, 0, 255), np.clip(alpha * 255.0, 0, 255)]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def key_rose(cell_img):
    """Matte a painterly blob painted on a flat rose/magenta backdrop.
    Uses a GIMP-style colour-to-alpha mixed with a magenta-cast detector so that
    dark brown/gold icons stay opaque while pink-tinted glow blends fade away."""
    a = np.asarray(cell_img.convert("RGB")).astype(np.float32)
    corners = np.concatenate([a[:8, :8].reshape(-1, 3), a[:8, -8:].reshape(-1, 3),
                              a[-8:, :8].reshape(-1, 3), a[-8:, -8:].reshape(-1, 3)])
    bg = np.median(corners, axis=0)
    R, G, B = a[..., 0], a[..., 1], a[..., 2]
    ac = np.where(a > bg, (a - bg) / np.maximum(255.0 - bg, 1.0), (bg - a) / np.maximum(bg, 1.0))
    alpha_g = np.clip(ac.max(-1), 0.0, 1.0)
    if bg[2] > bg[1] and bg[0] > bg[1]:
        w = np.clip(((B - G) - 9.0) / 18.0, 0.0, 1.0) * np.clip(((R - G) - 14.0) / 24.0, 0.0, 1.0)
    else:
        w = np.zeros_like(R)
    alpha = 1.0 - w * (1.0 - alpha_g)
    d = np.sqrt(((a - bg) ** 2).sum(-1))
    alpha = np.where(d < 14.0, 0.0, alpha)
    alpha = np.where(d < 28.0, alpha * np.clip((d - 14.0) / 14.0, 0.0, 1.0), alpha)
    alpha = np.clip((alpha - 0.05) / 0.95, 0.0, 1.0)
    al = np.clip(alpha, 0.06, 1.0)[..., None]
    fg = np.clip((a - (1.0 - al) * bg[None, None, :]) / al, 0.0, 255.0)
    excess = np.minimum(fg[..., 0], fg[..., 2]) - fg[..., 1]
    cut = np.clip((excess - 6.0) * 0.85, 0.0, None)
    fg[..., 0] -= cut
    fg[..., 2] -= cut
    fg[..., 1] += cut * 0.12
    lum = (0.32 * fg[..., 0] + 0.5 * fg[..., 1] + 0.18 * fg[..., 2])[..., None]
    haze = (np.clip((0.55 - alpha) / 0.55, 0.0, 1.0) * 0.7)[..., None]
    warm = np.array([1.06, 0.98, 0.82], np.float32)[None, None, :]
    fg = fg * (1.0 - haze) + lum * warm * haze
    out = np.dstack([np.clip(fg, 0, 255), alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def crop_tile_square(cell_img, size=256):
    """Crop the painted square tile out of a flat backdrop cell (no matting)."""
    a = np.asarray(cell_img.convert("RGB")).astype(np.float32)
    corners = np.concatenate([a[:8, :8].reshape(-1, 3), a[:8, -8:].reshape(-1, 3),
                              a[-8:, :8].reshape(-1, 3), a[-8:, -8:].reshape(-1, 3)])
    bg = np.median(corners, axis=0)
    mask = np.sqrt(((a - bg) ** 2).sum(-1)) > 34.0
    rows = np.where(mask.sum(1) > 12)[0]
    cols = np.where(mask.sum(0) > 12)[0]
    if len(rows) == 0 or len(cols) == 0:
        return Image.new("RGBA", (size, size), (0, 0, 0, 0))
    w = int(cols.max()) + 1 - int(cols.min())
    h = int(rows.max()) + 1 - int(rows.min())
    ix, iy = int(w * 0.04), int(h * 0.04)
    crop = cell_img.crop((int(cols.min()) + ix, int(rows.min()) + iy,
                          int(cols.max()) + 1 - ix, int(rows.max()) + 1 - iy)).convert("RGBA")
    side = max(crop.width, crop.height)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
    master = canvas.resize((size, size), Image.LANCZOS)
    # Feather rounded corners so the scene tile melts into the lacquer frame.
    arr = np.asarray(master).astype(np.float32)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cx = cy = (size - 1) / 2.0
    half = size * 0.5 - 1.0
    rad = size * 0.085
    feather = size * 0.03
    qx = np.abs(xx - cx) - (half - rad)
    qy = np.abs(yy - cy) - (half - rad)
    dist = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2) + np.minimum(np.maximum(qx, qy), 0) - rad
    edge = np.clip(1.0 - (dist + feather * 0.5) / feather, 0.0, 1.0)
    arr[..., 3] *= edge
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def trim_square(img, pad_ratio=0.05, size=256, threshold=18):
    a = np.asarray(img)[..., 3]
    ys, xs = np.where(a > threshold)
    if len(xs) == 0:
        return Image.new("RGBA", (size, size), (0, 0, 0, 0))
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    crop = img.crop((x0, y0, x1, y1))
    side = max(crop.width, crop.height)
    side = int(round(side * (1 + pad_ratio * 2)))
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
    return canvas.resize((size, size), Image.LANCZOS)


def slice_sheet(path, cols, rows, names, master_prefix=None, t_hard=46.0, t_soft=120.0,
                pad_ratio=0.05, tile_mask=0.0, verbose=True, key_mode="dist"):
    """Slice a generated sheet into trimmed 256x256 RGBA master icons."""
    img = Image.open(path).convert("RGB")
    W, H = img.size
    cw, ch = W / cols, H / rows
    masters = {}
    for i, name in enumerate(names):
        if name is None:
            continue
        r, c = divmod(i, cols)
        cell = img.crop((int(c * cw), int(r * ch), int((c + 1) * cw), int((r + 1) * ch)))
        if key_mode == "rose":
            master = trim_square(key_rose(cell), pad_ratio=pad_ratio)
        elif key_mode == "square":
            master = crop_tile_square(cell)
        else:
            keyed = key_cell(cell, t_hard, t_soft)
            master = trim_square(keyed, pad_ratio=pad_ratio)
        if tile_mask > 0:
            # Rounded, slightly feathered rectangle for full-scene tiles.
            arr = np.asarray(master).astype(np.float32)
            hh, ww = arr.shape[:2]
            yy, xx = np.mgrid[0:hh, 0:ww].astype(np.float32)
            cx = (ww - 1) / 2.0
            cy = (hh - 1) / 2.0
            rad = ww * 0.5 * (1.0 - tile_mask)
            feather = ww * tile_mask * 0.55 + 2.0
            qx = np.abs(xx - cx) - (ww * 0.5 - tile_mask * ww * 0.5 - 1.0) + rad
            qy = np.abs(yy - cy) - (hh * 0.5 - tile_mask * hh * 0.5 - 1.0) + rad
            dist = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2) + np.minimum(np.maximum(qx, qy), 0) - rad
            edge = np.clip(1.0 - (dist + feather * 0.5) / feather, 0.0, 1.0)
            arr[..., 3] *= edge
            master = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
        out = os.path.join(MASTERS, (master_prefix + name if master_prefix else name) + ".png")
        master.save(out)
        masters[name] = master
        if verbose:
            print("  master", name)
    return masters


def lacquer_tile(master, size=256):
    """Mount a painterly master inside a dark lacquer tile with a bronze rim,
    matching the framed command icons already shipped in the project."""
    S = size
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    cx = cy = (S - 1) / 2.0
    r = np.sqrt(((xx - cx) / (S * 0.66)) ** 2 + ((yy - cy) / (S * 0.66)) ** 2)
    glow = np.clip(1.0 - r, 0, 1) ** 1.4
    dark = np.array([30, 19, 13], np.float32)
    light = np.array([112, 74, 42], np.float32)
    base = dark[None, None, :] + glow[..., None] * (light - dark)[None, None, :]
    rad = S * 0.105

    def rr_mask(inset=0.0, radius=None):
        r0 = rad if radius is None else radius
        x1 = S - 1 - inset
        dx = np.maximum(np.abs(xx - cx) - (x1 - inset) / 2 + r0, 0)
        dy = np.maximum(np.abs(yy - cy) - (x1 - inset) / 2 + r0, 0)
        d = np.sqrt(dx * dx + dy * dy) - r0
        return np.clip(0.5 - d, 0, 1)

    outer = rr_mask(0.0)
    bg = np.zeros((S, S, 4), np.float32)
    bg[..., :3] = base
    bg[..., 3] = outer * 255
    tile = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), "RGBA")
    inset = int(S * 0.045)
    art = master.resize((S - 2 * inset, S - 2 * inset), Image.LANCZOS)
    arr_art = np.asarray(art).astype(np.float32)
    arr_art[..., :3] = np.clip((arr_art[..., :3] - 128.0) * 1.10 + 138.0, 0, 255)
    art = Image.fromarray(arr_art.astype(np.uint8), "RGBA").filter(
        ImageFilter.UnsharpMask(radius=1.2, percent=55, threshold=2))
    tile.alpha_composite(art, (inset, inset))
    arr = np.asarray(tile).astype(np.float32)
    arr[..., 3] *= outer
    inner = rr_mask(S * 0.04, rad * 0.78)
    ring = np.clip(outer - inner, 0, 1)
    lum = 0.55 + 0.45 * np.clip(1.0 - (xx + yy) / (2 * S), 0, 1) * 1.5
    gold = np.array([168, 124, 66], np.float32)
    hi = np.array([242, 208, 142], np.float32)
    ringrgb = gold[None, None, :] * (1 - lum[..., None] * 0.3) + hi[None, None, :] * (lum[..., None] * 0.5)
    groove = np.clip(inner - rr_mask(S * 0.04 + 2.0, rad * 0.78 - 1.5), 0, 1)
    ringrgb = ringrgb * (1 - groove[..., None] * 0.55)
    out = arr.copy()
    out[..., :3] = arr[..., :3] * (1 - ring[..., None]) + ringrgb * ring[..., None]
    out[..., 3] = np.maximum(arr[..., 3], np.clip(ring + inner, 0, 1) * 255)
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")


def export_sizes(master, targets):
    """targets: list of (rel_asset_path, px_size)"""
    for rel, px in targets:
        img = master.resize((px, px), Image.LANCZOS) if px != master.width else master.copy()
        save_png(img, rel)


# ---------------------------------------------------------------- frames / backgrounds
def install_large_art():
    # Backgrounds
    for src, dst in [("menu_bg_hy2.png", "skirmish/palace_wide.png"),
                     ("lobby_bg_hy.png", "skirmish/lobby.png"),
                     ("options_bg_hy.png", "skirmish/options_wide.png"),
                     ("loading_bg_hy.png", "skirmish/loading.png")]:
        img = Image.open(os.path.join(GEN, src)).convert("RGB")
        save_png(img, dst)
        print("bg", dst, img.size)

    # Logo: feather outer edge so the dark plaque melts into the menu art.
    logo = Image.open(os.path.join(GEN, "logo_test_hy.png")).convert("RGB")
    w, h = logo.size
    inset = int(w * 0.012)
    logo = logo.crop((inset, inset, w - inset, h - inset)).resize((1280, 853), Image.LANCZOS)
    arr = np.asarray(logo).astype(np.float32)
    hh, ww = arr.shape[:2]
    m = int(ww * 0.035)
    fx = np.clip(np.minimum(np.arange(ww), ww - 1 - np.arange(ww)) / m, 0, 1)
    fy = np.clip(np.minimum(np.arange(hh), hh - 1 - np.arange(hh)) / m, 0, 1)
    ease = lambda t: t * t * (3 - 2 * t)
    mask = ease(fy)[:, None] * ease(fx)[None, :]
    arr = np.dstack([arr, mask[..., None] * 255.0])
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA").save(
        os.path.join(ASSETS, "skirmish/logo_hd.png"), "PNG", optimize=True)
    print("logo logo_hd.png", (1280, 853))

    # HUD frames 2400x480 -> 2400x486
    for src, dsts in [("frame_up_hy.png", ["worker/frame.png"]),
                      ("cloth_up_hy.png", ["hud/cloth.png", "opening/silver.png"]),
                      ("jade_up_hy.png", ["opening/jade.png"])]:
        im = Image.open(os.path.join(GEN, src)).convert("RGB").resize((2400, 486), Image.LANCZOS)
        for dst in dsts:
            save_png(im, dst)
            print("frame", dst, im.size)

    # Ledger 1280x1184 -> 1248x1152
    ledger = Image.open(os.path.join(GEN, "ledger_up_hy.png")).convert("RGB").resize((1248, 1152), Image.LANCZOS)
    save_png(ledger, "opening/ledger.png")
    print("ledger opening/ledger.png", ledger.size)

    # Thin bars & rows: high quality upscale + gentle sharpen.
    def upscale_rel(rel, factor, sharpen=55):
        p = os.path.join(ASSETS, rel)
        im = Image.open(p).convert("RGBA")
        big = im.resize((im.width * factor, im.height * factor), Image.LANCZOS)
        rgb = big.convert("RGB").filter(ImageFilter.UnsharpMask(radius=1.6, percent=sharpen, threshold=2))
        rgb.putalpha(big.getchannel("A"))
        save_png(rgb, rel)
        print("strip", rel, big.size)

    for rel in ["worker/bar.png", "hud/top.png", "opening/jade_top.png", "opening/silver_top.png"]:
        upscale_rel(rel, 3, 50)
    for rel in ["hud/resource_row.png", "opening/red_row.png", "opening/jade_row.png", "opening/silver_row.png"]:
        upscale_rel(rel, 3, 50)

    # Tooltip paper: crop the inner cloth from the AI render, darken it to deep brown.
    tp = Image.open(os.path.join(GEN, "tooltip_up_hy.png")).convert("RGB")
    w, h = tp.size
    crop = tp.crop((int(w * 0.14), int(h * 0.15), int(w * 0.86), int(h * 0.85)))
    crop = crop.resize((1770, 1500), Image.LANCZOS)
    arr = np.asarray(crop).astype(np.float32)
    lum = arr.mean(axis=2, keepdims=True)
    # Compress contrast and map to original deep-brown palette.
    arr = 38.0 + (lum - lum.mean()) * 0.30 + (arr - lum) * 0.12
    tint = np.array([1.18, 0.84, 0.62])
    arr = np.clip(arr * tint[None, None, :], 0, 255).astype(np.uint8)
    Image.fromarray(arr, "RGB").save(os.path.join(ASSETS, "academy/tooltip_bg.png"), "PNG", optimize=True)
    print("tooltip_bg", (1770, 1500))


# ---------------------------------------------------------------- icon sheets
FARM = ["field", "pig", "grain", "meat", "rations", "drink", "wine", "brewing",
        "resting", "idle", "logger", "wood", "iron", "tax", "troops", "link"]

STATS = ["gold", "residents", "workers", "guard", "health", "labor", "house", "officer",
         "village_rate", "village_residents", "city", "hourglass", "menu", "help", "settings", "stock"]

BUILDINGS = ["house", "farm", "workshop", "warehouse", "barracks", "bow_barracks",
             "spear_barracks", "elite_barracks", "academy", "inn", "temple", "market",
             "stable", "arsenal", "shipyard", "house_alt"]


FRAMED = ["field", "pig", "grain", "rations", "drink", "wine", "brewing", "idle", "logger", "wood", "iron"]


def install_farm_icons():
    masters = slice_sheet(os.path.join(GEN, "sheet_farm.png"), 4, 4, FARM, pad_ratio=0.05, tile_mask=0.05)
    # opening/meat, resting, tax, link are already high-res framed tiles in the repo.
    for name in FRAMED:
        tile = lacquer_tile(masters[name])
        export_sizes(tile, [("opening/%s.png" % name, 128)])
    export_sizes(masters["troops"], [("opening/troops.png", 128)])
    for name in ["wood", "iron", "idle"]:
        export_sizes(masters[name], [("worker/%s.png" % name, 64)])
    export_sizes(masters["wood"], [("hud/wood.png", 152)])
    export_sizes(masters["iron"], [("hud/iron.png", 152)])
    export_sizes(masters["grain"], [("hud/grain.png", 152)])
    export_sizes(masters["meat"], [("hud/meat.png", 152)])
    export_sizes(masters["rations"], [("hud/food.png", 152)])
    export_sizes(masters["drink"], [("hud/wine.png", 152)])
    # 15x15 goods glyphs used by market / transport / temple / disaster panels.
    for src, dsts in [("grain", ["market/grain.png", "temple/grain.png"]),
                      ("meat", ["market/meat.png", "temple/meat.png"]),
                      ("rations", ["market/food.png"]),
                      ("drink", ["market/wine.png", "temple/wine.png"]),
                      ("wood", ["market/wood.png"]),
                      ("iron", ["market/iron.png"])]:
        for dst in dsts:
            if os.path.exists(os.path.join(ASSETS, dst)):
                export_sizes(masters[src], [(dst, 64)])
    print("farm icons done")


def install_stat_icons():
    masters = slice_sheet(os.path.join(GEN, "sheet_stats.png"), 4, 4, STATS, pad_ratio=0.05)
    export_sizes(masters["gold"], [("worker/gold.png", 80), ("hud/gold.png", 152),
                                   ("academy/cost_gold.png", 72), ("relief/coin.png", 72)])
    export_sizes(masters["residents"], [("worker/residents.png", 80)])
    export_sizes(masters["workers"], [("worker/workers.png", 80)])
    export_sizes(masters["health"], [("worker/health.png", 80)])
    export_sizes(masters["labor"], [("worker/labor.png", 80)])
    export_sizes(masters["house"], [("opening/stat_house.png", 128)])
    export_sizes(masters["officer"], [("opening/officer.png", 128)])
    export_sizes(masters["village_rate"], [("opening/village_rate.png", 128)])
    export_sizes(masters["village_residents"], [("opening/village_residents.png", 128)])
    export_sizes(masters["city"], [("worker/city.png", 96), ("hud/city.png", 152)])
    export_sizes(masters["hourglass"], [("worker/hourglass.png", 112), ("hud/hourglass.png", 152)])
    export_sizes(masters["menu"], [("worker/menu.png", 112), ("hud/menu.png", 152)])
    export_sizes(masters["help"], [("worker/help.png", 112), ("hud/help.png", 152)])
    export_sizes(masters["settings"], [("worker/settings.png", 112)])
    export_sizes(masters["stock"], [("worker/stock.png", 112)])
    # academy cost icons reuse the goods masters.
    farm = {n: Image.open(os.path.join(MASTERS, n + ".png")) for n in ["rations", "wood", "iron"]}
    export_sizes(farm["rations"], [("academy/cost_food.png", 64)])
    export_sizes(farm["wood"], [("academy/cost_wood.png", 64)])
    export_sizes(farm["iron"], [("academy/cost_iron.png", 64)])
    print("stat icons done")


def install_buildings():
    masters = slice_sheet(os.path.join(GEN, "sheet_buildings.png"), 4, 4, BUILDINGS,
                          pad_ratio=0.04, t_hard=40.0, t_soft=105.0)
    for name, m in masters.items():
        export_sizes(m, [("construction/%s.png" % name, 256)])
    print("buildings done")


MARKET = ["buying", "selling", "plus", "minus", "confirm", "cancel", "price", "total",
          "visitor", "market_stall", "supply_cart", "once", "repeat", "target", "load", "pack"]
ARSENAL = ["ballista", "catapult", "thunder_cart", "kite_cart", "ladder", "lantern_cart", "kite", "camp",
           "pack", "supply_cart", "leave", "leave_all", "train", "horse", "warhorse", "breed"]
SHIP_TEMPLE = ["dismount", "unhitch", "rally", "dock", "land", "land_all", "reed_ship", "tower_ship",
               "yard", "folk", "revive", "state", "incense", "experience", "intelligence", "leadership"]
RITES = ["rite_0", "rite_1", "rite_2", "rite_3", "rite_4", "rite_5", "rite_6", "rite_7",
         "rite_8", "rite_9", "rite_10", "rite_11", "strength", "loyalty", "level", "extra"]


def _framed(master):
    return lacquer_tile(master)


def install_market():
    m = slice_sheet(os.path.join(GEN, "sheet_market.png"), 4, 4, MARKET, pad_ratio=0.05, tile_mask=0.04)
    export_sizes(_framed(m["buying"]), [("market/buying.png", 128), ("market/buy.png", 112)])
    export_sizes(_framed(m["selling"]), [("market/selling.png", 128), ("market/sell.png", 112)])
    export_sizes(m["plus"], [("market/plus.png", 64)])
    export_sizes(m["minus"], [("market/minus.png", 64)])
    export_sizes(_framed(m["confirm"]), [("market/confirm.png", 112)])
    export_sizes(_framed(m["cancel"]), [("market/cancel.png", 112)])
    export_sizes(m["confirm"], [("relief/confirm.png", 64)])
    export_sizes(m["cancel"], [("relief/cancel.png", 64)])
    export_sizes(m["price"], [("market/price.png", 80)])
    export_sizes(m["total"], [("market/total.png", 80)])
    export_sizes(_framed(m["visitor"]), [("market/visitor.png", 128)])
    export_sizes(m["market_stall"], [("market/market_stall.png", 128)])
    export_sizes(_framed(m["supply_cart"]), [("arsenal/supply_cart.png", 128)])
    export_sizes(_framed(m["once"]), [("logistics/once.png", 128)])
    export_sizes(_framed(m["repeat"]), [("logistics/repeat.png", 128)])
    export_sizes(_framed(m["target"]), [("logistics/target.png", 128)])
    export_sizes(_framed(m["pack"]), [("arsenal/pack.png", 128)])
    print("market icons done")


def install_arsenal():
    m = slice_sheet(os.path.join(GEN, "sheet_arsenal.png"), 4, 4, ARSENAL, pad_ratio=0.05, t_hard=44.0, t_soft=110.0)
    for name in ["ballista", "catapult", "thunder_cart", "kite_cart", "ladder", "lantern_cart", "kite", "camp",
                 "pack", "supply_cart", "leave", "leave_all"]:
        export_sizes(_framed(m[name]), [("arsenal/%s.png" % name, 128)])
    for name in ["train", "horse", "warhorse", "breed"]:
        export_sizes(_framed(m[name]), [("stable/%s.png" % name, 128)])
    print("arsenal icons done")


def install_ship_temple():
    m = slice_sheet(os.path.join(GEN, "sheet_ship_temple.png"), 4, 4, SHIP_TEMPLE, pad_ratio=0.05, t_hard=40.0, t_soft=100.0)
    export_sizes(_framed(m["dismount"]), [("stable/dismount.png", 128)])
    export_sizes(_framed(m["rally"]), [("stable/rally.png", 128)])
    for name in ["dock", "land", "land_all", "reed_ship", "tower_ship", "yard"]:
        export_sizes(_framed(m[name]), [("shipyard/%s.png" % name, 128)])
    for name in ["folk", "revive", "state"]:
        export_sizes(_framed(m[name]), [("temple/%s.png" % name, 128)])
    for name in ["incense", "experience", "intelligence", "leadership"]:
        export_sizes(m[name], [("temple/%s.png" % name, 64)])
    print("ship/temple icons done")


def install_rites():
    m = slice_sheet(os.path.join(GEN, "sheet_rites.png"), 4, 4, RITES, pad_ratio=0.02, tile_mask=0.0, t_hard=38.0, t_soft=90.0)
    for i in range(12):
        export_sizes(_framed(m["rite_%d" % i]), [("temple/rite_%d.png" % i, 128)])
    for name in ["strength", "loyalty", "level", "extra"]:
        export_sizes(m[name], [("temple/%s.png" % name, 64)])
    print("rite icons done")


ACADEMY_SHEETS = [
    ("sheet_academy1.png", ["topic_00", "topic_01", "topic_02", "topic_03",
                            "topic_04", "topic_05", "topic_06", "topic_07",
                            "topic_08", "topic_09", "topic_10", "topic_11",
                            "topic_12", "topic_13", "topic_14", "topic_16"]),
    ("sheet_academy2.png", ["topic_17", "topic_18", "topic_19", "topic_20",
                            "topic_21", "topic_22", "topic_23", "topic_24",
                            "topic_25", "topic_26", "topic_27", "topic_30",
                            "topic_31", "topic_32", "topic_33", "topic_34"]),
    ("sheet_academy3.png", ["topic_35", "topic_36", "topic_37", "topic_38",
                            "topic_39", "topic_40", "topic_41", "topic_42",
                            "topic_43", "topic_44", "topic_45", "topic_46",
                            "topic_47", "topic_48", "topic_49", "topic_50"]),
    ("sheet_academy4.png", ["topic_51", "topic_52", "topic_53", "topic_54",
                            "topic_55", "topic_56", "topic_57", "topic_58",
                            "topic_59", "topic_60", "topic_61", "topic_62",
                            "topic_63", "topic_64", "topic_65", "topic_66"]),
    ("sheet_academy5.png", ["topic_68", "topic_69", "topic_70", "topic_71",
                            "topic_72", "topic_73", None, None, None, None, None, None, None, None, None, None]),
]


def install_academy():
    count = 0
    for i, (sheet, names) in enumerate(ACADEMY_SHEETS):
        # Sheets 1, 2, 5 are painterly blobs on a rose/magenta backdrop (matte them);
        # sheets 3, 4 are square vignette scene tiles (crop the painted tile directly).
        mode = "square" if i in (2, 3) else "rose"
        m = slice_sheet(os.path.join(GEN, sheet), 4, 4, names, pad_ratio=0.04, key_mode=mode)
        for name in names:
            if name is None:
                continue
            export_sizes(_framed(m[name]), [("academy/%s.png" % name, 128)])
            count += 1
    print("academy icons done:", count)


TINY = ["gold", "residents", "workers", "guard",
        "health", "labor", "house", "officer",
        "village_rate", "village_residents", "troops", "drink",
        "wood", "iron", "grain", "meat"]
TINY2 = ["food", "rations", "sack", "millstone"]


def install_tiny():
    # Bold flat emblems for 16-20px stat slots (opening/stat_<name>.png) and the top bar.
    m = slice_sheet(os.path.join(GEN, "sheet_tiny.png"), 4, 4, TINY, pad_ratio=0.06, key_mode="rose")
    for name in TINY:
        export_sizes(m[name], [("opening/stat_%s.png" % name, 64)])
    for name in ["gold", "residents", "workers", "health", "labor", "wood", "iron"]:
        export_sizes(m[name], [("worker/%s.png" % name, 64)])
    for name, hud_name in [("gold", "gold"), ("wood", "wood"), ("iron", "iron"), ("grain", "grain"),
                           ("meat", "meat"), ("drink", "wine")]:
        export_sizes(m[name], [("hud/%s.png" % hud_name, 76)])
    m2 = slice_sheet(os.path.join(GEN, "sheet_tiny2.png"), 2, 2, TINY2, pad_ratio=0.06, key_mode="rose")
    export_sizes(m2["food"], [("opening/stat_food.png", 64), ("hud/food.png", 76)])
    export_sizes(m2["rations"], [("opening/stat_rations.png", 64)])
    export_sizes(m2["sack"], [("opening/stat_sack.png", 64)])
    print("tiny icons done")


if __name__ == "__main__":
    steps = sys.argv[1:] or ["large", "farm", "stats", "buildings"]
    for s in steps:
        print("==", s)
        if s == "large":
            install_large_art()
        elif s == "farm":
            install_farm_icons()
        elif s == "stats":
            install_stat_icons()
        elif s == "buildings":
            install_buildings()
        elif s == "market":
            install_market()
        elif s == "arsenal":
            install_arsenal()
        elif s == "ship_temple":
            install_ship_temple()
        elif s == "rites":
            install_rites()
        elif s == "academy":
            install_academy()
        elif s == "tiny":
            install_tiny()
