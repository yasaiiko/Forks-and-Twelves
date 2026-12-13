"""Textures, palettes and materials (shaders.bin, texels.bin, palettes.bin).

shaders.bin (decompressed), as read by LoadShaders (TextureMappings.cpp) in the ARM9 binary:
    u32 num_palettes, u32 num_textures, u32 num_models, u32 num_shaders
    num_textures * { u8 format (bit 7: sprite, color 0 transparent), u8 log2(w/8), u8 log2(h/8), u8 w, u8 h  (0 = 256),
                     u32 end_offset in texels.bin, u16 decompressed_size }
    num_palettes * u32 end_offset (bytes in palettes.bin)
    num_models   * u32 end_offset (bytes in models.bin)
    num_shaders  * { u8 flags, u16 (id << 4 | frame), u16 palette, u16 texture, u8 n, u8 anim[n] }

texels.bin: one LZ10 block per texture, concatenated without alignment. Images are stored bottom-up.

Usage:  python tools/textures.py <gamedata/data> <png_dir>
Dumps every shader (material) frame to PNG with its texture and palette: shader_<id>_<frame>.png
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lz10  # noqa: E402

FMT_A3I5, FMT_4COL, FMT_16COL, FMT_256COL, FMT_4X4, FMT_A5I3, FMT_DIRECT = 1, 2, 3, 4, 5, 6, 7
PALETTE_COLORS = {FMT_A3I5: 32, FMT_4COL: 4, FMT_16COL: 16, FMT_256COL: 256, FMT_A5I3: 8}


class Texture:
    __slots__ = ("index", "fmt", "sprite", "w", "h", "alloc_w", "alloc_h", "start", "end", "size")


class Shader:
    __slots__ = ("id", "frame", "flags", "palette", "texture", "anim")


def load_index(shaders: bytes):
    """Returns (textures, palette_ranges, model_ranges, offset_of_shader_table)."""
    n_pal, n_tex, n_mod, _ = struct.unpack_from("<4I", shaders, 0)
    p, start, texs = 16, 0, []
    for i in range(n_tex):
        fmt, lw, lh, w, h, end, size = struct.unpack_from("<5BIH", shaders, p)
        t = Texture()
        # Bit 7 marks sprite textures (color 0 transparent); LoadShaders strips it from the format.
        t.index, t.fmt, t.sprite = i, fmt & 0x0F, bool(fmt & 0x80)
        t.w, t.h = (w or 256), (h or 256)
        t.alloc_w, t.alloc_h = 8 << lw, 8 << lh
        t.start, t.end, t.size = start, end, size
        texs.append(t)
        start = end
        p += 11
    pal_ends = struct.unpack_from(f"<{n_pal}I", shaders, p)
    p += 4 * n_pal
    mod_ends = struct.unpack_from(f"<{n_mod}I", shaders, p)
    p += 4 * n_mod
    pals = list(zip((0,) + pal_ends[:-1], pal_ends))
    mods = list(zip((0,) + mod_ends[:-1], mod_ends))
    return texs, pals, mods, p


def load_shaders(shaders: bytes):
    """Returns {shader_id: [Shader per animation frame]}."""
    n_shaders = struct.unpack_from("<I", shaders, 12)[0]
    p = load_index(shaders)[3]
    out = {}
    for _ in range(n_shaders):
        flags, key, pal, tex, n = struct.unpack_from("<BHHHB", shaders, p)
        p += 8
        s = Shader()
        s.id, s.frame, s.flags, s.palette, s.texture = key >> 4, key & 15, flags, pal, tex
        s.anim = shaders[p:p + n]
        p += n
        out.setdefault(s.id, []).append(s)
    if p != len(shaders):
        raise ValueError("misaligned shader table")
    return out


def rgb555(v):
    return ((v & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31, ((v >> 10) & 31) * 255 // 31)


def decode(tex: Texture, texel: bytes, palette: bytes, color0_transparent=False):
    """Decodes a paletted texture. Returns (w, h, RGBA bytes) in storage order (bottom-up)."""
    ncol = PALETTE_COLORS.get(tex.fmt, 0)
    cols = [rgb555(struct.unpack_from("<H", palette, 2 * i)[0]) for i in range(min(ncol, len(palette) // 2))]
    cols += [(255, 0, 255)] * (ncol - len(cols))
    w, h = tex.w, tex.h
    n = len(texel)
    out = bytearray(w * h * 4)
    for i in range(w * h):
        a = 255
        if tex.fmt == FMT_16COL:
            b = texel[i >> 1] if i >> 1 < n else 0
            c = (b >> 4) if i & 1 else (b & 15)
        elif tex.fmt == FMT_4COL:
            b = texel[i >> 2] if i >> 2 < n else 0
            c = (b >> ((i & 3) * 2)) & 3
        elif tex.fmt == FMT_256COL:
            c = texel[i] if i < n else 0
        elif tex.fmt == FMT_A3I5:
            b = texel[i] if i < n else 0
            c, a = b & 31, (b >> 5) * 255 // 7
        elif tex.fmt == FMT_A5I3:
            b = texel[i] if i < n else 0
            c, a = b & 7, (b >> 3) * 255 // 31
        else:  # 4x4-compressed and direct color are not used by the maps yet
            c = 0
        if c == 0 and color0_transparent and tex.fmt in (FMT_4COL, FMT_16COL, FMT_256COL):
            a = 0
        out[i * 4:i * 4 + 4] = bytes((*cols[c], a)) if c < len(cols) else bytes((255, 0, 255, a))
    return w, h, bytes(out)


class TextureBank:
    """Decoded textures and materials from an unpacked gamedata/data folder."""

    def __init__(self, root):
        raw = open(os.path.join(root, "shaders.bin"), "rb").read()
        self.texels = open(os.path.join(root, "textures", "texels.bin"), "rb").read()
        self.palettes = open(os.path.join(root, "textures", "palettes.bin"), "rb").read()
        self.texs, self.pals, _, _ = load_index(raw)
        self.shaders = load_shaders(raw)

    def image(self, tex_index, pal_index, color0_transparent=False, pad=True):
        """PIL RGBA image, top-down (OBJ v = t / alloc_h). With pad, sized to the VRAM allocation."""
        from PIL import Image

        t = self.texs[tex_index]
        a, _ = self.pals[pal_index]
        # Some textures use more colors than their palette record holds; the DS then reads the palette memory
        # that follows (the next palettes in load order), so read past the record end instead of using filler.
        need = 2 * PALETTE_COLORS.get(t.fmt, 0)
        texel = lz10.decompress(self.texels[t.start:t.end])
        w, h, rgba = decode(t, texel, self.palettes[a:a + need], color0_transparent or t.sprite)
        im = Image.frombytes("RGBA", (w, h), rgba)
        if pad and (w, h) != (t.alloc_w, t.alloc_h):
            full = Image.new("RGBA", (t.alloc_w, t.alloc_h), (0, 0, 0, 0))
            full.paste(im, (0, 0))
            im = full
        return im.transpose(Image.FLIP_TOP_BOTTOM)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    root, dst = sys.argv[1], sys.argv[2]
    bank = TextureBank(root)
    os.makedirs(dst, exist_ok=True)
    n = 0
    for sid, frames in sorted(bank.shaders.items()):
        for s in frames:
            bank.image(s.texture, s.palette, pad=False).save(os.path.join(dst, f"shader_{sid:03d}_{s.frame}.png"))
            n += 1
    print(f"{n} material frames -> {dst}")


if __name__ == "__main__":
    main()
