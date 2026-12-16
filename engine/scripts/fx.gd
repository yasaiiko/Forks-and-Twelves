class_name Fx
extends RefCounted
## Procedural visual effects for the remaster: fire, embers and floating dust. No external assets needed.


static func _soft_dot(size: int = 64) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := size / 2.0
	for y in size:
		for x in size:
			var d: float = Vector2(x + 0.5 - c, y + 0.5 - c).length() / c
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


static var _dot: ImageTexture


static func _particle_mesh(size: float) -> QuadMesh:
	if _dot == null:
		_dot = _soft_dot()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _dot
	mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	return quad


static func _ramp(colors: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _shrink() -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, 0.6))
	c.add_point(Vector2(0.3, 1.0))
	c.add_point(Vector2(1, 0.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


## Flame of a torch or brazier. `scale` 1 = torch, 2-3 = fire pit / oven.
static func fire(scale: float = 1.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Fire"
	if _flame_strip == null:
		_flame_strip = ImageTexture.create_from_image(flame_image())
	var flame := Sprite3D.new()
	flame.texture = _flame_strip
	flame.hframes = FLAME_FRAMES
	flame.pixel_size = 0.22 * scale / FLAME_SIZE.y
	flame.offset = Vector2(0, FLAME_SIZE.y * 0.5 - 5.0)
	flame.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	flame.shaded = false
	flame.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	flame.visibility_range_begin = 0.25  # not when the camera stands in it
	root.add_child(flame)
	var first := randi() % FLAME_FRAMES  # neighbouring torches never burn in step
	flame.frame = first
	flame.ready.connect(func():
		var tw := flame.create_tween().set_loops()
		tw.tween_method(func(i: float): flame.frame = (first + int(i)) % FLAME_FRAMES, 0.0, float(FLAME_FRAMES), 1.1))

	var embers := GPUParticles3D.new()
	embers.amount = int(10 * scale)
	embers.lifetime = 1.8
	embers.local_coords = false
	var em := ParticleProcessMaterial.new()
	em.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	em.emission_sphere_radius = 0.06 * scale
	em.direction = Vector3(0, 1, 0)
	em.spread = 35.0
	em.initial_velocity_min = 0.3
	em.initial_velocity_max = 0.8
	em.gravity = Vector3(0, 0.15, 0)
	em.turbulence_enabled = true
	em.turbulence_noise_strength = 0.6
	em.turbulence_noise_scale = 2.0
	em.color_ramp = _ramp([Color(1, 0.7, 0.3, 1), Color(1, 0.35, 0.05, 0.0)], [0.0, 1.0])
	embers.process_material = em
	embers.draw_pass_1 = _particle_mesh(0.025)
	root.add_child(embers)
	return root


## A Fire Portal: a ring of flames rising from the spiked rim, a slow swirl of fire inside it and sparks.
static func portal() -> Node3D:
	var root := Node3D.new()
	root.name = "PortalFire"
	var ring := GPUParticles3D.new()
	ring.amount = 90
	ring.lifetime = 0.9
	ring.preprocess = 1.0
	ring.local_coords = false
	var rm := ParticleProcessMaterial.new()
	rm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	rm.emission_ring_axis = Vector3(0, 1, 0)
	rm.emission_ring_radius = 0.36
	rm.emission_ring_inner_radius = 0.3
	rm.emission_ring_height = 0.02
	rm.direction = Vector3(0, 1, 0)
	rm.spread = 8.0
	rm.initial_velocity_min = 0.9
	rm.initial_velocity_max = 1.4
	rm.gravity = Vector3(0, 0.5, 0)
	rm.damping_min = 0.4
	rm.damping_max = 0.8
	rm.scale_curve = _shrink()
	rm.color_ramp = _ramp([Color(1.0, 0.58, 0.16, 0.8), Color(0.95, 0.28, 0.04, 0.6), Color(0.45, 0.05, 0.0, 0.0)],
			[0.0, 0.5, 1.0])
	ring.process_material = rm
	ring.draw_pass_1 = _particle_mesh(0.17)
	root.add_child(ring)

	var swirl := GPUParticles3D.new()
	swirl.amount = 24
	swirl.lifetime = 1.6
	swirl.preprocess = 1.6
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	sm.emission_sphere_radius = 0.22
	sm.direction = Vector3(0, 1, 0)
	sm.spread = 20.0
	sm.initial_velocity_min = 0.15
	sm.initial_velocity_max = 0.3
	sm.gravity = Vector3.ZERO
	sm.orbit_velocity_min = 0.35
	sm.orbit_velocity_max = 0.6
	sm.scale_curve = _shrink()
	sm.color_ramp = _ramp([Color(0.9, 0.35, 0.08, 0.0), Color(0.9, 0.3, 0.06, 0.28), Color(0.5, 0.06, 0.02, 0.0)],
			[0.0, 0.3, 1.0])
	swirl.process_material = sm
	swirl.draw_pass_1 = _particle_mesh(0.34)
	swirl.position = Vector3(0, 0.15, 0)
	root.add_child(swirl)

	var sparks := GPUParticles3D.new()
	sparks.amount = 18
	sparks.lifetime = 2.0
	sparks.preprocess = 2.0
	sparks.local_coords = false
	var em := ParticleProcessMaterial.new()
	em.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	em.emission_sphere_radius = 0.3
	em.direction = Vector3(0, 1, 0)
	em.spread = 25.0
	em.initial_velocity_min = 0.4
	em.initial_velocity_max = 0.9
	em.gravity = Vector3(0, 0.1, 0)
	em.turbulence_enabled = true
	em.turbulence_noise_strength = 0.7
	em.color_ramp = _ramp([Color(1, 0.75, 0.35, 1), Color(1, 0.35, 0.05, 0.0)], [0.0, 1.0])
	sparks.process_material = em
	sparks.draw_pass_1 = _particle_mesh(0.025)
	root.add_child(sparks)
	return root


## A dormant Fire Portal: coals glowing and fading along the rim, a thin wisp of smoke curling up from the middle
## and now and then a spark, so it reads as asleep rather than dead.
static func portal_embers() -> Node3D:
	var root := Node3D.new()
	root.name = "PortalEmbers"
	var coals := GPUParticles3D.new()
	coals.amount = 70
	coals.lifetime = 2.4
	coals.preprocess = 2.4
	var cm := ParticleProcessMaterial.new()
	cm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	cm.emission_ring_axis = Vector3(0, 1, 0)
	cm.emission_ring_radius = 0.36
	cm.emission_ring_inner_radius = 0.26
	cm.emission_ring_height = 0.01
	cm.direction = Vector3(0, 1, 0)
	cm.spread = 5.0
	cm.initial_velocity_min = 0.0
	cm.initial_velocity_max = 0.04
	cm.gravity = Vector3.ZERO
	cm.color_ramp = _ramp([Color(0.6, 0.08, 0.02, 0.0), Color(1.0, 0.45, 0.1, 1.0), Color(0.95, 0.2, 0.03, 0.75),
			Color(0.3, 0.03, 0.0, 0.0)], [0.0, 0.25, 0.6, 1.0])
	coals.process_material = cm
	coals.draw_pass_1 = _particle_mesh(0.11)
	root.add_child(coals)

	var smoke := GPUParticles3D.new()
	smoke.amount = 14
	smoke.lifetime = 3.5
	smoke.preprocess = 3.5
	smoke.local_coords = false
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	sm.emission_sphere_radius = 0.12
	sm.direction = Vector3(0, 1, 0)
	sm.spread = 10.0
	sm.initial_velocity_min = 0.12
	sm.initial_velocity_max = 0.22
	sm.gravity = Vector3(0, 0.05, 0)
	sm.orbit_velocity_min = 0.08
	sm.orbit_velocity_max = 0.15
	sm.turbulence_enabled = true
	sm.turbulence_noise_strength = 0.3
	sm.color_ramp = _ramp([Color(0.5, 0.15, 0.05, 0.0), Color(0.35, 0.12, 0.06, 0.22), Color(0.15, 0.1, 0.08, 0.0)],
			[0.0, 0.3, 1.0])
	smoke.process_material = sm
	smoke.draw_pass_1 = _particle_mesh(0.3)
	root.add_child(smoke)

	var sparks := GPUParticles3D.new()
	sparks.amount = 9
	sparks.lifetime = 2.2
	sparks.preprocess = 2.2
	sparks.local_coords = false
	var em := ParticleProcessMaterial.new()
	em.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	em.emission_ring_axis = Vector3(0, 1, 0)
	em.emission_ring_radius = 0.33
	em.emission_ring_inner_radius = 0.28
	em.emission_ring_height = 0.01
	em.direction = Vector3(0, 1, 0)
	em.spread = 20.0
	em.initial_velocity_min = 0.3
	em.initial_velocity_max = 0.6
	em.gravity = Vector3(0, 0.05, 0)
	em.turbulence_enabled = true
	em.turbulence_noise_strength = 0.5
	em.color_ramp = _ramp([Color(1, 0.6, 0.2, 1), Color(1, 0.25, 0.03, 0.0)], [0.0, 1.0])
	sparks.process_material = em
	sparks.draw_pass_1 = _particle_mesh(0.02)
	root.add_child(sparks)
	return root


## Slow floating dust motes around the player, visible in torch light.
static func dust() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Dust"
	p.amount = 90
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 4, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(3.0, 0.8, 3.0)
	pm.gravity = Vector3(0, -0.01, 0)
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.04
	pm.spread = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.15
	pm.color = Color(1.0, 0.9, 0.75, 0.22)
	p.process_material = pm
	var quad := _particle_mesh(0.012)
	(quad.material as StandardMaterial3D).blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	p.draw_pass_1 = quad
	return p


## Bubbles rising inside a potion flask.
static func bubbles(color := Color(0.9, 0.8, 1.0, 0.8)) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Bubbles"
	p.amount = 14
	p.lifetime = 1.4
	p.local_coords = true
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.05
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 8.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.12
	pm.gravity = Vector3(0, 0.05, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.color = color
	p.process_material = pm
	var quad := _particle_mesh(0.018)
	(quad.material as StandardMaterial3D).blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	p.draw_pass_1 = quad
	return p


## What flies out of something smashed. Colours run from the crevices to the crests; `size` is in metres.
const DEBRIS := {
	"gore": {"colors": [Color(0.03, 0.07, 0.02), Color(0.13, 0.27, 0.05), Color(0.36, 0.52, 0.13), Color(0.66, 0.74, 0.34)],
		"stain": Color(0.24, 0.07, 0.04), "size": Vector3(0.055, 0.038, 0.045), "lumps": 0.4, "detail": 0.45, "roughness": 0.22, "wet": true},
	"bone": {"colors": [Color(0.12, 0.07, 0.04), Color(0.36, 0.25, 0.14), Color(0.58, 0.45, 0.28), Color(0.8, 0.69, 0.5)],
		"stain": Color(0.22, 0.13, 0.07), "size": Vector3(0.075, 0.017, 0.02), "lumps": 0.35, "roughness": 0.75, "wet": false},
	"wood": {"colors": [Color(0.1, 0.05, 0.02), Color(0.3, 0.17, 0.08), Color(0.48, 0.3, 0.15), Color(0.66, 0.46, 0.26)],
		"stain": Color(0.16, 0.09, 0.05), "size": Vector3(0.08, 0.014, 0.026), "lumps": 0.3, "roughness": 0.9, "wet": false},
	"stone": {"colors": [Color(0.11, 0.1, 0.09), Color(0.29, 0.26, 0.23), Color(0.45, 0.41, 0.36), Color(0.62, 0.58, 0.52)],
		"stain": Color(0.2, 0.17, 0.12), "size": Vector3(0.05, 0.036, 0.042), "lumps": 0.45, "roughness": 0.92, "wet": false},
}
const DEBRIS_SHAPES := 6

static var _debris := {}


## The lumpy meshes of one kind of debris (made once, then shared by every burst), shaded per vertex.
static func debris_meshes(kind: String) -> Array:
	if not _debris.has(kind):
		var made := []
		for i in DEBRIS_SHAPES:
			made.append(_lump(DEBRIS[kind], i))
		_debris[kind] = made
	return _debris[kind]


static func _lump(look: Dictionary, shape: int) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = 100 + shape * 17
	noise.frequency = look.get("detail", 0.9)  # low: rounded blobs; high: broken edges
	noise.fractal_octaves = 3
	var tint := Gradient.new()
	tint.colors = PackedColorArray(look["colors"])
	tint.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
	var size: Vector3 = look["size"]
	var rings := 12
	var sides := 18
	var points := []
	var colors := []
	for r in rings + 1:
		for s in sides:
			var polar := PI * r / rings
			var around := TAU * s / sides
			var dir := Vector3(sin(polar) * cos(around), cos(polar), sin(polar) * sin(around))
			var bump: float = clampf(noise.get_noise_3dv(dir * 1.6) * 1.8, -1.0, 1.0)
			points.append(dir * size * (1.0 + bump * float(look["lumps"])))
			# Crevices stay dark and crests catch the light; one end is always darker; fine noise mottles it.
			var fine: float = noise.get_noise_3dv(dir * 6.0 + Vector3(40, 0, 0))
			var t: float = clampf(0.45 + bump * 0.5 + dir.y * 0.2 + fine * 0.35, 0.0, 1.0)
			var c: Color = tint.sample(t)
			var stain: float = smoothstep(0.1, 0.45, noise.get_noise_3dv(dir * 2.2 + Vector3(0, 70, 0)))
			colors.append(c.lerp(look["stain"], stain * 0.6))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings:
		for s in sides:
			var a := r * sides + s
			var b := r * sides + (s + 1) % sides
			for k in [a, a + sides, b, b, a + sides, b + sides]:
				st.set_color(colors[k])
				st.add_vertex(points[k])
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = look["roughness"]
	if look["wet"]:
		mat.metallic_specular = 0.7
		mat.rim_enabled = true
		mat.rim = 0.35
		mat.rim_tint = 0.6
	st.set_material(mat)
	return st.commit()


const FLAME_FRAMES := 14
const FLAME_SIZE := Vector2i(40, 64)

static var _flame_strip: ImageTexture


## A looping strip of a burning flame: a teardrop torn by noise that streams upwards, pale at the heart, orange
## outside, with dark red tips.
static func flame_image() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.055
	noise.fractal_octaves = 2
	var tint := Gradient.new()
	tint.offsets = PackedFloat32Array([0.0, 0.18, 0.45, 0.75, 1.0])
	tint.colors = PackedColorArray([Color(0.4, 0.05, 0.01, 0.0), Color(0.72, 0.16, 0.02, 0.75),
			Color(0.96, 0.42, 0.06, 0.95), Color(1.0, 0.72, 0.22), Color(1.0, 0.92, 0.6)])
	var w := FLAME_SIZE.x
	var h := FLAME_SIZE.y
	var img := Image.create(w * FLAME_FRAMES, h, false, Image.FORMAT_RGBA8)
	for f in FLAME_FRAMES:
		var t := float(f) / FLAME_FRAMES
		for y in h:
			var up := 1.0 - (y + 0.5) / h  # 0 at the foot, 1 at the tip
			for x in w:
				# Two streams half a loop apart, cross-faded, so the last frame runs into the first.
				var a := noise.get_noise_2d(x, y + t * 60.0)
				var b := noise.get_noise_2d(x + 300.0, y + fposmod(t + 0.5, 1.0) * 60.0)
				var n := lerpf(a, b, absf(t * 2.0 - 1.0))
				var across := (x + 0.5) / w * 2.0 - 1.0 + n * 0.85 * up
				var width := 1.05 * pow(up + 0.03, 0.3) * pow(maxf(1.0 - up, 0.0), 0.8)
				var heat := 1.0 - absf(across) / maxf(width, 0.001)
				heat = clampf(heat * 1.15 - up * 0.5 + n * 0.8 * up, 0.0, 1.0) * smoothstep(0.0, 0.14, 1.0 - up)
				heat *= smoothstep(-0.02, 0.08, up)  # a rounded foot, sunk in the bowl
				img.set_pixel(f * w + x, y, tint.sample(heat))
	return img


## The standing torch of the original (a splayed bronze foot, a thin iron shaft, a clawed bowl with coals), as a
## model. Its bowl is at TORCH_TOP above the floor.
const TORCH_TOP := 0.6

static var _torch_parts := []


static func torch_stand() -> Node3D:
	if _torch_parts.is_empty():
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.13, 0.11, 0.1)
		iron.metallic = 0.6
		iron.roughness = 0.55
		var bronze := StandardMaterial3D.new()
		bronze.albedo_color = Color(0.36, 0.22, 0.11)
		bronze.metallic = 0.65
		bronze.roughness = 0.5
		var coals := StandardMaterial3D.new()
		coals.albedo_color = Color(0.1, 0.04, 0.02)
		coals.emission_enabled = true
		coals.emission = Color(0.9, 0.25, 0.04)
		coals.emission_energy_multiplier = 0.9
		# Outlines turned round the axis: (radius, height).
		_torch_parts = [
			[_turned([Vector2(0.105, 0.0), Vector2(0.11, 0.014), Vector2(0.085, 0.026), Vector2(0.06, 0.034),
				Vector2(0.045, 0.06), Vector2(0.024, 0.075), Vector2(0.017, 0.095)]), bronze, Transform3D.IDENTITY],
			[_turned([Vector2(0.013, 0.08), Vector2(0.012, 0.29), Vector2(0.022, 0.3), Vector2(0.022, 0.315),
				Vector2(0.012, 0.325), Vector2(0.011, 0.5), Vector2(0.024, 0.51)]), iron, Transform3D.IDENTITY],
			[_turned([Vector2(0.018, 0.5), Vector2(0.045, 0.52), Vector2(0.064, 0.55), Vector2(0.07, TORCH_TOP),
				Vector2(0.076, TORCH_TOP), Vector2(0.076, TORCH_TOP + 0.012), Vector2(0.06, TORCH_TOP + 0.012),
				Vector2(0.056, TORCH_TOP - 0.02)]), iron, Transform3D.IDENTITY],
			[_turned([Vector2(0.06, TORCH_TOP - 0.012), Vector2(0.035, TORCH_TOP + 0.004),
				Vector2(0.0, TORCH_TOP + 0.01)]), coals, Transform3D.IDENTITY],
		]
		var claw := CylinderMesh.new()
		claw.top_radius = 0.0
		claw.bottom_radius = 0.012
		claw.height = 0.07
		claw.radial_segments = 6
		claw.rings = 1
		for i in 4:
			var turn := Basis(Vector3.UP, TAU * i / 4.0 + 0.4)
			_torch_parts.append([claw, bronze, Transform3D(turn * Basis(Vector3.BACK, -0.25),
					turn * Vector3(0.08, TORCH_TOP + 0.03, 0))])
			_torch_parts.append([claw, bronze, Transform3D(turn * Basis(Vector3.BACK, -1.75),
					turn * Vector3(0.12, 0.014, 0))])
	var root := Node3D.new()
	root.name = "TorchStand"
	for part in _torch_parts:
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.material_override = part[1]
		mi.transform = part[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # its own flame would cast it on every wall
		mi.visibility_range_begin = 0.25
		root.add_child(mi)
	return root


## A surface of revolution from an outline of (radius, height) points, bottom to top on the outside.
static func _turned(outline: Array) -> ArrayMesh:
	var sides := 16
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in outline.size() - 1:
		for s in sides:
			var q := []
			for c in [[r, s], [r, s + 1], [r + 1, s], [r + 1, s + 1]]:
				var around := TAU * (int(c[1]) % sides) / sides
				var o: Vector2 = outline[c[0]]
				q.append(Vector3(o.x * cos(around), o.y, o.x * sin(around)))
			for k in [0, 1, 2, 1, 3, 2]:
				st.add_vertex(q[k])
	st.generate_normals()
	return st.commit()


static var _danger: Array = []


## A tile about to be struck: a red glow on the floor with a burning rim, pulsing.
static func danger_tile() -> MeshInstance3D:
	if _danger.is_empty():
		var size := 64
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var edge := maxf(absf(x + 0.5 - size / 2.0), absf(y + 0.5 - size / 2.0)) / (size / 2.0)
				var rim := smoothstep(0.78, 0.9, edge) * (1.0 - smoothstep(0.93, 1.0, edge))
				img.set_pixel(x, y, Color(1.0, 0.16 + 0.35 * rim, 0.04, clampf(0.2 + 0.8 * rim, 0.0, 1.0) if edge < 0.99 else 0.0))
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_texture = ImageTexture.create_from_image(img)
		var plane := PlaneMesh.new()
		plane.size = Vector2(0.94, 0.94)
		plane.material = mat
		_danger = [plane]
	var mi := MeshInstance3D.new()
	mi.mesh = _danger[0]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.ready.connect(func():
		var tw := mi.create_tween().set_loops()
		tw.tween_property(mi, "transparency", 0.5, 0.35)
		tw.tween_property(mi, "transparency", 0.0, 0.35))
	return mi


## The wand's projectile: the spell's own drawing (tools/bolt_sheet.py), turning as it flies. It faces +Z.
static func bolt(spell: String, color: Color, size: float) -> Node3D:
	var node := Node3D.new()
	var picture := Sprite3D.new()
	picture.name = "Picture"
	picture.texture = Viewmodel._load("bolt_" + spell.to_lower())
	if picture.texture:
		picture.pixel_size = 0.62 * size / picture.texture.get_width()
	picture.shaded = false
	picture.double_sided = true
	picture.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(picture)
	picture.ready.connect(func():
		var tw := picture.create_tween().set_loops()
		if spell == "Lightning":  # it crackles instead: another turn and size every instant
			for a in [0.0, 2.1, 4.4, 1.2]:
				tw.tween_callback(func():
					picture.rotation.z = a
					picture.scale = Vector3.ONE * (0.9 + 0.06 * a))
				tw.tween_interval(0.05)
		else:
			tw.tween_property(picture, "rotation:z", -TAU, 0.55).from(0.0))
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.4 * size
	light.omni_range = 2.5
	node.add_child(light)
	return node
