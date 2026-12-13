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
| 2 | Entities, sprites and models | ⏳ |
| 3 | Gameplay: grid movement, turn-based combat, inventory | ⏳ |
| 4 | Scripts, dialogue, quests and cutscenes | ⏳ |
| 5 | Remaster: widescreen, high refresh rate, single-screen UI | ⏳ |

## Layout

```
tools/        Python utilities (stdlib; Pillow for PNG output) to extract and convert the ROM data
docs/formats/ File format specifications, as they get reverse engineered
engine/       Game engine (Godot 4), coming next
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
```

Tested version: `ORCS & ELVES`, game code `YOEP` (Europe, multi-language).

## Documentation

- [ROM contents](docs/formats/rom.md)
- [LZ10 compression](docs/formats/lz10.md)
- [Maps](docs/formats/maps.md)
- [Textures, palettes and materials](docs/formats/textures.md)

## License

Code licensed under [GPL-3.0](LICENSE). The original game data remains the property of its authors.
