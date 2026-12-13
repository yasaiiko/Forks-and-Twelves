class_name GayaStore
extends Control
## Gaya's store (EV_OPENSTORE): barter as in the original menus ("Asking: N", "Offer: N", "# = Make Offer",
## "* = Clear/Cancel", "Your offer was accepted! / rejected."). Gaya's mood (0-255, EV_SETDRAGONMOOD) sets her
## asking price and how low she will go; a generous offer pleases her, a stingy one angers her.
## Up/down: item · left/right: offer -/+ 1 (hold Shift: 10) · Enter: make offer · Esc / Backspace: leave.
## Goods and prices are provisional: the original list is not located yet.

signal closed

## name -> [base price, amount given]
const GOODS := [["Crossbow Bolts", 30, 10], ["Gaya's Breath", 60, 5], ["Health Potion", 40, 1],
	["Lg. Health Potion", 75, 1], ["Armor Kit", 60, 1], ["Dwarven Ale", 25, 1], ["Potion of Strength", 50, 1],
	["Potion of Defense", 50, 1], ["Potion of Remedy", 45, 1], ["Potion of Avoidance", 70, 1]]

var title_font: Font
var text_font: Font
var row := 0
var offer := 0
var _game
var _note := ""
var _gold := Color(0.95, 0.8, 0.45)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(game) -> void:
	_game = game
	row = 0
	visible = true
	_note = UiText.msg("store_hint")
	offer = asking()
	queue_redraw()


func close() -> void:
	visible = false
	closed.emit()


## Gaya's asking price for the selected item: up to 50 % dearer when she is cross.
func asking() -> int:
	var base: int = int(GOODS[row][1])
	var mood: float = float(_game.dragon_mood) / 255.0 if _game else 0.5
	return int(round(base * (1.5 - 0.5 * mood)))


## The lowest offer she accepts: closer to her asking price when she is cross.
func lowest() -> int:
	var mood: float = float(_game.dragon_mood) / 255.0
	return int(round(asking() * (0.95 - 0.25 * mood)))


func _make_offer() -> void:
	if offer > _game.gold:
		_note = UiText.menu(133).replace("\n", " ")
		return
	var ask := asking()
	if offer >= lowest():
		var item: Array = GOODS[row]
		_game.gold -= offer
		_game.buy(str(item[0]), int(item[2]))
		_game.dragon_mood = clampi(_game.dragon_mood + int(40.0 * (offer - lowest()) / max(1, ask)) + 4, 0, 255)
		_note = "%s %s" % [UiText.menu(134).replace("\n", " ").strip_edges(), UiText.menu(135)]
	else:
		_game.dragon_mood = clampi(_game.dragon_mood - 25, 0, 255)
		_note = "%s %s" % [UiText.menu(134).replace("\n", " ").strip_edges(), UiText.menu(136)]
	offer = min(asking(), _game.gold)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	get_viewport().set_input_as_handled()
	if not (event is InputEventKey and event.pressed and not event.echo) and not (event is InputEventMouseButton and event.pressed):
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			offer = min(offer + 1, _game.gold)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			offer = max(0, offer - 1)
		queue_redraw()
		return
	var step := 10 if event.shift_pressed else 1
	match event.keycode:
		KEY_ESCAPE, KEY_BACKSPACE, KEY_I, KEY_TAB:
			close()
		KEY_UP, KEY_W:
			row = (row + GOODS.size() - 1) % GOODS.size()
			offer = min(asking(), _game.gold)
		KEY_DOWN, KEY_S:
			row = (row + 1) % GOODS.size()
			offer = min(asking(), _game.gold)
		KEY_LEFT, KEY_A:
			offer = max(0, offer - step)
		KEY_RIGHT, KEY_D:
			offer = min(offer + step, _game.gold)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_make_offer()
	queue_redraw()


func _draw() -> void:
	if not visible or _game == null:
		return
	var u := get_viewport_rect().size.y / 720.0
	var tf: Font = title_font if title_font else ThemeDB.fallback_font
	var f: Font = text_font if text_font else ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0, 0, 0, 0.5))
	var s := Vector2(820, 560) * u
	var p := Rect2((get_viewport_rect().size - s) / 2.0, s)
	for i in 20:
		var t := float(i) / 20.0
		draw_rect(Rect2(p.position + Vector2(0, p.size.y * t), Vector2(p.size.x, p.size.y / 20.0 + 1)),
				Color(0.24, 0.15, 0.08).lerp(Color(0.12, 0.07, 0.04), t))
	draw_rect(p, Color(0.55, 0.4, 0.2), false, 3.0 * u)
	draw_rect(p.grow(-10 * u), Color(0.82, 0.68, 0.42, 0.5), false, 1.5 * u)
	draw_string(tf, p.position + Vector2(0, 44 * u), "Gaya", HORIZONTAL_ALIGNMENT_CENTER, p.size.x, int(28 * u), _gold)
	var mood_text: String = UiText.code(163, "Mood: ").strip_edges()
	var m: int = _game.dragon_mood
	var mood_color := Color(0.5, 1.0, 0.5).lerp(Color(1.0, 0.35, 0.3), 1.0 - m / 255.0)
	draw_string(f, p.position + Vector2(30, 44) * u, "%s %d%%" % [mood_text, int(m * 100 / 255)], HORIZONTAL_ALIGNMENT_LEFT,
			-1, int(17 * u), mood_color)
	draw_string(f, p.position + Vector2(p.size.x - 240 * u, 44 * u), UiText.menu(231).replace("%1", str(_game.gold)),
			HORIZONTAL_ALIGNMENT_RIGHT, 210 * u, int(17 * u), _gold)
	for i in GOODS.size():
		var g: Array = GOODS[i]
		var r := Rect2(p.position + Vector2(30, 70 + i * 36) * u, Vector2(430, 32) * u)
		if i == row:
			draw_rect(r, Color(_gold, 0.2))
			draw_rect(r, Color(_gold, 0.7), false, 1.5 * u)
		var label := UiText.item(str(g[0])) + (" x%d" % int(g[2]) if int(g[2]) > 1 else "")
		draw_string(f, r.position + Vector2(10, 23) * u, label, HORIZONTAL_ALIGNMENT_LEFT, 330 * u, int(18 * u),
				Color(1, 0.95, 0.85) if i == row else Color(0.85, 0.78, 0.68))
	var box := Rect2(p.position + Vector2(490, 70) * u, Vector2(300, 250) * u)
	draw_rect(box, Color(0.08, 0.05, 0.03, 0.55))
	draw_rect(box, Color(_gold, 0.4), false, 1.0)
	var name: String = GOODS[row][0]
	draw_string(tf, box.position + Vector2(12, 30) * u, UiText.item(name), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 24 * u,
			int(19 * u), _gold)
	draw_multiline_string(f, box.position + Vector2(12, 58) * u, UiText.item_desc(name), HORIZONTAL_ALIGNMENT_LEFT,
			box.size.x - 24 * u, int(15 * u), 7, Color(0.9, 0.85, 0.76))
	var y := box.end.y + 36 * u
	draw_string(tf, Vector2(box.position.x, y), UiText.menu(129).replace("%1", str(asking())), HORIZONTAL_ALIGNMENT_LEFT,
			-1, int(21 * u), Color(0.95, 0.9, 0.8))
	draw_string(tf, Vector2(box.position.x, y + 34 * u), UiText.menu(130).replace("%1", str(offer)), HORIZONTAL_ALIGNMENT_LEFT,
			-1, int(21 * u), _gold)
	draw_multiline_string(f, Vector2(box.position.x, y + 66 * u), UiText.msg("store_keys"), HORIZONTAL_ALIGNMENT_LEFT,
			box.size.x, int(14 * u), 3, Color(0.82, 0.75, 0.62))
	draw_string(f, Vector2(p.position.x, p.end.y - 24 * u), _note, HORIZONTAL_ALIGNMENT_CENTER, p.size.x, int(18 * u),
			Color(1.0, 0.92, 0.7))
