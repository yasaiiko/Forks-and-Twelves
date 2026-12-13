class_name Effects
extends RefCounted

## Timed status effects of the player (potions, ales, negative effects), one tick per turn.
## Values from the original item descriptions (docs/GAME_SPEC.md section 7).

const ITEMS := {
	"Potion of Strength": {"turns": 30, "str": 10, "def": 0, "acc": 0, "regen": 0, "flag": "", "drunk": false},
	"Potion of Accuracy": {"turns": 30, "str": 0, "def": 0, "acc": 10, "regen": 0, "flag": "", "drunk": false},
	"Potion of Defense": {"turns": 30, "str": 0, "def": 10, "acc": 0, "regen": 0, "flag": "", "drunk": false},
	"Potion of Haste": {"turns": 10, "str": 0, "def": 0, "acc": 0, "regen": 0, "flag": "haste", "drunk": false},
	"Potion of Remedy": {"turns": 5, "str": 0, "def": 0, "acc": 0, "regen": 0, "flag": "remedy", "drunk": false},
	"Troll's Blood Potion": {"turns": 30, "str": 0, "def": 0, "acc": 0, "regen": 5, "flag": "", "drunk": false},
	"Champion's Brew": {"turns": 30, "str": 15, "def": 15, "acc": 15, "regen": 0, "flag": "", "drunk": false},
	"Potion of Avoidance": {"turns": 30, "str": 0, "def": 0, "acc": 0, "regen": 0, "flag": "avoid", "drunk": false},
	"Potion of Invisibility": {"turns": 10, "str": 0, "def": 0, "acc": 0, "regen": 0, "flag": "invisible", "drunk": false},
	"Parasitic Brew": {"turns": 20, "str": 0, "def": 0, "acc": 0, "regen": 0, "flag": "drain", "drunk": false},
	"Elven Ale": {"turns": 15, "str": 5, "def": 5, "acc": -7, "regen": 0, "flag": "", "drunk": true},
	"Dwarven Ale": {"turns": 30, "str": 10, "def": 10, "acc": -15, "regen": 0, "flag": "", "drunk": true},
	"Sarbok's Brew": {"turns": 30, "str": 40, "def": 40, "acc": -60, "regen": 0, "flag": "", "drunk": true}
}

const AVOID_ATTACKS := 4
const NEGATIVE: Array[String] = ["poison", "stun", "petrify", "drain_life"]

var active: Dictionary = {}
var avoid_left: int = 0

## Private helper
func _item(name: String) -> Dictionary:
	return ITEMS[name] if ITEMS.has(name) else {}

## Private helper
func _sum(key: String) -> int:
	var total: int = 0
	for name in active:
		var it: Dictionary = _item(name)
		if not it.is_empty():
			total += int(it[key])
	return total

## Public functions

## Check if an item is an effect item
static func is_effect_item(item: String) -> bool:
	return ITEMS.has(item)

## Apply an item effect
func apply(item: String) -> bool:
	if not ITEMS.has(item):
		return false
	var it: Dictionary = ITEMS[item]
	active[item] = {"turns": int(it["turns"]), "power": 0}
	if str(it["flag"]) == "remedy":
		var cleared: Array = []
		for name in active:
			if NEGATIVE.has(name):
				cleared.append(name)
		for name in cleared:
			active.erase(name)
	if str(it["flag"]) == "avoid":
		avoid_left = AVOID_ATTACKS
	return true

## Add a negative effect
func add_negative(kind: String, turns: int, power: int) -> bool:
	if has_flag("remedy"):
		return false
	active[kind] = {"turns": turns, "power": power}
	return true

## Check if an active effect has a specific flag
func has_flag(flag: String) -> bool:
	for name in active:
		if str(name) == flag:  # negative effects are keyed by their own name ("poison", "stun"...)
			return true
		var it: Dictionary = _item(name)
		if not it.is_empty() and str(it["flag"]) == flag:
			return true
	return false

## Check if any active item is drunk
func is_drunk() -> bool:
	for name in active:
		var it: Dictionary = _item(name)
		if not it.is_empty() and bool(it["drunk"]):
			return true
	return false

## Get total strength from active effects
func strength() -> int:
	return _sum("str")

## Get total accuracy from active effects
func accuracy() -> int:
	return _sum("acc")

## Get total defense from active effects
func defense() -> int:
	return _sum("def")

## Consume an avoid attack
func consume_avoid() -> bool:
	if has_flag("avoid") and avoid_left > 0:
		avoid_left -= 1
		return true
	return false

## Break invisibility effect
func break_invisibility() -> void:
	var to_erase: Array = []
	for name in active:
		var it: Dictionary = _item(name)
		if not it.is_empty() and str(it["flag"]) == "invisible":
			to_erase.append(name)
	for name in to_erase:
		active.erase(name)

## Tick function to update effects
func tick() -> Dictionary:
	var heal: int = _sum("regen")
	var damage: int = int(active["poison"]["power"]) if active.has("poison") else 0
	var expired: Array[String] = []
	for name in active.keys():
		var e: Dictionary = active[name]
		e["turns"] = int(e["turns"]) - 1
		if int(e["turns"]) <= 0:
			expired.append(str(name))
	for name in expired:
		if str(_item(name).get("flag", "")) == "avoid":
			avoid_left = 0
		active.erase(name)
	return {"heal": heal, "damage": damage, "expired": expired}

## List active effects
func listing() -> Array:
	var out: Array = []
	for name in active:
		out.append({"name": str(name), "turns": int(active[name]["turns"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["name"]) < str(b["name"])
	)
	return out

## Convert to dictionary
func to_dict() -> Dictionary:
	return {"active": active.duplicate(true), "avoid_left": avoid_left}

## Convert from dictionary
func from_dict(d: Dictionary) -> void:
	active = {}
	var src: Dictionary = d.get("active", {})
	for name in src:
		var e: Dictionary = src[name]
		active[str(name)] = {"turns": int(e.get("turns", 0)), "power": int(e.get("power", 0))}
	avoid_left = int(d.get("avoid_left", 0))
