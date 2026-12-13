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


HD_FACTOR = 8  # the weapon fills a large part of the screen: two 4x passes, then down to 8x


def _esrgan_twice(img: Image.Image, work: str, tag: str):
    """Runs Real-ESRGAN 4x twice (16x). Returns None when the upscaler is missing."""
    for step in (1, 2):
        d_in, d_out = os.path.join(work, f"in{step}"), os.path.join(work, f"out{step}")
        os.makedirs(d_in, exist_ok=True)
        img.save(os.path.join(d_in, f"{tag}.png"))
        if not remaster.upscale_dir(d_in, d_out, remaster.SCALE, remaster.SPRITE_MODEL):
            return None
        img = Image.open(os.path.join(d_out, f"{tag}.png")).convert("RGB")
    return img


def upscale_hd(im: Image.Image, out: str, name: str):
    """Smooth HD weapon art: colors and the cut-out mask both go through the upscaler (no palette lock, which
    posterizes), and the mask edge gets a soft anti-aliased ramp instead of a hard threshold."""
    work = os.path.join(out, "tmp_hd")
    target = (im.width * HD_FACTOR, im.height * HD_FACTOR)
    rgb = _esrgan_twice(remaster._fill_transparent(im).convert("RGB"), work, name)
    mask = _esrgan_twice(Image.merge("RGB", [im.getchannel("A")] * 3), work, name + "_mask")
    if rgb is None or mask is None:
        return None
    rgb = rgb.resize(target, Image.LANCZOS)
    a = np.asarray(mask.convert("L").resize(target, Image.LANCZOS)).astype(np.float32) / 255.0
    a = np.clip((a - 0.35) / 0.3, 0.0, 1.0)
    a = a * a * (3.0 - 2.0 * a)  # smoothstep: ~2 px anti-aliased edge at 8x
    rgb.putalpha(Image.fromarray((a * 255).astype(np.uint8)))
    return rgb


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
        hd = upscale_hd(im, out, name)
        if hd is not None:
            hd.save(os.path.join(out, f"{name}_hd.png"))
            remaster.normal_map(hd.convert("RGB"), remaster.STRENGTH).save(os.path.join(out, f"{name}_hd_n.png"))
        print(f"{name}: shape {idx}, palette {pal}, {im.size}")


if __name__ == "__main__":
    main()
