# ROM contents

16 MiB ROM, title `ORCS & ELVES`, game code `YOEP`, maker `69` (Electronic Arts).
No overlays: all code lives in `arm9.bin` (~460 KB, uncompressed, ARM mode, loaded at `0x02000000`). It keeps debug
strings with source file names (`Game.cpp`, `Entity.cpp`, `EntityDefManager.cpp`, `Applet.cpp`,
`TextureMappings.cpp`…): this is id Software / Fountainhead's mobile RPG engine, the same family as *Doom RPG* and
*Wolfenstein RPG*.

The NitroFS file system holds 170 files. `.lz` = [LZ10](lz10.md) compressed.

## Root

| File | Description |
|---|---|
| `entities.bin.lz` | Entity definitions (monsters, items…) |
| `shaders.bin.lz` | Texture, palette and model index + material table ([textures](textures.md)) |
| `emitters.bin` | Particle emitters |
| `sintable.bin.lz` | Precomputed sine table |
| `uifont.bin` | UI font glyph widths |

## `maps/`

13 levels: `map_m01`…`map_m08`, `map_hub`, `map_forge`, `map_lava`, `map_bug`, `map_menu` and `map_test`
(a tiny test level). Each one has three files:

| File | Description |
|---|---|
| `map_X.lz` | 3D render geometry: DS GX display lists ([maps](maps.md)) |
| `map_X.bsp` | BSP, walls, placed objects, events and tile map ([maps](maps.md)) |
| `map_X.light` | Lighting; always 3072 bytes |

## `textures/`

| File | Description |
|---|---|
| `models.bin.lz` | Models / sprites (GX display lists) |
| `palettes.bin.lz` | RGB555 palettes |
| `texels.bin` | 431 textures, each one LZ10 compressed |

## `images/`

`UI_Shapes.bin` + `UI_Shape_Offset.bin` and `UI_Palettes.bin` + `UI_Palette_Offset.bin`: 2D UI graphics.

## `sounds/`

`headers.bin` (index) and `data.bin` (~4 MB of samples).

## `strings/<Language>/`

Languages: Dutch, English, French, German, Italian, Spanish. Per language: `CodeStrings`, `EntityStrings`,
`MenuStrings`, `MiscLoot`, `WandChats` and one file per map (`map_X.bin.lz`). Latin-1 text.
