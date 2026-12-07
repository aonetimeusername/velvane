# Wallpaper lab

How the bundled wallpapers were made. Needs a CUDA GPU with ~16 GB free and Python 3.12 with torch, diffusers, Pillow, numpy, scipy and OpenCV. The model cache goes to `$VELVANE_LAB/hf` (default: this folder).

1. **Generate** a picture: `python gen.py jobs_collection.json` (Z-Image-Turbo, Apache-2.0). Each job is `{name, prompt, w, h, seeds}`; results land in `out/`.
2. **Animate** it into a seamless loop: `python animate.py out/col_ink_s111.png --out out/ink.mp4 --still out/ink.png --spin 0 --figure "" --ring "" --drift 0,-1 --stars 0 --disp 30 --cycles 2 --seconds 12`. The flow follows the streaks in the picture; `--drift` says which way. `--draft` renders a quick half-size preview.
3. **Vortex** (a funnel pouring into a mercury drop) uses the presets in `wallpapers.json`: `python swap_figure.py vortex` places the drop at the funnel tip and narrows the funnel into it, then `python animate.py --preset vortex --out out/vortex.mp4`. Judge the result in `out/vortex/vortex_display.png`, which shows it at screen size.
4. **Op-art** tiles: `python opart.py out/opart 328` draws them at exactly the tile size (scaling thin lines makes moiré).
5. **iPhone**: `python reframe.py vortex_phone`, `python swap_figure.py vortex_phone`, `python animate.py --preset vortex_phone --out out/phone.mp4 --still out/phone.png`, then `swift run livephoto loop out/phone.png out/phone.mp4 out/Vortex` in `Packages/LivePhotoKit`.

Prompts for the collection: `jobs_collection.json`, the phone set: `jobs_phone.json`, Vortex and the cosmos tiles: `jobs_vortex.json`.
