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
	var flames := GPUParticles3D.new()
	flames.amount = int(28 * scale)
	flames.lifetime = 0.55
	flames.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.035 * scale
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.25 * scale
	pm.initial_velocity_max = 0.45 * scale
	pm.gravity = Vector3(0, 0.6, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.0
	pm.scale_curve = _shrink()
	pm.color_ramp = _ramp([Color(1.0, 0.85, 0.4, 0.9), Color(1.0, 0.45, 0.1, 0.75), Color(0.6, 0.1, 0.02, 0.0)],
			[0.0, 0.45, 1.0])
	flames.process_material = pm
	flames.draw_pass_1 = _particle_mesh(0.16 * scale)
	root.add_child(flames)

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
