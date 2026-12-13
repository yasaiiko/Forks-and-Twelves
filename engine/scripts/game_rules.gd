class_name GameRules
extends RefCounted
## Combat and item rules. PROVISIONAL numbers: the original values still have to be extracted from the ARM9
## code (roadmap 4.2/4.3). Everything goes through this file so the real tables can replace it in one place.

## Monster family (entity subtype) -> [base health, base damage, accuracy %]. Tiers multiply health and damage.
const FAMILY := {
	0: [22, 6, 75],    # orcs
	1: [12, 4, 80],    # rats
	2: [30, 8, 70],    # mimics
	3: [20, 6, 80],    # spiders
	4: [26, 5, 65],    # slimes
	5: [18, 7, 85],    # shadows
	6: [20, 7, 80],    # hounds
	7: [45, 11, 65],   # trolls
	8: [24, 9, 80],    # casters
	9: [40, 9, 70],    # gargoyles
	10: [28, 10, 85],  # assassins
	11: [34, 10, 80],  # wraiths
	12: [16, 5, 80],   # centipedes
	13: [50, 12, 70],  # lava dweller
}
const BOSS := [140, 16, 80]
const TIER_HEALTH := [1.0, 1.8, 3.0]
const TIER_DAMAGE := [1.0, 1.6, 2.4]

const PLAYER_HEALTH := 100
const SWORD_DAMAGE := Vector2i(8, 14)
const PLAYER_ACCURACY := 85
const CRIT_CHANCE := 10

## Pickups by entity name: [kind, amount]. kind: gold, heal, potion (stored), large_potion (stored).
const PICKUPS := {
	"Pile of Coins": ["gold", 10],
	"Bag of Coins": ["gold", 50],
	"Gold": ["gold", 25],
	"Health": ["potion", 1],
	"Lg. Health": ["large_potion", 1],
	"Hunk of Meat": ["heal", 10],
	"Roasting Meat": ["heal", 20],
	"Dwarven Ale": ["heal", 5],
	"Elven Ale": ["heal", 5],
	"Troll's Blood": ["heal", 30],
}
const POTION_HEAL := 40
const LARGE_POTION_HEAL := 80


static func monster_stats(subtype: int, tier: int) -> Dictionary:
	var base: Array = FAMILY.get(subtype, BOSS)
	tier = clampi(tier, 0, 2)
	var hp := int(round(base[0] * TIER_HEALTH[tier]))
	return {"health": hp, "max_health": hp, "damage": int(round(base[1] * TIER_DAMAGE[tier])), "accuracy": base[2]}


## Returns {hit, crit, damage}. rng is passed in so tests can be deterministic.
static func player_attack(rng: RandomNumberGenerator) -> Dictionary:
	if rng.randi_range(1, 100) > PLAYER_ACCURACY:
		return {"hit": false, "crit": false, "damage": 0}
	var dmg := rng.randi_range(SWORD_DAMAGE.x, SWORD_DAMAGE.y)
	var crit := rng.randi_range(1, 100) <= CRIT_CHANCE
	return {"hit": true, "crit": crit, "damage": dmg * (2 if crit else 1)}


static func monster_attack(rng: RandomNumberGenerator, stats: Dictionary) -> Dictionary:
	if rng.randi_range(1, 100) > int(stats["accuracy"]):
		return {"hit": false, "damage": 0}
	var d: int = stats["damage"]
	return {"hit": true, "damage": rng.randi_range(max(1, d - 2), d + 2)}
