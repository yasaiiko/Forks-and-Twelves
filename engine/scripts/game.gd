class_name Game
extends Node
## Turn-based game loop: the player acts, then every awake monster acts. Owns monsters, pickups and the HUD.

signal message(text: String)
signal level_cleared

const WAKE_DISTANCE := 7
const MONSTER_STEP_TIME := 0.18
## Sprite frames used for monster states (provisional mapping, see docs/formats/entities.md).
const FRAME_ATTACK := [2, 3]
const FRAME_PAIN := 6
const FRAME_CORPSE := 8

var grid: Grid
var player: GridPlayer
var hud: Hud
var audio: GameAudio
var scripts: ScriptVM
var rng := RandomNumberGenerator.new()

var health := GameRules.PLAYER_HEALTH
var max_health := GameRules.PLAYER_HEALTH
var gold := 0
var effects := Effects.new()
var armor := ""  # worn armor (the best carried)
var armor_durability := 0
var level := 1
var xp := 0
var level_str := 0  # level-up bonuses, in the same points as potions
var level_def := 0
var level_acc := 0
## Breakable objects by cell (barricades, chests, rubble, broken tables): they block until broken.
var breakables := {}
## Remains on the floor (bones, corpses shown by EV_SHOWCORPSE): you walk over them; a blow smashes them.
var remains := {}
## Boulders by cell (pushed one tile with use / attack) and burning tiles (lava, vents).
var boulders := {}
var hazards := {}
var portals := {}  # Fire Portal cells
## Quest Log entries (EV_NOTE), oldest first.
var quest_log: Array = []
var level_name := ""  # shown beside the notes found here
signal cinematic_ended
## Gaya the dragon's mood, 0-255 (EV_SETDRAGONMOOD; 128 at the start).
var dragon_mood := 128
var ring := ""  # the one ring worn ("" = none), as the original's Rings menu
var _haste_free := false  # Potion of Haste: every second action is free (monsters do not act)
var secrets := 0
var seconds := 0.0  # on this visit to the level
var xp_gained := 0
var potions := 0
var large_potions := 0
var kills := 0
var turn := 0
## Carried items by name (rings, armor, weapons, scrolls, quest items).
var inventory := {}
var weapon := "Sword"
var wand_energy := GameRules.WAND_MAX
var spell := "Force"
var _cast_this_turn := false
var stamina := GameRules.STAMINA_MAX
var blocking := false
var dead := false
var cleared := false

## cell -> monster record {name, stats, sprite, cell, awake, alive}
var monsters := {}
## cell -> Array of pickup records {name, kind, amount, nodes}
var pickups := {}
var _monster_total := 0


## Placed things in level order (scripts address them by index).
var entity_list: Array = []
const FLAG_HIDDEN := 0x10  # thing flag: hidden until a script shows it (EV_SHOW)


## Heavy combat rules (GameRules.HV_*), set by main.gd before setup().
var heavy_combat := false
## Real pauses between blow, impact and answer; tests turn them off.
var paced := true
var _striking := false
var techniques := Techniques.new(self)
var _guard_turn := -10
var _marks: Array = []


func setup(level_grid: Grid, p: GridPlayer, entities: Array, seed_value: int = 1) -> void:
	if inventory.is_empty():
		# Direct --map runs start with the kit too.
		inventory = HeroKit.inventory(techniques.hero)
		var stats := HeroKit.progress(techniques.hero)
		level_str = stats[2]
		level_def = stats[3]
		level_acc = stats[4]
		max_health = int(HeroKit.value(techniques.hero, "health", GameRules.PLAYER_HEALTH))
		health = max_health
		spell = str(HeroKit.value(techniques.hero, "spell", spell))
		weapon = weapons_owned()[0]
		potions = max(potions, 1)
	update_armor()
	grid = level_grid
	player = p
	rng.seed = seed_value
	entity_list = entities
	var session := get_tree().root.get_node_or_null("Session")  # by path: tests compile this without autoloads
	var difficulty: int = session.difficulty if session else 0
	for e in entities:
		var t: Dictionary = e["thing"]
		var kind := str(t.get("kind", ""))
		var cell: Vector2i = e["cell"]
		if kind == "breakable" and not (int(t.get("flags", 0)) & FLAG_HIDDEN) \
				and GameRules.BREAKABLES.has(str(t.get("name", ""))):
			breakables[cell] = {"name": str(t["name"]), "nodes": e["nodes"]}
		if kind == "monster_stats" and t.has("panel") and not (int(t.get("flags", 0)) & FLAG_HIDDEN):
			remains[cell] = {"name": str(t.get("name", "Skeleton")), "nodes": e["nodes"]}
		var tname := str(t.get("name", ""))
		var shown := not (int(t.get("flags", 0)) & FLAG_HIDDEN)
		if tname == "Fire Portal":
			portals[cell] = true
		if tname == "Boulder" and shown:
			boulders[cell] = e["nodes"]
		if kind == "hazard" and GameRules.HAZARDS.has(tname) and int(t.get("flags", 0)) == 0:
			hazards[cell] = tname
		if kind == "monster" and e["sprite"] != null:
			var stats := GameRules.monster_stats(int(t.get("subtype", 0)), int(t.get("param", 0)), difficulty)
			if heavy_combat:
				stats = GameRules.heavy_stats(stats, int(t.get("subtype", 0)))
			var sub := int(t.get("subtype", 0))
			var hidden := (int(t.get("flags", 0)) & FLAG_HIDDEN) != 0
			var rec := {"name": str(t.get("name", "Monster")), "stats": stats, "sprite": e["sprite"],
					"cell": cell, "awake": false, "alive": not hidden, "hidden": hidden,
					"heavy": GameRules.is_heavy(sub) or heavy_combat and sub == 2, "winding": false, "stunned": 0, "family": sub,
					"fear": 0, "heal_cd": 0, "fled": false}
			e["monster"] = rec
			if not monsters.has(cell) or not monsters[cell]["alive"]:
				monsters[cell] = rec
			_monster_total += 1
		elif GameRules.PICKUPS.has(str(t.get("name", ""))) or (kind == "item" and str(t.get("name", "")) != ""):
			var spec: Array = GameRules.PICKUPS.get(str(t["name"]), ["item", 1])
			if not pickups.has(cell):
				pickups[cell] = []
			pickups[cell].append({"name": str(t["name"]), "kind": spec[0], "amount": spec[1], "nodes": e["nodes"]})
	for e in entities:
		if int(e["thing"].get("flags", 0)) & FLAG_HIDDEN:
			for n in e["nodes"]:
				n.visible = false
	player.blocked = func(c: Vector2i) -> bool: return is_occupied(c) or breakables.has(c) or boulders.has(c)
	player.acted.connect(_on_player_acted)
	player.attack_requested.connect(player_attack)
	player.item_requested.connect(use_potion)
	player.block_requested.connect(block)
	player.door_bumped.connect(open_door)
	player.cast_requested.connect(cast_spell)
	player.technique_requested.connect(use_technique)
	player.wait_requested.connect(wait)


func monsters_alive() -> int:
	var n := 0
	for m in monsters.values():
		if m["alive"]:
			n += 1
	return n


func is_occupied(cell: Vector2i) -> bool:
	return monsters.has(cell) and monsters[cell]["alive"]


# --- player actions -----------------------------------------------------------
func weapons_owned() -> Array:
	var out := []
	for w in GameRules.WEAPONS:
		if inventory.has(w):
			out.append(w)
	return out if not out.is_empty() else ["Sword"]


func cycle_spell() -> void:
	spell = GameRules.SPELL_ORDER[(GameRules.SPELL_ORDER.find(spell) + 1) % GameRules.SPELL_ORDER.size()]
	var t := UiText.menu(int(GameRules.SPELLS[spell]["text"]))
	_say(t if t != "" else "Spell: %s" % spell)
	_refresh_hud()


## Wand Ellon: casts the selected spell at the monster in front (Lightning reaches down the line).
func cast_spell() -> void:
	if dead or _striking:
		return
	_lower_guard()
	var cost := GameRules.MAGE_SPELL_COST if techniques.hero == "mage" else GameRules.SPELL_COST
	if wand_energy < cost:
		_say(UiText.code(27, "Not enough energy to cast spells."))
		return
	var spec: Dictionary = GameRules.SPELLS[spell]
	if audio:
		audio.play_spell(spell)
	if player and player.viewmodel:
		player.viewmodel.cast_flash()
	var t := _target_in_line(int(spec["range"]))
	wand_energy -= cost
	_cast_this_turn = true
	if paced:
		await _bolt(spell, SPELL_COLORS.get(spell, Color.WHITE), 1.0)
	if t.x < 0:
		_end_player_turn()  # it burst against the wall
		return
	var m: Dictionary = monsters[t]
	var targets := [m]
	if spec["area"]:
		for d in Grid.DIRS:
			var n: Vector2i = t + d
			if is_occupied(n) and n != player.cell:
				targets.append(monsters[n])
	for k in targets.size():
		var mm: Dictionary = targets[k]
		var dmg := GameRules.spell_damage(rng, spell, int(mm.get("family", -1)))
		if k > 0:
			dmg = dmg / 2
		if heavy_combat:
			dmg = int(dmg * GameRules.HV_SPELL * float(HeroKit.value(techniques.hero, "magic", 1.0)))
			if spell == "Stun":
				mm["winding"] = false  # cuts short the blow that was coming
			_hit_posture(mm, float(GameRules.HV_SPELL_POSTURE[spell]) * (GameRules.HV_POSTURE_HEAVY if mm["heavy"] else 1.0))
		mm["awake"] = true
		mm["stats"]["health"] -= dmg
		_spell_flash(mm["sprite"].position)
		_damage_number(mm["sprite"].position, dmg, SPELL_COLORS.get(spell, Color.WHITE))
		if mm["stats"]["health"] <= 0:
			_kill(mm)
		else:
			_say(UiText.msg("spell_hit", [spell, UiText.item(mm["name"]), dmg]))
			if spec.has("stun"):
				mm["stunned"] = int(spec["stun"])
	if spec["knockback"] and m["alive"]:
		var dir: Vector2i = Grid.DIRS[player.facing]
		var dest: Vector2i = m["cell"] + dir
		if grid.can_step(m["cell"], player.facing) and not is_occupied(dest):
			monsters.erase(m["cell"])
			m["cell"] = dest
			monsters[dest] = m
			m["sprite"].create_tween().tween_property(m["sprite"], "position",
					Grid.cell_to_world(dest, grid.floor_at(dest)), 0.15)
	if m["alive"]:
		_msfx(m, "pain")
	_end_player_turn()


## The wand's projectile: it flies from the hand to the first foe or wall, and bursts there.
func _bolt(kind: String, color: Color, size: float) -> void:
	var c := player.cell
	var tiles := 0
	while tiles < 8 and grid.can_step(c, player.facing):
		c = Grid.neighbor(c, player.facing, 0)
		tiles += 1
		if is_occupied(c) or breakables.has(c) or boulders.has(c):
			break
	var ahead: Vector3 = Grid.cell_to_world(Grid.DIRS[player.facing], 0.0) - Grid.cell_to_world(Vector2i.ZERO, 0.0)
	var eye := GridPlayer.EYE_HEIGHT
	var from := Grid.cell_to_world(player.cell, grid.floor_at(player.cell) + eye - 0.13) + ahead * 0.55
	var to := Grid.cell_to_world(c, grid.floor_at(c) + eye - 0.1) + ahead * (-0.15 if is_occupied(c) else 0.4)
	var ball := Fx.bolt(kind, color, size)
	add_child(ball)
	ball.position = from
	ball.basis = Basis.looking_at(ahead)
	ball.scale = Vector3.ONE * 0.45
	var time := 0.14 + 0.09 * tiles
	_striking = true
	player.hold(time + 0.05)
	var tw := ball.create_tween()
	tw.tween_property(ball, "position", to, time)
	tw.parallel().tween_property(ball, "scale", Vector3.ONE, minf(0.18, time))
	tw.tween_property(ball, "scale", Vector3.ONE * 1.7, 0.12)
	tw.parallel().tween_property(ball.get_node("Picture"), "modulate:a", 0.0, 0.16)
	tw.tween_callback(ball.queue_free)
	await get_tree().create_timer(time).timeout
	_striking = false


const SPELL_COLORS := {"Force": Color(0.7, 0.8, 1.0), "Fire": Color(1.0, 0.45, 0.1),
		"Lightning": Color(0.6, 0.75, 1.0), "Stun": Color(0.9, 0.6, 1.0)}


func _spell_flash(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = SPELL_COLORS.get(spell, Color.WHITE)
	light.light_energy = 6.0
	light.omni_range = 4.0
	light.position = at + Vector3(0, 0.5, 0)
	get_tree().current_scene.add_child(light)
	var tw := light.create_tween()
	tw.tween_property(light, "light_energy", 0.0, 0.5)
	tw.finished.connect(light.queue_free)
	if spell == "Fire":
		var f := Fx.fire(2.0)
		f.position = at + Vector3(0, 0.2, 0)
		get_tree().current_scene.add_child(f)
		get_tree().create_timer(1.2).timeout.connect(f.queue_free)


func cycle_weapon() -> void:
	var owned := weapons_owned()
	weapon = owned[(owned.find(weapon) + 1) % owned.size()]
	_say(UiText.msg("weapon", [UiText.item(weapon)]))
	_refresh_hud()


func select_weapon(slot: int) -> void:
	var owned := weapons_owned()
	if slot < owned.size():
		weapon = owned[slot]
		_say(UiText.msg("weapon", [UiText.item(weapon)]))
		_refresh_hud()


## First awake-or-not living monster in a straight line within `reach` tiles (walls and doors stop it).
func _target_in_line(reach: int) -> Vector2i:
	var c := player.cell
	for i in reach:
		if not grid.can_step(c, player.facing):
			break
		c = Grid.neighbor(c, player.facing, 0)
		if is_occupied(c):
			return c
	return Vector2i(-1, -1)


func player_attack() -> void:
	if dead or _striking:
		return
	_lower_guard()
	var w: Array = GameRules.WEAPONS.get(weapon, GameRules.WEAPONS["Sword"])
	if heavy_combat and paced and _target_in_line(int(w[2])).x >= 0:
		# The weight of the blow: it takes a moment to land.
		_striking = true
		player.hold(0.22)
		if player.viewmodel:
			player.viewmodel.wind_up(0.2)
		await get_tree().create_timer(0.2).timeout
		_striking = false
		if dead:
			return
	var ranged: bool = int(w[2]) > 1
	var ahead := Grid.neighbor(player.cell, player.facing, 0)
	if (ranged or weapon == "Dragon's Breath") and _target_in_line(int(w[2])).x < 0 and scripts and scripts.has_event(ahead) \
			and not breakables.has(ahead) and not boulders.has(ahead):
		scripts.on_use(ahead, player.facing)  # levers, notes and people do not need a short-range weapon
		return
	if weapon in ["Phoenix Eggs", "Medusa Scroll", "Dragon's Breath"]:
		_special_attack(w)
		return
	if weapon == "War Hammer" and _spin_attack():
		return
	if ranged and not (weapon == "Ellon's Spark" and (breakables.has(ahead) or remains.has(ahead) or boulders.has(ahead)) and not is_occupied(ahead)):
		var ammo: String = w[3]
		if ammo != "" and inventory.get(ammo, 0) <= 0:
			_out_of_ammo(ammo)
			return
		var t := _target_in_line(int(w[2]))
		if ammo != "":
			inventory[ammo] = inventory[ammo] - 1
		if weapon == "Ellon's Spark" and paced:
			_wsfx("fire")
			player.swing()
			await _bolt("Force", Color(0.55, 0.6, 1.0), 0.55)
			if t.x >= 0:
				_strike(monsters[t])
			_end_player_turn()
			return
		if t.x < 0:
			_wsfx("fire")
			player.swing()
			_say(UiText.msg("bolt_dark"))
			_end_player_turn()
			return
		_strike(monsters[t])
		player.swing()
		_end_player_turn()
		return
	var target := Grid.neighbor(player.cell, player.facing, 0)
	if boulders.has(target):
		_push_boulder(target)
		return
	if remains.has(target) and not is_occupied(target) and not breakables.has(target):
		_smash_remains(target)
		player.swing()
		_end_player_turn()
		return
	if breakables.has(target) and not is_occupied(target):
		_break(target)
		player.swing()
		_end_player_turn()
		return
	if not is_occupied(target):
		if scripts and scripts.has_event(target):
			# Interact with what is in front (lever, note, NPC, mechanism) instead of swinging.
			scripts.on_use(target, player.facing)
			return
		_wsfx("miss")
		player.swing()
		_say(UiText.msg("swing_air"))
		_end_player_turn()
		return
	_strike(monsters[target])
	player.swing()
	_end_player_turn()


## Strength, defence (percent) and accuracy (chance to hit) as they stand now, for the tool belt.
func figures() -> Array:
	var accuracy: int = GameRules.PLAYER_ACCURACY + effects.accuracy() + level_acc \
			+ (GameRules.RING_ACCURACY if ring == "Ring of Accuracy" else 0) + (GameRules.HV_ACCURACY if heavy_combat else 0)
	return [effects.strength() + level_str, effects.defense() + level_def, clampi(accuracy, 0, 100)]


# --- heavy combat ---------------------------------------------------------------

func use_technique() -> void:
	if dead or _striking or not heavy_combat:
		return
	_lower_guard()
	techniques.use()
	_refresh_hud()


## A foe's blow hits whatever else stands on the tiles it was aimed at.
func _sweep(m: Dictionary) -> void:
	for c in m.get("aim", []):
		if c != player.cell and is_occupied(c) and not is_same(monsters[c], m):
			_say(UiText.msg("friendly", [UiText.item(m["name"]), UiText.item(monsters[c]["name"])]))
			_hurt(monsters[c], int(m["stats"]["damage"] * GameRules.HV_FRIENDLY), Color(1.0, 0.6, 0.3), 40.0)


## The player's blow under the heavy rules: more on a foe recovering from its own, a finishing blow on a broken one.
func _heavy_blow(m: Dictionary, damage: int) -> int:
	if int(m.get("broken", 0)) > 0:
		m["broken"] = 0
		m["posture"] = 0.0
		m["stunned"] = 1
		_say(UiText.msg("finisher"))
		techniques.gain("finisher")
		_sfx("finisher", m["sprite"].position)
		_impact(1.6)
		return int(round(damage * GameRules.HV_FINISHER))
	if m.get("guarding", false):
		m["guarding"] = false
		_sfx("block", m["sprite"].position)
		if GameRules.posture_damage(weapon, false) < GameRules.HV_GUARD_BREAKER:
			_say(UiText.msg("foe_blocks", [UiText.item(m["name"])]))
			_hit_posture(m, GameRules.posture_damage(weapon, bool(m["heavy"])) * 0.5)
			return maxi(1, int(damage * GameRules.HV_GUARDED))
		_say(UiText.msg("guard_beaten", [UiText.item(m["name"])]))
		_hit_posture(m, GameRules.posture_damage(weapon, bool(m["heavy"])) * 0.5)
	m["blows"] = int(m.get("blows", 0)) + 1
	if int(m.get("recover", 0)) > 0:
		damage = int(round(damage * GameRules.HV_OPENING))
	techniques.gain("hit")
	_hit_posture(m, GameRules.posture_damage(weapon, bool(m["heavy"])))
	_impact(1.0)
	return damage


func _hit_posture(m: Dictionary, amount: float) -> void:
	if int(m.get("broken", 0)) > 0 or m.get("stone", false):
		return
	m["posture"] = float(m.get("posture", 0.0)) + amount
	m["posture_hit"] = turn
	if m["posture"] >= 100.0:
		m["posture"] = 100.0
		m["broken"] = GameRules.HV_BROKEN_TURNS
		m["winding"] = false
		m["recover"] = 0
		_say(UiText.msg("broken", [UiText.item(m["name"])]))
		_sfx("posture_break", m["sprite"].position)
		_flash(m["sprite"], FRAME_PAIN)


## A short stop and a jolt when a blow lands.
func _impact(strength: float) -> void:
	if not paced or player == null:
		return
	player.jolt(strength)
	Engine.time_scale = 0.06
	get_tree().create_timer(0.045 + 0.035 * strength, true, false, true).timeout.connect(func(): Engine.time_scale = 1.0)


func _exit_tree() -> void:
	Engine.time_scale = 1.0


## The tiles a foe's blow will land on: yours, and for the heavy ones those beside it too (a wide swing).
func _aim(m: Dictionary) -> Array:
	var out := [player.cell]
	if m["heavy"]:
		var toward: Vector2i = player.cell - m["cell"]
		for side in [Vector2i(toward.y, toward.x), Vector2i(-toward.y, -toward.x)]:
			var c: Vector2i = player.cell + side
			if grid.is_walkable(c):
				out.append(c)
	return out


## One monster's turn next to the player or with a blow under way. Returns true when that was its turn.
func _heavy_turn(m: Dictionary, d: int) -> bool:
	if int(m.get("broken", 0)) > 0:
		m["broken"] = int(m["broken"]) - 1
		if int(m["broken"]) == 0:
			m["posture"] = 40.0  # on its feet again, still shaken
		return true
	if int(m.get("posture_hit", -9)) < turn - 1:
		m["posture"] = maxf(0.0, float(m.get("posture", 0.0)) - GameRules.HV_POSTURE_RECOVERY)
	if int(m.get("recover", 0)) > 0:
		m["recover"] = int(m["recover"]) - 1
		return true
	var fighter: bool = int(m.get("family", -1)) in GameRules.HV_GUARD_FAMILIES
	m["guarding"] = false
	if m["winding"]:
		if fighter and not m.get("held", false) and rng.randf() < GameRules.HV_DELAY:
			m["held"] = true
			m["sprite"].set_meta("hold", 2.5)
			_say(UiText.msg("holds_blow", [UiText.item(m["name"])]))
			return true
		if player.cell in m.get("aim", []):
			var health_before := health
			_monster_attack(m)
			_sweep(m)
			if m["alive"] and m["heavy"] and health < health_before:
				m["recover"] = 1
		else:
			m["winding"] = false
			m["recover"] = 1
			_attack_anim(m)
			_sfx("whiff", m["sprite"].position)
			_say(UiText.msg("whiff", [UiText.item(m["name"])]))
			_sweep(m)
		return true
	if d == 1 and not effects.has_flag("invisible"):
		if fighter and int(m.get("blows", 0)) >= 2:
			m["blows"] = 0
			m["guarding"] = true
			_say(UiText.msg("foe_guards", [UiText.item(m["name"])]))
			return true
		m["winding"] = true
		m["held"] = false
		m["aim"] = _aim(m)
		_flash(m["sprite"], FRAME_ATTACK[0])
		m["sprite"].set_meta("hold", 2.5)
		_msfx(m, "alert")
		_sfx("windup", m["sprite"].position)
		return true
	return false


## Guarding the blow: raised this very turn it is a perfect parry; held longer it costs stamina. Either hurts posture.
func _parry(m: Dictionary) -> bool:
	var perfect := _guard_turn == turn
	m["winding"] = false
	_attack_anim(m)
	_sfx("parry" if perfect else "block", m["sprite"].position)
	_impact(1.3 if perfect else 0.8)
	techniques.gain("parry" if perfect else "block")
	_hit_posture(m, (GameRules.HV_PERFECT_PARRY if perfect else GameRules.HV_PARRY) * (GameRules.HV_POSTURE_HEAVY if m["heavy"] else 1.0))
	if perfect:
		m["recover"] = 1
		_say(UiText.msg("parry", [UiText.item(m["name"])]))
		return true
	stamina = max(0, stamina - GameRules.STAMINA_BLOCK)
	m["winding"] = bool(m["heavy"])  # a heavy blow still drives through a tired guard (reduced)
	return not m["heavy"]


## Red tiles under every blow that is coming.
func _refresh_marks() -> void:
	for n in _marks:
		if is_instance_valid(n):
			n.queue_free()
	_marks.clear()
	if not heavy_combat or dead:
		return
	var seen := {}
	for m in monsters.values():
		if not (m["alive"] and m["winding"]):
			continue
		for c in m.get("aim", []):
			if not seen.has(c):
				seen[c] = true
				var mark := Fx.danger_tile()
				mark.position = Grid.cell_to_world(c, grid.floor_at(c) + 0.015)
				add_child(mark)
				_marks.append(mark)


## The weapon to fall back on: the first carried that needs no ammunition.
func _trusty() -> String:
	for w in weapons_owned():
		if GameRules.WEAPONS[w][3] == "" and int(GameRules.WEAPONS[w][1]) > 0:
			return w
	return "Sword"


func _out_of_ammo(ammo: String) -> void:
	_say(UiText.msg("no_ammo", [UiText.item(ammo)]))
	_wield(_trusty())


func _wield(item: String) -> void:
	weapon = item
	if player and player.viewmodel:
		player.viewmodel.set_weapon(item)
	_refresh_hud()


## Damage from something other than a plain blow: blasts, breath, the hammer's spin.
func _hurt(m: Dictionary, damage: int, color: Color, posture := -1.0) -> void:
	m["awake"] = true
	if m.get("stone", false):
		damage = int(m["stats"]["health"])
	if heavy_combat:
		_hit_posture(m, GameRules.posture_damage(weapon, bool(m.get("heavy", false))) if posture < 0.0
				else posture * (GameRules.HV_POSTURE_HEAVY if m.get("heavy", false) else 1.0))
		_impact(0.6)
	m["stats"]["health"] -= damage
	_damage_number(m["sprite"].position, damage, color)
	_hit_tint(m["sprite"])
	if m["stats"]["health"] <= 0:
		_kill(m)
	else:
		_say(UiText.msg("hit", [UiText.item(m["name"]), damage]))
		_flash(m["sprite"], FRAME_PAIN)
		_msfx(m, "pain")


func _blast(where: Vector3) -> void:
	var was := spell
	spell = "Fire"
	_spell_flash(where)
	spell = was


## The weapons that do not strike blows: Phoenix Eggs burst, the Medusa Scroll turns to stone, the Dragon's Breath burns
## what stands before you.
func _special_attack(w: Array) -> void:
	var ammo: String = w[3]
	if ammo != "" and int(inventory.get(ammo, 0)) <= 0:
		_out_of_ammo(ammo)
		return
	var t := _target_in_line(int(w[2]))
	if t.x < 0 and weapon != "Dragon's Breath":
		_say(UiText.msg("no_target"))
		return
	if ammo != "":
		inventory[ammo] = int(inventory[ammo]) - 1
		if int(inventory[ammo]) <= 0:
			inventory.erase(ammo)
	effects.break_invisibility()
	_wsfx("fire")
	player.swing()
	var used := weapon
	match used:
		"Phoenix Eggs":
			# "Explosive fire damage at target and surrounding tiles": anyone beside it, you included.
			_blast(monsters[t]["sprite"].position)
			for x in [-1, 0, 1]:
				for y in [-1, 0, 1]:
					var c: Vector2i = t + Vector2i(x, y)
					var dmg := rng.randi_range(int(w[0]), int(w[1]))
					if c != t:
						dmg /= 2
					if is_occupied(c):
						_hurt(monsters[c], GameRules.fire_damage(used, dmg, int(monsters[c].get("family", -1))), SPELL_COLORS["Fire"])
					elif c == player.cell:
						_burn_player(dmg / 2)
		"Medusa Scroll":
			_medusa(monsters[t])
		"Dragon's Breath":
			# "Point Blank Area of Effect": the tile ahead and those on its sides.
			var front := Grid.neighbor(player.cell, player.facing, 0)
			_blast(Grid.cell_to_world(front, grid.floor_at(front)))
			if grid.can_step(player.cell, player.facing) or is_occupied(front):
				for side in [0, 1, 3]:
					var c: Vector2i = front if side == 0 else Grid.neighbor(front, player.facing, side)
					if is_occupied(c) and (side == 0 or grid.can_step(front, posmod(player.facing + side, 4))):
						var dmg := rng.randi_range(int(w[0]), int(w[1]))
						_hurt(monsters[c], GameRules.fire_damage(used, dmg, int(monsters[c].get("family", -1))), SPELL_COLORS["Fire"])
	if not weapon in weapons_owned():
		_wield(_trusty())  # the last egg
	_end_player_turn()


func _burn_player(damage: int) -> void:
	health = max(1, health - damage)
	_say(UiText.code(132, "It burns!"))
	player.hurt()


func _medusa(m: Dictionary) -> void:
	if effects.is_drunk() and rng.randf() < GameRules.PETRIFY_BACKFIRE:
		# The drunk reader looks at it himself: two turns as a statue.
		_say(UiText.code(93, "Petrified!"))
		player.hurt()
		_monsters_act()
		_monsters_act()
		return
	m["awake"] = true
	if not GameRules.can_petrify(int(m.get("family", -1))):
		_say(UiText.msg("no_stone", [UiText.item(m["name"])]))
	elif rng.randf() < GameRules.PETRIFY_CHANCE:
		_petrify(m)
		_say("%s: %s" % [UiText.item(m["name"]), UiText.code(93, "Petrified!")])
	else:
		_say(UiText.msg("miss", [UiText.item(m["name"])]))


## A statue stays where it is until a blow shatters it.
func _petrify(m: Dictionary) -> void:
	m["stone"] = true
	m["awake"] = false
	m["winding"] = false
	var sp = m["sprite"]
	if sp == null:
		return
	sp.set_meta("idle_frames", 1)
	if sp is Sprite3D:
		sp.modulate = Color(0.5, 0.52, 0.5)
	elif sp is GeometryInstance3D:
		sp.set_instance_shader_parameter("tint", Vector3(0.42, 0.46, 0.44))


## War Hammer, surrounded (two foes or more beside you): a spin that hits and throws back all of them. Uses the energy
## it shares with the wand; without it, the plain blow.
func _spin_attack() -> bool:
	var around := []
	for d in 4:
		var c: Vector2i = player.cell + Grid.DIRS[d]
		if is_occupied(c) and grid.can_step(player.cell, d):
			around.append([d, monsters[c]])
	if around.size() < 2 or wand_energy < GameRules.SPIN_COST:
		return false
	wand_energy -= GameRules.SPIN_COST
	_cast_this_turn = true
	effects.break_invisibility()
	_wsfx("spin")
	player.swing()
	var w: Array = GameRules.WEAPONS["War Hammer"]
	for a in around:
		var dmg := int(round(rng.randi_range(int(w[0]), int(w[1])) * GameRules.SPIN_DAMAGE))
		_hurt(a[1], dmg, Color(1.0, 0.8, 0.4))
		if a[1]["alive"]:
			_knock_back(a[1], int(a[0]))
	_end_player_turn()
	return true


func _strike(m: Dictionary) -> void:
	if m.get("stone", false):
		_wsfx("hit_tough", m["sprite"].position)
		_hurt(m, int(m["stats"]["health"]), Color(0.8, 0.8, 0.8))
		return
	var ambushed := bool(m.get("ambushed", false))  # the rogue stepped behind it
	m["ambushed"] = false
	if ambushed:
		m["guarding"] = false
	var acc_bonus: int = (GameRules.RING_ACCURACY if ring == "Ring of Accuracy" else 0) + effects.accuracy() + level_acc
	if heavy_combat:
		acc_bonus += 100 if int(m.get("broken", 0)) > 0 or ambushed else GameRules.HV_ACCURACY
	var r := GameRules.weapon_damage(rng, weapon, acc_bonus,
			int(HeroKit.value(techniques.hero, "crit", 0)))
	if ring == "Ring of Strength" and r["hit"]:
		r["damage"] = int(round(r["damage"] * GameRules.RING_STRENGTH))
	if r["hit"] and effects.strength() + level_str != 0:
		# Potions, ale and levels: +N strength = +N % damage (provisional scale).
		r["damage"] = max(1, int(round(r["damage"] * (1.0 + (effects.strength() + level_str) / 100.0))))
	effects.break_invisibility()  # attacking reveals you
	var where: Vector3 = m["sprite"].position
	var sneak: bool = not m["awake"] or ambushed
	var fam: int = int(m.get("family", -1))
	if r["hit"] and not sneak and GameRules.DODGE.has(fam) and rng.randf() < float(GameRules.DODGE[fam]):
		r["hit"] = false
		_say(UiText.code(100, "%1 dodged!").replace("%1", UiText.item(m["name"])))
	var finishing: bool = heavy_combat and int(m.get("broken", 0)) > 0  # never a weak blow, however tired
	if r["hit"]:
		r["damage"] = GameRules.outgoing_damage(r["damage"], GameRules.STAMINA_MAX if finishing or ambushed else stamina, not sneak)
		r["damage"] = GameRules.fire_damage(weapon, r["damage"], fam)
		if heavy_combat:
			r["damage"] = _heavy_blow(m, int(r["damage"]))
	if stamina < GameRules.STAMINA_ATTACK and not finishing:
		_say(UiText.msg("exhausted"))
	stamina = max(0, stamina - GameRules.STAMINA_ATTACK)
	if sneak and r["hit"]:
		_say(UiText.msg("sneak"))
	if not m["awake"]:
		_msfx(m, "alert")
	m["awake"] = true
	var ranged_weapon: bool = int(GameRules.WEAPONS.get(weapon, [0, 0, 1, ""])[2]) > 1
	if ranged_weapon and not (weapon == "Ellon's Spark" and paced):  # the spark already sounded as it left
		_wsfx("fire")
	if not r["hit"]:
		if not ranged_weapon:
			_wsfx("miss")
		_say(UiText.msg("miss", [UiText.item(m["name"])]))
	else:
		m["stats"]["health"] -= r["damage"]
		if effects.has_flag("drain"):
			health = min(max_health, health + max(1, int(r["damage"]) / 2))  # Parasitic Brew (half, provisional)
		if m["stats"]["health"] > 0 and ring == "Ring of Intimidation" and rng.randf() < GameRules.RING_PROC:
			m["fear"] = rng.randi_range(3, 5)
			_say(UiText.code(116, "%1 is intimidated!").replace("%1", UiText.item(m["name"])))
		if m["stats"]["health"] > 0 and ring == "Ring of Force" and rng.randf() < GameRules.RING_PROC:
			_knock_back(m)
		elif m["stats"]["health"] > 0 and (weapon == "War Hammer" or weapon == "War Bow" and rng.randf() < GameRules.BOW_KNOCKBACK):
			_knock_back(m)
		if not ranged_weapon:
			_wsfx("hit_tough" if bool(m.get("heavy", false)) else "hit", where)
		_damage_number(where, r["damage"], Color(1.0, 0.95, 0.5) if not r["crit"] else Color(1.0, 0.5, 0.2))
		_hit_tint(m["sprite"])
		if m["stats"]["health"] <= 0:
			_kill(m)
			if fam in BEAST_FAMILIES:
				_wand_react(WAND_BEAST)
			elif r["crit"] or int(m["stats"]["health"]) <= -8:
				_wand_react(WAND_GORE)
			else:
				_wand_react(WAND_SHOT if ranged_weapon else WAND_KILL)
		else:
			_wand_react(WAND_HIT)
			_say(UiText.msg("crit" if r["crit"] else "hit", [UiText.item(m["name"]), r["damage"]]))
			_flash(m["sprite"], FRAME_PAIN)
			_msfx(m, "pain")


## Raise the guard: it stays up (frontal damage reduced, wound-up heavy attacks parried) until the player does
## something else.
func _lower_guard() -> void:
	if blocking and player.viewmodel:
		player.viewmodel.guard(false)
	blocking = false


func block() -> void:
	if dead:
		return
	if stamina < GameRules.STAMINA_BLOCK:
		_say(UiText.msg("too_tired"))
		return
	stamina -= GameRules.STAMINA_BLOCK
	blocking = true
	_guard_turn = turn + 1  # the turn that ends now
	if player.viewmodel:
		player.viewmodel.guard(true)
	_say(UiText.msg("guard"))
	_end_player_turn()


func wait() -> void:
	if dead:
		return
	_lower_guard()
	stamina = min(GameRules.STAMINA_MAX, stamina + GameRules.STAMINA_REGEN_WAIT - GameRules.STAMINA_REGEN)
	_end_player_turn()


func _entity(index: int):
	return entity_list[index] if index >= 0 and index < entity_list.size() else null


## EV_SHOWCORPSE: a monster lies dead where it was placed (the intro's fallen orcs): its corpse frame, not a foe.
func show_corpse(index: int) -> void:
	var e = _entity(index)
	if e == null or e["sprite"] == null:
		return
	var sp = e["sprite"]
	sp.visible = true
	sp.set_meta("idle_frames", 1)
	sp.frame = min(FRAME_CORPSE, sp.hframes - 1)
	if e.has("monster"):
		var m: Dictionary = e["monster"]
		m["alive"] = false
		m["hidden"] = false
		if monsters.get(m["cell"]) == m:
			monsters.erase(m["cell"])
		_monster_total -= 1
	remains[e["cell"]] = {"name": str(e["thing"].get("name", "")), "nodes": [sp]}
	_refresh_hud()


func _smash_remains(cell: Vector2i) -> void:
	var r: Dictionary = remains[cell]
	remains.erase(cell)
	var where := Grid.cell_to_world(cell, grid.floor_at(cell) + 0.2)
	for n in r["nodes"]:
		if is_instance_valid(n):
			if r.get("corpse", false):
				n.visible = false  # a monster's sprite: its record still refers to it
			else:
				n.queue_free()
	var puff := Fx.dust()
	puff.position = where
	puff.one_shot = true
	puff.emitting = true
	add_child(puff)
	get_tree().create_timer(2.0).timeout.connect(puff.queue_free)
	# Bones crumble into brown splinters; a corpse bursts in green gore.
	var bones: bool = not r.get("corpse", false) and ("Skeleton" in str(r["name"]) or "Bone" in str(r["name"]))
	_burst(where + Vector3(0, 0.15, 0), "bone" if bones else "gore", 16 if bones else 22)
	_wsfx("hit_solid", where)
	_sfx("breakable", where)
	_say(UiText.code(140, "%1 destroyed!").replace("%1", UiText.item(str(r["name"]))))


## EV_LERPSPRITE: a sprite glides to the centre of a tile over `seconds` (cutscenes: the intro ghost comes up to you
## and leaves through the door; boulders roll). Monsters keep their place in the grid.
func move_entity(index: int, cell: Vector2i, seconds: float) -> void:
	var e = _entity(index)
	if e == null or grid == null:
		return
	var to := Grid.cell_to_world(cell, grid.floor_at(cell))
	var model := str(e["thing"].get("kind", "")) == "npc" and bool(e["thing"].get("prop", false))
	for n in e["nodes"]:
		if n is Node3D:
			var dest: Vector3 = Vector3(to.x, n.position.y - grid.floor_at(e["cell"]) + grid.floor_at(cell), to.z)
			var tw: Tween = n.create_tween().set_trans(Tween.TRANS_SINE)
			var step: Vector3 = dest - n.position
			if model and n is MeshInstance3D and Vector2(step.x, step.z).length() > 0.01:
				# A character drawn as a model first turns to where it is going, then walks there facing ahead
				# (face_npcs leaves it alone until it arrives).
				var from_yaw: float = n.rotation.y
				var to_yaw: float = atan2(step.x, step.z) + NPC_FACING
				tw.tween_method(func(t: float): n.rotation.y = lerp_angle(from_yaw, to_yaw, t), 0.0, 1.0, NPC_TURN_TIME)
				n.set_meta("walking_until", Time.get_ticks_msec() + int((NPC_TURN_TIME + seconds) * 1000.0) + 300)
			tw.tween_property(n, "position", dest, max(0.05, seconds))
	if e.has("monster"):
		var m: Dictionary = e["monster"]
		if monsters.get(m["cell"]) == m:
			monsters.erase(m["cell"])
		m["cell"] = cell
		monsters[cell] = m
	e["cell"] = cell


## EV_SHOW / EV_HIDE: script-controlled visibility (NPCs entering scenes, ambushes, removed obstacles).
func set_entity_visible(index: int, value: bool) -> void:
	var e = _entity(index)
	if e == null:
		return
	if not value:
		# A character still walking (it turns first, then glides) vanishes once it has arrived: the intro ghost
		# fades out after passing through the door, not in front of it.
		var until := 0
		for n in e["nodes"]:
			if is_instance_valid(n):
				until = max(until, int(n.get_meta("walking_until", 0)))
		var left := until - Time.get_ticks_msec()
		if left > 0:
			get_tree().create_timer(left / 1000.0).timeout.connect(func(): set_entity_visible(index, false))
			return
	for n in e["nodes"]:
		n.visible = value
	var t: Dictionary = e["thing"]
	if str(t.get("kind", "")) == "monster_stats" and t.has("panel"):
		if value:
			remains[e["cell"]] = {"name": str(t.get("name", "Skeleton")), "nodes": e["nodes"]}
		else:
			remains.erase(e["cell"])
	if e.has("monster"):
		var m: Dictionary = e["monster"]
		if value and m["hidden"]:
			m["hidden"] = false
			m["alive"] = true
			if not is_occupied(m["cell"]):
				monsters[m["cell"]] = m
		elif not value and m["alive"]:
			m["alive"] = false
			m["hidden"] = true


func give_item(item_name: String, amount: int) -> void:
	if amount == 0:
		amount = 1
	var have: int = inventory.get(item_name, 0) + amount
	if have > 0:
		inventory[item_name] = have
	else:
		inventory.erase(item_name)
	if amount > 0:
		_sfx("pickup")
		_say(UiText.msg("received", [UiText.item(item_name), (" x%d" % amount) if amount > 1 else ""]))
	else:
		_say(UiText.msg("taken", [UiText.item(item_name)]))


## Rune lock outcome: a wrong code hurts (the original help warns of "bodily harm"; amount provisional).
const RUNE_LOCK_DAMAGE := 10


func rune_lock_result(ok: bool) -> void:
	if ok:
		_sfx("pickup")
		_say(UiText.msg("rune_ok"))
		return
	_sfx("player_hurt")
	health = max(1, health - RUNE_LOCK_DAMAGE)
	if player:
		player.hurt()
	_say(UiText.msg("rune_bad", [RUNE_LOCK_DAMAGE]))
	_refresh_hud()

## The living monster the player faces (up to 3 tiles ahead in a clear line), for the HUD's enemy bar.
func target_info() -> Dictionary:
	if player == null or dead:
		return {}
	var c: Vector2i = player.cell
	for i in 3:
		if not grid.can_step(c, player.facing):
			return {}
		c = Grid.neighbor(c, player.facing, 0)
		if monsters.has(c):
			var m: Dictionary = monsters[c]
			if not m["alive"]:
				return {}
			var st: Dictionary = m["stats"]
			return {"name": UiText.item(str(m["name"])) + (UiText.msg("on_guard") if m.get("guarding", false) else ""),
				"ratio": float(st["health"]) / max(1.0, float(st.get("max_health", st["health"]))),
				"posture": float(m.get("posture", 0.0)) / 100.0 if heavy_combat else -1.0,
				"broken": int(m.get("broken", 0)) > 0}
	return {}


## Gaya's store: an item bought (health potions are counted apart).
func buy(item: String, amount: int) -> void:
	if item == "Health Potion":
		potions += amount
	elif item == "Lg. Health Potion":
		large_potions += amount
	else:
		inventory[item] = int(inventory.get(item, 0)) + amount
	_sfx("gold")
	_say(UiText.msg("received", [UiText.item(item), (" x%d" % amount) if amount > 1 else ""]))
	_refresh_hud()


## EV_NOTE: a new Quest Log entry (shown once, kept for the Quest Log in the tool belt).
## Each entry keeps where it was found and the words just read there (the scroll itself): [note, place, words].
func add_note(text: String, words := "") -> void:
	var place: String = level_name
	for e in quest_log:
		if e is Array and e[0] == text and e[1] == place or e is String and e == text:
			return
	quest_log.append([text, place, words if words != text else ""])
	_say(UiText.code(200, "An entry has been added to the Quest Log.").get_slice("\n", 0))


## Wear the best armor carried; new armor comes at full durability.
func update_armor() -> void:
	var best := GameRules.best_armor(inventory)
	if best != armor:
		armor = best
		armor_durability = int(GameRules.ARMOR_STATS[best][1]) if best != "" else 0


func armor_max() -> int:
	return int(GameRules.ARMOR_STATS[armor][1]) if armor != "" else 0


## One turn of potions, ale and status effects.
func _tick_effects() -> void:
	if dead:
		return
	if ring == "Sarbok's Ring":
		effects.apply("Sarbok's Brew")  # the ring keeps its wearer drunk
	var res: Dictionary = effects.tick()
	if int(res["heal"]) > 0:
		health = min(max_health, health + int(res["heal"]))
	if int(res["damage"]) > 0:
		health = max(1, health - int(res["damage"]))
		_say(UiText.code(183, "Poison deals %d damage!").replace("%1", str(res["damage"])))
	for name in res["expired"]:
		_say(UiText.msg("effect_over", [UiText.effect(str(name))]))
	if hud and hud.has_method("update_effects"):
		hud.update_effects(effects.listing())


## Tool belt: use or equip an item. Returns true when it took the turn.
func use_item(item: String) -> bool:
	if dead:
		return false
	if GameRules.WEAPONS.has(item) and item in weapons_owned():
		weapon = item
		if player and player.viewmodel:
			player.viewmodel.set_weapon(item)
		_say(UiText.msg("wield", [UiText.item(item)]))
		_refresh_hud()
		return false
	if item == "Health Potion" or item == "Lg. Health Potion":
		use_potion()
		return true
	if item.begins_with("Ring of") or item == "Family Ring" or item == "Sarbok's Ring":
		ring = "" if ring == item else item
		_say(UiText.msg("ring_on" if ring != "" else "ring_off", [UiText.item(item)]))
		if item == "Sarbok's Ring" and ring == item:
			effects.apply("Sarbok's Brew")  # "eternally intoxicated": refreshed while worn
		_refresh_hud()
		return false
	if item == "Armor Kit" and int(inventory.get(item, 0)) > 0:
		if armor == "" or armor_durability >= armor_max():
			_say(UiText.menu(119).get_slice("\n", 0) if UiText.menu(119) != "" else "Armor at maximum")
			return false
		inventory[item] = int(inventory[item]) - 1
		if int(inventory[item]) <= 0:
			inventory.erase(item)
		armor_durability = min(armor_max(), armor_durability + GameRules.ARMOR_KIT_REPAIR)
		_sfx("pickup")
		_say("%s: +%d" % [UiText.item(item), GameRules.ARMOR_KIT_REPAIR])
		_end_player_turn()
		return true
	if Effects.is_effect_item(item) and int(inventory.get(item, 0)) > 0:
		_lower_guard()
		inventory[item] = int(inventory[item]) - 1
		if int(inventory[item]) <= 0:
			inventory.erase(item)
		effects.apply(item)
		_sfx("ale" if "Ale" in item or "Brew" in item else "potion")
		_say(UiText.msg("drank", [UiText.item(item)]))
		if hud and hud.has_method("update_effects"):
			hud.update_effects(effects.listing())
		_end_player_turn()
		return true
	_say(UiText.msg("cannot_use", [UiText.item(item)]))
	return false

## Use on a boulder: it rolls one tile away unless something stops it (help: "not stuck or blocked").
func _push_boulder(cell: Vector2i) -> void:
	var to := Grid.neighbor(cell, player.facing, 0)
	if not grid.can_step(cell, player.facing) or is_occupied(to) or breakables.has(to) or boulders.has(to) \
			or to == player.cell:
		# Straight ahead is a wall: the map script may still roll it aside (level 1's boulder into its alcove;
		# without this the level exit behind it could not be reached).
		to = _scripted_slide(cell)
		if to.x < 0:
			_say(UiText.msg("boulder_stuck"))
			return
	var nodes: Array = boulders[cell]
	boulders.erase(cell)
	boulders[to] = nodes
	var shift := Grid.cell_to_world(to, grid.floor_at(to)) - Grid.cell_to_world(cell, grid.floor_at(cell))
	for n in nodes:
		if is_instance_valid(n) and n is Node3D:
			n.create_tween().tween_property(n, "position", n.position + shift, 0.35).set_trans(Tween.TRANS_QUAD)
	_wsfx("hit_solid", Grid.cell_to_world(to, grid.floor_at(to)))
	_sfx("stone_grind", Grid.cell_to_world(to, grid.floor_at(to)))
	_end_player_turn()


func _scripted_slide(cell: Vector2i) -> Vector2i:
	if scripts == null:
		return Vector2i(-1, -1)
	for i in entity_list.size():
		if is_same(entity_list[i]["nodes"], boulders[cell]):
			var to := scripts.boulder_slide(cell, i)
			if to.x >= 0 and to != cell and grid.is_walkable(to) and not is_occupied(to) and not boulders.has(to) \
					and not breakables.has(to) and to != player.cell:
				entity_list[i]["cell"] = to
				return to
	return Vector2i(-1, -1)


## Short-range weapons break barricades, chests, rubble and tables; chests give their contents.
func _break(cell: Vector2i) -> void:
	var b: Dictionary = breakables[cell]
	breakables.erase(cell)
	var where := Grid.cell_to_world(cell, grid.floor_at(cell) + 0.4)
	for n in b["nodes"]:
		if is_instance_valid(n):
			n.queue_free()
	var puff := Fx.dust()
	puff.position = where
	puff.one_shot = true
	puff.emitting = true
	add_child(puff)
	get_tree().create_timer(2.0).timeout.connect(puff.queue_free)
	_wsfx("hit_solid", where)
	_sfx("breakable", where)
	_say(UiText.code(140, "%1 destroyed!").replace("%1", UiText.item(str(b["name"]))))
	var chest := str(b["name"]).ends_with("Chest")
	_burst(where, "wood" if chest or str(b["name"]).ends_with("Table") or b["name"] == "Barricade" \
			else "stone", 12 if chest else 8)
	# What it held falls out where it stood, to be picked up (stepping on it), as on the DS.
	var loot: Array = GameRules.BREAKABLES[b["name"]]
	if loot[1] > 0:
		_drop_loot(cell, "gold", rng.randi_range(int(loot[0]), int(loot[1])))
	if rng.randf() < float(loot[2]):
		_drop_loot(cell, "potion", 1)
	_refresh_hud()


## Pieces flying out of something smashed (`kind`: a key of Fx.DEBRIS): they arc out, tumble, bounce once and fade.
## Gore lands flat and sags instead of bouncing.
func _burst(where: Vector3, kind: String, count: int) -> void:
	var meshes := Fx.debris_meshes(kind)
	var gore := kind == "gore"
	for i in count:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[rng.randi() % meshes.size()]
		# A few big pieces among many small ones.
		var grown := lerpf(0.4, 1.5, pow(rng.randf(), 1.8))
		mi.scale = Vector3(grown, grown * rng.randf_range(0.8, 1.2), grown)
		mi.position = where + Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.1, 0.15), rng.randf_range(-0.12, 0.12))
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		add_child(mi)
		var dir := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.25, 0.6)
		var floor_y := where.y - 0.38
		var peak := mi.position + dir * 0.5 + Vector3(0, rng.randf_range(0.2, 0.45), 0)
		var land := mi.position + dir + Vector3(0, floor_y - mi.position.y + 0.02, 0)
		var t := rng.randf_range(0.45, 0.7)
		var tw := mi.create_tween()
		tw.tween_property(mi, "position", peak, t * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "position", land, t * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if gore:
			tw.tween_property(mi, "scale", Vector3(grown * 1.5, grown * 0.45, grown * 1.5), 0.14)
		else:
			tw.tween_property(mi, "position", land + dir * 0.12 + Vector3(0, 0.05, 0), 0.12)
			tw.tween_property(mi, "position", land + dir * 0.2, 0.12)
		tw.tween_interval(1.2)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.4)
		tw.tween_callback(mi.queue_free)
		var spin := mi.rotation + Vector3(rng.randf_range(-8, 8), rng.randf_range(-8, 8), 0)
		if gore:
			spin = Vector3(TAU * rng.randi_range(-1, 1), spin.y, 0)  # upright by the time it lands
		mi.create_tween().tween_property(mi, "rotation", spin, t)


## Loot lying on a tile: a little heap of gold coins or a health potion, bobbing and glinting until picked up.
func _drop_loot(cell: Vector2i, kind: String, amount: int) -> void:
	var holder := Node3D.new()
	var base := Grid.cell_to_world(cell, grid.floor_at(cell))
	holder.position = base + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
	add_child(holder)
	if kind == "gold":
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.95, 0.74, 0.25)
		mat.metallic = 0.85
		mat.roughness = 0.3
		mat.emission_enabled = true
		mat.emission = Color(0.5, 0.35, 0.05)
		mat.emission_energy_multiplier = 0.4
		for i in clampi(3 + amount / 6, 4, 10):
			var coin := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.045
			cyl.bottom_radius = 0.045
			cyl.height = 0.012
			coin.mesh = cyl
			coin.material_override = mat
			coin.position = Vector3(rng.randf_range(-0.08, 0.08), 0.008 + 0.013 * (i % 4), rng.randf_range(-0.08, 0.08))
			coin.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
			holder.add_child(coin)
	else:
		var tex_path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/icon_item_health_potion.png")
		if FileAccess.file_exists(tex_path):
			var sp := Sprite3D.new()
			sp.texture = ImageTexture.create_from_image(Image.load_from_file(tex_path))
			sp.pixel_size = 0.0011
			sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			sp.position = Vector3(0, 0.15, 0)
			holder.add_child(sp)
			var tw := sp.create_tween().set_loops()
			tw.tween_property(sp, "position:y", 0.2, 1.1).set_trans(Tween.TRANS_SINE)
			tw.tween_property(sp, "position:y", 0.15, 1.1).set_trans(Tween.TRANS_SINE)
	var glint := OmniLight3D.new()
	glint.light_color = Color(1.0, 0.8, 0.4) if kind == "gold" else Color(1.0, 0.35, 0.3)
	glint.light_energy = 0.5
	glint.omni_range = 0.9
	glint.position = Vector3(0, 0.25, 0)
	holder.add_child(glint)
	if not pickups.has(cell):
		pickups[cell] = []
	pickups[cell].append({"name": "Pile of Coins" if kind == "gold" else "Health Potion", "kind": kind,
			"amount": amount, "nodes": [holder]})


## EV_AWARDSECRET: a hidden area was found.
## Ellon's quick remarks (the ROM's wand chat lists: "chance %,line,line,..."), shown in a bubble by the wand.
## Lists by index: 0 a hit, 1 the player dies, 2 a melee kill, 3 a ranged kill, 4 a gory kill, 5 a beast killed,
## 6 low health, 7 a new weapon, 8 a secret. WAND_CHATTINESS scales the DS chances so the wand is heard on PC.
const WAND_HIT := 0
const WAND_DEATH := 1
const WAND_KILL := 2
const WAND_SHOT := 3
const WAND_GORE := 4
const WAND_BEAST := 5
const WAND_DANGER := 6
const WAND_NEW_TOY := 7
const WAND_SECRET := 8
const WAND_CHATTINESS := 4.0
const WAND_QUIET_MS := 4000  # at most one remark every few seconds
const BEAST_FAMILIES := [1, 3, 6, 12]  # rats, spiders, hounds, centipedes ("Down boy!", "Mutt!")
var _wand_last_ms := -100000


func _wand_react(kind: int, always := false) -> void:
	if scripts == null or kind >= scripts.wand_chats.size() or hud == null or not hud.has_method("wand_quip"):
		return
	var now := Time.get_ticks_msec()
	if not always and now - _wand_last_ms < WAND_QUIET_MS:
		return
	var parts: PackedStringArray = str(scripts.wand_chats[kind]).split(",")
	if parts.size() < 2:
		return
	if not always and rng.randf() * 100.0 >= float(parts[0]) * WAND_CHATTINESS:
		return
	_wand_last_ms = now
	# In these lists the glyph 0x7f is an ellipsis ("Eww...", "Hmmm..."), not the dash it is in dialogs.
	hud.wand_quip(ScriptVM.clean(parts[rng.randi_range(1, parts.size() - 1)].replace("\u007f", "...")).strip_edges())


## Fire Portals burn when they lead to a level already reached and only smoulder (embers) when dormant, as on
## the DS, where the hub's portals light up as the levels are completed. level_loader builds both looks.
func light_portals(vm) -> void:
	for e in entity_list:
		if str(e["thing"].get("name", "")) != "Fire Portal":
			continue
		var lit: bool = vm.portal_state(e["cell"]) != 0
		for n in e["nodes"]:
			if not is_instance_valid(n):
				continue
			if n.has_meta("portal_lit"):
				n.visible = bool(n.get_meta("portal_lit")) == lit
			if n is OmniLight3D and n.has_meta("portal_light"):
				n.light_color = Color(1.0, 0.5, 0.18) if lit else Color(1.0, 0.22, 0.06)
				n.light_energy = float(n.get_meta("base_energy")) * (1.0 if lit else 0.35)
				n.set_meta("base_energy", n.light_energy)


## --- Saving in the middle of a level ---------------------------------------------------------------------
## Everything a level changes as it is played, by placed-thing index: where the player stands, monsters (alive,
## health, cell), what was picked up or broken, pushed boulders, doors, things shown/hidden or moved by scripts,
## water levels. Session.save_slot stores it; apply_snapshot puts it back on a freshly loaded level.
func snapshot() -> Dictionary:
	var mons := {}
	var kept_pickups: Array = []
	var kept_breakables: Array = []
	var kept_remains: Array = []
	var boulder_cells := {}
	var shown: Array = []
	var cells := {}
	for i in entity_list.size():
		var e: Dictionary = entity_list[i]
		if e.has("monster"):
			var m: Dictionary = e["monster"]
			mons[str(i)] = {"cell": [m["cell"].x, m["cell"].y], "alive": m["alive"], "awake": m["awake"],
					"health": int(m["stats"]["health"]), "max": int(m["stats"].get("max_health", 0)), "hidden": m.get("hidden", false), "fled": m.get("fled", false),
					"stone": m.get("stone", false)}
		for list in pickups.values():
			for p in list:
				if is_same(p["nodes"], e["nodes"]):
					kept_pickups.append(i)
		for b in breakables.values():
			if is_same(b["nodes"], e["nodes"]):
				kept_breakables.append(i)
		for r in remains.values():
			if is_same(r["nodes"], e["nodes"]):
				kept_remains.append(i)
		for c in boulders:
			if is_same(boulders[c], e["nodes"]):
				boulder_cells[str(i)] = [c.x, c.y]
		var vis := false
		for n in e["nodes"]:
			if is_instance_valid(n) and n is Node3D and not n.has_meta("portal_lit") and n.visible:
				vis = true
		shown.append(vis)
		cells[str(i)] = [e["cell"].x, e["cell"].y]
	var water := {}
	for f in flats:
		water[str(f)] = [flats[f].position.y, flats[f].visible]
	return {"player": [player.cell.x, player.cell.y, player.facing], "turn": turn, "kills": kills, "secrets": secrets, "seconds": seconds, "xp_gained": xp_gained,
			"cleared": cleared, "stamina": stamina, "wand_energy": wand_energy, "weapon": weapon, "spell": spell, "techniques": techniques.to_dict(),
			"monsters": mons, "pickups": kept_pickups, "breakables": kept_breakables, "remains": kept_remains,
			"boulders": boulder_cells, "shown": shown, "cells": cells, "water": water,
			"closed_doors": grid.closed_doors.keys().map(func(c): return [c.x, c.y]),
			"locked": locked.keys().map(func(c): return [c.x, c.y])}


func apply_snapshot(s: Dictionary) -> void:
	var cell_of := func(a) -> Vector2i: return Vector2i(int(a[0]), int(a[1]))
	turn = int(s.get("turn", 0))
	kills = int(s.get("kills", 0))
	secrets = int(s.get("secrets", 0))
	seconds = float(s.get("seconds", 0.0))
	xp_gained = int(s.get("xp_gained", 0))
	cleared = bool(s.get("cleared", false))
	stamina = int(s.get("stamina", stamina))
	wand_energy = int(s.get("wand_energy", wand_energy))
	weapon = str(s.get("weapon", weapon))
	spell = str(s.get("spell", spell))
	techniques.from_dict(s.get("techniques", {}))
	var shown: Array = s.get("shown", [])
	var cells: Dictionary = s.get("cells", {})
	for i in entity_list.size():
		var e: Dictionary = entity_list[i]
		# Things moved or shown/hidden by scripts (the intro ghost gone through its door, ambushes revealed).
		if cells.has(str(i)):
			var to: Vector2i = cell_of.call(cells[str(i)])
			if to != e["cell"] and not e.has("monster"):
				var w := Grid.cell_to_world(to, grid.floor_at(to))
				for n in e["nodes"]:
					if is_instance_valid(n) and n is Node3D:
						n.position = Vector3(w.x, n.position.y - grid.floor_at(e["cell"]) + grid.floor_at(to), w.z)
				e["cell"] = to
		if i < shown.size() and not e.has("monster"):
			for n in e["nodes"]:
				if is_instance_valid(n) and n is Node3D and not n.has_meta("portal_lit") and not n is Light3D:
					n.visible = bool(shown[i])
	# Monsters: alive or dead where they were, with their wounds.
	var mons: Dictionary = s.get("monsters", {})
	monsters.clear()
	for i in entity_list.size():
		var e: Dictionary = entity_list[i]
		if not e.has("monster"):
			continue
		var m: Dictionary = e["monster"]
		if mons.has(str(i)):
			var d: Dictionary = mons[str(i)]
			m["cell"] = cell_of.call(d["cell"])
			m["alive"] = bool(d["alive"])
			m["awake"] = bool(d["awake"])
			m["hidden"] = bool(d.get("hidden", false))
			m["fled"] = bool(d.get("fled", false))
			if bool(d.get("stone", false)) and m["alive"]:
				_petrify(m)
			var was: int = int(d.get("max", m["stats"].get("old_max", 0)))
			m["stats"]["health"] = int(d["health"])
			if was > 0 and m["alive"]:  # same share of its health if the rules changed since
				m["stats"]["health"] = clampi(int(round(float(d["health"]) / was * int(m["stats"]["max_health"]))), 1,
						int(m["stats"]["max_health"]))
			e["cell"] = m["cell"]
		var sp = m["sprite"]
		if sp:
			var w := Grid.cell_to_world(m["cell"], grid.floor_at(m["cell"]))
			sp.position = Vector3(w.x, sp.position.y, w.z)
			sp.visible = not m["hidden"] or not m["alive"]
			if not m["alive"] and not m["hidden"]:
				sp.set_meta("idle_frames", 1)
				sp.frame = min(FRAME_CORPSE, sp.hframes - 1)
		if not monsters.has(m["cell"]) or not monsters[m["cell"]]["alive"]:
			monsters[m["cell"]] = m
	# Picked up, broken, smashed: gone.
	var keep := func(key: String) -> Dictionary:
		var out := {}
		for i in s.get(key, []):
			out[int(i)] = true
		return out
	var kp: Dictionary = keep.call("pickups")
	var kb: Dictionary = keep.call("breakables")
	var kr: Dictionary = keep.call("remains")
	for i in entity_list.size():
		var e: Dictionary = entity_list[i]
		for c in pickups.keys():
			var list: Array = pickups[c]
			for p in list.duplicate():
				if is_same(p["nodes"], e["nodes"]) and not kp.has(i):
					for n in p["nodes"]:
						if is_instance_valid(n):
							n.queue_free()
					list.erase(p)
			if list.is_empty():
				pickups.erase(c)
		for c in breakables.keys():
			if is_same(breakables[c]["nodes"], e["nodes"]) and not kb.has(i):
				for n in e["nodes"]:
					if is_instance_valid(n):
						n.queue_free()
				breakables.erase(c)
		for c in remains.keys():
			if is_same(remains[c]["nodes"], e["nodes"]) and not kr.has(i):
				for n in e["nodes"]:
					if is_instance_valid(n):
						n.visible = false
				remains.erase(c)
		# Boulders pushed elsewhere.
		var bc: Dictionary = s.get("boulders", {})
		for c in boulders.keys():
			if is_same(boulders[c], e["nodes"]) and bc.has(str(i)):
				var to: Vector2i = cell_of.call(bc[str(i)])
				if to != c:
					var shift := Grid.cell_to_world(to, 0.0) - Grid.cell_to_world(c, 0.0)
					for n in e["nodes"]:
						if is_instance_valid(n):
							n.position += Vector3(shift.x, 0, shift.z)
					boulders.erase(c)
					boulders[to] = e["nodes"]
	# Doors open or shut, locks.
	var closed := {}
	for a in s.get("closed_doors", []):
		closed[cell_of.call(a)] = true
	for c in doors:
		var want: bool = closed.has(c)
		if want != grid.closed_doors.has(c):
			var node: Node3D = doors[c]
			if node:
				node.position.y += -0.95 if want else 0.95
			if want:
				grid.closed_doors[c] = true
			else:
				grid.closed_doors.erase(c)
	locked.clear()
	for a in s.get("locked", []):
		locked[cell_of.call(a)] = true
	for cell in trap_doors:  # saves from when these started locked
		if scripts and not scripts.fired.has(str(trap_doors[cell])):
			locked.erase(cell)
	var water: Dictionary = s.get("water", {})
	for f in water:
		lerp_flat(int(f), float(water[f][0]) * 64.0, 0)
		if flats.has(int(f)):
			flats[int(f)].visible = bool(water[f][1])
	_refresh_hud()


func award_secret() -> void:
	secrets += 1
	_sfx("secret")
	_say(UiText.msg("secret"))
	_wand_react(WAND_SECRET)


## EV_CRYSTALHEAL: healing crystals restore the player fully.
func crystal_heal() -> void:
	_sfx("potion")
	health = max_health
	_say(UiText.msg("crystal"))
	_refresh_hud()


## EV_STEALGOLD: a thief takes up to `amount` gold.
func steal_gold(amount: int) -> void:
	var taken: int = min(gold, amount)
	gold -= taken
	if taken > 0:
		_say(UiText.msg("stolen", [taken]))
	_refresh_hud()


## EV_GIVERELIQUARYLOOT (provisional: the loot table is not decoded; arg 0 is treated as gold).
func reliquary_loot(amount: int) -> void:
	gold += amount
	_sfx("pickup")
	_say(UiText.msg("gold_found", [amount]))
	_refresh_hud()


## EV_DAMAGEENTITY: scripted damage to a monster (traps, cutscene kills).
func damage_entity(index: int, amount: int) -> void:
	var e = _entity(index)
	if e == null or not e.has("monster"):
		return
	var m: Dictionary = e["monster"]
	if not m["alive"]:
		return
	m["stats"]["health"] -= amount
	_damage_number(m["sprite"].position, amount)
	if m["stats"]["health"] <= 0:
		_kill(m)


## EV_LERPFLAT: scripted water levels (the flooded prison drains one lever at a time). Each flat is a level-wide
## translucent plane; geometry above it stays dry. Height in game units (64 per tile), duration in milliseconds.
var flats := {}


func lerp_flat(flat: int, height: float, ms: int) -> void:
	if flat != 0:
		return  # flat 1 (lava levels, heights 64-128) does not map to a plain plane yet
	var y := height / 64.0
	if not flats.has(flat):
		var mi := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(grid.size + 8, grid.size + 8)
		mi.mesh = plane
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.16, 0.3, 0.32, 0.62)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.06
		mat.metallic = 0.3
		mat.metallic_specular = 0.9
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(grid.size / 2.0, y, grid.size / 2.0)
		add_child(mi)
		flats[flat] = mi
	var node: MeshInstance3D = flats[flat]
	if ms <= 0:
		node.position.y = y
	else:
		create_tween().tween_property(node, "position:y", y, ms / 1000.0).set_trans(Tween.TRANS_SINE)
	node.visible = height > 0.0 or ms > 0
	if height <= 0.0 and ms > 0:
		get_tree().create_timer(ms / 1000.0).timeout.connect(func(): node.visible = false)


func wake_monster(index: int) -> void:
	var e = _entity(index)
	if e != null and e.has("monster"):
		e["monster"]["awake"] = true


## Doors: closed until the player pushes into them; then the panel slides up into the ceiling.
var doors := {}
var door_lines := {}  # BSP line index -> door cell
var locked := {}  # door cells that need a script (EV_UNLOCK) before they open


## Doors start closed; those that some script unlocks start locked too (e.g. the guard in level 1).
func register_doors(door_nodes: Dictionary, door_data: Array, commands: Array) -> void:
	doors = door_nodes
	for cell in doors:
		grid.closed_doors[cell] = true
	for d in door_data:
		door_lines[int(d["line"])] = Vector2i(int(d["row"]), int(d["col"]))
	for c in commands:
		if c["name"] == "EV_UNLOCK":
			var line := int(c["args"][0]) | (int(c["args"][1]) << 8)
			if door_lines.has(line):
				locked[door_lines[line]] = true
	for cell in trap_doors:
		locked.erase(cell)


## Doors only a boss's death unlocks stand free until they shut behind you: door cell -> the event that locks it.
var trap_doors := {}


func find_traps(events: Array, door_data: Array, commands: Array) -> void:
	var cells := {}
	for d in door_data:
		cells[int(d["line"])] = Vector2i(int(d["row"]), int(d["col"]))
	var elsewhere := {}
	var freed := {}
	var locks := {}
	for e in events:
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			var c: Dictionary = commands[i]
			var line := int(c["args"][0]) | (int(c["args"][1]) << 8)
			var hook: bool = int(e["col"]) == 0 and int(e["row"]) == ScriptVM.BOSS_DEATH.x
			if c["name"] == "EV_UNLOCK":
				(freed if hook else elsewhere)[line] = true
			elif c["name"] == "EV_LOCK" and not hook:
				locks[line] = int(e["id"])
	for line in locks:
		if freed.has(line) and not elsewhere.has(line) and cells.has(line):
			trap_doors[cells[line]] = locks[line]


## EV_SWITCHON: the lever beside tile `at` swings over.
func pull_lever(at: Vector2i, on := true, slowly := true) -> void:
	var near := 0.8
	var pin: Node3D = null
	for e in entity_list:
		if e.has("lever"):
			var d := Vector2(float(e["thing"]["y"]) / 64.0, float(e["thing"]["x"]) / 64.0).distance_to(Vector2(at) + Vector2(0.5, 0.5))
			if d < near:
				near = d
				pin = e["lever"]
	if pin == null:
		return
	var turn_to := 0.0 if on else LevelLoader.LEVER_UP
	if slowly:
		pin.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(pin, "rotation:x", turn_to, 0.55)
	else:
		pin.rotation.x = turn_to


func set_line_locked(line: int, value: bool) -> void:
	if not door_lines.has(line):
		return
	if value:
		locked[door_lines[line]] = true
	else:
		locked.erase(door_lines[line])


## Opcode 15 (EV_*LINE) opens a door from a script; a locked door stays as it is (rune doors are unlocked by their
## puzzle first). Using a door that is already open does nothing.
func open_line(line: int) -> void:
	if not door_lines.has(line) or not grid.closed_doors.has(door_lines[line]):
		return
	if locked.has(door_lines[line]):
		_say(UiText.msg("locked"))
		return
	open_door(door_lines[line])


## Opcode 16 closes a door again (doors shut behind the player), unless something stands in the doorway. A locked
## door keeps its state: a rune puzzle opens its door and LOCKs it open, so walking past must not shut it again.
func close_line(line: int) -> void:
	if not door_lines.has(line):
		return
	var cell: Vector2i = door_lines[line]
	if locked.has(cell) or grid.closed_doors.has(cell) or (player and player.cell == cell) or is_occupied(cell):
		return
	grid.closed_doors[cell] = true
	var node: Node3D = doors.get(cell)
	if node:
		node.create_tween().set_trans(Tween.TRANS_SINE).tween_property(node, "position:y", node.position.y - 0.95, 0.6)
		_sfx("stone_grind", node.position)


func open_door(cell: Vector2i) -> void:
	if not grid.closed_doors.has(cell):
		return
	if locked.has(cell):
		_say(UiText.msg("locked"))
		return
	grid.closed_doors.erase(cell)
	var node: Node3D = doors.get(cell)
	if node:
		node.create_tween().set_trans(Tween.TRANS_SINE).tween_property(node, "position:y", node.position.y + 0.95, 0.7)
	_sfx("switch", node.position if node else null)
	_sfx("stone_grind", node.position if node else null)


func use_potion() -> void:
	if dead:
		return
	_lower_guard()
	if health >= max_health:
		_say(UiText.code(52, "Health at maximum"))
		return
	if large_potions > 0 and max_health - health > GameRules.POTION_HEAL:
		large_potions -= 1
		_heal(GameRules.LARGE_POTION_HEAL, "Large Health Potion")
	elif potions > 0:
		potions -= 1
		_heal(GameRules.POTION_HEAL, "Health Potion")
	elif large_potions > 0:
		large_potions -= 1
		_heal(GameRules.LARGE_POTION_HEAL, "Large Health Potion")
	else:
		_say(UiText.msg("no_potions"))
		return
	_end_player_turn()


func _on_player_acted() -> void:
	_lower_guard()
	if heavy_combat:
		for m in monsters.values():
			if m["alive"] and m["winding"] and player.last_cell in m.get("aim", []) and not player.cell in m["aim"]:
				if techniques.hero == "rogue":
					techniques.gain("dodge")
					break
				if stamina < GameRules.HV_DODGE_STAMINA:
					m["aim"].append(player.cell)  # too tired to get clear
					_say(UiText.msg("too_tired_dodge"))
				else:
					techniques.gain("dodge")
				stamina = max(0, stamina - GameRules.HV_DODGE_STAMINA)
				break
	if hazards.has(player.cell) and not dead:
		var burn: int = int(GameRules.HAZARDS[hazards[player.cell]])
		health = max(0, health - burn)
		_say(UiText.code(133 if burn >= 10 else 132, "It burns!"))
		player.hurt()
		if hud:
			hud.flash_hurt()
		if health <= 0:
			dead = true
			player.dead = true
			if hud:
				hud.show_banner(UiText.t("you_died"), UiText.t("restart_hint"))
	if audio:
		audio.footstep("water" if _in_water(player.cell) else "")
	_collect(player.cell)
	_end_player_turn()
	if scripts and not dead:
		scripts.on_leave(player.last_cell, player.last_move_dir)
		scripts.on_enter(player.cell, player.last_move_dir)
		if portals.has(player.cell):
			scripts.enter_portal(player.cell)


func _end_player_turn() -> void:
	turn += 1
	if effects.has_flag("haste") and not _haste_free:
		_haste_free = true  # this action was the free one: monsters wait
	else:
		_haste_free = false
		if heavy_combat and paced and _foe_near():
			# The answer comes after your blow, not with it.
			player.hold(0.3)
			get_tree().create_timer(0.28).timeout.connect(func():
				_monsters_act()
				_refresh_hud())
		else:
			_monsters_act()
	stamina = min(GameRules.STAMINA_MAX, stamina + GameRules.STAMINA_REGEN)
	# The wand regains energy while stowed (not on the turn it was used).
	if not _cast_this_turn:
		wand_energy = min(GameRules.WAND_MAX, wand_energy + GameRules.WAND_REGEN)
	_cast_this_turn = false
	max_health = int((int(HeroKit.value(techniques.hero, "health", GameRules.PLAYER_HEALTH)) + (level - 1) * GameRules.LEVEL_UP_HEALTH)
			* (GameRules.RING_FORTITUDE if ring == "Ring of Fortitude" else 1.0))
	if ring == "Ring of Regeneration" and not dead:
		health = min(max_health, health + GameRules.RING_REGEN)
	_tick_effects()
	_calm_after_fight()
	_refresh_hud()


func _foe_near() -> bool:
	for m in monsters.values():
		var off: Vector2i = m["cell"] - player.cell
		if m["alive"] and m["awake"] and absi(off.x) + absi(off.y) <= 2:
			return true
	return false


const FIGHT_RANGE := 10  # tiles: an awake monster this close keeps the fight music going

var _fight_seen := false


## Ambush and boss music (map scripts start it) ends with the fight. The DS leaves it looping for the rest of the
## level; here the level's own music returns once no awake monster is near.
func _calm_after_fight() -> void:
	if audio == null or audio.on_level_track():
		_fight_seen = false
		return
	for m in monsters.values():
		var off: Vector2i = m["cell"] - player.cell
		if m["alive"] and m["awake"] and absi(off.x) + absi(off.y) <= FIGHT_RANGE:
			_fight_seen = true
			return
	if _fight_seen:
		_fight_seen = false
		audio.calm_music()


# --- monsters -----------------------------------------------------------------
func _monsters_act() -> void:
	var dist := _distance_field(player.cell, WAKE_DISTANCE + 2)
	# Snapshot of records (not cells): a monster that moves this turn must not act twice.
	for m in monsters.values().duplicate():
		var cell: Vector2i = m["cell"]
		if not m["alive"] or dead or m.get("stone", false):
			continue
		var d: int = dist.get(cell, 999)
		if not m["awake"] and d <= WAKE_DISTANCE:
			m["awake"] = true
			_msfx(m, "alert")
		if not m["awake"]:
			if d <= WAKE_DISTANCE + 2 and rng.randf() < IDLE_SOUND_CHANCE:
				_msfx(m, "idle")
			continue
		if m["stunned"] > 0:
			m["stunned"] -= 1
			continue
		if heavy_combat and _heavy_turn(m, d):
			continue
		if _monster_special(m):
			continue
		if m["fear"] > 0 or (int(m["family"]) in GameRules.FLEE_FAMILIES
				and float(m["stats"]["health"]) < GameRules.FLEE_BELOW * float(m["stats"]["max_health"])):
			m["fear"] = max(0, int(m["fear"]) - 1)
			_flee(m, dist)
			continue
		if d == 1:
			if m["heavy"] and not m["winding"]:
				# Telegraph: wind up this turn, strike next turn.
				m["winding"] = true
				_flash(m["sprite"], FRAME_ATTACK[0])
				m["sprite"].set_meta("hold", 0.9)
				_say(UiText.msg("winds_up", [UiText.item(m["name"])]))
				continue
			_monster_attack(m)
			continue
		m["winding"] = false
		# Step to the neighbor closest to the player (distance field), if free.
		var best: Vector2i = cell
		var best_d := d
		for i in 4:
			var c: Vector2i = cell + Grid.DIRS[i]
			if dist.has(c) and dist[c] < best_d and not is_occupied(c) and c != player.cell and not breakables.has(c) \
					and grid.can_step(cell, i):
				best = c
				best_d = dist[c]
		if best != cell:
			monsters.erase(cell)
			m["cell"] = best
			monsters[best] = m
			var sp = m["sprite"]
			var target := Grid.cell_to_world(best, grid.floor_at(best))
			sp.create_tween().tween_property(sp, "position", target, MONSTER_STEP_TIME)
	techniques.check_runes()
	_refresh_marks()


## Casters' Major Heal when badly hurt. Returns true when it used the monster's turn.
func _monster_special(m: Dictionary) -> bool:
	m["heal_cd"] = max(0, int(m["heal_cd"]) - 1)
	var st: Dictionary = m["stats"]
	if int(m["family"]) in GameRules.HEAL_FAMILIES and int(m["heal_cd"]) == 0 \
			and float(st["health"]) < 0.5 * float(st["max_health"]):
		st["health"] = min(int(st["max_health"]), int(st["health"]) + int(GameRules.HEAL_FRACTION * float(st["max_health"])))
		m["heal_cd"] = GameRules.HEAL_COOLDOWN
		_say(UiText.code(152, "%1 is healed!").replace("%1", UiText.item(m["name"])))
		_flash(m["sprite"], FRAME_ATTACK[0])
		return true
	return false


## Fleeing monsters (fear, badly hurt rats) step to the free neighbour farthest from the player.
func _flee(m: Dictionary, dist: Dictionary) -> void:
	if not m["fled"]:
		m["fled"] = true
		_say(UiText.code(138, "%1 flees!").replace("%1", UiText.item(m["name"])))
	var cell: Vector2i = m["cell"]
	var best := cell
	var best_d: int = dist.get(cell, 0)
	for i in 4:
		var c: Vector2i = cell + Grid.DIRS[i]
		if dist.get(c, -1) > best_d and not is_occupied(c) and not breakables.has(c) and c != player.cell \
				and grid.can_step(cell, i):
			best = c
			best_d = dist[c]
	if best != cell:
		monsters.erase(cell)
		m["cell"] = best
		monsters[best] = m
		var sp = m["sprite"]
		sp.create_tween().tween_property(sp, "position", Grid.cell_to_world(best, grid.floor_at(best)), MONSTER_STEP_TIME)


## Ring of Force: push the monster one tile away from the player.
func _knock_back(m: Dictionary, dir: int = -1) -> void:
	if dir < 0:
		dir = player.facing
	var dest: Vector2i = m["cell"] + Grid.DIRS[dir]
	if grid.can_step(m["cell"], dir) and not is_occupied(dest) and not breakables.has(dest):
		monsters.erase(m["cell"])
		m["cell"] = dest
		monsters[dest] = m
		var sp = m["sprite"]
		sp.create_tween().tween_property(sp, "position", Grid.cell_to_world(dest, grid.floor_at(dest)), 0.15)


func _monster_attack(m: Dictionary) -> void:
	if effects.has_flag("invisible"):
		return  # concealed: monsters cannot find the player until it attacks or is hurt
	var heavy: bool = m["winding"] and (m["heavy"] or not heavy_combat)
	var facing_attacker: bool = Grid.neighbor(player.cell, player.facing, 0) == m["cell"]
	if heavy_combat and blocking and facing_attacker:
		if _parry(m):
			return
		heavy = false
	m["winding"] = false
	if heavy and blocking and facing_attacker and not heavy_combat:
		# Parry: the heavy blow is deflected, the monster is stunned and takes a free counter.
		m["stunned"] = 1
		var counter := GameRules.player_attack(rng)
		m["stats"]["health"] -= max(1, counter["damage"])
		_say(UiText.msg("parry", [UiText.item(m["name"])]))
		_sfx("block", m["sprite"].position)
		_wsfx("hit_tough", m["sprite"].position)
		if m["stats"]["health"] <= 0:
			_kill(m)
		return
	var r := GameRules.monster_attack(rng, m["stats"])
	if heavy_combat:  # you had a turn to get out of the way: it lands
		r = {"hit": true, "damage": rng.randi_range(int(m["stats"]["damage"] * 0.85), int(m["stats"]["damage"] * 1.15) + 1)}
		_impact(1.2)
	_attack_anim(m)
	_msfx(m, "attack")
	if not r["hit"]:
		_say(UiText.msg("monster_miss", [UiText.item(m["name"])]))
		return
	r["damage"] = GameRules.incoming_damage(r["damage"], heavy, blocking and facing_attacker)
	if effects.consume_avoid():
		_say(UiText.code(114, "Dodged!"))
		return
	var reduction := 0.0
	if ring == "Ring of Defense":
		reduction = 1.0 - GameRules.RING_DEFENSE
	reduction = clampf(1.0 - (1.0 - reduction) * (1.0 - (effects.defense() + level_def) / 100.0), 0.0, 0.9)
	r["damage"] = max(1, int(round(r["damage"] * (1.0 - reduction))))
	# Armor: deflects up to its deflection per hit while it has durability left (one point per hit).
	if armor != "" and armor_durability > 0:
		var deflect: int = int(GameRules.ARMOR_STATS[armor][0])
		r["damage"] = max(1, int(r["damage"]) - deflect)
		armor_durability -= 1
		if armor_durability == 10:
			_say(UiText.code(19, "ARMOR LOW").get_slice("\n", 0))
	if blocking and facing_attacker:
		_sfx("block", m["sprite"].position)
		_say(UiText.msg("blocked"))
	health -= r["damage"]
	effects.break_invisibility()  # being hurt reveals you
	var mf: int = int(m.get("family", -1))
	if GameRules.POISON.has(mf) and rng.randf() < float(GameRules.POISON[mf][0]):
		if effects.add_negative("poison", int(GameRules.POISON[mf][2]), int(GameRules.POISON[mf][1])):
			_say(UiText.code(108, "Poisoned!"))
		else:
			_say(UiText.code(107, "Poison resisted!"))
	if mf in GameRules.DRAIN_FAMILIES:
		m["stats"]["health"] = min(int(m["stats"]["max_health"]), int(m["stats"]["health"]) + int(r["damage"]))
		_say(UiText.code(110, "Drained!"))
	_sfx("player_hurt", m["sprite"].position)
	_say(UiText.msg("monster_hit", [UiText.item(m["name"]), r["damage"]]))
	player.hurt()
	if hud:
		hud.flash_hurt()
	if health <= 0:
		health = 0
		dead = true
		player.dead = true
		_wand_react(WAND_DEATH, true)
		if hud:
			hud.show_banner(UiText.t("you_died"), UiText.t("restart_hint"))
	elif health * 3 < max_health:
		_wand_react(WAND_DANGER)


func _kill(m: Dictionary) -> void:
	m["alive"] = false
	m["winding"] = false
	_refresh_marks()
	kills += 1
	var sp = m["sprite"]
	sp.set_meta("idle_frames", 1)
	sp.frame = min(FRAME_CORPSE, sp.hframes - 1)
	# The body stays on the floor and can be hacked apart like other remains (green gore).
	if not remains.has(m["cell"]):
		remains[m["cell"]] = {"name": str(m["name"]), "nodes": [sp], "corpse": true}
	_say(UiText.msg("killed", [UiText.item(m["name"])]))
	if not _msfx(m, "death"):
		_sfx("kill", sp.position)
	if scripts and int(m.get("family", -1)) in GameRules.SCRIPTED_BOSSES:
		scripts.boss_died()
	gain_xp(int(m["stats"].get("xp", GameRules.monster_xp(m["stats"]))))
	if monsters_alive() == 0:
		cleared = true
		_sfx("fanfare")
		if hud:
			hud.show_banner(UiText.msg("level_cleared"), UiText.msg("all_defeated", [_monster_total]), 5.0)
		level_cleared.emit()
		gain_xp(GameRules.CLEAR_BONUS_XP)


## Experience: LEVEL UP raises max health, strength, defense and accuracy.
func gain_xp(amount: int) -> void:
	xp += amount
	xp_gained += amount
	_say(UiText.code(187, "Gained %1 XP!").replace("%1", str(amount)))
	while xp >= GameRules.xp_for_next(level):
		level += 1
		max_health += GameRules.LEVEL_UP_HEALTH
		health = min(max_health, health + GameRules.LEVEL_UP_HEALTH)
		level_str += GameRules.LEVEL_UP_STAT
		level_def += GameRules.LEVEL_UP_STAT
		level_acc += GameRules.LEVEL_UP_STAT
		_sfx("fanfare")
		if hud:
			hud.show_banner(UiText.code(188, "LEVEL UP! Level: %1").replace("%1", str(level)),
					"%s +%d" % [UiText.menu(151).trim_suffix(":"), GameRules.LEVEL_UP_HEALTH], 3.5)
	_refresh_hud()


## Floating damage number above a monster (or the player) that rises and fades.
func _damage_number(at: Vector3, amount: int, color := Color(1.0, 0.85, 0.3)) -> void:
	var l := Label3D.new()
	l.text = str(amount)
	l.font = load("res://fonts/fell_title.tres")
	l.font_size = 64
	l.outline_size = 12
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.004
	l.position = at + Vector3(0, 0.9, 0)
	get_tree().current_scene.add_child(l)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 0.45, 0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.9)
	tw.chain().tween_callback(l.queue_free)


## Hit feedback: a short red tint on the sprite.
func _hit_tint(sp) -> void:
	if sp == null:
		return
	if sp is Sprite3D:
		sp.modulate = Color(1.0, 0.35, 0.3)
		sp.create_tween().tween_property(sp, "modulate", Color.WHITE, 0.25)
	elif sp is GeometryInstance3D:
		sp.set_instance_shader_parameter("tint", Vector3(1.0, 0.35, 0.3))
		sp.create_tween().tween_method(func(v: Vector3): sp.set_instance_shader_parameter("tint", v),
				Vector3(1.0, 0.35, 0.3), Vector3.ONE, 0.25)


## A monster's blow, so you see it coming: it crouches (attack frame 1), then lunges at you on the strike frame
## (attack frame 2) and steps back to its tile. A heavy foe that wound up last turn skips the crouch.
func _attack_anim(m: Dictionary) -> void:
	var sp = m["sprite"]
	if sp == null or FRAME_ATTACK[1] >= sp.hframes:
		_flash(sp, FRAME_ATTACK[0])
		return
	var crouch := 0.0 if m.get("winding", false) else 0.16
	sp.set_meta("hold", crouch + 0.55)
	sp.frame = FRAME_ATTACK[0]
	var home: Vector3 = sp.position
	var toward: Vector3 = (player.position - home) if player else Vector3.ZERO
	toward.y = 0.0
	var lunge: Vector3 = home + toward.normalized() * minf(0.38, toward.length() * 0.4) if toward.length() > 0.01 else home
	var tw: Tween = sp.create_tween()
	tw.tween_interval(crouch)
	tw.tween_callback(func(): if is_instance_valid(sp) and m["alive"]: sp.frame = FRAME_ATTACK[1])
	tw.tween_property(sp, "position", lunge, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.18)
	tw.tween_property(sp, "position", home, 0.22).set_trans(Tween.TRANS_SINE)


func _flash(sp, frame: int) -> void:
	if sp == null or frame >= sp.hframes:
		return
	sp.set_meta("hold", 0.3)
	sp.frame = frame


## Breadth-first walking distance from `origin` over walkable tiles (monsters do not block the field).
func _distance_field(origin: Vector2i, limit: int) -> Dictionary:
	var dist := {origin: 0}
	var queue: Array[Vector2i] = [origin]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		if dist[c] >= limit:
			continue
		for i in 4:
			var n: Vector2i = c + Grid.DIRS[i]
			if not dist.has(n) and grid.can_step(c, i):
				dist[n] = dist[c] + 1
				queue.append(n)
	return dist


# --- pickups ------------------------------------------------------------------
func _collect(cell: Vector2i) -> void:
	if not pickups.has(cell):
		return
	for p in pickups[cell]:
		match p["kind"]:
			"gold":
				_sfx("gold")
				gold += p["amount"]
				_say(UiText.msg("gold", [p["amount"]]))
			"potion":
				_sfx("pickup_potion")
				potions += p["amount"]
				_say(UiText.msg("picked", [UiText.item("Health Potion")]))
			"large_potion":
				_sfx("pickup_potion")
				large_potions += p["amount"]
				_say(UiText.msg("picked", [UiText.item("Lg. Health Potion")]))
			"heal":
				_heal(p["amount"], p["name"])
			"item":
				var full: String = GameRules.ITEM_NAMES.get(p["name"], p["name"])
				inventory[full] = int(inventory.get(full, 0)) + 1
				update_armor()
				_sfx("pickup_weapon" if GameRules.WEAPONS.has(full) else "pickup")
				_say(UiText.msg("picked", [UiText.item(full)]))
				if GameRules.WEAPONS.has(full) and int(inventory[full]) == 1:
					_wand_react(WAND_NEW_TOY, true)
		for n in p["nodes"]:
			n.queue_free()
	pickups.erase(cell)


## Where the speaker of a line triggered at `cell` stands: a character on or right next to that tile; else, beside
## a door, the far side of it (the dwarf who answers through the closed gate); else the nearest visible character
## within a few tiles; else the tile itself.
func voice_source(cell: Vector2i) -> Vector3:
	var npcs: Array = []
	for e in entity_list:
		if str(e["thing"].get("kind", "")) == "npc" and e["sprite"] != null and e["sprite"].visible \
				and not (int(e["thing"].get("flags", 0)) & FLAG_HIDDEN):
			npcs.append(e)
	var nearest := func(limit: float) -> Node3D:
		var best: Node3D = null
		var best_d := limit
		for e in npcs:
			var d := Vector2(e["cell"] - cell).length()
			if d < best_d:
				best_d = d
				best = e["sprite"]
		return best
	var close: Node3D = nearest.call(1.6)
	if close:
		return close.position + Vector3(0, 0.6, 0)
	var door := Vector2i(-1, -1)
	var door_d := 2.1
	for dc in doors:
		var d := Vector2(dc - cell).length()
		if d < door_d:
			door_d = d
			door = dc
	if door.x >= 0:
		var away := Vector2(door - cell).normalized()
		var behind := Vector2i(roundi(door.x + away.x), roundi(door.y + away.y))
		return Grid.cell_to_world(behind, grid.floor_at(door) + 0.6)
	var far: Node3D = nearest.call(6.5)
	if far:
		return far.position + Vector3(0, 0.6, 0)
	return Grid.cell_to_world(cell, grid.floor_at(cell) + 0.6)


## Name of the character speaking at `cell`: the nearest visible character within a few tiles.
func speaker_name(cell: Vector2i) -> String:
	var best := ""
	var best_d := 6.5
	for e in entity_list:
		if str(e["thing"].get("kind", "")) != "npc" or not _shown(e):
			continue
		var d := Vector2(e["cell"] - cell).length()
		if d < best_d:
			best_d = d
			best = UiText.item(str(e["thing"].get("name", "")))
	return best


## Characters drawn as models (the dwarven ghosts) turn to face you, as on the DS, where they always look at the
## player. NPC_FACING turns the model so its face (not its profile or back) is the side that looks at you.
const NPC_FACING := -PI / 2.0
const NPC_TURN_TIME := 0.45  # seconds a model character takes to turn before it walks off


func face_npcs(at: Vector3) -> void:
	for e in entity_list:
		if str(e["thing"].get("kind", "")) != "npc" or not bool(e["thing"].get("prop", false)):
			continue
		for n in e["nodes"]:
			if n is MeshInstance3D and n.visible:
				if int(n.get_meta("walking_until", 0)) > Time.get_ticks_msec():
					continue  # walking somewhere: it looks where it goes
				var d: Vector3 = at - n.global_position
				n.rotation.y = atan2(d.x, d.z) + NPC_FACING


## Is the thing on screen? Characters may be a sprite or a model (the ghosts are props).
func _shown(e: Dictionary) -> bool:
	for n in e["nodes"]:
		if is_instance_valid(n) and n.visible:
			return true
	return false


## True when nothing solid stands between the listener (camera) and `at`: walls and closed doors muffle voices.
func voice_clear(at: Vector3) -> bool:
	if player == null or grid == null:
		return true
	var from := player.global_position
	var a := Vector2(from.x, from.z)
	var b := Vector2(at.x, at.z)
	var src := Vector2i(int(floor(b.y)), int(floor(b.x)))
	var lis := Vector2i(int(floor(a.y)), int(floor(a.x)))
	var steps := int(a.distance_to(b) / 0.2)
	for k in range(1, steps):
		var p := a.lerp(b, float(k) / steps)
		var c := Vector2i(int(floor(p.y)), int(floor(p.x)))
		if c == src or c == lis:
			continue
		if not grid.is_walkable(c):
			return false
	return true


func _sfx(role: String, at = null) -> void:
	if audio:
		audio.play(role, at)


## Original weapon sounds (miss, hit, hit_tough, hit_solid, fire) for the weapon in hand.
func _wsfx(kind: String, at = null) -> void:
	if weapon == "Ellon's Spark" and kind == "fire":
		_sfx("spark", at)
		return
	if audio:
		audio.play_weapon(HeroKit.look(weapon), kind, at)


## Monster voice from its family's sound set (idle, alert, attack, pain, death), positioned at the monster.
func _msfx(m: Dictionary, kind: String) -> bool:
	if audio and m.has("sprite") and is_instance_valid(m["sprite"]):
		return audio.play_monster(int(m.get("family", -1)), kind, m["sprite"].position)
	return false


## Chance per turn that a sleeping monster near the player makes its idle sound (the DS plays them by distance).
const IDLE_SOUND_CHANCE := 0.12


func _in_water(cell: Vector2i) -> bool:
	if not flats.has(0) or grid == null:
		return false
	var mi: Node3D = flats[0]
	return mi.position.y > grid.floor_at(cell) + 0.05


func _heal(amount: int, what: String) -> void:
	_sfx("eat" if "Meat" in what else "potion")
	var before := health
	health = min(max_health, health + amount)
	_say(UiText.msg("healed", [UiText.item(what), health - before]))


var echo_log := false  # --log: print every message (automated checks)


func _say(text: String) -> void:
	if echo_log:
		print("LOG: ", text)
	message.emit(text)
	if hud:
		hud.log_message(text)


func _refresh_hud() -> void:
	if audio:
		audio.set_loop("low_health", not dead and health > 0 and health <= max_health / 4)
	if hud:
		hud.progress_text = "%s %d · XP %d/%d" % [UiText.menu(157).trim_suffix(":"), level, xp, GameRules.xp_for_next(level)]
		hud.update_stats(health, max_health, gold, potions, large_potions, kills, monsters_alive())
		hud.set_stamina(stamina, GameRules.STAMINA_MAX)
		hud.set_focus(techniques.focus if techniques.hero != "" else -1)
		if hud.has_method("set_armor"):
			hud.set_armor(armor_durability, armor_max())
		var label := UiText.menu(int(GameRules.SPELLS[spell]["text"])).get_slice(":", 0).capitalize()
		hud.set_wand(wand_energy, GameRules.WAND_MAX, label if label != "" else spell)
		var w: Array = GameRules.WEAPONS.get(weapon, GameRules.WEAPONS["Sword"])
		hud.set_weapon(weapon, inventory.get(w[3], 0) if w[3] != "" else -1)
		if player and player.viewmodel:
			player.viewmodel.set_weapon(weapon)


func _process(delta: float) -> void:
	seconds += delta
	# Return flashed monster frames (attack/pain) to idle.
	for m in monsters.values():
		var sp = m["sprite"]
		if sp and sp.has_meta("hold"):
			var h: float = sp.get_meta("hold") - delta
			if h <= 0:
				sp.remove_meta("hold")
				if m["alive"]:
					sp.frame = 0
			else:
				sp.set_meta("hold", h)
