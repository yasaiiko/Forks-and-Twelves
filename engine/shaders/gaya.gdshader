// Gaya, the dragon (tools/gaya_model.py). Vertex colour = animation weights: r neck and head, g wings, b chest.
// She breathes, sways her neck and shifts her wings.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec3 neck_root = vec3(-0.25, 0.45, -0.8);

varying vec4 w;

void vertex() {
	w = COLOR;
	float breath = sin(TIME * 0.9);
	VERTEX += NORMAL * w.b * (0.012 + 0.012 * breath);
	VERTEX.y += (w.r * 0.012 + w.g * 0.008) * breath;
	float yaw = w.r * (sin(TIME * 0.37) * 0.10 + sin(TIME * 0.83) * 0.03);
	float pitch = w.r * sin(TIME * 0.51) * 0.04;
	vec3 p = VERTEX - neck_root;
	p.xz = mat2(vec2(cos(yaw), sin(yaw)), vec2(-sin(yaw), cos(yaw))) * p.xz;
	p.yz = mat2(vec2(cos(pitch), sin(pitch)), vec2(-sin(pitch), cos(pitch))) * p.yz;
	VERTEX = p + neck_root;
	VERTEX.z -= w.g * w.g * 0.06 * (0.5 + 0.5 * sin(TIME * 0.6 + VERTEX.x * 2.0));
}

void fragment() {
	vec2 uv = UV;
	bool under = uv.x > 1.5;  // filler behind the nearer layers: only meant to be seen from the front
	uv.x -= under ? 2.0 : 0.0;
	vec4 t = texture(skin, uv);
	if (t.a < 0.45 || (under && !FRONT_FACING)) {
		discard;  // the exact outline of wings, horns and spikes
	}
	vec3 c = t.rgb;
	// Deeper and dirtier than the studio painting: old leather, not toy plastic.
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	ALBEDO = mix(vec3(l), c, 1.02) * vec3(0.76, 0.77, 0.72) * (under ? 0.12 : 1.0);
	NORMAL_MAP = texture(relief, uv).rgb;
	NORMAL_MAP_DEPTH = 1.3;
	ROUGHNESS = 0.52;
	SPECULAR = 0.45;
	// Her eye burns (its place on the picture).
	float eye = 1.0 - smoothstep(0.0025, 0.0062, distance(uv, vec2(0.2936, 0.2773)));
	EMISSION = under || !FRONT_FACING ? vec3(0.0) : vec3(1.0, 0.3, 0.03) * eye * (1.5 + 0.3 * sin(TIME * 2.3));
}
