class_name LevelLoader
extends RefCounted
## Builds a level scene from <levels_dir>/<map>/level.json (written by tools/export_level.py).
##
## level.json uses game units and axes (X east, Y south, Z up, one tile = 64).
## Godot space: x = X / 64, y = Z / 64, z = Y / 64 (one tile = 1 unit).

## World size of one sprite pixel, in tiles. 0.5 game units per pixel: a 96 px monster is 0.75 tiles tall.
const SPRITE_PIXEL_SIZE := 0.5 / 64.0
## Upscale factor of *_hd.png remaster textures.
const HD_SCALE := 4.0

## Light emitted by placed things in remaster mode: name -> [color, energy, range in tiles].
const BAKED_LIGHT_LIFT := 0.5  # 0 = DS baked lighting as is, 1 = ignore it (unlit corridors then vanish)
const SHADOW_BUDGET := 3  # torches casting shadows at once: the nearest to the player (see main.gd)
const LIGHTS := {
	"Torchiere": [Color(1.0, 0.64, 0.34), 1.9, 5.0],
	"Sconce": [Color(1.0, 0.62, 0.32), 1.5, 4.5],
	"Fire": [Color(1.0, 0.5, 0.2), 2.5, 5.0],
	"Oven": [Color(1.0, 0.45, 0.15), 2.5, 4.5],
	"Lava": [Color(1.0, 0.35, 0.08), 2.0, 4.0],
	"Lavafall": [Color(1.0, 0.35, 0.08), 3.0, 6.0],
	"Geothermal Vent": [Color(1.0, 0.4, 0.12), 1.5, 3.5],
}

const POTIONS := ["Health", "Lg. Health", "Strength", "Accuracy", "Defense", "Haste", "Remedy", "Troll's Blood",
		"Avoidance", "Invisibility", "Parasitic Brew", "Elven Ale", "Dwarven Ale", "Sarbok's Brew"]

## Flame effects per light source name: [scale, height above the floor in tiles].
const FLAMES := {"Torchiere": [1.0, Fx.TORCH_TOP], "Fire": [2.6, 0.08], "Oven": [2.0, 0.3]}

## Remaster mode: per-pixel lighting, normal maps, light sources. Classic mode keeps the DS look.
var no_shadows := false  # benchmark switch
var remaster := true
## 0 low, 1 medium, 2 high, 3 ultra (see main.gd).
var quality := 2
var lights: Array[OmniLight3D] = []
var _niches := {}
var lair := false  # the Dragon's Lair with its 3D Gaya (lair.gd)
var data: Dictionary = {}
var triangle_count := 0
var error := ""


func load_level(levels_dir: String, map_name: String) -> Node3D:
	var dir := levels_dir.path_join(map_name)
	var text := FileAccess.get_file_as_string(dir.path_join("level.json"))
	if text.is_empty():
		error = "Cannot read %s. Run tools/export_level.py first." % dir.path_join("level.json")
		return null
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		error = "Invalid level.json in %s" % dir
		return null
	data = parsed
	lair = remaster and map_name == Lair.MAP and Lair.available(dir)
	if lair:
		Lair.reshape(data)

	var root := Node3D.new()
	root.name = map_name
	var mesh := ArrayMesh.new()
	var materials: Array = data["materials"]
	var scale := 1.0 / float(data.get("tile_size", 64))
	triangle_count = 0
	for surf in data["surfaces"]:
		var pos: Array = surf["pos"]
		var uv: Array = surf["uv"]
		var col: Array = surf["col"]
		var n := pos.size() / 3
		var arrays := _surface_arrays(pos, uv, col, scale)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(dir, materials[int(surf["material"])]))
		triangle_count += n / 3
	var mi := MeshInstance3D.new()
	mi.name = "Geometry"
	mi.mesh = mesh
	root.add_child(mi)
	root.add_child(_build_things(dir, scale))
	_soften_clusters()
	if lair:
		Lair.tune(lights)
	root.add_child(_build_doors(dir, scale))
	return root


## Door panels (drawn on their BSP line, like the original). Returns via `doors`: cell -> Node3D.
var doors := {}


func _build_doors(dir: String, scale: float) -> Node3D:
	var layer := Node3D.new()
	layer.name = "Doors"
	doors = {}
	var g := grid()
	var mats := {}
	for d in data.get("doors", []):
		var png: String = d["texture"]
		if not mats.has(png):
			mats[png] = _material(dir, {"texture": png, "transparent": true})
		var x1 := float(d["x1"]) * scale
		var y1 := float(d["y1"]) * scale
		var x2 := float(d["x2"]) * scale
		var y2 := float(d["y2"]) * scale
		var cell := Vector2i(int(d["row"]), int(d["col"]))
		var quad := QuadMesh.new()
		quad.size = Vector2(Vector2(x2 - x1, y2 - y1).length(), 1.0)
		quad.center_offset = Vector3(0, 0.5, 0)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[png]
		mi.position = Vector3((x1 + x2) / 2.0, g.floor_at(cell), (y1 + y2) / 2.0)
		if abs(x2 - x1) < abs(y2 - y1):
			mi.rotation.y = PI / 2.0
		mi.name = "Door_%d" % int(d["line"])
		layer.add_child(mi)
		doors[cell] = mi
	# Static walls drawn from BSP lines (tools/export_level.py line_walls): one tile high, both faces.
	for w in data.get("line_walls", []):
		if lair and Lair.hides_wall((float(w["x1"]) + float(w["x2"])) / 128.0, (float(w["y1"]) + float(w["y2"])) / 128.0):
			continue
		var png: String = w["texture"]
		# The same shader as a mesh material has the remastered HD texture and its relief maps: use that one.
		var mesh_png := "mat_%s_0.png" % png.get_basename().get_slice("_", 2)
		if FileAccess.file_exists(dir.path_join(mesh_png)):
			png = mesh_png
		if not mats.has(png):
			mats[png] = _material(dir, {"texture": png, "transparent": false})
		var a := Vector2(float(w["x1"]), float(w["y1"])) * scale
		var b := Vector2(float(w["x2"]), float(w["y2"])) * scale
		var quad := QuadMesh.new()
		quad.size = Vector2(a.distance_to(b), 1.0)
		quad.center_offset = Vector3(0, 0.5, 0)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[png]
		var mid := (a + b) * 0.5
		mi.position = Vector3(mid.x, float(w.get("floor", 0.0)) * scale, mid.y)
		mi.rotation.y = -atan2(b.y - a.y, b.x - a.x)
		layer.add_child(mi)
	return layer


func grid() -> Grid:
	var g := Grid.new(data.get("tiles", []), int(data.get("grid", 32)), data.get("floor", []), data.get("move_block", []))
	for key in data.get("stand", {}):
		var rc: PackedStringArray = str(key).split(",")
		var o: Array = data["stand"][key]
		g.stand[Vector2i(int(rc[0]), int(rc[1]))] = Vector2(float(o[0]), float(o[1])) / 64.0
	# Iron gates and stake fences close the tile edge they stand on (you talk through the bars, you don't pass).
	for t in fences():
		if int(t["type"]) == GOLDEN_FENCE:
			continue
		var e := fence_edge(t)
		var a: Vector2i = e[0]
		var b: Vector2i = e[1]
		var d: int = e[2]
		for pair in [[a, d], [b, (d + 2) % 4]]:
			var c: Vector2i = pair[0]
			if c.x >= 0 and c.y >= 0 and c.x < g.size and c.y < g.size:
				g.move_block[c.x * g.size + c.y] |= 1 << int(pair[1])
	if lair:
		Lair.shape_grid(g)
	return g


## Gates, grilles and fences: panel things with no kind, standing on a tile edge (flags 0x20: the panel runs
## north-south along x; 0xA0: east-west along y), one tile long, centred on (x, y). Panel 168 is the iron gate of
## level 1, 166 a golden fence, 169 a row of stakes.
## Panels 0 (a white blob) and 241 (blank) are markers: never drawn, and they close nothing (they stood on the only
## way to the exits of levels 2 and 8). The golden fence of level 3 is drawn but stands on the only way on, where
## the original has no blocking line: you walk through.
const MARKERS := [0, 241]
const GOLDEN_FENCE := 166


func fences() -> Array:
	var out: Array = []
	for t in data.get("things", []):
		if t.has("panel") and not t.has("z") and str(t.get("kind", "")) == "" and int(t.get("flags", 0)) & 0x20 \
				and not int(t["type"]) in MARKERS:
			out.append(t)
	return out


## The two tiles a fence separates and the direction from the first to the second (0 N 1 E 2 S 3 W).
static func fence_edge(t: Dictionary) -> Array:
	var x := float(t["x"])
	var y := float(t["y"])
	if int(t.get("flags", 0)) & 0x80:  # east-west, on the line y
		var col := int(x / 64.0)
		var row := int(round(y / 64.0))
		return [Vector2i(row - 1, col), Vector2i(row, col), 2]
	var row2 := int(y / 64.0)
	var col2 := int(round(x / 64.0))
	return [Vector2i(row2, col2 - 1), Vector2i(row2, col2), 1]


## Spawn tile and facing from the level header, or null when the level has none.
func spawn():
	var s = data.get("spawn")
	if s == null or (int(s["row"]) == 0 and int(s["col"]) == 0):
		return null
	return s


## Billboard sprites for every placed thing that has one. Frames 0-1 are the idle animation.
var sprite_count := 0
var prop_count := 0
## One record per placed thing: {thing: Dictionary, cell: Vector2i, nodes: Array[Node3D], sprite: Sprite3D}.
var entities: Array = []


func _prop_mesh(dir: String, m: Dictionary, scale: float) -> ArrayMesh:
	var pos: Array = m["pos"]
	var uv: Array = m["uv"]
	var col: Array = m["col"]
	var arrays := _surface_arrays(pos, uv, col, scale)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := _material(dir, {"texture": m["texture"], "transparent": true})
	var alpha := float(m.get("alpha", 1.0))
	if alpha < 0.99:
		# Glass and other translucent parts (polygon alpha from the shader bytecode).
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Remaster glass: thinner and cooler than the DS half-alpha so the contents show through.
		mat.albedo_color = Color(0.85, 0.92, 1.0, alpha * (0.4 if remaster else 1.0))
		mat.roughness = 0.05
		mat.metallic_specular = 1.0
	mesh.surface_set_material(0, mat)
	return mesh


## Torches set close together (three round Gaya's nest) add up until the walls burn white: each light loses
## energy for every other light within a few tiles.
func _soften_clusters() -> void:
	for l in lights:
		var near := 0
		for o in lights:
			if o != l and o.position.distance_to(l.position) < 2.5:
				near += 1
		if near > 0:
			l.light_energy /= 1.0 + 0.45 * near
			l.set_meta("base_energy", l.light_energy)


## How far to shift something standing on a tile edge or corner so that it clears the solid tiles around it.
func _off_walls(g: Grid, at: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for d in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
		var p: Vector3 = at + d * 0.2
		if g.at(Vector2i(int(floor(p.z)), int(floor(p.x)))) == Grid.WALL:
			push -= d
	return push.normalized() * 0.16 if push.length() > 0.1 else Vector3.ZERO


## A brazier in its stone niche, flat on the wall at the tile edge and facing the open side. Returns that side's
## direction.
func _add_niche(layer: Node3D, dir: String, t: Dictionary, g: Grid, scale: float) -> Vector3:
	var at := Vector3(float(t["x"]) * scale, 0, float(t["y"]) * scale)
	var along_x := int(t["y"]) % 64 == 0  # on a north or south edge
	var out := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
	var ahead := at + out * 0.5
	var behind := at - out * 0.5
	var cell := Vector2i(int(floor(ahead.z)), int(floor(ahead.x)))
	var other := Vector2i(int(floor(behind.z)), int(floor(behind.x)))
	# The lower tile code is the open one (0 floor, 5 wall; 1 and 2 block but have no wall there).
	if g.at(other) < g.at(cell):
		out = -out
		cell = other
	var info: Dictionary = t["wall_art"]
	var png := dir.path_join(str(info["texture"]))
	var hd := png.get_basename() + "_hd.png"
	if FileAccess.file_exists(hd):
		png = hd
	if not _niches.has(png):
		var img := Image.load_from_file(png)
		if img == null:
			return out
		img.generate_mipmaps()
		_niches[png] = ImageTexture.create_from_image(img)
	var sp := Sprite3D.new()
	sp.name = "Niche"
	sp.texture = _niches[png]
	sp.hframes = int(info["frames"])
	sp.pixel_size = 64.0 * scale / _niches[png].get_height()
	sp.shaded = false  # its glow is painted
	sp.modulate = Color(0.95, 0.92, 0.9)
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sp.position = Vector3(at.x, g.floor_at(cell) + 32.0 * scale, at.z) + out * 0.012
	sp.rotation.y = atan2(out.x, out.z)
	sp.set_meta("idle_frames", int(info["frames"]))  # main.gd cycles them
	layer.add_child(sp)
	return out


## The part of a model that sits highest (its lowest point is the highest): the roast on its spit, above the
## wooden stand, which must stay still.
func _highest_part(parts: Array, cache: Dictionary) -> String:
	var best := ""
	var best_y := -INF
	for part in parts:
		if cache.has(part) and cache[part]:
			var y: float = cache[part].get_aabb().position.y
			if y > best_y:
				best_y = y
				best = part
	return best


const CAGE_TOP := 56.0  # game units above its foot: the ring it hangs from
const LEVER_PIN := Vector3(13, 22, 12)  # the handle's axle on the plate (x out of the wall)
const LEVER_UP := 1.45  # radians


## A slow swing, never quite the same twice.
func _sway(node: Node3D) -> void:
	for axis in ["rotation:x", "rotation:z"]:
		var reach := randf_range(0.05, 0.1)
		var half := randf_range(1.3, 1.9)
		var tw := node.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(node, axis, reach, half).from(-reach)
		tw.tween_property(node, axis, -reach, half)


## Levers stand on a tile's edge: against that wall, looking at the side you can stand on, at that floor's height.
func _hang_on_wall(node: Node3D, t: Dictionary, g: Grid, scale: float) -> void:
	var col := float(t["x"]) / 64.0
	var line := float(t["y"]) / 64.0
	var across := is_equal_approx(col, roundf(col))  # on a north-south wall
	var sides := [[Vector2i(int(line), int(roundf(col))), 0.0], [Vector2i(int(line), int(roundf(col)) - 1), PI]] if across \
			else [[Vector2i(int(roundf(line)) - 1, int(col)), PI / 2], [Vector2i(int(roundf(line)), int(col)), -PI / 2]]
	var best: Array = sides[0]
	var score := INF
	for s in sides:
		var value := g.floor_at(s[0]) + (0.0 if g.is_walkable(s[0]) else 100.0) + (1.0 if g.at(s[0]) & 1 else 0.0)
		if value < score:
			score = value
			best = s
	node.rotation.y = best[1]
	node.position = Vector3(float(t["x"]) * scale, g.floor_at(best[0]), float(t["y"]) * scale)


func _build_things(dir: String, scale: float) -> Node3D:
	var layer := Node3D.new()
	layer.name = "Things"
	var textures := {}
	var g := grid()
	sprite_count = 0
	prop_count = 0
	entities = []
	var prop_cache := {}
	var sprite_materials := {}
	var props: Dictionary = data.get("props", {})
	for t in data.get("things", []):
		var cell0 := Vector2i(int(t["y"]) / 64, int(t["x"]) / 64)
		var key := str(int(t["type"]))  # JSON numbers are floats
		var record := {"thing": t, "cell": cell0, "nodes": [], "sprite": null}
		entities.append(record)
		var base_pos := Vector3(float(t["x"]) * scale, g.floor_at(cell0), float(t["y"]) * scale)
		# Decorations carry a height (wall and ceiling mounted things).
		var lift := float(t.get("z", 0)) * scale
		# Loot and breakables (coins, bags, chests) carry an absolute height where 64 is the base floor: they rest
		# on the floor or on a pile, never a tile up in the air. Hung and wall-mounted decorations keep z as a lift.
		if t.has("z") and str(t.get("kind", "")) in ["item", "breakable"]:
			lift = max(0.0, (float(t["z"]) - 64.0) * scale - g.floor_at(cell0))
		if lair and Lair.on_hoard(cell0) and str(t.get("kind", "")) in ["item", "breakable"]:
			lift = Lair.hoard_height(base_pos.x, base_pos.z) - g.floor_at(cell0)
		if remaster and LIGHTS.has(str(t.get("name", ""))):
			var spec: Array = LIGHTS[str(t["name"])]
			var light := OmniLight3D.new()
			light.light_color = spec[0]
			light.light_energy = spec[1]
			light.omni_range = spec[2]
			# A gentle falloff and hardly any gloss: the room stays as bright, but a wall beside a torch no longer
			# burns white with a wet-looking streak down it.
			light.omni_attenuation = 0.8
			light.light_specular = 0.15
			light.shadow_enabled = false  # main.gd gives shadows to the SHADOW_BUDGET nearest lights
			# Distant lights drop their shadows first, then fade out: busy levels (the Forge) stay fast.
			light.distance_fade_enabled = true
			light.distance_fade_begin = 7.0 if quality < 3 else 10.0
			light.distance_fade_shadow = 4.0 if quality < 3 else 6.0
			light.distance_fade_length = 3.0
			light.light_volumetric_fog_energy = 1.5
			# Like sprites, lights carry an absolute height where 64 is the base floor.
			var foot := base_pos
			if t.has("z"):
				foot.y = maxf(foot.y, (float(t["z"]) - 64.0) * scale)
			light.position = foot + Vector3(0, 0.7, 0)
			if FLAMES.has(str(t["name"])):
				var f: Array = FLAMES[str(t["name"])]
				if str(t["name"]) == "Torchiere":
					foot += _off_walls(g, foot)
					var stand := Fx.torch_stand()
					stand.position = foot
					stand.rotation.y = float(entities.size())  # no two alike
					layer.add_child(stand)
				var fire := Fx.fire(f[0])
				fire.position = foot + Vector3(0, f[1], 0)
				layer.add_child(fire)
				light.position = fire.position + Vector3(0, 0.12, 0)
			if t.has("wall_art"):
				var out := _add_niche(layer, dir, t, g, scale)
				light.position = foot + out * 0.32 + Vector3(0, 0.45, 0)
				if int(t["type"]) == 3:
					light.light_color = Color(0.36, 0.55, 1.0)  # these burn blue
			light.set_meta("base_energy", spec[1])
			layer.add_child(light)
			lights.append(light)
		if remaster and str(t.get("name", "")) == "Fire Portal":
			# The DS portal burns: a ring of fire over its spiked rim, lighting the cave orange.
			var pf := Fx.portal()
			pf.position = base_pos + Vector3(0, 0.04, 0)
			pf.set_meta("portal_lit", true)
			layer.add_child(pf)
			record["nodes"].append(pf)
			var pe := Fx.portal_embers()  # dormant look (Game.light_portals picks one)
			pe.position = pf.position
			pe.set_meta("portal_lit", false)
			pe.visible = false
			layer.add_child(pe)
			record["nodes"].append(pe)
			var pl := OmniLight3D.new()
			pl.light_color = Color(1.0, 0.5, 0.18)
			pl.light_energy = 2.2
			pl.omni_range = 4.0
			pl.omni_attenuation = 1.4
			pl.shadow_enabled = false
			pl.distance_fade_enabled = true
			pl.distance_fade_begin = 7.0 if quality < 3 else 10.0
			pl.distance_fade_length = 3.0
			pl.position = base_pos + Vector3(0, 0.5, 0)
			pl.set_meta("base_energy", pl.light_energy)
			pl.set_meta("portal_light", true)
			record["nodes"].append(pl)
			layer.add_child(pl)
			lights.append(pl)
		if props.has(key):
			var potion := remaster and str(t.get("name", "")) in POTIONS
			var holder: Node3D = null
			var swing: Node3D = null
			if potion:
				# Potions float, turn slowly and bubble so they read as pick-ups.
				holder = Node3D.new()
				holder.position = base_pos + Vector3(0, lift, 0)
				layer.add_child(holder)
				var bub := Fx.bubbles()
				bub.position = Vector3(0, 0.12, 0)
				holder.add_child(bub)
				var tw := holder.create_tween().set_loops()
				tw.tween_property(holder, "position:y", holder.position.y + 0.04, 1.2).set_trans(Tween.TRANS_SINE)
				tw.tween_property(holder, "position:y", holder.position.y, 1.2).set_trans(Tween.TRANS_SINE)
				var spin := holder.create_tween().set_loops()
				spin.tween_property(holder, "rotation:y", TAU, 6.0).from(0.0)
				record["nodes"].append(holder)
			for part in props[key]:
				if not prop_cache.has(part):
					prop_cache[part] = _prop_mesh(dir, data["prop_meshes"][part], scale)
			for part in props[key]:
				var mi := MeshInstance3D.new()
				mi.mesh = prop_cache[part]
				if holder:
					holder.add_child(mi)
				elif str(t.get("name", "")) == "Cage":
					# Hung from the ceiling: it swings from its ring, each one at its own pace.
					if swing == null:
						swing = Node3D.new()
						swing.position = base_pos + Vector3(0, lift + CAGE_TOP * scale, 0)
						layer.add_child(swing)
						_sway(swing)
						record["nodes"].append(swing)
					mi.position = Vector3(0, -CAGE_TOP * scale, 0)
					swing.add_child(mi)
				elif str(t.get("name", "")) == "Lever":
					if swing == null:
						swing = Node3D.new()
						layer.add_child(swing)
						_hang_on_wall(swing, t, g, scale)
						record["nodes"].append(swing)
					if str(data["prop_meshes"][part]["texture"]) == "prop_174.png":
						# The wooden handle turns about the corner of its plate: up at rest, to the right when pulled.
						var pin := Node3D.new()
						pin.position = LEVER_PIN * scale
						pin.rotation.x = LEVER_UP
						swing.add_child(pin)
						pin.add_child(mi)
						record["lever"] = pin
					else:
						swing.add_child(mi)
				elif str(t.get("name", "")) == "Roasting Meat" and part == _highest_part(props[key], prop_cache):
					# The roast turns on its spit over the fire: spin it about its long axis, through its middle.
					var box: AABB = mi.mesh.get_aabb()
					var spit := Node3D.new()
					spit.position = base_pos + Vector3(0, lift, 0) + box.get_center()
					layer.add_child(spit)
					mi.position = -box.get_center()
					spit.add_child(mi)
					record["nodes"].append(spit)
					var axis := "rotation:z" if box.size.z >= box.size.x else "rotation:x"
					spit.create_tween().set_loops().tween_property(spit, axis, TAU, 7.0).from(0.0)
				else:
					mi.position = base_pos + Vector3(0, lift, 0)
					layer.add_child(mi)
					record["nodes"].append(mi)
			prop_count += 1
		if lair and str(t.get("name", "")) == "Gaya":
			record["nodes"].append(Lair.build(layer, dir, lights, quality))
			continue
		var info = t.get("sprite")
		if info == null:
			continue
		var png: String = info["texture"]
		# Remaster: AI-upscaled strip (tools/remaster.py upscale), same layout at HD_SCALE times the size.
		var hd := png.get_basename() + "_hd.png"
		var px_scale := 1.0
		if remaster and FileAccess.file_exists(dir.path_join(hd)):
			png = hd
			px_scale = HD_SCALE
		if not textures.has(png):
			var img := Image.load_from_file(dir.path_join(png))
			if img and px_scale > 1.0:
				img.generate_mipmaps()
			textures[png] = ImageTexture.create_from_image(img) if img else null
		if textures[png] == null:
			continue
		var sp
		var normal_png := png.get_basename() + "_n.png"
		if px_scale > 1.0 and FileAccess.file_exists(dir.path_join(normal_png)):
			# Remaster: lit HD-2D billboard with a normal map.
			if not sprite_materials.has(png):
				var sm := ShaderMaterial.new()
				sm.shader = preload("res://shaders/lit_sprite.gdshader")
				sm.set_shader_parameter("albedo_tex", textures[png])
				var nimg := Image.load_from_file(dir.path_join(normal_png))
				nimg.generate_mipmaps()
				sm.set_shader_parameter("normal_tex", ImageTexture.create_from_image(nimg))
				sm.set_shader_parameter("frames", float(info["frames"]))
				sprite_materials[png] = sm
			var size := Vector2(float(info["frame_w"]), float(info["frame_h"])) * SPRITE_PIXEL_SIZE
			sp = LitSprite.create(sprite_materials[png], int(info["frames"]), size)
		else:
			sp = Sprite3D.new()
			sp.texture = textures[png]
			sp.hframes = int(info["frames"])
			sp.frame = 0
			sp.pixel_size = SPRITE_PIXEL_SIZE / px_scale
			sp.offset = Vector2(0, float(info["frame_h"]) * px_scale / 2.0)
			sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			sp.shaded = remaster
			sp.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS if px_scale > 1.0 else SpriteBase3D.ALPHA_CUT_DISCARD
			sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if px_scale > 1.0 \
					else BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.name = "%s_%d" % [str(t.get("name", "thing")).replace(" ", "_"), sprite_count]
		var cell := Vector2i(int(t["y"]) / 64, int(t["x"]) / 64)
		# A sprite's z is an absolute height where 64 is the base floor (a chest at z 0 stands on a floor at -64;
		# a chest at z 64 on a floor at 0 stands on it). Never below the floor it stands on.
		var y: float = g.floor_at(cell)
		if t.has("z"):
			y = max(y, (float(t["z"]) - 64.0) * scale)
		if lair and Lair.on_hoard(cell):
			y = Lair.hoard_height(float(t["x"]) * scale, float(t["y"]) * scale)
		sp.position = Vector3(float(t["x"]) * scale, y, float(t["y"]) * scale)
		sp.set_meta("kind", t.get("kind", ""))
		sp.set_meta("idle_frames", 2 if t.get("kind", "") in ["monster", "npc"] else int(info["frames"]))
		layer.add_child(sp)
		record["nodes"].append(sp)
		record["sprite"] = sp
		sprite_count += 1
	_build_panels(layer, dir, scale)
	return layer


## Flat breakable panels (Barricade, Unstable Dirt): the original places three things on one line, flags 0 at the
## start, 32 in the middle and 128 at the end, and draws an upright textured quad along it (tools/export_level.py
## export_panels). The quad belongs to every record of the group, so breaking the tile removes it.
const PANEL_KINDS := ["breakable"]


## The repainted HD version of a panel (barricade, dirt, bones), mipmapped, or null.
func _panel_hd(dir: String, png: String) -> Image:
	var path := dir.path_join(png.get_basename() + "_hd.png")
	if not remaster or not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img:
		img.generate_mipmaps()
	return img


## Draws the gates and fences (see fences()): a see-through quad on the tile edge, its own art from the ROM.
func _build_fences(layer: Node3D, dir: String, scale: float, g: Grid) -> void:
	var mats := {}
	for t in fences():
		var png := str(t["panel"])
		if not mats.has(png):
			var img := Image.load_from_file(dir.path_join(png))
			if img == null:
				continue
			var hd := _panel_hd(dir, png)
			if hd:
				img = hd
			else:
				img.generate_mipmaps()
			var m := StandardMaterial3D.new()
			m.albedo_texture = ImageTexture.create_from_image(img)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if not remaster \
					else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if remaster else BaseMaterial3D.SHADING_MODE_UNSHADED
			mats[png] = m
		var quad := QuadMesh.new()
		quad.size = Vector2(64.0 * scale, 64.0 * scale)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[png]
		var cell := Vector2i(int(float(t["y"]) / 64.0), int(float(t["x"]) / 64.0))
		mi.position = Vector3(float(t["x"]) * scale, g.floor_at(cell) + 32.0 * scale, float(t["y"]) * scale)
		# QuadMesh spans X facing Z: east-west as is, north-south turned a quarter.
		mi.rotation.y = 0.0 if int(t.get("flags", 0)) & 0x80 else PI / 2.0
		layer.add_child(mi)


func _build_panels(layer: Node3D, dir: String, scale: float) -> void:
	var g := grid()
	_build_fences(layer, dir, scale, g)
	# Remains on the floor (bones, "Skeleton"): a plain texture the original draws as a flat sprite lying there.
	for rec in entities:
		var t: Dictionary = rec["thing"]
		if not t.has("panel") or str(t.get("kind", "")) != "monster_stats":
			continue
		var img := Image.load_from_file(dir.path_join(str(t["panel"])))
		if img == null:
			continue
		var px := SPRITE_PIXEL_SIZE
		var hd := _panel_hd(dir, str(t["panel"]))
		if hd:  # a repaint (tools/tex_paint.py): same size on screen, more pixels
			px = SPRITE_PIXEL_SIZE * float(img.get_width()) / hd.get_width()
			img = hd
		var sp := Sprite3D.new()
		sp.texture = ImageTexture.create_from_image(img)
		sp.pixel_size = px
		sp.offset = Vector2(0, img.get_height() / 2.0)
		sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		sp.shaded = remaster
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if not remaster else BaseMaterial3D.TEXTURE_FILTER_LINEAR
		var cell: Vector2i = rec["cell"]
		sp.position = Vector3(float(t["x"]) * scale, g.floor_at(cell), float(t["y"]) * scale)
		sp.visible = not (int(t.get("flags", 0)) & 0x10)
		layer.add_child(sp)
		rec["nodes"].append(sp)
	var starts: Array = []
	var others: Array = []
	for rec in entities:
		var t: Dictionary = rec["thing"]
		if not t.has("panel") or str(t.get("kind", "")) not in PANEL_KINDS:
			continue
		var f := int(t.get("flags", 0)) & 0xE0
		if f == 0:
			starts.append(rec)
		else:
			others.append(rec)
	var mats := {}
	for s in starts:
		var t: Dictionary = s["thing"]
		var a := Vector2(float(t["x"]), float(t["y"]))
		var end_rec = null
		var group: Array = [s]
		for o in others:
			var ot: Dictionary = o["thing"]
			if int(ot["type"]) != int(t["type"]):
				continue
			var b := Vector2(float(ot["x"]), float(ot["y"]))
			if b.distance_to(a) > 64.5 or (b.x != a.x and b.y != a.y):
				continue
			group.append(o)
			if int(ot.get("flags", 0)) & 0x80:
				end_rec = o
		if end_rec == null:
			continue
		var et: Dictionary = end_rec["thing"]
		var b := Vector2(float(et["x"]), float(et["y"]))
		var png := str(t["panel"])
		if not mats.has(png):
			var img := Image.load_from_file(dir.path_join(png))
			if img == null:
				continue
			var hd := _panel_hd(dir, png)
			if hd:
				img = hd
			var m := StandardMaterial3D.new()
			m.albedo_texture = ImageTexture.create_from_image(img)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if not remaster \
					else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if remaster else BaseMaterial3D.SHADING_MODE_UNSHADED
			mats[png] = m
		var quad := QuadMesh.new()
		var length := a.distance_to(b) * scale
		quad.size = Vector2(length, 64.0 * scale)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[png]
		var mid := (a + b) * 0.5
		var cell := Vector2i(int(mid.y) / 64, int(mid.x) / 64)
		mi.position = Vector3(mid.x * scale, g.floor_at(cell) + 32.0 * scale, mid.y * scale)
		# QuadMesh faces +Z and spans X: turn it to run from a to b.
		mi.rotation.y = -atan2(b.y - a.y, b.x - a.x)
		layer.add_child(mi)
		for r in group:
			r["nodes"].append(mi)
		prop_count += 1


## Roughness / AO / metallic / emission maps written by tools/remaster.py next to the HD texture.
func _apply_pbr(mat: StandardMaterial3D, base: String, use_hd: bool) -> void:
	if not (remaster and use_hd):
		return
	if FileAccess.file_exists(base + "_r.png"):
		mat.roughness_texture = ImageTexture.create_from_image(Image.load_from_file(base + "_r.png"))
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	if FileAccess.file_exists(base + "_ao.png"):
		mat.ao_enabled = true
		mat.ao_texture = ImageTexture.create_from_image(Image.load_from_file(base + "_ao.png"))
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.ao_light_affect = 0.6
	if FileAccess.file_exists(base + ".json"):
		var info = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if typeof(info) == TYPE_DICTIONARY:
			mat.metallic = float(info.get("metallic", 0.0))
			if info.get("class", "") == "lava":
				# Lava glows on its own and keeps the scene warm.
				mat.emission_enabled = true
				mat.emission_texture = mat.albedo_texture
				mat.emission_energy_multiplier = 2.2
				mat.uv1_offset = Vector3.ZERO
				mat.set_meta("scroll", true)


## Triangles -> mesh arrays with normals and tangents (needed by normal maps and parallax).
## Game axes (X, Y, Z up) map to Godot (X, Z, Y), a mirror, so each triangle's winding is reversed.
func _surface_arrays(pos: Array, uv: Array, col: Array, scale: float) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pos.size() / 3
	for t in range(0, n - 2, 3):
		for i in [t, t + 2, t + 1]:
			st.set_uv(Vector2(uv[i * 2], 1.0 - uv[i * 2 + 1]))
			var c := Color(col[i * 3], col[i * 3 + 1], col[i * 3 + 2])
			if remaster:
				# The DS baked its (flat, dark) lighting into vertex colours. Under real lights only a trace of it is
				# kept, so torches decide what is bright and what is dark instead of one muddy palette everywhere.
				c = c.lerp(Color.WHITE, BAKED_LIGHT_LIFT)
			st.set_color(c)
			st.add_vertex(Vector3(pos[i * 3], pos[i * 3 + 2], pos[i * 3 + 1]) * scale)
	var arrays := st.commit_to_arrays()
	arrays[Mesh.ARRAY_NORMAL] = _normals(arrays[Mesh.ARRAY_VERTEX])
	st.create_from_arrays(arrays)
	st.generate_tangents()
	return st.commit_to_arrays()


const SMOOTH_ABOVE := 0.8  # faces that turn less than ~37 degrees blend; corners stay sharp


## Per-vertex normals. SurfaceTool averages every face that meets at a point; in the DS meshes walls meet others
## facing the opposite way, the sum cancels out and the wall goes black. Here only faces that nearly line up blend.
func _normals(v: PackedVector3Array) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var meeting := {}
	for t in range(0, v.size() - 2, 3):
		var f := (v[t + 2] - v[t]).cross(v[t + 1] - v[t])  # length = twice the area: big faces weigh more
		faces.append(f)
		for k in 3:
			var at := Vector3i((v[t + k] * 1024.0).round())
			if not meeting.has(at):
				meeting[at] = PackedInt32Array()
			meeting[at].append(t / 3)
	var out := PackedVector3Array()
	out.resize(v.size())
	out.fill(Vector3.UP)
	for t in range(0, v.size() - 2, 3):
		var own := faces[t / 3].normalized()
		if own == Vector3.ZERO:
			continue
		for k in 3:
			var sum := Vector3.ZERO
			for i in meeting[Vector3i((v[t + k] * 1024.0).round())]:
				if faces[i].normalized().dot(own) > SMOOTH_ABOVE:
					sum += faces[i]
			out[t + k] = sum.normalized() if sum.length() > 1e-9 else own
	return out


func _material(dir: String, m: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	# Classic: lighting baked into DS vertex colors, unshaded. Remaster: per-pixel lights on top of it.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if remaster else BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 0.85
	if m.get("texture") != null:
		var tex_path := dir.path_join(m["texture"])
		var hd := tex_path.get_basename() + "_hd.png"
		var use_hd := remaster and FileAccess.file_exists(hd)
		var img := Image.load_from_file(hd if use_hd else tex_path)
		if img:
			img.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(img)
			if use_hd:
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		var n_path := (hd if use_hd else tex_path).get_basename() + "_n.png"
		if remaster and FileAccess.file_exists(n_path):
			var nimg := Image.load_from_file(n_path)
			if nimg:
				nimg.generate_mipmaps()
				mat.normal_enabled = true
				mat.normal_scale = 0.55  # derived from the colour: kept soft, or every stain becomes a bump
				mat.normal_texture = ImageTexture.create_from_image(nimg)
		var h_path := (hd if use_hd else tex_path).get_basename() + "_h.png"
		if remaster and use_hd and FileAccess.file_exists(h_path):
			var himg := Image.load_from_file(h_path)
			if himg:
				# Parallax occlusion: mortar and cracks sink into the surface.
				mat.heightmap_enabled = true
				mat.heightmap_texture = ImageTexture.create_from_image(himg)
				mat.heightmap_scale = 1.3
				mat.heightmap_deep_parallax = quality >= 3  # steep parallax is the costliest pass on integrated GPUs
				mat.heightmap_min_layers = 8
				mat.heightmap_max_layers = 24 if quality >= 3 else 16
				mat.roughness = 1.0
				mat.metallic_specular = 0.6
		_apply_pbr(mat, (hd if use_hd else tex_path).get_basename(), use_hd)
	if m.get("transparent", false):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
	return mat
