class_name Techniques
extends RefCounted
## The three starting classes of the heavy rules and their techniques, paid with focus earned by fighting well.

const COST := 50
const MAX_FOCUS := 100
const GAIN := {"parry": 25, "block": 10, "dodge": 20, "finisher": 30, "hit": 6}
const HEROES := ["warrior", "rogue", "mage"]
const RUNE_DAMAGE := Vector2i(26, 38)
const RUNE_POSTURE := 60.0
const MAX_RUNES := 3

var g  # the Game node (untyped)
var hero := ""
var focus := 50
var runes := {}  # Vector2i -> Node3D
var _spending := false
var _moved := false


func _init(game) -> void:
	g = game


## Focus for a fight well fought; nothing while a technique itself is at work.
func gain(what: String) -> void:
	if hero == "" or _spending:
		return
	focus = mini(MAX_FOCUS, focus + int(GAIN[what]))


## The technique key.
func use() -> void:
	if hero == "":
		return
	if focus < COST:
		g._say(UiText.msg("no_focus"))
		return
	_spending = true
	_moved = false
	var done := false
	match hero:
		"warrior": done = _charge()
		"rogue": done = _shadow_step()
		"mage": done = _rune()
	if done:
		focus -= COST
		_finish()
	else:
		g._say(UiText.msg("technique_no_room" if hero == "mage" else "technique_no_foe"))
	_spending = false


## Either way it is the player's turn spent.
func _finish() -> void:
	if _moved:
		g._on_player_acted()
	else:
		g._end_player_turn()


## A tile the player could stand on.
func _free(c: Vector2i) -> bool:
	return g.grid.is_walkable(c) and not g.is_occupied(c) and not g.breakables.has(c) and not g.boulders.has(c) and not g.grid.is_closed_door(c) and not g.hazards.has(c)


## A tile with a script: never jumped over.
func _event(c: Vector2i) -> bool:
	return g.scripts != null and g.scripts.has_event(c)


## Lands on `c`; the last move keeps the direction travelled.
func _move_to(c: Vector2i, facing: int) -> void:
	var dir: int = g.player.facing
	g.player.teleport(c, facing)
	g.player.last_move_dir = dir
	_moved = true


## Warrior: up to two tiles forward into a foe, which is thrown back, or crushed against what is behind it.
func _charge() -> bool:
	var target: Vector2i = g._target_in_line(3)
	if target.x < 0:
		return false
	var to: Vector2i = g.player.cell
	var next := Grid.neighbor(to, g.player.facing, 0)
	while next != target:
		if not _free(next) or (to != g.player.cell and _event(to)):
			return false
		to = next
		next = Grid.neighbor(to, g.player.facing, 0)
	if to != g.player.cell:
		_move_to(to, g.player.facing)
	var m: Dictionary = g.monsters[target]
	m["winding"] = false
	var w: Array = GameRules.WEAPONS["Sword"]
	g._sfx("finisher", m["sprite"].position)
	g._hurt(m, g.rng.randi_range(int(w[0]), int(w[1])), Color(1.0, 0.75, 0.4), 45.0)
	if m["alive"]:
		var before: Vector2i = m["cell"]
		g._knock_back(m)
		if m["cell"] == before:
			g._say(UiText.msg("slammed", [UiText.item(m["name"])]))
			g._hit_posture(m, 45.0)
			var behind: Vector2i = before + Grid.DIRS[g.player.facing]
			if g.is_occupied(behind):
				g._hurt(g.monsters[behind], 8, Color(1.0, 0.75, 0.4), 45.0)
	g._impact(1.6)
	return true


## Rogue: to the back (or a flank) of a foe in line; the next blow takes it by surprise.
func _shadow_step() -> bool:
	var target: Vector2i = g._target_in_line(3)
	if target.x < 0:
		return false
	var f: int = g.player.facing
	var candidates := [f, posmod(f + 1, 4), posmod(f + 3, 4)]
	for dir in candidates:
		if dir == f and _event(target):
			continue
		var c: Vector2i = target + Grid.DIRS[dir]
		if _free(c) and g.grid.can_step(target, dir):
			_move_to(c, posmod(dir + 2, 4))
			g.monsters[target]["ambushed"] = true
			g._sfx("whiff", g.monsters[target]["sprite"].position)
			g._say(UiText.msg("ambush", [UiText.item(g.monsters[target]["name"])]))
			return true
	return false


## Mage: a rune on the tile ahead, or under the foe standing there.
func _rune() -> bool:
	var c := Grid.neighbor(g.player.cell, g.player.facing, 0)
	if not g.grid.can_step(g.player.cell, g.player.facing):
		return false
	if g.is_occupied(c):
		place(c)
		check_runes()
		return true
	if not _free(c) or runes.has(c):
		return false
	place(c)
	g._sfx("windup", Grid.cell_to_world(c, g.grid.floor_at(c)))
	g._say(UiText.msg("rune_set"))
	return true


## Draws a rune; the oldest fades when there are too many.
func place(c: Vector2i) -> void:
	if runes.size() >= MAX_RUNES:
		_remove(runes.keys()[0])
	var node := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 0.7, 1.0)
	for radius: float in [0.32, 0.15]:
		var ring := TorusMesh.new()
		ring.inner_radius = radius - 0.02
		ring.outer_radius = radius + 0.02
		ring.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = ring
		mi.scale.y = 0.2
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color(0.35, 0.6, 1.0)
	light.light_energy = 0.7
	light.omni_range = 1.6
	light.position.y = 0.3
	node.add_child(light)
	node.position = Grid.cell_to_world(c, g.grid.floor_at(c) + 0.02)
	g.add_child(node)
	runes[c] = node


func _remove(c: Vector2i) -> void:
	if is_instance_valid(runes[c]):
		runes[c].queue_free()
	runes.erase(c)


## After the foes have moved: whoever stands on a rune sets it off.
func check_runes() -> void:
	for c in runes.keys():
		if g.is_occupied(c):
			_remove(c)
			_burst(c)


## Full force on the rune, half on the tiles around it. The player is spared.
func _burst(c: Vector2i) -> void:
	var at: Vector3 = Grid.cell_to_world(c, g.grid.floor_at(c))
	g._sfx("finisher", at)
	g._say(UiText.msg("rune_burst"))
	g._impact(1.4)
	for d: Vector2i in [Vector2i.ZERO] + Array(Grid.DIRS):
		var cell := c + d
		if g.is_occupied(cell):
			var damage: int = g.rng.randi_range(RUNE_DAMAGE.x, RUNE_DAMAGE.y)
			if cell != c:
				damage /= 2
			g.monsters[cell]["winding"] = false
			g._hurt(g.monsters[cell], damage, Color(0.5, 0.8, 1.0), RUNE_POSTURE)


func to_dict() -> Dictionary:
	return {"focus": focus, "runes": runes.keys().map(func(c): return [c.x, c.y])}


func from_dict(d: Dictionary) -> void:
	focus = int(d.get("focus", focus))
	for r in d.get("runes", []):
		place(Vector2i(int(r[0]), int(r[1])))
