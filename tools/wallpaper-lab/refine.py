#!/usr/bin/env python
"""refine — upscale a generated picture to screen size, re-draw fine detail (img2img), add stars.

Usage:
  refine.py in.png --size 3024x1964 --strengths 0.2,0.35 --prompt "..." [--stars 900] [--seed 7]
Output: out/<in>_r<strength>.png (exact --size) and out/<in>_refine_sheet.jpg (crops for comparison).
"""
import argparse, os, glob, os, sys, time
import numpy as np
import torch
from PIL import Image, ImageFilter

B = os.environ.get("VELVANE_LAB", os.path.dirname(os.path.abspath(__file__)))  # model cache in $B/hf

def add_stars(img: Image.Image, count: int, seed: int) -> Image.Image:
    rng = np.random.default_rng(seed)
    a = np.asarray(img).astype(np.float32) / 255.0
    h, w, _ = a.shape
    lum = np.asarray(img.convert("L").filter(ImageFilter.GaussianBlur(12))).astype(np.float32) / 255.0
    out = a.copy()
    yy, xx = np.mgrid[-4:5, -4:5]
    placed = 0
    tries = 0
    while placed < count and tries < count * 20:
        tries += 1
        x = int(rng.integers(5, w - 5)); y = int(rng.integers(5, h - 5))
        if lum[y, x] > 0.10:          # keep stars out of the bright vortex
            continue
        b = float(rng.power(0.35)) * 0.95 + 0.05      # mostly faint, a few bright
        r = 0.55 + 1.3 * b * float(rng.random())     # radius in px
        if rng.random() < 0.03:
            r *= 1.8; b = min(1.0, b + 0.4)
        k = np.exp(-(xx**2 + yy**2) / (2 * r * r)) * b
        tint = np.array([1.0, 0.97 + 0.03 * rng.random(), 1.0], dtype=np.float32)
        patch = out[y-4:y+5, x-4:x+5, :]
        out[y-4:y+5, x-4:x+5, :] = 1 - (1 - patch) * (1 - k[..., None] * tint)
        placed += 1
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("--size", default="3024x1964")
    ap.add_argument("--strengths", default="0.25")
    ap.add_argument("--prompt", required=True)
    ap.add_argument("--stars", type=int, default=0)
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--steps", type=int, default=9)
    a = ap.parse_args()
    W, H = map(int, a.size.lower().split("x"))
    # work size: multiple of 16, a bit larger than the target, then centre-crop
    w16 = (W + 15) // 16 * 16; h16 = (H + 15) // 16 * 16
    src = Image.open(a.src).convert("RGB")
    s = max(w16 / src.width, h16 / src.height)
    up = src.resize((round(src.width * s), round(src.height * s)), Image.LANCZOS)
    l = (up.width - w16) // 2; t = (up.height - h16) // 2
    up = up.crop((l, t, l + w16, t + h16))
    base = os.path.splitext(os.path.basename(a.src))[0]
    outs = []
    strengths = [float(x) for x in a.strengths.split(",") if x]
    if any(st > 0 for st in strengths):
        from diffusers import ZImageImg2ImgPipeline
        snaps = sorted(glob.glob(f"{B}/hf/hub/models--Tongyi-MAI--Z-Image-Turbo/snapshots/*/model_index.json"))
        path = os.path.dirname(snaps[-1])
        free, total = torch.cuda.mem_get_info()
        free_gb = free / 2**30
        print(f"free_gpu={free_gb:.1f} GiB", flush=True)
        torch.cuda.set_per_process_memory_fraction(max(0.05, (free_gb - 1.5) / (total / 2**30)))
        pipe = ZImageImg2ImgPipeline.from_pretrained(path, torch_dtype=torch.bfloat16)
        if free_gb >= 17: pipe.enable_model_cpu_offload()
        else: pipe.enable_sequential_cpu_offload()
        try: pipe.vae.enable_tiling()
        except Exception: pass
    for st in strengths:
        t0 = time.time()
        if st > 0:
            g = torch.Generator("cpu").manual_seed(a.seed)
            img = pipe(prompt=a.prompt, image=up, strength=st, height=h16, width=w16,
                       num_inference_steps=a.steps, guidance_scale=0.0, generator=g).images[0]
        else:
            img = up
        l = (w16 - W) // 2; t = (h16 - H) // 2
        img = img.crop((l, t, l + W, t + H))
        if a.stars:
            img = add_stars(img, a.stars, a.seed)
        fn = f"{B}/out/{base}_r{st:g}.png"
        img.save(fn)
        outs.append(img)
        print(f"{fn} {time.time()-t0:.1f}s", flush=True)
    # comparison sheet: same crop (around the lower centre) from every variant
    cw, ch = 900, 600
    cx, cy = W // 2 - cw // 2, int(H * 0.62)
    sheet = Image.new("RGB", (len(outs) * (cw + 8) + 8, ch + 16), (40, 40, 40))
    for i, im in enumerate(outs):
        sheet.paste(im.crop((cx, cy, cx + cw, cy + ch)), (8 + i * (cw + 8), 8))
    sheet.save(f"{B}/out/{base}_refine_sheet.jpg", quality=90)

if __name__ == "__main__":
    main()
