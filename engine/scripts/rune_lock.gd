class_name RuneLock
extends Control
## Rune lock input (EV_PASSWORD): the player enters a four-rune code. Codes are digits 1-4 in the map strings;
## the clues in notes and dialogs show the same runes (images from the lock's own texture, tools/ui_assets.py).
## The runes sit like the lock's D-pad: 1 up, 2 right, 3 down, 4 left.
## Input: arrows / D-pad, keys 1-4, or a click on a rune. Backspace undoes, Esc / B leaves.

signal finished(ok: bool)

const KEYS := {KEY_1: 1, KEY_2: 2, KEY_3: 3, KEY_4: 4, KEY_KP_1: 1, KEY_KP_2: 2, KEY_KP_3: 3, KEY_KP_4: 4,
		KEY_UP: 1, KEY_RIGHT: 2, KEY_DOWN: 3, KEY_LEFT: 4, KEY_W: 1, KEY_D: 2, KEY_S: 3, KEY_A: 4}
const PADS := {JOY_BUTTON_DPAD_UP: 1, JOY_BUTTON_DPAD_RIGHT: 2, JOY_BUTTON_DPAD_DOWN: 3, JOY_BUTTON_DPAD_LEFT: 4}
## Offsets of the four runes around the centre of the cross, in button sizes.
const CROSS := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
const BUTTON := 84.0

var code := ""
var entered: Array[int] = []
var title_font: Font
var text_font: Font
var _gold := Color(0.95, 0.8, 0.45)
var _flash := -1

static var _textures: Array = []


## Rune images (digit order), shared with the dialog box. Empty when gamedata/ui is missing.
static func rune_textures() -> Array:
	if _textures.is_empty():
		var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path()
		for d in range(1, 5):
			for name in ["rune_%d_hd.png" % d, "rune_%d.png" % d]:
				var path := dir.path_join(name)
				if FileAccess.file_exists(path):
					var img := Image.load_from_file(path)
					img.generate_mipmaps()
					_textures.append(ImageTexture.create_from_image(img))
					break
		if _textures.size() != 4:
			_textures.clear()
	return _textures


static func rune_path(digit: int) -> String:
	var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path()
	for name in ["rune_%d_hd.png" % digit, "rune_%d.png" % digit]:
		if FileAccess.file_exists(dir.path_join(name)):
			return dir.path_join(name)
	return ""


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(lock_code: String) -> void:
	code = lock_code
	entered.clear()
	visible = true
	queue_redraw()


func _close(ok: bool) -> void:
	visible = false
	finished.emit(ok)


func _press(rune: int) -> void:
	if entered.size() >= code.length():
		return
	entered.append(rune)
	_flash = rune
	queue_redraw()
	get_tree().create_timer(0.15).timeout.connect(func():
		_flash = -1
		queue_redraw())
	if entered.size() == code.length():
		var typed := "".join(entered.map(func(r): return str(r)))
		await get_tree().create_timer(0.4).timeout
		_close(typed == code)


func _undo() -> void:
	if not entered.is_empty():
		entered.pop_back()
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var rune := 0
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_close(false)
			return
		if event.keycode == KEY_BACKSPACE:
			get_viewport().set_input_as_handled()
			_undo()
			return
		rune = KEYS.get(event.keycode, 0)
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_B:
			get_viewport().set_input_as_handled()
			_close(false)
			return
		rune = PADS.get(event.button_index, 0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in 4:
			if _button_rect(i).has_point(event.position):
				rune = i + 1
	if rune > 0:
		get_viewport().set_input_as_handled()
		_press(rune)
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()  # nothing else acts while the lock is open


func _screen() -> Vector2:
	return get_viewport_rect().size


func _panel_rect() -> Rect2:
	var s := Vector2(520, 470)
	return Rect2((_screen() - s) / 2.0, s)


func _button_rect(i: int) -> Rect2:
	var p := _panel_rect()
	var centre := p.position + Vector2(p.size.x / 2, 290)
	return Rect2(centre + CROSS[i] * (BUTTON + 6) - Vector2(BUTTON, BUTTON) / 2, Vector2(BUTTON, BUTTON))


func _draw_rune(digit: int, box: Rect2, tint := Color.WHITE) -> void:
	var tex := rune_textures()
	if tex.size() == 4:
		draw_texture_rect(tex[digit - 1], box, false, tint)
	else:
		draw_rect(box, Color(0.3, 0.25, 0.2))
		draw_string(ThemeDB.fallback_font, box.position + Vector2(0, box.size.y * 0.7), str(digit),
				HORIZONTAL_ALIGNMENT_CENTER, box.size.x, int(box.size.y * 0.6), tint)


func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(Vector2.ZERO, _screen()), Color(0, 0, 0, 0.5))
	var p := _panel_rect()
	draw_rect(p, Color(0.08, 0.06, 0.05, 0.95))
	draw_rect(p, _gold, false, 2.0)
	var f: Font = title_font if title_font else ThemeDB.fallback_font
	draw_string(f, p.position + Vector2(0, 42), UiText.msg("rune_title"), HORIZONTAL_ALIGNMENT_CENTER, p.size.x, 26, _gold)
	# Entered code: one slot per rune.
	var slot_w := 58.0
	var x0 := p.position.x + p.size.x / 2 - code.length() * (slot_w + 10) / 2
	for i in code.length():
		var slot := Rect2(Vector2(x0 + i * (slot_w + 10), p.position.y + 62), Vector2(slot_w, slot_w))
		draw_rect(slot, Color(1, 1, 1, 0.05))
		draw_rect(slot, Color(_gold, 0.5), false, 1.0)
		if i < entered.size():
			_draw_rune(entered[i], slot.grow(-3))
	# The four runes, placed like the lock's D-pad.
	var tf: Font = text_font if text_font else ThemeDB.fallback_font
	for i in 4:
		var b := _button_rect(i)
		var lit := _flash == i + 1
		_draw_rune(i + 1, b, Color(1.3, 1.3, 1.3) if lit else Color.WHITE)
		draw_rect(b.grow(2), _gold if lit else Color(_gold, 0.35), false, 2.0)
		draw_string(tf, b.position + Vector2(0, -4) if i != 2 else b.position + Vector2(0, b.size.y + 16),
				"%d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, b.size.x, 15, Color(0.85, 0.8, 0.7))
	draw_string(tf, p.position + Vector2(0, p.size.y - 14), UiText.msg("rune_hint"), HORIZONTAL_ALIGNMENT_CENTER,
			p.size.x, 15, Color(0.8, 0.75, 0.65))
