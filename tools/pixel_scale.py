"""Pixel-faithful x4 upscaling of the DS sprites (Scale2x applied twice), as an alternative to the AI upscaler.

Scale2x (EPX) only ever copies existing pixels: no new colours, no blur, no invented detail, so the monsters keep
the exact look of the original pixel art while diagonals and curves get smoothed into clean steps. Every frame of
a sprite strip goes through the same rule, so animations do not wobble.

Usage: python tools/pixel_scale.py <levels_dir> [sprite_17 sprite_20 ...]   writes <sprite>_hd.png and _hd_n.png
       (no names: every sprite_*.png of every level)
       python tools/pixel_scale.py <levels_dir> --monsters      every monster's sprite, with soft HD-2D light and
       a dark outline on top of the pixel-faithful enlargement (the remaster's look for monsters)
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remaster  # noqa: E402


def scale2x(a: np.ndarray) -> np.ndarray:
    """EPX on an H x W x C array: each pixel becomes 2 x 2, taking a neighbour's value along clean edges."""
    p = np.pad(a, ((1, 1), (1, 1), (0, 0)), mode="edge")
    c = p[1:-1, 1:-1]
    up, down = p[:-2, 1:-1], p[2:, 1:-1]
    left, right = p[1:-1, :-2], p[1:-1, 2:]
    eq = lambda x, y: np.all(x == y, axis=-1)
    cond = ~eq(up, down) & ~eq(left, right)
    e0 = np.where((cond & eq(up, left))[..., None], up, c)
    e1 = np.where((cond & eq(up, right))[..., None], up, c)
    e2 = np.where((cond & eq(down, left))[..., None], down, c)
    e3 = np.where((cond & eq(down, right))[..., None], down, c)
    h, w, ch = a.shape
    out = np.empty((h * 2, w * 2, ch), a.dtype)
    out[0::2, 0::2], out[0::2, 1::2], out[1::2, 0::2], out[1::2, 1::2] = e0, e1, e2, e3
    return out


def upscale4(img: Image.Image) -> Image.Image:
    a = np.asarray(img.convert("RGBA"))
    return Image.fromarray(scale2x(scale2x(a)), "RGBA")


def styled(img: Image.Image) -> Image.Image:
    """Scale2x x2, then the remaster's soft top-left light and a dark outline, frame by frame."""
    return remaster.outline(remaster.hd2d_light(upscale4(img), 0.35, 0.25), 3)


def process(png: str, style: bool = False) -> None:
    hd = styled(Image.open(png)) if style else upscale4(Image.open(png))
    base = png[:-4]
    hd.save(base + "_hd.png")
    remaster.normal_map(hd, remaster.STRENGTH * 0.8).save(base + "_hd_n.png")


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    levels, names = sys.argv[1], sys.argv[2:]
    if names == ["--monsters"]:
        import json
        done = 0
        for lj in glob.glob(os.path.join(levels, "*", "level.json")):
            level = json.load(open(lj, encoding="utf-8"))
            pngs = {t["sprite"]["texture"] for t in level.get("things", [])
                    if t.get("kind") == "monster" and t.get("sprite")}
            for png in pngs:
                process(os.path.join(os.path.dirname(lj), png), style=True)
                done += 1
        print(f"{done} monster sprites: Scale2x x4, lit and outlined")
        return
    files = [f for f in glob.glob(os.path.join(levels, "*", "sprite_*.png"))
             if "_hd" not in f and not f.endswith("_n.png")
             and (not names or os.path.basename(f)[:-4] in names)]
    for f in files:
        process(f)
    print(f"{len(files)} sprites scaled x4 (Scale2x twice)")


if __name__ == "__main__":
    main()
