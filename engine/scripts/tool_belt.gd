class_name ToolBelt
extends Control
## The tool belt (I / Tab): the original's item menus as tabs: Weapons, Potions, Ale, Rings, Other.
## Each entry shows the original description in the chosen language; Enter (or a click) uses, wields or wears it.
## Arrows / WASD / D-pad move, Esc / I / B closes.

signal use_requested(item: String)

const RING_NAMES := ["Family Ring", "Sarbok's Ring"]

var title_font: Font
var text_font: Font
var tab := 0
var row := 0
var _game  # Game
var _tabs: Array = []  # [title, [[item, count_text, mark]]]
var _gold := Color(0.95, 0.8, 0.45)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(game) -> void:
	_game = game
	visible = true
	refresh()


func close() -> void:
	visible = false


func refresh() -> void:
	if _game == null:
		return
	var weapons: Array = []
	for w in _game.weapons_owned():
		weapons.append([w, "", UiText.msg("in_hand") if w == _game.weapon else ""])
	var potions: Array = []
	if _game.potions > 0:
		potions.append(["Health Potion", "x%d" % _game.potions, ""])
	if _game.large_potions > 0:
		potions.append(["Lg. Health Potion", "x%d" % _game.large_potions, ""])
	var ale: Array = []
	var rings: Array = []
	var other: Array = []
	var names: Array = _game.inventory.keys()
	names.sort()
	for n in names:
		var count: int = int(_game.inventory[n])
		var c := "x%d" % count if count > 1 else ""
		if GameRules.WEAPONS.has(n) or n == "Sword":
			continue
		if Effects.is_effect_item(n):
			var e: Dictionary = Effects.ITEMS[n]
			(ale if bool(e["drunk"]) else potions).append([n, c, ""])
		elif str(n).begins_with("Ring of") or n in RING_NAMES:
			rings.append([n, c, UiText.msg("worn") if n == _game.ring else ""])
		else:
			other.append([n, c, ""])
	_tabs = [[UiText.menu(102), weapons], [UiText.menu(104), potions], [UiText.msg("tab_ale"), ale],
			[UiText.menu(106), rings], [UiText.menu(108), other]]
	tab = clampi(tab, 0, _tabs.size() - 1)
	row = clampi(row, 0, max(0, _entries().size() - 1))
	queue_redraw()


func _entries() -> Array:
	return _tabs[tab][1] if tab < _tabs.size() else []


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var handled := true
	if event.is_action_pressed("inventory") or event.is_action_pressed("pause") or event.is_action_pressed("quit") \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		close()
	elif _pressed(event, [KEY_RIGHT, KEY_D, KEY_E], JOY_BUTTON_DPAD_RIGHT):
		tab = (tab + 1) % _tabs.size()
		row = 0
	elif _pressed(event, [KEY_LEFT, KEY_A, KEY_Q], JOY_BUTTON_DPAD_LEFT):
		tab = (tab + _tabs.size() - 1) % _tabs.size()
		row = 0
	elif _pressed(event, [KEY_DOWN, KEY_S], JOY_BUTTON_DPAD_DOWN):
		row = min(row + 1, max(0, _entries().size() - 1))
	elif _pressed(event, [KEY_UP, KEY_W], JOY_BUTTON_DPAD_UP):
		row = max(row - 1, 0)
	elif _pressed(event, [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F], JOY_BUTTON_A):
		_use()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			row = min(row + 1, max(0, _entries().size() - 1))
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			row = max(row - 1, 0)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_click(event.position)
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		pass  # swallow everything else while open
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()
		queue_redraw()


func _pressed(event: InputEvent, keys: Array, pad: int) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		return event.keycode in keys
	if event is InputEventJoypadButton and event.pressed:
		return event.button_index == pad
	return false


func _use() -> void:
	var entries := _entries()
	if row < entries.size():
		use_requested.emit(str(entries[row][0]))
		refresh()


func _click(pos: Vector2) -> void:
	var p := _panel()
	for i in _tabs.size():
		if _tab_rect(i).has_point(pos):
			tab = i
			row = 0
			return
	var y0 := p.position.y + 96
	for i in _entries().size():
		if Rect2(p.position.x + 20, y0 + i * 34 - 24, 360, 32).has_point(pos):
			if row == i:
				_use()
			row = i
			return


func _panel() -> Rect2:
	var s := Vector2(820, 520)
	return Rect2((get_viewport_rect().size - s) / 2.0, s)


func _tab_rect(i: int) -> Rect2:
	var p := _panel()
	var w: float = p.size.x / maxi(1, _tabs.size())
	return Rect2(p.position + Vector2(i * w, 0), Vector2(w, 46))


func _draw() -> void:
	if not visible:
		return
	var tf: Font = title_font if title_font else ThemeDB.fallback_font
	var f: Font = text_font if text_font else ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0, 0, 0, 0.45))
	var p := _panel()
	draw_rect(p, Color(0.08, 0.06, 0.05, 0.95))
	draw_rect(p, _gold, false, 2.0)
	for i in _tabs.size():
		var r := _tab_rect(i)
		if i == tab:
			draw_rect(r, Color(_gold, 0.18))
		draw_string(tf, r.position + Vector2(0, 31), str(_tabs[i][0]), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 19,
				_gold if i == tab else Color(0.75, 0.7, 0.6))
	draw_line(p.position + Vector2(0, 46), p.position + Vector2(p.size.x, 46), Color(_gold, 0.5), 1.0)
	var entries := _entries()
	var y0 := p.position.y + 96
	if entries.is_empty():
		draw_string(f, Vector2(p.position.x + 24, y0), UiText.msg("belt_empty"), HORIZONTAL_ALIGNMENT_LEFT, -1, 19,
				Color(0.7, 0.65, 0.6))
	for i in entries.size():
		var e: Array = entries[i]
		var y := y0 + i * 34
		if i == row:
			draw_rect(Rect2(p.position.x + 14, y - 25, 372, 33), Color(_gold, 0.15))
		var label := "%s %s" % [UiText.item(str(e[0])), str(e[1])]
		draw_string(f, Vector2(p.position.x + 24, y), label.strip_edges(), HORIZONTAL_ALIGNMENT_LEFT, 300, 19,
				Color(1, 0.95, 0.85) if i == row else Color(0.85, 0.8, 0.72))
		if str(e[2]) != "":
			draw_string(f, Vector2(p.position.x + 300, y), str(e[2]), HORIZONTAL_ALIGNMENT_RIGHT, 80, 15, _gold)
	# Description of the selected item (the original text, in the chosen language).
	var box := Rect2(p.position + Vector2(410, 62), Vector2(p.size.x - 430, 300))
	draw_rect(box, Color(1, 1, 1, 0.04))
	if row < entries.size():
		var name := str(entries[row][0])
		draw_string(tf, box.position + Vector2(12, 30), UiText.item(name), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 24,
				20, _gold)
		draw_multiline_string(f, box.position + Vector2(12, 62), UiText.item_desc(name), HORIZONTAL_ALIGNMENT_LEFT,
				box.size.x - 24, 17, -1, Color(0.88, 0.84, 0.76))
	# Active effects (potions, ale) with the turns they have left.
	var ey := p.position.y + 384
	draw_string(tf, Vector2(p.position.x + 420, ey), UiText.msg("effects"), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, _gold)
	var k := 0
	for eff in _game.effects.listing():
		draw_string(f, Vector2(p.position.x + 420, ey + 26 + k * 22), "%s · %s" % [UiText.item(str(eff["name"])),
				UiText.msg("turns_left", [int(eff["turns"])])], HORIZONTAL_ALIGNMENT_LEFT, 380, 16, Color(0.85, 0.9, 1.0))
		k += 1
	draw_string(f, Vector2(p.position.x, p.end.y - 14), UiText.msg("belt_hint"), HORIZONTAL_ALIGNMENT_CENTER, p.size.x,
			15, Color(0.8, 0.75, 0.65))
