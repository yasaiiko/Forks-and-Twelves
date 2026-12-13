class_name Viewmodel
extends Node3D
## First-person weapon in the lower right of the view: sway, walk bob, attack swing, block pose.
## Uses the original DS weapon art (UI shapes exported by tools/viewmodels.py) on a lit panel with a normal map.

var weapon := ""
var _rig: Node3D
var _rest := Transform3D()
var _sway := Vector2.ZERO
var _bob := 0.0
var _busy := false

## Original art per weapon (tools/viewmodels.py output name). Weapons without located art show nothing.
const ART := {"Sword": "sword", "Flaming Sword": "sword_glow", "Vorpal Sword": "sword_glow", "War Hammer": "sword"}
const GLOW := {"Flaming Sword": Color(1.0, 0.45, 0.1), "Vorpal Sword": Color(0.35, 0.55, 1.0)}

static var _art: Dictionary = {}


## The sword is held point up in the lower right; the node sits at the hand so swings turn about the grip.
## The camera has a 70 degree vertical FOV: at DEPTH the view spans +-0.294.
const DEPTH := 0.42
const HEIGHT := 0.42
const REST := Vector3(0.25, -0.31, -DEPTH)  # the hand, just below the bottom edge of the view
## Where the hand holds the art (fraction of width from the left, of height from the bottom) once turned point up.
const GRIP := Vector2(0.74, 0.14)


func _ready() -> void:
	position = REST
	set_weapon("Sword")


static func _load_art(name: String) -> Dictionary:
	if _art.has(name):
		return _art[name]
	var dir := ProjectSettings.globalize_path("res://").path_join("../gamedata/viewmodels").simplify_path()
	var res := {}
	for suffix in ["_hd", ""]:
		var path := dir.path_join(name + suffix + ".png")
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			img.generate_mipmaps()
			res["albedo"] = ImageTexture.create_from_image(img)
			res["aspect"] = float(img.get_width()) / float(img.get_height())
			var n := dir.path_join(name + suffix + "_n.png")
			if FileAccess.file_exists(n):
				var nimg := Image.load_from_file(n)
				nimg.generate_mipmaps()
				res["normal"] = ImageTexture.create_from_image(nimg)
			break
	_art[name] = res
	return res


func _panel(art_name: String, glow: Color) -> Node3D:
	var root := Node3D.new()
	var art := _load_art(art_name)
	if art.is_empty():
		return root
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = art["albedo"]
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# Painted art already carries its highlights: keep the lighting soft so torches next to the camera don't blow it out.
	mat.roughness = 0.8
	mat.metallic = 0.0
	mat.metallic_specular = 0.15
	mat.albedo_color = Color(0.8, 0.8, 0.8)
	if art.has("normal"):
		mat.normal_enabled = true
		mat.normal_texture = art["normal"]
	if glow != Color.BLACK:
		mat.emission_enabled = true
		mat.emission_texture = art["albedo"]
		mat.emission = glow
		mat.emission_energy_multiplier = 0.9
	var quad := QuadMesh.new()
	quad.size = Vector2(HEIGHT * float(art["aspect"]), HEIGHT)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	# The exported art has the grip on top (as the DS draws it): turn it point up, then shift it so the grip is
	# at this node's origin.
	mi.rotation = Vector3(0, 0, PI)
	mi.position = Vector3((0.5 - GRIP.x) * quad.size.x, (0.5 - GRIP.y) * quad.size.y, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root


func set_weapon(name: String) -> void:
	if name == weapon:
		return
	weapon = name
	if _rig:
		_rig.queue_free()
	_rig = _panel(ART[name], GLOW.get(name, Color.BLACK)) if ART.has(name) else Node3D.new()
	_rest = Transform3D(Basis.from_euler(Vector3(-0.12, -0.1, 0.05)), Vector3.ZERO)
	_rig.transform = _rest
	add_child(_rig)


## Mouse motion feeds a little inertia so the weapon lags behind the view.
func add_sway(relative: Vector2) -> void:
	_sway = (_sway + relative * 0.0004).limit_length(0.06)


func step() -> void:
	_bob += 1.0


func swing() -> void:
	if _busy or _rig == null:
		return
	_busy = true
	var tw := create_tween().set_trans(Tween.TRANS_QUAD)
	# Raise it back over the shoulder, then chop forward and down across the view, then recover.
	var wind := pose_transform("wind")
	var strike := pose_transform("strike")
	tw.tween_property(_rig, "transform", wind, 0.1).set_ease(Tween.EASE_OUT)
	tw.tween_property(_rig, "transform", strike, 0.11).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.05)
	tw.tween_property(_rig, "transform", _rest, 0.24).set_ease(Tween.EASE_OUT)
	tw.finished.connect(func(): _busy = false)


## Key poses of the weapon rig (relative to the hand).
func pose_transform(name: String) -> Transform3D:
	match name:
		"wind":  # raised back over the shoulder
			return Transform3D(Basis.from_euler(Vector3(0.45, -0.15, -0.3)), Vector3(0.05, 0.05, 0.04))
		"strike":  # chopped forward and down across the view
			return Transform3D(Basis.from_euler(Vector3(-1.25, 0.25, 0.55)), Vector3(-0.12, 0.03, -0.06))
		"guard":  # blade across the view, point to the left
			return Transform3D(Basis.from_euler(Vector3(-0.1, 0.2, 1.15)), Vector3(-0.1, 0.17, 0.0))
	return _rest


## Captures: freeze the weapon in one pose (--vm-pose).
func hold_pose(name: String) -> void:
	_busy = true
	_rig.transform = pose_transform(name)


func guard(on: bool) -> void:
	if _rig == null:
		return
	var pose := pose_transform("guard") if on else _rest
	create_tween().tween_property(_rig, "transform", pose, 0.12)


func _process(delta: float) -> void:
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	_bob = max(0.0, _bob - delta * 4.0)
	var b := sin(_bob * PI) * 0.012
	position = REST + Vector3(-_sway.x, _sway.y - b, 0.0)
