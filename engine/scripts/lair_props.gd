class_name LairProps
extends RefCounted
## What fills the Dragon's Lair (lair.gd): the hoard, bones, ruins, banners and eggs. All procedural meshes with the
## painted textures of gamedata/models (tools/nest_textures.py). Positions in tiles: x = column, z = row.


# --- materials and small helpers ---------------------------------------------------------------------------------

static func painted(dir: String, name: String, size: float, tint := Color.WHITE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = Lair.texture(dir.path_join("nest_%s.png" % name))
	m.albedo_color = tint
	var n := Lair.texture(dir.path_join("nest_%s_n.png" % name))
	if n:
		m.normal_enabled = true
		m.normal_texture = n
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / size
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.8
	return m


static func plain(color: Color, metallic := 0.0, rough := 0.8, glow := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = rough
	if glow != Color.BLACK:
		m.emission_enabled = true
		m.emission = glow
	return m


static func _add(layer: Node3D, mesh: Mesh, mat: Material, at: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = at
	layer.add_child(mi)


static func many(layer: Node3D, mesh: Mesh, mat: Material, places: Array, shadows := false) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = places.size()
	for i in places.size():
		mm.set_instance_transform(i, places[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.add_child(mi)


static func _at(x: float, y: float, z: float, turn := Vector3.ZERO, size := 1.0) -> Transform3D:
	return Transform3D(Basis.from_euler(turn).scaled(Vector3.ONE * size), Vector3(x, y, z))


static func _merge(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.append_from(p[0], 0, p[1])
	return st.commit()


static func _rod(top: float, bottom: float, height: float, sides := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	return c


## A tube along `path` whose radius follows `radii`.
static func _tube(path: PackedVector3Array, radii: PackedFloat32Array, sides := 8) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for i in path.size():
		var ahead := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
		var side := ahead.cross(Vector3.BACK if absf(ahead.z) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(ahead)
		var ring := []
		for s in sides:
			var a := TAU * s / sides
			ring.append(path[i] + (side * cos(a) + up * sin(a)) * radii[i])
		rings.append(ring)
	for i in rings.size() - 1:
		for s in sides:
			var t := (s + 1) % sides
			for v in [rings[i][s], rings[i][t], rings[i + 1][s], rings[i][t], rings[i + 1][t], rings[i + 1][s]]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# --- the hoard ---------------------------------------------------------------------------------------------------

static func hoard(root: Node3D, dir: String, rng: RandomNumberGenerator, quality: int) -> void:
	var gold := painted(dir, "gold", 0.62, Color(1.25, 1.08, 0.8))
	gold.metallic = 0.35
	gold.roughness = 0.42
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 1.1
	var top := func(x: float, z: float) -> float:
		var h := Lair.hoard_height(x, z)
		return h + noise.get_noise_2d(x, z) * 0.16 * smoothstep(0.05, 0.5, h) - 0.02
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 0.1
	for a in 64:
		for b in 84:
			var x := 8.5 + a * step
			var z := 16.6 + b * step
			var q := []
			var highest := -1.0
			for o in [Vector2(0, 0), Vector2(step, 0), Vector2(0, step), Vector2(step, step)]:
				var y: float = top.call(x + o.x, z + o.y)
				highest = maxf(highest, y)
				q.append(Vector3(x + o.x, y, z + o.y))
			if highest < 0.0:
				continue
			for k in [0, 1, 2, 1, 3, 2]:
				st.add_vertex(q[k])
	st.index()
	st.generate_normals()
	_add(root, st.commit(), gold, Transform3D.IDENTITY)
	# Loose coins over and around it.
	var coin := _rod(0.034, 0.034, 0.009, 7)
	coin.rings = 0
	var places := []
	var wanted: int = [500, 1100, 1900, 3000][quality]
	for i in 30000:
		if places.size() >= wanted:
			break
		var x := rng.randf_range(8.9, 14.4)
		var z := rng.randf_range(16.5, 24.4)
		if Lair.hoard_height(x, z) < 0.02 and rng.randf() > 0.12 * smoothstep(16.2, 17.5, z):
			continue
		var y: float = maxf(top.call(x, z), 0.0) + 0.008
		places.append(_at(x, y, z, Vector3(rng.randfn(0, 0.35), rng.randf() * TAU, rng.randfn(0, 0.35)), rng.randf_range(0.8, 1.25)))
	many(root, coin, plain(Color(0.86, 0.6, 0.2), 0.55, 0.34, Color(0.07, 0.04, 0.005)), places)
	_treasure(root, rng, top)


## A spot on the gold to leave something at.
static func _spot(rng: RandomNumberGenerator, top: Callable) -> Vector3:
	for i in 60:
		var x := rng.randf_range(9.3, 13.9)
		var z := rng.randf_range(17.3, 24.2)
		if Lair.hoard_height(x, z) > 0.12:
			return Vector3(x, top.call(x, z), z)
	return Vector3(10.5, 0, 17.6)


## Half buried in the coins: goblets, swords, shields, crowns, gems.
static func _treasure(root: Node3D, rng: RandomNumberGenerator, top: Callable) -> void:
	var bright := plain(Color(0.95, 0.68, 0.24), 0.6, 0.28, Color(0.08, 0.05, 0.01))
	var steel := plain(Color(0.5, 0.52, 0.55), 0.6, 0.35)
	var leather := plain(Color(0.2, 0.09, 0.05), 0.0, 0.7)
	var goblet := Fx._turned([Vector2(0.05, 0.0), Vector2(0.045, 0.01), Vector2(0.012, 0.025), Vector2(0.012, 0.07),
			Vector2(0.03, 0.085), Vector2(0.048, 0.12), Vector2(0.052, 0.165), Vector2(0.046, 0.165), Vector2(0.03, 0.1)])
	for i in 14:
		var at := _spot(rng, top)
		_add(root, goblet, bright, _at(at.x, at.y, at.z, Vector3(rng.randfn(0, 0.7), rng.randf() * TAU, rng.randfn(0, 0.7)),
				rng.randf_range(0.9, 1.5)))
	var blade := BoxMesh.new()
	blade.size = Vector3(0.045, 0.55, 0.01)
	var guard := BoxMesh.new()
	guard.size = Vector3(0.18, 0.025, 0.03)
	var pommel := SphereMesh.new()
	pommel.radius = 0.022
	pommel.height = 0.044
	pommel.radial_segments = 8
	pommel.rings = 4
	for i in 9:
		var at := _spot(rng, top)
		var lean := Transform3D(Basis.from_euler(Vector3(rng.randfn(0, 0.3), rng.randf() * TAU, rng.randfn(0, 0.3))), at)
		_add(root, blade, steel, lean.translated_local(Vector3(0, 0.2, 0)))
		_add(root, guard, bright, lean.translated_local(Vector3(0, 0.48, 0)))
		_add(root, _rod(0.013, 0.013, 0.13), leather, lean.translated_local(Vector3(0, 0.55, 0)))
		_add(root, pommel, bright, lean.translated_local(Vector3(0, 0.625, 0)))
	var shield := Fx._turned([Vector2(0.2, 0.0), Vector2(0.21, 0.012), Vector2(0.185, 0.026), Vector2(0.06, 0.045),
			Vector2(0.05, 0.07), Vector2(0.0, 0.085)])
	for i in 6:
		var at := _spot(rng, top)
		_add(root, shield, [steel, bright, leather][i % 3], _at(at.x, at.y + 0.04, at.z,
				Vector3(rng.randfn(0, 0.5) + 0.5, rng.randf() * TAU, 0)))
	var parts := [[Fx._turned([Vector2(0.07, 0.0), Vector2(0.078, 0.005), Vector2(0.078, 0.04), Vector2(0.07, 0.045),
			Vector2(0.07, 0.0)]), Transform3D.IDENTITY]]
	var spike := _rod(0.0, 0.016, 0.06, 5)
	for i in 7:
		parts.append([spike, _at(0.074 * cos(TAU * i / 7), 0.07, 0.074 * sin(TAU * i / 7))])
	var crown := _merge(parts)
	for i in 4:
		var at := _spot(rng, top)
		_add(root, crown, bright, _at(at.x, at.y + 0.02, at.z, Vector3(rng.randfn(0, 0.4), rng.randf() * TAU, rng.randfn(0, 0.4)), 1.3))
	var gem := SphereMesh.new()
	gem.radius = 0.035
	gem.height = 0.06
	gem.radial_segments = 6
	gem.rings = 1
	for hue in [[Color(0.75, 0.03, 0.06), Color(0.35, 0.0, 0.02)], [Color(0.04, 0.55, 0.2), Color(0.0, 0.22, 0.07)],
			[Color(0.12, 0.2, 0.8), Color(0.02, 0.06, 0.35)]]:
		var gems := []
		for i in 26:
			var at := _spot(rng, top)
			gems.append(_at(at.x, at.y + 0.02, at.z, Vector3(rng.randf() * 3, rng.randf() * TAU, 0), rng.randf_range(0.6, 1.5)))
		many(root, gem, plain(hue[0], 0.2, 0.08, hue[1]), gems)


# --- bones -------------------------------------------------------------------------------------------------------

## The ribs of something larger than her, arched over the way in, and the skulls of those who came for the gold.
static func bones(root: Node3D, dir: String, rng: RandomNumberGenerator) -> void:
	var bone := painted(dir, "bone", 0.9, Color(0.82, 0.76, 0.66))
	var parts := []
	var knot := SphereMesh.new()
	knot.radius = 0.19
	knot.height = 0.3
	knot.radial_segments = 10
	knot.rings = 5
	for i in 2:
		var z := 15.05 + i * 0.5
		var grow := 1.0 - i * 0.05
		for side in [-1.0, 1.0]:
			if i == 1 and side > 0.0:
				continue  # one broke off
			var path := PackedVector3Array()
			var radii := PackedFloat32Array()
			for k in 15:
				var t := k / 14.0
				var a := lerpf(0.06, 2.42, t)
				path.append(Vector3(11.5 + side * sin(a) * 2.2 * grow, 1.55 + cos(a) * 2.0 * grow, z + sin(t * PI) * 0.12))
				radii.append(lerpf(0.12, 0.025, pow(t, 1.5)) * (1.0 + 0.1 * sin(t * 20.0)))
			_add(root, _tube(path, radii, 10), bone, Transform3D.IDENTITY)
		parts.append([knot, _at(11.5, 1.55 + 2.03 * grow, z, Vector3(0.2, 0, 0))])
		parts.append([_rod(0.015, 0.06, 0.24, 7), _at(11.5, 1.55 + 2.24 * grow, z + 0.05, Vector3(0.45, 0, 0))])
	var fallen := PackedVector3Array()
	var thin := PackedFloat32Array()
	for k in 12:
		var t := k / 11.0
		fallen.append(Vector3(12.75 + t * 1.1, 0.06 + sin(t * PI) * 0.22, 14.9 + t * 0.5))
		thin.append(lerpf(0.08, 0.02, t))
	_add(root, _tube(fallen, thin, 10), bone, Transform3D.IDENTITY)
	_add(root, _merge(parts), bone, Transform3D.IDENTITY)
	var drifts := []
	for spot in [Vector3(9.15, 0, 16.35), Vector3(13.5, 0, 16.4), Vector3(8.2, 0, 14.4), Vector3(15.0, 0, 14.4), Vector3(9.6, 0, 19.3), Vector3(10.4, 0, 15.1)]:
		for i in 9:
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * 0.36
			drifts.append(_at(spot.x + cos(a) * d, 0.045 + maxf(0.0, 0.2 - d) * rng.randf() * 1.1, spot.z + sin(a) * d * 0.7,
					Vector3(rng.randfn(0, 0.4), PI + rng.randfn(0, 0.9), rng.randfn(0, 0.5)), rng.randf_range(0.85, 1.15)))
	var old := StandardMaterial3D.new()
	old.vertex_color_use_as_albedo = true
	old.vertex_color_is_srgb = true
	old.roughness = 0.85
	many(root, _skull(), old, drifts)
	var loose := []
	for i in 46:
		var t: Transform3D = drifts[rng.randi() % drifts.size()]
		loose.append(_at(t.origin.x + rng.randfn(0, 0.22), 0.025, t.origin.z + rng.randfn(0, 0.2),
				Vector3(PI / 2 + rng.randfn(0, 0.15), rng.randf() * TAU, 0)))
	many(root, _rod(0.014, 0.018, 0.26, 6), bone, loose)


## A cranium with sunken sockets and cheeks, facing +z.
static func _skull() -> ArrayMesh:
	var rings := 11
	var sides := 16
	var pts := []
	var cols := []
	for r in rings + 1:
		for s in sides:
			var v := PI * r / rings
			var a := TAU * s / sides
			var d := Vector3(sin(v) * sin(a), cos(v), sin(v) * cos(a))
			var p := d * Vector3(0.062, 0.066, 0.08)
			var c := Color(0.74, 0.66, 0.5).lerp(Color(0.5, 0.4, 0.27), clampf(0.4 - d.y * 0.6, 0, 1))
			if d.y < -0.1 and d.z > 0.0:
				p.y -= 0.028 * d.z
				p.x *= 0.78
			for e in [Vector3(-0.42, -0.02, 0.9), Vector3(0.42, -0.02, 0.9), Vector3(0.0, -0.42, 0.9)]:
				var near := 1.0 - smoothstep(0.12, 0.3 if e.x != 0.0 else 0.2, d.distance_to(e.normalized()))
				p -= d * 0.03 * near
				c = c.lerp(Color(0.04, 0.025, 0.02), near)
			pts.append(p)
			cols.append(c)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings:
		for s in sides:
			var a := r * sides + s
			var b := r * sides + (s + 1) % sides
			for k in [a, b, a + sides, b, b + sides, a + sides]:
				st.set_color(cols[k])
				st.add_vertex(pts[k])
	st.generate_normals()
	return st.commit()


# --- ruins -------------------------------------------------------------------------------------------------------

## Broken columns of whoever ruled here before her, rubble, chains from the dark and the banners of her kills.
static func ruins(root: Node3D, dir: String, rng: RandomNumberGenerator, level_dir: String) -> void:
	var stone := StandardMaterial3D.new()
	var wall := level_dir.path_join("mat_451_0_hd.png")
	stone.albedo_texture = Lair.texture(wall if FileAccess.file_exists(wall) else level_dir.path_join("mat_451_0.png"))
	stone.albedo_color = Color(0.75, 0.7, 0.66)
	stone.uv1_triplanar = true
	stone.uv1_world_triplanar = true
	stone.uv1_scale = Vector3.ONE * 0.8
	stone.roughness = 0.9
	var drum := _fluted()
	var slab := BoxMesh.new()
	slab.size = Vector3(0.62, 0.12, 0.62)
	for c in [[8.9, 14.75, 5], [14.1, 14.75, 7], [6.95, 15.0, 3], [15.95, 15.0, 2]]:
		_add(root, slab, stone, _at(c[0], 0.06, c[1]))
		for i in int(c[2]):
			_add(root, drum, stone, _at(c[0] + rng.randfn(0, 0.008), 0.12 + i * 0.3, c[1] + rng.randfn(0, 0.008),
					Vector3(0, rng.randf() * TAU, 0)))
		# the broken top: a tilted drum
		_add(root, drum, stone, _at(c[0] + 0.03, 0.08 + int(c[2]) * 0.3, c[1], Vector3(0.16, rng.randf() * TAU, 0.14)))
	for f in [[8.3, 15.7, 0.5], [14.85, 15.65, 2.2], [9.6, 14.5, 1.2]]:
		_add(root, drum, stone, _at(f[0], 0.18, f[1], Vector3(PI / 2, f[2], 0)))
	var rocks := []
	for i in 90:
		var side := -1.0 if i % 2 == 0 else 1.0
		var z := rng.randf_range(14.1, 19.0)
		var x := 11.5 + side * ((2.5 if z > 16.0 else 3.1) + rng.randfn(0, 0.22))
		var big := rng.randf_range(0.6, 2.6) if rng.randf() < 0.85 else rng.randf_range(3.0, 4.5)
		rocks.append(_at(x, 0.02 * big, z, Vector3(rng.randf() * TAU, rng.randf() * TAU, 0), big))
	many(root, Fx.debris_meshes("stone")[2], stone, rocks)
	var link := TorusMesh.new()
	link.inner_radius = 0.018
	link.outer_radius = 0.034
	link.rings = 8
	link.ring_segments = 4
	var links := []
	for c in [[9.9, 15.75, 1.5], [13.1, 15.6, 1.2], [10.5, 16.4, 2.5], [12.95, 16.9, 1.9], [9.0, 16.7, 1.3], [12.2, 15.3, 2.4]]:
		for i in int((6.0 - float(c[2])) / 0.052):
			var b := Basis.from_euler(Vector3(PI / 2, 0, 0))
			if i % 2 == 1:
				b = Basis(Vector3.UP, PI / 2) * b
			links.append(Transform3D(b.scaled(Vector3(1, 1.35, 1)),
					Vector3(float(c[0]) + sin(i * 0.15) * 0.006, float(c[2]) + i * 0.052, c[1])))
	many(root, link, plain(Color(0.16, 0.13, 0.11), 0.6, 0.55), links)
	_banners(root, dir)


static func _banners(root: Node3D, dir: String) -> void:
	var cloth := Lair.texture(dir.path_join("nest_banner.png"))
	if cloth == null:
		return
	var m := StandardMaterial3D.new()
	m.albedo_texture = cloth
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var wood := plain(Color(0.14, 0.08, 0.05))
	var ratio := float(cloth.get_width()) / cloth.get_height()
	for b in [[9.0, 16.0, 1.85, 0.1], [13.7, 16.0, 1.85, -0.1], [10.45, 15.12, 1.5, PI], [12.45, 15.05, 1.5, PI]]:
		var h := 1.7 if b[2] > 1.5 else 1.1
		_add(root, _rod(0.02, 0.02, h * ratio + 0.16), wood, Transform3D(Basis(Vector3.UP, b[3]) * Basis(Vector3.BACK, PI / 2),
				Vector3(b[0], float(b[2]) + h * 0.5, b[1])))
		_add(root, _cloth(h * ratio, h), m, Transform3D(Basis(Vector3.UP, PI + float(b[3])), Vector3(b[0], b[2], b[1])))


static func _fluted() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 40
	var rim := func(i: int) -> Vector2:
		var a := TAU * i / n
		return Vector2(cos(a), sin(a)) * (0.21 + 0.014 * cos(a * 10.0))
	for i in n:
		var a: Vector2 = rim.call(i)
		var b: Vector2 = rim.call(i + 1)
		st.set_smooth_group(0)
		for v in [Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(a.x, 0.29, a.y),
				Vector3(b.x, 0, b.y), Vector3(b.x, 0.29, b.y), Vector3(a.x, 0.29, a.y)]:
			st.add_vertex(v)
		st.set_smooth_group(1)
		for v in [Vector3(0, 0.29, 0), Vector3(a.x, 0.29, a.y), Vector3(b.x, 0.29, b.y),
				Vector3(0, 0, 0), Vector3(b.x, 0, b.y), Vector3(a.x, 0, a.y)]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## A hanging cloth with a few folds, facing +z, centred.
static func _cloth(w: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 14:
		for j in 8:
			for o in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				var u: float = (i + o[0]) / 14.0
				var v: float = (j + o[1]) / 8.0
				st.set_uv(Vector2(u, v))
				st.add_vertex(Vector3((u - 0.5) * w, (0.5 - v) * h,
						(sin(u * 11.0) * 0.035 + sin(u * 5.0 + v * 3.0) * 0.03) * (0.25 + v)))
	st.generate_normals()
	return st.commit()


static func eggs(root: Node3D, dir: String) -> void:
	var shell := painted(dir, "egg", 0.34)
	shell.roughness = 0.4
	shell.uv1_world_triplanar = false
	shell.emission_enabled = true
	shell.emission = Color(0.22, 0.05, 0.01)
	var egg := Fx._turned([Vector2(0.0, 0.0), Vector2(0.07, 0.015), Vector2(0.115, 0.06), Vector2(0.135, 0.12), Vector2(0.13, 0.19),
			Vector2(0.105, 0.26), Vector2(0.07, 0.31), Vector2(0.03, 0.335), Vector2(0.0, 0.34)])
	for e in [[8.95, 16.95, 0.1, 1.4], [9.3, 17.1, -0.18, 1.15], [8.9, 17.4, 0.2, 1.25], [9.25, 17.5, -0.1, 1.05],
			[13.45, 16.95, 0.15, 1.35], [13.6, 17.35, -0.2, 1.1], [13.25, 17.3, 0.1, 0.95]]:
		_add(root, egg, shell, _at(e[0], 0.04, e[1], Vector3(e[2], float(e[0]) * 7.0, float(e[2]) * 0.7), e[3]))
