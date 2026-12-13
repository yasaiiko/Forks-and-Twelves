# Entities and sprites

## `entities.bin` (decompressed)

`u16 count` (225) followed by 16-byte entity definitions:

| Type | Field | Description |
|---|---|---|
| u16 | `tile` | Sprite id. It is also the **shader id** of the sprite (see [textures](textures.md)) and the `type` byte of BSP things. 0 = not placeable |
| u16 | `a` | String id (inventory/description text, items only) |
| u16 | `b` | String id (items only) |
| u16 | `name` | String id in `strings/<lang>/EntityStrings` (null-separated table) |
| u16 | `long_name` | String id |
| u16 | `desc` | String id |
| u8 | `kind` | 2 monster, 3 NPC, 4 seal, 6 item, 7 decoration, 8 hazard (lava, fire), 9 monster stats (not placed), 10 breakable, 11 food/drink |
| u8 | `subtype` | Family (monsters: 0 orcs, 1 rats, 2 mimics, 3 spiders, 4 slimes, 5 shadows, 6 hounds, 7 trolls, 8 casters, 9 gargoyles, 10 assassins, 11 wraiths, 12 centipedes, 13 lava dweller, 16–21 unique) |
| u16 | `param` | Tier (0–2) for monsters; item id for items |

Examples: tile 17 = Orc Recruit (kind 2, family 0, tier 0), tile 69 = King Brahm (kind 3), tile 136 = Torchiere.

## Sprites

A sprite is the shader with the same id as the entity tile. Its frames are animation frames; sprite textures have
bit 7 set in the texture format byte (color 0 transparent). Monster sprites are 96×96, 256 colors, 10–11 frames:

| Frames | Content |
|---|---|
| 0–1 | Idle |
| 2–7 | Attack / pain / special poses (exact mapping not decoded yet) |
| 8 | Corpse |
| 9 | Petrified (grey, Medusa Scroll) |
| 10 | Extra pose (some families) |

Tiers of a family share the image with a different palette.

The engine draws sprites as Y-axis billboards at 0.5 game units per pixel, bottom-aligned on the floor of their
tile.

## `models.bin`

61 GX display lists (3D props: tables, chairs, anvils, doors…). They use `NORMAL`, so they were lit by the DS
hardware. All parse completely.

Non-sprite things are drawn from the shader bytecode of their tile id: `0x16 <a> 00 <alpha> <alpha> 00` sets the
polygon alpha (0x1F opaque, 0x10 for glass and ghosts), `0x17 <u16 shader>` selects the texture (shader 0 = none)
and `0x1C <model>` draws model `n` (`0xFF` = none); several `0x1C` compose one object (statue = base + figure,
potion = bottle + liquid). Other opcodes (`0x0B`, `0x16`, `0x18`, …) are not decoded yet (likely transforms and
animation).
