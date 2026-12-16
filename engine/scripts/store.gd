class_name GayaStore
extends Control
## Gaya's store (EV_OPENSTORE): barter as in the original menus ("Asking: N", "Offer: N", "# = Make Offer",
## "* = Clear/Cancel", "Your offer was accepted! / rejected."). Gaya's mood (0-255, EV_SETDRAGONMOOD) sets her
## asking price and how low she will go; a generous offer pleases her, a stingy one angers her.
## Drawn like the tool belt: a wooden board with Gaya's head in a medallion (it turns, pleased, or roars at a
## stingy offer), her mood and your purse on the left, the wares on a parchment page and the haggling sheet on
## the right. Mouse (click, wheel), keyboard (arrows, Shift x10, Enter, Esc) and gamepad (d-pad, A, B).
## Goods and prices are provisional: the original list is not located yet.

signal closed

## name -> [base price, amount given]
const GOODS := [["Crossbow Bolts", 30, 10], ["Gaya's Breath", 60, 5], ["Health Potion", 40, 1],
	["Lg. Health Potion", 75, 1], ["Armor Kit", 60, 1], ["Dwarven Ale", 25, 1], ["Potion of Strength", 50, 1],
	["Potion of Defense", 50, 1], ["Potion of Remedy", 45, 1], ["Potion of Avoidance", 70, 1]]
## Weapons and their ammunition, all on show from the start, dear on purpose: [item, price, amount, from this level on].
const ARMOURY := [["Sword", 60, 1, 0], ["Phoenix Eggs", 90, 3, 0], ["Crossbow", 180, 1, 0], ["Flaming Sword", 340, 1, 0],
	["Heavy Crossbow", 420, 1, 0], ["War Hammer", 500, 1, 0], ["Vorpal Sword", 750, 1, 0], ["War Bow", 800, 1, 0]]
const ROWS := 10  # rows on the parchment; longer lists scroll
const ICONS := {"Crossbow Bolts": "icon_crossbow", "Gaya's Breath": "spell_fire", "Health Potion": "icon_potion",
	"Lg. Health Potion": "icon_large_potion", "Armor Kit": "shield"}
const INK := Color(0.17, 0.1, 0.05)
const RUBRIC := Color(0.5, 0.1, 0.05)
const GOLD := Color(0.98, 0.82, 0.45)
const PALE := Color(0.93, 0.87, 0.74)
const FACE_FRONT := 0
const FACE_PLEASED := 1  # profile: she turns her head, satisfied
const FACE_ROAR := 2

var title_font: Font
var text_font: Font
var row := 0
var offer := 0
var _goods: Array = GOODS.duplicate()
var _game
var _note := ""
var _face := FACE_FRONT
var _face_time := 0.0
var _hover_row := -1
var _hover := ""  # "less", "more", "offer"
var _tex := {}
var _styles := {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func open(game) -> void:
	_game = game
	_goods = stock(_game.inventory, _progress())
	row = 0
	visible = true
	_note = UiText.msg("store_hint")
	_face = FACE_FRONT
	offer = min(asking(), _game.gold)
	queue_redraw()


## What she sells: a weapon once, and only until you have it.
static func stock(inventory: Dictionary, level: int) -> Array:
	var out: Array = GOODS.duplicate()
	for a in ARMOURY:
		if level >= int(a[3]) and (str(a[0]) == "Phoenix Eggs" or not inventory.has(a[0])):
			out.append(a.slice(0, 3))
	return out


func _progress() -> int:
	var session = get_tree().root.get_node_or_null("Session") if get_tree() else null
	return int(session.level_index) if session else 0


## Indices of the rows on the parchment, scrolled to keep the chosen one in view.
func _shown() -> Array:
	var first := clampi(row - ROWS + 1, 0, maxi(0, _goods.size() - ROWS))
	return range(first, mini(_goods.size(), first + ROWS))


func close() -> void:
	visible = false
	closed.emit()


func _process(delta: float) -> void:
	if visible and _face_time > 0.0:
		_face_time -= delta
		if _face_time <= 0.0:
			_face = FACE_FRONT
			queue_redraw()


## Gaya's asking price for an item: up to 50 % dearer when she is cross.
func asking(i: int = -1) -> int:
	var base: int = int(_goods[row if i < 0 else i][1])
	var mood: float = float(_game.dragon_mood) / 255.0 if _game else 0.5
	return int(round(base * (1.5 - 0.5 * mood)))


## The lowest offer she accepts: closer to her asking price when she is cross.
func lowest() -> int:
	var mood: float = float(_game.dragon_mood) / 255.0
	return int(round(asking() * (0.95 - 0.25 * mood)))


## Menu strings from the ROM carry line breaks, some written as a literal backslash-n.
static func _flat(text: String) -> String:
	return text.replace("\\n", " ").replace("\n", " ").strip_edges()


func _make_offer() -> void:
	if offer > _game.gold:
		_note = _flat(UiText.menu(133))
		return
	var ask := asking()
	if offer >= lowest():
		var item: Array = _goods[row]
		_game.gold -= offer
		_game.buy(str(item[0]), int(item[2]))
		_game.dragon_mood = clampi(_game.dragon_mood + int(40.0 * (offer - lowest()) / max(1, ask)) + 4, 0, 255)
		_goods = stock(_game.inventory, _progress())
		row = mini(row, _goods.size() - 1)
		_note = "%s %s" % [_flat(UiText.menu(134)), _flat(UiText.menu(135))]
		_set_face(FACE_PLEASED)
		_ui("buy")
	else:
		_game.dragon_mood = clampi(_game.dragon_mood - 25, 0, 255)
		_note = "%s %s" % [_flat(UiText.menu(134)), _flat(UiText.menu(136))]
		_set_face(FACE_ROAR)
		_ui("refuse")
	offer = min(asking(), _game.gold)


func _set_face(face: int) -> void:
	_face = face
	_face_time = 2.5


func _ui(role: String) -> void:
	var audio = get_tree().current_scene.get_node_or_null("Audio") if get_tree() and get_tree().current_scene else null
	if audio and audio.has_method("play"):
		audio.play({"buy": "gold", "refuse": "dialog_npc", "move": "ui_move"}.get(role, "ui_move"))


func _select(i: int) -> void:
	row = posmod(i, _goods.size())
	offer = min(asking(), _game.gold)
	_ui("move")


func _change_offer(by: int) -> void:
	offer = clampi(offer + by, 0, _game.gold)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	get_viewport().set_input_as_handled()
	if event is InputEventMouseMotion:
		_hover_mouse(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_change_offer(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				_change_offer(-1)
			MOUSE_BUTTON_LEFT:
				_click(event.position)
			MOUSE_BUTTON_RIGHT:
				close()
		queue_redraw()
		return
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_DPAD_UP:
				_select(row - 1)
			JOY_BUTTON_DPAD_DOWN:
				_select(row + 1)
			JOY_BUTTON_DPAD_LEFT:
				_change_offer(-1)
			JOY_BUTTON_DPAD_RIGHT:
				_change_offer(1)
			JOY_BUTTON_LEFT_SHOULDER:
				_change_offer(-10)
			JOY_BUTTON_RIGHT_SHOULDER:
				_change_offer(10)
			JOY_BUTTON_A:
				_make_offer()
			JOY_BUTTON_B, JOY_BUTTON_START:
				close()
		queue_redraw()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var step := 10 if event.shift_pressed else 1
	match event.keycode:
		KEY_ESCAPE, KEY_BACKSPACE, KEY_I, KEY_TAB:
			close()
		KEY_UP, KEY_W:
			_select(row - 1)
		KEY_DOWN, KEY_S:
			_select(row + 1)
		KEY_LEFT, KEY_A:
			_change_offer(-step)
		KEY_RIGHT, KEY_D:
			_change_offer(step)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_make_offer()
	queue_redraw()


func _hover_mouse(pos: Vector2) -> void:
	var was := [_hover_row, _hover]
	_hover_row = -1
	_hover = ""
	for i in _shown():
		if _row_rect(i).has_point(pos):
			_hover_row = i
	for k in ["less", "more", "offer"]:
		if _button(k).has_point(pos):
			_hover = k
	if was != [_hover_row, _hover]:
		queue_redraw()


func _click(pos: Vector2) -> void:
	for i in _shown():
		if _row_rect(i).has_point(pos):
			_select(i)
			return
	if _button("less").has_point(pos):
		_change_offer(-10 if Input.is_key_pressed(KEY_SHIFT) else -1)
	elif _button("more").has_point(pos):
		_change_offer(10 if Input.is_key_pressed(KEY_SHIFT) else 1)
	elif _button("offer").has_point(pos):
		_make_offer()


# --- layout -------------------------------------------------------------------------------------------------

func _u() -> float:
	return get_viewport_rect().size.y / 720.0


func _board() -> Rect2:
	var s := Vector2(1040, 600) * _u()
	return Rect2((get_viewport_rect().size - s) / 2.0, s)


func _list_page() -> Rect2:
	return Rect2(_board().position + Vector2(270, 84) * _u(), Vector2(380, 440) * _u())


func _row_rect(i: int) -> Rect2:
	i -= int(_shown()[0])
	var p := _list_page()
	var u := _u()
	return Rect2(p.position + Vector2(30, 58 + i * 36) * u, Vector2(p.size.x - 60 * u, 34 * u))


func _sheet_page() -> Rect2:
	return Rect2(_board().position + Vector2(662, 84) * _u(), Vector2(336, 440) * _u())


func _button(which: String) -> Rect2:
	var p := _sheet_page()
	var u := _u()
	match which:
		"less":
			return Rect2(Vector2(p.position.x + 38 * u, p.end.y - 156 * u), Vector2(50, 50) * u)
		"more":
			return Rect2(Vector2(p.end.x - 88 * u, p.end.y - 156 * u), Vector2(50, 50) * u)
		_:
			return Rect2(Vector2(p.get_center().x - 80 * u, p.end.y - 98 * u), Vector2(160, 70) * u)


# --- art ----------------------------------------------------------------------------------------------------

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
func _style(file: String, margin: Vector4, tile: bool) -> StyleBox:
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
	_styles[file] = sb
	return sb


func _wood() -> StyleBox:
	return _style("wood_bar", Vector4(28, 16, 28, 16), true)


func _parchment() -> StyleBox:
	return _style("parchment", Vector4(48, 48, 48, 48), true)


func _draw_icon(item: String, box: Rect2) -> void:
	var own := ToolBelt.item_icon(item)
	var tex := _t(own if own != "" else ICONS.get(item, "icon_potion"))
	if tex == null:
		return
	var tint: Color = Color.WHITE if own != "" else ToolBelt.TINTS.get(item, Color.WHITE)
	var s := minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
	var size := Vector2(tex.get_width(), tex.get_height()) * s
	draw_texture_rect(tex, Rect2(box.get_center() - size / 2.0, size), false, tint)


## Gaya's head in the medallion: front, profile (pleased) or roaring; she roars too when very cross.
func _draw_head(center: Vector2, radius: float) -> void:
	var tex := _t("gaya_head")
	if tex == null:
		return
	var face := _face
	if face == FACE_FRONT and _game.dragon_mood < 50:
		face = FACE_ROAR
	var fw := tex.get_width() / 3.0
	var src := Rect2(face * fw, 0, fw, tex.get_height())
	var size := Vector2(radius, radius) * 1.85
	var breathe := sin(Time.get_ticks_msec() / 600.0) * radius * 0.015
	draw_texture_rect_region(tex, Rect2(center - size / 2.0 + Vector2(0, breathe), size), src)


func _ink_text(font: Font, r: Rect2, text: String, size: int, color: Color, centred: bool) -> void:
	var y := r.position.y + (r.size.y + size * 0.7) / 2.0
	var align := HORIZONTAL_ALIGNMENT_CENTER if centred else HORIZONTAL_ALIGNMENT_LEFT
	if color.v > 0.5:
		draw_string_outline(font, Vector2(r.position.x, y), text, align, r.size.x, size, 4, Color(0.08, 0.04, 0.02, 0.9))
	draw_string(font, Vector2(r.position.x, y), text, align, r.size.x, size, color)


func _draw() -> void:
	if not visible or _game == null:
		return
	var u := _u()
	var view := get_viewport_rect().size
	var tf: Font = title_font if title_font else ThemeDB.fallback_font
	var f: Font = text_font if text_font else tf
	draw_rect(Rect2(Vector2.ZERO, view), Color(0, 0, 0, 0.62))
	var b := _board()
	draw_style_box(_style("wood_frame", Vector4(44, 44, 44, 44), true), b)
	var title_r := Rect2(Vector2(b.get_center().x - 150 * u, b.position.y + 14 * u), Vector2(300, 66) * u)
	if _t("ui_title_plank"):
		draw_texture_rect(_t("ui_title_plank"), title_r, false)
	else:
		draw_style_box(_wood(), title_r)
	_ink_text(tf, title_r, UiText.msg("store_title"), int(26 * u), GOLD, true)

	# Left: Gaya in a medallion, her mood, your purse.
	var c := b.position + Vector2(158, 178) * u
	var radius := 86.0 * u
	var med := _t("gaya_medallion")
	if med:
		# The forged medallion (tools/ui_compose.py): her head in the window, the neck melting into the dark.
		var face := _face
		if face == FACE_FRONT and _game.dragon_mood < 50:
			face = FACE_ROAR
		var mw := med.get_width() / 3.0
		var ms := Vector2(mw, med.get_height()) * ((radius + 22 * u) * 2.0 / mw)
		draw_texture_rect_region(med, Rect2(c - ms / 2.0, ms), Rect2(face * mw, 0, mw, med.get_height()))
	else:
		draw_circle(c, radius + 8 * u, Color(0.3, 0.2, 0.1))
		draw_circle(c, radius, Color(0.12, 0.05, 0.03))
		_draw_head(c, radius)
		draw_arc(c, radius + 4 * u, 0, TAU, 64, Color(0.75, 0.58, 0.28), 4 * u)
	var m: float = float(_game.dragon_mood) / 255.0
	var mood_r := Rect2(b.position + Vector2(48, 334) * u, Vector2(220, 18) * u)
	_ink_text(tf, Rect2(mood_r.position - Vector2(0, 34 * u), Vector2(mood_r.size.x, 28 * u)),
			"%s %s" % [_flat(UiText.code(163, "Mood:")), UiText.msg("mood_%d" % clampi(int(m * 4.0), 0, 3))],
			int(18 * u), PALE, true)
	draw_rect(mood_r.grow(3 * u), Color(0.08, 0.05, 0.03))
	for k in 24:
		var t := float(k) / 23.0
		draw_rect(Rect2(mood_r.position + Vector2(mood_r.size.x * k / 24.0, 0), Vector2(mood_r.size.x / 24.0 + 1, mood_r.size.y)),
				Color(0.75, 0.15, 0.08).lerp(Color(0.85, 0.65, 0.2), t))
	var mx := mood_r.position.x + mood_r.size.x * m
	draw_colored_polygon(PackedVector2Array([Vector2(mx, mood_r.end.y + 2 * u), Vector2(mx - 8 * u, mood_r.end.y + 14 * u),
			Vector2(mx + 8 * u, mood_r.end.y + 14 * u)]), GOLD)
	draw_rect(mood_r.grow(3 * u), Color(0.6, 0.45, 0.22), false, 2 * u)
	var purse := Rect2(b.position + Vector2(72, 392) * u, Vector2(170, 88) * u)
	if _t("ui_counter"):
		draw_texture_rect(_t("ui_counter"), purse, false)
	else:
		draw_style_box(_wood(), purse)
	var coin := purse.position + Vector2(48, purse.size.y / u / 2.0) * u
	draw_circle(coin, 16 * u, Color(0.85, 0.65, 0.2))
	draw_circle(coin, 11 * u, Color(0.95, 0.8, 0.35))
	draw_arc(coin, 16 * u, 0, TAU, 32, Color(0.45, 0.3, 0.08), 2 * u)
	_ink_text(tf, Rect2(purse.position + Vector2(66, 0) * u, Vector2(purse.size.x - 76 * u, purse.size.y)),
			str(_game.gold), int(26 * u), GOLD, false)

	# Middle: the wares, written on parchment with her asking price.
	var lp := _list_page()
	draw_style_box(_parchment(), lp)
	_ink_text(tf, Rect2(lp.position + Vector2(0, 20) * u, Vector2(lp.size.x, 34 * u)), UiText.msg("store_wares"),
			int(22 * u), RUBRIC, true)
	for i in _shown():
		var g: Array = _goods[i]
		var r := _row_rect(i)
		if i == row:
			draw_rect(r, Color(0.45, 0.25, 0.1, 0.22))
			draw_rect(Rect2(r.position, Vector2(4 * u, r.size.y)), RUBRIC)
		elif i == _hover_row:
			draw_rect(r, Color(0.45, 0.25, 0.1, 0.1))
		_draw_icon(str(g[0]), Rect2(r.position + Vector2(10, 2) * u, Vector2(30, 30) * u))
		var label := UiText.item(str(g[0])) + (" ×%d" % int(g[2]) if int(g[2]) > 1 else "")
		draw_string(f, r.position + Vector2(50, 24) * u, label, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 120 * u,
				int(18 * u), INK)
		var price := asking(i)
		draw_string(f, r.position + Vector2(r.size.x - 70 * u, 24 * u), str(price), HORIZONTAL_ALIGNMENT_RIGHT,
				62 * u, int(17 * u), RUBRIC if price <= _game.gold else Color(INK, 0.45))

	# Right: the chosen item and the haggling.
	var sp := _sheet_page()
	draw_style_box(_parchment(), sp)
	var name: String = _goods[row][0]
	var disc := Vector2(sp.get_center().x, sp.position.y + 74 * u)
	draw_circle(disc, 38 * u, Color(0.25, 0.14, 0.07, 0.9))
	draw_arc(disc, 38 * u, 0, TAU, 48, Color(0.6, 0.45, 0.2), 2.5 * u)
	_draw_icon(name, Rect2(disc - Vector2(28, 28) * u, Vector2(56, 56) * u))
	_ink_text(tf, Rect2(Vector2(sp.position.x, disc.y + 42 * u), Vector2(sp.size.x, 30 * u)), UiText.item(name),
			int(21 * u), RUBRIC, true)
	draw_multiline_string(f, Vector2(sp.position.x + 36 * u, disc.y + 96 * u), UiText.item_desc(name),
			HORIZONTAL_ALIGNMENT_LEFT, sp.size.x - 72 * u, int(16 * u), 3, INK)
	_ink_text(tf, Rect2(Vector2(sp.position.x, sp.end.y - 204 * u), Vector2(sp.size.x, 30 * u)),
			_flat(UiText.menu(129)).replace("%1", str(asking())), int(19 * u), INK, true)
	for k in ["less", "more"]:
		var br := _button(k)
		var arrow := _t("button_left" if k == "less" else "button_right")
		if arrow:
			draw_texture_rect(arrow, br, false, Color(1.2, 1.12, 1.0) if _hover == k else Color.WHITE)
		else:
			draw_style_box(_wood(), br)
			_ink_text(tf, br, "◄" if k == "less" else "►", int(20 * u), GOLD, true)
	var offer_r := Rect2(Vector2(_button("less").end.x, _button("less").position.y),
			Vector2(_button("more").position.x - _button("less").end.x, 50 * u))
	_ink_text(tf, offer_r, _flat(UiText.menu(130)).replace("%1", str(offer)), int(22 * u),
			RUBRIC if offer >= lowest() else INK, true)
	var ob := _button("offer")
	var plate := _t("button_wide_hi" if _hover == "offer" else "button_wide")
	if plate:
		draw_texture_rect(plate, ob, false)
	else:
		draw_style_box(_wood(), ob)
	_ink_text(tf, ob, UiText.msg("store_offer"), int(19 * u), GOLD, true)

	# Her answer and the controls.
	_ink_text(tf, Rect2(Vector2(b.position.x, b.end.y - 70 * u), Vector2(b.size.x, 30 * u)), _note, int(19 * u),
			PALE, true)
	draw_string(f, Vector2(b.position.x, b.end.y - 30 * u), UiText.msg("store_keys"), HORIZONTAL_ALIGNMENT_CENTER,
			b.size.x, int(15 * u), Color(PALE, 0.75))
