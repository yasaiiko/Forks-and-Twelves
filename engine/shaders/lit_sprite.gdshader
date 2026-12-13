// HD-2D sprite: Y-axis billboard, animation strip with per-instance frame, lit per pixel with a normal map.
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float frames = 1.0;
uniform float normal_strength = 0.8;
instance uniform float frame = 0.0;
instance uniform vec3 tint = vec3(1.0);  // hit flash (Game._hit_tint)

void vertex() {
	// Fixed-Y billboard (same as StandardMaterial3D BILLBOARD_FIXED_Y).
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
			vec4(0.0, 1.0, 0.0, 0.0),
			vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
			MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 uv = vec2((UV.x + frame) / frames, UV.y);
	vec4 c = texture(albedo_tex, uv);
	ALBEDO = c.rgb * tint;
	ALPHA = c.a;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = 0.75;
	SPECULAR = 0.35;
}
