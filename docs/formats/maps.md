# Maps

Each level `map_X` has three files. World coordinates: 0–2048 on X and Y (32×32 tiles of 64 units), Z up.

## `map_X` (from `map_X.lz`): render geometry

A sequence of chunks, roughly one per BSP leaf:

| Type | Field | Description |
|---|---|---|
| u32 | `header_size` | `12 + 12 * n` |
| u32 | `list_size` | Display list size in bytes |
| u32 | `n` | Number of material bindings |
| n × 3·u32 | `teximage_off, pltt_off, shader_id` | Offsets, inside the list, of the `TEXIMAGE_PARAM` and `PLTT_BASE` arguments the engine patches at load time, and the material ([textures](textures.md)) |
| bytes | `list` | Packed DS GX commands |

The list uses `MTX_SCALE` (×64) + `MTX_TRANS` (chunk origin), then `POLYGON_ATTR`, `BEGIN_VTXS` (quads and
triangles), `COLOR`, `TEXCOORD`, `VTX_10`/`VTX_16`/`VTX_XY`… Final position = `(v + trans) * scale`.

Patching (ARM9 `0x020467B4`): `teximage = (teximage & 0xFFFF0000) | (texture_vram_addr >> 3)` and
`pltt = palette_vram_value`, so the size, format, repeat and color-0-transparent bits stored in the list are kept.
Texture coordinates are in texels of the VRAM allocation size.

All 13 maps parse completely with no unknown commands (162 polygons in `map_test`, 13,824 in `map_m04`).
Implementation: [`tools/gx.py`](../../tools/gx.py) and [`tools/mapgeo.py`](../../tools/mapgeo.py).

## `map_X.bsp`: logic, collision and objects

Coordinates in bytes: one unit = 8 world units (one tile = 8). Little-endian.

| Offset | Type | Description |
|---|---|---|
| 0x00 | 7 bytes | Unknown (`07 xx 23 d6 46 yy 00`) |
| 0x07 | u8[3] | RGB color (floor / fog?) |
| 0x0A | u8[3] | RGB color (ceiling?) |
| 0x0D | 4 bytes | Unknown |
| 0x11 | u16 | **Player start** tile index (`row * 32 + col`); 0 in `map_menu` |
| 0x13 | u8 | **Player start facing**: 0 west, 1 east, 2 north, 3 south (inferred from all 13 levels) |
| 0x14 | 5 bytes | Unknown |
| 0x19 | u16 + n × 10 | **BSP nodes** |
| … | u16 + n × 10 | **Lines** (walls) |
| … | u16 n_things, u16 n_decorations | Counts |
| … | n_things × 6 | **Things** (placed objects) |
| … | n_decorations × 7 | **Decorations** with height: `x y z type u16 flags u8 extra` (wall/ceiling mounted) |
| … | u32 + n × 8 | Events (two u32 per entry; 7 in `map_m01`, 35 in `map_lava`) — 🔍 meaning |
| … | variable | String / reference tables and 9-byte script bytecode (opcodes < 0x22) — 🔍 (read order traced in `beginLoadMap`, ARM9 `0x02042B9C`–`0x02043D2C`) |
| end − 2560 | 512 bytes | **Tile map** 32×32, 4 bits per tile (low nibble first); `0` = walkable |
| end − 2048 | 1024 bytes | Per-tile value (unknown; constant in `map_test`) |
| end − 1024 | 1024 bytes | Per-tile value (unknown; constant in `map_test`) |

### Node (10 bytes)

| Byte | Description |
|---|---|
| 0–3 | Bounding box: `x1 y1 x2 y2` |
| 4 | Type: `0` leaf, `1` split on X, `2` split on Y |
| 5 | Split coordinate |
| 6–7 | u16: child A (node) / first line (leaf) |
| 8–9 | u16: child B (node) / line count (leaf) |

### Line (10 bytes)

| Byte | Description |
|---|---|
| 0–3 | `x1 y1 x2 y2` |
| 4–5 | Texture(s) |
| 6–9 | Flags; bits `0x08 0x10 0x20 0x40` of byte 7 give the facing direction |

### Thing (6 bytes)

| Byte | Description |
|---|---|
| 0–1 | `x y` (tile center: `8·n + 4`) |
| 2 | Sprite / entity tile id ([entities](entities.md)) |
| 3 | Flags |
| 4–5 | u16 parameter (script tag?) |
