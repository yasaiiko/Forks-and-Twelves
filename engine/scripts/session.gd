extends Node
## Autoload "Session": state that survives level changes (campaign progress, player stats, options).

## Main path (the real exits in the map scripts link these levels in this order; hub, lava and burrows are side
## areas). Only used to name levels and to start a new campaign; travel follows EV_CHANGEMAP.
const CAMPAIGN := ["map_m01", "map_m02", "map_m03", "map_m04", "map_forge", "map_m05", "map_m06", "map_lava",
		"map_m07", "map_bug", "map_m08"]

var in_title := true
## Arrival from a level exit: map to load and where to stand (empty = level header start).
var next_map := ""
var arrival_tile := Vector2i(-1, -1)
var arrival_facing := -1
var previous_map := ""
## Story events already played, per map (event id -> true): introductions do not replay on return.
var fired := {}
## Worn ring and active potion/ale effects (Effects.to_dict) carried between levels.
var ring := ""
var effects := {}
var armor_durability := -1  # -1: fresh armor
## Experience: [level, xp, str, def, acc].
var progress: Array = [1, 0, 0, 0, 0]
var quest_log: Array = []
var dragon_mood := 128
## Original settings (MenuStrings 27-30): 0 Normal, 1 Difficult, 2 Nightmare.
var difficulty := 0
## Starting class under the heavy rules (Techniques.HEROES).
var hero := "warrior"
var weapon := ""  # in hand, and the spell ready, between levels
var spell := "Force"
## What each level has taken so far (LevelEnd.rows): map -> {time, secrets, kills, turns, xp, done}.
var tally := {}
var arriving := false  # through an exit: the new level fades in
var new_hero := false  # just chosen: its technique is explained once


func fired_for(map_name: String) -> Dictionary:
	if not fired.has(map_name):
		fired[map_name] = {}
	return fired[map_name]
var level_index := 0
var health := GameRules.PLAYER_HEALTH
var max_health := GameRules.PLAYER_HEALTH
var gold := 0
var potions := 0
var large_potions := 0
var kills := 0
var inventory := {}


func current_map() -> String:
	if next_map != "":
		return next_map
	return CAMPAIGN[clampi(level_index, 0, CAMPAIGN.size() - 1)]


func has_next() -> bool:
	return level_index + 1 < CAMPAIGN.size()


func new_campaign(setting: int = 0, chosen := "") -> void:
	just_loaded = false
	hero = chosen if chosen != "" else "warrior"
	new_hero = chosen != ""
	in_title = false
	difficulty = clampi(setting, 0, 2)
	level_index = 0
	next_map = ""
	arrival_tile = Vector2i(-1, -1)
	health = int(HeroKit.value(chosen, "health", GameRules.PLAYER_HEALTH))
	weapon = ""
	spell = str(HeroKit.value(chosen, "spell", "Force"))
	max_health = health
	gold = 0
	potions = 1
	large_potions = 0
	kills = 0
	inventory = HeroKit.inventory(chosen)
	fired = {}
	tally = {}
	ring = ""
	effects = {}
	armor_durability = -1
	progress = HeroKit.progress(chosen)
	quest_log = []
	dragon_mood = 128


## Adds this visit to the level's tally.
func count_visit(map_name: String, game) -> Dictionary:
	var t: Dictionary = tally.get(map_name, {})
	for pair in [["time", game.seconds], ["secrets", game.secrets], ["kills", game.kills], ["turns", game.turn], ["xp", game.xp_gained]]:
		t[pair[0]] = float(t.get(pair[0], 0)) + float(pair[1])
	tally[map_name] = t
	return t


func store(game) -> void:
	health = game.health
	max_health = game.max_health
	gold = game.gold
	potions = game.potions
	large_potions = game.large_potions
	kills += game.kills
	inventory = game.inventory.duplicate()
	ring = game.ring
	effects = game.effects.to_dict()
	armor_durability = game.armor_durability
	progress = [game.level, game.xp, game.level_str, game.level_def, game.level_acc]
	quest_log = game.quest_log.duplicate()
	dragon_mood = game.dragon_mood
	weapon = game.weapon
	spell = game.spell


func restore(game) -> void:
	game.health = health
	game.max_health = max_health
	game.gold = gold
	game.potions = potions
	game.large_potions = large_potions
	game.inventory = inventory.duplicate()
	game.ring = ring
	game.effects.from_dict(effects)
	game.update_armor()
	game.quest_log = quest_log.duplicate()
	game.dragon_mood = dragon_mood
	game.weapon = weapon if weapon in game.weapons_owned() else game.weapons_owned()[0]
	game.spell = spell
	game.level = int(progress[0])
	game.xp = int(progress[1])
	game.level_str = int(progress[2])
	game.level_def = int(progress[3])
	game.level_acc = int(progress[4])
	if armor_durability >= 0:
		game.armor_durability = min(armor_durability, game.armor_max())
	if not game.inventory.has("Wand"):  # a save from before the starting kit existed
		for item in GameRules.STARTING_KIT:
			game.inventory[item] = max(int(game.inventory.get(item, 0)), int(GameRules.STARTING_KIT[item]))


const SAVE_PATH := "user://savegame.json"  # the autosave, written as every level starts
## Save slots: "auto" (level start), "quick" (F5 / F9) and 1-5 from the pause menu.
const SLOTS := ["quick", "1", "2", "3", "4", "5"]
## A saved game's level state (Game.snapshot) to put back once its level has loaded.
var snapshot := {}
var just_loaded := false  # no autosave over a game that was only loaded: Continue would lose the player's own save
## The level's own name ("Entrance Hall"), set by main.gd as a level loads: shown in the save slots.
var area_title := ""


func slot_path(slot: String) -> String:
	return SAVE_PATH if slot == "auto" else "user://save_%s.json" % slot


func has_save() -> bool:
	for slot in ["auto"] + SLOTS:
		if FileAccess.file_exists(slot_path(slot)):
			return true
	return false


## The most recent save of any slot ("" if none): Continue loads it.
func latest_slot() -> String:
	var best := ""
	var best_time := -1
	for slot in ["auto"] + SLOTS:
		if FileAccess.file_exists(slot_path(slot)):
			var t := FileAccess.get_modified_time(slot_path(slot))
			if t > best_time:
				best_time = t
				best = slot
	return best


## What the slot holds, for the menus: {title, when, level} or {} when empty.
func slot_info(slot: String) -> Dictionary:
	if not FileAccess.file_exists(slot_path(slot)):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	return {"title": str(data.get("title", data.get("next_map", ""))), "when": str(data.get("when", "")),
			"level": int(data.get("progress", [1])[0])}


func _state(game = null) -> Dictionary:
	var d := {"next_map": next_map, "level_index": level_index, "health": health, "max_health": max_health,
			"gold": gold, "potions": potions, "large_potions": large_potions, "kills": kills,
			"inventory": inventory, "fired": fired, "ring": ring, "effects": effects,
			"armor_durability": armor_durability, "progress": progress,
			"quest_log": quest_log, "dragon_mood": dragon_mood, "difficulty": difficulty, "hero": hero, "tally": tally, "weapon": weapon, "spell": spell,
			"previous_map": previous_map}
	if game:
		d.merge({"health": game.health, "max_health": game.max_health, "gold": game.gold, "potions": game.potions,
				"large_potions": game.large_potions, "inventory": game.inventory, "ring": game.ring,
				"effects": game.effects.to_dict(), "armor_durability": game.armor_durability,
				"progress": [game.level, game.xp, game.level_str, game.level_def, game.level_acc],
				"quest_log": game.quest_log, "dragon_mood": game.dragon_mood, "weapon": game.weapon,
				"spell": game.spell}, true)
	return d


## Autosave at the start of every level.
func save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	var d := _state()
	d["title"] = area_title if area_title != "" else level_title(current_map())
	d["when"] = Time.get_datetime_string_from_system(false, true)
	f.store_string(JSON.stringify(d))


## Save in the middle of a level: the campaign state plus where everything stands now (Game.snapshot).
func save_slot(slot: String, game, map_name: String) -> bool:
	var d := _state(game)
	d["next_map"] = map_name
	d["level"] = game.snapshot()
	d["title"] = area_title if area_title != "" else level_title(map_name)
	d["when"] = Time.get_datetime_string_from_system(false, true)
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(d))
	return true


func load_save() -> bool:
	var slot := latest_slot()
	return slot != "" and load_slot(slot)


func load_slot(slot: String) -> bool:
	if not FileAccess.file_exists(slot_path(slot)):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	if typeof(data) != TYPE_DICTIONARY:
		return false
	in_title = false
	level_index = int(data.get("level_index", 0))
	next_map = str(data.get("next_map", ""))
	previous_map = str(data.get("previous_map", ""))
	arrival_tile = Vector2i(-1, -1)
	arrival_facing = -1
	health = int(data.get("health", GameRules.PLAYER_HEALTH))
	max_health = int(data.get("max_health", GameRules.PLAYER_HEALTH))
	gold = int(data.get("gold", 0))
	potions = int(data.get("potions", 0))
	large_potions = int(data.get("large_potions", 0))
	kills = int(data.get("kills", 0))
	inventory = data.get("inventory", {})
	fired = data.get("fired", {})
	ring = str(data.get("ring", ""))
	effects = data.get("effects", {})
	armor_durability = int(data.get("armor_durability", -1))
	progress = data.get("progress", [1, 0, 0, 0, 0])
	quest_log = data.get("quest_log", [])
	dragon_mood = int(data.get("dragon_mood", 128))
	difficulty = int(data.get("difficulty", 0))
	hero = str(data.get("hero", "warrior"))
	tally = data.get("tally", {})
	weapon = str(data.get("weapon", ""))
	spell = str(data.get("spell", "Force"))
	just_loaded = true
	snapshot = data.get("level", {})
	if snapshot.has("player"):
		var p: Array = snapshot["player"]
		arrival_tile = Vector2i(int(p[0]), int(p[1]))
		arrival_facing = int(p[2])
	return true


func level_title(map_name: String) -> String:
	var names := {"map_hub": "Dragon's Lair", "map_forge": "The Forge", "map_lava": "The Lava Caverns",
			"map_bug": "The Hive", "map_menu": "Zharrkarag", "map_test": "Test Room"}
	if names.has(map_name):
		return names[map_name]
	return "Level %d" % int(map_name.trim_prefix("map_m"))
