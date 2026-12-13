class_name Hud
extends CanvasLayer
## Single-screen HUD: health bar, gold, potions, kills, message log and banners.

var _health_bar: ProgressBar
var _health_label: Label
var _stats: Label
var _log: Label
var _banner: Label
var _sub: Label
var _lines: Array[String] = []
var _hurt: ColorRect


func _ready() -> void:
	var font_size := 22
	_hurt = ColorRect.new()
	_hurt.color = Color(0.6, 0, 0, 0)
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hurt)

	var panel := PanelContainer.new()
	panel.position = Vector2(20, 0)
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_top = -110
	panel.offset_bottom = -20
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.04, 0.03, 0.72)
	style.border_color = Color(0.55, 0.42, 0.2)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	_health_label = Label.new()
	_health_label.add_theme_font_size_override("font_size", font_size)
	box.add_child(_health_label)
	_health_bar = ProgressBar.new()
	_health_bar.custom_minimum_size = Vector2(320, 18)
	_health_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.75, 0.12, 0.1)
	_health_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(_health_bar)
	_stats = Label.new()
	_stats.add_theme_font_size_override("font_size", 18)
	_stats.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	box.add_child(_stats)

	_log = Label.new()
	_log.anchor_left = 1.0
	_log.anchor_right = 1.0
	_log.anchor_top = 1.0
	_log.anchor_bottom = 1.0
	_log.offset_left = -520
	_log.offset_right = -20
	_log.offset_top = -150
	_log.offset_bottom = -20
	_log.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log.add_theme_font_size_override("font_size", 18)
	_log.add_theme_color_override("font_shadow_color", Color.BLACK)
	add_child(_log)

	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 64)
	_banner.add_theme_color_override("font_color", Color(0.95, 0.8, 0.4))
	_banner.add_theme_color_override("font_shadow_color", Color.BLACK)
	_banner.visible = false
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_banner)
	_sub = Label.new()
	_sub.set_anchors_preset(Control.PRESET_CENTER)
	_sub.position.y += 60
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 24)
	_sub.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sub.visible = false
	add_child(_sub)


func update_stats(health: int, max_health: int, gold: int, potions: int, large: int, kills: int, alive: int) -> void:
	_health_bar.max_value = max_health
	_health_bar.value = health
	_health_label.text = "Health  %d / %d" % [health, max_health]
	_stats.text = "Gold %d    Potions %d (+%d large)    Kills %d    Monsters left %d" % [gold, potions, large, kills, alive]


func log_message(text: String) -> void:
	_lines.append(text)
	if _lines.size() > 5:
		_lines.pop_front()
	_log.text = "\n".join(_lines)


func flash_hurt() -> void:
	_hurt.color.a = 0.35
	create_tween().tween_property(_hurt, "color:a", 0.0, 0.4)


func show_banner(title: String, subtitle: String) -> void:
	_banner.text = title
	_sub.text = subtitle
	_banner.visible = true
	_sub.visible = true
