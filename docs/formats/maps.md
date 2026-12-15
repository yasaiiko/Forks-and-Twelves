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
| … | u32 + n × 8 | Unknown 8-byte records (7 in `map_m01`, 35 in `map_lava`) |
| … | u16 n + n × u16 | Tiles that have an event (`row * 32 + col`) |
| … | n × u32 | Per event tile: bits 0–7 id, bits 8–19 first command × 2, bits 20–30 command count, bit 31 flag |
| … | u16 + n × 9 | **Script commands**: byte 0 = opcode, bytes 1–8 = arguments |

Read order traced in `beginLoadMap` (ARM9 `0x02042B9C`–`0x02043D2C`). The whole file parses exactly up to the
tile map in every level.

## Scripts

An event runs `count` commands from `first command` (the blocks cover every command exactly once in every level).
Each command carries its own trigger mask, one bit per direction (1 = moving/facing south, 2 = west, 4 = north,
8 = east; verified on every single-direction command):

| Bits | Trigger |
|---|---|
| byte 5, bits 4–7 | Entering the tile moving in that direction |
| byte 5, bits 0–3 | Leaving the tile in that direction (most level exits: step onto the stairs, then out) |
| byte 6, bits 4–7 | Using the tile while facing that direction (walls, levers, NPCs) |
| all zero | Only run when called by another command (`EV_TRIGGER`, not decoded yet) | Opcode names come from the
interpreter's 120-case jump table (ARM9 `0x0204E5B8`), listed in `tools/export_level.py` (`OPCODES`). Decoded so far:

| Opcode | Name | Arguments |
|---|---|---|
| 2 | `EV_CHANGEMAP` | target level, destination tile `a1 \| (a2 & 3) << 8`, arrival facing `a2 >> 2` (header coding) |
| 112 | `EV_TRIGGERIF` | column, row, condition (condition not decoded yet) |
| 4, 24, 40 | `EV_MESSAGE`, `EV_FORCEMESSAGE`, `EV_NOTE` | map string index |
| 8 | `EV_DIALOG` | speaker, ?, map string index |
| 6, 15–17 | `EV_*LINE` | u16 BSP line index (doors and moving walls) |
| 12–14 | `EV_LOCK` / `EV_UNLOCK` / `EV_TOGGLELOCK` | u16 line index |
| 42 | `EV_PLAYSOUND` | sound record (music records set the level music) |
| 7 / 103, 18 | `EV_SHOW`, `EV_HIDE` | entity index (placed things in level order) |
| 45 | `EV_WAKEMONSTER` | entity index |
| 26 / 74 | `EV_GIVEITEM` / `EV_TAKEITEM` | item subtype, item id, amount (entity defs of kind 6/11: 3:2 = crossbow bolts, 1:4 = crossbow, 7:3 = dragonscale armor, 8:x = quest items) |
| 3 | `EV_TRIGGER` | column, row: runs that tile's events (all commands, including mask-0 subroutines) |
| 19 / 11 / 20 | `EV_CHANGESTATE` | column, row of a tile: 19 advances its state, 11 sets it to a2, 20 steps it back (20 inferred) |
| 46 | `EV_LERPFLAT` | flat, height (game units), u16 duration ms. Flat 0 = water (map_m02 drains 18 → 14 → 10 → 0); flat 1 (lava levels, 64–128) not mapped yet |
| 1 | `EV_GOTO` | column, row, facing (header coding): teleports the player, usually right after `EV_ENDCINEMATIC` (119 of 124 targets are open tiles) |
| 38 | `EV_REQITEM` | item subtype, item id: the rest of the block runs only if the player carries it (Jem's ring, Dwarven Ale) |
| 28 | `EV_ABORTMOVE` | none: entering from a direction in the enter mask is refused and the player steps back |
| 10 | `EV_PASSWORD` | map string index of the rune code (digits 1-4, e.g. "2311"); the rest of the block waits for it. Clues write the same code with characters 0x81-0x84, the four runes of the lock texture (shader 440) |
| 59 | (fire portal) | level (11 = Dragon's Lair), column, row, facing: the destination is the matching portal; run when the player steps into the Fire Portal object (the command has no enter mask) |
| 84 | `EV_AWARDSECRET` | none used (secret found) |
| 83 | `EV_CRYSTALHEAL` | none (full heal) |
| 85 | `EV_STEALGOLD` | u16 amount |
| 81 | `EV_GIVERELIQUARYLOOT` | a0 amount?, a1 loot kind? (provisional: engine gives a0 gold) |
| 87 | `EV_DAMAGEENTITY` | u16 damage, u16 entity index (0xFFFF = not a placed entity) |

Doors are not part of the render geometry: they are BSP lines (flag byte `0x05`, or referenced by `EV_*LINE` /
lock commands) drawn at runtime with shader `257 + line texture byte` (door textures, shaders 273–283), crossing
the middle of a walkable tile.

Tile (0, 0) is always solid and holds the level's start-up script. Level exits (`EV_CHANGEMAP`) give the campaign
graph: each main level has one exit forward and one back, landing next to the matching exit of the neighbor level:
m01 (0) ↔ m02 (1) ↔ m03 (2) ↔ m04 (5) ↔ m05 (6) ↔ forge (7) ↔ m06 (8) ↔ m07 (9) ↔ m08 (10); the hub (3/4), lava
(11) and burrows are side areas.
Tile values are bit fields: bit 2 (`4`) = solid (5 and 7 are walls). 0 is open; 1 marks tiles that hold wall lines
(pillars, chamfered corners, diagonal walls, counters: no monster in any level starts on one); 2 holds exits and
doorways. See *Collision*. Map strings: `strings/<lang>/map_X.bin`, null-separated; `-` marks hyphenation points, `--` a real hyphen, `|` a
line break.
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
| 3 | Flags: `0x10` = hidden until a script shows it |
| 4–5 | u16 parameter (script tag?) |

### Tile states

Byte 7 of every command (`args[6]`) is the tile state it belongs to: 0 = state 0, `1 << (n - 1)` = state n. A tile
event only runs the commands of its tile's current state, read when the event starts; `EV_CHANGESTATE` moves tiles
between states. This is how levers jam after one pull and how a counter tile says "2 more levers to go!", then
"1 more lever to go!" (map_m02). 285 of 286 op-19 targets are tiles with events, 242 of them the tile itself.

### Open: `EV_LERPBLOCK` (ops 73, 97; moving walls, crushers, secret walls)

`a0 | a1 << 8`: the low 10 bits are a tile index (`column * 32 + row`), usually next to the event's tile (67 of
163 within two tiles); the tile is already open in the grid (119 of 163). The high 6 bits (11-50) and a2
(0x51-0x53, 0xA3-0xAF) are not entity indices; they may be a height and a duration. Not implemented: guessing
which tiles a block closes could cut the campaign path.

### Collision

The grid alone lets the player walk through pillars and diagonal corners. The original also collides with BSP
lines: a step between two tiles is blocked when a line crosses the segment joining the tile centres (touching only
a line end does not count). Lines with bit 3 of flag byte 2 (`8`) do not block: they frame exits and doorways (their
flag byte 1, 8/16/32/64, names the tile edge). Doors are handled by the door logic. Open tiles with a diagonal wall
within 12 units of their centre cannot be entered either (beside a 45-degree corner chamfer, at 22.6, you can stand: the
engine shifts the camera away from it), unless closing one would cut off part of the level (some corridor bends are the only way through,
map_m02 (27, 26)) or it holds a script event; closing repeats until stable so no dead end is left. The engine
also lets the player out of any tile with no allowed step (teleports, arrivals, old saves). Some columns have no BSP
lines at all, only level geometry (map_m01 (6, 8) and (9, 8), map_m03 (16, 4), several in the hub, lava and m08): a
walkable tile whose centre is surrounded in all 8
compass sectors by vertical faces at least 48 units tall, within 20 units, and also by the mesh outline cut at body
height (18 or 26 units above the floor, at least 7 of 8 compass sectors within 28 units) is closed (rock hanging above body height does not count; never where that cuts off part of the level, nor the spawn tile or a tile with a script event).

The level mesh adds three more rules (`tools/collision.py`), none of which may cut off part of the level, close a
tile with a script event, the spawn tile or a tile holding a pick-up: a tile whose centre stands within 12 units of
a wall rising more than a tile above its floor is inside that wall (closed); a step between two tiles is blocked
when the line between their centres crosses a vertical face covering body height (16-44 units above the floor), measured again between the points where the
player really stands, because a chamfer ends at the middle of the tile edge and the plain test lets you slip behind it
(kept only where plain floor, an event or a pick-up hangs on it); corner tiles without floor are closed;
and floors more than 40 units apart cannot be walked between (map_m01 (10, 3) is the top of a brick block, not a
step). The lava caverns keep their steps: their floors move by script. `tools/collision.py` writes
`move_block` per tile (bit i = engine direction i: 0 N, 1 E, 2 S, 3 W); a test checks that every campaign exit the
plain grid reaches stays reachable.

