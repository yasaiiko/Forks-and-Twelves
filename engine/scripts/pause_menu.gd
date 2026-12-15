class_name PauseMenu
extends CanvasLayer
## Esc / Start: pause menu with PC settings. Settings persist in user://settings.cfg and apply on reload.

signal resumed
signal quit_to_title
signal save_requested(slot: String)
signal load_requested(slot: String)

const SETTINGS_PATH := "user://settings.cfg"
const QUALITIES := ["low", "medium", "high", "ultra"]

var settings := ConfigFile.new()
var _box: VBoxContainer
var _buttons: Array[Button] = []


static func load_settings() -> ConfigFile:
	var c := ConfigFile.new()
	c.load(SETTINGS_PATH)
	return c


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	settings = load_settings()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.add_theme_stylebox_override("panel", _wood_style())
	add_child(panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	panel.add_child(_box)
	_slots = VBoxContainer.new()  # the save / load page, shown instead of _box
	_slots.add_theme_constant_override("separation", 8)
	_slots.visible = false
	panel.add_child(_slots)
	var title := Label.new()
	_title = title
	title.text = UiText.t("paused")
	title.add_theme_font_override("font", load("res://fonts/fell_title.tres"))
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.45))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(title)
	_add(UiText.t("resume"), _resume)
	_save_button = _add(UiText.msg("save_game"), func(): _open_slots(true))
	_load_button = _add(UiText.msg("load_game"), func(): _open_slots(false))
	_add(_quality_text(), _cycle_quality)
	_add(_look_text(), _toggle_look)
	_add(_music_text(), _cycle_music)
	_add(_language_text(), _cycle_language)
	_add(_mouse_text(), _cycle_mouse)
	_add(_combat_text(), _toggle_combat)
	_main_button = _add(UiText.menu(48).strip_edges(), func(): quit_to_title.emit())  # "Main Menu"
	_add(UiText.t("exit", "Quit game"), func(): get_tree().quit())
	visible = false


func _add(text: String, cb: Callable, into: Container = null) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 48)
	b.add_theme_font_override("font", load("res://fonts/fell_bold.tres"))
	b.add_theme_font_size_override("font_size", 24)
	# Words on the wood, like the main menu: no grey Godot buttons. Gold when hovered or focused.
	var none := StyleBoxEmpty.new()
	var lit := menu_bar_style()
	for st in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, none)
	b.add_theme_stylebox_override("hover", lit)
	b.add_theme_stylebox_override("focus", lit)
	b.add_theme_color_override("font_color", Color(0.93, 0.88, 0.76))
	b.add_theme_color_override("font_hover_color", Color(0.98, 0.8, 0.42))
	b.add_theme_color_override("font_focus_color", Color(0.98, 0.8, 0.42))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.9, 0.6))
	b.pressed.connect(cb)
	if into:
		into.add_child(b)
		return b
	_box.add_child(b)
	_buttons.append(b)
	return b


var _title: Label
var _slots: VBoxContainer
var _save_button: Button
var _load_button: Button
var _main_button: Button


## The slot page: each slot with its level, character level and date. Saving resumes the game at once.
func _open_slots(saving: bool) -> void:
	for c in _slots.get_children():
		c.queue_free()
	var head := Label.new()
	head.text = UiText.msg("save_game" if saving else "load_game")
	head.add_theme_font_override("font", load("res://fonts/fell_title.tres"))
	head.add_theme_font_size_override("font_size", 38)
	head.add_theme_color_override("font_color", Color(0.98, 0.82, 0.45))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slots.add_child(head)
	var first: Button = null
	for slot in ([] if saving else ["auto"]) + Session.SLOTS:
		var info := Session.slot_info(slot)
		var name: String = UiText.msg("slot_auto") if slot == "auto" else UiText.msg("slot_quick") if slot == "quick" \
				else UiText.msg("slot_n", [slot])
		var text := "%s  ·  %s" % [name, UiText.msg("slot_empty")]
		if not info.is_empty():
			text = "%s  ·  %s  ·  %s  ·  %s" % [name, info["title"], UiText.msg("lvl", [info["level"]]),
					str(info["when"]).replace("T", " ").left(16)]
		var b := _add(text, func():
			if saving:
				save_requested.emit(slot)
				_close_slots()
				_resume()
			else:
				load_requested.emit(slot), _slots)
		b.custom_minimum_size = Vector2(620, 44)
		b.add_theme_font_size_override("font_size", 21)
		b.disabled = not saving and info.is_empty()
		if first == null and not b.disabled:
			first = b
	var back := _add(UiText.menu(21).strip_edges(), _close_slots, _slots)
	_box.visible = false
	_slots.visible = true
	(first if first else back).grab_focus()


func _close_slots() -> void:
	_slots.visible = false
	_box.visible = true
	_buttons[0].grab_focus()


## From the main menu it is the Options screen: titled so, "Back" instead of "Resume", no "Main Menu" entry.
func open(from_title := false) -> void:
	_title.text = UiText.menu(17).strip_edges() if from_title else UiText.t("paused")
	_buttons[0].text = UiText.menu(21).strip_edges() if from_title else UiText.t("resume")
	_main_button.visible = not from_title
	_save_button.visible = not from_title
	_load_button.visible = Session.has_save()
	_close_slots()
	visible = true
	get_tree().paused = true
	_buttons[0].grab_focus()


func _resume() -> void:
	visible = false
	get_tree().paused = false
	resumed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("quit") or event.is_action_pressed("pause")):
		if _slots.visible:
			_close_slots()
		else:
			_resume()
		get_viewport().set_input_as_handled()


func _save() -> void:
	settings.save(SETTINGS_PATH)


func _quality_text() -> String:
	return UiText.msg("opt_quality", [UiText.msg("q_" + str(settings.get_value("video", "quality", "high")))])


func _cycle_quality() -> void:
	var q := str(settings.get_value("video", "quality", "high"))
	settings.set_value("video", "quality", QUALITIES[(QUALITIES.find(q) + 1) % QUALITIES.size()])
	_save()
	_buttons[3].text = _quality_text()


func _look_text() -> String:
	return UiText.msg("opt_look", [UiText.msg("look_classic" if settings.get_value("video", "classic", false) else "look_remaster")])


func _toggle_look() -> void:
	settings.set_value("video", "classic", not settings.get_value("video", "classic", false))
	_save()
	_buttons[4].text = _look_text()


func _music_text() -> String:
	return UiText.msg("opt_music", [int(settings.get_value("audio", "music", 80))])


func _cycle_music() -> void:
	var v := (int(settings.get_value("audio", "music", 80)) + 20) % 120
	settings.set_value("audio", "music", v)
	_save()
	_buttons[5].text = _music_text()
	apply_audio(settings)


const MOUSE_STEPS := [0.15, 0.25, 0.35, 0.5, 0.7, 1.0]


func _mouse_text() -> String:
	return UiText.msg("opt_mouse", [int(float(settings.get_value("input", "mouse", 0.35)) * 100)])


func _cycle_mouse() -> void:
	var cur := float(settings.get_value("input", "mouse", 0.35))
	var i := MOUSE_STEPS.find(cur)
	settings.set_value("input", "mouse", MOUSE_STEPS[(i + 1) % MOUSE_STEPS.size()])
	_save()
	GridPlayer.mouse_scale = float(settings.get_value("input", "mouse", 0.35))
	_buttons[7].text = _mouse_text()


func _combat_text() -> String:
	var heavy: bool = str(settings.get_value("game", "combat", "heavy")) == "heavy"
	return UiText.msg("opt_combat", [UiText.msg("combat_heavy" if heavy else "combat_classic")])


func _toggle_combat() -> void:
	settings.set_value("game", "combat", "classic" if str(settings.get_value("game", "combat", "heavy")) == "heavy" else "heavy")
	_save()
	_buttons[8].text = _combat_text()


const LANGUAGES := ["English", "Spanish", "French", "German", "Italian", "Dutch"]


func _language_text() -> String:
	var default_lang: String = {"es": "Spanish", "de": "German", "fr": "French", "it": "Italian", "nl": "Dutch"}.get(
			OS.get_locale_language(), "English")
	return UiText.msg("opt_language", [str(settings.get_value("game", "language", default_lang))])


func _cycle_language() -> void:
	var cur := str(settings.get_value("game", "language", "English"))
	settings.set_value("game", "language", LANGUAGES[(LANGUAGES.find(cur) + 1) % LANGUAGES.size()])
	_save()
	_buttons[6].text = _language_text()


static func apply_audio(c: ConfigFile) -> void:
	var i := AudioServer.get_bus_index("Music")
	if i >= 0:
		var v := int(c.get_value("audio", "music", 80))
		AudioServer.set_bus_mute(i, v == 0)
		AudioServer.set_bus_volume_db(i, linear_to_db(max(0.001, v / 100.0)) - 4.0)


## The HUD's wood-and-iron frame (tools/ui_frame.py); a flat dark box if the art is missing.
## The highlighted menu row: a dark bar with bronze end caps (gamedata/ui/ui_menu_bar.png, tools/icon_sheet.py --kit),
## its caps kept at their size and the middle stretched.
static func menu_bar_style() -> StyleBox:
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/ui_menu_bar.png").simplify_path()
	if not FileAccess.file_exists(path):
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.98, 0.8, 0.42, 0.1)
		f.set_corner_radius_all(3)
		return f
	var t := StyleBoxTexture.new()
	t.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	t.texture_margin_left = 40
	t.texture_margin_right = 40
	t.set_content_margin_all(4)
	return t


static func _wood_style() -> StyleBox:
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/wood_frame.png").simplify_path()
	if not FileAccess.file_exists(path):
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.06, 0.045, 0.03, 0.95)
		f.set_content_margin_all(28)
		return f
	var t := StyleBoxTexture.new()
	t.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	t.set_texture_margin_all(44)
	t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT  # the grain repeats, never smears
	t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.content_margin_left = 56
	t.content_margin_right = 56
	t.content_margin_top = 42
	t.content_margin_bottom = 42
	return t
