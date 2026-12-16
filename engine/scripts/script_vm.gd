class_name ScriptVM
extends RefCounted
## Map scripts (docs/formats/maps.md): tile events run 9-byte commands when the player enters the tile.
## Implemented: level exits, messages, notes, dialogs, sounds, screen shakes. Other opcodes are logged and skipped
## until they are reverse engineered (roadmap 5.3).

## EV_CHANGEMAP target -> map, reconstructed from the exits' forward and back links of every level.
const LEVELS := {0: "map_m01", 1: "map_m02", 2: "map_m03", 3: "map_hub", 4: "map_hub", 5: "map_m04",
		6: "map_m05", 7: "map_forge", 8: "map_m06", 9: "map_m07", 10: "map_m08", 11: "map_lava", 12: "map_bug"}

var _last_words := ""  # the line read last: a note that follows it keeps it
var events := {}  # Vector2i -> Array of event dicts
var commands: Array = []
var strings: Array = []
var wand_chats: Array = []
var item_names := {}
var fired := {}
## Tile state machine: every command carries a state in byte 7 (args[6]: 0 = state 0, 1 << (n - 1) = state n) and only runs while its tile is in that
## state; EV_CHANGESTATE moves tiles between states (levers that jam after use, "2 more levers to go").
var stateful := {}  # Vector2i -> true for tiles that use states (they re-run on every visit instead of once)
var game  # Game
var unknown := {}
var debug := false
var _current_cell := Vector2i(-1, -1)  # tile whose commands are running (who is speaking there)
var _abort := false  # set by a failed condition: stops the rest of the current block
var _aborted := false  # some block was cut short: its event may run again on a later visit

signal change_map(map_name: String, tile: Vector2i, facing: int)


func setup(level: Dictionary, g) -> void:
	game = g
	commands = level.get("commands", [])
	strings = level.get("strings", [])
	wand_chats = level.get("wand_chats", [])
	item_names = level.get("item_names", {})
	for e in level.get("events", []):
		var cell := Vector2i(int(e["row"]), int(e["col"]))
		if not events.has(cell):
			events[cell] = []
		events[cell].append(e)
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if i < commands.size() and _cmd_state(commands[i]) != 0:
				stateful[cell] = true
	# Water flats start at the first level the scripts give them (EV_LERPFLAT args: flat, height, u16 ms).
	var seen := {}
	for c in commands:
		if c["name"] == "EV_LERPFLAT" and not seen.has(int(c["args"][0])) and game.has_method("lerp_flat"):
			seen[int(c["args"][0])] = true
			game.lerp_flat(int(c["args"][0]), float(c["args"][1]), 0)
	for c in commands:
		if c["name"] == "EV_CHANGESTATE" and int(c["op"]) in [11, 19, 20]:
			stateful[Vector2i(int(c["args"][1]), int(c["args"][0]))] = true


## Original strings mark hyphenation points with '-' inside words ("be-long"), use '--' for a real hyphen
## and '|' for line breaks. A '-' next to a space is a dash and is kept.
static func clean(text: String) -> String:
	var t := text.replace("\u007f", "\u2014")
	var runes := ["\u16a0", "\u16a2", "\u16a6", "\u16a8"]
	for i in 4:
		t = t.replace(char(0x81 + i), runes[i])
	var re := RegEx.new()
	re.compile("(?<=\\w)--(?=\\w)")
	t = re.sub(t, "\u0001", true)
	re.compile(" ?--")
	t = re.sub(t, " \u2014 ", true)
	re.compile("(?<=\\w)-(?=\\w)")
	t = re.sub(t, "", true)
	t = t.replace("\u0001", "-").replace("|", "\n")
	re.compile(" {2,}")
	return re.sub(t, " ", true)


func text(index: int) -> String:
	return clean(strings[index]) if index >= 0 and index < strings.size() else ""


## Every line this level can put in the dialog box, exactly as shown (for tools/voices.py). The voice file of a
## line is named after the MD5 of its stripped text, so any change of wording simply has no voice yet.
func voice_lines() -> Array:
	var cell_of := {}
	for cell in events:
		for e in events[cell]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				cell_of[i] = [cell.x, cell.y]
	var out: Array = []
	for i in commands.size():
		var c: Dictionary = commands[i]
		var a: Array = c["args"]
		var t := ""
		var idx := -1
		match str(c["name"]):
			"EV_MESSAGE", "EV_FORCEMESSAGE", "EV_NOTE":
				idx = int(a[0])
				t = text(idx)
			"EV_DIALOG":
				idx = int(a[2])
				t = text(idx)
			"EV_WANDCHAT":
				if int(a[0]) < wand_chats.size():
					t = "Ellon: " + clean(wand_chats[int(a[0])])
		t = t.strip_edges()
		if t == "":
			continue
		out.append({"key": t.md5_text(), "text": t, "kind": str(c["name"]), "type": int(a[0]),
				"string": idx, "cell": cell_of.get(i, [-1, -1]), "command": i})
	return out


## Per-command trigger masks (byte 5 / byte 6 of each command), one bit per direction:
## byte5 >> 4 = entering the tile, byte5 & 15 = leaving it, byte6 >> 4 = using it (facing it).
## Bits by movement / facing direction, verified on every single-direction enter command (255 of 255).
const DIR_BITS := [4, 8, 1, 2]  # engine facing N, E, S, W
enum Trigger { ALL, ENTER, LEAVE, USE }


static func matches(c: Dictionary, trigger: int, dir: int) -> bool:
	if trigger == Trigger.ALL:
		return true
	var a: Array = c["args"]
	var bit: int = DIR_BITS[dir]
	match trigger:
		Trigger.ENTER:
			return (int(a[4]) >> 4) & bit != 0
		Trigger.LEAVE:
			return int(a[4]) & bit != 0
		Trigger.USE:
			return (int(a[5]) >> 4) & bit != 0
	return false


## Tile states live in `fired` (saved per map by Session) under "state", keyed "row,col".
## The hidden tile whose script the game itself runs when the level's boss falls (its doors open again).
const BOSS_DEATH := Vector2i(2, 0)


func boss_died() -> void:
	if events.has(BOSS_DEATH) and not fired.has("boss"):
		fired["boss"] = true
		_trigger_tile(BOSS_DEATH, 0)


## A loaded game: levers already pulled (their tile has moved to its "jammed" state) lie over.
func restore_levers() -> void:
	for cell in events:
		for e in events[cell]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				if commands[i]["name"] == "EV_SWITCHON" and _state(cell) > 0:
					var a: Array = commands[i]["args"]
					game.pull_lever(Vector2i(int(a[1]), int(a[0])), true, false)


func _state(cell: Vector2i) -> int:
	return int(fired.get("state", {}).get("%d,%d" % [cell.x, cell.y], 0))


func _set_state(cell: Vector2i, value: int) -> void:
	if not fired.has("state"):
		fired["state"] = {}
	fired["state"]["%d,%d" % [cell.x, cell.y]] = value


static func _cmd_state(c: Dictionary) -> int:
	var m := int(c["args"][6])
	var n := 0
	while m > 0:
		m >>= 1
		n += 1
	return n


func has_event(cell: Vector2i) -> bool:
	return events.has(cell)


## "Use" on a tile in front of the player (levers, notes, NPCs), facing `dir`. Repeatable.
func on_use(cell: Vector2i, dir: int) -> void:
	if not events.has(cell):
		return
	for e in events[cell]:
		if not _run_block(int(e["start"]), int(e["count"]), 0, Trigger.USE, dir, cell):
			return


## Leaving `cell` moving in `dir`. Like entering, an event runs once (messages, notes, tutorials) unless its tile
## uses states or the block was cut short.
func on_leave(cell: Vector2i, dir: int) -> void:
	if not events.has(cell):
		return
	if debug:
		print("script: leave ", cell, " dir ", dir)
	for e in events[cell]:
		var key := "%d" % int(e["id"])
		if fired.has(key) and not stateful.has(cell):
			continue
		var any := false
		var st: int = _state(cell)
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if matches(commands[i], Trigger.LEAVE, dir) and _cmd_state(commands[i]) == st:
				any = true
		if not any:
			continue
		fired[key] = true
		_aborted = false
		var go_on := _run_block(int(e["start"]), int(e["count"]), 0, Trigger.LEAVE, dir, cell)
		if _aborted:
			fired.erase(key)
		if not go_on:
			return


## Entering `cell` moving in `dir`; dir = -1 runs everything (level start-up and start tile).
func on_enter(cell: Vector2i, dir: int = -1) -> void:
	if not events.has(cell):
		return
	if debug:
		print("script: enter ", cell, " events ", events[cell].map(func(e): return [e["id"], e["start"], e["count"], e["flags"]]))
	for e in events[cell]:
		var key := "%d" % int(e["id"])
		var is_exit := false
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if i < commands.size() and commands[i]["name"] == "EV_CHANGEMAP":
				is_exit = true
		if fired.has(key) and not is_exit and not stateful.has(cell):
			continue
		# A level exit takes you whichever way you step onto it: level 1's exit sits in a sunken pocket entered from
		# the south, while its mask only names one direction, and the level could not be left.
		var trigger := Trigger.ALL if dir < 0 or is_exit else Trigger.ENTER
		var any := false
		var st: int = _state(cell)
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if matches(commands[i], trigger, max(dir, 0)) and _cmd_state(commands[i]) == st:
				any = true
		if not any:
			continue
		fired[key] = true
		_aborted = false
		var go_on := _run_block(int(e["start"]), int(e["count"]), 0, trigger, max(dir, 0), cell)
		if _aborted:
			fired.erase(key)
		if not go_on:
			return


## Entity index argument: first byte, or the first two bytes when that still names a placed thing.
func _entity_index(a: Array) -> int:
	var wide := int(a[0]) | (int(a[1]) << 8)
	return wide if wide < game.entity_list.size() else int(a[0])


## Stepping into a Fire Portal runs its tile's commands (they carry no enter mask; the portal object fires them).
func enter_portal(cell: Vector2i) -> void:
	_trigger_tile_always(cell)


func _trigger_tile_always(cell: Vector2i) -> void:
	if not events.has(cell):
		return
	for e in events[cell]:
		if not _run_block(int(e["start"]), int(e["count"]), 0, Trigger.ALL, 0, cell):
			return


func _trigger_tile(cell: Vector2i, depth: int) -> bool:
	if not events.has(cell):
		return true
	for e in events[cell]:
		var key := "%d" % int(e["id"])
		if fired.has(key) and not stateful.has(cell):
			continue
		fired[key] = true
		if not _run_block(int(e["start"]), int(e["count"]), depth, Trigger.ALL, 0, cell):
			return false
	return true


## Map the player came from: a tile with two exits leads forward unless that would go back there.
var previous_map := ""


## Runs commands [start, start + count). Returns false when execution must stop (level change).
func _run_block(start: int, count: int, depth: int, trigger: int = Trigger.ALL, dir: int = 0,
		cell := Vector2i(-1, -1), fixed_state: int = -1) -> bool:
	if depth > 4:
		return true
	# Read once: changes apply from the next run. A block resumed after a pause keeps the state it started with
	# (the intro changes its own tile's state before its dialogs).
	var state: int = fixed_state if fixed_state >= 0 else _state(cell)
	if cell.x >= 0:
		_current_cell = cell
	var exits: Array = []
	for i in range(start, min(start + count, commands.size())):
		if commands[i]["name"] == "EV_CHANGEMAP":
			exits.append(i)
	var chosen := -1
	if exits.size() > 1:
		for i in exits:
			if LEVELS.get(int(commands[i]["args"][0]), "") != previous_map:
				chosen = i
		if chosen == -1:
			chosen = exits[0]
	for i in range(start, start + count):
		if i >= commands.size():
			break
		var c: Dictionary = commands[i]
		if not matches(c, trigger, dir) or _cmd_state(c) != state:
			continue
		if chosen >= 0 and c["name"] == "EV_CHANGEMAP" and i != chosen:
			continue
		if c["name"] == "EV_TRIGGER":
			# Runs the events of another tile (args: column, row), every command regardless of its mask.
			var a: Array = c["args"]
			if not _trigger_tile(Vector2i(int(a[1]), int(a[0])), depth + 1):
				return false
			continue
		if c["name"] == "EV_PASSWORD":
			# Rune lock: the rest of the block waits for the code (a map string of digits 1-4).
			var lock_code := text(int(c["args"][0])).strip_edges()
			if game.hud and game.hud.has_method("open_rune_lock") and lock_code.is_valid_int():
				var rest := i + 1
				var left := start + count - rest
				_aborted = true  # the event stays armed: a wrong code or leaving the lock lets the player try again
				game.hud.open_rune_lock(lock_code, func(ok: bool): _password_done(ok, rest, left, depth, trigger, dir, cell))
				return true
			continue
		if c["name"] == "EV_TRIGGERIF":
			# Same with a condition (args[2]) not decoded yet: skipped for now.
			unknown[c["name"]] = unknown.get(c["name"], 0) + 1
			continue
		if not _run(c):
			return false
		# The DS's script thread waits: a dialog until it is read, EV_WAIT for its time (u16 ms). The rest of the
		# block resumes afterwards, so a cutscene plays in order (the ghost speaks, then walks off).
		var rest := i + 1
		var left := start + count - rest
		if left > 0 and game.hud and game.hud.has_method("after_dialogs"):
			if c["name"] in ["EV_DIALOG", "EV_WANDCHAT", "EV_NOTE"] and game.hud.dialog_open():
				game.hud.after_dialogs(func(): _run_block(rest, left, depth, trigger, dir, cell, state))
				return true
			if c["name"] == "EV_WAIT":
				var ms := int(c["args"][0]) | (int(c["args"][1]) << 8)
				game.hud.after_seconds(ms / 1000.0, func(): _run_block(rest, left, depth, trigger, dir, cell, state))
				return true
		if _abort:
			_abort = false
			_aborted = true
			return true
	return true


## Fire Portal (op 59): args level, column, row, facing (header coding). In this command level 11 is the
## Dragon's Lair (hub); the destination tile is the matching portal there. Portals in the hub only lead to
## levels already reached (the original lights them as levels are completed).
const PORTAL_LEVELS := {0: "map_m01", 1: "map_m02", 2: "map_m03", 5: "map_m04", 6: "map_m05", 7: "map_forge",
		8: "map_m06", 9: "map_m07", 10: "map_m08", 11: "map_hub"}


## Where the map script slides the boulder standing on `cell` (EV_LERPSPRITE of that thing on that tile's events),
## or (-1, -1). Level 1's boulder guards the exit pocket: the script rolls it aside into its alcove.
func boulder_slide(cell: Vector2i, entity: int) -> Vector2i:
	for e in events.get(cell, []):
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if i < commands.size() and commands[i]["name"] == "EV_LERPSPRITE":
				var a: Array = commands[i]["args"]
				var v := int(a[0]) | (int(a[1]) << 8) | (int(a[2]) << 16) | (int(a[3]) << 24)
				if (v >> 7) & 0x3ff == entity:
					return Vector2i((v >> 22) & 31, (v >> 17) & 31)
	return Vector2i(-1, -1)


## Whether the Fire Portal on `cell` leads somewhere the player may go: 1 lit, 0 dormant, -1 no portal there.
func portal_state(cell: Vector2i) -> int:
	for e in events.get(cell, []):
		for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
			if i < commands.size() and int(commands[i]["op"]) == 59:
				var target: String = PORTAL_LEVELS.get(int(commands[i]["args"][0]), "")
				if target == "":
					continue
				var session = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Session")
				return 1 if target == "map_hub" or session == null or session.fired.has(target) else 0
	return -1


func _fire_portal(a: Array) -> bool:
	var target: String = PORTAL_LEVELS.get(int(a[0]), "")
	if target == "":
		return true
	var session = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Session")
	var inactive: bool = target != "map_hub" and session != null and not session.fired.has(target)
	if inactive:
		if game.hud:
			game.hud.log_message(UiText.code(15, "INACTIVE FIRE PORTAL").get_slice("\n", 0))
		return true
	change_map.emit(target, Vector2i(int(a[2]), int(a[1])), [3, 1, 0, 2][int(a[3]) & 3])
	return false


func _password_done(ok: bool, rest: int, left: int, depth: int, trigger: int, dir: int, cell: Vector2i) -> void:
	if ok:
		game.rune_lock_result(true)
		_run_block(rest, left, depth, trigger, dir, cell)
	else:
		game.rune_lock_result(false)


## Returns false when execution must stop (level change).
func _run(c: Dictionary) -> bool:
	var a: Array = c["args"]
	if int(c["op"]) == 59:
		return _fire_portal(a)
	match str(c["name"]):
		"EV_CHANGEMAP":
			var target := int(a[0])
			if LEVELS.has(target):
				# Destination: 10-bit tile index (a1 | (a2 & 3) << 8); a2 >> 2 = arrival facing coded like
				# the BSP header (0 W, 1 E, 2 N, 3 S).
				var tile := int(a[1]) | ((int(a[2]) & 3) << 8)
				var facing: int = [3, 1, 0, 2][(int(a[2]) >> 2) & 3]
				change_map.emit(LEVELS[target], Vector2i(tile / 32, tile % 32), facing)
				return false
		"EV_MESSAGE", "EV_FORCEMESSAGE", "EV_NOTE":
			var t := text(int(a[0]))
			if t != "" and game.hud:
				if c["name"] == "EV_MESSAGE" and game.hud.has_method("log_message"):
					game.hud.log_message(t)  # short notices ("Boulder stuck!") go to the message line, as on the DS
				else:
					game.hud.show_dialog("", t, 3)
			if c["name"] == "EV_NOTE" and t != "" and game.has_method("add_note"):
				game.add_note(t, _last_words)
		"EV_DIALOG":
			var t := text(int(a[2]))
			if debug:
				print("  dialog ", a.slice(0, 4), " -> ", t.left(40))
			if t != "":
				_last_words = t
			if t != "" and game.hud:
				# Style (args[0]): 1 your party (you, Ellon), 2 tutorial, 3 note / journal, 6 another character,
				# 4 silent. The DS picks the box and the sound from it (dialog routine at ARM9 0x0201ABE4).
				var style := int(a[0])
				var who := ""
				if style == 6 and game.has_method("speaker_name"):  # style 1 is your own party: no one else's name
					who = game.speaker_name(_current_cell)
				game.hud.show_dialog(who, t, style)
		"EV_WANDCHAT":
			var i := int(a[0])
			if i < wand_chats.size() and game.hud:
				game.hud.show_dialog("Ellon", clean(wand_chats[i]), 1)
		"EV_PLAYSOUND":
			if game.audio:
				game.audio.play_record(int(a[0]))  # music records switch the level music
		"EV_GIVEITEM", "EV_TAKEITEM":
			# Args: item subtype, item id, amount (e.g. 3:2 x20 = crossbow bolts, 1:4 = crossbow).
			var key := "%d:%d" % [int(a[0]), int(a[1])]
			var item_name: String = item_names.get(key, "item " + key)
			game.give_item(item_name, int(a[2]) if c["name"] == "EV_GIVEITEM" else -int(a[2]))
		"EV_SHOW", "EV_HIDE":
			game.set_entity_visible(_entity_index(a), c["name"] == "EV_SHOW")
		"EV_WAKEMONSTER":
			game.wake_monster(_entity_index(a))
		"EV_LOCK", "EV_UNLOCK":
			game.set_line_locked(int(a[0]) | (int(a[1]) << 8), c["name"] == "EV_LOCK")
		"EV_*LINE":
			# Op 15 opens a door line (it stays shut while locked: puzzles UNLOCK, open, LOCK again); op 16 closes
			# it. Door tiles carry op 15 on "use" and the tiles beside them op 16 on "enter": a door shuts behind you.
			if int(c["op"]) == 15:
				game.open_line(int(a[0]) | (int(a[1]) << 8))
			elif int(c["op"]) == 16:
				game.close_line(int(a[0]) | (int(a[1]) << 8))
		"EV_SCREENSHAKE":
			game.player.hurt()
		"EV_SETDRAGONMOOD":
			game.dragon_mood = int(a[0])
		"EV_REQMOOD":
			# Op 94: go on only while Gaya's mood is within [a2, a3] (her greeting depends on it).
			if int(c["op"]) == 94 and not (int(a[2]) <= int(game.dragon_mood) and int(game.dragon_mood) <= int(a[3])):
				_abort = true
		"EV_OPENSTORE":
			if game.hud and game.hud.has_method("open_store"):
				game.hud.open_store(game)
		"EV_REQITEM":
			# Op 38: continue only if the player carries the item (subtype a0, id a1); e.g. Jem's ring, Dwarven Ale.
			if int(c["op"]) == 38:
				var item_name: String = item_names.get("%d:%d" % [int(a[0]), int(a[1])], "")
				var has: bool = game.inventory.has(item_name)
				if item_name == "Health Potion":
					has = game.potions > 0
				elif item_name == "Lg. Health Potion":
					has = game.large_potions > 0
				if item_name == "" or not has:
					_abort = true
		"EV_ABORTMOVE":
			# Entering from a direction in the command's enter mask is refused.
			if game.player and game.player.has_method("bounce_back"):
				game.player.bounce_back()
			_abort = true
		"EV_GOTO":
			# Args: column, row, facing coded like the BSP header (0 W, 1 E, 2 N, 3 S). 119 of 124 targets are open.
			var to := Vector2i(int(a[1]), int(a[0]))
			if game.player and game.player.has_method("teleport") and game.grid.is_walkable(to):
				game.player.teleport(to, [3, 1, 0, 2][int(a[2]) & 3])
		"EV_LERPFLAT":
			game.lerp_flat(int(a[0]), float(a[1]), int(a[2]) | (int(a[3]) << 8))
		"EV_CHANGESTATE":
			var t := Vector2i(int(a[1]), int(a[0]))  # args: column, row
			match int(c["op"]):
				19:
					_set_state(t, _state(t) + 1)
				11:
					_set_state(t, int(a[2]))
				20:
					_set_state(t, max(0, _state(t) - 1))
				_:
					unknown["EV_CHANGESTATE %d" % int(c["op"])] = 1
		"EV_SWITCHON", "EV_SWITCHOFF":
			if game.has_method("pull_lever"):
				game.pull_lever(Vector2i(int(a[1]), int(a[0])), c["name"] == "EV_SWITCHON")
		"EV_AWARDSECRET":
			game.award_secret()
		"EV_CRYSTALHEAL":
			game.crystal_heal()
		"EV_STEALGOLD":
			game.steal_gold(int(a[0]) | (int(a[1]) << 8))
		"EV_GIVERELIQUARYLOOT":
			game.reliquary_loot(int(a[0]))
		"EV_DAMAGEENTITY":
			# Args: u16 damage, u16 entity index (0xFFFF = not a monster: ignored).
			game.damage_entity(int(a[2]) | (int(a[3]) << 8), int(a[0]) | (int(a[1]) << 8))
		"EV_SHOWCORPSE":
			if game.has_method("show_corpse"):
				game.show_corpse(_entity_index(a))
		"EV_LERPSPRITE":
			# Op 75, one 32-bit argument (ARM9 0x0204FDD8): bits 0-6 time (tenths of a second), 7-16 entity,
			# 17-21 column, 22-26 row of the destination tile. The intro ghost glides up to you, then through a door.
			var v := int(a[0]) | (int(a[1]) << 8) | (int(a[2]) << 16) | (int(a[3]) << 24)
			if game.has_method("move_entity"):
				game.move_entity((v >> 7) & 0x3ff, Vector2i((v >> 22) & 31, (v >> 17) & 31), float(v & 0x7f) / 10.0)
		"EV_ENDCINEMATIC":
			if game.has_signal("cinematic_ended"):
				game.cinematic_ended.emit()
		"EV_WAIT", "EV_CAMERAKEY", "EV_CAMERATIME", "EV_STARTCINEMATIC":
			pass  # EV_WAIT pauses the block (_run_block); the camera keys are not staged yet
		_:
			unknown[c["name"]] = unknown.get(c["name"], 0) + 1
	return true
