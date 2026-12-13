# Textures, palettes and materials

Implementation: [`tools/textures.py`](../../tools/textures.py). Reverse engineered from `LoadShaders`
(`TextureMappings.cpp`, ARM9 `0x02062B04`).

## `shaders.bin` (decompressed)

| Section | Format |
|---|---|
| Header | `u32 num_palettes (384), u32 num_textures (431), u32 num_models (61), u32 num_shaders (939)` |
| Textures | `num_textures` × 11 bytes (below) |
| Palettes | `num_palettes` × u32: end offset of each palette in `palettes.bin` |
| Models | `num_models` × u32: end offset of each model in `models.bin` |
| Shaders | `num_shaders` variable-size records (below) |

### Texture record (11 bytes)

| Byte | Description |
|---|---|
| 0 | Bits 0–3: DS format (1 A3I5, 2 4-color, 3 16-color, 4 256-color, 5 4×4 compressed, 6 A5I3, 7 direct). Bit 7: sprite texture, color 0 is transparent (172 textures, all 256-color or A5I3) |
| 1 | log2(allocated width / 8) (the `TEXIMAGE_PARAM` size field) |
| 2 | log2(allocated height / 8) |
| 3 | Real width (0 = 256) |
| 4 | Real height (0 = 256) |
| 5–8 | u32: end offset of the block in `texels.bin` |
| 9–10 | u16: decompressed size |

### Shader record (material)

| Type | Description |
|---|---|
| u8 | Flags (bit 7 is moved to an internal flag and cleared) |
| u16 | `id << 4 \| frame`: shader id (referenced by maps) and animation frame |
| u16 | Palette index |
| u16 | Texture index |
| u8 | `n` |
| u8[n] | Animation data (not decoded yet) |

The engine builds a lookup table `id → first record with frame 0` (up to 1024 ids).

## `texels.bin`

One [LZ10](lz10.md) block per texture, concatenated without alignment. Images are stored bottom-up (row 0 is the
bottom of the picture, so OBJ `v = t / allocated_height`).

## `palettes.bin` (decompressed)

Consecutive RGB555 colors; boundaries come from the palette table in `shaders.bin`.

## `models.bin` (decompressed)

61 GX display lists (sprites and models), bounded by the model table in `shaders.bin`.
