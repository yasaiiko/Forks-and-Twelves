"""Texturas: índice (shaders.bin), texels (texels.bin) y paletas (palettes.bin).

shaders.bin (descomprimido):
    u32 num_palettes, u32 num_textures, u32 num_models, u32 ?
    num_textures * { u8 format, u8 log2(w/8), u8 log2(h/8), u8 w, u8 h  (0 = 256),
                     u32 end_offset (en texels.bin), u16 size_descomprimido }
    num_palettes * u32 end_offset (bytes en palettes.bin)
    num_models   * u32 end_offset (bytes en models.bin)
    bytecode de materiales (sin descifrar)

texels.bin: un bloque LZ10 por textura, concatenados sin alineación.

Uso como script:  python tools/textures.py <gamedata/data> <carpeta_png> [paleta_fija]
Sin enlace textura->paleta todavía: vuelca cada textura en escala de grises (o con la paleta indicada).
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lz10  # noqa: E402

FMT_A3I5, FMT_4COL, FMT_16COL, FMT_256COL, FMT_4X4, FMT_A5I3, FMT_DIRECT = 1, 2, 3, 4, 5, 6, 7


class Texture:
    __slots__ = ("index", "fmt", "w", "h", "alloc_w", "alloc_h", "start", "end", "size")


def load_index(shaders: bytes):
    n_pal, n_tex, n_mod, _ = struct.unpack_from("<4I", shaders, 0)
    p, start, texs = 16, 0, []
    for i in range(n_tex):
        fmt, lw, lh, w, h, end, size = struct.unpack_from("<5BIH", shaders, p)
        t = Texture()
        t.index, t.fmt = i, fmt
        t.w, t.h = (w or 256), (h or 256)
        t.alloc_w, t.alloc_h = 8 << lw, 8 << lh
        t.start, t.end, t.size = start, end, size
        texs.append(t)
        start = end
        p += 11
    pal_ends = struct.unpack_from(f"<{n_pal}I", shaders, p)
    p += 4 * n_pal
    pals = list(zip((0,) + pal_ends[:-1], pal_ends))
    mod_ends = struct.unpack_from(f"<{n_mod}I", shaders, p)
    p += 4 * n_mod
    mods = list(zip((0,) + mod_ends[:-1], mod_ends))
    return texs, pals, mods, p  # p = inicio del bytecode de materiales


def rgb555(v):
    return ((v & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31, ((v >> 10) & 31) * 255 // 31)


def decode(tex: Texture, texel: bytes, palette: bytes | None):
    """Devuelve (w, h, bytes RGBA). Sin paleta usa escala de grises."""
    ncol = {FMT_A3I5: 32, FMT_4COL: 4, FMT_16COL: 16, FMT_256COL: 256, FMT_A5I3: 8}.get(tex.fmt, 0)
    if palette:
        cols = [rgb555(struct.unpack_from("<H", palette, 2 * i)[0]) for i in range(min(ncol, len(palette) // 2))]
    else:
        cols = [(c * 255 // max(1, ncol - 1),) * 3 for c in range(ncol)]
    cols += [(255, 0, 255)] * (ncol - len(cols))
    w, h = tex.w, tex.h
    out = bytearray(w * h * 4)
    for y in range(h):
        for x in range(w):
            i = y * w + x
            a = 255
            if tex.fmt == FMT_16COL:
                b = texel[i >> 1] if i >> 1 < len(texel) else 0
                c = (b >> 4) if i & 1 else (b & 15)
                if c == 0:
                    a = 0  # color 0 transparente si así lo indica POLYGON/TEXIMAGE (se decide al renderizar)
            elif tex.fmt == FMT_4COL:
                b = texel[i >> 2] if i >> 2 < len(texel) else 0
                c = (b >> ((i & 3) * 2)) & 3
            elif tex.fmt == FMT_256COL:
                c = texel[i] if i < len(texel) else 0
            elif tex.fmt == FMT_A3I5:
                b = texel[i] if i < len(texel) else 0
                c, a = b & 31, ((b >> 5) * 36) + ((b >> 5) >> 1)
            elif tex.fmt == FMT_A5I3:
                b = texel[i] if i < len(texel) else 0
                c, a = b & 7, (b >> 3) * 255 // 31
            else:
                c, a = 0, 255
            r, g, bl = cols[c] if c < len(cols) else (255, 0, 255)
            out[i * 4:i * 4 + 4] = bytes((r, g, bl, a))
    return w, h, bytes(out)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    from PIL import Image  # solo para volcar PNG

    root, dst = sys.argv[1], sys.argv[2]
    fixed = int(sys.argv[3]) if len(sys.argv) > 3 else None
    shaders = open(os.path.join(root, "shaders.bin"), "rb").read()
    texels = open(os.path.join(root, "textures", "texels.bin"), "rb").read()
    palettes = open(os.path.join(root, "textures", "palettes.bin"), "rb").read()
    texs, pals, _, _ = load_index(shaders)
    os.makedirs(dst, exist_ok=True)
    for t in texs:
        data = lz10.decompress(texels[t.start:t.end])
        pal = palettes[pals[fixed][0]:pals[fixed][1]] if fixed is not None else None
        w, h, rgba = decode(t, data, pal)
        # Las texturas están guardadas de abajo arriba: se voltean solo para el PNG.
        Image.frombytes("RGBA", (w, h), rgba).transpose(Image.FLIP_TOP_BOTTOM).save(os.path.join(dst, f"tex_{t.index:03d}_f{t.fmt}.png"))
    print(f"{len(texs)} texturas -> {dst}")


if __name__ == "__main__":
    main()
