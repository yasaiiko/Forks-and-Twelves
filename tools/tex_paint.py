"""Puts repainted world textures (walls, floors, ceilings) into the exported levels as their HD versions.

The repaints are art made for this project (gamedata/tex_painted/<mat name>.jpg|png, e.g. mat_257_0.jpg, made with
Gemini from the original 64 x 64 texture and keeping its layout, so the level's UVs still fit). For every level
that has that material, this writes <mat>_hd.png (x16 the original size, the repaint at full resolution) and the remaster's normal, height,
roughness and AO maps, as tools/remaster.py does for the AI upscale.

Usage: python tools/tex_paint.py [gamedata/tex_painted] [gamedata/levels]
Run it after tools/remaster.py upscale (which would otherwise overwrite these).
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remaster  # noqa: E402

SCALE = 16  # keep the repaint at its full resolution (Gemini returns 1024 px for a 64 px texture)


def wrap_edges(im: Image.Image, band: int = 6) -> Image.Image:
    """Softens the left/right and top/bottom seams by blending each edge band with the opposite one."""
    a = np.asarray(im).astype(np.float32)
    for axis in (0, 1):
        n = a.shape[axis]
        for i in range(band):
            w = 0.5 * (1 - i / band)
            lo = np.take(a, i, axis=axis)
            hi = np.take(a, n - 1 - i, axis=axis)
            mix_lo = lo * (1 - w) + hi * w
            mix_hi = hi * (1 - w) + lo * w
            if axis == 0:
                a[i], a[n - 1 - i] = mix_lo, mix_hi
            else:
                a[:, i], a[:, n - 1 - i] = mix_lo, mix_hi
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def apply(painted: str, levels: str) -> int:
    name = os.path.splitext(os.path.basename(painted))[0]
    src = Image.open(painted).convert("RGB")
    done = 0
    for mat in glob.glob(os.path.join(levels, "*", name + ".png")):
        orig = Image.open(mat)
        size = (orig.width * SCALE, orig.height * SCALE)
        hd = wrap_edges(src.resize(size, Image.LANCZOS))
        if orig.mode == "RGBA" and orig.getextrema()[3][0] < 255:  # keep the original cut-outs
            hd.putalpha(orig.getchannel("A").resize(size, Image.NEAREST))
        base = mat[:-4]
        hd.save(base + "_hd.png")
        remaster.normal_map(hd, remaster.STRENGTH * 1.1).save(base + "_hd_n.png")
        hm = remaster.height_map(hd)
        hm.save(base + "_hd_h.png")
        cls, metal, rough, ao = remaster.pbr_maps(hd, hm)
        rough.save(base + "_hd_r.png")
        ao.save(base + "_hd_ao.png")
        with open(base + "_hd.json", "w") as f:
            f.write('{"class": "%s", "metallic": %.2f}' % (cls, metal))
        done += 1
    return done


def bleed(rgba: Image.Image, passes: int = 12) -> Image.Image:
    """Colours under transparent pixels copied outwards from the opaque ones, so filtering never pulls in the key
    colour (the cyan or magenta fringe round moss and grates)."""
    a = np.asarray(rgba).astype(np.float32)
    rgb, alpha = a[..., :3].copy(), a[..., 3] > 127
    known = alpha.copy()
    for _ in range(passes):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(alpha.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            k = np.roll(np.roll(known, dy, 0), dx, 1)
            acc += np.roll(np.roll(rgb, dy, 0), dx, 1) * k[..., None]
            cnt += k
        fill = (~known) & (cnt > 0)
        rgb[fill] = acc[fill] / cnt[fill][:, None]
        known |= fill
    out = np.dstack([rgb, a[..., 3]])
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")


def apply_cut(painted: str, levels: str) -> int:
    """A repainted cut-out (on magenta): keyed to alpha at full resolution, colours bled under the transparent
    parts. Materials (mat_*) also get the remaster maps; panels (panel_*) only the HD picture."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import icon_sheet
    name = os.path.splitext(os.path.basename(painted))[0]
    src = np.asarray(Image.open(painted).convert("RGB")).astype(np.float32) / 255.0
    keyed = Image.fromarray((icon_sheet.key_magenta(src) * 255).astype(np.uint8), "RGBA")
    done = 0
    for orig_path in glob.glob(os.path.join(levels, "*", name + ".png")):
        orig = Image.open(orig_path)
        size = (orig.width * SCALE, orig.height * SCALE)
        hd = keyed.resize(size, Image.LANCZOS)
        hd.putalpha(hd.getchannel("A").point(lambda v: 255 if v > 110 else 0))
        hd = bleed(hd)
        base = orig_path[:-4]
        hd.save(base + "_hd.png")
        if name.startswith("mat_"):
            remaster.normal_map(hd, remaster.STRENGTH * 1.1).save(base + "_hd_n.png")
        done += 1
    return done


def main() -> None:
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join("gamedata", "tex_painted")
    levels = sys.argv[2] if len(sys.argv) > 2 else os.path.join("gamedata", "levels")
    total = 0
    for p in sorted(glob.glob(os.path.join(src, "mat_*.*"))):
        n = apply(p, levels)
        print(f"{os.path.basename(p)}: {n} level(s)")
        total += n
    for p in sorted(glob.glob(os.path.join(src, "cut", "*.*"))):
        n = apply_cut(p, levels)
        print(f"cut {os.path.basename(p)}: {n} level(s)")
        total += n
    print(f"{total} HD textures written")


if __name__ == "__main__":
    main()
