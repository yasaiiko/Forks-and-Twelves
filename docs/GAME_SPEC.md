# Game specification: Orcs & Elves (DS) as Forks and Twelves must reproduce it

A complete inventory of the original game's systems, menus and content, taken from the game's own data
(menus, help pages, item texts and map scripts of the user's ROM) and described in our own words, with the
state of each item in this engine. The verbatim text stays on the user's machine:
`python tools/transcribe.py` writes it, in all six languages, to `gamedata/transcript/`.

Status: ✅ done · 🟡 partial · ❌ missing. Order of work: **Part A** (the original game, complete and playable
from start to finish, with no blockers) comes before **Part B** (the PC upgrade: new moves and abilities).

## 1. Main menu and front end

| Item | Original | Status |
|---|---|---|
| Title screen | Logo, then the main menu over a rotating view of the menu map | ✅ |
| Continue / New Game / Load Game | Up to **3 save slots** with date and level; overwriting asks for confirmation; delete save | 🟡 one save, no slots |
| Difficulty on new game | **Normal, Difficult, Nightmare** | ❌ |
| Options | Sound on/off, FX volume, vibration, language (6) | 🟡 music, mouse, quality, language |
| Help | Controls page, armor page (deflection, durability), items page, status-effect icons legend | ❌ |
| About / Credits / Legals | Version, credits | ❌ (our own credits page) |
| Gallery | Unlockable artwork: Gaya's Lair, Great Hall Battle, Tome of Power, Entrance, Worg, Elli, Ellon, Forge, Godless Lands, Abraxas, King Brahm, Bruul, Kai'Laria, Sentry | ❌ |
| Cheats menu (debug) | Change map, show location, FPS, noclip, disable AI, equip for map, god mode, give all/map/notes, kill all | 🟡 command-line options only |

## 2. In-game menus (tool belt)

| Item | Original | Status |
|---|---|---|
| Pause menu | Resume, save, load, restart level, options, help, quit to main menu (with confirmations) | 🟡 resume, save, settings, quit |
| Tool belt | Weapons, Potions, Ale, Rings, Magic Storage Bag (Other items, Quest Log, Other Loot) | ✅ tabs with the original menu names and item descriptions; use, wield, wear (one ring); Quest Log screen ❌ |
| Item details | Description, base damage, accuracy, ideal range, ammo use, armor deflect and durability | ❌ |
| Status screen | Health, armor, gold, level, XP, next-level XP, defense, strength, accuracy | ❌ |
| Statistics | This level and overall: secrets, monsters, turns, XP gained, time, deaths, gold, gold spent, heaviest blow, total damage, corpses gibbed, turns drunk; favourites (weapon, potion, ring) | ❌ |
| Map | Enchanted automap, location | ✅ |
| Quest Log | Notes added by scripts (`EV_NOTE`) | ✅ kept and saved; read from the Quest Log in the tool belt (Other) |
| Level end | "Level completed" with ranking (Page, Squire, Knight, Paladin), 100 % kills / secrets bonuses | ❌ |
| Death | "Try again? / Load saved game / Main menu" | 🟡 restart only |

## 3. Player

| Item | Original | Status |
|---|---|---|
| Starting kit | Wand Ellon, Sword, Leather Armor, enchanted map, Quest Log, 1 Health Potion, Ale, Family Ring | ✅ (the ale is Elven Ale) |
| Movement | Grid steps forward/back, strafe left/right, turn 90° | ✅ (plus free mouselook) |
| Turn-based | Every action takes one turn; monsters act after the player | ✅ |
| Health, armor, gold | Heart with the health number and shield with the armor durability (top screen), wand box with Ellon, enemy name plate and bar | ✅ original art (tools/ui_assets.py) |
| Experience and levels | XP per kill, bonus XP for 100 % secrets and 100 % monsters per level; LEVEL UP raises max health, defense, strength, accuracy | ✅ kills, level cleared bonus, level-up stats (amounts provisional); 100 % secrets bonus ❌ |
| Stats | Strength (damage dealt), Accuracy (hit and crit chance), Defense (damage received), Avoidance | 🟡 fixed values |
| Collision | Tile grid plus wall lines (pillars, diagonal corners) | ✅ |

## 4. Combat

| Item | Original | Status |
|---|---|---|
| Melee | Hit / miss / crit, damage numbers, knockback on some weapons | ✅ (values provisional) |
| Original numbers | Weapon base damage, accuracy, ideal range; monster health, damage, XP | ❌ not located yet (ROADMAP 4.3) |
| Ranged | Crossbow family uses bolts; range and "out of range"; ammo messages (3, 2, 1 shots left) | 🟡 |
| Status effects | Poisoned, drained, paralysed (stun), petrified, intimidated (flee), panicked; Remedy clears and protects | 🟡 poison, drain, fear/flee, remedy ✅; paralysis, petrify ❌ |
| Monster actions | Slam (heavy, telegraphed), Major Heal, raise dead, devour corpse, disappear, flee, dodge, steal (Filch) | 🟡 heavy attacks, poison (spiders, centipedes), drain (wraiths), Major Heal (casters), dodge (shadows, assassins), flee (rats) ✅; raise dead, devour, disappear ❌ |
| Gibbing corpses | Corpses can be destroyed (statistics count) | ❌ |
| Death | Monsters drop gold and items | 🟡 |
| Heavy combat (ours; pause menu, "Combat", classic kept) | Not in the original: tougher foes show their blow a turn ahead (red tiles); step out, guard or parry; blows and parries fill a posture bar, then a finishing blow | ✅ (`GameRules.HV_*`) |
| Classes (ours; heavy combat only) | Warrior (charge), Rogue (shadow step), Mage (rune): one technique on V, paid with focus earned by parrying, dodging and finishing; spells hurt posture, Stun interrupts, foes strike each other | ✅ (`techniques.gd`) |
| Class kits and tutorial (ours) | Own weapon, health, stats and first spell per class (`hero_kit.gd`); two tutorial pages after the intro, F1 reopens them (`guide.gd`); found notes keep their level and coloured rune codes in the tool belt, J | ✅ |

## 5. Weapons

| Weapon | Original behaviour | Status |
|---|---|---|
| Wand (Ellon) | Casts spells; energy drains with use and refills while stowed; stronger near magic; talks ("wield me") | 🟡 spells, energy; no talking prompt |
| Sword | Melee; breaks barricades, insect walls, dirt, chests | ✅ (breakables 🟡) |
| Flaming Sword | Extra damage to fire-weak foes | ✅ (×1.5 provisional) |
| Vorpal Sword | Strongest blade | ✅ |
| Crossbow / Heavy Crossbow / War Bow | Bolts; War Bow knocks back | ✅ (chance provisional) |
| Phoenix Eggs | Thrown, fire blast; hurts you if too close | ✅ |
| Medusa Scroll | Petrifies flesh-and-bone foes; unpredictable when drunk | ✅ (chances provisional) |
| Dragon's Breath | Fire cone on nearby targets; ammo Gaya's Breath | ✅ |
| War Hammer (Abraxas) | Single target: knockback; surrounded: spin attack on all adjacent; shares the wand's energy | ✅ |

## 6. Spells (wand)

Four spells, learnt during the story ("New Spell!"), cast from a spell circle by touching glowing runes in order
(wrong order fails), costing wand energy: **Force** (knockback), **Fire** (burn over time), **Lightning**
(blast), **Stun** (stun and damage). Healing Crystals refill health and wand energy. Status: 🟡 the four spells
work from a key; no rune input, no learning order.

## 7. Items

| Group | Items and effects (duration in turns) | Status |
|---|---|---|
| Potions | Health +40; Large Health +80; Strength +10 (30); Accuracy +10 (30); Defense +10 (30); Haste: two actions per turn (10); Remedy: clears and resists de-buffs (5); Troll's Blood +5 health per turn (30); Champion's Brew +15 to all (30); Avoidance: nullifies the next 4 attacks (30); Invisibility until you attack or are hurt (10); Parasitic Brew: drain life (20) | ✅ all effects (strength/defense as % of damage, provisional scale); drain heals half the damage (provisional) |
| Ale | Elven Ale (15: str +5, def +5, acc −7); Dwarven Ale (30: +10, +10, −15); Sarbok's Brew (30: +40, +40, −60); drunk turns counted | ✅ effects; drunk-turn statistic ❌ |
| Rings (one worn) | Strength +25 %, Accuracy +25 %, Defense +25 %, Regeneration +2/turn, Force (12 % knockback on hit), Fortitude (max health +50 %), Intimidation (12 % fear 3–5 turns), Sarbok's Ring (permanently drunk) , Family Ring (story) | ✅ one ring worn from the tool belt; Force knockback and Intimidation fear procs |
| Armor | Leather, Chainmail, Elven Mail, Dragonscale: **deflection** (max damage stopped per hit) and **durability** (hits before it stops working); Armor Kit repairs 75; "armor low" warning | ✅ model and kit; values per armor provisional |
| Food | Roasting Meat, Hunk of Meat: instant health | ✅ |
| Gaya's Egg | Full health and armor, fire resistance, stronger attacks | ❌ |
| Gold | Coins, piles, bags; chests and monsters drop it | ✅ |
| Quest items | Black Widow Stone, Alexander's Heart, Dragon's Eye, keys of the story | 🟡 carried, no use screen |
| Other loot | 33 flavour items (bread, wine bottle, idols…) listed in Other Loot | ❌ |
| Magic Bag, Reliquary, Chests | Containers with listed contents | 🟡 |

## 8. World objects and puzzles

| Object | Original | Status |
|---|---|---|
| Doors | Open with use; locked doors need scripts or keys | ✅ |
| Rune Locks / Rune Doors (red, green, blue) | Enter the rune sequence (codes found in scrolls or from dwarves); a wrong code hurts (`EV_PASSWORD`) | ✅ panel with the lock's own runes; clues show them inline (digit → D-pad mapping assumed; damage provisional) |
| Barricades, insect walls, unstable dirt, rubble, broken tables | Destroyed with a short-range weapon | ✅ barricades, rubble, tables, chests, insect walls, unstable dirt (block until broken; chest loot provisional) |
| Boulders | Pushed with use unless stuck | ✅ |
| Levers and switches | Toggle once, jam afterwards (tile states) | ✅ |
| Moving walls, crushers | `EV_LERPBLOCK` | ❌ |
| Water and lava levels | `EV_LERPFLAT` (prison drains) | 🟡 water only |
| Fire Portals | Teleport to completed levels (hub) | ✅ op 59 (level, column, row, facing; level 11 = hub); hub portals open for levels already reached |
| Healing Crystals | Restore health and wand energy | ✅ |
| Traps | "It's a trap!", fire ("It burns!"), crushers | 🟡 lava and vents burn (damage provisional); crushers ❌ |
| Secrets | Found-secret message, count per level | 🟡 no count |
| Notes and signs | Messages and Quest Log entries | 🟡 |

## 9. Characters and story

Elli (the player) and the wand Ellon; dwarves King Brahm, Sarbok, Thoris, Nestri, Montague and others; the
dragon Gaya (merchant, with moods); bosses and named foes Filch (the thief who steals the wand), Bruul, Sonya,
Kai'Laria, Vaettir, Flopsie. Dialogs, cutscenes (camera paths, `EV_CAMERAKEY`), wand chatter. Status: 🟡
dialogs and notes play in order; cutscene cameras ❌; Gaya's moods and barter store ✅ (goods and prices provisional).

## 10. Monsters

Families of three tiers each: Orc (Recruit, Raider, Berserker) · Ratling, Rat, Prowler · Mimic (Oak, Scarlet) ·
spiders (Weaver, Recluse, Widow) · Slime (Big, Great) · Shadow (Phantom, Penumbra) · hounds (Worg Pup, Warhound,
Cerebus) · Troll (Crusher, Shaker) · Vaettir (Drone, Conjurer, Necromancer) · Gargoyle (Guardian, Sentinel) ·
Tracker (Stalker, Assassin) · Wraith (Void, Dread) · Centipede (Hatcher, Hatchlings) · Lava Dweller; shadow
variants of most families. Status: 🟡 all appear and fight with provisional stats; special abilities ❌.

## 11. Levels

Campaign: Entrance Hall → Prison → Great Hall → Labyrinth → Catacombs → The Forge → Throne Room → The Pit →
Twilight Cavern; side areas: Dragon's Lair (hub, Gaya), Brimstone (lava), Burrows. Status: ✅ all load and link
both ways; a full start-to-finish run is not yet verified (see Part A).

## Part A: the complete original game (order of work)

1. **Progress blockers**: rune locks ✅, remaining script conditions, a reachability test that
   walks the real campaign path through doors and locks.
2. **Starting kit** ✅, tool belt ✅, Quest Log ✅.
3. **Original numbers**: locate weapon, armor and monster tables in the ROM; until then keep provisional values.
4. **Armor** deflection and durability, Armor Kits; **XP and levels**; status screen.
5. **Potions, ale** ✅ and **status effects** from monsters (poison, drain, stun, petrify, fear) ❌.
6. **World objects**: breakables, boulders, fire portals, moving walls, lava.
7. **Gaya's shop** ✅ (barter, mood) and the special weapons ✅.
8. **Monster abilities**; **cutscenes**.
9. **Front end**: save slots, difficulty, help pages, statistics, level ranking, death menu, credits.

## Part B: the PC upgrade (after Part A)

Kept switchable so the original rules stay available: stamina, block and parry, telegraphed heavy attacks and sneak
attacks (already in, see DESIGN_PC.md); then new moves (dodge step, charged attack, shield bash), abilities and
a skill tree on top of the original levels, and new spells.
