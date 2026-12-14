# Roadmap

The full plan to a complete, faithful and enhanced PC version of Orcs & Elves (DS). Every step has an ID, substeps,
a **test** that proves it is done, and a status. A step is only ✅ when its test passes and the test is committed.

**Status:** ✅ done · 🚧 in progress · ⏳ pending · 🔍 needs reverse engineering · ❌ blocked

## Ground rules

1. **No game data in git.** Tools read the user's ROM; tests skip cleanly when `gamedata/` is missing.
2. **Reverse engineer first, then reimplement.** Every format lands in `docs/formats/` with offsets and sources
   (ARM9 address of the routine it came from) before the engine depends on it.
3. **Fidelity before enhancement.** Rules, numbers and AI match the original. Enhancements are options, never
   changes to the default game logic.
4. **Every part is tested.** Tool tests (Python `unittest`), engine tests (Godot headless), and visual checks
   (reference screenshots kept locally, never committed).
5. **Small, verified steps.** One step = one commit when possible; `main` always works.

## Test infrastructure

| ID | Step | Test | Status |
|---|---|---|---|
| T1 | `tests/` with `unittest` for all tools; skips without `gamedata/` | `python -m unittest discover tests` passes | ✅ |
| T2 | Golden numbers per format (file counts, polygon counts, record counts, checksums of decoded output) | Golden test fails on any change | ✅ |
| T3 | Godot headless test runner (`engine/tests/`) | `godot --headless --script res://tests/run_tests.gd` exits 0 | ✅ |
| T4 | Screenshot harness: render fixed camera poses per level to `work/shots/` | Manual diff vs reference set | ⏳ |
| T5 | CI on GitHub Actions: lint + tests that need no game data | Green badge on README | ⏳ |

---

## Phase 0 — Extraction ✅

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 0.1 | NDS header + NitroFS | FNT walk, FAT, arm9/arm7 dump | 170 files extracted; header code `YOEP` | ✅ |
| 0.2 | LZ10 | Decompressor, batch unpack | 133 `.lz` files decompress to header size | ✅ |
| 0.3 | One-command unpack | `tools/unpack.py` | Fresh unpack equals previous unpack byte for byte | ✅ |

## Phase 1 — World data 🚧

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 1.1 | Render geometry | Chunk format; GX interpreter (scale/trans, quads, strips, VTX_10/16/XY/XZ/YZ/DIFF) | All 14 maps parse with 0 unknown commands; polygon counts match golden | ✅ |
| 1.2 | Material bindings | Patch offsets → shader per polygon | 0 polygons without material | ✅ |
| 1.3 | Textures | Formats 1/2/3/4/6; padding to VRAM size; bottom-up storage | 431 textures decode; sizes match `decompressed_size` | ✅ |
| 1.4 | Texture formats 5 (4×4) and 7 (direct) | Implement if used by models/UI | Any texture of that format decodes without magenta | ⏳ |
| 1.5 | Materials (shaders) | Record format from `LoadShaders`; frame list | 939 records end exactly at EOF | ✅ |
| 1.6 | Material animation | 🔍 decode `anim[n]` (scrolling water/lava, flicker, frame cycling) | Lava/water in `map_lava` animate like the original (side-by-side video) | 🔍 |
| 1.7 | Polygon attributes | Alpha, culling, fog flag, color-0 transparency from `POLYGON_ATTR`/`TEXIMAGE_PARAM` | Grates/railings show holes; no missing faces | ⏳ |
| 1.8 | BSP: nodes, lines, things | Done for layout; 🔍 line texture/flag meaning | Leaf line ranges cover all lines exactly once | ✅ |
| 1.9 | Tile grid | 4-bit grid; values 0 floor, 5 wall, 1/2 🔍 (props / doors?) | Every floor polygon lies over a non-wall tile | 🚧 |
| 1.10 | Per-tile tables (2 × 1024 bytes) | 🔍 heights? floor/ceiling materials? | Values correlate with geometry heights | 🔍 |
| 1.11 | `.light` files (3072 bytes) | 🔍 32×32×3 RGB? | Applying it reproduces in-game shading | 🔍 |
| 1.12 | BSP header | Player start + facing ✅; 🔍 fog/sky colors, music id | Spawn tile is floor in all levels | 🚧 |
| 1.13 | Level exporter | `tools/export_level.py` → `level.json` + PNGs | All 14 levels export; triangle counts golden | ✅ |

## Phase 2 — Entities, models and sprites ⏳

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 2.1 | `models.bin` | 61 GX lists ✅; thing → models via shader bytecode (`0x17`/`0x1C`) ✅; 🔍 transform opcodes | Props appear in place in every level | 🚧 |
| 2.2 | `entities.bin` | Defs: tile, names, kind, family, tier ✅; 🔍 stats and model link (ARM9 `EntityDefManager.cpp`) | Every BSP thing type resolves to a def | 🚧 |
| 2.3 | Thing placement | Map things → entity defs and sprites ✅; 3D props, facing, flags ⏳ | Things appear where the original shows them (screenshot compare) | 🚧 |
| 2.4 | Sprite animation | All frames exported; idle loop ✅; 🔍 frame meaning for attack/hurt | Each monster plays all states in the viewer | 🚧 |
| 2.5 | Particles | `emitters.bin` 🔍 | Torches, spells, blood match the original | 🔍 |
| 2.6 | UI graphics | `images/UI_*` shapes + palettes | All UI shapes export to PNG atlas | ⏳ |
| 2.7 | Font | `uifont.bin` widths + font texture | Text renders with correct kerning | ⏳ |

## Phase 3 — Engine core (Godot 4) 🚧

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 3.1 | Project skeleton | `engine/`, data path config, error screen when data missing | Runs headless; clean error without data | ✅ |
| 3.2 | Level loader | `level.json` → ArrayMesh per material, vertex colors, textures (nearest filter) | Triangle count in scene = JSON count | ✅ |
| 3.3 | Grid movement | Step forward/back/strafe, 90° turns, tweened, input buffering | Unit test: walls/props block; 4 turns = identity | ✅ |
| 3.4 | Camera | Eye height over per-tile floor ✅, real spawn ✅; FOV option, head bob ⏳ | Screenshot at spawn matches reference pose | 🚧 |
| 3.5 | Doors and switches | Doors drawn on their BSP line, block until pushed, slide open ✅; script locks (EV_LOCK/UNLOCK) and script opening (op 16) ✅; keys, closing ⏳ | Door tile blocks when closed, passes when open | 🚧 |
| 3.6 | Level transitions | Real exits from `EV_CHANGEMAP` with destination tile and facing ✅ | Walk m01 exit → m02 loads at the right spawn | ✅ |
| 3.7 | Save/load | Full state serialization, multiple slots | Save → load → identical state hash | ⏳ |
| 3.8 | Settings | Resolution, FOV, vsync, frame cap, key/pad rebinding, language | Settings persist across restarts | ⏳ |

## Phase 4 — Gameplay rules ⏳

All numbers come from the ARM9 code / entity data, not from guesses.

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 4.1 | Turn system | Player action → monsters act; Haste = 2 actions | Scripted scenario: order of actions matches original log | ⏳ |
| 4.2 | Player stats | Health, armor durability, strength, accuracy, defense | Stat screen values equal original at the same save point | ⏳ |
| 4.3 | Melee combat | Hit chance, crits, damage, knockback (Ring of Force, War Hammer). Monster stats are not in entities.bin (defs of kind 9 carry only family/tier) nor in an obvious ARM9 data table: next step is the combat routine itself | 10k-roll statistical test vs extracted formulas | 🔍 |
| 4.4 | Ranged combat | Crossbows and bows shoot down a line (6 tiles), use bolts ✅; knockback ⏳ | Ammo consumption and damage tests | 🚧 |
| 4.5 | Wand Ellon | Energy pool, regen while stowed ✅; power near magic sources, shared pool with War Hammer ⏳ | Energy curve test per turn | 🚧 |
| 4.6 | Spells | Force (area + knockback), Fire (area), Lightning (range 6), Stun; damage 10-20 and best-against families from the original help texts ✅; costs provisional | One test per spell | 🚧 |
| 4.7 | Monster AI | Chase, flee (Intimidation), ranged, summoners (Centipede Hatcher, Necromancer) | Behavior tests in `map_test` | 🔍 |
| 4.8 | Status effects | Drunk (ales), poison, fear, stone (Medusa Scroll), buffs with durations | Duration/stacking tests | ⏳ |
| 4.9 | Items and inventory | Pick up, script gifts, weapons switch, best armor worn, ring effects from item texts ✅; limits, selling ⏳ | Inventory round-trip tests | 🚧 |
| 4.10 | Bartering (Gaya) | Prices, stock | Trade table equals original | 🔍 |
| 4.11 | Chests, barricades, secrets | Sword breaks barricades/chests; Mimics | Each interaction tested in a fixture level | ⏳ |
| 4.12 | Automap | Enchanted map with fog of war, walls, doors, exits, player arrow ✅; markers ⏳ | Map reveals tiles as visited | 🚧 |

## Phase 5 — Story, scripts and dialogue ⏳

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 5.1 | Strings | All 19 tables in 6 languages (`tools/strings.py`) ✅; map texts, dialogs, wand chats, area names, HUD labels and item names follow the chosen language ✅ | Every string id resolves in every language | 🚧 |
| 5.2 | Map event table | Event tiles and exact command blocks ✅ (golden test); per-command trigger mask 🔍 | All events listed per map with tile + script | ✅ |
| 5.3 | Script VM | 120 opcode names ✅; direction-aware enter/leave/use triggers ✅; exits, messages, dialogs, TRIGGER, show/hide, wake, locks, door opening, sounds, shakes ✅; cinematics, items, state changes, GOTO ⏳ | Each opcode has a unit test | 🚧 |
| 5.4 | Dialogue UI | Portraits, choices, Ellon's wand chats (`WandChats`) | Intro dialogue plays identically | ⏳ |
| 5.5 | Quests / journal | Quest log, Nestri's diary entries | Journal matches original after each quest | ⏳ |
| 5.6 | Cutscenes | Scripted camera, non-forced dialogs in cinematics | Intro and ending play through | ⏳ |

## Phase 6 — Audio ⏳

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 6.1 | `sounds/headers.bin` | Index decoded ✅ ([sounds](formats/sounds.md)); 🔍 flags/group fields | Every entry decodes to a WAV of plausible length | ✅ |
| 6.2 | Sample decoding + remaster | DS IMA-ADPCM ✅; 48 kHz remaster chain ✅ | 292 files decode; loudness targets met | ✅ |
| 6.3 | Music | Streamed ADPCM tracks ✅; per-level assignment provisional 🔍 | Level music plays and loops seamlessly | 🚧 |
| 6.4 | Sound events | playSound call sites mapped partly ✅; combat roles provisional; 3D audio + reverb ✅ | Each gameplay event triggers its sound | 🚧 |

## Phase 7 — UI and presentation ⏳

| ID | Step | Substeps | Test | Status |
|---|---|---|---|---|
| 7.1 | Single-screen HUD | Bronze-framed vitals, compass, fading log, banners, vignette ✅; quick slots ⏳ | Playable at 16:9 and 21:9 without overlap | 🚧 |
| 7.2 | Menus | Main menu (`map_menu` 3D background), pause, options, inventory, stats | Every menu reachable with keyboard, mouse and gamepad | ⏳ |
| 7.3 | Touch-screen replacements | Mouse look-to-select, click-to-attack, minimap | All touch-only actions possible with pad | ⏳ |
| 7.4 | Localization + typography | IM Fell English everywhere (OFL, old-print look) ✅; game texts in 6 languages, OS language by default, pause-menu switch, HUD/title/pause labels from the game's own tables ✅ | Screens fit in German (longest strings) | 🚧 |

## Phase 8 — Remaster options ⏳

| ID | Step | Test | Status |
|---|---|---|---|
| 8.1 | AI-upscaled textures and sprites: walls Real-ESRGAN x4plus with seamless 3×3 tiling; sprites "variant 10" (x4plus per frame → original DS palette → HD-2D self-lighting → dark outline), chosen by the project owner out of 10 candidates; `--classic` keeps originals | Before/after screenshots; seam test on tiling walls; style unit test | 🚧 |
| 8.2 | Smooth movement + free mouse look (optional, grid logic unchanged) | Turn-based rules unaffected (4.x tests still pass) | ⏳ |
| 8.3 | Dynamic lighting: torch/lava/fire lights with flicker, particle flames and embers, dust, volumetric fog, SDFGI (ultra), real normals + tangents, PBR roughness/AO/metal, emissive lava, ACES; quality presets low…ultra | ~55 fps on Intel iGPU at high (`--benchmark`) | 🚧 |
| 8.4 | Quality of life: auto-map markers, quick save, difficulty options | Original difficulty remains the default | ⏳ |
| 8.5 | Builds: Windows, Linux, Steam Deck, Android | Each build boots to the main menu with user data | ⏳ |

---

## Phase 9 — PC edition mechanics ⏳

Design: [DESIGN_PC.md](DESIGN_PC.md). Opt-in over the Original ruleset.

| ID | Step | Test | Status |
|---|---|---|---|
| 9.1 | Facing and flanking damage — sneak attacks on unaware monsters ×3 ✅; side/back flanking ⏳ | Unit tests for side/back multipliers | 🚧 |
| 9.2 | Stamina, block, parry | Turn-sequence tests | ✅ |
| 9.3 | Telegraphed heavy attacks (trolls, gargoyles, lava dweller, bosses) | Wind-up visible one turn before the hit | ✅ |
| 9.4 | Family behaviors (swarm, web, invisibility, split, summon, flank, phase) | One behavior test per family | ⏳ |
| 9.5 | Noise, light and stealth, sneak attacks | Sleeping monster stays asleep when sneaking | ⏳ |
| 9.6 | Elite affixes | Affix effects tested | ⏳ |
| 9.7 | XP, perks, three skill trees | Save/load keeps progression | ⏳ |
| 9.8 | Forge upgrades and loot affixes | Upgrade math tests | ⏳ |
| 9.9 | Difficulty modes incl. Ironbeard permadeath | Save deleted on death in Ironbeard | ⏳ |
| 9.10 | New Game+, Deep Mines, daily seed | Same seed = same run | ⏳ |
| 9.11 | Mouse click-to-move/attack, rebinding, auto-map, quick save | Playable with mouse only | ⏳ |

## Levels

Columns follow the phases: G geometry · T textures · M material animation · B BSP/tiles · E entities · S scripts/events ·
X strings · P playable start to end.

| Map | G | T | M | B | E | S | X | P |
|---|---|---|---|---|---|---|---|---|
| `map_test` (dev test room) | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | — | ⏳ |
| `map_menu` (main menu backdrop) | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | — | ⏳ |
| `map_m01` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m02` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m03` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m04` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m05` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m06` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m07` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_m08` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_hub` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_forge` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_lava` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |
| `map_bug` | ✅ | ✅ | 🔍 | 🚧 | ⏳ | 🔍 | ⏳ | ⏳ |

Per-level test: load, walk every reachable tile (flood fill from spawn), trigger every event, finish the level.

## Characters and entities

Names come from `EntityStrings`. Columns: D entity def decoded · V visuals (model/sprite, animations) · A AI /
behavior · C combat numbers · T tested.

| Group | Entities | D | V | A | C | T |
|---|---|---|---|---|---|---|
| Player | Elli (player), the wand Ellon (companion, dialogue) | 🚧 | 🚧 | — | ⏳ | ⏳ |
| NPCs | King Brahm, Gaya (barter), Nestri (diary), other dwarves | 🚧 | 🚧 | ⏳ | — | ⏳ |
| Orcs | Orc Recruit, Orc Raider, Orc Berserker | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Rats | Ratling, Rat, Prowler | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Mimics | Mimic, Oak Mimic, Scarlet Mimic | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Spiders | Weaver, Recluse, Widow | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Slimes | Slime, Big Slime, Great Slime | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Shadows | Shadow, Phantom, Penumbra | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Hounds | Worg Pup, Warhound, Cerebus | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Trolls | Troll, Crusher, Shaker | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Casters | Vaettir Drone, Conjurer, Necromancer | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Gargoyles | Gargoyle, Guardian, Sentinel | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Assassins | Tracker, Stalker, Assassin | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Wraiths | Wraith, Void Wraith, Dread Wraith | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Centipedes | Centipede, Centipede Hatcher, Centipede Hatchlings | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Others | Lava Dweller, Filch, Flopsie | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |
| Bosses | Bruul, Sonya, Kai'Laria, Vaettir | 🚧 | 🚧 | ⏳ | ⏳ | ⏳ |

Per-entity test: spawn in `map_test`, check stats against the def, run each AI state, kill it, check drops.

## Items

| Group | Items | Data | Effect | Test |
|---|---|---|---|---|
| Melee | Sword, Flaming Sword, Vorpal Sword, War Hammer (Abraxas) | 🔍 | ⏳ | ⏳ |
| Ranged | Crossbow, Heavy Crossbow, War Bow, bolts | 🔍 | ⏳ | ⏳ |
| Magic | Wand Ellon + spells, Phoenix Eggs, Medusa Scroll, Dragon's Breath | 🔍 | ⏳ | ⏳ |
| Rings | Strength, Accuracy, Defense, Regeneration, Force, Fortitude, Intimidation, Sarbok's Ring, Family Ring | 🔍 | ⏳ | ⏳ |
| Armor | Leather, Chainmail, Elven Mail, Dragonscale, Armor Kit | 🔍 | ⏳ | ⏳ |
| Drinks | Elven Ale, Dwarven Ale, Sarbok's Brew, Champion's Brew | 🔍 | ⏳ | ⏳ |
| Potions | Health, Large Health, Strength, Accuracy, Defense, Haste, Remedy, Troll's Blood | 🔍 | ⏳ | ⏳ |
| Quest | Black Widow Stone, Alexander's Heart, Dragon's Eye, keys | 🔍 | ⏳ | ⏳ |

Per-item test: effect, duration and stacking against the values written in the item text and the item data.

## Milestones

| Milestone | Contents | Status |
|---|---|---|
| M1 Walkable world | Phases 0–1 + 3.1–3.4: walk every level in Godot | ✅ |
| M2 Living world | Phase 2 + doors/transitions: monsters and items in place | 🚧 |
| M3 Playable dungeon | Phase 4 on `map_m01`: fight, loot, die, save | 🚧 Campaign of 11 levels playable: title, fight, loot, die, level progression (provisional numbers, no saves yet) |
| M4 Full campaign | Phases 4–6 on every level, start to credits | ⏳ |
| M5 Remaster 1.0 | Phases 7–8, builds for all platforms | ⏳ |
