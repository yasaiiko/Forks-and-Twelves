class_name LevelLoader
extends RefCounted
## Builds a level scene from <levels_dir>/<map>/level.json (written by tools/export_level.py).
##
## level.json uses game units and axes (X east, Y south, Z up, one tile = 64).
## Godot space: x = X / 64, y = Z / 64, z = Y / 64 (one tile = 1 unit).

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
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		verts.resize(n)
		uvs.resize(n)
		colors.resize(n)
		for i in n:
			verts[i] = Vector3(pos[i * 3], pos[i * 3 + 2], pos[i * 3 + 1]) * scale
			uvs[i] = Vector2(uv[i * 2], 1.0 - uv[i * 2 + 1])
			colors[i] = Color(col[i * 3], col[i * 3 + 1], col[i * 3 + 2])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(dir, materials[int(surf["material"])]))
		triangle_count += n / 3
	var mi := MeshInstance3D.new()
	mi.name = "Geometry"
	mi.mesh = mesh
	root.add_child(mi)
	return root


func grid() -> Grid:
	return Grid.new(data.get("tiles", []), int(data.get("grid", 32)))


func _material(dir: String, m: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	# Lighting is baked into vertex colors on the DS; keep it unshaded for fidelity.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	if m.get("texture") != null:
		var img := Image.load_from_file(dir.path_join(m["texture"]))
		if img:
			img.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(img)
	if m.get("transparent", false):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
	return mat
