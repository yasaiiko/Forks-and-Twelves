"""2D interface graphics (images/UI_Shapes.bin + UI_Palettes.bin): menus, HUD, first-person weapons.

UI_Shape_Offset.bin / UI_Palette_Offset.bin: u32 end offsets. Shape: u8 bpp (4 or 8), u16 width, u16 height,
u16 row-table size; row table: per row u8 span count, u16 pixel offset, then (u8 x, u8 length) per span;
then the pixels (palette indices; 4 bpp = two per byte, low nibble first). Pixels outside spans are transparent.
Palette: u8 header + RGB555 colors.

Usage: python tools/ui_shapes.py <gamedata/data> <out_dir> [palette_for_all]
"""
import os
import struct
import sys

from PIL import Image


def _ranges(data: bytes):
    ends = struct.unpack_from(f"<{len(data) // 4}I", data)
    return list(zip((0,) + ends[:-1], ends))


def load(root):
    img = os.path.join(root, "images")
    shapes = open(os.path.join(img, "UI_Shapes.bin"), "rb").read()
    pals = open(os.path.join(img, "UI_Palettes.bin"), "rb").read()
    return (shapes, _ranges(open(os.path.join(img, "UI_Shape_Offset.bin"), "rb").read()),
            pals, _ranges(open(os.path.join(img, "UI_Palette_Offset.bin"), "rb").read()))


def palette(pals, rng):
    a, b = rng
    out = []
    for i in range(a + 1, b - 1, 2):
        v = struct.unpack_from("<H", pals, i)[0]
        out.append(((v & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31, ((v >> 10) & 31) * 255 // 31))
    return out


def decode(shapes, rng, colors) -> Image.Image:
    a, _ = rng
    bpp, w, h, table = struct.unpack_from("<BHHH", shapes, a)
    w, h = w or 256, h or 256
    p = a + 7
    pix = a + 7 + table
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    for y in range(h):
        n = shapes[p]
        off = struct.unpack_from("<H", shapes, p + 1)[0]
        p += 3
        for _ in range(n):
            x0, length = shapes[p], shapes[p + 1]
            p += 2
            for k in range(length):
                idx = off + k
                if pix + (idx // 2 if bpp == 4 else idx) >= len(shapes):
                    break
                if bpp == 4:
                    byte = shapes[pix + idx // 2]
                    c = (byte >> 4) if idx & 1 else (byte & 15)
                else:
                    c = shapes[pix + idx]
                if x0 + k < w and c < len(colors):
                    px[x0 + k, y] = colors[c] + (255,)
            off += length
    return im


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    shapes, srng, pals, prng = load(sys.argv[1])
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    fixed = int(sys.argv[3]) if len(sys.argv) > 3 else None
    bad = 0
    for i, r in enumerate(srng):
        pi = fixed if fixed is not None else min(i, len(prng) - 1)
        try:
            decode(shapes, r, palette(pals, prng[pi])).save(os.path.join(out, f"ui_{i:03d}.png"))
        except IndexError:
            bad += 1  # a few shapes use a variant of the format, not decoded yet
    print(f"{len(srng) - bad} shapes -> {out} ({bad} skipped)")


if __name__ == "__main__":
    main()
