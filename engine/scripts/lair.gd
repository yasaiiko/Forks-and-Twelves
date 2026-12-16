class_name Lair
extends RefCounted
## The Dragon's Lair (map_hub) in the remaster: Gaya as a huge 3D model on her hoard, in a cavern raised into a dome,
## among giant ribs, broken columns, chains, banners, eggs and candles. The model and the painted textures are
## optional files in gamedata/models (tools/gaya_model.py, tools/nest_textures.py); without them the original sprite
## stays. Positions are in tiles: x = column, z = row. The props are in lair_props.gd.

const MAP := "map_hub"
const GAYA_AT := Vector3(11.35, 0.06, 19.3)  # her claws; the body lies south of them, the head reaches out north
const GAYA_SIZE := 3.75  # with her neck bowed (gaya.gdshader), her face fills the view from the tile where you talk
const GAYA_TURN := 0.0
const GAYA_LAYER := 1 << 5  # render layer of her own lights
## Tiles under her body, and those she cuts off.
const GAYA_TILES := [Vector2i(17, 11), Vector2i(18, 10), Vector2i(18, 11), Vector2i(18, 12), Vector2i(19, 9), Vector2i(19, 10),
		Vector2i(19, 11), Vector2i(19, 12), Vector2i(20, 9), Vector2i(20, 10), Vector2i(20, 11), Vector2i(21, 9),
		Vector2i(21, 10), Vector2i(21, 11), Vector2i(21, 12), Vector2i(22, 9), Vector2i(22, 10), Vector2i(22, 11),
		Vector2i(22, 12), Vector2i(23, 9), Vector2i(23, 10), Vector2i(23, 11), Vector2i(23, 12)]
## Tiles that must stay empty: the ways round her.
const KEEP_CLEAR := [Vector2i(17, 11), Vector2i(19, 13), Vector2i(20, 13)]
## The original's thirteen heaps of gold (things of type 184): row, column, height of their foot above the floor.
const HOARD := [[17.8, 10.8, 0.0], [17.8, 12.2, 0.0], [19.8, 10.8, -0.19], [19.8, 11.6, -0.19], [20.5, 12.6, 0.0],
		[20.8, 10.8, 0.12], [20.8, 13.2, -0.19], [21.2, 13.5, 0.0], [21.8, 9.8, 0.44], [21.8, 12.8, 0.44],
		[22.8, 10.8, 0.75], [22.8, 12.8, 0.44], [23.8, 9.8, 1.06]]


static func models_dir(level_dir: String) -> String:
	return level_dir.path_join("../../models").simplify_path()


static func available(level_dir: String) -> bool:
	return FileAccess.file_exists(models_dir(level_dir).path_join("gaya.bin"))


static func _bump(x: float, z: float) -> float:
	var d := Vector2((x - 11.5) / 5.2, (z - 17.8) / 5.6).length()
	return 1.0 - smoothstep(0.45, 1.0, d)


## Raises the cavern over the nest into a dome and widens the passage she lies in. Works on level.json positions
## (64 units per tile) before the mesh is built.
static func reshape(data: Dictionary) -> void:
	move_loot(data)
	for s in data["surfaces"]:
		var p: Array = s["pos"]
		for i in range(0, p.size(), 3):
			var x := float(p[i]) / 64.0
			var z := float(p[i + 1]) / 64.0
			var b := _bump(x, z)
			if b > 0.0 and float(p[i + 2]) > 60.0:
				p[i + 2] = float(p[i + 2]) + (float(p[i + 2]) - 60.0) * b * 3.3
			# The passage's side walls (rows 17-18) give way outwards; the far faces of the rock stay put.
			var row := smoothstep(15.5, 16.0, z) * (1.0 - smoothstep(18.8, 19.6, z))
			var left := maxf(row, smoothstep(15.5, 16.0, z) * (1.0 - smoothstep(21.6, 22.6, z)))  # room for her wing
			if left > 0.0:
				if x > 7.7 and x < 10.9:
					p[i] = float(p[i]) - 64.0 * left * 1.85 * smoothstep(7.7, 9.9, x) * (1.0 - smoothstep(10.3, 10.9, x))
				elif x > 12.3 and x < 15.0:
					p[i] = float(p[i]) + 64.0 * row * 1.5 * smoothstep(12.3, 12.8, x) * (1.0 - smoothstep(13.1, 15.0, x))


## Flat walls the original hides inside the rock of the passage, bare once it is widened.
static func hides_wall(x: float, z: float) -> bool:
	return x > 8.6 and x < 14.2 and z > 15.9 and z < 19.1


## Height of the gold above the floor, in tiles.
static func hoard_height(x: float, z: float) -> float:
	var sum := 0.0
	var weight := 1e-4
	for h in HOARD:
		var d2: float = pow(x - float(h[1]), 2.0) + pow(z - float(h[0]), 2.0)
		var w := exp(-d2 / 0.9)
		sum += w * (float(h[2]) + 0.42)
		weight += w
	var out := sum / weight * clampf(weight * 1.6, 0.0, 1.0)
	out *= smoothstep(16.7, 18.2, z) * smoothstep(8.6, 9.6, x) * (1.0 - smoothstep(13.6, 14.8, x))
	return maxf(out, 0.0)


## What lay where she now lies (pick-ups and chests) moves to the nearest free tile of the hoard.
static func move_loot(data: Dictionary) -> void:
	var taken := {}
	var buried := []
	for t in data["things"]:
		if not str(t.get("kind", "")) in ["item", "breakable"]:
			continue
		var at := Vector2i(int(t["y"]) / 64, int(t["x"]) / 64)
		if at in GAYA_TILES:
			buried.append(t)
		else:
			taken[at] = true
	for t in buried:
		var at := Vector2i(int(t["y"]) / 64, int(t["x"]) / 64)
		var best := Vector2i(-1, -1)
		for r in range(17, 24):
			for c in range(9, 16):
				var cell := Vector2i(r, c)
				var open: bool = (int(data["tiles"][r * 32 + c]) & Grid.SOLID_BIT) == 0 \
						and int(data["move_block"][r * 32 + c]) != 15
				if open and not taken.has(cell) and not cell in GAYA_TILES and not cell in KEEP_CLEAR \
						and (best.x < 0 or (cell - at).length_squared() < (best - at).length_squared()):
					best = cell
		if best.x >= 0:
			taken[best] = true
			t["x"] = best.y * 64 + 32
			t["y"] = best.x * 64 + 32


static func on_hoard(cell: Vector2i) -> bool:
	return cell.x >= 17 and cell.x <= 24 and cell.y >= 9 and cell.y <= 14


## The player climbs the hoard; nobody walks through the dragon.
static func shape_grid(g: Grid) -> void:
	for r in range(19, 25):
		for c in range(9, 15):
			if g.is_walkable(Vector2i(r, c)):
				var i := r * g.size + c
				g.floor_height[i] = maxf(g.floor_height[i], snappedf(hoard_height(c + 0.5, r + 0.5), 0.01))
	for cell in GAYA_TILES:
		g.move_block[cell.x * g.size + cell.y] = 15
		for d in 4:
			var n: Vector2i = cell - Grid.DIRS[d]
			g.move_block[n.x * g.size + n.y] |= 1 << d


static func texture(path: String) -> ImageTexture:
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Builds everything under `layer`. Returns the dragon's node (the record of the original's "Gaya" thing keeps it).
static func build(layer: Node3D, level_dir: String, lights: Array, quality: int) -> Node3D:
	var dir := models_dir(level_dir)
	var root := Node3D.new()
	root.name = "Lair"
	layer.add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1993
	var gaya := _gaya(root, dir)
	LairProps.hoard(root, dir, rng, quality)
	LairProps.bones(root, dir, rng)
	LairProps.ruins(root, dir, rng, level_dir)
	LairProps.eggs(root, dir)
	_fires(root, lights, rng)
	_air(root, quality)
	return gaya


static func _gaya(root: Node3D, dir: String) -> Node3D:
	var f := FileAccess.open(dir.path_join("gaya.bin"), FileAccess.READ)
	var nv := f.get_32()
	var ni := f.get_32()
	var p := f.get_buffer(nv * 12).to_float32_array()
	var n := f.get_buffer(nv * 12).to_float32_array()
	var u := f.get_buffer(nv * 8).to_float32_array()
	var w := f.get_buffer(nv * 16).to_float32_array()
	var index := f.get_buffer(ni * 4).to_int32_array()
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	pos.resize(nv)
	nor.resize(nv)
	uv.resize(nv)
	col.resize(nv)
	for i in nv:
		pos[i] = Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2])
		nor[i] = Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2])
		uv[i] = Vector2(u[i * 2], u[i * 2 + 1])
		col[i] = Color(w[i * 4], w[i * 4 + 1], w[i * 4 + 2], w[i * 4 + 3])
	for i in range(0, ni, 3):  # Godot's front faces wind clockwise
		var t := index[i + 1]
		index[i + 1] = index[i + 2]
		index[i + 2] = t
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nor
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = index
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_tangents()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/gaya.gdshader")
	mat.set_shader_parameter("skin", texture(dir.path_join("gaya.png")))
	mat.set_shader_parameter("relief", texture(dir.path_join("gaya_n.png")))
	var mi := MeshInstance3D.new()
	mi.name = "GayaModel"
	# Simpler versions for when she is small on screen (the engine picks by distance).
	var detail := ImporterMesh.new()
	detail.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	detail.generate_lods(25.0, 60.0, [])
	mi.mesh = detail.get_mesh()
	mi.material_override = mat
	mi.extra_cull_margin = 1.0
	mi.layers = 1 | GAYA_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # three torches would draw her six times each
	# She faces north (-z), towards the hall.
	mi.transform = Transform3D(Basis(Vector3.UP, PI + GAYA_TURN) * Basis.from_scale(Vector3.ONE * GAYA_SIZE), GAYA_AT)
	root.add_child(mi)
	return mi


static func _fires(root: Node3D, lights: Array, rng: RandomNumberGenerator) -> void:
	# Two great braziers flank her, light from below.
	for x in [9.55, 13.15]:
		var stand := Fx.torch_stand()
		stand.position = Vector3(x, 0, 16.3)
		stand.scale = Vector3(1.9, 1.25, 1.9)
		root.add_child(stand)
		var fire := Fx.fire(2.3)
		fire.position = Vector3(x, 0.76, 16.3)
		root.add_child(fire)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.5, 0.2)
		l.light_energy = 1.05
		l.omni_range = 5.0
		l.omni_attenuation = 0.7
		l.light_specular = 0.35
		l.light_volumetric_fog_energy = 0.7
		l.position = fire.position + Vector3(0, 0.35, -0.6)
		l.set_meta("base_energy", l.light_energy)
		root.add_child(l)
		lights.append(l)
	# Two beams on her alone, so she stands out from the dark rock: a cold one from a crack in the dome along her
	# horns and back, a warm one from the braziers' side on her face and chest.
	for b in [[Vector3(12.6, 5.6, 21.6), Vector3(11.35, 2.0, 19.4), 46.0, 3.2, Color(0.5, 0.66, 1.0)],
			[Vector3(10.3, 1.7, 15.0), Vector3(11.35, 1.5, 18.9), 38.0, 5.5, Color(1.0, 0.8, 0.58)]]:
		var beam := SpotLight3D.new()
		beam.light_color = b[4]
		beam.light_energy = b[3]
		beam.spot_range = 7.5
		beam.spot_angle = b[2]
		beam.spot_angle_attenuation = 1.6
		beam.spot_attenuation = 0.5
		beam.light_specular = 0.3
		beam.light_volumetric_fog_energy = 0.25
		beam.light_cull_mask = GAYA_LAYER
		beam.transform = Transform3D(Basis.IDENTITY, b[0]).looking_at(b[1])
		root.add_child(beam)
	# Embers glow under the gold beside her.
	var ember := OmniLight3D.new()
	ember.light_color = Color(1.0, 0.22, 0.05)
	ember.light_energy = 1.3
	ember.omni_range = 3.2
	ember.position = Vector3(11.3, 0.5, 18.9)
	root.add_child(ember)
	# The treasure chamber behind her.
	var back := OmniLight3D.new()
	back.light_color = Color(1.0, 0.66, 0.34)
	back.light_energy = 1.5
	back.omni_range = 5.0
	back.omni_attenuation = 0.7
	back.position = Vector3(12.4, 2.2, 22.0)
	root.add_child(back)
	# Candles in clusters, with their own small flames; one light for each side of the hall.
	for x in [8.7, 14.4]:
		var c := OmniLight3D.new()
		c.light_color = Color(1.0, 0.58, 0.26)
		c.light_energy = 1.1
		c.omni_range = 3.6
		c.omni_attenuation = 0.8
		c.light_specular = 0.15
		c.position = Vector3(x, 0.55, 15.35)
		root.add_child(c)
	var candle := CylinderMesh.new()
	candle.top_radius = 0.02
	candle.bottom_radius = 0.026
	candle.height = 1.0
	candle.radial_segments = 8
	candle.rings = 0
	var sticks := []
	for c in [[9.45, 14.95], [13.55, 14.95], [10.15, 16.05], [12.75, 16.1], [8.35, 15.3], [14.65, 15.3]]:
		for i in 5:
			var h := rng.randf_range(0.06, 0.2)
			var at := Vector3(float(c[0]) + rng.randfn(0, 0.07), h * 0.5, float(c[1]) + rng.randfn(0, 0.07))
			sticks.append(Transform3D(Basis.from_scale(Vector3(1, h, 1)), at))
			var flame := Fx.fire(0.22)
			flame.get_child(1).free()  # no embers from a candle
			flame.position = at + Vector3(0, h * 0.5, 0)
			root.add_child(flame)
	LairProps.many(root, candle, LairProps.plain(Color(0.72, 0.62, 0.45), 0.0, 0.6, Color(0.1, 0.05, 0.02)), sticks)


## The two torches the original sets before her fade beside the braziers; the rest of the cave keeps its light.
static func tune(lights: Array) -> void:
	for l in lights:
		if absf(l.position.z - 16.5) < 0.3 and absf(absf(l.position.x - 11.5) - 1.0) < 0.3:
			l.light_energy *= 0.3
			l.set_meta("base_energy", l.light_energy)


static func _air(root: Node3D, quality: int) -> void:
	var sparks := GPUParticles3D.new()
	sparks.amount = 70
	sparks.lifetime = 5.0
	sparks.preprocess = 5.0
	sparks.position = Vector3(11.5, 0.4, 18.0)
	sparks.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 6, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(2.2, 0.2, 1.8)
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = 0.15
	pm.initial_velocity_max = 0.5
	pm.gravity = Vector3(0, 0.08, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.5
	pm.color_ramp = Fx._ramp([Color(1, 0.6, 0.2, 0.0), Color(1, 0.5, 0.15, 1.0), Color(0.9, 0.15, 0.02, 0.0)], [0.0, 0.15, 1.0])
	sparks.process_material = pm
	sparks.draw_pass_1 = Fx._particle_mesh(0.022)
	root.add_child(sparks)
	if quality >= 2:
		# Smoke lying over the gold.
		var fog := FogVolume.new()
		fog.size = Vector3(7, 0.9, 7)
		fog.position = Vector3(11.5, 0.3, 18.0)
		var fm := FogMaterial.new()
		fm.density = 0.05
		fm.albedo = Color(0.55, 0.42, 0.34)
		fm.edge_fade = 0.6
		fm.height_falloff = 1.2
		fog.material = fm
		root.add_child(fog)
