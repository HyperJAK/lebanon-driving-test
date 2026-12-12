shader_type spatial;
// Open ground between buildings: dry Mediterranean grass, patches of green, bare red-brown earth and
// rocky slopes. World-space textures, so it needs no UVs.
#include "res://world/shaders/noise.gdshaderinc"
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;
varying vec3 wnorm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, -1.0);
}
void fragment() {
	vec2 uv = wpos.xz * 0.2;
	vec3 g = texture(grass_tex, uv).rgb;
	vec3 dry = g * vec3(1.15, 1.0, 0.62);
	vec3 green = g * vec3(0.8, 1.0, 0.62);
	vec3 dirt = texture(dirt_tex, wpos.xz * 0.13).rgb * vec3(0.8, 0.62, 0.46);
	float n = fbm(wpos.xz * 0.03);
	float n2 = fbm(wpos.xz * 0.11 + 7.0);
	vec3 col = mix(dry, green, smoothstep(0.58, 0.75, n));
	col = mix(col, dirt, smoothstep(0.42, 0.62, n2) * 0.85);
	float slope = 1.0 - clamp(wnorm.y, 0.0, 1.0);
	vec3 rock = vec3(0.66, 0.62, 0.56) * (0.7 + 0.5 * texture(dirt_tex, wpos.xz * 0.31 + wpos.y * 0.2).r);
	col = mix(col, rock, smoothstep(0.12, 0.3, slope));
	ALBEDO = col * (0.9 + 0.2 * vnoise(wpos.xz * 0.7));
	ROUGHNESS = 0.95;
	NORMAL_MAP = texture(grass_nor, uv).rgb;
}
