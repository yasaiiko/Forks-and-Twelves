extends SceneTree
## Headless test runner:  godot --headless --path engine --script res://tests/run_tests.gd
## Level tests need exported levels in <repo>/gamedata/levels and are skipped otherwise.

var failures := 0
var passed := 0
var skipped_levels := false
var extra_checks := 0  # tests that need optional files


func _initialize() -> void:
	await process_frame  # nodes join the tree from here on
	test_grid_bounds_are_walls()
	test_turns_wrap()
	test_moves_and_blocking()
	test_line_blocks()
	test_four_turns_is_identity()
	test_spawn_is_walkable()
	test_level_loads_all_triangles()
	test_levels_are_walkable()
	test_rules()
	test_lever_states()
	test_required_item()
	test_rune_lock()
	test_effects()
	test_xp_curve()
	test_special_weapons()
	test_heavy_combat()
	test_techniques()
	test_kits_and_notes()
	test_audio_map()
	test_wall_normals()
	test_lair()
	test_m01_doors_and_hints()
	# A script error aborts a test silently, so also require every check to have run.
	var expected := 82 + extra_checks + (0 if skipped_levels else 10) + (0 if skipped_levels else 10)
	if passed + failures != expected:
		failures += 1
		printerr("FAIL: %d of %d checks ran (script error?)" % [passed + failures - 1, expected])
	print("%d passed, %d failed" % [passed, failures])
	quit(1 if failures else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failures += 1
		printerr("FAIL: ", label)


func _corridor() -> Grid:
	# 4x4 grid: row 1 is an open corridor from col 0 to col 2, everything else is wall.
	var t := []
	for i in 16:
		t.append(5)
	t[4] = 0
	t[5] = 0
	t[6] = 0
	return Grid.new(t, 4)


func test_grid_bounds_are_walls() -> void:
	var g := _corridor()
	check(g.at(Vector2i(-1, 0)) == Grid.WALL and g.at(Vector2i(0, 9)) == Grid.WALL, "out of bounds = wall")


func test_turns_wrap() -> void:
	check(Grid.turn(0, -1) == 3 and Grid.turn(3, 1) == 0, "turn wraps")


func test_moves_and_blocking() -> void:
	var g := _corridor()
	var start := Vector2i(1, 0)
	check(g.try_move(start, 1, 0) == Vector2i(1, 1), "forward east moves")
	check(g.try_move(start, 0, 0) == start, "north wall blocks")
	check(g.try_move(start, 0, 1) == Vector2i(1, 1), "strafe right while facing north moves east")
	check(g.try_move(Vector2i(1, 2), 1, 0) == Vector2i(1, 2), "corridor end blocks")


func test_four_turns_is_identity() -> void:
	var f := 2
	for i in 4:
		f = Grid.turn(f, 1)
	check(f == 2, "four right turns = identity")


func test_spawn_is_walkable() -> void:
	var g := _corridor()
	var s := g.default_spawn()
	check(g.is_walkable(s), "default spawn walkable")
	check(g.open_facing(Vector2i(1, 0)) == 1, "open facing points down corridor")


## BSP wall lines inside open tiles (pillars, diagonal corners) stop a step even between two open tiles.
func test_line_blocks() -> void:
	var t := []
	for i in 16:
		t.append(5)
	t[4] = 0
	t[5] = 0
	t[6] = 0
	t[7] = 0  # (1, 2) keeps a way out east, so the failsafe stays out of this check
	var blocks := []
	blocks.resize(16)
	blocks.fill(0)
	blocks[5] = 1 << 1  # from (1, 1) east is blocked
	blocks[6] = 1 << 3  # and from (1, 2) west
	var g := Grid.new(t, 4, [], blocks)
	check(g.try_move(Vector2i(1, 0), 1, 0) == Vector2i(1, 1), "open step works")
	check(g.try_move(Vector2i(1, 1), 1, 0) == Vector2i(1, 1), "line blocks the step east")
	check(g.try_move(Vector2i(1, 2), 3, 0) == Vector2i(1, 2), "line blocks the step back west")
	var all_blocked := blocks.duplicate()
	all_blocked[5] = 15  # (1, 1): every way out blocked
	var trap := Grid.new(t, 4, [], all_blocked)
	check(trap.try_move(Vector2i(1, 1), 3, 0) == Vector2i(1, 0), "a tile with no way out still lets the player leave")


func test_level_loads_all_triangles() -> void:
	var levels := ProjectSettings.globalize_path("res://").path_join("../gamedata/levels").simplify_path()
	if not FileAccess.file_exists(levels.path_join("map_m01/level.json")):
		print("SKIP level tests: no exported levels")
		skipped_levels = true
		return
	var golden := {"map_test": 324, "map_m01": 16254}
	for map_name in golden:
		var loader := LevelLoader.new()
		var node := loader.load_level(levels, map_name)
		check(node != null, "%s loads" % map_name)
		check(loader.triangle_count == golden[map_name], "%s triangle count %d" % [map_name, loader.triangle_count])
		var g := loader.grid()
		check(g.is_walkable(g.default_spawn()), "%s spawn walkable" % map_name)
		if map_name == "map_m01":
			# The exit gallery runs over its own stairwell: it must be walked on top, not under its floor.
			var gallery := [Vector2i(13, 4), Vector2i(13, 3), Vector2i(12, 3)]
			check(gallery.all(func(c: Vector2i) -> bool: return absf(g.floor_at(c)) < 0.01) \
					and g.can_step(gallery[0], 3) and g.can_step(gallery[1], 0), "map_m01 exit gallery is level and open")
		if node:
			node.free()


## Walks every level's grid from its start (doors open, gates and fences shut): every exit must be within reach, and
## so must nearly all of the level (tiles wrongly closed by the collision export show up here).
func test_levels_are_walkable() -> void:
	if skipped_levels:
		return
	var levels := ProjectSettings.globalize_path("res://").path_join("../gamedata/levels").simplify_path()
	var least := {"map_m01": 290, "map_m02": 300, "map_m03": 375, "map_m04": 460, "map_m05": 465, "map_m06": 470,
			"map_m07": 410, "map_m08": 485, "map_forge": 410, "map_hub": 205}
	# Behind the chamfered corners of level 1, outside the map (they opened once by mistake).
	var outside := [Vector2i(5, 11), Vector2i(6, 19), Vector2i(7, 5), Vector2i(7, 20), Vector2i(10, 20)]
	var bad := []
	for map_name in least:
		var loader := LevelLoader.new()
		loader.data = JSON.parse_string(FileAccess.get_file_as_string(levels.path_join(map_name + "/level.json")))
		var g := loader.grid()
		var start := Vector2i(int(loader.data["spawn"]["row"]), int(loader.data["spawn"]["col"]))
		var seen := {start: true}
		var todo := [start]
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			for d in 4:
				var n: Vector2i = c + Grid.DIRS[d]
				if not seen.has(n) and g.can_step(c, d):
					seen[n] = true
					todo.append(n)
		if map_name == "map_hub" and not (seen.has(Vector2i(12, 9)) and seen.has(Vector2i(14, 20)) and seen.has(Vector2i(18, 1))):
			bad.append("map_hub: tiles under hanging rock are closed")
		if map_name == "map_m01" and outside.any(func(c: Vector2i) -> bool: return seen.has(c)):
			bad.append("map_m01: one can walk behind a corner, out of the map")
		if seen.size() < least[map_name]:
			bad.append("%s: only %d tiles within reach" % [map_name, seen.size()])
		for e in loader.data["events"]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				if int(loader.data["commands"][i]["op"]) == 2 and not seen.has(Vector2i(int(e["row"]), int(e["col"]))):
					bad.append("%s: exit %d,%d out of reach" % [map_name, e["row"], e["col"]])
	check(bad.is_empty(), "levels walkable %s" % [bad])


func test_rules() -> void:
	var weak := GameRules.monster_stats(0, 0)
	var strong := GameRules.monster_stats(0, 2)
	check(strong["health"] > weak["health"] and strong["damage"] > weak["damage"], "tiers scale stats")
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var ok := true
	for i in 200:
		var r := GameRules.player_attack(rng)
		if r["hit"] and (r["damage"] < GameRules.SWORD_DAMAGE.x or r["damage"] > GameRules.SWORD_DAMAGE.y * 2):
			ok = false
	check(ok, "player damage within sword range (x2 on crit)")
	check(GameRules.PICKUPS["Bag of Coins"] == ["gold", 50], "pickup table")
	var boss := GameRules.monster_stats(99, 0)
	check(boss["health"] == GameRules.BOSS[0], "unknown family uses boss stats")

	check(GameRules.incoming_damage(10, true, false) == 20, "heavy blow doubles damage")
	check(GameRules.incoming_damage(10, false, true) == 3, "blocking reduces damage")
	check(GameRules.outgoing_damage(10, 5, true) == 5, "exhausted attack halves damage")
	check(GameRules.outgoing_damage(10, 100, false) == 30, "sneak attack triples damage")
	check(is_equal_approx(GameRules.armor_reduction({"Leather Armor": 1, "Dragonscale Armor": 1}), 0.4), "best armor is worn")
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 7
	var in_range := true
	for i in 100:
		var r := GameRules.weapon_damage(rng2, "Crossbow", 0)
		if r["hit"] and (r["damage"] < 10 or r["damage"] > 32):
			in_range = false
	check(in_range, "crossbow damage range")
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 3
	var best_ok := true
	for i in 50:
		if GameRules.spell_damage(rng3, "Fire", 7) < 20 or GameRules.spell_damage(rng3, "Fire", 0) > 20:
			best_ok = false
	check(best_ok, "spells double damage against their best families (fire vs trolls)")


class FakeHud:
	var said: Array[String] = []
	var answer := ""  # what the "player" types into a rune lock
	func open_rune_lock(code: String, done: Callable) -> void:
		done.call(answer == code)
	func show_dialog(_speaker: String, t: String, _style: int = 2) -> void:
		said.append(t)
	func log_message(t: String) -> void:
		said.append(t)


class FakePlayer:
	func hurt() -> void:
		pass


class FakeGame:
	var hud := FakeHud.new()
	var audio = null
	var player := FakePlayer.new()
	var entity_list: Array = []
	var flats := {}
	var inventory := {}
	var lock_results: Array[bool] = []
	func rune_lock_result(ok: bool) -> void:
		lock_results.append(ok)
	var potions := 0
	var large_potions := 0
	var line_ops: Array = []
	func open_line(line: int) -> void:
		line_ops.append(["open", line])
	func close_line(line: int) -> void:
		line_ops.append(["close", line])
	func set_line_locked(line: int, value: bool) -> void:
		line_ops.append(["lock" if value else "unlock", line])
	var shown: Array = []
	func set_entity_visible(index: int, _on = true, _c = null) -> void:
		shown.append(index)
	func lerp_flat(flat: int, height: float, _ms: int) -> void:
		flats[flat] = height


## Prison levers (map_m02): the first pull counts down "2 more levers to go!", a second pull says it is jammed.
func test_lever_states() -> void:
	if skipped_levels:
		return
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/levels/map_m02/level.json").simplify_path()
	var level: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var g := FakeGame.new()
	var vm := ScriptVM.new()
	vm.setup(level, g)
	var lever := Vector2i(19, 16)
	vm.on_use(lever, 0)
	var first := "\n".join(g.hud.said)
	check(first.contains("2 more levers"), "first lever pull counts down: " + first)
	check(not first.contains("jammed"), "first lever pull is not jammed")
	g.hud.said.clear()
	vm.on_use(lever, 0)
	check("\n".join(g.hud.said).contains("jammed"), "second pull is jammed: " + "\n".join(g.hud.said))
	# Sonya's room: open until it shuts behind you, and again once she is dead.
	var game = preload("res://scripts/game.gd").new()
	game.find_traps(level["events"], level["doors"], level["commands"])
	check(game.trap_doors.keys().size() == 2 and game.trap_doors.has(Vector2i(14, 28)) and game.trap_doors.has(Vector2i(16, 28)),
			"the boss room's doors start free: %s" % [game.trap_doors.keys()])
	game.free()
	g.line_ops.clear()
	vm.boss_died()
	check(["open", 104] in g.line_ops and ["open", 230] in g.line_ops, "her death opens both doors")
	var loader := LevelLoader.new()
	loader.data = level
	for thing in level["things"]:
		if str(thing.get("name", "")) == "Lever":
			var node := Node3D.new()
			loader._hang_on_wall(node, thing, loader.grid(), 1.0 / 64.0)
			if is_equal_approx(node.position.x, 11.5):  # the arena's: on the wall under the gallery, seen from the north
				check(node.position.y == 0.0 and is_equal_approx(node.rotation.y, PI / 2), "the arena's lever is on the wall")
			node.free()
	# Every stair leads to a tile you can stand on.
	var bad_exits := []
	for from in ScriptVM.LEVELS.values():
		var here = JSON.parse_string(FileAccess.get_file_as_string(path.replace("map_m02", from)))
		for c in here["commands"]:
			if c["name"] == "EV_CHANGEMAP" and int(c["op"]) == 2:
				var to := str(ScriptVM.LEVELS.get(int(c["args"][0]), ""))
				var there = JSON.parse_string(FileAccess.get_file_as_string(path.replace("map_m02", to)))
				var tile := int(c["args"][1]) | ((int(c["args"][2]) & 3) << 8)
				if there == null or int(there["tiles"][tile]) & Grid.SOLID_BIT:
					bad_exits.append([from, to, tile / 32, tile % 32])
	check(bad_exits.is_empty(), "exits arrive on solid ground: %s" % [bad_exits])
	check(LevelEnd.rows({"time": 750.0, "secrets": 4, "kills": 60}, 5, 49).map(func(r): return r[1]) == ["0:12:30", "4/5", "49/49", "0", "0"],
			"the level end counts as the DS does")
	check(g.flats.get(0, -1.0) == 14.0, "first pull lowers the water to 14: %s" % g.flats)


## EV_REQITEM (op 38) stops the rest of its block unless the player carries the item.
func test_required_item() -> void:
	var cmd := func(op: int, name: String, args: Array) -> Dictionary:
		return {"op": op, "name": name, "args": args}
	var level := {"events": [{"row": 3, "col": 4, "id": 1, "start": 0, "count": 2, "flags": 0}],
		"commands": [cmd.call(38, "EV_REQITEM", [2, 6, 3, 0, 240, 0, 0, 0]),
			cmd.call(4, "EV_MESSAGE", [0, 0, 2, 0, 240, 0, 0, 0])],
		"strings": ["Thanks for the ring!"], "item_names": {"2:6": "Ring of Fortitude"}}
	var g := FakeGame.new()
	var vm := ScriptVM.new()
	vm.setup(level, g)
	vm.on_enter(Vector2i(3, 4), 0)
	check(g.hud.said.is_empty(), "no ring: the block stops")
	g.inventory["Ring of Fortitude"] = 1
	vm.on_enter(Vector2i(3, 4), 0)
	check(g.hud.said.has("Thanks for the ring!"), "with the ring the block goes on: %s" % [g.hud.said])


## EV_PASSWORD: the rest of the block runs only after the right rune code.
func test_rune_lock() -> void:
	var cmd := func(op: int, name: String, args: Array) -> Dictionary:
		return {"op": op, "name": name, "args": args}
	var level := {"events": [{"row": 2, "col": 2, "id": 1, "start": 0, "count": 2, "flags": 0}],
		"commands": [cmd.call(10, "EV_PASSWORD", [0, 0, 0, 0, 240, 0, 0, 0]),
			cmd.call(4, "EV_MESSAGE", [1, 0, 2, 0, 240, 0, 0, 0])],
		"strings": ["2311", "The rune door opens."], "item_names": {}}
	var g := FakeGame.new()
	var vm := ScriptVM.new()
	vm.setup(level, g)
	g.hud.answer = "1111"
	vm.on_enter(Vector2i(2, 2), 0)
	check(g.hud.said.is_empty() and g.lock_results == [false], "wrong code: nothing opens")
	g.hud.answer = "2311"
	vm.on_enter(Vector2i(2, 2), 0)
	check(g.hud.said.has("The rune door opens."), "right code: the block goes on")
	check(g.lock_results == [false, true], "results reported: %s" % [g.lock_results])


## Potions and ale (Effects): values from the original item texts.
func test_effects() -> void:
	var e := Effects.new()
	e.apply("Dwarven Ale")
	check(e.strength() == 10 and e.accuracy() == -15 and e.is_drunk(), "dwarven ale: str 10, acc -15, drunk")
	for i in 30:
		e.tick()
	check(e.listing().is_empty(), "ale wears off after 30 turns")
	e.apply("Potion of Avoidance")
	var dodged := 0
	for i in 6:
		if e.consume_avoid():
			dodged += 1
		e.tick()
	check(dodged == 4, "avoidance nullifies 4 attacks, got %d" % dodged)
	var p := Effects.new()
	check(p.add_negative("poison", 5, 3) and int(p.tick()["damage"]) == 3, "poison hurts each turn")
	p.apply("Potion of Remedy")
	check(not p.has_flag("poison") and not p.add_negative("poison", 5, 3), "remedy clears and protects")
	var q := Effects.new()
	q.from_dict(e.to_dict())
	check(q.to_dict() == e.to_dict(), "effects survive a save")


## The special weapons on a small open floor, with bare stand-ins for player and monsters.
func test_special_weapons() -> void:
	var game = preload("res://scripts/game.gd").new()
	root.add_child(game)
	current_scene = game
	var tiles := []
	tiles.resize(32 * 32)
	tiles.fill(0)
	game.grid = Grid.new(tiles)
	game.player = GridPlayer.new()
	game.add_child(game.player)
	game.player.grid = game.grid
	var put := func(cell: Vector2i, family: int) -> Dictionary:
		var sp := Sprite3D.new()
		sp.hframes = 9
		game.add_child(sp)
		var m := {"cell": cell, "name": "Orc", "family": family, "alive": true, "awake": true, "hidden": false, "sprite": sp,
				"heavy": false, "winding": false, "stunned": 99, "fear": 0, "heal_cd": 0, "fled": false,
				"stats": {"health": 500, "max_health": 500, "damage": 1, "accuracy": 0}}
		game.monsters[cell] = m
		return m
	var reset := func() -> void:
		game.monsters.clear()
		game.player.cell = Vector2i(10, 10)
		game.player.facing = 0
		game.health = 100
		game.rng.seed = 5
	for w in ["War Hammer", "Dragon's Breath", "Medusa Scroll"]:
		game.inventory[w] = 1

	reset.call()
	game.weapon = "War Hammer"
	game.wand_energy = 50
	var foes := [put.call(Vector2i(9, 10), 0), put.call(Vector2i(10, 11), 0), put.call(Vector2i(11, 10), 0)]
	game.player_attack()
	check(foes.all(func(m): return m["stats"]["health"] < 500) and game.monsters.has(Vector2i(8, 10))
			and game.monsters.has(Vector2i(10, 12)) and game.monsters.has(Vector2i(12, 10)), "hammer spin hits and throws back all around")
	check(game.wand_energy == 50 - GameRules.SPIN_COST, "the spin uses the wand's energy")

	reset.call()
	game.inventory["Sword"] = 1
	game.weapon = "Dragon's Breath"
	game.inventory["Gaya's Breath"] = 1
	foes = [put.call(Vector2i(9, 10), 0), put.call(Vector2i(9, 9), 0), put.call(Vector2i(9, 11), 0)]
	var behind: Dictionary = put.call(Vector2i(8, 10), 0)
	game.player_attack()
	check(foes.all(func(m): return m["stats"]["health"] < 500) and behind["stats"]["health"] == 500
			and not game.inventory.has("Gaya's Breath"), "dragon's breath burns the tile ahead and its sides")
	game.player_attack()
	check(game.weapon == "Sword", "without breath, back to the sword")

	reset.call()
	game.inventory["Phoenix Eggs"] = 1
	game.weapon = "Phoenix Eggs"
	foes = [put.call(Vector2i(9, 10), 0), put.call(Vector2i(9, 11), 0)]
	game.player_attack()
	check(foes.all(func(m): return m["stats"]["health"] < 500) and game.health < 100, "a phoenix egg hurts its thrower up close")
	check(game.weapon == "Sword" and not game.inventory.has("Phoenix Eggs"), "the last egg is gone")

	reset.call()
	game.weapon = "Medusa Scroll"
	var orc: Dictionary = put.call(Vector2i(9, 10), 0)
	for i in 12:
		if not orc.get("stone", false):
			game.player_attack()
	check(orc.get("stone", false), "the Medusa Scroll turns an orc to stone")
	game.weapon = "Sword"
	game.player_attack()
	check(not orc["alive"], "one blow shatters the statue")
	check(not GameRules.can_petrify(11) and not GameRules.can_petrify(20), "wraiths and bosses do not turn to stone")
	check(GameRules.fire_damage("Flaming Sword", 10, 7) == 15 and GameRules.fire_damage("Sword", 10, 7) == 10, "flaming sword burns trolls more")
	check(GayaStore.stock({}, 0).size() == GayaStore.GOODS.size() + GayaStore.ARMOURY.size() and GayaStore.stock({"War Bow": 1}, 9).size() \
			== GayaStore.GOODS.size() + GayaStore.ARMOURY.size() - 1, "Gaya sells a weapon once, as the campaign advances")
	game.free()


## Heavy combat with two players against an orc: one only swings, the other steps aside, parries and finishes.
func test_kits_and_notes() -> void:
	for hero in Techniques.HEROES:
		var kit := HeroKit.inventory(hero)
		var weapon := str(HeroKit.value(hero, "weapon", ""))
		check(kit.has(weapon) and not kit.has("Sword") and GameRules.WEAPONS.has(weapon) and kit.has("Wand"), "%s starts with %s" % [hero, weapon])
	var game = preload("res://scripts/game.gd").new()
	root.add_child(game)
	check(game.weapons_owned() == ["Sword"], "never empty-handed")
	game.inventory = HeroKit.inventory("rogue")
	check(game.weapons_owned() == ["Short Blade"], "the rogue carries only the short blade")
	var code := "Red Rune Door \u16a8 \u16a2 \u16a6 \u16a0"
	game.level_name = "Level 1"
	game.add_note(code, "Log of Davak")
	game.add_note(code, "Log of Davak")
	game.level_name = "Level 2"
	game.add_note(code)
	check(game.quest_log.size() == 2 and game.quest_log[0] == [code, "Level 1", "Log of Davak"], "notes keep their level, once each")
	check(RuneText.code(code) == [3, 1, 2, 0] and RuneText.plain(code) == "Red Rune Door", "a rune code is read in order")
	game.free()
	# Every page of the guide fits its parchment, in both languages and for every class.
	var guide := Guide.new()
	guide.title_font = load("res://fonts/fell_title.tres")
	guide.text_font = load("res://fonts/IMFellEnglish-Regular.ttf")
	var tallest := [0.0, 0.0]
	var widest := 0.0
	for hero in Techniques.HEROES:
		for spanish in [false, true]:
			guide.pages = GuideText.pages(hero, spanish, true)
			for i in 2:
				var column := 250.0 if i == 1 else 0.0
				tallest[i] = maxf(tallest[i], guide.content_height(i, 1000.0 - 52 - 108 - column, 1.0))
				for r in guide.pages[i]["rows"]:
					widest = maxf(widest, guide.caps_width(r[0], 1.0))
	check(tallest[0] <= 480.0 and tallest[0] > 100.0, "guide page 1 fits (%d)" % tallest[0])
	check(tallest[1] <= 480.0 and tallest[1] > 100.0, "guide page 2 fits (%d)" % tallest[1])
	check(widest <= 250.0, "the key caps fit their column (%d)" % widest)
	guide.free()
	check(GayaStore.ARMOURY.all(func(g): return GameRules.WEAPONS.has(g[0])), "everything in Gaya's armoury is a weapon")
	# Level 1 (15 recruits, 13 ratlings, a mimic) is worth one level up, not four.
	var total := GameRules.CLEAR_BONUS_XP
	for pair in [[0, 15], [1, 13], [2, 1]]:
		total += int(GameRules.heavy_stats(GameRules.monster_stats(pair[0], 0), pair[0])["xp"]) * int(pair[1])
	check(total >= GameRules.xp_for_next(1) and total < GameRules.xp_for_next(1) + GameRules.xp_for_next(2), "level 1 gives one level up (%d)" % total)


func test_techniques() -> void:
	var game = preload("res://scripts/game.gd").new()
	root.add_child(game)
	current_scene = game
	game.heavy_combat = true
	game.paced = false
	var tiles := []
	tiles.resize(32 * 32)
	tiles.fill(0)
	game.grid = Grid.new(tiles)
	game.player = GridPlayer.new()
	game.add_child(game.player)
	game.player.grid = game.grid
	var cam := Camera3D.new()
	game.player.add_child(cam)
	game.player.camera = cam
	var foe := func(cell: Vector2i, health := 200) -> Dictionary:
		var sp := Sprite3D.new()
		sp.hframes = 9
		game.add_child(sp)
		var m := {"cell": cell, "name": "Orc", "family": 0, "alive": true, "awake": true, "hidden": false, "sprite": sp,
				"heavy": false, "winding": false, "stunned": 99, "fear": 0, "heal_cd": 0, "fled": false,
				"stats": {"health": health, "max_health": health, "damage": 10, "accuracy": 100, "xp": 1}}
		game.monsters[cell] = m
		return m
	var ready := func(hero: String) -> void:
		for m in game.monsters.values():
			m["sprite"].free()
		game.monsters.clear()
		game.player.cell = Vector2i(10, 10)
		game.player.facing = 0
		game.health = 100
		game.stamina = 100
		game.techniques.hero = hero
		game.techniques.focus = 50
	# Warrior: closes in and throws the foe back; against another foe it is crushed.
	ready.call("warrior")
	var a: Dictionary = foe.call(Vector2i(7, 10))
	game.use_technique()
	check(game.player.cell == Vector2i(8, 10) and a["cell"] == Vector2i(6, 10) and a["stats"]["health"] < 200,
			"charge: lands beside the foe and throws it back")
	check(game.techniques.focus == 0, "a technique costs its focus")
	game.use_technique()
	check(game.player.cell == Vector2i(8, 10), "no focus, no technique")
	ready.call("warrior")
	a = foe.call(Vector2i(9, 10))
	var b: Dictionary = foe.call(Vector2i(8, 10))
	game.use_technique()
	check(a["cell"] == Vector2i(9, 10) and a["posture"] >= 90.0 and b["stats"]["health"] < 200, "charge: crushed between foes")
	# Rogue: behind it, looking at its back; the next blow always lands, three times as hard.
	ready.call("rogue")
	a = foe.call(Vector2i(8, 10))
	game.use_technique()
	check(game.player.cell == Vector2i(7, 10) and game.player.facing == 2, "shadow step: behind the foe, facing it")
	game.player_attack()
	check(200 - a["stats"]["health"] >= 24, "the ambush hits hard (%d)" % (200 - a["stats"]["health"]))
	# Mage: the rune waits for whoever steps on it, and reaches the next tile.
	ready.call("mage")
	game.use_technique()
	check(game.techniques.runes.has(Vector2i(9, 10)), "a rune lies on the tile ahead")
	a = foe.call(Vector2i(9, 10))
	b = foe.call(Vector2i(8, 10))
	game.wait()
	var da: int = 200 - a["stats"]["health"]
	var db: int = 200 - b["stats"]["health"]
	check(da >= 26 and db >= 13 and da > db and game.techniques.runes.is_empty(), "the rune bursts (%d, %d)" % [da, db])
	# A blow the player stepped out of lands on the foe standing there.
	ready.call("warrior")
	a = foe.call(Vector2i(9, 10))
	a["stunned"] = 0
	a["winding"] = true
	a["aim"] = [Vector2i(10, 10)]
	a["held"] = true  # no delayed blow this time
	b = foe.call(Vector2i(10, 10))
	game.player.cell = Vector2i(12, 10)
	game.wait()
	check(b["stats"]["health"] == 185, "foes strike each other (%d)" % b["stats"]["health"])
	# Stun cuts a blow short.
	ready.call("mage")
	a = foe.call(Vector2i(9, 10))
	a["winding"] = true
	game.spell = "Stun"
	game.wand_energy = 100
	game.cast_spell()
	check(not a["winding"] and game.wand_energy == 80, "Stun interrupts, and costs a mage less")
	var saved: Dictionary = game.techniques.to_dict()
	game.techniques.focus = 0
	game.techniques.from_dict(JSON.parse_string(JSON.stringify(saved)))
	check(game.techniques.focus == int(saved["focus"]), "focus is saved")
	current_scene = null
	game.free()


func test_heavy_combat() -> void:
	var game = preload("res://scripts/game.gd").new()
	root.add_child(game)
	current_scene = game
	game.heavy_combat = true
	game.paced = false
	var tiles := []
	tiles.resize(32 * 32)
	tiles.fill(0)
	game.grid = Grid.new(tiles)
	game.player = GridPlayer.new()
	game.add_child(game.player)
	game.player.grid = game.grid
	var fight := func(family: int, style: String, seed_value: int) -> Dictionary:
		for m in game.monsters.values():
			m["sprite"].free()
		game.monsters.clear()
		game.remains.clear()
		game.player.cell = Vector2i(10, 10)
		game.player.facing = 0
		game.health = 100
		game.dead = false
		game.stamina = 100
		game.xp = 0
		game.blocking = false
		game.rng.seed = seed_value
		var st := GameRules.monster_stats(family, 0)
		st = GameRules.heavy_stats(st, family)
		var sp := Sprite3D.new()
		sp.hframes = 9
		game.add_child(sp)
		var m := {"cell": Vector2i(9, 10), "name": "Orc", "family": family, "alive": true, "awake": true, "hidden": false,
				"sprite": sp, "heavy": GameRules.is_heavy(family) or family == 2, "winding": false, "stunned": 0, "fear": 0, "heal_cd": 0,
				"fled": false, "stats": st}
		game.monsters[m["cell"]] = m
		var turns := 0
		var broke := false
		while m["alive"] and not game.dead and turns < 80:
			turns += 1
			broke = broke or int(m.get("broken", 0)) > 0
			if style == "parry" and m["winding"] and game.stamina >= GameRules.STAMINA_BLOCK:
				game.block()
			elif style == "wait":
				game.wait()
			else:
				game.player_attack()
		return {"turns": turns, "won": not m["alive"], "health": game.health, "broke": broke}
	var report := []
	var ok := true
	for family in [1, 0, 7, 2]:
		var brute := [0, 0, 0]
		var skilled := [0, 0, 0]
		for i in 20:
			for pair in [["swing", brute], ["parry", skilled]]:
				var f: Dictionary = fight.call(family, pair[0], 100 + i)
				pair[1][0] += int(f["won"])
				pair[1][1] += f["turns"]
				pair[1][2] += f["health"]
		report.append("family %d: swinging won %d/20 in %d turns, %d health left; parrying %d/20 in %d turns, %d left" % [family,
				brute[0], brute[1] / 20, brute[2] / 20, skilled[0], skilled[1] / 20, skilled[2] / 20])
		ok = ok and skilled[2] > brute[2] and skilled[0] >= brute[0] and skilled[0] >= (10 if family == 2 else 18)  # a mimic is meant to call for potions and magic
	for line in report:
		print("  ", line)
	check(ok, "in heavy combat a guard pays better than swinging")
	check(fight.call(7, "parry", 3)["broke"], "parries break a troll's posture")

	# Stepping out of the marked tile: the blow hits the floor and the foe is left open.
	fight.call(0, "none", 1)
	for m in game.monsters.values():
		m["sprite"].free()
	game.monsters.clear()
	game.player.cell = Vector2i(10, 10)
	game.health = 100
	game.dead = false
	game.stamina = 100
	var sp := Sprite3D.new()
	sp.hframes = 9
	game.add_child(sp)
	var orc := {"cell": Vector2i(9, 10), "name": "Orc", "family": 0, "alive": true, "awake": true, "hidden": false, "sprite": sp,
			"heavy": false, "winding": false, "stunned": 0, "fear": 0, "heal_cd": 0, "fled": false,
			"stats": {"health": 200, "max_health": 200, "damage": 10, "accuracy": 75}}
	game.monsters[orc["cell"]] = orc
	game.wait()
	check(orc["winding"] and orc["aim"] == [Vector2i(10, 10)] and game.health == 100 and game._marks.size() == 1,
			"a foe marks the tile a turn before it strikes")
	orc["held"] = true  # no delayed blow this time
	game.player.last_cell = game.player.cell
	game.player.cell = Vector2i(10, 11)
	game._on_player_acted()
	check(game.health == 100 and orc["recover"] == 1 and game._marks.is_empty(), "stepping aside dodges the blow")
	game.free()


## Experience curve: increasing, and a first level reachable with a handful of kills.
func test_xp_curve() -> void:
	check(GameRules.xp_for_next(1) < GameRules.xp_for_next(2) and GameRules.xp_for_next(2) < GameRules.xp_for_next(5), "xp curve grows")
	var orc := GameRules.monster_stats(0, 0)
	check(GameRules.xp_for_next(1) / max(1, GameRules.monster_xp(orc)) in range(12, 20), "level 2 takes most of the first level")


## The sound map comes from the original tables (tools/sound_map.py): variant groups, per-family monster voices,
## per-weapon impacts, and the header volume restored on top of the normalized remaster.
func test_audio_map() -> void:
	var a := GameAudio.new()
	a.table = JSON.parse_string(FileAccess.get_file_as_string("res://data/sounds.json"))
	var step := a.resolve(90)
	check(step in [91, 92, 93], "footstep group 90 plays one of 91-93")
	check(a.table["monsters"]["0"]["death"] == [151.0], "orc death voice is record 151")
	check(a.table["weapons"]["Sword"]["miss"] == [233.0], "sword miss is record 233")
	check(a.table["spells"].size() == 4 and a.table["roles"].has("footstep_water"), "spells and footstep sets")
	for i in 91:
		a.index.append({"volume": 32 if i == 90 else 128})
	check(absf(a.record_db(90) + 12.04) < 0.1 and a.record_db(5) == 0.0, "header volume 32 is -12 dB")
	check(a.table["music"]["map_m02"] == a.table["music"]["map_m01"], "level 2 keeps level 1's calm music")
	a.free()


## The Dragon's Lair rebuilt round the 3D Gaya: her tiles are closed, everything else and its treasure within reach.
func test_lair() -> void:
	var levels := ProjectSettings.globalize_path("res://").path_join("../gamedata/levels").simplify_path()
	if skipped_levels or not Lair.available(levels.path_join(Lair.MAP)):
		print("SKIP lair test: no gamedata/models/gaya.bin")
		return
	var loader := LevelLoader.new()
	loader.data = JSON.parse_string(FileAccess.get_file_as_string(levels.path_join("map_hub/level.json")))
	loader.lair = true
	Lair.move_loot(loader.data)
	var g := loader.grid()
	var seen := {Vector2i(12, 7): true}
	var todo := [Vector2i(12, 7)]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in 4:
			var n: Vector2i = c + Grid.DIRS[d]
			if not seen.has(n) and g.can_step(c, d):
				seen[n] = true
				todo.append(n)
	var bad := Lair.GAYA_TILES.filter(func(c: Vector2i) -> bool: return seen.has(c))
	for t in loader.data["things"]:
		var at := Vector2i(int(t["y"]) / 64, int(t["x"]) / 64)
		var near: bool = seen.has(at) or Grid.DIRS.any(func(d: Vector2i) -> bool: return seen.has(at + d))
		if Lair.on_hoard(at) and (not seen.has(at) if t.get("kind") == "item" else t.get("kind") == "breakable" and not near):
			bad.append([t["name"], at])
	extra_checks += 1
	check(bad.is_empty(), "the lair can be walked and looted %s" % [bad])


## Walls that meet others facing the opposite way keep their own normal (they went black when averaged).
func test_wall_normals() -> void:
	var a := [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 0, 0)]
	var b := [Vector3(0, 0, 0), Vector3(-1, 0, 0), Vector3(0, -1, 0)]
	b.reverse()
	var v := PackedVector3Array(a + b)
	var n := LevelLoader.new()._normals(v)
	check(Array(n).all(func(x: Vector3) -> bool: return absf(absf(x.z) - 1.0) < 0.001), "opposed walls stay lit")


## Level 1 scripts: tiles beside the rune door (line 152) close it behind the player (op 16), they never open it;
## only the puzzle does (UNLOCK, op 15, LOCK). The magic map hint (leave event) shows once.
func test_m01_doors_and_hints() -> void:
	if skipped_levels:
		return
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/levels/map_m01/level.json")
	var level = JSON.parse_string(FileAccess.get_file_as_string(path))
	var g := FakeGame.new()
	var vm := ScriptVM.new()
	vm.setup(level, g)
	vm.on_enter(Vector2i(14, 19), 1)
	vm.on_enter(Vector2i(14, 21), 3)
	var opened := g.line_ops.filter(func(o): return o[0] == "open" and int(o[1]) == 152)
	var closed := g.line_ops.filter(func(o): return o[0] == "close" and int(o[1]) == 152)
	check(opened.is_empty() and not closed.is_empty(), "walking past the rune door closes it, never opens it: %s" % [g.line_ops])
	g.hud.said.clear()
	for k in 3:
		vm.on_leave(Vector2i(9, 16), 1)
		vm.on_leave(Vector2i(9, 16), 3)
	check(g.hud.said.size() == 1, "magic map hint shows once (%d)" % g.hud.said.size())
	g.line_ops.clear()
	g.hud.answer = vm.text(0x26).strip_edges()
	vm.on_use(Vector2i(13, 20), 1)
	var seq := g.line_ops.map(func(o): return o[0])
	check(seq.slice(0, 3) == ["unlock", "open", "lock"], "the right runes unlock, open and re-lock: %s" % [seq])
