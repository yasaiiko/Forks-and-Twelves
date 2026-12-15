class_name ToolBelt
extends Control
## The tool belt (I / Tab) as an adventurer's ledger on a wooden board: the pockets (Weapons, Potions, Ale, Rings,
## Other) are wooden plaques on the left, the pocket's contents are written on a parchment page in the middle and
## the chosen item's sheet on the right, with a Use button. Art: tools/ui_frame.py (wood, parchment) and the
## game's own item icons (tools/ui_assets.py).
## Mouse: click a pocket or an item, double-click or "Use" to use, wheel to scroll, hover highlights.
## Keyboard: Left/Right or Q/E pocket, 1-6 pocket, Up/Down item, Enter use, I / Esc close. Gamepad: D-pad, A, B.

signal use_requested(item: String)

const RING_NAMES := ["Family Ring", "Sarbok's Ring"]
const POCKET_ICONS := ["icon_sword", "icon_item_health_potion", "icon_item_dwarven_ale", "icon_ring", "shield", "icon_scroll"]
## Potion colours, so each drink reads at a glance (the DS uses one bottle icon).
const TINTS := {"Potion of Strength": Color(1.0, 0.45, 0.4), "Potion of Accuracy": Color(1.0, 0.95, 0.45),
	"Potion of Defense": Color(0.75, 0.8, 0.9), "Potion of Haste": Color(0.5, 1.0, 0.55),
	"Potion of Remedy": Color(1.0, 1.0, 1.0), "Troll's Blood Potion": Color(0.75, 0.2, 0.2),
	"Champion's Brew": Color(1.0, 0.8, 0.3), "Potion of Avoidance": Color(0.45, 0.95, 1.0),
	"Potion of Invisibility": Color(0.85, 0.85, 1.0, 0.7), "Parasitic Brew": Color(0.75, 0.45, 1.0),
	"Elven Ale": Color(1.0, 0.85, 0.45), "Dwarven Ale": Color(0.8, 0.55, 0.25), "Sarbok's Brew": Color(0.55, 0.35, 0.2),
	"Lg. Health Potion": Color(1, 1, 1)}
const INK := Color(0.17, 0.1, 0.05)
const RUBRIC := Color(0.5, 0.1, 0.05)
const GOLD := Color(0.98, 0.82, 0.45)
const PALE := Color(0.93, 0.87, 0.74)
const ROWS := 8  # items visible on the page at once

var title_font: Font
var text_font: Font
var tab := 0
var row := 0
var _scroll := 0
var _hover_tab := -1
var _hover_row := -1
var _hover_use := false
var _game  # Game
const SCROLLS := 5  # the last pocket: every note found, newest first
var _notes: Array = []  # [note, place, the words it came from]
var _tabs: Array = []  # [title, [[item, count_text, mark]]]
var _tex := {}
var _styles := {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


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


## 9-slice frames from tools/ui_frame.py; `tile` repeats the middle instead of stretching it.
func _style(file: String, margin: Vector4, content: float, tile: bool) -> StyleBox:
	if _styles.has(file):
		return _styles[file]
	var tex := _t(file)
	var sb: StyleBox
	if tex == null:
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.1, 0.07, 0.05, 0.95)
		sb = f
	else:
		var t := StyleBoxTexture.new()
		t.texture = tex
		t.texture_margin_left = margin.x
		t.texture_margin_top = margin.y
		t.texture_margin_right = margin.z
		t.texture_margin_bottom = margin.w
		if tile:
			t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
			t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		sb = t
	sb.set_content_margin_all(content)
	_styles[file] = sb
	return sb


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
		if GameRules.WEAPONS.has(n) or n == "Sword" or n == "Quest Log":  # the log is the last pocket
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
	_notes.clear()
	var scrolls: Array = []
	for e in _game.quest_log:
		var note: Array = e if e is Array else [str(e), "", ""]  # saves from before notes kept their place
		_notes.push_front(note)
		scrolls.push_front([str(note[0]), "", ""])
	_tabs.append([UiText.msg("tab_scrolls"), scrolls])
	tab = clampi(tab, 0, _tabs.size() - 1)
	row = clampi(row, 0, max(0, _entries().size() - 1))
	_scroll = clampi(_scroll, 0, max(0, _entries().size() - ROWS))
	queue_redraw()


func _entries() -> Array:
	return _tabs[tab][1] if tab < _tabs.size() else []


func _set_tab(i: int) -> void:
	if i == tab or i < 0 or i >= _tabs.size():
		return
	tab = i
	row = 0
	_scroll = 0
	_ui("ui_move")
	queue_redraw()


func _set_row(i: int) -> void:
	var n := _entries().size()
	if n == 0:
		return
	i = clampi(i, 0, n - 1)
	if i != row:
		row = i
		_ui("ui_move")
	if row < _scroll:
		_scroll = row
	elif row >= _scroll + ROWS:
		_scroll = row - ROWS + 1
	queue_redraw()


## J: straight to the notes.
func show_scrolls() -> void:
	tab = SCROLLS
	row = 0
	_scroll = 0
	queue_redraw()


func _use() -> void:
	if tab == SCROLLS:
		return
	var entries := _entries()
	if row < entries.size():
		_ui("ui_select")
		use_requested.emit(str(entries[row][0]))
		refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var handled := true
	if event.is_action_pressed("inventory") or event.is_action_pressed("pause") or event.is_action_pressed("quit") \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		close()
	elif _pressed(event, [KEY_RIGHT, KEY_D, KEY_E], JOY_BUTTON_DPAD_RIGHT):
		_set_tab((tab + 1) % _tabs.size())
	elif _pressed(event, [KEY_LEFT, KEY_A, KEY_Q], JOY_BUTTON_DPAD_LEFT):
		_set_tab((tab + _tabs.size() - 1) % _tabs.size())
	elif _pressed(event, [KEY_DOWN, KEY_S], JOY_BUTTON_DPAD_DOWN):
		_set_row(row + 1)
	elif _pressed(event, [KEY_UP, KEY_W], JOY_BUTTON_DPAD_UP):
		_set_row(row - 1)
	elif _pressed(event, [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F], JOY_BUTTON_A):
		_use()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_1 and event.keycode <= KEY_6:
		_set_tab(event.keycode - KEY_1)
	elif event is InputEventMouseMotion:
		_hover(event.position)
		handled = false
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_row(row + 1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_row(row - 1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_click(event.position, event.double_click)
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


func _hover(pos: Vector2) -> void:
	var t := -1
	for i in _tabs.size():
		if _tab_rect(i).has_point(pos):
			t = i
	var r := -1
	for k in min(ROWS, _entries().size() - _scroll):
		if _row_rect(k).has_point(pos):
			r = _scroll + k
	var u := _use_rect().has_point(pos)
	if t != _hover_tab or r != _hover_row or u != _hover_use:
		_hover_tab = t
		_hover_row = r
		_hover_use = u
		queue_redraw()


func _click(pos: Vector2, double: bool) -> void:
	for i in _tabs.size():
		if _tab_rect(i).has_point(pos):
			_set_tab(i)
			return
	for k in min(ROWS, _entries().size() - _scroll):
		if _row_rect(k).has_point(pos):
			_set_row(_scroll + k)
			if double:
				_use()
			return
	if _use_rect().has_point(pos):
		_use()
	elif not _board().has_point(pos):
		close()


# --- layout (u = 1 at 720p) -----------------------------------------------------------------------------------
func _u() -> float:
	return get_viewport_rect().size.y / 720.0


func _board() -> Rect2:
	var u := _u()
	var s := Vector2(1040, 600) * u
	return Rect2((get_viewport_rect().size - s) / 2.0, s)


func _tab_rect(i: int) -> Rect2:
	var b := _board()
	var u := _u()
	return Rect2(b.position + Vector2(44, 92 + i * 68) * u, Vector2(210, 60) * u)


func _list_page() -> Rect2:
	var b := _board()
	var u := _u()
	return Rect2(b.position + Vector2(270, 84) * u, Vector2(380, 440) * u)


func _row_rect(k: int) -> Rect2:
	var p := _list_page()
	var u := _u()
	return Rect2(p.position + Vector2(36, 58 + k * 46) * u, Vector2(p.size.x - 72 * u, 42 * u))


func _sheet_page() -> Rect2:
	var b := _board()
	var u := _u()
	return Rect2(b.position + Vector2(662, 84) * u, Vector2(336, 440) * u)


func _use_rect() -> Rect2:
	var p := _sheet_page()
	var u := _u()
	return Rect2(Vector2(p.get_center().x - 80 * u, p.end.y - 100 * u), Vector2(160, 70) * u)


## Drawn HD icon of an item (tools/item_icons.py: potions, ales, armor kit), or "" when there is none.
static func item_icon(item: String) -> String:
	var s := ""
	for ch in item.to_lower():
		s += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	var name := "icon_item_" + s.strip_edges().trim_prefix("_").trim_suffix("_")
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path().path_join(name + ".png")
	return name if FileAccess.file_exists(path) else ""


func _icon_for(item: String) -> Array:  # [texture name, tint]
	var own := item_icon(item)
	if own != "":
		return [own, Color.WHITE]
	item = HeroKit.look(item)  # the starters borrow their icon
	if item == "Wand":
		return ["icon_wand", Color.WHITE]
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


func _draw() -> void:
	if not visible or _game == null:
		return
	var u := _u()
	var view := get_viewport_rect().size
	var tf: Font = title_font if title_font else ThemeDB.fallback_font
	var f: Font = text_font if text_font else tf
	draw_rect(Rect2(Vector2.ZERO, view), Color(0, 0, 0, 0.62))
	var b := _board()
	draw_style_box(_style("wood_frame", Vector4(44, 44, 44, 44), 0, true), b)
	# Title on a plank across the top.
	var title_r := Rect2(Vector2(b.get_center().x - 150 * u, b.position.y + 14 * u), Vector2(300, 66) * u)
	if _t("ui_title_plank"):
		draw_texture_rect(_t("ui_title_plank"), title_r, false)
	else:
		draw_style_box(_style("wood_bar", Vector4(28, 16, 28, 16), 0, true), title_r)
	_ink_text(tf, title_r, UiText.menu(14).strip_edges(), int(26 * u), GOLD, true)
	# Pockets: wooden plaques with the pocket's icon.
	for i in _tabs.size():
		var r := _tab_rect(i)
		var on := i == tab
		var plaque := _t("ui_tab_on" if on else "ui_tab")
		if plaque:
			draw_texture_rect(plaque, r, false, Color(1.15, 1.1, 1.0) if i == _hover_tab and not on else Color.WHITE)
		else:
			draw_style_box(_style("wood_bar", Vector4(28, 16, 28, 16), 0, true), r)
			if on:
				draw_rect(r.grow(-6 * u), Color(GOLD, 0.16))
				draw_rect(r.grow(-3 * u), GOLD, false, 2.0 * u)
		_draw_icon(POCKET_ICONS[i], Rect2(r.position + Vector2(34, 8) * u, Vector2(44, 44) * u),
				Color.WHITE)
		draw_string(tf, r.position + Vector2(90, 38) * u, "%d  %s" % [i + 1, str(_tabs[i][0]).strip_edges()],
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 94 * u, int(17 * u), GOLD if on else PALE)
	# The hero's own figures, under the pockets: levels, brews and rings added up.
	var at := _tab_rect(_tabs.size() - 1)
	var figures: Array = _game.figures()
	draw_string(f, Vector2(at.position.x, at.end.y + 22 * u), UiText.msg("hero_power", figures.slice(0, 2)),
			HORIZONTAL_ALIGNMENT_CENTER, at.size.x, int(15 * u), PALE)
	draw_string(f, Vector2(at.position.x, at.end.y + 42 * u), UiText.msg("hero_accuracy", [figures[2]]),
			HORIZONTAL_ALIGNMENT_CENTER, at.size.x, int(15 * u), PALE)
	# The pocket's contents, written on parchment.
	var lp := _list_page()
	draw_style_box(_style("parchment", Vector4(48, 48, 48, 48), 0, true), lp)
	var entries := _entries()
	_ink_text(tf, Rect2(lp.position + Vector2(0, 22) * u, Vector2(lp.size.x, 34 * u)), str(_tabs[tab][0]).strip_edges(),
			int(22 * u), RUBRIC, true)
	if entries.is_empty():
		draw_string(f, _row_rect(0).position + Vector2(8, 28) * u, UiText.msg("belt_empty"), HORIZONTAL_ALIGNMENT_LEFT,
				-1, int(19 * u), Color(INK, 0.7))
	for k in min(ROWS, entries.size() - _scroll):
		var i: int = _scroll + k
		var e: Array = entries[i]
		var r := _row_rect(k)
		if i == row:
			draw_rect(r, Color(0.45, 0.25, 0.1, 0.22))
			draw_rect(Rect2(r.position, Vector2(4 * u, r.size.y)), RUBRIC)
		elif i == _hover_row:
			draw_rect(r, Color(0.45, 0.25, 0.1, 0.1))
		if tab == SCROLLS:
			_note_row(f, r, i)
			continue
		var ic: Array = _icon_for(str(e[0]))
		_draw_icon(ic[0], Rect2(r.position + Vector2(10, 3) * u, Vector2(36, 36) * u), ic[1])
		var label := ("%s %s" % [UiText.item(str(e[0])), str(e[1])]).strip_edges()
		draw_string(f, r.position + Vector2(56, 28) * u, label, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 150 * u,
				int(19 * u), INK)
		if str(e[2]) != "":
			draw_string(f, r.position + Vector2(r.size.x - 96 * u, 28 * u), str(e[2]), HORIZONTAL_ALIGNMENT_RIGHT,
					90 * u, int(16 * u), RUBRIC)
	if entries.size() > ROWS:
		var more := "▲" if _scroll > 0 else ""
		more += "  ▼" if _scroll + ROWS < entries.size() else ""
		draw_string(f, Vector2(lp.position.x, lp.end.y - 22 * u), more.strip_edges(), HORIZONTAL_ALIGNMENT_CENTER,
				lp.size.x, int(16 * u), RUBRIC)
	# The chosen item's sheet: icon, name, description, effects, Use.
	var sp := _sheet_page()
	draw_style_box(_style("parchment", Vector4(48, 48, 48, 48), 0, true), sp)
	if tab == SCROLLS:
		if row < _notes.size():
			_note_sheet(tf, f, sp)
	elif row < entries.size():
		var name := str(entries[row][0])
		var ic: Array = _icon_for(name)
		var disc := Vector2(sp.get_center().x, sp.position.y + 82 * u)
		draw_circle(disc, 44 * u, Color(0.25, 0.14, 0.07, 0.9))
		draw_arc(disc, 44 * u, 0, TAU, 48, Color(0.6, 0.45, 0.2), 2.5 * u)
		_draw_icon(ic[0], Rect2(disc - Vector2(34, 34) * u, Vector2(68, 68) * u), ic[1])
		_ink_text(tf, Rect2(Vector2(sp.position.x, disc.y + 50 * u), Vector2(sp.size.x, 32 * u)), UiText.item(name),
				int(22 * u), RUBRIC, true)
		var desc := UiText.item_desc(name)
		var lines := 7
		var top := disc.y + 108 * u
		if int(GameRules.WEAPONS.get(name, [0, 0])[1]) > 0:
			var w: Array = GameRules.WEAPONS[name]
			var sheet := UiText.msg("weapon_sheet", w.slice(0, 3))
			if _game.heavy_combat:
				sheet += UiText.msg("weapon_posture", [int(GameRules.posture_damage(name, false))])
			draw_string(f, Vector2(sp.position.x + 20 * u, top - 4 * u), sheet, HORIZONTAL_ALIGNMENT_CENTER,
					sp.size.x - 40 * u, int(15 * u), RUBRIC)
			top += 24 * u
			lines = 6
		draw_multiline_string(f, Vector2(sp.position.x + 36 * u, top), desc, HORIZONTAL_ALIGNMENT_LEFT,
				sp.size.x - 72 * u, int(17 * u), lines, INK)
		var ur := _use_rect()
		var plate := _t("button_wide_hi" if _hover_use else "button_wide")
		if plate:
			draw_texture_rect(plate, ur, false)
		else:
			draw_style_box(_style("wood_bar", Vector4(28, 16, 28, 16), 0, true), ur)
		_ink_text(tf, ur, UiText.msg("use_item"), int(20 * u), GOLD, true)
	var listing: Array = _game.effects.listing()
	if not listing.is_empty():
		var ey := lp.end.y + 30 * u
		var line := UiText.msg("effects") + ":  " + "  ·  ".join(listing.slice(0, 4).map(func(eff):
			return "%s (%s)" % [UiText.effect(str(eff["name"])), UiText.msg("turns_left", [int(eff["turns"])])]))
		draw_string(f, Vector2(b.position.x, ey), line, HORIZONTAL_ALIGNMENT_CENTER, b.size.x, int(16 * u),
				Color(0.85, 0.9, 1.0))
	draw_string(f, Vector2(b.position.x, b.end.y - 30 * u), UiText.msg("belt_hint"), HORIZONTAL_ALIGNMENT_CENTER,
			b.size.x, int(16 * u), PALE)


## A note in the list: how it begins and, for a rune door, its code in colour.
func _note_row(f: Font, r: Rect2, i: int) -> void:
	var u := _u()
	var text := str(_notes[i][0])
	var code := RuneText.code(text)
	var images: Array = RuneLock.rune_textures()
	var right := 4.0 * u
	if not code.is_empty() and images.size() == 4:
		right = (code.size() * 27 + 8) * u
		for k in code.size():
			draw_texture_rect(images[code[k]], Rect2(Vector2(r.end.x - right + (4 + k * 27) * u, r.position.y + 9 * u),
					Vector2(24, 24) * u), false)
	draw_multiline_string(f, r.position + Vector2(12, 17) * u, RuneText.plain(text), HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x - right - 16 * u, int(15 * u), 2, INK)


## The chosen note: where it was found, the note, and the scroll's own words.
func _note_sheet(tf: Font, f: Font, sp: Rect2) -> void:
	var u := _u()
	var note: Array = _notes[row]
	var left := sp.position + Vector2(36, 34) * u
	var width := sp.size.x - 72 * u
	var bottom := sp.size.y - 70 * u
	var y := 0.0
	if str(note[1]) != "":
		_ink_text(tf, Rect2(left, Vector2(width, 30 * u)), str(note[1]), int(21 * u), RUBRIC, true)
		y = 46 * u
	y += RuneText.draw(self, f, left + Vector2(0, y), str(note[0]), width, int(20 * u), INK, bottom - y)
	if str(note[2]) != "":
		y += 12 * u
		draw_line(left + Vector2(width * 0.2, y), left + Vector2(width * 0.8, y), Color(RUBRIC, 0.5), 1.5 * u)
		y += 12 * u
		RuneText.draw(self, f, left + Vector2(0, y), str(note[2]), width, int(16 * u), Color(INK, 0.85), bottom - y)


## Centred text with a soft dark under-stroke, so gold reads on wood and ink stays crisp on parchment.
func _ink_text(font: Font, r: Rect2, text: String, size: int, color: Color, centred: bool) -> void:
	var y := r.position.y + (r.size.y + size * 0.7) / 2.0
	var align := HORIZONTAL_ALIGNMENT_CENTER if centred else HORIZONTAL_ALIGNMENT_LEFT
	if color.v > 0.5:
		draw_string_outline(font, Vector2(r.position.x, y), text, align, r.size.x, size, 4, Color(0.08, 0.04, 0.02, 0.9))
	draw_string(font, Vector2(r.position.x, y), text, align, r.size.x, size, color)
