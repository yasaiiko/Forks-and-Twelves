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
var focus := -1  # the class technique: 50 pays for one use; below 0 not shown
var target_name := ""
var target_ratio := 0.0
var target_posture := -1.0  # heavy combat: 0 steady .. 1 broken; below 0 not shown
var target_broken := false
var _talk := 0.0
var _quip := ""  # Ellon's quick remark, shown in a small bubble beside the frame ("Eww...", "Splat!")
var _quip_time := 0.0
var _pulse := 0.0
var _tex := {}

const PIECES := ["heart_fill", "heart_outline", "shield", "wand_frame", "enemy_bar", "name_plate", "wand_box",
		"wood_frame", "ui_wand_box", "ui_enemy_box", "ui_gauge", "ui_heart_full", "ui_heart_empty", "ui_shield",
		"wand_box_glow_1", "wand_box_glow_2", "wand_box_glow_3"]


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


## Ellon's short reaction to what just happened (wand chats from the ROM): a bubble beside the frame for a moment.
func wand_quip(text: String, seconds: float = 1.8) -> void:
	_quip = text
	_quip_time = seconds
	ellon_talk(seconds * 0.8)


func _draw_wand_quip(frame: Rect2, u: float) -> void:
	if _quip_time <= 0.0 or _quip == "":
		return
	var font: Font = name_font if name_font else number_font
	if font == null:
		return
	var size := int(22 * u)
	var ts := font.get_string_size(_quip, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var a: float = clamp(_quip_time / 0.3, 0.0, 1.0)
	var box := Rect2(Vector2(frame.end.x + 6 * u, frame.position.y + 10 * u), ts + Vector2(20, 12) * u)
	# A little speech bubble of dark wood and parchment-gold, with a tail pointing at the wand.
	draw_colored_polygon(PackedVector2Array([box.position + Vector2(0, 10 * u), box.position + Vector2(-10 * u, 18 * u),
			box.position + Vector2(0, 22 * u)]), Color(0.16, 0.1, 0.05, 0.92 * a))
	draw_rect(box, Color(0.16, 0.1, 0.05, 0.92 * a))
	draw_rect(box, Color(0.75, 0.6, 0.3, a), false, 1.5 * u)
	draw_string(font, box.position + Vector2(10 * u, 6 * u + font.get_ascent(size)), _quip, HORIZONTAL_ALIGNMENT_LEFT,
			-1, size, Color(0.98, 0.9, 0.65, a))


var _gauge_box: StyleBoxTexture


## The iron sleeve around a thin bar (gamedata/ui/ui_gauge.png): its bronze end caps keep their shape, the
## middle stretches.
func _gauge(bar: Rect2, u: float) -> void:
	if not _tex.has("ui_gauge"):
		return
	if _gauge_box == null:
		_gauge_box = StyleBoxTexture.new()
		_gauge_box.texture = _tex["ui_gauge"]
		_gauge_box.texture_margin_left = 34
		_gauge_box.texture_margin_right = 34
	draw_style_box(_gauge_box, bar.grow_individual(9 * u, 5 * u, 9 * u, 5 * u))


## Ellon speaks: the eye opens for a while.
func ellon_talk(seconds: float = 3.0) -> void:
	_talk = max(_talk, seconds)


func _process(delta: float) -> void:
	var hud = get_parent().get_parent() if get_parent() else null
	if hud and "target_provider" in hud and hud.target_provider.is_valid():
		var t: Dictionary = hud.target_provider.call()
		target_name = str(t.get("name", ""))
		target_ratio = float(t.get("ratio", 0.0))
		target_posture = float(t.get("posture", -1.0))
		target_broken = bool(t.get("broken", false))
	_talk = max(0.0, _talk - delta)
	_quip_time = max(0.0, _quip_time - delta)
	_pulse += delta
	queue_redraw()


func _text(font: Font, pos: Vector2, text: String, size: int, color: Color, width: float = -1.0,
		align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	draw_string_outline(font, pos, text, align, width, size, 6, Color(0.1, 0.05, 0.02, 0.9))  # brown ink, not black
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
	# The heart empties like a vessel: black inside, the red level drops from the top as health falls.
	var level := clampf(float(health) / max(1, max_health), 0.0, 1.0)
	if _tex.has("ui_heart_full") and _tex.has("ui_heart_empty"):
		# Painted pair (tools/icon_sheet.py --hud): the empty vessel, then the full one cut at the level.
		draw_texture_rect(_tex["ui_heart_empty"], hr, false)
		var full: Texture2D = _tex["ui_heart_full"]
		if level > 0.0:
			var fh := full.get_height() * level
			draw_texture_rect_region(full, Rect2(hr.position.x, hr.end.y - hr.size.y * level, hr.size.x, hr.size.y * level),
					Rect2(0, full.get_height() - fh, full.get_width(), fh))
	else:
		draw_texture_rect(_tex["heart_fill"], hr, false, Color(0.04, 0.02, 0.02))
	if level > 0.0 and not _tex.has("ui_heart_full"):
		var tex: Texture2D = _tex["heart_fill"]
		var src_h := tex.get_height() * level
		var src := Rect2(0, tex.get_height() - src_h, tex.get_width(), src_h)
		var dst := Rect2(hr.position.x, hr.end.y - hr.size.y * level, hr.size.x, hr.size.y * level)
		draw_texture_rect_region(tex, dst, src, Color(0.86, 0.1, 0.08))
	if _tex.has("heart_outline") and not _tex.has("ui_heart_full"):
		draw_texture_rect(_tex["heart_outline"], hr, false)
	_text(nf, Vector2(hr.position.x, hr.get_center().y + 11 * u), str(health), int(34 * u), Color.WHITE, hr.size.x)
	var shield := Rect2(Vector2(view.x - 106 * u, heart.end.y + 6 * u), Vector2(72, 80) * u)
	var worn := armor > 0
	draw_texture_rect(_tex["ui_shield"] if _tex.has("ui_shield") else _tex["shield"], shield, false,
			Color.WHITE if worn else Color(0.45, 0.45, 0.45))
	_text(nf, Vector2(shield.position.x, shield.get_center().y + 10 * u), str(armor), int(28 * u),
			Color.WHITE if armor > 10 or armor_max == 0 else Color(1.0, 0.45, 0.35), shield.size.x)
	# Stamina (PC addition): a thin green bar under the shield.
	var sb := Rect2(Vector2(view.x - 112 * u, shield.end.y + 10 * u), Vector2(84 * u, 7 * u))
	draw_rect(sb, Color(0.05, 0.12, 0.04, 0.8))
	draw_rect(Rect2(sb.position, Vector2(sb.size.x * float(stamina) / max(1, stamina_max), sb.size.y)),
			Color(0.4, 0.8, 0.3))
	_gauge(sb, u)
	if focus >= 0:
		# Focus: two halves, each one use of the technique; a half lights up when it is ready.
		for i in 2:
			var fr := Rect2(sb.position + Vector2(i * 43, 17) * u, Vector2(41, 7) * u)
			draw_rect(fr.grow(1.5 * u), Color(0.05, 0.04, 0.03, 0.9))
			var part := clampf((focus - i * 50) / 50.0, 0.0, 1.0)
			draw_rect(Rect2(fr.position, Vector2(fr.size.x * part, fr.size.y)),
					Color(1.0, 0.72, 0.2) if part >= 1.0 else Color(0.5, 0.36, 0.16))
	# Ellon, the golden wand, in a box of old dark wood with forged iron corners (tools/ui_frame.py); it glows
	# and sways while it speaks. The energy gauge hangs below in an iron rail.
	var frame := Rect2(Vector2(16 * u, view.y * 0.5 - 8 * u), Vector2(120, 120) * u)
	if _tex.has("ui_wand_box"):
		draw_texture_rect(_tex["ui_wand_box"], frame, false)
	elif _tex.has("wood_frame"):
		draw_texture_rect(_tex["wood_frame"], frame, false)
	else:
		draw_texture_rect(_tex["wand_frame"], frame, false)
	if _tex.has("wand_box"):
		# The wand lives inside the frame's opening: kept in proportion, it sways in there and whatever would
		# cross the wood is cut off, so it never draws over the frame.
		var opening := Rect2(frame.position + frame.size * 0.17, frame.size * 0.66)
		var tex: Texture2D = _tex["wand_box"]
		var ts := tex.get_size()
		var k: float = min(opening.size.x / ts.x, opening.size.y / ts.y) * 0.92
		var r := Rect2(opening.get_center() - ts * k * 0.5, ts * k)
		# The wand stays still; its magic shows as an aura in three stages (tight, wide, widest) lighting one after
		# another: a slow breath at rest, a quick bright pulse while Ellon speaks.
		var glow := 1.0
		if _tex.has("wand_box_glow_3"):
			var speed := 3.2 if _talk > 0.0 else 0.8
			var strength := 1.0 if _talk > 0.0 else 0.7
			var wave := fposmod(_pulse * speed, 4.0)  # 0 tight, 1 wide, 2 widest, 3 fading back
			for i in 3:
				var near := absf(wave - float(i))
				near = minf(near, 4.0 - near)  # the cycle wraps round
				var a: float = clampf(1.0 - near, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a) * strength
				if a <= 0.02:
					continue
				var gt: Texture2D = _tex["wand_box_glow_%d" % (i + 1)]
				var gr := Rect2(r.get_center() - gt.get_size() * k * 0.5, gt.get_size() * k)
				var gs := gr.intersection(opening.grow(4 * u))
				if gs.has_area():
					draw_texture_rect_region(gt, gs, Rect2((gs.position - gr.position) / k, gs.size / k), Color(1, 1, 1, a))
			glow = 1.0 + 0.12 * sin(_pulse * speed * PI) * strength
		var shown := r.intersection(opening)
		if shown.has_area():
			var src := Rect2((shown.position - r.position) / k, shown.size / k)
			draw_texture_rect_region(tex, shown, src, Color(glow, glow, glow * 0.9))
		_draw_wand_quip(frame, u)
	var wb := Rect2(Vector2(frame.position.x + 14 * u, frame.end.y + 2 * u), Vector2(frame.size.x - 28 * u, 9 * u))
	draw_rect(wb.grow(2.0 * u), Color(0.08, 0.075, 0.07, 0.95))
	if not _tex.has("ui_gauge"):
		draw_rect(wb.grow(2.0 * u), Color(0.42, 0.4, 0.37), false, 1.0 * u)
	draw_rect(wb, Color(0.03, 0.04, 0.1, 0.95))
	draw_rect(Rect2(wb.position, Vector2(wb.size.x * float(wand) / max(1, wand_max), wb.size.y)),
			Color(0.3, 0.55, 1.0))
	draw_rect(Rect2(wb.position, Vector2(wb.size.x * float(wand) / max(1, wand_max), wb.size.y * 0.35)),
			Color(0.6, 0.8, 1.0, 0.5))
	_gauge(wb, u)
	# Monster in front: its name and a forged-iron health rail, top centre. Drawn, not stretched art, so it stays
	# crisp and in proportion at any resolution.
	if target_name != "":
		var w := 300.0 * u
		var h := 12.0 * u
		var top := 150.0 * u  # below the compass and the level name
		if _tex.has("ui_enemy_box"):
			# The iron plate with its skull holds the name and the rail.
			draw_texture_rect(_tex["ui_enemy_box"], Rect2(Vector2(view.x * 0.5 - 170 * u, top - 60 * u), Vector2(340, 118) * u), false)
		_text(tf, Vector2(view.x * 0.5 - w, top), target_name, int(24 * u), Color(0.96, 0.88, 0.7), w * 2.0)
		var bar := Rect2(Vector2(view.x * 0.5 - w * 0.5, top + 10 * u), Vector2(w, h))
		_iron_rail(bar, clampf(target_ratio, 0.0, 1.0), u)
		if target_posture >= 0.0:
			# Posture fills from the middle outwards, amber; white and pulsing when broken: strike now.
			var pr := Rect2(bar.position + Vector2(0, 19 * u), Vector2(bar.size.x, 5 * u))
			draw_rect(pr.grow(1.5 * u), Color(0.05, 0.04, 0.03, 0.9))
			var half := pr.size.x * 0.5 * (1.0 if target_broken else clampf(target_posture, 0.0, 1.0))
			var tone := Color(1.0, 0.95, 0.8, 0.65 + 0.35 * sin(_pulse * 12.0)) if target_broken else Color(0.95, 0.62, 0.12)
			draw_rect(Rect2(Vector2(pr.get_center().x - half, pr.position.y), Vector2(half * 2.0, pr.size.y)), tone)

## Health rail: dark iron casing with rivets at the ends, recessed track, blood-red fill with a lit top edge and
## faint notches every tenth.
func _iron_rail(bar: Rect2, frac: float, u: float) -> void:
	var case_r := bar.grow_individual(10 * u, 4 * u, 10 * u, 4 * u)
	draw_rect(Rect2(case_r.position + Vector2(2, 3) * u, case_r.size), Color(0, 0, 0, 0.45))
	draw_rect(case_r, Color(0.16, 0.15, 0.14))
	draw_rect(Rect2(case_r.position, Vector2(case_r.size.x, 1.5 * u)), Color(0.46, 0.43, 0.39))
	draw_rect(Rect2(case_r.position + Vector2(0, case_r.size.y - 1.5 * u), Vector2(case_r.size.x, 1.5 * u)),
			Color(0.05, 0.05, 0.05))
	for x in [case_r.position.x + 5 * u, case_r.end.x - 5 * u]:
		var c := Vector2(x, case_r.get_center().y)
		draw_circle(c + Vector2(0.6, 0.8) * u, 2.6 * u, Color(0, 0, 0, 0.6))
		draw_circle(c, 2.4 * u, Color(0.34, 0.32, 0.3))
		draw_circle(c - Vector2(0.8, 0.8) * u, 0.9 * u, Color(0.75, 0.72, 0.66))
	draw_rect(bar, Color(0.06, 0.02, 0.015))
	if frac > 0.0:
		var fill := Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y))
		draw_rect(fill, Color(0.62, 0.07, 0.04))
		draw_rect(Rect2(fill.position, Vector2(fill.size.x, fill.size.y * 0.35)), Color(1.0, 0.45, 0.35, 0.35))
		draw_rect(Rect2(fill.position + Vector2(0, fill.size.y * 0.75), Vector2(fill.size.x, fill.size.y * 0.25)),
				Color(0.2, 0.0, 0.0, 0.45))
	for k in range(1, 10):
		var x := bar.position.x + bar.size.x * k / 10.0
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color(0, 0, 0, 0.35), max(1.0, u))
	draw_rect(bar, Color(0.02, 0.02, 0.02), false, max(1.0, u))
