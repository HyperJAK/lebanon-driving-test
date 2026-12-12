shader_type spatial;
render_mode cull_disabled;
// Leaf cards: soft round shading from normals that point out of the crown, light shining through, a little wind.
uniform sampler2D leaf : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 0.05;
varying vec3 tint;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float s = sin(TIME * 1.1 + w.x * 0.35 + w.z * 0.22) + 0.5 * sin(TIME * 2.7 + w.z * 0.9);
	VERTEX.x += s * wind * clamp(VERTEX.y * 0.25, 0.0, 1.0);
	tint = COLOR.rgb;
}
void fragment() {
	vec4 t = texture(leaf, UV);
	// keep far-away crowns full: smaller mip levels average the gaps into the alpha
	float lod = max(textureQueryLod(leaf, UV).x, 0.0);
	ALPHA = clamp(t.a * (1.0 + lod * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALBEDO = t.rgb * tint;
	BACKLIGHT = t.rgb * tint * 0.45;
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
