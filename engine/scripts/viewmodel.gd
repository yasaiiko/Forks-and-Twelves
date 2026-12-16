class_name Viewmodel
extends Node3D
## First-person weapon drawn as the DS does: the original weapon sprite at the bottom of the view (frame 0 at rest,
## the last frame for the swing; the flaming sword animates its flame), HD versions from tools/ui_assets.py.
## Sway with the mouse, bob while walking, swing, a held guard and a wand flash when a spell is cast.

var weapon := ""
var _layer: CanvasLayer
var _sprite: Sprite2D
var _frames: Array = []  # rest frames (more than one = animated)
var _swing_frame: Texture2D
var _wand: Array = []
var _sway := Vector2.ZERO
var _bob := 0.0
var _busy := false
var _anim_t := 0.0
var _offset := Vector2.ZERO  # pose offset, in view heights
var _rot := 0.0
var _swinging := false
var _casting := false
## Ellon speaking (a party line on screen): the weapon drops away and the hand rises holding the wand in its
## cyan aura, as on the DS. Set every frame by main.gd.
var talking := false
var _talk := 0.0  # 0 weapon in hand .. 1 wand raised
var _glow: Sprite2D

## Art per weapon (gamedata/ui/<name>_<frame>.png) and a tint (Vorpal Sword: blue glow, as the DS shows it).
const ART := {"Sword": "sword", "Flaming Sword": "flaming_sword", "Vorpal Sword": "sword", "War Hammer": "war_hammer"}
const SMALL := {"Short Blade": 0.74}  # size next to the weapon whose picture it borrows
const TINT := {"Worn Hammer": Color(0.95, 0.92, 0.88), "Vorpal Sword": Color(0.75, 0.9, 1.35)}
## Size and place at rest, in view heights: the hilt low near the centre, blade up to the right (DS top screen).
const HEIGHT := 0.56
const REST := Vector2(0.06, 0.0)  # x from the centre (to the right), y up from the bottom

## Painted weapons (tools/arms_sheet.py, gamedata/ui/arm_<name>_0_hd.png), used instead of the art above when present:
## [picture, height, anchor in the picture, where the anchor sits (view heights: x from the centre, y below the bottom
## edge), turn in radians, gesture].
const ARMS := {
	"Flaming Sword": ["flaming_sword", 0.6, Vector2(0.18, 0.95), Vector2(0.06, 0.03), 0.0, "chop"],
	"War Hammer": ["war_hammer", 0.74, Vector2(0.92, 0.96), Vector2(0.64, 0.08), 0.0, "chop"],  # its face to the left, towards the foe
	"Crossbow": ["crossbow", 0.5, Vector2(0.86, 1.0), Vector2(0.4, 0.02), 0.0, "shoot"],
	"Heavy Crossbow": ["heavy_crossbow", 0.54, Vector2(0.84, 1.0), Vector2(0.4, 0.02), 0.0, "shoot"],
	"War Bow": ["war_bow", 1.0, Vector2(0.5, 1.0), Vector2(0.18, 0.27), 0.0, "shoot"],
	"Phoenix Eggs": ["phoenix_eggs", 0.5, Vector2(0.35, 1.0), Vector2(0.22, 0.03), 0.0, "throw"],
	"Medusa Scroll": ["medusa_scroll", 0.74, Vector2(0.5, 1.0), Vector2(0.12, 0.25), 0.0, "raise"],
	"Dragon's Breath": ["dragons_breath", 0.58, Vector2(0.86, 0.94), Vector2(0.3, 0.12), 0.62, "push"],
}
var _arm: Array = []  # the ARMS entry in use, or empty
## The blow in pictures of its own (arm_<name>_1: raised, _2: landing, away from you):
## [height, anchor in the picture, where it sits], as in ARMS; a landing blow starts near and ends far.
const RAISED := [0.92, Vector2(0.1, 1.0), Vector2(0.2, 0.2)]
const FALLING := [1.15, Vector2(0.5, 1.0), Vector2(0.1, 0.12)]
const LANDED := [0.5, Vector2(0.5, 1.0), Vector2(0.0, 0.05)]
const LANDED_HAMMER := [0.6, Vector2(0.5, 1.0), Vector2(0.0, 0.1)]
## Held across to take a blow: the whole weapon (arm_<name>_3). [width, anchor, place]
const ACROSS := [0.97, Vector2(0.5, 0.6), Vector2(0.0, -0.25)]
## The hammer leans the other way: its own place over the shoulder, and turn.
const RAISED_HAMMER := [1.15, Vector2(0.1, 0.96), Vector2(0.34, 0.2)]
const HAMMER_TURN := 0.06
var _blow: Array = []  # the two pictures, or empty
var _act: Array = []  # what shows instead of the weapon at rest: [picture, height, anchor, place], or empty

static var _tex_cache: Dictionary = {}


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 0  # under the HUD
	add_child(_layer)
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_layer.add_child(_sprite)
	_wand = _load_frames("wand")
	_glow = Sprite2D.new()
	_glow.centered = false
	_glow.texture = _load("wand_glow")
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.visible = false
	_layer.add_child(_glow)
	_layer.move_child(_glow, 0)  # under the hand
	set_weapon("Sword")


static func _load(name: String) -> Texture2D:
	if _tex_cache.has(name):
		return _tex_cache[name]
	var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/ui").simplify_path()
	var tex: Texture2D = null
	for file in [name + "_hd.png", name + ".png"]:
		var path: String = dir.path_join(file)
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
			break
	_tex_cache[name] = tex
	return tex


static func _load_frames(base: String) -> Array:
	var out: Array = []
	for f in 8:
		var t := _load("%s_%d" % [base, f])
		if t == null:
			break
		out.append(t)
	return out


func set_weapon(name: String) -> void:
	if name == weapon:
		return
	weapon = name
	_arm = []
	_blow = []
	_act = []
	var look := HeroKit.look(name)
	var painted: Texture2D = _load("arm_%s_0" % ARMS[look][0]) if ARMS.has(look) else null
	if painted:
		_arm = ARMS[look]
		var raised := _load("arm_%s_1" % _arm[0])
		var landed := _load("arm_%s_2" % _arm[0])
		if raised and landed:
			_blow = [raised, landed]
		_frames = [painted]
		_swing_frame = null
		return
	var all := _load_frames("wand" if look == "Wand" else str(ART.get(look, "sword")))
	if look == "Wand" and all.size() > 2:
		all = [all[0], all[1]]  # the hand with the wand, then the spell leaving it
	if all.is_empty():
		all = _load_frames("sword")
	_swing_frame = all[-1] if all.size() > 1 else null
	_frames = all.slice(0, all.size() - 1) if all.size() > 1 else all
	if _sprite:
		_sprite.modulate = TINT.get(name, Color.WHITE)


## Mouse motion feeds a little inertia so the weapon lags behind the view.
func add_sway(relative: Vector2) -> void:
	_sway = (_sway + relative * 0.0004).limit_length(0.05)


func step() -> void:
	_bob += 1.0


func _set_pose(offset: Vector2, rot: float = 0.0) -> void:
	_offset = offset
	_rot = rot


## Heavy combat: the weapon is drawn back before the blow.
var pace := 1.0


func wind_up(seconds: float) -> void:
	if _busy or _frames.is_empty():
		return
	_drop_guard()
	var tw := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if not _blow.is_empty():
		_raise(tw, seconds)
		return
	tw.tween_method(func(t: float): _set_pose(Vector2(0.09, -0.02) * t, 0.28 * t), 0.0, 1.0, seconds)


## Up over the shoulder, coming close.
func _raise(tw: Tween, seconds: float) -> void:
	tw.tween_method(func(t: float):
		_set_pose(Vector2(0.02, -0.14) * (1.0 - t), -0.22 * (1.0 - t))
		if not _blow.is_empty():  # (the weapon may have changed meanwhile)
			var up := RAISED_HAMMER if _arm[0] == "war_hammer" else RAISED
			if _arm[0] == "war_hammer":
				_rot += HAMMER_TURN * t
			_act = [_blow[0], up[0] * lerpf(0.8, 1.0, t), up[1], up[2]], 0.0, 1.0, seconds)


## The blow itself: it falls from over the shoulder into the scene, stops dead on the target, and comes back.
func _land(tw: Tween) -> void:
	if _act.is_empty():  # nobody raised it: a light swing
		_raise(tw, 0.1)
	tw.tween_method(func(t: float):
		_set_pose(Vector2.ZERO, lerpf(0.32, 0.0, t))
		if not _blow.is_empty():
			var down := LANDED_HAMMER if _arm[0] == "war_hammer" else LANDED
			_act = [_blow[1], lerpf(FALLING[0], down[0], t), FALLING[1], Vector2(FALLING[2]).lerp(down[2], t)],
		0.0, 1.0, 0.1).set_ease(Tween.EASE_IN)
	tw.tween_method(func(t: float): _set_pose(Vector2(0.0, -0.018 * sin(t * PI * 3.0) * (1.0 - t))), 0.0, 1.0, 0.16)
	tw.tween_method(func(t: float): _set_pose(Vector2(0.0, -0.5 * t)), 0.0, 1.0, 0.12).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): _act = [])
	tw.tween_method(func(t: float): _set_pose(Vector2(0.04, -0.4) * (1.0 - t), 0.3 * (1.0 - t)), 0.0, 1.0, 0.2).set_ease(Tween.EASE_OUT)


func swing() -> void:
	if _busy or _frames.is_empty():
		return
	_drop_guard()
	_busy = true
	var tw := create_tween().set_trans(Tween.TRANS_QUAD)
	tw.set_speed_scale(1.0 / pace)
	if not _blow.is_empty():
		_land(tw)
		tw.finished.connect(func(): _busy = false)
		return
	if not _arm.is_empty():
		_gesture(tw, str(_arm[5]))
		tw.finished.connect(func(): _busy = false)
		return
	# Draw back, then the swing frame across the view, then back to rest.
	tw.tween_method(func(v: Vector2): _set_pose(v), Vector2.ZERO, Vector2(0.05, -0.04), 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): _swinging = true)
	tw.tween_method(func(v: Vector2): _set_pose(v), Vector2(-0.1, 0.02), Vector2(-0.16, 0.0), 0.14)
	tw.tween_callback(func(): _swinging = false)
	tw.tween_method(func(v: Vector2): _set_pose(v), Vector2(0.0, -0.06), Vector2.ZERO, 0.18).set_ease(Tween.EASE_OUT)
	tw.finished.connect(func(): _busy = false)


## Moves the pose through keys of [offset, turn, seconds].
func _keys(tw: Tween, keys: Array) -> void:
	var from := [Vector2.ZERO, 0.0]
	for k in keys:
		var a := from
		var b: Array = k
		tw.tween_method(func(t: float): _set_pose(Vector2(a[0]).lerp(b[0], t), lerpf(a[1], b[1], t)), 0.0, 1.0, k[2])
		from = [k[0], k[1]]


func _gesture(tw: Tween, kind: String) -> void:
	match kind:
		"shoot":  # recoil
			_keys(tw, [[Vector2(0.02, -0.07), 0.07, 0.05], [Vector2(0.01, -0.04), 0.03, 0.12], [Vector2.ZERO, 0.0, 0.2]])
		"throw":  # up and away; another comes up from below
			_keys(tw, [[Vector2(0.06, -0.08), 0.2, 0.1], [Vector2(-0.12, 0.2), -0.35, 0.09], [Vector2(0.0, -0.75), 0.0, 0.12],
					[Vector2.ZERO, 0.0, 0.3]])
		"raise":
			_keys(tw, [[Vector2(0.0, 0.14), 0.0, 0.14], [Vector2(0.0, 0.14), 0.0, 0.3], [Vector2.ZERO, 0.0, 0.2]])
		"push":
			_keys(tw, [[Vector2(0.04, -0.06), 0.06, 0.08], [Vector2(-0.07, 0.08), -0.08, 0.1], [Vector2(-0.06, 0.07), -0.05, 0.25],
					[Vector2.ZERO, 0.0, 0.2]])
		_:  # chop across the view
			_keys(tw, [[Vector2(0.08, 0.02), 0.35, 0.1], [Vector2(-0.12, 0.0), -1.15, 0.12], [Vector2(-0.14, -0.12), -1.3, 0.06],
					[Vector2.ZERO, 0.0, 0.22]])


## Guard: the blade turned across the view, held until the player acts again.
var _guard_tw: Tween


## A blow from behind the guard: the weapon leaves it at once.
func _drop_guard() -> void:
	if _guard_tw and _guard_tw.is_valid():
		_guard_tw.kill()
		_act = []
		_set_pose(Vector2.ZERO)


func guard(on: bool) -> void:
	_drop_guard()
	var tw := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_guard_tw = tw
	var across: Texture2D = _load("arm_%s_3" % _arm[0]) if not _arm.is_empty() else null
	if across:
		tw.tween_method(func(t: float):
			_act = [across, ACROSS[0] * across.get_height() / across.get_width(), ACROSS[1], ACROSS[2]]
			_set_pose(Vector2(0.12, -0.6) * (1.0 - t), -0.1 - 0.5 * (1.0 - t)), 0.0 if on else 1.0, 1.0 if on else 0.0, 0.16)
		if not on:
			tw.tween_callback(func():
				_act = []
				_set_pose(Vector2.ZERO))
		return
	var to := Vector2(-0.2, 0.16)
	var turn := 0.85
	tw.tween_method(func(t: float): _set_pose(to * t, turn * t), 0.0 if on else 1.0,
			1.0 if on else 0.0, 0.12)


## Spell cast: the wand in hand, briefly.
func cast_flash() -> void:
	if _wand.size() < 2:
		return
	_casting = true
	get_tree().create_timer(0.35).timeout.connect(func(): _casting = false)


## Captures (--vm-pose): rest, wind, strike (the swing frame), guard or cast.
func hold_pose(name: String) -> void:
	_busy = true
	match name:
		"strike":
			_swinging = true
			_set_pose(Vector2(-0.1, 0.02))
		"wind":
			_set_pose(Vector2(0.05, -0.04))
		"guard":
			_set_pose(Vector2(-0.2, 0.16), 0.85)
		"cast":
			_casting = true
		_:
			_set_pose(Vector2.ZERO)


func _process(delta: float) -> void:
	if _sprite == null or _frames.is_empty():
		return
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	_bob = max(0.0, _bob - delta * 4.0)
	_anim_t += delta
	var tex: Texture2D = _frames[int(_anim_t * 8.0) % _frames.size()]
	if _swinging and _swing_frame:
		tex = _swing_frame
	if not _act.is_empty():
		tex = _act[0]
	if _casting and _wand.size() > 1:
		tex = _wand[1]
	# Ellon speaks: lower the weapon (first half), then raise the hand and wand (second half).
	_talk = move_toward(_talk, 1.0 if talking else 0.0, delta * 3.0)
	var wand_up := _talk > 0.5 and not _wand.is_empty()
	if wand_up:
		tex = _wand[0]
	var drop: float = (1.0 - (_talk - 0.5) * 2.0) if wand_up else _talk * 2.0  # 0 in place .. 1 off screen
	drop = drop * drop * (3.0 - 2.0 * drop)
	_sprite.texture = tex
	_sprite.modulate = Color.WHITE if _casting else TINT.get(weapon, Color.WHITE)
	var view := get_viewport().get_visible_rect().size
	var s: float = view.y * HEIGHT * (1.0 if _casting else float(SMALL.get(weapon, 1.0))) / float(tex.get_height())
	_sprite.scale = Vector2(s, s)
	# Pivot at the hilt (low, left in the art) so the guard turns about the hand.
	_sprite.offset = -Vector2(tex.get_width() * 0.2, tex.get_height() * 0.95)
	_sprite.rotation = _rot
	var bob := sin(_bob * PI) * 0.012
	var x: float = view.x * 0.5 + (REST.x + _offset.x - _sway.x) * view.y
	var y: float = view.y * 1.02 - (REST.y + _offset.y + _sway.y - bob) * view.y + drop * view.y * 0.7
	if wand_up:
		# The hand comes up a little left of centre, wand leaning right; the aura breathes.
		s = view.y * 0.62 / float(tex.get_height())
		_sprite.scale = Vector2(s, s)
		_sprite.offset = -Vector2(tex.get_width() * 0.45, tex.get_height() * 1.0)
		_sprite.rotation = 0.0
		x = view.x * 0.5 - 0.12 * view.y - _sway.x * view.y
		y = view.y * 1.0 + drop * view.y * 0.7 + sin(Time.get_ticks_msec() / 500.0) * 0.006 * view.y
		_sprite.modulate = Color.WHITE
	elif not _arm.is_empty() and not _casting:
		var show: Array = _arm if _act.is_empty() else _act
		s = view.y * float(show[1]) / float(tex.get_height())
		var anchor: Vector2 = show[2]
		var at: Vector2 = show[3]
		_sprite.scale = Vector2(s, s)
		_sprite.offset = -Vector2(tex.get_width() * anchor.x, tex.get_height() * anchor.y)
		_sprite.rotation = (float(_arm[4]) if _act.is_empty() else 0.0) + _rot
		_sprite.modulate = TINT.get(weapon, Color.WHITE)
		x = view.x * 0.5 + (at.x + _offset.x - _sway.x) * view.y
		y = view.y * (1.0 + at.y) - (_offset.y + _sway.y - bob) * view.y + drop * view.y * 0.9
	_sprite.position = Vector2(x, y)
	if _glow and _glow.texture:
		_glow.visible = wand_up
		if wand_up:
			_glow.scale = Vector2(s, s) * (float(tex.get_width()) / _glow.texture.get_width())
			_glow.offset = _sprite.offset * (float(_glow.texture.get_width()) / tex.get_width())
			_glow.position = _sprite.position
			_glow.modulate = Color(1, 1, 1, 0.55 + 0.35 * sin(Time.get_ticks_msec() / 260.0))
