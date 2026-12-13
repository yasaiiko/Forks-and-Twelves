class_name LitSprite
extends MeshInstance3D
## Remaster sprite: a billboard quad with lit_sprite.gdshader. Same frame/hframes API as Sprite3D.

var hframes := 1
var frame := 0:
	set(value):
		frame = value
		set_instance_shader_parameter("frame", float(value))


static func create(material: ShaderMaterial, frames: int, size: Vector2) -> LitSprite:
	var s := LitSprite.new()
	var quad := QuadMesh.new()
	quad.size = size
	quad.center_offset = Vector3(0, size.y / 2.0, 0)
	s.mesh = quad
	s.material_override = material
	s.hframes = frames
	s.frame = 0
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return s
