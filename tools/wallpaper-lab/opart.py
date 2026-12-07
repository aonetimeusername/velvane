"""Op-art line figures (white lines on black) rendered at their exact display size, like sphere.py: no resampling
later, so no moire. A set for the flickering tile on the Mac desk.

usage: opart.py OUT_DIR SIZE_PX [name ...]        names: sphere meridians torus spiral bulge hyper rings  (default: all)
"""
import os, sys
import numpy as np
from PIL import Image

out_dir, N = sys.argv[1], int(sys.argv[2])
names = sys.argv[3:] or ["sphere", "meridians", "torus", "spiral", "bulge", "hyper", "rings"]
SS = 8
LW = max(0.9, N / 360)            # line width in output px (same as sphere.py)


def grid():
    n = N * SS
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    return ((xx + 0.5) / SS - N / 2), ((yy + 0.5) / SS - N / 2)      # px from the centre


def lines_of(phase, period_px):
    """1 where a family of lines runs: phase in px along the normal, period in px."""
    d = np.abs(phase - np.round(phase / period_px) * period_px)
    return (d < LW / 2).astype(np.float32)


def save(name, img):
    img = img.reshape(N, SS, N, SS).mean((1, 3))
    g = Image.fromarray((np.clip(img * 0.95, 0, 1) * 255 + 0.5).astype(np.uint8))
    p = os.path.join(out_dir, f"opart_{name}.jpg")
    Image.merge("RGB", (g, g, g)).save(p, quality=96, subsampling=0)
    print(p)


def sphere(rot):
    X, Y = grid(); R = N * 0.47
    x, y = X / R, Y / R
    if rot: x, y = y, x
    r2 = x * x + y * y; z = np.sqrt(np.clip(1 - r2, 0, 1))
    psi = np.arctan2(y, z); step = np.pi / 64
    d = np.abs(psi - np.round(psi / step) * step)
    dpx = d * np.sqrt(np.clip(1 - x * x, 1e-6, 1)) * np.abs(np.cos(psi)) * R + 1e-6
    edge = np.clip((1 - np.sqrt(r2)) * R / 0.8, 0, 1)
    return (dpx < LW / 2) * (0.62 + 0.38 * z) * edge * (r2 < 1)


def torus():
    # rings of a torus seen from above at an angle: ellipses whose spacing follows the tube's curvature
    X, Y = grid(); R = N * 0.30; r = N * 0.15; tilt = 0.55
    out = np.zeros_like(X)
    for k in range(48):
        v = 2 * np.pi * k / 48                       # around the tube
        rad = R + r * np.cos(v); hz = r * np.sin(v)
        e = np.sqrt((X / rad) ** 2 + ((Y + hz * np.sqrt(1 - tilt ** 2)) / (rad * tilt)) ** 2)
        dist = np.abs(e - 1) * rad * tilt
        front = np.cos(v) > -0.2
        out = np.maximum(out, (dist < LW / 2) * (0.55 + 0.45 * (np.cos(v) + 1) / 2) * front)
    return out


def spiral():
    X, Y = grid(); rr = np.sqrt(X * X + Y * Y); th = np.arctan2(Y, X)
    period = N / 38
    phase = rr - th / (2 * np.pi) * period * 2
    edge = np.clip((N * 0.47 - rr) / 2, 0, 1)
    return lines_of(phase, period) * edge


def bulge():
    # Vasarely: horizontal lines pushed apart by a sphere under the sheet
    X, Y = grid(); R = N * 0.34
    r2 = (X * X + Y * Y) / (R * R)
    yy = Y * (1 + np.where(r2 < 1, 0.35 * np.sqrt(np.clip(1 - r2, 0, 1)), 0))
    frame = (np.abs(X) < N * 0.46) & (np.abs(Y) < N * 0.46)
    return lines_of(yy, N / 46) * frame


def hyper():
    # hyperboloid of one sheet: straight rulings drawn as lines between two ellipses
    X, Y = grid(); a = N * 0.30; h = N * 0.40; twist = 1.9
    out = np.zeros_like(X)
    for k in range(60):
        t = 2 * np.pi * k / 60
        x0, y0 = a * np.cos(t), -h
        x1, y1 = a * np.cos(t + twist), h
        dx, dy = x1 - x0, y1 - y0; L = np.hypot(dx, dy)
        dist = np.abs((X - x0) * dy - (Y - y0) * dx) / L
        within = (Y >= -h) & (Y <= h)
        front = np.sin(t + twist / 2) > 0
        out = np.maximum(out, (dist < LW / 2) * within * (1.0 if front else 0.45))
    return out


def rings():
    X, Y = grid()
    r1 = np.sqrt((X + N * 0.06) ** 2 + Y ** 2); r2 = np.sqrt((X - N * 0.06) ** 2 + Y ** 2)
    a = lines_of(r1, N / 34) * (r1 < N * 0.44); b = lines_of(r2, N / 34) * (r2 < N * 0.44)
    return np.maximum(a, b * 0.7)


os.makedirs(out_dir, exist_ok=True)
make = {"sphere": lambda: sphere(False), "meridians": lambda: sphere(True), "torus": torus, "spiral": spiral,
        "bulge": bulge, "hyper": hyper, "rings": rings}
for n in names:
    if n not in make:
        sys.exit(f"unknown figure '{n}'; have: {', '.join(make)}")
    save(n, make[n]())
