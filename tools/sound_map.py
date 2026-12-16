"""Builds engine/data/sounds.json from the original game's own sound tables (ARM9 + sounds/headers.bin).

What comes from the ROM:
  * groups:   headers.bin records with a variant list (bytes 8..15, up to 3 u16 record numbers). The original
              picks one of them at random (footsteps 90 -> 91..93, etc.).
  * monsters: the per-family table at ARM9 0x0206B35C, 12 u16 per family (entity subtype), read by
              getMonsterSound(family, kind) at 0x0202DD20. Kinds: 0 idle, 1 alert, 4 attack, 5 ranged attack, 6 pain, 8 death
              (from the call sites and the clip lengths; death clips are the longest).
What comes from reading the ARM9 call sites of playSound (0x02052F88), see docs/formats/sounds.md:
  * weapons, spells, footsteps, pickups and the rest of ROLES below.

Usage: python tools/sound_map.py <gamedata> [engine/data/sounds.json]
"""
import json
import os
import struct
import sys

ARM9_BASE = 0x02000000
MONSTER_TABLE = 0x0206B35C
MONSTER_FAMILIES = 22
KINDS = {0: "idle", 1: "alert", 4: "attack", 5: "attack_ranged", 6: "pain", 8: "death"}

# Weapon index (entity subtype 1 param) -> [miss, hit flesh, hit tough/armoured, hit solid] from the impact
# switch at 0x0201E6A8..0x0201E960. Ranged and special weapons have one firing sound.
WEAPONS = {
    "Wand": {"fire": [249]},
    "Sword": {"miss": [233], "hit": [231], "hit_tough": [234], "hit_solid": [232]},
    "Flaming Sword": {"miss": [88], "hit": [85], "hit_tough": [89], "hit_solid": [86]},
    "Vorpal Sword": {"miss": [247], "hit": [247], "hit_tough": [248], "hit_solid": [247]},
    "Crossbow": {"fire": [13]},
    "Heavy Crossbow": {"fire": [13]},
    "War Bow": {"fire": [13]},
    "Phoenix Eggs": {"fire": [157]},
    "Medusa Scroll": {"fire": [196]},
    "Dragon's Breath": {"fire": [60]},
    "War Hammer": {"miss": [257], "hit": [257], "hit_solid": [257], "spin": [258]},
}
# Spell items 0x1C..0x1F at 0x0201D8E0..0x0201D99C (SPELL_ORDER in game_rules.gd).
SPELLS = {"Force": [251], "Fire": [250], "Lightning": [252], "Stun": [253]}

ROLES = {
    "footstep": [90],          # player move (0x02015D74); group 90 -> 91..93
    "footstep_alt": [94],      # same call, alternative surface flag; group 94 -> 95..97
    "footstep_water": [98],    # same call, flooded floor; group 98 -> 99..101
    "pickup": [164],           # Entity touched (0x02024B68): generic item
    "pickup_potion": [165],    # items 0..11
    "pickup_special": [160],   # item 0x12
    "pickup_weapon": [176],
    "gold": [48],
    "eat": [161],              # chewing then a gulp: food eaten (pickup code, 0x02025088)
    "potion": [244],           # use item (0x0203D5A0): items 0..11
    "ale": [12],               # item 12
    "food": [243],             # items 0x10..0x12
    "kill": [172],             # Entity died: "killed monster %d/%d" (0x02025E1C)
    "breakable": [115, 117],   # same function, objects
    "low_health": [73],        # heartbeat loop (0x0203C058)
    "knockback": [102],
    "raise_dead": [185],
    "heal": [81],
    "fire_pit": [82],
    "switch": [228],
    "secret": [197],
    "fanfare": [140],          # level up (0x0203C928) and every foe of the level slain (0x0205145C)
    "crystal_heal": [119],
    "steal_gold": [147],
    "effect_end": [175],       # status effect removed (0x02041A00)
    # Menus: soft synthesized taps (tools/foley.py) instead of the DS records 216-219, which are harsh on PC.
    "ui": ["foley/ui_tick"],
    "ui_move": ["foley/ui_tick"],
    "ui_select": ["foley/ui_confirm"],
    "ui_back": ["foley/ui_back"],
    "ui_error": ["foley/ui_error"],
    # Dialog cues (ARM9 0x0201AC00): your party's lines (you, Ellon) "clunk", tutorials, other characters and notes.
    "dialog_party": [53],
    "dialog_tutorial": [51],
    "dialog_npc": [52],
    # Not in the DS game: the blow landing on the player reuses the sword's flesh impact; the rest are
    # synthesized by tools/foley.py ("foley/<name>").
    "player_hurt": [231],
    "block": ["foley/block"],
    # Heavy combat.
    "spark": ["foley/spark"],
    "windup": ["foley/windup"],
    "whiff": ["foley/whiff"],
    "parry": ["foley/parry"],
    "posture_break": ["foley/posture_break"],
    "finisher": ["foley/finisher"],
    "stone_grind": ["foley/stone_grind"],
}


def groups_from_headers(path: str) -> dict:
    raw = open(path, "rb").read()
    count = struct.unpack_from("<I", raw)[0]
    out = {}
    for i in range(count):
        rec = raw[4 + i * 24:4 + i * 24 + 24]
        variants = [v for v in struct.unpack_from("<4H", rec, 8) if v and v < count]
        if variants:
            out[str(i)] = variants
    return out


def monsters_from_arm9(path: str) -> dict:
    a = open(path, "rb").read()
    out = {}
    for fam in range(MONSTER_FAMILIES):
        row = struct.unpack_from("<12H", a, MONSTER_TABLE - ARM9_BASE + fam * 24)
        entry = {}
        for kind, name in KINDS.items():
            if row[kind]:
                entry.setdefault(name, [])
                if row[kind] not in entry[name]:
                    entry[name].append(row[kind])
        if entry:
            out[str(fam)] = entry
    return out


TITLE_MUSIC = 146   # started by the start-up code (playSound at 0x0201B450, looping)
# Campaign order: a level whose start-up script sets no music keeps the track that was playing.
CAMPAIGN = ["map_m01", "map_m02", "map_m03", "map_m04", "map_forge", "map_m05", "map_m06", "map_m07", "map_m08"]
SIDE_AREAS = {"map_lava": "map_hub", "map_bug": "map_hub"}  # reached from the Dragon's Lair


def music_from_scripts(gamedata: str) -> dict:
    """Level -> music record: the one its start-up script plays (EV_PLAYSOUND in the events of tile 0,0), else the one
    carried in. Music started anywhere else belongs to an ambush or a boss (level 2's record 145)."""
    index = json.load(open(os.path.join(gamedata, "sounds", "index.json"), encoding="utf-8"))
    music = {r["index"] for r in index if r.get("kind") == "music"}
    first = {}
    levels = os.path.join(gamedata, "levels")
    for name in sorted(os.listdir(levels)):
        path = os.path.join(levels, name, "level.json")
        if not os.path.exists(path):
            continue
        level = json.load(open(path, encoding="utf-8"))
        commands = level.get("commands", [])
        tracks = [c["args"][0] for e in level.get("events", []) if (e["row"], e["col"]) == (0, 0)
                  for c in commands[e["start"]:e["start"] + e["count"]] if c.get("op") == 42 and c["args"][0] in music]
        if tracks:
            first[name] = tracks[0]
    out = {"map_menu": TITLE_MUSIC}
    playing = TITLE_MUSIC
    for name in CAMPAIGN:
        playing = first.get(name, playing)
        out[name] = playing
    out["map_hub"] = first.get("map_hub", out["map_m01"])
    for name, origin in SIDE_AREAS.items():
        out[name] = first.get(name, out[origin])
    out["map_test"] = out["map_m01"]
    return out


def main() -> None:
    gamedata = sys.argv[1] if len(sys.argv) > 1 else "gamedata"
    out_path = sys.argv[2] if len(sys.argv) > 2 else os.path.join("engine", "data", "sounds.json")
    old = json.load(open(out_path, encoding="utf-8")) if os.path.exists(out_path) else {}
    data = {
        "_note": "Generated by tools/sound_map.py from the original sound tables; record numbers index "
                 "gamedata/sounds/index.json. See docs/formats/sounds.md for where each one comes from.",
        "roles": ROLES,
        "weapons": WEAPONS,
        "spells": SPELLS,
        "monsters": monsters_from_arm9(os.path.join(gamedata, "arm9.bin")),
        "groups": groups_from_headers(os.path.join(gamedata, "data", "sounds", "headers.bin")),
        "music": music_from_scripts(gamedata),
        "ambient": old.get("ambient", {"default": 1}),
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    print(f"{out_path}: {len(data['monsters'])} monster families, {len(data['groups'])} variant groups")


if __name__ == "__main__":
    main()
