class_name PauseMenu
extends CanvasLayer
## Esc / Start: pause menu with PC settings. Settings persist in user://settings.cfg and apply on reload.

signal resumed
signal quit_to_title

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
	var title := Label.new()
	_title = title
	title.text = UiText.t("paused")
	title.add_theme_font_override("font", load("res://fonts/Cinzel.ttf"))
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.45))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(title)
	_add(UiText.t("resume"), _resume)
	_add(_quality_text(), _cycle_quality)
	_add(_look_text(), _toggle_look)
	_add(_music_text(), _cycle_music)
	_add(_language_text(), _cycle_language)
	_add(_mouse_text(), _cycle_mouse)
	_add(UiText.menu(48).strip_edges(), func(): quit_to_title.emit())  # "Main Menu"
	_add(UiText.t("exit", "Quit game"), func(): get_tree().quit())
	visible = false


func _add(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 48)
	b.add_theme_font_override("font", load("res://fonts/AlegreyaSans-Bold.ttf"))
	b.add_theme_font_size_override("font_size", 24)
	# Words on the wood, like the main menu: no grey Godot buttons. Gold when hovered or focused.
	var none := StyleBoxEmpty.new()
	var lit := StyleBoxFlat.new()
	lit.bg_color = Color(0.98, 0.8, 0.42, 0.1)
	lit.set_corner_radius_all(3)
	for st in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, none)
	b.add_theme_stylebox_override("hover", lit)
	b.add_theme_stylebox_override("focus", lit)
	b.add_theme_color_override("font_color", Color(0.93, 0.88, 0.76))
	b.add_theme_color_override("font_hover_color", Color(0.98, 0.8, 0.42))
	b.add_theme_color_override("font_focus_color", Color(0.98, 0.8, 0.42))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.9, 0.6))
	b.pressed.connect(cb)
	_box.add_child(b)
	_buttons.append(b)


var _title: Label


## From the main menu it is the Options screen: titled so, "Back" instead of "Resume", no "Main Menu" entry.
func open(from_title := false) -> void:
	_title.text = UiText.menu(17).strip_edges() if from_title else UiText.t("paused")
	_buttons[0].text = UiText.menu(21).strip_edges() if from_title else UiText.t("resume")
	_buttons[6].visible = not from_title
	visible = true
	get_tree().paused = true
	_buttons[0].grab_focus()


func _resume() -> void:
	visible = false
	get_tree().paused = false
	resumed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("quit") or event.is_action_pressed("pause")):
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
	_buttons[1].text = _quality_text()


func _look_text() -> String:
	return UiText.msg("opt_look", [UiText.msg("look_classic" if settings.get_value("video", "classic", false) else "look_remaster")])


func _toggle_look() -> void:
	settings.set_value("video", "classic", not settings.get_value("video", "classic", false))
	_save()
	_buttons[2].text = _look_text()


func _music_text() -> String:
	return UiText.msg("opt_music", [int(settings.get_value("audio", "music", 80))])


func _cycle_music() -> void:
	var v := (int(settings.get_value("audio", "music", 80)) + 20) % 120
	settings.set_value("audio", "music", v)
	_save()
	_buttons[3].text = _music_text()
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
	_buttons[5].text = _mouse_text()


const LANGUAGES := ["English", "Spanish", "French", "German", "Italian", "Dutch"]


func _language_text() -> String:
	var default_lang: String = {"es": "Spanish", "de": "German", "fr": "French", "it": "Italian", "nl": "Dutch"}.get(
			OS.get_locale_language(), "English")
	return UiText.msg("opt_language", [str(settings.get_value("game", "language", default_lang))])


func _cycle_language() -> void:
	var cur := str(settings.get_value("game", "language", "English"))
	settings.set_value("game", "language", LANGUAGES[(LANGUAGES.find(cur) + 1) % LANGUAGES.size()])
	_save()
	_buttons[4].text = _language_text()


static func apply_audio(c: ConfigFile) -> void:
	var i := AudioServer.get_bus_index("Music")
	if i >= 0:
		var v := int(c.get_value("audio", "music", 80))
		AudioServer.set_bus_mute(i, v == 0)
		AudioServer.set_bus_volume_db(i, linear_to_db(max(0.001, v / 100.0)) - 4.0)


## The HUD's wood-and-iron frame (tools/ui_frame.py); a flat dark box if the art is missing.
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
	t.content_margin_left = 56
	t.content_margin_right = 56
	t.content_margin_top = 42
	t.content_margin_bottom = 42
	return t
