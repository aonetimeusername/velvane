#!/usr/bin/env python
"""reframe — recut a wallpaper plate for another screen shape (e.g. a phone).

  reframe.py vortex_phone                         preset "reframe" block in wallpapers.json
  reframe.py --src P --out O --size 1320x2868 --scale 1.2 --anchor-src 1580,1380 --anchor-dst 660,1865
             [--top-fade 0.34] [--top-dark 0.3] [--sharpen 40]

The point --anchor-src of the source lands on --anchor-dst of the new canvas, everything scaled by --scale.
Parts of the canvas outside the source are filled by mirroring its edges. The top --top-fade of the canvas
is darkened down to --top-dark at the very top (room for the lock-screen clock).
"""
import argparse, json, os, sys
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("preset", nargs="?", default="")
    ap.add_argument("--src"); ap.add_argument("--out"); ap.add_argument("--size")
    ap.add_argument("--scale", type=float); ap.add_argument("--anchor-src"); ap.add_argument("--anchor-dst")
    ap.add_argument("--top-fade", type=float); ap.add_argument("--top-dark", type=float)
    ap.add_argument("--sharpen", type=float, help="unsharp amount in %% after scaling (0 = off)")
    a = ap.parse_args()
    cfg = {"top_fade": 0.0, "top_dark": 1.0, "sharpen": 40}
    if a.preset:
        allp = json.load(open(os.path.join(HERE, "wallpapers.json")))
        if a.preset not in allp or "reframe" not in allp[a.preset]:
            sys.exit(f"no reframe preset '{a.preset}'")
        cfg.update(allp[a.preset]["reframe"])
    for k, v in vars(a).items():
        if k != "preset" and v is not None:
            cfg[k] = v
    for k in ("src", "out", "size", "scale", "anchor_src", "anchor_dst"):
        if cfg.get(k) in (None, ""):
            sys.exit(f"missing --{k.replace('_', '-')}")
    W, H = [int(t) for t in str(cfg["size"]).lower().split("x")]
    s = float(cfg["scale"])
    sx, sy = [float(t) for t in str(cfg["anchor_src"]).split(",")]
    dx, dy = [float(t) for t in str(cfg["anchor_dst"]).split(",")]
    src = np.asarray(Image.open(cfg["src"]).convert("RGB"))
    pad = int(max(W, H) / s) + 8
    big = Image.fromarray(np.pad(src, ((pad, pad), (pad, pad), (0, 0)), mode="symmetric"))
    # output (x, y) -> source (x/s + c, y/s + f), in padded coordinates
    c = sx + pad - dx / s
    f = sy + pad - dy / s
    out = big.transform((W, H), Image.AFFINE, (1 / s, 0, c, 0, 1 / s, f), resample=Image.BICUBIC)
    if cfg["sharpen"]:
        out = out.filter(ImageFilter.UnsharpMask(radius=1.4, percent=int(cfg["sharpen"]), threshold=2))
    arr = np.asarray(out).astype(np.float32) / 255
    tf = float(cfg["top_fade"])
    if tf > 0:
        y = np.arange(H, dtype=np.float32)[:, None, None] / (tf * H)
        t = np.clip(y, 0, 1); t = t * t * (3 - 2 * t)
        arr = arr * (float(cfg["top_dark"]) + (1 - float(cfg["top_dark"])) * t)
    os.makedirs(os.path.dirname(os.path.abspath(cfg["out"])), exist_ok=True)
    Image.fromarray((np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8)).save(cfg["out"])
    src_box = (c - pad, f - pad, c - pad + W / s, f - pad + H / s)
    print(f"{cfg['out']}: {W}x{H}, scale {s}, source box x {src_box[0]:.0f}..{src_box[2]:.0f} y {src_box[1]:.0f}..{src_box[3]:.0f}")


if __name__ == "__main__":
    main()
