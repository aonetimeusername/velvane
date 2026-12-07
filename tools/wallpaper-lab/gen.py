#!/usr/bin/env python
"""imagegen — batch text-to-image on a CUDA GPU (Z-Image-Turbo, Apache-2.0).

Usage:
  gen.py jobs.json [--only name1,name2] [--steps 9]
jobs.json: [{"name": "wall", "prompt": "...", "w": 1920, "h": 1248, "seeds": [1,2,3]}, ...]
Output: out/<name>_s<seed>.png and out/<name>_sheet.jpg (contact sheet of all seeds).
GPU: uses free memory only (checks before loading); falls back to slower offload modes.
"""
import argparse, os, json, os, sys, time
import torch
from PIL import Image

B = os.environ.get("VELVANE_LAB", os.path.dirname(os.path.abspath(__file__)))  # model cache in $B/hf
os.environ.setdefault("HF_HOME", f"{B}/hf")

def pick_device():
    if not torch.cuda.is_available():
        return "cpu", 0.0
    free, total = torch.cuda.mem_get_info()
    return "cuda", free / 2**30

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("jobs")
    ap.add_argument("--only", default="")
    ap.add_argument("--steps", type=int, default=9)
    ap.add_argument("--out", default=f"{B}/out")
    a = ap.parse_args()
    jobs = json.load(open(a.jobs))
    if a.only:
        keep = set(a.only.split(","))
        jobs = [j for j in jobs if j["name"] in keep]
    if not jobs:
        sys.exit("no jobs")
    os.makedirs(a.out, exist_ok=True)

    from diffusers import ZImagePipeline
    import glob
    snaps = sorted(glob.glob(f"{B}/hf/hub/models--Tongyi-MAI--Z-Image-Turbo/snapshots/*/model_index.json"))
    if not snaps:
        sys.exit("model not downloaded: run dl_zimage.sh")
    path = os.path.dirname(snaps[-1])
    dev, free_gb = pick_device()
    print(f"device={dev} free_gpu={free_gb:.1f} GiB", flush=True)
    if dev == "cuda":
        total_gb = torch.cuda.get_device_properties(0).total_memory / 2**30
        # never take more than what is free now minus a safety margin (shared GPU)
        torch.cuda.set_per_process_memory_fraction(max(0.05, (free_gb - 1.5) / total_gb))
    pipe = ZImagePipeline.from_pretrained(path, torch_dtype=torch.bfloat16)
    if dev == "cuda" and free_gb >= 17:
        mode = "model_offload"; pipe.enable_model_cpu_offload()
    elif dev == "cuda" and free_gb >= 5:
        mode = "sequential_offload"; pipe.enable_sequential_cpu_offload()
    else:
        mode = "cpu"; pipe.to("cpu")
    try:
        pipe.vae.enable_tiling()
    except Exception:
        pass
    print("mode", mode, flush=True)

    for j in jobs:
        tiles = []
        for seed in j.get("seeds", [1]):
            t0 = time.time()
            g = torch.Generator("cpu").manual_seed(seed)
            img = pipe(prompt=j["prompt"], height=j["h"], width=j["w"],
                       num_inference_steps=j.get("steps", a.steps), guidance_scale=0.0,
                       generator=g).images[0]
            fn = f"{a.out}/{j['name']}_s{seed}.png"
            img.save(fn)
            tiles.append(img)
            print(f"{fn} {time.time()-t0:.1f}s", flush=True)
        # contact sheet
        tw = 640; th = int(tw * j["h"] / j["w"])
        cols = min(len(tiles), 3); rows = (len(tiles) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * tw + (cols + 1) * 8, rows * th + (rows + 1) * 8), (40, 40, 40))
        for i, im in enumerate(tiles):
            r, c = divmod(i, cols)
            sheet.paste(im.resize((tw, th), Image.LANCZOS), (8 + c * (tw + 8), 8 + r * (th + 8)))
        sheet.save(f"{a.out}/{j['name']}_sheet.jpg", quality=88)
    if dev == "cuda":
        print(f"peak_gpu={torch.cuda.max_memory_allocated()/2**30:.1f} GiB")

if __name__ == "__main__":
    main()
