class_name HeroKit
extends RefCounted
## What each starting class begins with: weapon, health, stats, first spell. Techniques: techniques.gd.

const CLASSES := {
	"warrior": {"weapon": "Worn Hammer", "health": 120, "strength": 10, "defense": 5, "accuracy": -5, "spell": "Force", "crit": 0, "magic": 1.0},
	"rogue": {"weapon": "Short Blade", "health": 95, "strength": 0, "defense": 0, "accuracy": 10, "spell": "Stun", "crit": 20, "magic": 1.0},
	"mage": {"weapon": "Ellon's Spark", "health": 80, "strength": 0, "defense": 0, "accuracy": 5, "spell": "Lightning", "crit": 0, "magic": 1.25},
}

## Which original weapon each starter borrows its picture, icon and sounds from.
const LOOKS := {"Worn Hammer": "War Hammer", "Short Blade": "Sword", "Ellon's Spark": "Wand"}


## Get a value from the CLASSES dictionary with a fallback
static func value(hero: String, key: String, fallback: Variant) -> Variant:
	return CLASSES.get(hero, {}).get(key, fallback)


## Get the appearance of a weapon
static func look(weapon: String) -> String:
	return LOOKS.get(weapon, weapon)


## Get the inventory for a hero
static func inventory(hero: String) -> Dictionary:
	var kit: Dictionary = GameRules.STARTING_KIT.duplicate()
	if CLASSES.has(hero):
		kit.erase("Sword")
		kit[CLASSES[hero]["weapon"]] = 1
	return kit


## Get the progress array for a hero
static func progress(hero: String) -> Array:
	if CLASSES.has(hero):
		var stats: Dictionary = CLASSES[hero]
		return [1, 0, int(stats["strength"]), int(stats["defense"]), int(stats["accuracy"])]
	else:
		return [1, 0, 0, 0, 0]


## Get the sheet string for a hero
static func sheet(hero: String) -> String:
	if CLASSES.has(hero):
		var stats: Dictionary = CLASSES[hero]
		return UiText.msg("hero_sheet", [UiText.item(stats["weapon"]), int(stats["health"]), int(stats["strength"]), int(stats["defense"]), int(stats["accuracy"])])
	else:
		return ""
