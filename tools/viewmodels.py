"""Exports the original first-person weapon art from the UI graphics, upscaled for the remaster.

The palette of each UI shape is found by aligning the colors each shape uses with the palette sizes (they follow the
same order). Shape 31 is the sword, 32 the same sword with a glow halo.

Usage: python tools/viewmodels.py <gamedata/data> <out_dir>      (e.g. gamedata/viewmodels)
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remaster  # noqa: E402
import ui_shapes  # noqa: E402

# name: (shape, palette or None for the aligned palette). Shape 32 is the sword drawn with a glow halo.
WEAPONS = {"sword": (31, None), "sword_glow": (32, 31)}


def palette_map(shapes, srng, pals, prng):
    """Monotonic alignment of 'colors used by shape' with 'palette size' (dynamic programming)."""
    ncol = [(b - a - 1) // 2 for a, b in prng]
    ident = [(k, 0, 0) for k in range(256)]
    used = []
    for r in srng:
        try:
            a = np.asarray(ui_shapes.decode(shapes, r, ident))
            m = a[..., 3] > 0
            used.append(int(a[..., 0][m].max()) + 1 if m.any() else 0)
        except IndexError:
            used.append(-1)

    def cost(u, s):
        if u <= 0:
            return 0.5
        if u in (s, s - 1):
            return 0.0
        return 2.0 if u < s else 50.0

    n, m = len(used), len(ncol)
    acc = np.full((n + 1, m), 1e9)
    acc[0, :] = 0
    back = np.zeros((n + 1, m), int)
    for i in range(1, n + 1):
        best, bj = 1e18, 0
        for j in range(m):
            if acc[i - 1, j] < best:
                best, bj = acc[i - 1, j], j
            acc[i, j] = best + cost(used[i - 1], ncol[j])
            back[i, j] = bj
    j = int(np.argmin(acc[n]))
    out = [0] * n
    for i in range(n, 0, -1):
        out[i - 1] = j
        j = int(back[i, j])
    return out


def crop_body(im: Image.Image) -> Image.Image:
    """Drops the junk band some shapes carry below the art (after the last fully transparent row)."""
    a = np.asarray(im)[..., 3] > 0
    rows = np.where(~a.any(axis=1))[0]
    lower = [r for r in rows if r > im.height * 0.6]
    if lower:
        im = im.crop((0, 0, im.width, lower[0]))
    return im.crop(im.getbbox())


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    root, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    shapes, srng, pals, prng = ui_shapes.load(root)
    pmap = palette_map(shapes, srng, pals, prng)
    with open(os.path.join(out, "ui_palette_map.json"), "w") as f:
        json.dump(pmap, f)
    for name, (idx, pal) in WEAPONS.items():
        pal = pmap[idx] if pal is None else pal
        im = crop_body(ui_shapes.decode(shapes, srng[idx], ui_shapes.palette(pals, prng[pal])))
        # Remove the gold selection outline of the DS interface (2 px).
        im.putalpha(im.getchannel("A").filter(ImageFilter.MinFilter(5)))
        im.save(os.path.join(out, f"{name}.png"))
        tmp_in, tmp_out = os.path.join(out, "tmp_in"), os.path.join(out, "tmp_out")
        os.makedirs(tmp_in, exist_ok=True)
        remaster._fill_transparent(im).save(os.path.join(tmp_in, f"{name}.png"))
        if remaster.upscale_dir(tmp_in, tmp_out, remaster.SCALE, remaster.SPRITE_MODEL):
            up = Image.open(os.path.join(tmp_out, f"{name}.png")).convert("RGB")
            rgb = remaster.palette_lock(up, im)
            alpha = im.getchannel("A").resize(rgb.size, Image.LANCZOS).point(lambda v: 255 * (v > 127))
            rgb.putalpha(alpha)
            rgb.save(os.path.join(out, f"{name}_hd.png"))
            remaster.normal_map(rgb.convert("RGB"), remaster.STRENGTH).save(os.path.join(out, f"{name}_hd_n.png"))
        print(f"{name}: shape {idx}, palette {pal}, {im.size}")


if __name__ == "__main__":
    main()
