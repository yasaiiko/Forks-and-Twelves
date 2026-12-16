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
const SCRIPTED_BOSSES := [17, 18, 19, 20]  # Bruul, Sonya, Kai'Laria, the Vaettir: the level answers to their death
## Monster abilities by family, from the original combat messages (Poisoned!, Drained!, %1 is healed!,
## %1 dodged!, %1 flees!). Chances and amounts provisional.
const POISON := {3: [0.25, 3, 5], 12: [0.2, 2, 4]}  # family: [chance, damage per turn, turns]
const DRAIN_FAMILIES := [11]          # wraiths heal by the damage they deal
const HEAL_FAMILIES := [8]            # conjurers, necromancers: Major Heal when hurt
const HEAL_FRACTION := 0.4
const HEAL_COOLDOWN := 5
const DODGE := {5: 0.2, 10: 0.25}     # shadows, assassins
const FLEE_FAMILIES := [1]            # rats run when badly hurt
const FLEE_BELOW := 0.25
## Rings: Force (knockback 12 %), Intimidation (fear 3-5 turns, 12 %).
const RING_PROC := 0.12
const TIER_HEALTH := [1.0, 1.8, 3.0]
const TIER_DAMAGE := [1.0, 1.6, 2.4]

const PLAYER_HEALTH := 100
## What Elli carries at the start (the level 1 introduction lists it): the talking wand Ellon, a sword, leather
## armor, the enchanted map, the quest log, a health potion (counted in Game.potions), ale and the heirloom ring.
## The ale is Elven Ale: Sarbok later turns down "weak Elven Brew" and asks for Dwarven Ale.
const STARTING_KIT := {"Wand": 1, "Sword": 1, "Leather Armor": 1, "Quest Log": 1, "Elven Ale": 1, "Family Ring": 1}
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
	# Potions and ale are carried and drunk from the tool belt (Effects); entity names are the short ones.
	"Strength": ["item", 1], "Accuracy": ["item", 1], "Defense": ["item", 1], "Haste": ["item", 1],
	"Remedy": ["item", 1], "Troll's Blood": ["item", 1], "Avoidance": ["item", 1], "Invisibility": ["item", 1],
	"Champion's Brew": ["item", 1], "Parasitic Brew": ["item", 1],
	"Dwarven Ale": ["item", 1], "Elven Ale": ["item", 1], "Sarbok's Brew": ["item", 1],
}
## Breakable objects (help: "destroy it with a short range weapon"): name -> [min gold, max gold, potion chance].
## Chairs stay decoration. Chest contents provisional.
const BREAKABLES := {"Barricade": [0, 0, 0.0], "Rubble Pile": [0, 0, 0.0], "Broken Table": [0, 3, 0.0],
	"Treasure Chest": [10, 35, 0.25], "Ornate Chest": [35, 80, 0.5], "Insect Wall": [0, 0, 0.0],
	"Unstable Dirt": [0, 0, 0.0]}
## Tiles that burn when stepped on (help: "It burns!" / "It really burns!!"): damage per step, provisional.
const HAZARDS := {"Lava": 12, "Geothermal Vent": 6}
## Short entity names of carried items -> the full item names used by the inventory and Effects.
const ITEM_NAMES := {"Strength": "Potion of Strength", "Accuracy": "Potion of Accuracy",
	"Defense": "Potion of Defense", "Haste": "Potion of Haste", "Remedy": "Potion of Remedy",
	"Troll's Blood": "Troll's Blood Potion", "Avoidance": "Potion of Avoidance",
	"Invisibility": "Potion of Invisibility"}
## PC edition mechanics (docs/DESIGN_PC.md, roadmap 9.1-9.3). Provisional tuning.
const STAMINA_MAX := 100
const STAMINA_ATTACK := 25
const STAMINA_BLOCK := 15
const STAMINA_REGEN := 10
const STAMINA_REGEN_WAIT := 30
const TIRED_DAMAGE := 0.5
const SNEAK_MULTIPLIER := 3.0
const BLOCK_REDUCTION := 0.3
const HEAVY_MULTIPLIER := 2.0
## Families that telegraph heavy attacks: trolls, gargoyles, lava dweller; unknown families (bosses) too.
const HEAVY_FAMILIES := [7, 9, 13]

## Heavy combat (pause menu, "Combat"; the classic rules stay available). Every foe shows its blow a turn ahead on the
## floor; you step out of it, guard or strike first. Blows and parries break its posture: then comes the finishing blow.
const HV_HEALTH := 4.8
const HV_BRUTE := 0.78  # trolls, gargoyles and bosses already hit hard enough: less of the extra health
const HV_MIMIC := [1.25, 1.35]  # a chest that bites is a fight of its own: more health and damage on top
const HV_GUARD_FAMILIES := [0, 7, 8, 9, 10]  # they cover themselves after two blows and may hold back their own
const HV_GUARDED := 0.3  # what a plain blow does through that guard; hammers, magic and techniques go through it
const HV_GUARD_BREAKER := 30  # posture from which a weapon beats a guard down
const HV_DELAY := 0.25  # chance to hold a blow one more turn
const HV_DAMAGE := 1.45
const HV_ACCURACY := 12  # added to the player's: whiffs feel bad when a blow costs this much
const HV_DODGE_STAMINA := 15
const HV_POSTURE := {"Worn Hammer": 34, "Short Blade": 16, "Ellon's Spark": 12, "Sword": 22, "Flaming Sword": 22, "Vorpal Sword": 20, "War Hammer": 45, "Crossbow": 12,
		"Heavy Crossbow": 25, "War Bow": 20, "Phoenix Eggs": 40, "Dragon's Breath": 18}
const HV_POSTURE_HEAVY := 0.55  # trolls, gargoyles, lava dwellers and bosses lose this share of it
const HV_PARRY := 45
const HV_PERFECT_PARRY := 70  # guard raised on the very turn of the blow
const HV_POSTURE_RECOVERY := 6  # per turn
const HV_BROKEN_TURNS := 2
const HV_OPENING := 1.4  # damage to a foe caught recovering from its own blow
const HV_FINISHER := 2.5
const HV_SPELL := 2.0  # foes have more health: the wand keeps up
const HV_SPELL_POSTURE := {"Force": 45, "Fire": 25, "Lightning": 20, "Stun": 15}
const HV_FRIENDLY := 1.5  # a blow that lands on another foe, times its damage
## Starting classes (techniques.gd): what each one has besides its technique.
const MAGE_SPELL_COST := 20


static func posture_damage(weapon: String, heavy: bool) -> float:
	return float(HV_POSTURE.get(weapon, 15)) * (HV_POSTURE_HEAVY if heavy else 1.0)


const POTION_HEAL := 40
const LARGE_POTION_HEAL := 80


## Experience (original: XP per kill, bonus XP for 100 % secrets / monsters, LEVEL UP raising max health, defense,
## strength and accuracy). Amounts provisional until the original tables are found (ROADMAP 4.3).
const LEVEL_UP_HEALTH := 10
const LEVEL_UP_STAT := 2  # strength / defense / accuracy points (+N % as with potions)
const CLEAR_BONUS_XP := 50


static func monster_xp(stats: Dictionary) -> int:
	return int(stats.get("max_health", 10)) / 2 + int(stats.get("damage", 2))


## Total XP needed to reach `level` + 1.
static func xp_for_next(level: int) -> int:
	return int(round(260.0 * pow(level, 1.6)))  # about one level up per dungeon level


## A foe's numbers under the heavy rules. Experience stays that of the plain foe (a mimic is worth three).
static func heavy_stats(stats: Dictionary, subtype: int) -> Dictionary:
	var out := stats.duplicate()
	var mimic := subtype == 2
	out["xp"] = monster_xp(stats) * (3 if mimic else 1)
	out["old_max"] = int(round(stats["health"] * 3.4))  # saves from before these numbers
	out["health"] = int(round(stats["health"] * HV_HEALTH * (HV_MIMIC[0] if mimic else HV_BRUTE if is_heavy(subtype) else 1.0)))
	out["max_health"] = out["health"]
	out["damage"] = int(round(stats["damage"] * HV_DAMAGE * (HV_MIMIC[1] if mimic else 1.0)))
	return out


## Difficulty (Normal, Difficult, Nightmare): monster health and damage multipliers. PROVISIONAL.
const DIFFICULTY_HEALTH := [1.0, 1.3, 1.7]
const DIFFICULTY_DAMAGE := [1.0, 1.25, 1.6]


static func monster_stats(subtype: int, tier: int, difficulty: int = 0) -> Dictionary:
	var base: Array = FAMILY.get(subtype, BOSS)
	tier = clampi(tier, 0, 2)
	difficulty = clampi(difficulty, 0, 2)
	var hp := int(round(base[0] * TIER_HEALTH[tier] * DIFFICULTY_HEALTH[difficulty]))
	var dmg := int(round(base[1] * TIER_DAMAGE[tier] * DIFFICULTY_DAMAGE[difficulty]))
	return {"health": hp, "max_health": hp, "damage": dmg, "accuracy": base[2]}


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


static func is_heavy(subtype: int) -> bool:
	return subtype in HEAVY_FAMILIES or not FAMILY.has(subtype)


## Damage a monster deals after the player's defense this turn.
static func incoming_damage(base: int, heavy: bool, blocking: bool) -> int:
	var d := float(base) * (HEAVY_MULTIPLIER if heavy else 1.0)
	if blocking:
		d *= BLOCK_REDUCTION
	return max(0, int(round(d)))


## Player damage with stamina and sneak attack modifiers.
static func outgoing_damage(base: int, stamina: int, monster_awake: bool) -> int:
	var d := float(base)
	if stamina < STAMINA_ATTACK:
		d *= TIRED_DAMAGE
	if not monster_awake:
		d *= SNEAK_MULTIPLIER
	return int(round(d))


## Weapons the player can carry: name -> [min damage, max damage, range in tiles, ammo item or ""].
## Base values provisional; the sword matches SWORD_DAMAGE.
const WEAPONS := {
	"Worn Hammer": [10, 17, 1, ""],  # class starters (hero_kit.gd)
	"Short Blade": [7, 11, 1, ""],
	"Ellon's Spark": [7, 12, 4, ""],
	"Sword": [8, 14, 1, ""],
	"Flaming Sword": [12, 19, 1, ""],
	"Vorpal Sword": [15, 24, 1, ""],
	"War Hammer": [14, 22, 1, ""],
	"Crossbow": [10, 16, 6, "Crossbow Bolts"],
	"Heavy Crossbow": [14, 22, 6, "Crossbow Bolts"],
	"War Bow": [16, 26, 6, "Crossbow Bolts"],
	"Phoenix Eggs": [24, 34, 4, "Phoenix Eggs"],
	"Medusa Scroll": [0, 0, 3, ""],
	"Dragon's Breath": [20, 32, 1, "Gaya's Breath"],
}
## What each weapon does beyond its damage, from its sheet in the original (CodeStrings, "Special:"). Chances and
## multipliers are provisional. Fire hurts the families the Fire spell is best against more.
const FIRE_WEAPONS := ["Flaming Sword", "Phoenix Eggs", "Dragon's Breath"]
const FIRE_BONUS := 1.5
const BOW_KNOCKBACK := 0.3
const SPIN_COST := 15  # "Ammo Usage: 15": energy shared with the wand
const SPIN_DAMAGE := 1.5
const PETRIFY_CHANCE := 0.6
const PETRIFY_BACKFIRE := 0.35  # "unpredictable while under the influence of Ale"
## Not flesh and bone, or too mighty: mimics, slimes, shadows, gargoyles, wraiths, lava dwellers (bosses: no FAMILY).
const STONE_PROOF := [2, 4, 5, 9, 11, 13]


static func fire_damage(weapon: String, damage: int, family: int) -> int:
	if weapon in FIRE_WEAPONS and family in SPELLS["Fire"]["best"]:
		return int(round(damage * FIRE_BONUS))
	return damage


static func can_petrify(family: int) -> bool:
	return FAMILY.has(family) and not family in STONE_PROOF


## Armor damage reduction (best one carried is worn). Kept for reference; the original model is ARMOR_STATS.
const ARMOR := {"Leather Armor": 0.1, "Chainmail Armor": 0.2, "Elven Mail Armor": 0.3, "Dragonscale Armor": 0.4}
## Original armor model (help page "Armor"): deflection = the most damage one hit can lose, durability = hits the
## armor withstands before it stops working; an Armor Kit repairs 75. Values per armor provisional (ROADMAP 4.3).
const ARMOR_STATS := {"Leather Armor": [2, 30], "Chainmail Armor": [4, 60], "Elven Mail Armor": [6, 90],
		"Dragonscale Armor": [9, 120]}
const ARMOR_ORDER := ["Leather Armor", "Chainmail Armor", "Elven Mail Armor", "Dragonscale Armor"]
const ARMOR_KIT_REPAIR := 75


## The best armor carried (worn automatically), or "".
static func best_armor(inventory: Dictionary) -> String:
	var best := ""
	for a in ARMOR_ORDER:
		if inventory.has(a):
			best = a
	return best
## Ring effects from the original item texts.
const RING_STRENGTH := 1.25
const RING_ACCURACY := 25
const RING_DEFENSE := 0.75
const RING_REGEN := 2
const RING_FORTITUDE := 1.5


static func weapon_damage(rng: RandomNumberGenerator, weapon: String, accuracy_bonus: int, crit_bonus := 0) -> Dictionary:
	var w: Array = WEAPONS.get(weapon, WEAPONS["Sword"])
	if rng.randi_range(1, 100) > PLAYER_ACCURACY + accuracy_bonus:
		return {"hit": false, "crit": false, "damage": 0}
	var dmg := rng.randi_range(int(w[0]), int(w[1]))
	var crit := rng.randi_range(1, 100) <= CRIT_CHANCE + crit_bonus
	return {"hit": true, "crit": crit, "damage": dmg * (2 if crit else 1)}


static func armor_reduction(inventory: Dictionary) -> float:
	var best := 0.0
	for a in ARMOR:
		if inventory.has(a):
			best = max(best, ARMOR[a])
	return best


## Wand Ellon spells, from the original help texts (MenuStrings 278-281): damage 10-20, best against families.
## Families: 1 rats/wererats, 5 shadows, 6 hounds/worgs, 7 trolls, 11 wraiths, 13 lava dweller (elemental).
const SPELLS := {
	"Force": {"text": 278, "best": [5, 11], "area": true, "knockback": true, "range": 6},
	"Fire": {"text": 279, "best": [11, 7, 6, 1], "area": true, "knockback": false, "range": 6},
	"Lightning": {"text": 280, "best": [5, 13], "area": false, "knockback": false, "range": 6},
	"Stun": {"text": 281, "best": [5, 11, 13], "area": false, "knockback": false, "range": 6, "stun": 2},
}
const SPELL_ORDER := ["Force", "Fire", "Lightning", "Stun"]
const SPELL_DAMAGE := Vector2i(10, 20)
const SPELL_COST := 30
const WAND_MAX := 100
const WAND_REGEN := 6
const BEST_MULTIPLIER := 2.0


static func spell_damage(rng: RandomNumberGenerator, spell: String, family: int) -> int:
	var d := rng.randi_range(SPELL_DAMAGE.x, SPELL_DAMAGE.y)
	if family in SPELLS[spell]["best"]:
		d = int(round(d * BEST_MULTIPLIER))
	return d
