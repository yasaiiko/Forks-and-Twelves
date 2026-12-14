class_name ToolBelt
extends Control
## The tool belt (I / Tab), laid out like the DS bottom screen: the belt with its pockets (Weapons, Potions, Ale,
## Rings, Other) at the bottom, the gold D-pad with the USE medallion in the middle, the pocket's items on the left
## and the original description on the right. Art from the game (tools/ui_assets.py); the leather is drawn here.
## Left/right: pocket · up/down: item · Enter / USE: use, wield or wear · I / Esc / B: close. Mouse works on all.

signal use_requested(item: String)

const RING_NAMES := ["Family Ring", "Sarbok's Ring"]
const POCKET_ICONS := ["icon_sword", "icon_potion", "icon_potion", "icon_ring", "icon_scroll"]
## Potion colours, so each drink reads at a glance (the DS uses one bottle icon).
const TINTS := {"Potion of Strength": Color(1.0, 0.45, 0.4), "Potion of Accuracy": Color(1.0, 0.95, 0.45),
	"Potion of Defense": Color(0.75, 0.8, 0.9), "Potion of Haste": Color(0.5, 1.0, 0.55),
	"Potion of Remedy": Color(1.0, 1.0, 1.0), "Troll's Blood Potion": Color(0.75, 0.2, 0.2),
	"Champion's Brew": Color(1.0, 0.8, 0.3), "Potion of Avoidance": Color(0.45, 0.95, 1.0),
	"Potion of Invisibility": Color(0.85, 0.85, 1.0, 0.7), "Parasitic Brew": Color(0.75, 0.45, 1.0),
	"Elven Ale": Color(1.0, 0.85, 0.45), "Dwarven Ale": Color(0.8, 0.55, 0.25), "Sarbok's Brew": Color(0.55, 0.35, 0.2),
	"Lg. Health Potion": Color(1, 1, 1)}

var title_font: Font
var text_font: Font
var tab := 0
var row := 0
var _game  # Game
var _tabs: Array = []  # [title, [[item, count_text, mark]]]
var _gold := Color(0.95, 0.8, 0.45)
var _tex := {}
var _lit := ""  # D-pad arrow lit after a press
var _lit_t := 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func _t(name: String) -> Texture2D:
	if _tex.has(name):
		return _tex[name]
	var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path()
	var tex: Texture2D = null
	for file in [name + "_hd.png", name + ".png"]:
		var path: String = dir.path_join(file)
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
			break
	_tex[name] = tex
	return tex


func open(game) -> void:
	_game = game
	visible = true
	_ui("ui_select")
	refresh()


func close() -> void:
	if visible:
		_ui("ui_back")
	visible = false


## Original DS menu sounds (records 216-219), through the game's audio node.
func _ui(role: String) -> void:
	var a = _game.audio if _game and "audio" in _game else null
	if a:
		a.play(role)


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
			var mark := ""
			if n == _game.armor:
				mark = "%d/%d" % [_game.armor_durability, _game.armor_max()]
			other.append([n, c, mark])
	_tabs = [[UiText.menu(102), weapons], [UiText.menu(104), potions], [UiText.msg("tab_ale"), ale],
			[UiText.menu(106), rings], [UiText.menu(108), other]]
	tab = clampi(tab, 0, _tabs.size() - 1)
	row = clampi(row, 0, max(0, _entries().size() - 1))
	queue_redraw()


func _entries() -> Array:
	return _tabs[tab][1] if tab < _tabs.size() else []


func _press(arrow: String) -> void:
	_lit = arrow
	_lit_t = 0.18
	_ui("ui_select" if arrow == "use" else "ui_move")
	match arrow:
		"left":
			tab = (tab + _tabs.size() - 1) % _tabs.size()
			row = 0
		"right":
			tab = (tab + 1) % _tabs.size()
			row = 0
		"up":
			row = max(row - 1, 0)
		"down":
			row = min(row + 1, max(0, _entries().size() - 1))
		"use":
			_use()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var handled := true
	if event.is_action_pressed("inventory") or event.is_action_pressed("pause") or event.is_action_pressed("quit") \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		close()
	elif _pressed(event, [KEY_RIGHT, KEY_D, KEY_E], JOY_BUTTON_DPAD_RIGHT):
		_press("right")
	elif _pressed(event, [KEY_LEFT, KEY_A, KEY_Q], JOY_BUTTON_DPAD_LEFT):
		_press("left")
	elif _pressed(event, [KEY_DOWN, KEY_S], JOY_BUTTON_DPAD_DOWN):
		_press("down")
	elif _pressed(event, [KEY_UP, KEY_W], JOY_BUTTON_DPAD_UP):
		_press("up")
	elif _pressed(event, [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F], JOY_BUTTON_A):
		_press("use")
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_press("down")
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_press("up")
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


func _process(delta: float) -> void:
	if _lit_t > 0.0:
		_lit_t -= delta
		if _lit_t <= 0.0:
			_lit = ""
			queue_redraw()


# --- layout (u = 1 at 720p) -----------------------------------------------------------------------------------
func _u() -> float:
	return get_viewport_rect().size.y / 720.0


func _panel() -> Rect2:
	var u := _u()
	var s := Vector2(980, 640) * u
	return Rect2((get_viewport_rect().size - s) / 2.0, s)


func _pocket_rect(i: int) -> Rect2:
	var p := _panel()
	var u := _u()
	var w := 150.0 * u
	var gap := 22.0 * u
	var x0 := p.get_center().x - (w * 5 + gap * 4) / 2.0
	return Rect2(Vector2(x0 + i * (w + gap), p.end.y - 168 * u), Vector2(w, 118 * u))


func _dpad_rects() -> Dictionary:
	var p := _panel()
	var u := _u()
	var c := Vector2(p.get_center().x, p.position.y + 215 * u)
	var use := Rect2(c - Vector2(58, 55) * u, Vector2(116, 110) * u)
	return {"use": use, "up": Rect2(c + Vector2(-43, -128) * u, Vector2(86, 58) * u),
		"down": Rect2(c + Vector2(-43, 70) * u, Vector2(86, 58) * u),
		"left": Rect2(c + Vector2(-128, -43) * u, Vector2(58, 86) * u),
		"right": Rect2(c + Vector2(70, -43) * u, Vector2(58, 86) * u)}


func _row_rect(i: int) -> Rect2:
	var p := _panel()
	var u := _u()
	return Rect2(p.position + Vector2(24, 64 + i * 44) * u, Vector2(300, 40) * u)


func _click(pos: Vector2) -> void:
	for i in _tabs.size():
		if _pocket_rect(i).has_point(pos):
			tab = i
			row = 0
			return
	var d := _dpad_rects()
	for k in d:
		if d[k].has_point(pos):
			_press(k)
			return
	for i in _entries().size():
		if _row_rect(i).has_point(pos):
			if row == i:
				_use()
			row = i
			return


func _icon_for(item: String) -> Array:  # [texture name, tint]
	var key := "icon_" + item.to_lower().replace(" ", "_")
	if GameRules.WEAPONS.has(item) or item == "Sword":
		return [key if _t(key) else "icon_sword", Color.WHITE]
	if item == "Health Potion":
		return ["icon_potion", Color.WHITE]
	if item == "Lg. Health Potion":
		return ["icon_large_potion", Color.WHITE]
	if Effects.is_effect_item(item):
		return ["icon_potion", TINTS.get(item, Color.WHITE)]
	if item.begins_with("Ring of") or item in RING_NAMES:
		return ["icon_ring", Color.WHITE]
	return ["icon_scroll", Color.WHITE]


func _draw_icon(name: String, box: Rect2, tint := Color.WHITE) -> void:
	var tex := _t(name)
	if tex == null:
		return
	var s := minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
	var size := Vector2(tex.get_width(), tex.get_height()) * s
	draw_texture_rect(tex, Rect2(box.get_center() - size / 2.0, size), false, tint)


func _leather(r: Rect2, u: float) -> void:
	# Dark tanned leather: vertical gradient bands, a lighter belt strap and stitched edges.
	var bands := 24
	for i in bands:
		var t := float(i) / bands
		var c := Color(0.23, 0.14, 0.08).lerp(Color(0.13, 0.08, 0.05), t)
		c = c.lightened(0.04 * sin(t * 37.0))
		draw_rect(Rect2(r.position + Vector2(0, r.size.y * t), Vector2(r.size.x, r.size.y / bands + 1)), c)
	draw_rect(r, Color(0.55, 0.4, 0.2), false, 3.0 * u)
	var inset := r.grow(-10 * u)
	_stitches(inset, u)


func _stitches(r: Rect2, u: float) -> void:
	var col := Color(0.82, 0.68, 0.42, 0.75)
	var step := 16.0 * u
	var x := r.position.x
	while x < r.end.x:
		draw_line(Vector2(x, r.position.y), Vector2(x + 8 * u, r.position.y), col, 2.0 * u)
		draw_line(Vector2(x, r.end.y), Vector2(x + 8 * u, r.end.y), col, 2.0 * u)
		x += step
	var y := r.position.y
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.position.x, y + 8 * u), col, 2.0 * u)
		draw_line(Vector2(r.end.x, y), Vector2(r.end.x, y + 8 * u), col, 2.0 * u)
		y += step


func _draw() -> void:
	if not visible or _game == null:
		return
	var u := _u()
	var tf: Font = title_font if title_font else ThemeDB.fallback_font
	var f: Font = text_font if text_font else ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0, 0, 0, 0.5))
	var p := _panel()
	_leather(p, u)
	# The belt strap along the bottom with its pockets.
	var strap := Rect2(Vector2(p.position.x + 14 * u, p.end.y - 150 * u), Vector2(p.size.x - 28 * u, 84 * u))
	draw_rect(strap, Color(0.36, 0.22, 0.12))
	draw_rect(strap, Color(0.12, 0.07, 0.04), false, 2.0 * u)
	_stitches(strap.grow(-6 * u), u)
	for i in _tabs.size():
		var r := _pocket_rect(i)
		var sel := i == tab
		var pocket := Rect2(r.position + Vector2(0, 18 * u), Vector2(r.size.x, r.size.y - 18 * u))
		draw_rect(pocket, Color(0.3, 0.18, 0.1) if not sel else Color(0.45, 0.3, 0.14))
		draw_rect(pocket, _gold if sel else Color(0.1, 0.06, 0.03), false, (3.0 if sel else 2.0) * u)
		var icon: String = POCKET_ICONS[i]
		if i == 0:
			icon = _icon_for(_game.weapon)[0]
		var tint := TINTS["Elven Ale"] if i == 2 else Color.WHITE
		_draw_icon(icon, Rect2(r.position + Vector2(20, -14) * u, Vector2(r.size.x - 40 * u, 92 * u)), tint)
		draw_string_outline(tf, Vector2(r.position.x, r.end.y + 26 * u), str(_tabs[i][0]), HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x, int(18 * u), 5, Color(0, 0, 0, 0.9))
		draw_string(tf, Vector2(r.position.x, r.end.y + 26 * u), str(_tabs[i][0]), HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x, int(18 * u), _gold if sel else Color(0.85, 0.78, 0.65))
	# D-pad and USE medallion.
	var d := _dpad_rects()
	for k in ["up", "down", "left", "right"]:
		_draw_icon("dpad_%s%s" % [k, "_lit" if _lit == k else ""], d[k])
	var lang := UiText.language.to_lower()
	_draw_icon("use_" + lang if _t("use_" + lang) else "use_english", d["use"],
			Color(1.3, 1.3, 1.3) if _lit == "use" else Color.WHITE)
	# Items in the pocket.
	var entries := _entries()
	if entries.is_empty():
		draw_string(f, _row_rect(0).position + Vector2(10, 28) * u, UiText.msg("belt_empty"), HORIZONTAL_ALIGNMENT_LEFT,
				-1, int(19 * u), Color(0.8, 0.72, 0.6))
	for i in min(entries.size(), 7):
		var e: Array = entries[i]
		var r := _row_rect(i)
		if i == row:
			draw_rect(r, Color(_gold, 0.2))
			draw_rect(r, Color(_gold, 0.7), false, 1.5 * u)
		var ic: Array = _icon_for(str(e[0]))
		_draw_icon(ic[0], Rect2(r.position + Vector2(4, 2) * u, Vector2(36, 36) * u), ic[1])
		var label := ("%s %s" % [UiText.item(str(e[0])), str(e[1])]).strip_edges()
		draw_string(f, r.position + Vector2(48, 28) * u, label, HORIZONTAL_ALIGNMENT_LEFT, 200 * u, int(19 * u),
				Color(1, 0.95, 0.85) if i == row else Color(0.88, 0.8, 0.7))
		if str(e[2]) != "":
			draw_string(f, r.position + Vector2(200, 28) * u, str(e[2]), HORIZONTAL_ALIGNMENT_RIGHT, 92 * u, int(15 * u),
					_gold)
	# Description of the selected item and the active effects.
	var box := Rect2(p.position + Vector2(p.size.x - 344 * u, 64 * u), Vector2(320, 300) * u)
	draw_rect(box, Color(0.08, 0.05, 0.03, 0.55))
	draw_rect(box, Color(_gold, 0.4), false, 1.0)
	if row < entries.size():
		var name := str(entries[row][0])
		draw_string(tf, box.position + Vector2(12, 30) * u, UiText.item(name), HORIZONTAL_ALIGNMENT_LEFT,
				box.size.x - 24 * u, int(20 * u), _gold)
		var desc := UiText.item_desc(name)
		if name == "Quest Log":
			# The log itself: the latest notes first.
			var notes: Array = _game.quest_log.duplicate()
			notes.reverse()
			desc = "\n\n".join(notes.slice(0, 4)) if not notes.is_empty() else UiText.msg("belt_empty")
		draw_multiline_string(f, box.position + Vector2(12, 60) * u, desc, HORIZONTAL_ALIGNMENT_LEFT,
				box.size.x - 24 * u, int(17 * u), 14 if name == "Quest Log" else -1, Color(0.92, 0.87, 0.78))
	var ey := box.end.y + 30 * u
	var listing: Array = _game.effects.listing()
	if not listing.is_empty():
		draw_string(tf, Vector2(box.position.x, ey), UiText.msg("effects"), HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * u), _gold)
		for k in min(listing.size(), 4):
			var eff: Dictionary = listing[k]
			draw_string(f, Vector2(box.position.x, ey + (24 + k * 21) * u), "%s · %s" % [UiText.effect(str(eff["name"])),
					UiText.msg("turns_left", [int(eff["turns"])])], HORIZONTAL_ALIGNMENT_LEFT, box.size.x, int(16 * u),
					Color(0.85, 0.9, 1.0))
	draw_string(f, Vector2(p.position.x, p.position.y + 34 * u), UiText.msg("belt_hint"), HORIZONTAL_ALIGNMENT_CENTER,
			p.size.x, int(15 * u), Color(0.85, 0.78, 0.65))
