<p align="center">
  <img src="docs/img/logo.png" alt="Forks & Twelves" width="760">
</p>

<p align="center">
  <b>A free, open-source PC remaster engine for <i>Orcs &amp; Elves</i> (Nintendo DS, 2007).</b><br>
  Bring your own copy of the game. Play it in high resolution, with real lighting, mouse, keyboard and gamepad.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-8b1a1a?style=flat-square"></a>
  <img alt="Godot 4.8" src="https://img.shields.io/badge/engine-Godot%204.8-478cbf?style=flat-square&logo=godotengine&logoColor=white">
  <img alt="Platform: Windows" src="https://img.shields.io/badge/platform-Windows-3a3a3a?style=flat-square&logo=windows&logoColor=white">
  <img alt="Status: level 1 playable" src="https://img.shields.io/badge/status-level%201%20playable-b8860b?style=flat-square">
  <img alt="No game data included" src="https://img.shields.io/badge/game%20data-not%20included-555?style=flat-square">
</p>

---

**Forks and Twelves** is to *Orcs & Elves* what OpenMW is to Morrowind or the Doom source ports are to Doom: a new
engine that reads the data from **your own cartridge dump** and runs the original game on a modern PC, rebuilt
from the reverse-engineered map, script, sprite and sound formats. Nothing from the original game is in this
repository.

> [!IMPORTANT]
> **This repository contains no original game data** (no ROM, textures, maps, sounds or text). You need a legal
> dump of your own cartridge. Unofficial, non-commercial fan project, not affiliated with id Software, Fountainhead
> Entertainment or Electronic Arts. *Orcs & Elves* is a trademark of its respective owners.

## ✦ What you get

| | |
|---|---|
| **The original game, read from your ROM** | Levels, BSP collision, map scripts (dialogs, cutscenes, rune locks, levers, portals), monsters, items and texts in the six original languages, interpreted as the DS does. |
| **A remaster look** | Dynamic torch and lava light with shadows, normal-mapped HD textures and sprites (AI x4 upscaling, optional), SSAO, bloom, volumetric fog. `--classic` shows the DS look. |
| **Made for PC** | Free mouse look, keyboard and Xbox gamepad, 60 fps, widescreen, single-screen HUD with the original art redrawn in HD, a tool belt and Gaya's store made for the mouse. |
| **Save anywhere** | Quick save / load with `F5` / `F9`, five slots from the pause menu, plus the level-start autosave. A save keeps the level exactly as you left it. |
| **The original sound, cleaned up** | Every effect and track from the cartridge, remastered to 48 kHz with the original volumes; monster voices, the level-up fanfare, Ellon's quips. |
| **Faithful details** | Dialog styles and sounds per speaker, the intro ghost walking off through the door, chests bursting into loot, roasts turning on their spit, dormant and burning Fire Portals. |

## ✦ Status

Level 1 (Entrance Hall) and the Dragon's Lair are playable from start to finish; the other levels load and run
their scripts, and are being polished one by one.

| Phase | Goal | Status |
|---|---|---|
| 0 | ROM extraction and decompression | ✅ |
| 1 | Maps (geometry, BSP, tiles), textures, materials | ✅ |
| 2 | Entities, sprites, 3D props, composite sprites (Gaya) | ✅ |
| 3 | Engine core: loading, grid movement, doors, level changes, save slots | ✅ |
| 4 | Gameplay: turn-based combat, items, monster AI, level-ups | 🚧 provisional numbers |
| 5 | Scripts, dialogue, quests and cutscenes | 🚧 cinematic cameras pending |
| 6–8 | Audio, single-screen UI, remaster options | 🚧 |

Full plan with steps, substeps and tests: [docs/ROADMAP.md](docs/ROADMAP.md). Every system of the original game
and its state here: [docs/GAME_SPEC.md](docs/GAME_SPEC.md).

## ✦ Play it (Windows)

1. Install [Godot 4.8](https://godotengine.org) (by default the scripts look in `C:\dev\godot`; set `GODOT_EXE`
   otherwise) and Python 3.10+ with Pillow (`pip install pillow numpy scipy`).
2. Unpack and convert **your own** ROM:

   ```sh
   python tools/unpack.py path/to/your/orcs_elves.nds gamedata
   python tools/export_level.py gamedata/data all gamedata/levels
   python tools/collision.py gamedata/data gamedata/levels
   python tools/sounds.py gamedata/data/sounds gamedata/sounds
   python tools/sound_map.py gamedata
   python tools/strings.py gamedata/data gamedata/strings.json
   ```

3. Run `play.bat`. It opens the main menu; `play.bat map_m02` jumps straight into a level.

### Controls

| Action | Keyboard / mouse | Gamepad (Xbox) |
|---|---|---|
| Look around (click in the window first; `Esc` gives the mouse back) | Mouse | — |
| Move / strafe | `W` `S` / `A` `D`, arrows | Left stick, D-pad, LB / RB |
| Turn | `Q` `E`, left / right | Right stick, D-pad left / right |
| Attack / interact (levers, notes, characters, rune locks) | Left click, `Space`, `F` | A, RT |
| Block (parries heavy blows) | Right click, `C`, `Shift` | X |
| Wait a turn (recover stamina) | `Z`, `.` | B |
| Cast with Ellon / next spell | `G` / `T` | Y / left stick click |
| Health potion | `H` | LT |
| Switch weapon | `R` / `1`–`4` | Right stick click |
| Tool belt / enchanted map | `I`, `Tab` / `M` | — / View |
| **Quick save / quick load** | **`F5` / `F9`** | pause menu |
| Pause menu (save, load, settings) | `Esc`, `P` | Start |
| Fullscreen / debug info | `F11` / `F3` | — |

## ✦ Under the hood

```
tools/        Python: ROM extraction, format converters, remaster and art pipeline
engine/       The game engine (Godot 4.8, GDScript)
docs/         Reverse-engineered formats, design notes, roadmap
tests/        Tool tests (python -m unittest discover tests)
```

<details>
<summary><b>Remaster and art tools</b></summary>

```sh
python tools/remaster.py upscale gamedata/levels   # AI x4 textures and sprites (realesrgan-ncnn-vulkan), cached
python tools/audio_remaster.py gamedata/sounds     # 48 kHz remastered, sweetened audio
python tools/foley.py gamedata/sounds/foley        # effects the DS never had (shield block, stone, menu taps)
python tools/bolt_sheet.py gamedata                   # the wand's projectiles, from the ROM or your own painted sheet
python tools/ui_frame.py gamedata/levels gamedata/ui   # wood-and-iron frames from the game's own planks
python tools/icon_sheet.py --kit gamedata/ui/ui_kit_sheet.jpg      # cut a painted UI kit (buttons, plaques)
python tools/icon_sheet.py gamedata/ui/item_icon_sheet.jpg --pixel 40   # item icons as 90s pixel art
python tools/export_level.py --composites gamedata/data gamedata/levels/map_hub   # Gaya, drawn whole
python tools/gaya_model.py && python tools/nest_textures.py   # optional (pip install xatlas): Gaya in 3D and her nest, from your own art in gamedata/gaya3d
python tools/transcribe.py                          # every text of the game, in script order (stays local)
```

Painted UI art (buttons, icons, the logo) is made for this project; the sheets live in `gamedata/ui` and are cut
by `tools/icon_sheet.py`.
</details>

<details>
<summary><b>Engine options</b></summary>

`--map=<name>` · `--tile=<row>,<col>` · `--facing=<0-3>` · `--quality=low|medium|high|ultra` · `--classic` ·
`--lang=<language>` · `--campaign` · `--load=<slot>` · `--benchmark` · `--screenshot=<png>` · `--trailer`
(no on-screen hints, for recording videos) · `--data=<levels dir>`
</details>

### Tests

```sh
python -m unittest discover tests
godot --headless --path engine --script res://tests/run_tests.gd
```

Rendered checks: `python tools/capture.py -- --map=map_m02 --no-intro --screenshot=<png>`. The window opens beyond
every monitor, never takes keyboard focus and ignores real input. Tests that need game data are skipped when
`gamedata/` is missing. Tested version: `ORCS & ELVES`, game code `YOEP` (Europe, multi-language).

## ✦ Documentation

[ROM contents](docs/formats/rom.md) · [LZ10 compression](docs/formats/lz10.md) · [Maps](docs/formats/maps.md) ·
[Textures, palettes and materials](docs/formats/textures.md) · [Entities and sprites](docs/formats/entities.md) ·
[Sounds](docs/formats/sounds.md) · [Remaster look](docs/remaster.md) · [PC edition design](docs/DESIGN_PC.md)

## ✦ License

Code licensed under [GPL-3.0](LICENSE). The original game and its data remain the property of their authors; this
project only reads the copy you own.
