"""Cuts one painted weapon off its plain background (any flat colour) into a first-person frame.

Usage: python tools/blow_cut.py picture.png gamedata/ui/arm_war_hammer_2_hd.png
"""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

HEIGHT = 900


def main() -> None:
    rgb = np.asarray(Image.open(sys.argv[1]).convert("RGB")).astype(np.float32)
    back = np.median(np.concatenate([rgb[:20].reshape(-1, 3), rgb[-20:].reshape(-1, 3)]), axis=0)
    far = np.abs(rgb - back).max(axis=2)
    lab, n = ndimage.label(far > 26)
    body = lab == 1 + int(np.argmax(ndimage.sum(far > 26, lab, range(1, n + 1))))
    body = ndimage.binary_fill_holes(ndimage.binary_closing(body, iterations=3))
    body = ndimage.binary_erosion(body, iterations=1)
    alpha = np.clip(ndimage.gaussian_filter(body.astype(np.float32), 0.8) * 1.6 - 0.3, 0, 1)
    # Colours run on under the soft edge, so no background shows through.
    near = ndimage.distance_transform_edt(~body, return_distances=False, return_indices=True)
    out = np.dstack([rgb[near[0], near[1]], alpha * 255]).astype(np.uint8)
    im = Image.fromarray(out, "RGBA")
    im = im.crop(im.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox())
    im = im.resize((round(im.width * HEIGHT / im.height), HEIGHT), Image.LANCZOS)
    im.save(sys.argv[2])
    print(sys.argv[2], im.size)


if __name__ == "__main__":
    main()
