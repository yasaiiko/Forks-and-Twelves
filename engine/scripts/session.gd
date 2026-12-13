extends Node
## Autoload "Session": state that survives level changes (campaign progress, player stats, options).

## Provisional campaign order until level exits are decoded from the map scripts (roadmap 5.2).
const CAMPAIGN := ["map_m01", "map_m02", "map_m03", "map_m04", "map_forge", "map_m05", "map_m06", "map_lava",
		"map_m07", "map_bug", "map_m08"]

var in_title := true
var level_index := 0
var health := GameRules.PLAYER_HEALTH
var max_health := GameRules.PLAYER_HEALTH
var gold := 0
var potions := 0
var large_potions := 0
var kills := 0


func current_map() -> String:
	return CAMPAIGN[clampi(level_index, 0, CAMPAIGN.size() - 1)]


func has_next() -> bool:
	return level_index + 1 < CAMPAIGN.size()


func new_campaign() -> void:
	in_title = false
	level_index = 0
	health = GameRules.PLAYER_HEALTH
	max_health = GameRules.PLAYER_HEALTH
	gold = 0
	potions = 1
	large_potions = 0
	kills = 0


func store(game) -> void:
	health = game.health
	max_health = game.max_health
	gold = game.gold
	potions = game.potions
	large_potions = game.large_potions
	kills += game.kills


func restore(game) -> void:
	game.health = health
	game.max_health = max_health
	game.gold = gold
	game.potions = potions
	game.large_potions = large_potions
