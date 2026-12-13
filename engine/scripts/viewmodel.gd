class_name Viewmodel
extends Node3D
## First-person weapon held in the lower right of the view: sway, walk bob, attack swing, block pose.
## Built from primitives with PBR materials (the DS data has no held-weapon model to reuse).

var weapon := ""
var _rig: Node3D
var _rest := Transform3D()
var _sway := Vector2.ZERO
var _bob := 0.0
var _busy := false


func _ready() -> void:
	position = Vector3(0.26, -0.24, -0.42)
	set_weapon("Sword")


static func _mat(color: Color, metallic: float, roughness: float, emission := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = 1.6
	return m


static func _part(mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _sword(blade_emission: Color) -> Node3D:
	var root := Node3D.new()
	var steel := _mat(Color(0.78, 0.8, 0.84), 0.95, 0.22, blade_emission)
	var bronze := _mat(Color(0.72, 0.52, 0.26), 0.9, 0.35)
	var leather := _mat(Color(0.22, 0.13, 0.08), 0.0, 0.8)
	root.add_child(_part(_box(Vector3(0.045, 0.5, 0.01)), steel, Vector3(0, 0.33, 0)))
	var tip := PrismMesh.new()
	tip.size = Vector3(0.045, 0.07, 0.01)
	root.add_child(_part(tip, steel, Vector3(0, 0.615, 0)))
	root.add_child(_part(_box(Vector3(0.16, 0.025, 0.035)), bronze, Vector3(0, 0.07, 0)))
	var grip := CylinderMesh.new()
	grip.top_radius = 0.016
	grip.bottom_radius = 0.018
	grip.height = 0.12
	root.add_child(_part(grip, leather, Vector3(0, 0.0, 0)))
	var pommel := SphereMesh.new()
	pommel.radius = 0.025
	pommel.height = 0.05
	root.add_child(_part(pommel, bronze, Vector3(0, -0.07, 0)))
	return root


func _hammer() -> Node3D:
	var root := Node3D.new()
	var iron := _mat(Color(0.45, 0.45, 0.48), 0.9, 0.35)
	var gold := _mat(Color(0.85, 0.65, 0.25), 1.0, 0.3)
	var wood := _mat(Color(0.35, 0.22, 0.12), 0.0, 0.7)
	var haft := CylinderMesh.new()
	haft.top_radius = 0.018
	haft.bottom_radius = 0.02
	haft.height = 0.5
	root.add_child(_part(haft, wood, Vector3(0, 0.15, 0)))
	root.add_child(_part(_box(Vector3(0.2, 0.1, 0.1)), iron, Vector3(0, 0.42, 0)))
	root.add_child(_part(_box(Vector3(0.21, 0.02, 0.105)), gold, Vector3(0, 0.42, 0)))
	return root


func _crossbow() -> Node3D:
	var root := Node3D.new()
	var wood := _mat(Color(0.4, 0.25, 0.13), 0.0, 0.65)
	var iron := _mat(Color(0.5, 0.5, 0.53), 0.9, 0.35)
	root.add_child(_part(_box(Vector3(0.05, 0.04, 0.42)), wood, Vector3(0, 0, -0.05)))
	var bow := TorusMesh.new()
	bow.inner_radius = 0.17
	bow.outer_radius = 0.185
	root.add_child(_part(bow, iron, Vector3(0, 0.01, -0.22), Vector3(PI / 2, 0, 0)))
	root.add_child(_part(_box(Vector3(0.008, 0.008, 0.3)), iron, Vector3(0, 0.03, -0.1)))
	root.rotation = Vector3(0, 0, 0)
	return root


func set_weapon(name: String) -> void:
	if name == weapon:
		return
	weapon = name
	if _rig:
		_rig.queue_free()
	match name:
		"Flaming Sword":
			_rig = _sword(Color(1.0, 0.45, 0.1))
		"Vorpal Sword":
			_rig = _sword(Color(0.35, 0.55, 1.0))
		"War Hammer":
			_rig = _hammer()
		"Crossbow", "Heavy Crossbow", "War Bow":
			_rig = _crossbow()
		_:
			_rig = _sword(Color.BLACK)
	if name.contains("bow") or name.contains("Bow"):
		_rest = Transform3D(Basis.from_euler(Vector3(0.05, 0.15, 0)), Vector3(0.0, 0.0, 0))
	else:
		_rest = Transform3D(Basis.from_euler(Vector3(-0.35, 0.2, 0.75)).scaled(Vector3(0.8, 0.8, 0.8)), Vector3(0.04, -0.06, 0))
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
	var wind := Transform3D(_rest.basis * Basis.from_euler(Vector3(0.3, -0.5, 0.4)), _rest.origin + Vector3(0.06, 0.05, 0.03))
	var strike := Transform3D(_rest.basis * Basis.from_euler(Vector3(-0.9, 0.9, -0.6)),
			_rest.origin + Vector3(-0.2, -0.05, -0.12))
	tw.tween_property(_rig, "transform", wind, 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(_rig, "transform", strike, 0.1).set_ease(Tween.EASE_IN)
	tw.tween_property(_rig, "transform", _rest, 0.22).set_ease(Tween.EASE_OUT)
	tw.finished.connect(func(): _busy = false)


func guard(on: bool) -> void:
	if _rig == null:
		return
	var pose := Transform3D(Basis.from_euler(Vector3(0.1, 0.9, -1.4)), Vector3(-0.12, 0.05, 0.0)) if on else _rest
	create_tween().tween_property(_rig, "transform", pose, 0.12)


func _process(delta: float) -> void:
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	_bob = max(0.0, _bob - delta * 4.0)
	var b := sin(_bob * PI) * 0.012
	position = Vector3(0.26 - _sway.x, -0.24 + _sway.y - b, -0.42)
