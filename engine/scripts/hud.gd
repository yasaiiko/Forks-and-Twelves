class_name Hud
extends CanvasLayer
## Single-screen HUD: bronze-framed vitals, compass, fading combat log and banners.
## Font: IM Fell English (SIL Open Font License, engine/fonts), the Fell types of 17th-century Oxford printing,
## for every text: fell_title.tres (spaced, heavier ink) for titles, fell_bold.tres for emphasis.

const BRONZE := Color(0.72, 0.55, 0.28)
const PARCHMENT := Color(0.96, 0.9, 0.76)

var title_font: Font
var text_font: Font
var bold_font: Font

var _root: Control
var _health_bar: ProgressBar
var _energy_bar: ProgressBar
var _health_label: Label
var _stats: Label
var _weapon: Label
var _wand_bar: ProgressBar
var _spell: Label
var _compass: Label
var _level: Label
var _log_box: VBoxContainer
var _banner: Label
var _sub: Label
var _hurt: ColorRect
var _dialog: PanelContainer
var _rune_lock: RuneLock
var _guide: Guide
var _level_end: LevelEnd
var _belt: ToolBelt
var _store: GayaStore
var _effects_label: Label
var _ds: DsHud
var _vitals: PanelContainer
## "Level N · XP a/b", set by Game before update_stats.
var progress_text := ""
var dialog_font: Font
## Returns {"name", "ratio"} for the monster in front, or {} (set by main to Game.target_info).
var target_provider: Callable
var _dialog_text: RichTextLabel
var _dialog_title: Label
var _dialog_queue: Array = []  # {text, who, style}
var _dialog_style := 0  # style of the line on screen
var _dialog_who: Label
var _dialog_icon: TextureRect
var _inventory: PanelContainer
var _inventory_text: Label


func _ready() -> void:
	title_font = load("res://fonts/fell_title.tres")
	text_font = load("res://fonts/IMFellEnglish-Regular.ttf")
	bold_font = load("res://fonts/fell_bold.tres")
	# Menus and labels use the dialog font (IM Fell English), as the story text does.
	dialog_font = load("res://fonts/IMFellEnglish-Regular.ttf")
	text_font = dialog_font
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font = text_font
	theme.default_font_size = 20
	theme.set_color("font_color", "Label", PARCHMENT)
	theme.set_color("font_shadow_color", "Label", Color(0.1, 0.05, 0.02, 0.85))
	theme.set_constant("shadow_offset_x", "Label", 2)
	theme.set_constant("shadow_offset_y", "Label", 2)
	_root.theme = theme
	add_child(_root)

	_hurt = ColorRect.new()
	_hurt.color = Color(0.55, 0, 0, 0)
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hurt)
	_root.add_child(_vignette())

	# Vitals panel, bottom left
	var panel := PanelContainer.new()
	_vitals = panel
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 24
	panel.offset_top = -196
	panel.offset_bottom = -24
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN  # grows upwards, never off the bottom of the screen
	panel.add_theme_stylebox_override("panel", _bar_frame())
	_root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	_health_label = _label("", title_font, 20)
	box.add_child(_health_label)
	_health_bar = _bar(Color(0.78, 0.1, 0.08), Color(0.35, 0.02, 0.02))
	box.add_child(_health_bar)
	_energy_bar = _bar(Color(0.35, 0.75, 0.3), Color(0.06, 0.18, 0.05))
	_energy_bar.custom_minimum_size.y = 10
	_energy_bar.value = 100
	box.add_child(_energy_bar)
	_wand_bar = _bar(Color(0.25, 0.5, 1.0), Color(0.04, 0.08, 0.25))
	_wand_bar.custom_minimum_size.y = 10
	box.add_child(_wand_bar)
	_weapon = _label("Sword", title_font, 18)
	_weapon.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	box.add_child(_weapon)
	_stats = _label("", bold_font, 18)
	_stats.add_theme_color_override("font_color", Color(0.98, 0.84, 0.48))
	box.add_child(_stats)

	# Compass and level name, top center
	_compass = _label("N", title_font, 30)
	_compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass.offset_top = 14
	_compass.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_compass.add_theme_color_override("font_color", BRONZE.lightened(0.3))
	_root.add_child(_compass)
	_level = _label("", title_font, 18)
	_level.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level.offset_top = 52
	_level.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.add_child(_level)

	# Combat log, bottom right
	_log_box = VBoxContainer.new()
	_log_box.anchor_left = 1.0
	_log_box.anchor_right = 1.0
	# Top right: the lower right belongs to the first-person weapon.
	_log_box.anchor_top = 0.0
	_log_box.anchor_bottom = 0.0
	_log_box.offset_left = -480
	_log_box.offset_right = -28
	_log_box.offset_top = 24
	_log_box.offset_bottom = 240
	_log_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_root.add_child(_log_box)

	# Dialog / message box, lower center
	_dialog = PanelContainer.new()
	_dialog.anchor_left = 0.5
	_dialog.anchor_right = 0.5
	_dialog.anchor_top = 1.0
	_dialog.anchor_bottom = 1.0
	_dialog.offset_left = -500
	_dialog.offset_right = 500
	_dialog.offset_top = -330
	_dialog.offset_bottom = -230
	_dialog.grow_vertical = Control.GROW_DIRECTION_BEGIN  # long texts grow upward, never over the HUD
	_dialog.add_theme_stylebox_override("panel", _parchment())
	_dialog.visible = false
	_root.add_child(_dialog)

	# DS top-screen HUD: heart, shield, wand box, enemy bar (original art); the old bars stay as a fallback.
	_ds = DsHud.new()
	_ds.number_font = title_font
	_ds.name_font = dialog_font
	_root.add_child(_ds)
	if _ds.has_art():
		for c in [_health_label, _health_bar, _energy_bar, _wand_bar]:
			c.visible = false
		_vitals.offset_top = -118  # only the weapon / spell and counters lines remain (+ the wood frame)
		_vitals.offset_bottom = -12

	_rune_lock = RuneLock.new()
	_rune_lock.title_font = title_font
	_rune_lock.text_font = text_font
	_root.add_child(_rune_lock)

	_store = GayaStore.new()
	_store.title_font = title_font
	_store.text_font = dialog_font
	_root.add_child(_store)

	_guide = Guide.new()
	_guide.title_font = title_font
	_guide.text_font = text_font
	_belt = ToolBelt.new()
	_belt.title_font = title_font
	_belt.text_font = text_font
	_root.add_child(_belt)
	_root.add_child(_guide)
	_level_end = LevelEnd.new()
	_level_end.title_font = title_font
	_level_end.text_font = text_font
	_root.add_child(_level_end)

	# Active effects, right side (the original lists them at the right of the top screen).
	_effects_label = _label("", text_font, 17)
	_effects_label.anchor_left = 1.0
	_effects_label.anchor_right = 1.0
	_effects_label.anchor_top = 0.5
	_effects_label.anchor_bottom = 0.5
	_effects_label.offset_left = -330
	_effects_label.offset_right = -24
	_effects_label.offset_top = -120
	_effects_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_effects_label.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
	_effects_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_effects_label.add_theme_constant_override("outline_size", 4)
	_root.add_child(_effects_label)
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 18)
	_dialog.add_child(drow)
	# Ellon beside your party's lines (the DS's blue box shows the wand).
	_dialog_icon = TextureRect.new()
	_dialog_icon.custom_minimum_size = Vector2(64, 64)
	_dialog_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_dialog_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dialog_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var wand_path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/wand_box_hd.png").simplify_path()
	if FileAccess.file_exists(wand_path):
		_dialog_icon.texture = ImageTexture.create_from_image(Image.load_from_file(wand_path))
	_dialog_icon.visible = false
	drow.add_child(_dialog_icon)
	var dbox := VBoxContainer.new()
	dbox.add_theme_constant_override("separation", 6)
	dbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drow.add_child(dbox)
	_dialog_title = _label("", title_font, 24)
	_dialog_title.add_theme_color_override("font_color", Color(0.45, 0.09, 0.05))  # rubric red, like old books
	dbox.add_child(_dialog_title)
	# Who speaks: a name above the box, like the DS's speech-bubble header.
	_dialog_who = _label("", title_font, 22)
	_dialog_who.add_theme_color_override("font_color", Color(0.98, 0.85, 0.5))
	_dialog_who.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02))
	_dialog_who.add_theme_constant_override("outline_size", 6)
	_dialog_who.visible = false
	dbox.add_child(_dialog_who)
	dbox.move_child(_dialog_who, 0)
	# Story text in IM Fell English (OFL): old-book look that suits the game, still readable.
	# Rich text so rune clues show the lock's own rune images inline.
	_dialog_text = RichTextLabel.new()
	_dialog_text.bbcode_enabled = true
	_dialog_text.fit_content = true
	_dialog_text.scroll_active = false
	_dialog_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_text.add_theme_font_override("normal_font", load("res://fonts/IMFellEnglish-Regular.ttf"))
	_dialog_text.add_theme_font_size_override("normal_font_size", 27)
	_dialog_text.add_theme_color_override("default_color", Color(0.17, 0.1, 0.05))  # iron-gall ink on parchment
	dbox.add_child(_dialog_text)

	# Inventory panel, right side
	_inventory = PanelContainer.new()
	_inventory.anchor_left = 1.0
	_inventory.anchor_right = 1.0
	_inventory.offset_left = -420
	_inventory.offset_right = -24
	_inventory.offset_top = 90
	_inventory.offset_bottom = 520
	_inventory.add_theme_stylebox_override("panel", _frame())
	_inventory.visible = false
	_root.add_child(_inventory)
	_inventory_text = _label("", text_font, 22)
	_inventory_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inventory.add_child(_inventory_text)

	_banner = _label("", title_font, 72)
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	_banner.visible = false
	_root.add_child(_banner)
	_sub = _label("", text_font, 26)
	_sub.set_anchors_preset(Control.PRESET_CENTER)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sub.offset_top = 70
	_sub.visible = false
	_root.add_child(_sub)


## Dialog text; rune characters (ScriptVM.clean: ᚠ ᚢ ᚦ ᚨ for codes 1-4) become the lock's own rune images.
func _set_dialog_text(text: String) -> void:
	var runes := ["\u16a0", "\u16a2", "\u16a6", "\u16a8"]
	var tex := RuneLock.rune_textures()
	_dialog_text.clear()
	_dialog_text.push_customfx(_fade_fx, {})
	var chunk := ""
	for ch in text:
		var r := runes.find(ch)
		if r >= 0 and tex.size() == 4:
			_dialog_text.add_text(chunk)
			chunk = ""
			_dialog_text.add_image(tex[r], 34, 34)
		else:
			chunk += ch
	_dialog_text.add_text(chunk)
	_dialog_text.pop()


func _label(text: String, font: Font, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


var _wood: Texture2D = null


## Panels share the wood-and-iron frame of the wand box (gamedata/ui/wood_frame.png, 9-slice, 44 px margins).
func _frame() -> StyleBox:
	if _wood == null:
		var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/wood_frame.png").simplify_path()
		if FileAccess.file_exists(path):
			_wood = ImageTexture.create_from_image(Image.load_from_file(path))
	if _wood:
		var t := StyleBoxTexture.new()
		t.texture = _wood
		t.set_texture_margin_all(44)
		t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		# Text clears the wood and the iron corners: wider on the sides, where the brackets are.
		t.content_margin_left = 46
		t.content_margin_right = 46
		t.content_margin_top = 34
		t.content_margin_bottom = 34
		return t
	return _flat_frame()


## Wide, low panels (the info bar): an iron-banded plank whose middle tiles (tools/ui_frame.py, wood_bar.png).
func _bar_frame() -> StyleBox:
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/wood_bar.png").simplify_path()
	if not FileAccess.file_exists(path):
		return _frame()
	var t := StyleBoxTexture.new()
	t.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	t.texture_margin_left = 28  # = BAR_MARGIN in tools/ui_frame.py
	t.texture_margin_right = 28
	t.texture_margin_top = 16
	t.texture_margin_bottom = 16
	t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.content_margin_left = 44
	t.content_margin_right = 44
	t.content_margin_top = 22
	t.content_margin_bottom = 22
	return t


var _boxes := {}


## Dialog box by style: parchment for tutorials and notes, wispy dark cloth for characters, night-blue for your party.
func _dialog_box(style: int) -> StyleBox:
	var file: String = {1: "party_frame", 6: "npc_frame"}.get(style, "")
	if file == "":
		return _parchment()
	if _boxes.has(file):
		return _boxes[file]
	# Spoken lines: the dark iron-and-oak dialog frame (tools/ui_compose.py), cool for your party (you and
	# Ellon, the DS's blue box), warm for other characters. The older wisp frames are the fallback.
	var framed := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/ui_dialog_box.png").simplify_path()
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/%s.png" % file).simplify_path()
	var own := FileAccess.file_exists(framed)
	if own:
		path = framed
	elif not FileAccess.file_exists(path):
		return _parchment()
	var t := StyleBoxTexture.new()
	t.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	t.set_texture_margin_all(36 if own else 48)
	if own:
		t.modulate_color = Color(0.86, 0.92, 1.12) if style == 1 else Color(1.06, 0.98, 0.9)
	t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.content_margin_left = 52
	t.content_margin_right = 52
	t.content_margin_top = 34
	t.content_margin_bottom = 34
	_boxes[file] = t
	return t


var _parch: Texture2D = null


## Dialogs and notes: aged parchment (gamedata/ui/parchment.png). The middle and edges tile instead of
## stretching, so a wide box keeps the paper's grain at its real size.
func _parchment() -> StyleBox:
	if _parch == null:
		var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui/parchment.png").simplify_path()
		if FileAccess.file_exists(path):
			_parch = ImageTexture.create_from_image(Image.load_from_file(path))
	if _parch == null:
		return _frame()
	var t := StyleBoxTexture.new()
	t.texture = _parch
	t.set_texture_margin_all(48)
	t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	t.content_margin_left = 54
	t.content_margin_right = 54
	t.content_margin_top = 40
	t.content_margin_bottom = 40
	return t


func _flat_frame() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.045, 0.03, 0.82)
	s.border_color = BRONZE
	s.set_border_width_all(2)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(14)
	s.shadow_color = Color(0, 0, 0, 0.6)
	s.shadow_size = 8
	return s


func _bar(fill_color: Color, back_color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(360, 20)
	b.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(3)
	fill.border_color = fill_color.lightened(0.35)
	fill.border_width_top = 2
	var back := StyleBoxFlat.new()
	back.bg_color = back_color
	back.set_corner_radius_all(3)
	back.border_color = BRONZE.darkened(0.3)
	back.set_border_width_all(1)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", back)
	return b


func _vignette() -> TextureRect:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.55)])
	g.offsets = PackedFloat32Array([0.55, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.05, 1.05)
	var r := TextureRect.new()
	r.texture = tex
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func update_stats(health: int, max_health: int, gold: int, potions: int, large: int, kills: int, alive: int) -> void:
	_ds.health = health
	_ds.max_health = max_health
	_health_bar.max_value = max_health
	_health_bar.value = health
	_health_label.text = "%s  %d / %d" % [UiText.t("health", "Health"), health, max_health]
	_stats.text = "%s %d   ·   %s %d + %d   ·   %s %d   ·   %s %d" % [UiText.t("gold", "Gold"), gold,
			UiText.t("potions", "Potions"), potions, large, UiText.t("kills"), kills, UiText.t("foes"), alive]
	if progress_text != "":
		_stats.text = progress_text + "   ·   " + _stats.text
	_fit_vitals.call_deferred()


## The vitals panel follows its text: wider when the line grows, narrower when it shrinks, so the words always
## sit inside the wood frame (a Control only grows on its own, and only after layout).
func _fit_vitals() -> void:
	if _vitals == null:
		return
	var w := _vitals.get_combined_minimum_size().x
	_vitals.offset_right = _vitals.offset_left + w


func set_focus(value: int) -> void:
	_ds.focus = value


## Second bar: stamina (green). The wand energy bar arrives with spells.
func set_stamina(value: int, max_value: int) -> void:
	_ds.stamina = value
	_ds.stamina_max = max_value
	_energy_bar.max_value = max_value
	_energy_bar.value = value


func set_armor(durability: int, max_durability: int) -> void:
	_ds.armor = durability
	_ds.armor_max = max_durability


func set_wand(energy: int, max_energy: int, spell_name: String) -> void:
	_ds.wand = energy
	_ds.wand_max = max_energy
	_wand_bar.max_value = max_energy
	_wand_bar.value = energy
	_wand_spell = spell_name


var _wand_spell := ""


func set_weapon(weapon_name: String, ammo: int) -> void:
	if _weapon == null:
		return
	_weapon.text = UiText.item(weapon_name) + (("  (%d)" % ammo) if ammo >= 0 else "") + \
			(("   ·   Ellon: %s" % _wand_spell) if _wand_spell != "" else "")
	_fit_vitals.call_deferred()


func set_facing(facing: int) -> void:
	_compass.text = ["N", "E", "S", "W"][facing]


func set_level_name(text: String) -> void:
	_level.text = text


func log_message(text: String) -> void:
	var l := _label(text, text_font, 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_box.add_child(l)
	while _log_box.get_child_count() > 6:
		var old := _log_box.get_child(0)
		_log_box.remove_child(old)
		old.queue_free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)


## Dialogs queue up; the player advances them (Enter / A / Space). Movement waits while one is open.
## A spoken or written line. style (the DS's): 1 your party (you, Ellon), 2 tutorial, 3 note, 6 another character,
## 4 silent. Each has its box and its original sound; `who` is shown above the box.
func show_dialog(who: String, text: String, style: int = 2) -> void:
	_dialog_queue.append({"text": text, "who": who, "style": style})
	if not _dialog.visible:
		_next_dialog()


## A line of your party (you and Ellon, dialog style 1) is on screen: the viewmodel raises the wand.
func party_speaking() -> bool:
	return _dialog.visible and _dialog_style == 1


func dialog_open() -> bool:
	return _dialog.visible or _rune_lock.visible or _guide.visible or _level_end.visible or _belt.visible or _store.visible or _script_waits > 0


## Paused script blocks (script_vm.gd): run `then` once every queued line has been read.
var _after_dialogs: Array[Callable] = []
var _script_waits := 0  # script blocks waiting on a timer: the player stays put meanwhile (a cutscene)


func after_dialogs(then: Callable) -> void:
	_after_dialogs.append(then)


func after_seconds(seconds: float, then: Callable) -> void:
	_script_waits += 1
	get_tree().create_timer(seconds).timeout.connect(func():
		_script_waits -= 1
		then.call())


## Gaya's store opens once her greeting has been read.
func open_store(game) -> void:
	while _dialog.visible:
		await get_tree().process_frame
	_store.open(game)


## The tutorial pages: after the intro, and with F1.
func show_guide(game) -> void:
	_guide.board = _belt._style("wood_frame", Vector4(44, 44, 44, 44), 0, true)
	_guide.paper = _belt._style("parchment", Vector4(48, 48, 48, 48), 0, true)
	_guide.sound = func(role: String): if game.audio: game.audio.play(role)
	_guide.open(GuideText.pages(game.techniques.hero, UiText.language == "Spanish", game.heavy_combat))


## "Prison Completed!"; returns when the player goes on.
func show_level_end(title: String, rows: Array, game) -> void:
	_level_end.board = _belt._style("wood_frame", Vector4(44, 44, 44, 44), 0, true)
	_level_end.paper = _belt._style("parchment", Vector4(48, 48, 48, 48), 0, true)
	_level_end.sound = func(role: String): if game.audio: game.audio.play(role)
	_level_end.open(title, rows)
	await _level_end.closed


## J: the belt open at the scrolls.
func toggle_scrolls(game) -> void:
	var was := _belt.visible
	toggle_tool_belt(game)
	if not was:
		_belt.show_scrolls()


## Tool belt (I / Tab): items by tab; using one goes through game.use_item.
func toggle_tool_belt(game) -> void:
	if _belt.visible:
		_belt.close()
		return
	if not _belt.use_requested.is_connected(game.use_item):
		_belt.use_requested.connect(game.use_item)
	_belt.open(game)


func update_effects(listing: Array) -> void:
	var lines: Array[String] = []
	for e in listing:
		lines.append("%s  %d" % [UiText.effect(str(e["name"])), int(e["turns"])])
	_effects_label.text = "\n".join(lines)


## EV_PASSWORD: ask for a rune code; `done` gets true when it is right.
## Ellon's short remark in a bubble beside the wand (Game._wand_react).
func wand_quip(text: String) -> void:
	if _ds:
		_ds.wand_quip(text)
		var audio = get_tree().current_scene.get_node_or_null("Audio") if get_tree().current_scene else null
		if audio:
			audio.play("dialog_party")


func open_rune_lock(code: String, done: Callable) -> void:
	_rune_lock.open(code)
	var ok: bool = await _rune_lock.finished
	done.call(ok)


const FadeInFx := preload("res://scripts/fade_in_fx.gd")
var _fade_fx := FadeInFx.new()
var _reveal_tween: Tween


## First press while the words are still appearing shows them all; the next one moves on.
func advance_dialog() -> void:
	if _reveal_tween and _reveal_tween.is_running():
		_reveal_tween.kill()
		_fade_fx.reveal = 1.0e9
		return
	_next_dialog()


func _next_dialog() -> void:
	if _dialog_queue.is_empty():
		_dialog.visible = false
		if not _after_dialogs.is_empty():
			var waiting := _after_dialogs.duplicate()
			_after_dialogs.clear()
			for f in waiting:
				f.call()
		var a = get_tree().current_scene.get_node_or_null("Audio") if get_tree().current_scene else null
		if a:
			a.stop_voice()
		return
	var more := _dialog_queue.size() > 1
	var line: Dictionary = _dialog_queue.pop_front()
	var text: String = str(line["text"]).strip_edges()
	var style := int(line["style"])
	_dialog_style = style
	var who := str(line["who"])
	var audio = get_tree().current_scene.get_node_or_null("Audio") if get_tree().current_scene else null
	var spoken := 0.0
	if audio:
		spoken = audio.play_voice(text, UiText.language)
		var cue := {1: "dialog_party", 2: "dialog_tutorial", 3: "dialog_npc", 6: "dialog_npc"}
		if cue.has(style):
			audio.play(cue[style])
	if style == 1:
		_ds.ellon_talk(3.0)
	_dialog.add_theme_stylebox_override("panel", _dialog_box(style))
	var spoken_line := style in [1, 6]
	_dialog_text.add_theme_color_override("default_color", Color(0.93, 0.9, 0.82) if spoken_line else Color(0.17, 0.1, 0.05))
	_dialog_who.text = who
	_dialog_who.visible = who != ""
	_dialog_icon.visible = style == 1 and _dialog_icon.texture != null
	# A first line in capitals is a heading (INTRODUCTION, MAGIC MAP...): shown as a gold title.
	var first := text.get_slice("\n", 0)
	if text.contains("\n") and first.length() < 48 and first == first.to_upper():
		_dialog_title.text = first
		_dialog_title.visible = true
		text = text.substr(first.length() + 1).strip_edges()
	else:
		_dialog_title.visible = false
	_set_dialog_text(text + ("   ▸" if more else ""))
	_dialog.visible = true
	_dialog.modulate.a = 0.0
	create_tween().tween_property(_dialog, "modulate:a", 1.0, 0.25)
	# The words surface with the voice (its length paces them); unvoiced lines at a calm reading pace.
	var total := float(text.length()) + _fade_fx.soft
	var seconds := spoken * 0.92 if spoken > 0.0 else text.length() / 45.0  # letter by letter, as on the DS
	if _reveal_tween:
		_reveal_tween.kill()
	_fade_fx.reveal = 0.0
	_reveal_tween = create_tween()
	_reveal_tween.tween_property(_fade_fx, "reveal", total, seconds)


func hide_dialog() -> void:
	_dialog_queue.clear()
	_dialog.visible = false


func toggle_inventory(items: Dictionary, gold: int, potions: int, large: int) -> void:
	_inventory.visible = not _inventory.visible
	if not _inventory.visible:
		return
	var lines: Array[String] = ["INVENTORY", "", "Gold: %d" % gold, "Health potions: %d" % potions,
			"Large health potions: %d" % large, ""]
	var names := items.keys()
	names.sort()
	for n in names:
		lines.append("%s%s" % [n, (" x%d" % items[n]) if items[n] > 1 else ""])
	if names.is_empty():
		lines.append("(nothing else yet)")
	_inventory_text.text = "\n".join(lines)


func flash_hurt() -> void:
	_hurt.color.a = 0.35
	create_tween().tween_property(_hurt, "color:a", 0.0, 0.4)


var _banner_tween: Tween


## Big centred message. With `seconds` > 0 it fades away by itself (level up, level cleared); 0 keeps it (death).
func show_banner(title: String, subtitle: String, seconds := 0.0) -> void:
	_banner.text = title
	_sub.text = subtitle
	_banner.visible = true
	_sub.visible = true
	_banner.modulate.a = 0.0
	_sub.modulate.a = 1.0
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.8)
	if seconds > 0.0:
		_banner_tween.tween_interval(seconds)
		_banner_tween.tween_property(_banner, "modulate:a", 0.0, 1.0)
		_banner_tween.parallel().tween_property(_sub, "modulate:a", 0.0, 1.0)
		_banner_tween.tween_callback(func():
			_banner.visible = false
			_sub.visible = false)
