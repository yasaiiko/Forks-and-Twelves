class_name Guide
extends Control
## Tutorial pages on a parchment (texts: guide_text.gd). Any key moves on; F1 opens it again.

signal closed

const INK := Color(0.17, 0.1, 0.05)
const RUBRIC := Color(0.5, 0.1, 0.05)

var title_font: Font
var text_font: Font
var pages: Array = []   # each {"title": String, "rows": [[key caps Array, heading, text], ...]}
var page := 0
var board: StyleBox     # wooden frame, may be null
var paper: StyleBox     # parchment, may be null
var sound: Callable     # called with a role name, may be invalid


## Initialize the control
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Open the guide with new pages
func open(new_pages: Array) -> void:
	pages = new_pages
	page = 0
	visible = true
	queue_redraw()


## Move to the next page
func next() -> void:
	if sound.is_valid():
		sound.call("ui_select")
	if page + 1 < pages.size():
		page += 1
		queue_redraw()
	else:
		visible = false
		closed.emit()


## Move to the previous page
func back() -> void:
	if page > 0:
		page -= 1
		queue_redraw()


## Keys, clicks and pad buttons turn the pages; nothing reaches the game meanwhile.
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey:
		match event.keycode:
			KEY_ESCAPE, KEY_F1:
				visible = false
				closed.emit()
			KEY_LEFT, KEY_A, KEY_BACKSPACE:
				back()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_RIGHT, KEY_D:
				next()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			next()
	elif event.button_index == JOY_BUTTON_A:
		next()
	elif event.button_index == JOY_BUTTON_B:
		back()


## Calculate the height of a text block
func text_height(text: String, width: float, size: int) -> float:
	return 0.0 if text == "" else text_font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, size).y


## Calculate the total width of key caps
func caps_width(keys: Array, u: float) -> float:
	var total_width := 0.0
	for key in keys:
		total_width += (text_font.get_string_size(str(key), HORIZONTAL_ALIGNMENT_LEFT, -1, int(19 * u)).x + 22 * u) + 6 * u
	return total_width


## Draw the key caps
func _draw_caps(keys: Array, at: Vector2, u: float) -> void:
	for key in keys:
		var cap_width := text_font.get_string_size(str(key), HORIZONTAL_ALIGNMENT_LEFT, -1, int(19 * u)).x + 22 * u
		var cap_rect := Rect2(at, Vector2(cap_width, 32 * u))
		draw_rect(cap_rect, Color(0.2, 0.13, 0.08))
		draw_rect(cap_rect, Color(0.6, 0.45, 0.2), false, 1.5 * u)
		draw_string(text_font, at + Vector2(0, 23 * u), str(key), HORIZONTAL_ALIGNMENT_CENTER, cap_width, int(19 * u), Color(0.98, 0.88, 0.6))
		at.x += cap_width + 6 * u


## Height of one row.
func row_height(row: Array, width: float, u: float) -> float:
	return maxf(34 * u, 28 * u + text_height(str(row[2]), width, int(17 * u))) + 6 * u


## Calculate the height of the content for a page
func content_height(index: int, width: float, u: float) -> float:
	var total_height := 0.0
	for row in pages[index]["rows"]:
		total_height += row_height(row, width, u)
	return total_height


## Draw the guide
func _draw() -> void:
	if pages.is_empty() or title_font == null or text_font == null:
		return
	
	var view := get_viewport_rect().size
	var u: float = view.y / 720.0
	draw_rect(Rect2(Vector2(), view), Color(0, 0, 0, 0.7))
	
	var sheet := Rect2(view / 2 - Vector2(1000, 670) * u / 2, Vector2(1000, 670) * u)
	if board:
		draw_style_box(board, sheet)
	
	var inner := sheet.grow(-26 * u)
	if paper:
		draw_style_box(paper, inner)
	else:
		draw_rect(inner, Color(0.85, 0.76, 0.56))
	
	draw_string(title_font, inner.position + Vector2(0, 62 * u), str(pages[page]["title"]), HORIZONTAL_ALIGNMENT_CENTER,
			inner.size.x, int(34 * u), RUBRIC)
	
	var y := inner.position.y + 88 * u
	var key_column_width := 0.0
	for row in pages[page]["rows"]:
		if row[0].size() > 0:
			key_column_width = max(key_column_width, 250 * u)
	
	var text_x := inner.position.x + 54 * u + key_column_width
	var text_width := inner.end.x - 54 * u - text_x
	
	for row in pages[page]["rows"]:
		if row[0].size() > 0:
			_draw_caps(row[0], Vector2(inner.position.x + 54 * u, y), u)
		
		draw_string(title_font, Vector2(text_x, y + 20 * u), str(row[1]), HORIZONTAL_ALIGNMENT_LEFT,
				-1, int(22 * u), RUBRIC)
		draw_multiline_string(text_font, Vector2(text_x, y + 26 * u + 16 * u), str(row[2]), HORIZONTAL_ALIGNMENT_LEFT,
				text_width, int(17 * u), -1, INK)
		
		y += row_height(row, text_width, u)
	
	var bottom_text := UiText.msg("guide_next" if page + 1 < pages.size() else "guide_close") + "   %d / %d" % [page + 1, pages.size()]
	draw_string(title_font, Vector2(inner.position.x, inner.end.y - 26 * u), bottom_text, HORIZONTAL_ALIGNMENT_CENTER,
			inner.size.x, int(18 * u), RUBRIC)
