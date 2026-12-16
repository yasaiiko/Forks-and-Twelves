extends Control
## Main menu over the original menu level (map_menu), as on the DS: the camera glides through the hall while the
## menu waits. Entries and the difficulty choice use the game's own MenuStrings (all 6 languages).
## Keyboard (arrows / W S, Enter / Space, Esc), gamepad (D-pad, A, B) and mouse (hover, click).

signal new_game(difficulty: int, hero: String)
signal continue_game
signal load_game
signal options
signal quit_game

const GOLD := Color(0.98, 0.8, 0.42)
const INK := Color(0.93, 0.88, 0.76)
const DIM := Color(0.62, 0.56, 0.46)

var audio = null          # GameAudio, for the original menu sounds
var can_continue := false
var continue_note := ""    # the save Continue opens: "Prison, level 3"
var _notes: Array = []     # one line under the list about the chosen entry
var _note: Label

var _page := "main"       # main, difficulty, help, about
var _items: Array = []    # [text, Callable]
var _sel := 0
var _bar: StyleBox = PauseMenu.menu_bar_style()  # the dark bronze-capped bar behind the chosen entry
var _panel: PanelContainer
var _list: VBoxContainer
var _page_box: PanelContainer
var _page_text: RichTextLabel
var _labels: Array[Label] = []
var _heading: Array[Control] = []  # title and subtitle, hidden behind text pages
var _title_font: Font = load("res://fonts/fell_title.tres")
var _menu_font: Font = load("res://fonts/fell_bold.tres")
var _text_font: Font = load("res://fonts/IMFellEnglish-Regular.ttf")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Vignette so the text reads over the moving level.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.0))
	grad.set_color(1, Color(0, 0, 0, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.45)
	gt.fill_to = Vector2(1.1, 1.1)
	shade.texture = gt
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var title := _make_label("FORKS AND TWELVES", _title_font, 78, GOLD)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.offset_top = 70
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02))
	add_child(title)
	_heading.append(title)
	# The painted logo (docs/img/logo.png) replaces the lettering when it is there.
	var logo_path := ProjectSettings.globalize_path("res://").path_join("../docs/img/logo.png").simplify_path()
	if FileAccess.file_exists(logo_path):
		var img := Image.load_from_file(logo_path)
		img.generate_mipmaps()
		var logo := TextureRect.new()
		logo.texture = ImageTexture.create_from_image(img)
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.set_anchors_preset(Control.PRESET_CENTER_TOP)
		logo.offset_left = -420
		logo.offset_right = 420
		logo.offset_top = 40
		logo.offset_bottom = 40 + 182
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(logo)
		title.visible = false
		_heading.erase(title)
		_heading.append(logo)
	var sub := _make_label(UiText.msg("menu_subtitle"), _text_font, 28, INK)
	sub.set_anchors_preset(Control.PRESET_CENTER_TOP)
	sub.grow_horizontal = Control.GROW_DIRECTION_BOTH
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.offset_top = 222
	add_child(sub)
	_heading.append(sub)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _style("wood_frame.png", 44, Vector4(52, 40, 52, 40), true))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_top = 40
	add_child(_panel)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	_panel.add_child(_list)

	_page_box = PanelContainer.new()
	_page_box.add_theme_stylebox_override("panel", _style("parchment.png", 48, Vector4(60, 44, 60, 44), true))
	_page_box.set_anchors_preset(Control.PRESET_CENTER)
	_page_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_page_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	_page_box.offset_top = 10
	_page_box.custom_minimum_size = Vector2(900, 0)
	_page_box.visible = false
	add_child(_page_box)
	_page_text = RichTextLabel.new()
	_page_text.bbcode_enabled = true
	_page_text.fit_content = true
	_page_text.scroll_active = false
	_page_text.custom_minimum_size = Vector2(780, 0)
	_page_text.add_theme_font_override("normal_font", _text_font)
	_page_text.add_theme_font_override("bold_font", _title_font)
	_page_text.add_theme_font_size_override("normal_font_size", 20)
	_page_text.add_theme_font_size_override("bold_font_size", 24)
	_page_text.add_theme_color_override("default_color", Color(0.17, 0.1, 0.05))
	_page_box.add_child(_page_text)

	var hint := _make_label(UiText.msg("menu_hint"), _menu_font, 20, DIM)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.offset_top = -48
	hint.offset_bottom = -20
	add_child(hint)
	show_main()


func show_main() -> void:
	_page = "main"
	var items: Array = []
	if can_continue:
		var label := UiText.menu(15).strip_edges()
		items.append([label + ("  (%s)" % continue_note if continue_note != "" else ""), func(): continue_game.emit()])
		items.append([UiText.msg("load_game"), func(): load_game.emit()])
	items.append([UiText.menu(16), show_difficulty])
	items.append([UiText.menu(17), func(): options.emit()])
	items.append([UiText.menu(19), func(): _show_page(UiText.menu(22), UiText.msg("menu_help"))])
	items.append([UiText.menu(18), func(): _show_page(UiText.menu(23), UiText.msg("menu_about"))])
	items.append([UiText.menu(20), func(): quit_game.emit()])
	_set_items(items)


func show_difficulty() -> void:
	_page = "difficulty"
	_set_items([[UiText.menu(28), func(): _chosen(0)], [UiText.menu(29), func(): _chosen(1)],
			[UiText.menu(30), func(): _chosen(2)], [UiText.menu(21), show_main]], UiText.menu(27))


func _chosen(difficulty: int) -> void:
	if _combat_setting() == "heavy":  # the heavy rules start by choosing a class
		show_class(difficulty)
	else:
		new_game.emit(difficulty, "")


## Read again here: the options may have changed since the title opened.
func _combat_setting() -> String:
	var cfg := ConfigFile.new()
	return str(cfg.get_value("game", "combat", "heavy")) if cfg.load(PauseMenu.SETTINGS_PATH) == OK else "heavy"


func show_class(difficulty: int) -> void:
	_page = "class"
	var items: Array = []
	var notes: Array = []
	for hero: String in Techniques.HEROES:
		items.append([UiText.msg("class_" + hero), func(): new_game.emit(difficulty, hero)])
		notes.append(HeroKit.sheet(hero) + "\n" + UiText.msg("about_" + hero))
	items.append([UiText.menu(21), show_difficulty])
	notes.append("")
	_set_items(items, UiText.msg("choose_class"), notes)


func _show_page(heading: String, body: String) -> void:
	_page = "page"
	_panel.visible = false
	_page_box.visible = true
	for h in _heading:
		h.visible = false
	_page_text.text = "[center][b]%s[/b][/center]\n\n%s" % [heading, body]
	_play("ui_select")


func _set_items(items: Array, heading := "", notes: Array = []) -> void:
	_notes = notes
	_note = null
	_page_box.visible = false
	_panel.visible = true
	for h in _heading:
		h.visible = true
	_items = items
	_sel = 0
	for c in _list.get_children():
		c.queue_free()
	_labels.clear()
	if heading != "":
		var h := _make_label(heading.strip_edges(), _title_font, 26, DIM)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(h)
	for i in items.size():
		var l := _make_label(str(items[i][0]).strip_edges(), _menu_font, 32, INK)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(360, 46)
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.mouse_entered.connect(func(): _select(i))
		l.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_activate())
		_list.add_child(l)
		_labels.append(l)
	if not notes.is_empty():
		_note = _make_label("", _text_font, 20, DIM)
		_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_note.custom_minimum_size = Vector2(560, 120)
		_list.add_child(_note)
	_refresh()


## Runs a main-menu entry by position (captures: --menu-page).
func items_call(i: int) -> void:
	show_main()
	var off := 1 if can_continue else 0
	if i + off < _items.size():
		(_items[i + off][1] as Callable).call()


func _select(i: int) -> void:
	if i == _sel:
		return
	_sel = i
	_play("ui_move")
	_refresh()


func _refresh() -> void:
	if _note:
		_note.text = str(_notes[_sel])
	for i in _labels.size():
		var l := _labels[i]
		var on := i == _sel
		l.text = ("~  %s  ~" if on else "%s") % str(_items[i][0]).strip_edges()
		l.add_theme_color_override("font_color", GOLD if on else INK)
		l.add_theme_font_size_override("font_size", 34 if on else 30)
		l.add_theme_stylebox_override("normal", _bar if on else StyleBoxEmpty.new())


func _activate() -> void:
	if _sel < 0 or _sel >= _items.size():
		return
	_play("ui_select")
	(_items[_sel][1] as Callable).call()


func back() -> void:
	if _page == "main":
		return
	_play("ui_back")
	show_main()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var handled := true
	if _page == "page":
		if _pressed(event, [KEY_ESCAPE, KEY_BACKSPACE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE], [JOY_BUTTON_A, JOY_BUTTON_B]) \
				or (event is InputEventMouseButton and event.pressed):
			back()
		else:
			handled = false
	elif _pressed(event, [KEY_UP, KEY_W], [JOY_BUTTON_DPAD_UP]):
		_select((_sel + _items.size() - 1) % _items.size())
	elif _pressed(event, [KEY_DOWN, KEY_S], [JOY_BUTTON_DPAD_DOWN]):
		_select((_sel + 1) % _items.size())
	elif _pressed(event, [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE], [JOY_BUTTON_A]):
		_activate()
	elif _pressed(event, [KEY_ESCAPE, KEY_BACKSPACE], [JOY_BUTTON_B]):
		back()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _pressed(event: InputEvent, keys: Array, pads: Array) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		return event.keycode in keys
	if event is InputEventJoypadButton and event.pressed:
		return event.button_index in pads
	return false


func _play(role: String) -> void:
	if audio:
		audio.play(role)


func _make_label(text: String, font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.1, 0.05, 0.02, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 3)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## 9-slice frame from gamedata/ui (tools/ui_frame.py); a flat dark box if the art is missing.
func _style(file: String, margin: int, content: Vector4, tile := false) -> StyleBox:
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/" + file).simplify_path()
	if not FileAccess.file_exists(path):
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.06, 0.045, 0.03, 0.9)
		f.set_content_margin_all(24)
		return f
	var t := StyleBoxTexture.new()
	t.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	t.set_texture_margin_all(margin)
	if tile:
		t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.content_margin_left = content.x
	t.content_margin_top = content.y
	t.content_margin_right = content.z
	t.content_margin_bottom = content.w
	return t
