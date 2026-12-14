class_name DsHud
extends Control
## The DS top-screen HUD with the original art (tools/ui_assets.py): the red heart with the health number and the
## armor shield with its durability on the right, the wand Ellon's face in its gold frame on the left (the eye opens
## while Ellon speaks), and the name plate with the health bar of the monster in front at the top.

var number_font: Font
var name_font: Font
var health := 100
var max_health := 100
var armor := 0
var armor_max := 0
var stamina := 100
var stamina_max := 100
var wand := 100
var wand_max := 100
var target_name := ""
var target_ratio := 0.0
var _talk := 0.0
var _pulse := 0.0
var _tex := {}

const PIECES := ["heart_fill", "heart_outline", "shield", "wand_frame", "enemy_bar", "name_plate", "wand_box",
		"wood_frame"]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path()
	for name in PIECES:
		for file in [name + "_hd.png", name + ".png"]:
			var path: String = dir.path_join(file)
			if FileAccess.file_exists(path):
				var img := Image.load_from_file(path)
				img.generate_mipmaps()
				_tex[name] = ImageTexture.create_from_image(img)
				break


func has_art() -> bool:
	return _tex.has("heart_fill") and _tex.has("shield")


## Ellon speaks: the eye opens for a while.
func ellon_talk(seconds: float = 3.0) -> void:
	_talk = max(_talk, seconds)


func _process(delta: float) -> void:
	var hud = get_parent().get_parent() if get_parent() else null
	if hud and "target_provider" in hud and hud.target_provider.is_valid():
		var t: Dictionary = hud.target_provider.call()
		target_name = str(t.get("name", ""))
		target_ratio = float(t.get("ratio", 0.0))
	_talk = max(0.0, _talk - delta)
	_pulse += delta
	queue_redraw()


func _text(font: Font, pos: Vector2, text: String, size: int, color: Color, width: float = -1.0,
		align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	draw_string_outline(font, pos, text, align, width, size, 6, Color(0, 0, 0, 0.9))
	draw_string(font, pos, text, align, width, size, color)


func _draw() -> void:
	if not has_art():
		return
	var view := get_viewport_rect().size
	var u := view.y / 720.0  # layout unit: 1 at 720p
	var nf: Font = number_font if number_font else ThemeDB.fallback_font
	var tf: Font = name_font if name_font else nf
	# Heart (health) and shield (armor), right edge like the DS top screen.
	var heart := Rect2(Vector2(view.x - 118 * u, view.y * 0.52), Vector2(96, 96) * u)
	var low: bool = float(health) / maxi(1, max_health) < 0.25
	var beat := 1.0 + (0.06 * sin(_pulse * 9.0) if low else 0.0)
	var hr := Rect2(heart.get_center() - heart.size * beat / 2.0, heart.size * beat)
	draw_texture_rect(_tex["heart_fill"], hr, false, Color(0.86, 0.1, 0.08))
	if _tex.has("heart_outline"):
		draw_texture_rect(_tex["heart_outline"], hr, false)
	_text(nf, Vector2(hr.position.x, hr.get_center().y + 11 * u), str(health), int(34 * u), Color.WHITE, hr.size.x)
	var shield := Rect2(Vector2(view.x - 106 * u, heart.end.y + 6 * u), Vector2(72, 80) * u)
	var worn := armor > 0
	draw_texture_rect(_tex["shield"], shield, false, Color.WHITE if worn else Color(0.45, 0.45, 0.45))
	_text(nf, Vector2(shield.position.x, shield.get_center().y + 10 * u), str(armor), int(28 * u),
			Color.WHITE if armor > 10 or armor_max == 0 else Color(1.0, 0.45, 0.35), shield.size.x)
	# Stamina (PC addition): a thin green bar under the shield.
	var sb := Rect2(Vector2(view.x - 112 * u, shield.end.y + 10 * u), Vector2(84 * u, 7 * u))
	draw_rect(sb, Color(0.05, 0.12, 0.04, 0.8))
	draw_rect(Rect2(sb.position, Vector2(sb.size.x * float(stamina) / max(1, stamina_max), sb.size.y)),
			Color(0.4, 0.8, 0.3))
	# Ellon, the golden wand, in a box of old dark wood with forged iron corners (tools/ui_frame.py); it glows
	# and sways while it speaks. The energy gauge hangs below in an iron rail.
	var frame := Rect2(Vector2(16 * u, view.y * 0.5 - 8 * u), Vector2(120, 120) * u)
	if _tex.has("wood_frame"):
		draw_texture_rect(_tex["wood_frame"], frame, false)
	else:
		draw_texture_rect(_tex["wand_frame"], frame, false)
	if _tex.has("wand_box"):
		var inner := Rect2(frame.position + frame.size * 0.2, frame.size * 0.6)
		var glow := 1.0
		if _talk > 0.0:
			glow = 1.25 + 0.25 * sin(_pulse * 10.0)
			inner.position.y += sin(_pulse * 7.0) * 2.0 * u
		draw_texture_rect(_tex["wand_box"], inner, false, Color(glow, glow, glow * 0.9))
	var wb := Rect2(Vector2(frame.position.x + 14 * u, frame.end.y + 2 * u), Vector2(frame.size.x - 28 * u, 9 * u))
	draw_rect(wb.grow(2.0 * u), Color(0.08, 0.075, 0.07, 0.95))
	draw_rect(wb.grow(2.0 * u), Color(0.42, 0.4, 0.37), false, 1.0 * u)
	draw_rect(wb, Color(0.03, 0.04, 0.1, 0.95))
	draw_rect(Rect2(wb.position, Vector2(wb.size.x * float(wand) / max(1, wand_max), wb.size.y)),
			Color(0.3, 0.55, 1.0))
	draw_rect(Rect2(wb.position, Vector2(wb.size.x * float(wand) / max(1, wand_max), wb.size.y * 0.35)),
			Color(0.6, 0.8, 1.0, 0.5))
	# Monster in front: name plate and health bar, top left like the DS.
	if target_name != "":
		var plate := Rect2(Vector2(view.x * 0.5 - 220 * u, 96 * u), Vector2(440, 40) * u)
		if _tex.has("name_plate"):
			draw_texture_rect(_tex["name_plate"], plate, false, Color(1, 1, 1, 0.92))
		_text(tf, Vector2(plate.position.x, plate.position.y + 28 * u), target_name, int(22 * u),
				Color(0.98, 0.93, 0.8), plate.size.x)
		var bar := Rect2(Vector2(plate.position.x + 40 * u, plate.end.y + 2 * u), Vector2(360, 26) * u)
		draw_rect(bar.grow(-4 * u), Color(0.05, 0.03, 0.02, 0.85))
		if _tex.has("enemy_bar"):
			var tex: Texture2D = _tex["enemy_bar"]
			var frac := clampf(target_ratio, 0.0, 1.0)
			# The fill runs from the gold cap (left 18 % of the art) to the right.
			var cap := 0.18
			var src := Rect2(Vector2.ZERO, Vector2(tex.get_width() * (cap + (1.0 - cap) * frac), tex.get_height()))
			var dst := Rect2(bar.position, Vector2(bar.size.x * (cap + (1.0 - cap) * frac), bar.size.y))
			draw_texture_rect_region(tex, dst, src)
