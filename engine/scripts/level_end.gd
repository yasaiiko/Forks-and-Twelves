class_name LevelEnd
extends Control
## "Prison Completed!": what the level took, on parchment, when its way forward is first walked (texts: MenuStrings).

signal closed

const INK := Color(0.17, 0.1, 0.05)
const RUBRIC := Color(0.5, 0.1, 0.05)
const REVEAL := 0.28  # seconds between rows

var title_font: Font
var text_font: Font
var board: StyleBox
var paper: StyleBox
var sound: Callable
var _title := ""
var _rows: Array = []  # [label, value]
var _time := 0.0
var _told := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## `tally`: time (seconds), secrets, kills, turns, xp; with the level's totals of secrets and monsters.
static func rows(tally: Dictionary, secrets: int, monsters: int) -> Array:
	var t := int(tally.get("time", 0))
	return [[UiText.menu(181), "%d:%02d:%02d" % [t / 3600, t / 60 % 60, t % 60]],
			[UiText.menu(173), "%d/%d" % [mini(int(tally.get("secrets", 0)), secrets), secrets]],
			[UiText.menu(175), "%d/%d" % [mini(int(tally.get("kills", 0)), monsters), monsters]],
			[UiText.menu(177), str(int(tally.get("turns", 0)))],
			[UiText.menu(179), str(int(tally.get("xp", 0)))]]


func open(level_title: String, new_rows: Array) -> void:
	_title = UiText.menu(70).replace("%1", level_title)
	_rows = new_rows
	_time = 0.0
	_told = 0
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	var told := mini(_rows.size(), int(_time / REVEAL))
	if told > _told:
		_told = told
		if sound.is_valid():
			sound.call("ui_move")
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	if _told < _rows.size():
		_time = REVEAL * _rows.size()  # the first press shows the rest
		return
	visible = false
	if sound.is_valid():
		sound.call("ui_select")
	closed.emit()


func _draw() -> void:
	if title_font == null or text_font == null:
		return
	var view := get_viewport_rect().size
	var u: float = view.y / 720.0
	draw_rect(Rect2(Vector2.ZERO, view), Color(0, 0, 0, 0.45))
	var sheet := Rect2((view - Vector2(760, 520) * u) / 2.0, Vector2(760, 520) * u)
	if board:
		draw_style_box(board, sheet)
	var inner := sheet.grow(-26 * u)
	if paper:
		draw_style_box(paper, inner)
	else:
		draw_rect(inner, Color(0.85, 0.76, 0.56))
	var left := inner.position.x + 76 * u
	var width := inner.size.x - 152 * u
	draw_string(title_font, Vector2(left, inner.position.y + 82 * u), _title, HORIZONTAL_ALIGNMENT_CENTER, width, int(38 * u), RUBRIC)
	var head := UiText.menu(169).strip_edges()
	var half := title_font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * u)).x / 2.0 + 16 * u
	var y := inner.position.y + 132 * u
	draw_string(title_font, Vector2(left, y), head, HORIZONTAL_ALIGNMENT_CENTER, width, int(22 * u), INK)
	for side in [[left, left + width / 2.0 - half], [left + width / 2.0 + half, left + width]]:
		draw_line(Vector2(side[0], y - 7 * u), Vector2(side[1], y - 7 * u), INK, 2.0 * u)
	for i in _told:
		var line := y + (46 + i * 42) * u
		draw_string(text_font, Vector2(left, line), str(_rows[i][0]).strip_edges(), HORIZONTAL_ALIGNMENT_LEFT, width, int(26 * u), INK)
		draw_string(text_font, Vector2(left, line), str(_rows[i][1]), HORIZONTAL_ALIGNMENT_RIGHT, width, int(26 * u), INK)
	if _told == _rows.size():
		draw_string(title_font, Vector2(left, inner.end.y - 44 * u), UiText.menu(15).strip_edges(), HORIZONTAL_ALIGNMENT_RIGHT,
				width, int(26 * u), Color(RUBRIC, 0.7 + 0.3 * sin(_time * 4.0)))
