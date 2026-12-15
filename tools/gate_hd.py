"""HD version of line-art cut-outs such as level 1's iron gate (panel_168): the silhouette enlarged 16x without
inventing shapes (Scale2x four times), its stair-steps smoothed, then shaded as round forged iron bars with a
touch of rust. Writes <panel>_hd.png next to every copy of the panel.

Usage: python tools/gate_hd.py [panel_168] [gamedata/levels]
"""
import glob
import os
import sys

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pixel_scale  # noqa: E402
import tex_paint  # noqa: E402


def forge(src: Image.Image, smooth: float = 7.0) -> Image.Image:
    big = np.asarray(src.convert("RGBA"))
    for _ in range(4):
        big = pixel_scale.scale2x(big)
    alpha = Image.fromarray(big[..., 3]).filter(ImageFilter.GaussianBlur(smooth)).point(lambda v: 255 if v > 118 else 0)
    alpha = alpha.filter(ImageFilter.GaussianBlur(1.2))  # soft 1-2 px edge
    m = np.asarray(alpha) > 127
    d = ndimage.distance_transform_edt(m)
    w = np.clip(d / 7.0, 0, 1)
    gy, gx = np.gradient(ndimage.gaussian_filter(d.astype(float), 3.0))
    shade = np.clip(0.5 + 0.4 * (-gx - gy) / (np.hypot(gx, gy) + 1e-3), 0, 1) * w + 0.2 * (1 - w)
    rng = np.random.default_rng(1)
    noise = ndimage.gaussian_filter(rng.normal(0, 1, m.shape), 1.2) * 0.07
    rgb = np.array([46, 44, 48], float)[None, None, :] * (0.5 + shade[..., None] * 1.25 + noise[..., None])
    rust = ndimage.gaussian_filter(rng.random(m.shape), 7)
    rgb[..., 0] += np.clip((rust - 0.5) * 140, 0, 34)
    rgb[..., 1] += np.clip((rust - 0.5) * 60, 0, 14)
    out = np.dstack([np.clip(rgb, 0, 255), np.asarray(alpha)]).astype(np.uint8)
    return tex_paint.bleed(Image.fromarray(out, "RGBA"))


def main() -> None:
    name = sys.argv[1] if len(sys.argv) > 1 else "panel_168"
    levels = sys.argv[2] if len(sys.argv) > 2 else os.path.join("gamedata", "levels")
    files = glob.glob(os.path.join(levels, "*", name + ".png"))
    hd = forge(Image.open(files[0]))
    for f in files:
        hd.save(f[:-4] + "_hd.png")
    print(f"{name}: {len(files)} level(s)")


if __name__ == "__main__":
    main()
