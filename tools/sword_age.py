"""Ages the painted flaming sword into a 1990s prop: no gems or gloss, soot and rust on the iron, coarse hard-edged
fire, the grain of a digitised photograph. Also makes its guard (3: held across) and pushes the landed blow away.

Usage: python tools/sword_age.py folder_with_arm_flaming_sword_0..2 gamedata/ui
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import arms_sheet  # noqa: E402

GRAIN = 2.6  # picture pixels per digitised one


def age(im: Image.Image) -> Image.Image:
    w, h = im.size
    small = im.resize((round(w / GRAIN), round(h / GRAIN)), Image.BOX)
    a = np.asarray(small).astype(np.float32) / 255
    rgb, alpha = a[..., :3], a[..., 3]
    rng = np.random.default_rng(3)
    top, low = rgb.max(axis=2), rgb.min(axis=2)
    warm = np.clip((rgb[..., 0] - rgb[..., 2]) * 2.2 - 0.35, 0, 1) * np.clip(top * 2.2 - 0.7, 0, 1)
    # Fire is a large region; gems and red cord are small ones down on the hilt.
    lab, n = ndimage.label(warm * alpha > 0.3)
    size = ndimage.sum(np.ones_like(lab), lab, range(n + 1))
    up = np.arange(top.shape[0])[:, None] < 0.5 * top.shape[0]  # (held across, the same holds for its left half)
    big = (size[lab] > 0.02 * (alpha > 0.5).sum()) | ((size[lab] > 3) & (up if h > w else np.arange(top.shape[1])[None, :] < 0.5 * top.shape[1]))
    fire = ndimage.gaussian_filter(big.astype(np.float32) * (lab > 0), 0.7)[..., None]
    grey = rgb.mean(axis=2, keepdims=True)
    iron = np.clip((grey - 0.04) * 1.05, 0, 1) * np.array([1.0, 0.95, 0.87])
    gems = np.clip((rgb[..., :1] - grey) * 3, 0, 1)
    iron = iron * (1 - gems * 0.45)  # dull sockets where the stones were
    blot = ndimage.gaussian_filter(rng.standard_normal(top.shape), 9) * 9 * 3.2
    rust = np.clip(0.2 + 0.3 * blot, 0, 0.6)[..., None]
    iron = iron * (1 - rust) + (0.35 + grey) * np.array([0.40, 0.23, 0.12]) * rust
    # Fire in few steps, pale heart to dark tongue, like the DS one.
    heat = np.clip(rgb @ np.array([0.45, 0.55, 0.25]), 0, 1)
    heat = np.clip(heat * 1.25 + rng.normal(0, 0.05, heat.shape), 0, 0.999)
    ramp = np.array([[0.30, 0.10, 0.04], [0.55, 0.20, 0.05], [0.76, 0.36, 0.09], [0.90, 0.56, 0.20], [0.96, 0.75, 0.40], [0.98, 0.90, 0.68]])
    flame = ramp[(heat * len(ramp)).astype(int)] * 0.75 + rgb * 0.25
    out = iron * (1 - fire) + flame * fire
    out = np.clip(out + rng.normal(0, 0.028, top.shape)[..., None], 0, 1)
    hard = np.where(alpha > 0.5, 1.0, 0.0)
    im = Image.fromarray((np.dstack([out, hard]) * 255).astype(np.uint8), "RGBA")
    return im.resize((w, h), Image.BICUBIC)


def main() -> None:
    src, ui = sys.argv[1], sys.argv[2]
    frames = [Image.open(os.path.join(src, f"arm_flaming_sword_{k}_hd.png")).convert("RGBA") for k in range(3)]
    across = frames[0].rotate(119, expand=True, resample=Image.BICUBIC)  # blade to the left
    across = across.crop(across.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox())
    across = across.resize((round(across.width * 900 / across.height), 900), Image.LANCZOS)
    for k, im in enumerate(frames + [across]):
        out = age(im)
        if k == 2:
            out = arms_sheet.recede(out, 1.35)
        out.save(os.path.join(ui, f"arm_flaming_sword_{k}_hd.png"))
        print(k, out.size)


if __name__ == "__main__":
    main()
