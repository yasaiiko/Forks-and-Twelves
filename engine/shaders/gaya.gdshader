// Gaya, the dragon (tools/gaya_model.py). Vertex colour = animation weights: r neck and head, g wings, b chest.
// She breathes, sways her neck and shifts her wings. The skin's alpha is 0 where she glows (her eyes).
shader_type spatial;

uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform float bow = 0.28;  // she lowers her head to whoever talks to her
uniform vec3 neck_root = vec3(0.0, 0.5, -0.42);

void vertex() {
	vec4 w = COLOR;
	float breath = sin(TIME * 0.9);
	VERTEX += NORMAL * w.b * (0.008 + 0.010 * breath);
	VERTEX.y += (w.r * 0.010 + w.g * 0.006) * breath;
	float yaw = w.r * (sin(TIME * 0.37) * 0.13 + sin(TIME * 0.83) * 0.04);
	float pitch = w.r * (bow + sin(TIME * 0.51) * 0.05);
	vec3 p = VERTEX - neck_root;
	p.xz = mat2(vec2(cos(yaw), sin(yaw)), vec2(-sin(yaw), cos(yaw))) * p.xz;
	p.yz = mat2(vec2(cos(pitch), sin(pitch)), vec2(-sin(pitch), cos(pitch))) * p.yz;
	VERTEX = p + neck_root;
	// Wing tips open and close, out of step.
	float flex = 0.5 + 0.5 * sin(TIME * 0.6 + sign(VERTEX.x) * 0.5);
	VERTEX.z -= w.g * w.g * 0.07 * flex;
	VERTEX.y += w.g * w.g * 0.03 * flex;
}

void fragment() {
	vec4 t = texture(skin, UV);
	// Deeper and dirtier than the studio painting: old leather, not toy plastic.
	ALBEDO = t.rgb * vec3(0.82, 0.80, 0.76);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = 0.7;
	ROUGHNESS = 0.68;
	SPECULAR = 0.25;
	EMISSION = vec3(1.0, 0.34, 0.03) * (1.0 - t.a) * (4.5 + 0.8 * sin(TIME * 2.3));
}
