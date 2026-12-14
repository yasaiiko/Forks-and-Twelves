# Forks and Twelves

An open-source engine recreation of **Orcs & Elves** (Nintendo DS, 2007) for PC and other modern platforms, in the
spirit of OpenMW or the Doom source ports: a new engine that reads the data from **your own copy** of the game and
runs it with modern improvements (high resolution, widescreen, mouse and gamepad, single-screen UI).

> **This repository contains no original game data** (no ROM, textures, maps, sounds or text). You need a legal
> dump of your own cartridge. Unofficial fan project, not affiliated with id Software, Fountainhead Entertainment or
> Electronic Arts. *Orcs & Elves* is a trademark of its respective owners.

## Status

| Phase | Goal | Status |
|---|---|---|
| 0 | ROM extraction and decompression | ✅ Done |
| 1 | Map formats (render geometry, BSP, tiles), textures, materials | 🚧 Geometry and textures done |
| 2 | Entities, sprites and models | 🚧 Monsters, NPCs and items placed as sprites |
| 3 | Engine core: level loading, grid movement ✅; doors, transitions, saves ⏳ | 🚧 |
| 4 | Gameplay: turn-based combat, items, AI | ⏳ |
| 5 | Scripts, dialogue, quests and cutscenes | ⏳ |
| 6–8 | Audio, single-screen UI, remaster options | ⏳ |

Full plan with steps, substeps and tests: [docs/ROADMAP.md](docs/ROADMAP.md).

## Layout

```
tools/        Python utilities (stdlib; Pillow for PNG output) to extract and convert the ROM data
docs/formats/ File format specifications, as they get reverse engineered
engine/       Game engine (Godot 4.8)
tests/        Tool tests (python -m unittest discover tests)
```

## Quick start

Requirements: Python 3.10+ and, for image output, Pillow (`pip install pillow`).

```sh
# Unpack your ROM into gamedata/ (ignored by git)
python tools/unpack.py path/to/your/orcs_elves.nds gamedata

# Export a level as a textured OBJ (Blender, Godot...)
python tools/mapgeo.py gamedata/data/maps/map_m01 work/map_m01.obj gamedata/data

# Dump every material (texture + palette) to PNG
python tools/textures.py gamedata/data work/materials

# Convert all levels for the engine
python tools/export_level.py gamedata/data all gamedata/levels
```

Run the engine with [Godot 4.8](https://godotengine.org): open `engine/project.godot`, or

```sh
godot --path engine -- --map=map_m01
```

Remaster assets (optional, needs [realesrgan-ncnn-vulkan](https://github.com/xinntao/Real-ESRGAN/releases)):

```sh
python tools/remaster.py upscale gamedata/levels   # AI x4 textures and sprites, cached in gamedata/hd_cache
python tools/sounds.py gamedata/data/sounds gamedata/sounds   # extract the 292 sounds
# footsteps are the original ones; your own WAVs in gamedata/custom_sounds/footsteps replace them
python tools/sound_map.py gamedata                            # which sound the original plays for what
python tools/audio_remaster.py gamedata/sounds                # 48 kHz remastered, sweetened audio
python tools/foley.py gamedata/sounds/foley                   # effects the DS never had (shield block, stone)
python tools/ui_frame.py gamedata/levels gamedata/ui          # HUD wood-and-iron frame from the game's planks
python tools/strings.py gamedata/data gamedata/strings.json   # texts in the 6 original languages
```

Graphics presets: `--quality=low|medium|high|ultra` (default high). `--benchmark` prints the average FPS.

The engine starts in **Remaster** mode (dynamic torch/lava lights, player lantern, normal maps, SSAO, bloom,
HD textures when present). `--classic` shows the original DS look.

On Windows, `play.bat` opens the main menu; `play.bat <map>` jumps straight into a level (set `GODOT_EXE` if Godot is not in `C:\dev\godot`).

| Action | Keyboard | Gamepad (Xbox) |
|---|---|---|
| Look around (free; you move and attack toward where you look). Click in the window first to give it the mouse; `Esc` or switching windows gives it back | Mouse | — |
| Move / strafe | `W` `S` / `A` `D`, arrows | Left stick, D-pad, LB / RB |
| Turn | `Q` `E`, left / right | Right stick, D-pad left / right |
| Attack / interact (levers, notes, NPCs in front) | Left click, `Space`, `F` | A, RT |
| Block (parry heavy blows) | Right click, `C`, `Shift` | X |
| Wait a turn (recover stamina) | `Z`, `.` | B |
| Cast wand spell / change spell (Force, Fire, Lightning, Stun) | `G` / `T` | Y / left stick click |
| Health potion | `H` | LT |
| Switch weapon (sword, crossbow, hammer…) | `R` / `1`–`4` | Right stick click |
| Start / continue | `Enter` | A |
| Restart after death | `R` | A |
| Pause menu (settings, quit to title) | `Esc`, `P` | Start |
| Enchanted map (automap) | `M` | View |
| Inventory | `I`, `Tab` | — |
| Fullscreen / debug info | `F11` / `F3` | — |
Options: `--map=<name>`, `--tile=<row>,<col>`, `--facing=<0-3>`, `--data=<levels dir>`, `--screenshot=<png>`.

## Game specification

`docs/GAME_SPEC.md` lists every system, menu, item and monster of the original game and its state here. For the
original text itself (menus, help, items, every dialog in script order, six languages) run
`python tools/transcribe.py`; it writes to `gamedata/transcript/`, which stays on your machine.

## Tests

```sh
python -m unittest discover tests
godot --headless --path engine --script res://tests/run_tests.gd
```

Captures and other rendered checks: `python tools/capture.py -- --map=map_m02 --no-intro --screenshot=<png>`. The
window opens beyond every monitor, never takes keyboard focus and ignores real input, so it does not get in the
way of whoever is using the computer.

Tests that need game data are skipped when `gamedata/` is missing.

Tested version: `ORCS & ELVES`, game code `YOEP` (Europe, multi-language).

## Documentation

- [ROM contents](docs/formats/rom.md)
- [LZ10 compression](docs/formats/lz10.md)
- [Maps](docs/formats/maps.md)
- [Textures, palettes and materials](docs/formats/textures.md)
- [Entities and sprites](docs/formats/entities.md)
- [Remaster look](docs/remaster.md)
- [Sounds](docs/formats/sounds.md)
- [PC edition design](docs/DESIGN_PC.md)

## License

Code licensed under [GPL-3.0](LICENSE). The original game data remains the property of its authors.
