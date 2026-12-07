#!/usr/bin/env python
"""animate — seamless live-wallpaper loop from a still (flow along the smoke streaks + twinkling stars).

Usage:
  animate.py --preset vortex --out out/vortex.mp4 --still out/vortex.png     # wallpapers.json
  animate.py --preset vortex --draft --out out/vortex_draft.mp4                             # half size, 8 s, quick look
  animate.py base.png --out out/live.mp4 [--seconds 8] [--fps 30] [--scale 1.0] [--disp 26]
             [--figure 1580,1560,240,215] [--stars 1100] [--still out/live_first.png] [--debug]
base.png should have NO stars baked in (stars are added here so they can twinkle).
--overlay: RGBA picture laid over every frame unchanged (an object that must not move, e.g. from swap_figure.py).
--pour: +1 the smoke pours down into the funnel tip, -1 it streams up out of it.
Frame 0 is also written as a PNG (--still) so the static wallpaper matches the video exactly.
"""
import argparse, math, os, subprocess, sys, time
import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image

dev = "cuda" if torch.cuda.is_available() else "cpu"

def gauss_kernel(sigma):
    r = max(1, int(3 * sigma))
    x = torch.arange(-r, r + 1, device=dev, dtype=torch.float32)
    k = torch.exp(-x * x / (2 * sigma * sigma)); return k / k.sum()

def blur(t, sigma):            # t: (C,H,W)
    if sigma <= 0: return t
    k = gauss_kernel(sigma); c = t.shape[0]; r = (k.numel() - 1) // 2
    t = t[None]
    t = F.conv2d(F.pad(t, (r, r, 0, 0), mode="replicate"), k.view(1, 1, 1, -1).repeat(c, 1, 1, 1), groups=c)
    t = F.conv2d(F.pad(t, (0, 0, r, r), mode="replicate"), k.view(1, 1, -1, 1).repeat(c, 1, 1, 1), groups=c)
    return t[0]

def smoothstep(a, b, x):
    t = ((x - a) / (b - a)).clamp(0, 1); return t * t * (3 - 2 * t)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("base", nargs="?", default=""); ap.add_argument("--out", required=True)
    ap.add_argument("--preset", default="", help="name in wallpapers.json next to this script; explicit flags win")
    ap.add_argument("--draft", action="store_true", help="quick look: half size, 15 fps, 8 s, crf 24")
    ap.add_argument("--overlay", default="", help="RGBA full-size picture composited over every frame (does not move)")
    ap.add_argument("--pour", type=float, default=1, help="+1 smoke flows into the tip, -1 out of it")
    ap.add_argument("--drift", default="", help="dx,dy: generic pictures (no funnel): the streaks flow this way everywhere, e.g. 1,0 or 0,-1")
    ap.add_argument("--tip-taper", type=float, default=90, help="spin fades out over this many px above the tip")
    ap.add_argument("--seconds", type=float, default=8); ap.add_argument("--fps", type=int, default=30)
    ap.add_argument("--scale", type=float, default=1.0); ap.add_argument("--disp", type=float, default=26)
    ap.add_argument("--figure", default="1570,1580,290,240", help="cx,cy,rx,ry in full-res px: frozen area")
    ap.add_argument("--cycles", type=int, default=2, help="flow cycles per loop (outer smoke only when --spin is on)")
    ap.add_argument("--spin", type=int, default=1, help="full turns of the funnel per loop (0 = no spin)")
    ap.add_argument("--axis-top", type=float, default=1500, help="funnel axis x at the top edge, full-res px")
    ap.add_argument("--spin-thr", type=float, default=0.55, help="smoke-mask level that bounds the spinning funnel")
    ap.add_argument("--rcap", type=float, default=0, help="max spin radius, full-res px (0 = no cap)")
    ap.add_argument("--spin-disp", type=float, default=42, help="texture travel per flow phase inside the funnel, full-res px")
    ap.add_argument("--spin-cycles", type=int, default=4, help="texture flow phases per loop inside the funnel")
    ap.add_argument("--spin-contrast", type=float, default=1.12, help="texture contrast boost after the two-phase blend")
    ap.add_argument("--tex-sigma", type=float, default=40, help="blur radius splitting static shape from moving texture, full-res px")
    ap.add_argument("--ring", default="1705,1365,30", help="tumbling ring x,y,outer radius in full-res px ('' = none)")
    ap.add_argument("--tip", default="1585,1420", help="funnel tip in full-res px")
    ap.add_argument("--stars", type=int, default=1100); ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--still", default=""); ap.add_argument("--debug", action="store_true")
    ap.add_argument("--crf", type=int, default=20)
    ap.add_argument("--keyint", type=int, default=-1, help="frames between keyframes: -1 = 2 s, 0 = one per loop (static objects never shimmer)")
    a = ap.parse_args()
    if a.preset:
        import json
        allp = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "wallpapers.json")))
        if a.preset not in allp or "animate" not in allp[a.preset]:
            sys.exit(f"no animate preset '{a.preset}'; have: {', '.join(allp)}")
        given = {t.split("=")[0].lstrip("-").replace("-", "_") for t in sys.argv[1:] if t.startswith("--")}
        for k, v in allp[a.preset]["animate"].items():
            if k == "base" and not a.base: a.base = v
            elif k != "base" and k not in given: setattr(a, k, v)
    if a.draft:
        a.scale, a.fps, a.seconds, a.crf = 0.5, 15, 8, 24
    if not a.base:
        sys.exit("give a base picture or --preset")

    img = Image.open(a.base).convert("RGB")
    W0, H0 = img.size
    if a.scale != 1.0:
        img = img.resize((round(W0 * a.scale) // 2 * 2, round(H0 * a.scale) // 2 * 2), Image.LANCZOS)
    W, H = img.size; s = W / W0
    base = torch.from_numpy(np.asarray(img).astype(np.float32) / 255.0).permute(2, 0, 1).contiguous().to(dev)
    lum = (0.299 * base[0] + 0.587 * base[1] + 0.114 * base[2])[None]

    # ---- flow field along the streaks (structure tensor), oriented toward the funnel tip ----
    q = 4                                                     # work at 1/4 res for smoothness + speed
    small = F.interpolate(lum[None], size=(H // q, W // q), mode="area")[0]
    sm = blur(small, 1.5)
    kx = torch.tensor([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], device=dev, dtype=torch.float32).view(1, 1, 3, 3) / 8
    gx = F.conv2d(F.pad(sm[None], (1, 1, 1, 1), mode="replicate"), kx)[0]
    gy = F.conv2d(F.pad(sm[None], (1, 1, 1, 1), mode="replicate"), kx.transpose(2, 3))[0]
    J = blur(torch.cat([gx * gx, gx * gy, gy * gy]), 6 * s * 2)
    jxx, jxy, jyy = J[0], J[1], J[2]
    theta = 0.5 * torch.atan2(2 * jxy, jxx - jyy) + math.pi / 2   # streak direction
    coh = torch.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-6)
    fx, fy = torch.cos(theta), torch.sin(theta)
    hs, ws = small.shape[1], small.shape[2]
    yy, xx = torch.meshgrid(torch.arange(hs, device=dev, dtype=torch.float32), torch.arange(ws, device=dev, dtype=torch.float32), indexing="ij")
    tipx, tipy = [float(v) * s / q for v in a.tip.split(",")]
    # reference sense: swirl around the axis at the top (counter-clockwise), pouring down near the tip
    dx, dy = tipx - xx, tipy - yy
    dist = torch.sqrt(dx * dx + dy * dy) + 1e-3
    down_w = smoothstep(0.15 * hs, 0.75 * hs, yy)             # lower = more "pour toward tip"
    # top: the swirl drifts to the right; lower down: everything pours toward the tip
    rx = (1 - down_w) * 1.0 + down_w * a.pour * dx / dist
    ry = down_w * a.pour * dy / dist
    if a.drift:                                               # generic picture: one drift direction everywhere
        ddx, ddy = [float(v) for v in a.drift.split(",")]
        rx = torch.full_like(xx, ddx); ry = torch.full_like(xx, ddy)
    rn = torch.sqrt(rx * rx + ry * ry) + 1e-6
    rx, ry = rx / rn, ry / rn
    c = coh.clamp(0, 1) ** 0.5
    dot = fx * rx + fy * ry                          # projection is the same for f and -f: no flip lines
    vx = c * fx * dot + 0.3 * rx
    vy = c * fy * dot + 0.3 * ry
    smoke = smoothstep(0.06, 0.30, blur(small, 3)[0])
    flow = blur(torch.stack([vx * smoke, vy * smoke]), 4)
    # freeze the figure (ellipse); with --overlay the object sits on top instead and nothing is frozen
    if a.figure:
        cx, cy, frx, fry = [float(v) * s / q for v in a.figure.split(",")]
        e = ((xx - cx) / frx) ** 2 + ((yy - cy) / fry) ** 2
        freeze = 1 - smoothstep(0.7, 1.1, e)
    else:
        freeze = torch.zeros_like(xx)
    flow = flow * (1 - freeze)
    flow = F.interpolate(flow[None], size=(H, W), mode="bilinear", align_corners=False)[0]
    smoke_full = F.interpolate(smoke[None, None], size=(H, W), mode="bilinear", align_corners=False)[0, 0]
    freeze_full = F.interpolate(freeze[None, None], size=(H, W), mode="bilinear", align_corners=False)[0, 0]

    # ---- spin: every row of the funnel turns like a slice of a cylinder around the funnel axis ----
    spin_w = torch.zeros((H, W), device=dev)
    cx_t = torch.zeros((H, 1), device=dev); R_t = torch.zeros((H, 1), device=dev)
    sin_th = torch.zeros((H, W), device=dev); cos_th = torch.ones((H, W), device=dev)
    if a.spin:
        smk = smoke_full.cpu().numpy()
        tx, ty = [float(v) * s for v in a.tip.split(",")]
        topx = a.axis_top * s
        lo = np.full(H, np.nan); hi = np.full(H, np.nan)
        for y in range(int(ty)):
            axp = int(round(topx + (tx - topx) * (y / ty)))
            row = smk[y] > a.spin_thr
            if not (0 <= axp < W) or not row[axp]: continue
            left = np.where(~row[:axp])[0]; right = np.where(~row[axp:])[0]
            lo[y] = (left[-1] + 1) if len(left) else 0
            hi[y] = (axp + right[0] - 1) if len(right) else W - 1
        ok = ~np.isnan(lo)
        yy_idx = np.arange(H)
        axis = topx + (tx - topx) * np.clip(yy_idx / ty, 0, 1)
        def smooth1d(v, sig):
            r = int(3 * sig); k = np.exp(-np.arange(-r, r + 1) ** 2 / (2 * sig * sig)); k /= k.sum()
            return np.convolve(np.pad(v, r, mode="edge"), k, mode="valid")
        hi_f = np.where(ok, hi, np.nan); lo_f = np.where(ok, lo, np.nan)
        idx = np.arange(H)
        hi_f = np.interp(idx, idx[ok], hi_f[ok]) if ok.any() else axis
        lo_f = np.interp(idx, idx[ok], lo_f[ok]) if ok.any() else axis
        Rraw = smooth1d((hi_f - lo_f) / 2, 10 * s)
        yw = int(np.argmax(Rraw[: max(1, int(ty * 0.45))]))      # widest row of the top disk
        Rm = Rraw.copy()
        for y in range(yw + 1, H):                                  # below it the funnel only narrows
            Rm[y] = min(Rm[y], Rm[y - 1])
        right = smooth1d(hi_f, 25 * s)
        cxr = np.where(idx > yw, right - Rm, (hi_f + lo_f) / 2)
        cxr = smooth1d(cxr, 40 * s); Rr = smooth1d(Rm, 40 * s)
        Rr = np.where(idx < ty, Rr, 0.0)
        tt = max(1.0, a.tip_taper * s)
        taper = 1 - np.clip((yy_idx - (ty - tt)) / tt, 0, 1)                # spin fades out above the tip
        Rr = Rr * taper * 0.97
        if a.rcap > 0: Rr = np.minimum(Rr, a.rcap * s)
        cx_t = torch.from_numpy(cxr.astype(np.float32)).to(dev)[:, None]
        R_t = torch.from_numpy(Rr.astype(np.float32)).to(dev)[:, None]
        xpix = torch.arange(W, device=dev, dtype=torch.float32)[None, :].expand(H, W)
        u = (xpix - cx_t) / R_t.clamp(min=1.0)
        valid = (R_t > 3).float().expand(H, W)
        th = torch.asin(u.clamp(-1, 1))
        sin_th, cos_th = torch.sin(th), torch.cos(th)
        spin_w = (1 - smoothstep(0.86, 1.0, u.abs())) * valid * (1 - freeze_full)
        sig = max(2.0, a.tex_sigma * s)
        low_rgb = blur(base, sig)
        low_l = blur(lum, sig)[0]
        ratio = ((lum[0] + 0.08) / (low_l + 0.08)).clamp(0.4, 2.2)
        resid = base - low_rgb * ratio[None]
        # swirl velocity: around the axis (fast in the middle, still at the edges) + a pour toward the tip
        yrow = torch.arange(H, device=dev, dtype=torch.float32)[:, None].expand(H, W)
        vx = torch.sqrt((1 - u * u).clamp(min=0)) * valid
        vy = a.pour * 0.28 * smoothstep(0.35 * ty, ty, yrow) * valid
        Dsp = a.spin_disp * s
        sfx = vx * Dsp * 2 / W; sfy = vy * Dsp * 2 / H
        print(f"spin rows: {int(ok.sum())}, R max {Rr.max():.0f}px, R at mid-height {Rr[int(ty * 0.5)]:.0f}px", flush=True)

    # per-pixel phase offset (low-frequency noise) hides the flow-map "pulse"
    g = torch.Generator(device="cpu").manual_seed(a.seed)
    nz = torch.rand((1, 1, max(4, H // 180), max(4, W // 180)), generator=g).to(dev)
    noise = F.interpolate(nz, size=(H, W), mode="bicubic", align_corners=False)[0, 0].clamp(0, 1)

    # ---- overlay (object that stays still) ----
    ov_rgb = ov_a = None
    if a.overlay:
        ov = Image.open(a.overlay).convert("RGBA")
        if ov.size != (W0, H0):
            sys.exit(f"--overlay is {ov.size[0]}x{ov.size[1]}, base is {W0}x{H0}: make them the same size")
        if (W, H) != (W0, H0):
            ov = ov.resize((W, H), Image.LANCZOS)
        ovt = torch.from_numpy(np.asarray(ov).astype(np.float32) / 255.0).permute(2, 0, 1).contiguous().to(dev)
        ov_rgb, ov_a = ovt[:3], ovt[3:4]

    # ---- stars: positions from a seeded RNG, kept out of the bright smoke and off the object ----
    rng = np.random.default_rng(a.seed)
    lum_np = blur(lum, 12 * s)[0].cpu().numpy()
    if ov_a is not None:
        lum_np = np.maximum(lum_np, (blur(ov_a, 6 * s)[0].cpu().numpy() > 0.01) * 1.0)
    A = torch.zeros((H, W), device=dev)
    C = [torch.zeros((H, W), device=dev) for _ in range(3)]
    S = [torch.zeros((H, W), device=dev) for _ in range(3)]
    ky, kx2 = np.mgrid[-4:5, -4:5]
    placed = tries = 0
    while placed < a.stars and tries < a.stars * 30:
        tries += 1
        x = int(rng.integers(5, W - 5)); y = int(rng.integers(5, H - 5))
        if lum_np[y, x] > 0.10: continue
        b = float(rng.power(0.35)) * 0.95 + 0.05
        r = (0.55 + 1.3 * b * float(rng.random())) * max(0.6, s)
        if rng.random() < 0.03: r *= 1.8; b = min(1.0, b + 0.4)
        k = torch.from_numpy((np.exp(-(kx2 ** 2 + ky ** 2) / (2 * r * r)) * b).astype(np.float32)).to(dev)
        ph = float(rng.random()) * 2 * math.pi; grp = int(rng.integers(0, 3))
        A[y - 4:y + 5, x - 4:x + 5] += k
        C[grp][y - 4:y + 5, x - 4:x + 5] += k * math.cos(ph)
        S[grp][y - 4:y + 5, x - 4:x + 5] += k * math.sin(ph)
        placed += 1

    ys = (torch.arange(H, device=dev, dtype=torch.float32) + 0.5) / H * 2 - 1
    xs = (torch.arange(W, device=dev, dtype=torch.float32) + 0.5) / W * 2 - 1
    gy0, gx0 = torch.meshgrid(ys, xs, indexing="ij")
    D = a.disp * s
    outside = 1 - spin_w
    fxn = flow[0] * outside * D * 2 / W; fyn = flow[1] * outside * D * 2 / H

    ring_turns = max(1, round(a.seconds / 2.5))           # ~2.5 s per tumble, like the reference
    breaths = max(1, round(a.seconds / 10))
    star_k = sorted({max(1, round(a.seconds / 10)), max(2, round(a.seconds / 6)), max(3, round(a.seconds / 3.5))})
    while len(star_k) < 3: star_k.append(star_k[-1] + 1)
    ring = None
    if a.ring:
        rxp, ryp, rrad = [float(v) * s for v in a.ring.split(",")]
        ring = (rxp, ryp, max(6.0, rrad))

    def draw_ring(img, t):
        """Tumbling cream torus (ray-marched), an optional ornament."""
        cxp, cyp, R = ring
        cxp += 0.10 * R * math.cos(2 * math.pi * breaths * t); cyp += 0.22 * R * math.sin(2 * math.pi * breaths * t)
        half = int(R * 1.9) + 4
        n2 = half * 2 * 2                                  # 2x supersampling
        v = torch.linspace(-1, 1, n2, device=dev) * (half / R) * 1.0
        Y, X = torch.meshgrid(v, v, indexing="ij")
        a1 = 2 * math.pi * ring_turns * t + 0.6; a2 = 2 * math.pi * max(1, ring_turns // 4) * t + 0.3
        def rot(ax, ang):
            c_, s_ = math.cos(ang), math.sin(ang)
            if ax == "x": return torch.tensor([[1, 0, 0], [0, c_, -s_], [0, s_, c_]], device=dev)
            return torch.tensor([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]], device=dev)
        M = rot("x", a1) @ rot("y", a2)                    # world -> local
        Rm, rt = 1.0, 0.36
        P = torch.stack([X, Y, torch.full_like(X, 3.0)], -1)
        Dv = torch.tensor([0.0, 0.0, -1.0], device=dev)
        Pl = P @ M.T; Dl = Dv @ M.T
        dist = torch.zeros_like(X); hit = torch.zeros_like(X, dtype=torch.bool)
        for _ in range(64):
            q = Pl + dist[..., None] * Dl
            dq = torch.sqrt(torch.sqrt(q[..., 0] ** 2 + q[..., 2] ** 2 + 1e-9).sub(Rm) ** 2 + q[..., 1] ** 2) - rt
            hit = hit | (dq < 1e-3)
            dist = torch.where(hit, dist, dist + dq.clamp(min=0) * 0.9)
        q = Pl + dist[..., None] * Dl
        ring_c = q.clone(); ring_c[..., 1] = 0
        ring_c = ring_c / (torch.sqrt(ring_c[..., 0] ** 2 + ring_c[..., 2] ** 2 + 1e-9)[..., None]) * Rm
        nl = q - ring_c; nl = nl / (nl.norm(dim=-1, keepdim=True) + 1e-9)
        nw = nl @ M                                        # back to world
        L = torch.tensor([-0.45, -0.65, 0.6], device=dev); L = L / L.norm()
        lam = (nw @ L).clamp(0, 1)
        rim = (1 - nw[..., 2].abs()).clamp(0, 1) ** 2
        shade = (0.32 + 0.68 * lam + 0.25 * rim).clamp(0, 1.15)
        col = torch.tensor([0.97, 0.94, 0.86], device=dev)
        rgb = (shade[..., None] * col).clamp(0, 1).permute(2, 0, 1)
        alpha = hit.float()[None]
        rgb = F.avg_pool2d(rgb[None] * alpha[None], 2)[0]; alpha = F.avg_pool2d(alpha[None], 2)[0]
        glow = blur(alpha, max(1.0, R * 0.25)) * 0.35
        x0 = int(round(cxp)) - half; y0 = int(round(cyp)) - half; sz = half * 2
        if x0 < 0 or y0 < 0 or x0 + sz > img.shape[2] or y0 + sz > img.shape[1]: return img
        patch = img[:, y0:y0 + sz, x0:x0 + sz]
        patch = 1 - (1 - patch) * (1 - glow * col[:, None, None])
        patch = patch * (1 - alpha) + rgb
        img = img.clone(); img[:, y0:y0 + sz, x0:x0 + sz] = patch.clamp(0, 1)
        return img

    def frame(t):                       # t in [0,1)
        tf = (t * a.cycles) % 1.0
        ph0 = torch.remainder(tf + noise, 1.0); ph1 = torch.remainder(tf + noise + 0.5, 1.0)
        out = 0
        for ph in (ph0, ph1):
            d = (ph - 0.5) * 2
            grid = torch.stack([gx0 - fxn * d, gy0 - fyn * d], dim=-1)[None]
            smp = F.grid_sample(base[None], grid, mode="bilinear", padding_mode="border", align_corners=False)[0]
            w = 1 - torch.abs(2 * ph - 1)
            out = out + smp * w
        if a.spin:
            ts = (t * a.spin_cycles) % 1.0
            q0 = torch.remainder(ts + noise, 1.0); q1 = torch.remainder(ts + noise + 0.5, 1.0)
            rat = 0
            for q in (q0, q1):
                d = (q - 0.5) * 2
                grid = torch.stack([gx0 - sfx * d, gy0 - sfy * d], dim=-1)[None]
                r_ = F.grid_sample(ratio[None, None], grid, mode="bilinear", padding_mode="border", align_corners=False)[0]
                rat = rat + r_ * (1 - torch.abs(2 * q - 1))
            rat = 1 + (rat - 1) * a.spin_contrast              # give back contrast lost in the blend
            rot = (low_rgb * rat + resid).clamp(0, 1)          # shape and shading stay, the streaks travel
            out = rot * spin_w + out * (1 - spin_w)
        breathe = 1 + 0.028 * math.sin(2 * math.pi * breaths * t) * smoke_full * (1 - freeze_full)
        out = (out * breathe).clamp(0, 1)
        stars = 0.78 * A
        for kk in range(3):
            fk = star_k[kk]
            stars = stars + 0.22 * (math.sin(2 * math.pi * fk * t) * C[kk] + math.cos(2 * math.pi * fk * t) * S[kk])
        stars = stars.clamp(0, 1)
        out = 1 - (1 - out) * (1 - stars[None])
        if ring is not None:
            out = draw_ring(out, t)
        if ov_a is not None:
            out = out * (1 - ov_a) + ov_rgb * ov_a
        return out

    n = int(round(a.seconds * a.fps))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    if a.still:
        f0 = (frame(0.0).permute(1, 2, 0).cpu().numpy() * 255 + 0.5).astype(np.uint8)
        Image.fromarray(f0).save(a.still)
    if a.debug:
        dbg = torch.stack([smoke_full, freeze_full, spin_w]).clamp(0, 1)
        Image.fromarray((dbg.permute(1, 2, 0).cpu().numpy() * 255).astype(np.uint8)).save(a.out.replace(".mp4", "_debug.png"))
    n_total = int(round(a.seconds * a.fps))
    gop = a.fps * 2 if a.keyint < 0 else (a.keyint or n_total)
    # tag colours explicitly: untagged video is shown by macOS with a different gamma than the still wallpaper
    enc = ["-vf", "scale=out_color_matrix=bt709:out_range=tv",
           "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "iec61966-2-1", "-color_range", "tv",
           "-c:v", "libx265", "-preset", "medium", "-crf", str(a.crf), "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1",
           "-x265-params", "log-level=error:keyint=%d:min-keyint=%d:scenecut=0:aq-mode=3:no-sao=1:psy-rd=2.0:deblock=-1,-1:colorprim=bt709:transfer=iec61966-2-1:colormatrix=bt709:range=limited" % (gop, min(gop, a.fps * 2) if a.keyint < 0 else gop)]
    cmd = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-color_trc", "iec61966-2-1", "-color_primaries", "bt709",
           "-s", f"{W}x{H}", "-r", str(a.fps), "-i", "-",
           *enc, "-movflags", "+faststart", "-an", a.out]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    t0 = time.time()
    for i in range(n):
        f = (frame(i / n).permute(1, 2, 0).cpu().numpy() * 255 + 0.5).astype(np.uint8)
        p.stdin.write(f.tobytes())
    p.stdin.close(); p.wait()
    print(f"{a.out}: {n} frames {W}x{H} in {time.time()-t0:.1f}s, {os.path.getsize(a.out)/1e6:.1f} MB")

if __name__ == "__main__":
    main()
