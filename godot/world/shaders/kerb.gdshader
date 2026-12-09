shader_type spatial;
render_mode cull_disabled;
// Kerbs: plain concrete, or the black-and-white stripes painted along Lebanese main roads.
// UV.x = metres along the kerb, UV2.x = 1 for striped kerbs.
#include "res://world/shaders/noise.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 base = texture(albedo_tex, wpos.xz * 0.5 + wpos.y * 0.5).rgb;
	vec3 col = base * vec3(0.92, 0.91, 0.88);
	if (UV2.x > 0.5) {
		float s = step(0.5, fract(UV.x / 1.0));
		vec3 stripe = mix(vec3(0.06), vec3(0.9, 0.9, 0.86), s);
		float chip = smoothstep(0.62, 0.7, fbm(wpos.xz * 2.5 + wpos.y));
		col = mix(base * stripe * 1.6, col, chip * 0.8);
	}
	ALBEDO = col * (0.85 + 0.15 * vnoise(wpos.xz * 3.0));
	ROUGHNESS = 0.85;
}
