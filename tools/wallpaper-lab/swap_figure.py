#!/usr/bin/env python
"""swap_figure — put an object photo (shot on black) where the figure under the funnel tip stands.

  swap_figure.py vortex                     run preset "vortex" from wallpapers.json
  swap_figure.py vortex --height 500          same, overriding one knob
  swap_figure.py --base B --object O --out PREFIX --anchor X,Y --height H [--cut-y N] [--erase SHAPES]

Writes:
  PREFIX_plate.png    figure erased + glow at the mouth, NO object  -> animate.py base (it moves)
  PREFIX_object.png   RGBA, full size, object in place               -> animate.py --overlay (stays still)
  PREFIX_preview.png  plate + object, small                          -> quick look
  PREFIX_crop.png     100 % crop around the object                   -> check label and the mouth
  PREFIX_display.png  the mouth at the size it is seen on screen      -> judge the look HERE, not at 100 %
Shapes for --erase (full-res px of the base): "poly:x1,y1,x2,y2,...;ellipse:cx,cy,rx,ry,angle_deg".
The object is cut out by brightness (black background), largest blob, holes filled; rows above
--cut-y are dropped (e.g. a bottle cap) and an opening is drawn on the new top edge.
--mouth 2 (default): an open neck. The opening is a hole in the object (the moving smoke shows through it),
the front lip of the glass crosses the smoke, the back lip is a faint highlight. --squeeze narrows the
funnel so that it enters the hole instead of passing behind the neck; light never spills below the rim
outside the neck. --mouth 1: the old flat glowing lid.
"""
import argparse, json, os, sys
import numpy as np
from PIL import Image, ImageDraw
import cv2
from scipy import ndimage as ndi

HERE = os.path.dirname(os.path.abspath(__file__))
PRESETS = os.path.join(HERE, "wallpapers.json")


def disk(r):
    yy, xx = np.mgrid[-r:r + 1, -r:r + 1]
    return (xx * xx + yy * yy) <= r * r


def shapes_mask(spec, size):
    m = Image.new("L", size, 0)
    d = ImageDraw.Draw(m)
    for part in [p.strip() for p in spec.split(";") if p.strip()]:
        if ":" not in part:
            sys.exit(f"--erase: '{part}' needs a kind, e.g. poly:... or ellipse:...")
        kind, nums = part.split(":", 1)
        v = [float(t) for t in nums.split(",")]
        if kind == "poly":
            if len(v) < 6 or len(v) % 2:
                sys.exit(f"--erase poly needs x,y pairs (3+ points): {part}")
            d.polygon(list(zip(v[0::2], v[1::2])), fill=255)
        elif kind == "ellipse":
            cx, cy, rx, ry = v[:4]
            ang = np.radians(v[4] if len(v) > 4 else 0.0)
            t = np.linspace(0, 2 * np.pi, 120)
            ca, sa = np.cos(ang), np.sin(ang)
            d.polygon([(cx + rx * np.cos(q) * ca - ry * np.sin(q) * sa,
                        cy + rx * np.cos(q) * sa + ry * np.sin(q) * ca) for q in t], fill=255)
        else:
            sys.exit(f"--erase: unknown shape '{kind}' (use poly: or ellipse:)")
    return np.asarray(m) > 0


def gauss2d(h, w, cx, cy, sx, sy):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    return np.exp(-(((xx - cx) / sx) ** 2 + ((yy - cy) / sy) ** 2) / 2)


def screen(rgb, light):            # light: (H,W,3) in 0..1
    return 1 - (1 - rgb) * (1 - np.clip(light, 0, 1))


LUMA = np.array([0.299, 0.587, 0.114], np.float32)


def smoothstep(a, b, x):           # works for a > b too (then it falls)
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def column_at(lum, y, ax, mw):
    """Bright smoke column in row y near x=ax: (centre, half-width, contrast) or None."""
    H, W = lum.shape
    x0, x1 = int(max(0, ax - 3 * mw)), int(min(W, ax + 3 * mw))
    r = ndi.gaussian_filter1d(lum[y, x0:x1], 2)
    bg = float(np.percentile(lum[y, int(max(0, ax - 6 * mw)):int(min(W, ax + 6 * mw))], 10))
    ip = int(np.argmax(r)); pk = float(r[ip])
    if pk - bg < 0.12:
        return None
    on = r > bg + 0.5 * (pk - bg)
    l = ip
    while l > 0 and on[l - 1]: l -= 1
    rr = ip
    while rr < len(r) - 1 and on[rr + 1]: rr += 1
    return x0 + (l + rr) / 2, (rr - l + 1) / 2, pk - bg


def clean_beside_neck(plate, ax, ay, mw, neck_hw):
    """Below the rim, beside the neck, the old figure's inpaint left a smear of light: it wraps around the neck
    and makes the smoke read as behind it. Refill that box row by row from the sky just outside it."""
    H, W, _ = plate.shape
    half = int(round(max(2.8 * neck_hw, 1.4 * mw)))
    y0, y1 = int(ay - 0.15 * mw), int(min(H, ay + 3.2 * mw))
    xl, xr = int(ax - half), int(ax + half)
    if xl < 6 or xr > W - 6:
        return plate
    out = plate.copy()
    t = np.linspace(0, 1, xr - xl)[None, :, None]
    for y in range(y0, y1):
        a = plate[y, xl - 6:xl].mean(0); b = plate[y, xr:xr + 6].mean(0)
        fill = a[None, None] * (1 - t) + b[None, None] * t
        k = smoothstep(ay - 0.15 * mw, ay + 0.5 * mw, y) * (1 - smoothstep(y1 - 0.4 * mw, y1, y))
        side = 1 - smoothstep(0.7, 1.0, np.abs(np.linspace(-1, 1, xr - xl)))[None, :, None]
        kk = k * side
        out[y:y + 1, xl:xr] = plate[y:y + 1, xl:xr] * (1 - kk) + fill * kk
    return out


def squeeze_tip(plate, ax, ay, mw, hw_target, band, feed, neck_hw, hold=0.0):
    """Narrow the bottom of the funnel so it enters the opening at (ax, ay) with half-width hw_target,
    and continue it `feed` px under the rim inside the neck (hidden by the glass: stock for the flow map).
    Only the column itself is warped (a per-row window just wider than the original column), so the sky and
    the other smoke around it never get a seam."""
    H, W, _ = plate.shape
    lum = plate @ LUMA
    yend = None
    for y in range(int(ay), int(ay - 4 * mw), -1):       # lowest row where the funnel is still bright
        c = column_at(lum, y, ax, mw)
        if c and c[2] > 0.25:
            yend = y; break
    if yend is None:
        print("squeeze: no smoke column above the mouth, left as is"); return plate
    rows = [column_at(lum, y, ax, mw) for y in range(int(yend - 25), int(yend - 4))]
    rows = [r for r in rows if r]
    c_bot = float(np.mean([r[0] for r in rows])); hw_bot = float(np.mean([r[1] for r in rows]))
    yb = int(ay - band)
    top = column_at(lum, yb, ax, mw)
    c_top = top[0] if top else ax
    f0 = hw_bot / hw_target
    if f0 <= 1.02:
        print(f"squeeze: column already {2 * hw_bot:.0f}px <= target {2 * hw_target:.0f}px, left as is"); return plate
    ye = int(ay + feed)
    yy = np.arange(yb, ye + 1, dtype=np.float32)
    ys = yb + (yy - yb) * (yend - yb) / (ye - yb)            # stretch the funnel down to the bottom of the feed
    k = smoothstep(yb, ay - hold, yy)
    f = 1 + (f0 - 1) * k                                     # squeeze grows toward the rim; a narrow stream for `hold` px
    d = c_top + (ax - c_top) * k                             # destination centre ends exactly on the mouth
    cs = c_top + (c_bot - c_top) * np.clip((ys - yb) / max(1, yend - yb), 0, 1)
    # original column half-width per row (the window must just cover it), smoothed; below the rim: the neck
    hw = np.full(len(yy), np.nan)
    for j, y in enumerate(range(yb, ye + 1)):
        if y <= ay:
            c = column_at(lum, y, ax, mw)
            if c: hw[j] = c[1]
    okr = ~np.isnan(hw)
    hw = np.interp(np.arange(len(yy)), np.where(okr)[0], hw[okr]) if okr.any() else np.full(len(yy), hw_bot)
    hw = ndi.gaussian_filter1d(hw, 4)
    above = np.maximum(1.8 * hw, 3 * hw_target)
    at_rim = float(np.interp(ay, yy, above))
    winr = np.where(yy <= ay, above, np.maximum(0.95 * neck_hw, at_rim * (1 - smoothstep(ay, ay + 0.8 * mw, yy))))
    half = float(winr.max()) + 4
    xa, xb = int(max(0, ax - half - abs(c_top - ax))), int(min(W, ax + half + abs(c_top - ax)))
    xx = np.arange(xa, xb, dtype=np.float32)
    mapx = (cs[:, None] + (xx[None, :] - d[:, None]) * f[:, None]).astype(np.float32)
    mapy = np.repeat(ys[:, None], len(xx), 1).astype(np.float32)
    src = (np.clip(plate, 0, 1) * 65535).astype(np.uint16)
    warped = cv2.remap(src, mapx, mapy, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT).astype(np.float32) / 65535
    dist = np.abs(xx[None, :] - d[:, None])
    w = 1 - smoothstep(0.4 * winr[:, None], winr[:, None], np.maximum(dist, 0))      # the column only, soft edge
    w = w * (1 - smoothstep(ye - 12, ye, yy))[:, None]                              # fade out at the bottom (inside the glass)
    out = plate.copy()
    region = out[yb:ye + 1, xa:xb]
    out[yb:ye + 1, xa:xb] = region * (1 - w[..., None]) + warped * w[..., None]
    print(f"squeeze: column {2 * hw_bot:.0f}px -> {2 * hw_target:.0f}px at the rim (x{f0:.2f}), funnel ended "
          f"{ay - yend:.0f}px above the rim, band {band:.0f}px, {feed:.0f}px of smoke under the rim")
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("preset", nargs="?", default="")
    ap.add_argument("--base"); ap.add_argument("--object"); ap.add_argument("--out")
    ap.add_argument("--anchor", help="where the object's mouth/top centre goes, full-res px X,Y")
    ap.add_argument("--height", type=float, help="object height on the wallpaper, full-res px (mouth to bottom)")
    ap.add_argument("--cut-y", type=int, help="drop object rows above this source row (cap); 0 = keep all")
    ap.add_argument("--erase", help="shapes covering the old figure (see top of file)")
    ap.add_argument("--erase-grow", type=int, help="px added around the erase shapes")
    ap.add_argument("--thr", type=float, help="cut-out brightness threshold 0..1")
    ap.add_argument("--edge", type=int, help="ignore this many px at the photo borders (scan lines, frames)")
    ap.add_argument("--tint", type=float, help="0..1: how much of the wallpaper's colour cast the object takes")
    ap.add_argument("--glow", type=float, help="brightness of the glow at the mouth, 0..1.5")
    ap.add_argument("--spill", type=float, help="light from the mouth on the object itself (default = --glow)")
    ap.add_argument("--mouth", type=int, help="2 = open neck (hole + glass lip, default), 1 = old flat glowing lid, 0 = none")
    ap.add_argument("--lip", type=float, help="opening width / neck width (glass thickness), default 0.74")
    ap.add_argument("--persp", type=float, help="opening height / width (how much we look down into it), default 0.24")
    ap.add_argument("--glass", type=float, help="grey of the front lip, 0..1, default 0.42")
    ap.add_argument("--back-lip", type=float, help="opacity of the back lip highlight, 0..1, default 0.55")
    ap.add_argument("--squeeze", type=float, help="smoke column width at the rim as a share of the opening (0 = off)")
    ap.add_argument("--squeeze-h", type=float, help="height of the band where the column narrows, in mouth widths (3.5)")
    ap.add_argument("--feed", type=float, help="px of smoke kept under the rim inside the glass (stock for the flow), 40")
    ap.add_argument("--hold", type=float, help="the stream stays this narrow up to N mouth widths above the rim (0.8)")
    ap.add_argument("--see-through", type=float, help="0..1: how much of the moving smoke shows through the neck glass (0.5)")
    ap.add_argument("--see-depth", type=float, help="how deep into the neck the smoke is seen, in mouth widths (1.9)")
    ap.add_argument("--inner-glow", type=float, help="light seen through the neck glass, 0..1 (static, on the object), 0.3")
    ap.add_argument("--display-w", type=int, help="screen width in points for _display.png (Mac 1800, iPhone 440)")
    ap.add_argument("--lift", type=int, help="move the whole picture up by this many px (more room under the object)")
    a = ap.parse_args()

    cfg = {"cut_y": 0, "erase": "", "erase_grow": 6, "thr": 0.07, "edge": 12, "tint": 0.6, "glow": 1.0, "mouth": 2, "lift": 0,
           "lip": 0.74, "persp": 0.24, "glass": 0.42, "back_lip": 0.55, "squeeze": 0.0, "squeeze_h": 3.5, "feed": 40,
           "inner_glow": 0.15, "display_w": 1800, "hold": 0.8, "see_through": 0.5, "see_depth": 1.9}
    if a.preset:
        allp = json.load(open(PRESETS))
        if a.preset not in allp or "swap" not in allp[a.preset]:
            sys.exit(f"no swap preset '{a.preset}' in {PRESETS}; have: {', '.join(k for k, v in allp.items() if 'swap' in v)}")
        cfg.update(allp[a.preset]["swap"])
    for k, v in vars(a).items():
        if k != "preset" and v is not None:
            cfg[k] = v
    for k in ("base", "object", "out", "anchor", "height"):
        if not cfg.get(k):
            sys.exit(f"missing --{k} (or a preset that sets it)")

    base = np.asarray(Image.open(cfg["base"]).convert("RGB")).astype(np.float32) / 255
    H, W, _ = base.shape
    ax, ay = [float(t) for t in str(cfg["anchor"]).split(",")]

    # colour cast of the wallpaper (mid-bright smoke), normalised to keep luminance
    lumb = base @ np.array([0.299, 0.587, 0.114], np.float32)
    sel = (lumb > 0.45) & (lumb < 0.9)
    tint = base[sel].mean(0) / max(1e-3, lumb[sel].mean()) if sel.any() else np.ones(3, np.float32)
    tint = tint / (tint @ np.array([0.299, 0.587, 0.114], np.float32))

    # ---- 1. erase the old figure ----
    plate = base.copy()
    if cfg["erase"]:
        m = shapes_mask(cfg["erase"], (W, H))
        m = ndi.binary_dilation(m, structure=disk(int(cfg["erase_grow"])))
        bgr = (plate[..., ::-1] * 255 + 0.5).astype(np.uint8)
        bgr = cv2.inpaint(bgr, m.astype(np.uint8) * 255, 15, cv2.INPAINT_TELEA)
        plate = bgr[..., ::-1].astype(np.float32) / 255

    # ---- 2. cut the object out of its black background ----
    src = np.asarray(Image.open(cfg["object"]).convert("RGB")).astype(np.float32) / 255
    L = src @ np.array([0.299, 0.587, 0.114], np.float32)
    e = int(cfg["edge"])
    L[:, :e] = 0; L[:, -e:] = 0; L[:e] = 0; L[-e:] = 0
    m = L > float(cfg["thr"])
    lab, n = ndi.label(m)
    if n == 0:
        sys.exit("object cut-out found nothing: lower --thr or check the photo has a dark background")
    sizes = ndi.sum(m, lab, range(1, n + 1))
    m = lab == (1 + int(np.argmax(sizes)))
    m = ndi.binary_closing(m, structure=disk(4))
    m = ndi.binary_fill_holes(m)
    cut = int(cfg["cut_y"] or 0)
    if cut:
        m[:cut] = False
    ys, xs = np.where(m)
    x0, y0, x1, y1 = xs.min(), ys.min(), xs.max() + 1, ys.max() + 1
    top_cols = np.where(m[y0 + 2])[0]
    mx_src, mw_src = (top_cols.min() + top_cols.max()) / 2, top_cols.max() - top_cols.min() + 1

    obj = src.copy()
    alpha = ndi.gaussian_filter(m.astype(np.float32), 0.7)
    style = int(cfg["mouth"])
    geo = None
    cy = float(y0)
    if style == 2:
        # open neck, 4x supersampled: the opening is a HOLE (alpha 0, the moving plate shows through), the front lip
        # is opaque glass that crosses the smoke, the back lip only a faint highlight (the smoke passes in front of it)
        rxo = mw_src / 2 * 0.98; ryo = max(3.0, rxo * float(cfg["persp"]))
        cy = y0 + 0.5
        rxi, ryi = rxo * float(cfg["lip"]), ryo * float(cfg["lip"])
        ss = 4
        wx0 = max(0, int(np.floor(mx_src - rxo - 3))); wx1 = min(src.shape[1], int(np.ceil(mx_src + rxo + 3)))
        wy0 = max(0, int(np.floor(cy - ryo - 3))); wy1 = min(src.shape[0], int(np.ceil(cy + ryo + 4)))
        gy = wy0 - 0.5 + (np.arange((wy1 - wy0) * ss) + 0.5) / ss
        gx = wx0 - 0.5 + (np.arange((wx1 - wx0) * ss) + 0.5) / ss
        Y, X = np.meshgrid(gy, gx, indexing="ij")
        ro = np.sqrt(((X - mx_src) / rxo) ** 2 + ((Y - cy) / ryo) ** 2)
        ri = np.sqrt(((X - mx_src) / rxi) ** 2 + ((Y - cy) / ryi) ** 2)
        front = Y >= cy
        hole = ri <= 1
        ring = (ro <= 1) & ~hole
        edge_in = front & (ri > 1) & (ri <= 1 + 1.3 / ryi)      # top edge of the front lip: catches the light
        edge_out = front & (ro <= 1) & (ro > 1 - 1.0 / ryo)      # bottom edge of the lip

        def pool(b):
            return b.astype(np.float32).reshape(wy1 - wy0, ss, wx1 - wx0, ss).mean((1, 3))
        hole_c, rb, rf, ei, eo = pool(hole), pool(ring & ~front), pool(ring & front), pool(edge_in), pool(edge_out)
        aw = alpha[wy0:wy1, wx0:wx1] * (1 - hole_c)
        aw = np.maximum(aw, rf)
        aw = aw + rb * float(cfg["back_lip"]) * (1 - aw)
        ow = obj[wy0:wy1, wx0:wx1]
        glass = float(cfg["glass"])
        ow = ow * (1 - rf[..., None]) + glass * rf[..., None]
        ow = ow * (1 - eo[..., None]) + 0.6 * eo[..., None]
        ow = ow * (1 - ei[..., None]) + 0.95 * ei[..., None]
        ow = ow * (1 - rb[..., None]) + 0.9 * rb[..., None]
        alpha[wy0:wy1, wx0:wx1] = aw; obj[wy0:wy1, wx0:wx1] = ow
        # the neck glass lets the moving smoke inside show through (the plate carries the column down there)
        see = float(cfg["see_through"])
        if see > 0:
            depth = float(cfg["see_depth"]) * mw_src
            yy_s, xx_s = np.mgrid[0:src.shape[0], 0:src.shape[1]].astype(np.float32)
            mx_ = 1 - smoothstep(0.65 * rxi, 0.9 * rxi, np.abs(xx_s - mx_src))
            my_ = smoothstep(cy + ryo, cy + ryo + 3, yy_s) * (1 - smoothstep(cy + 0.6 * depth, cy + depth, yy_s))
            alpha = alpha * (1 - see * mx_ * my_)
        y0 = int(max(0, np.floor(cy - ryo - 2)))
        geo = (rxo, ryo, rxi, ryi)
    elif style == 1:
        # glowing opening: a flat ellipse sitting on the new top edge
        rx = mw_src / 2 * 0.86; ry = max(3.0, rx * 0.2)
        cy = y0 + ry * 0.35
        yy, xx = np.mgrid[0:src.shape[0], 0:src.shape[1]].astype(np.float32)
        d = ((xx - mx_src) / rx) ** 2 + ((yy - cy) / ry) ** 2
        inner = np.clip((1.0 - d) / 0.25, 0, 1)                       # soft disc
        rim = np.clip(1 - np.abs(np.sqrt(d) - 1.0) / 0.12, 0, 1)      # thin glass lip
        lip_top = (yy < cy) & (d < 1.25)
        alpha = np.maximum(alpha, np.clip(inner + rim, 0, 1) * (lip_top | (yy >= cy)))
        obj = obj * (1 - rim[..., None] * 0.6) + rim[..., None] * 0.55 * 0.6
        obj = obj * (1 - inner[..., None]) + inner[..., None] * 0.94
        y0 = int(max(0, np.floor(cy - ry - 2)))
    # crop to the object
    obj = obj[y0:y1, x0:x1]; alpha = alpha[y0:y1, x0:x1]
    mouth_x = mx_src - x0
    mouth_y = (cy - y0) if style else 0.0
    # tint toward the wallpaper colour
    lo = obj @ np.array([0.299, 0.587, 0.114], np.float32)
    k = float(cfg["tint"])
    obj = obj * (1 - k) + (lo[..., None] * tint[None, None]) * k

    s = float(cfg["height"]) / (y1 - y0)
    ow, oh = max(1, round(obj.shape[1] * s)), max(1, round(obj.shape[0] * s))
    o_img = Image.fromarray((np.clip(obj, 0, 1) * 255 + 0.5).astype(np.uint8)).resize((ow, oh), Image.LANCZOS)
    a_img = Image.fromarray((np.clip(alpha, 0, 1) * 255 + 0.5).astype(np.uint8)).resize((ow, oh), Image.LANCZOS)
    o = np.asarray(o_img).astype(np.float32) / 255
    al = np.asarray(a_img).astype(np.float32) / 255
    px = int(round(ax - mouth_x * s)); py = int(round(ay - mouth_y * s))
    if px < 0 or py < 0 or px + ow > W or py + oh > H:
        sys.exit(f"object {ow}x{oh} at {px},{py} does not fit the {W}x{H} wallpaper: lower --height or move --anchor")

    # full-size RGBA overlay
    over = np.zeros((H, W, 4), np.float32)
    over[py:py + oh, px:px + ow, :3] = o
    over[py:py + oh, px:px + ow, 3] = al

    # ---- 3. light from the mouth: halo on the plate, spill on the object ----
    g = float(cfg["glow"])
    mw = mw_src * s
    hw_target = 0.0
    if style == 2:
        rxo_c, ryo_c, rxi_c, ryi_c = [v * s for v in geo]
        if float(cfg["squeeze"]) > 0:
            hw_target = float(cfg["squeeze"]) * rxi_c
            plate = clean_beside_neck(plate, ax, ay, mw, rxo_c)
            plate = squeeze_tip(plate, ax, ay, mw, hw_target, float(cfg["squeeze_h"]) * mw, float(cfg["feed"]), rxo_c,
                                hold=float(cfg["hold"]) * mw)
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        # glow INSIDE the opening only, a narrow plume above it, a small halo above the rim; nothing below the rim
        # outside the neck (light wrapping around the neck makes the smoke read as behind it)
        inside = np.clip((1 - (((xx - ax) / rxi_c) ** 2 + ((yy - ay) / ryi_c) ** 2)) / 0.35, 0, 1)
        core = np.exp(-0.5 * (((xx - ax) / (rxi_c * 0.38)) ** 2 + ((yy - ay) / (ryi_c * 0.7)) ** 2)) * inside
        up = np.clip((ay - yy) / mw, 0, None)
        sx = (hw_target or rxi_c * 0.5) * 0.6 + up * mw * 0.12
        plume = np.exp(-0.5 * ((xx - ax) / sx) ** 2) * np.exp(-up / 1.6) * smoothstep(ay + ryi_c, ay - ryi_c, yy)
        light = (0.3 * core + 0.22 * plume) * g
    elif style == 0:
        # a solid object (no opening): the funnel narrows onto its top point and the object hides the rest
        if float(cfg["squeeze"]) > 0:
            hw_target = max(2.0, float(cfg["squeeze"]) * mw / 2)
            plate = clean_beside_neck(plate, ax, ay, max(mw, 24.0), max(mw / 2, 12.0))
            plate = squeeze_tip(plate, ax, ay, max(mw, 24.0), hw_target, float(cfg["squeeze_h"]) * max(mw, 24.0),
                                float(cfg["feed"]), max(mw / 2, 6.0), hold=float(cfg["hold"]) * max(mw, 24.0))
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        m0 = max(mw, 24.0)
        core = np.exp(-0.5 * (((xx - ax) / (m0 * 0.28)) ** 2 + ((yy - ay) / (m0 * 0.28)) ** 2))
        up = np.clip((ay - yy) / m0, 0, None)
        sx = (hw_target or m0 * 0.25) * 0.7 + up * m0 * 0.12
        plume = np.exp(-0.5 * ((xx - ax) / sx) ** 2) * np.exp(-up / 1.6) * smoothstep(ay + 2, ay - 6, yy)
        light = (0.35 * core + 0.22 * plume) * g
    else:
        core = gauss2d(H, W, ax, ay, mw * 0.35, mw * 0.18)
        halo = gauss2d(H, W, ax, ay - mw * 0.2, mw * 0.9, mw * 0.7)
        plume = gauss2d(H, W, ax, ay - mw * 1.2, mw * 0.32, mw * 1.3) * (np.mgrid[0:H, 0:W][0] < ay)
        light = (0.85 * core + 0.30 * halo + 0.35 * plume) * g
    plate = screen(plate, light[..., None] * tint[None, None])
    sp = float(cfg["spill"]) if cfg.get("spill") is not None else g
    spill = gauss2d(H, W, ax, ay, mw * 0.8, mw * 1.1) * 0.3 * sp
    over[..., :3] = screen(over[..., :3], (spill[..., None] * tint[None, None]) * (over[..., 3:4] > 0))
    ig = float(cfg["inner_glow"])
    if style == 2 and ig > 0:
        # smoke inside the neck, seen through the glass (static: the object never moves)
        depth = np.clip((yy - ay) / mw, 0, None)
        col = (np.exp(-0.5 * ((xx - ax) / (rxi_c * 0.6)) ** 2) * np.exp(-depth / 1.0)
               * smoothstep(ay, ay + ryo_c * 1.5, yy) * (depth < 2.8))
        over[..., :3] = screen(over[..., :3], (col * ig)[..., None] * tint[None, None] * (over[..., 3:4] > 0))

    # ---- lift: shift everything up, mirror the bottom rows to fill ----
    lift = int(cfg["lift"] or 0)
    if lift:
        if py - lift < 0:
            sys.exit(f"--lift {lift} pushes the object off the top")
        plate = np.concatenate([plate[lift:], plate[H - lift - 1:H - 2 * lift - 1:-1]], 0)
        over = np.concatenate([over[lift:], np.zeros((lift, W, 4), np.float32)], 0)
        ay -= lift; py -= lift

    # ---- write ----
    out = cfg["out"]
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    Image.fromarray((np.clip(plate, 0, 1) * 255 + 0.5).astype(np.uint8)).save(out + "_plate.png")
    Image.fromarray((np.clip(over, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(out + "_object.png")
    comp = plate * (1 - over[..., 3:4]) + over[..., :3] * over[..., 3:4]
    ci = Image.fromarray((np.clip(comp, 0, 1) * 255 + 0.5).astype(np.uint8))
    ci.resize((1400, round(1400 * H / W)), Image.LANCZOS).save(out + "_preview.png")
    cx0 = int(max(0, ax - 380)); cy0 = int(max(0, ay - 330))
    ci.crop((cx0, cy0, min(W, cx0 + 760), min(H, cy0 + 760))).save(out + "_crop.png")
    # the mouth at the size it is seen on screen (display points): judge the look here
    k = int(cfg["display_w"]) / W
    disp = ci.resize((int(cfg["display_w"]), round(H * k)), Image.LANCZOS)
    dx, dy, dm = ax * k, ay * k, max(mw, float(cfg["height"]) / 6) * k   # solid objects have a tiny top
    disp.crop((int(dx - 3.5 * dm), int(dy - 6 * dm), int(dx + 3.5 * dm), int(dy + 3 * dm))).save(out + "_display.png")
    print(f"object {ow}x{oh} at {px},{py} (mouth {ax:.0f},{ay:.0f} = animate --tip, mouth width {mw:.0f}px, "
          f"{H - py - oh}px free below), tint {np.round(tint, 3).tolist()}")
    print("wrote", out + "_plate.png", out + "_object.png", out + "_preview.png", out + "_crop.png", out + "_display.png")


if __name__ == "__main__":
    main()
