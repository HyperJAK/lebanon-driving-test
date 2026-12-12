shader_type spatial;
render_mode cull_disabled;
// Lebanese city asphalt: worn and patched. UV.x = 0..1 across the road, UV.y = metres along it,
// UV2.x = road width (m), UV2.y = per-road random seed, COLOR.r = 1 for two-way roads,
// COLOR.g = 1 where the road overlaps another (junctions): only world-space effects there, so the
// overlapping road surfaces look identical and never flicker.
#include "res://world/shaders/noise.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tex_scale = 0.16;
uniform vec3 tint : source_color = vec3(0.55, 0.55, 0.56);
uniform float wet = 0.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);        // the textures are laid out in world x / z
	BINORMAL = vec3(0.0, 0.0, -1.0);
}

float tracks(float lat, float c) {
	return smoothstep(0.42, 0.0, abs(lat - c - 0.78)) + smoothstep(0.42, 0.0, abs(lat - c + 0.78));
}

void fragment() {
	vec2 uvw = wpos.xz * tex_scale;
	vec3 col = texture(albedo_tex, uvw).rgb * tint;
	vec3 arm = texture(arm_tex, uvw).rgb;
	float w = max(UV2.x, 3.0);
	float seed = UV2.y;
	float lat = (UV.x - 0.5) * w;              // metres from the centre line (+ = left)
	float along = UV.y;
	// big tone variation: sun-bleached grey vs darker newer asphalt
	float big = fbm(wpos.xz * 0.02);
	float own = 1.0 - clamp(COLOR.g, 0.0, 1.0);
	col *= mix(0.78, 1.22, big);
	// repaired trenches and patches (rectangles of darker, fresher asphalt)
	vec2 cell = vec2(floor(along / 6.0), floor((lat + 30.0) / 2.4));
	float hp = hash12(cell + seed * 17.0);
	vec2 inside = vec2(fract(along / 6.0), fract((lat + 30.0) / 2.4));
	float patch = step(0.94, hp) * step(0.08, inside.x) * step(inside.x, 0.85) * step(0.1, inside.y) * step(inside.y, 0.9);
	float trench = step(0.985, hash12(vec2(floor(along / 25.0), seed))) * smoothstep(0.35, 0.3, abs(lat - (hash12(vec2(seed, 3.0)) - 0.5) * w * 0.6));
	float fresh = max(patch, trench) * own;
	col = mix(col, col * 0.6, fresh);
	// tyre tracks: polished, slightly darker
	float two = COLOR.r;
	float t = two > 0.5 ? tracks(lat, w * 0.25) + tracks(lat, -w * 0.25) : tracks(lat, 0.0);
	t = clamp(t, 0.0, 1.0) * (1.0 - fresh) * own;
	col *= 1.0 - 0.12 * t;
	// dusty gutters along the kerbs
	float edge = smoothstep(w * 0.5 - 0.55, w * 0.5, abs(lat) + 0.25 * (vnoise(wpos.xz * 0.8) - 0.5)) * own;
	col = mix(col, vec3(0.25, 0.23, 0.2) * (0.7 + 0.5 * vnoise(wpos.xz * 1.3)), edge * 0.45);
	// cracks and oil stains
	float n = vnoise(wpos.xz * 0.9);
	float crack = (1.0 - smoothstep(0.0, 0.02, abs(n - 0.5))) * smoothstep(0.55, 0.7, fbm(wpos.xz * 0.07 + 5.0)) * (1.0 - fresh);
	col *= 1.0 - 0.55 * crack;
	float oil = smoothstep(0.68, 0.8, fbm(wpos.xz * 0.35)) * (1.0 - t) * (1.0 - edge);
	col *= 1.0 - 0.35 * oil;
	ALBEDO = col;
	ROUGHNESS = clamp(arm.g * (1.0 - 0.08 * t - 0.25 * oil) * (1.0 - wet * 0.7), 0.05, 1.0);
	AO = arm.r;
	NORMAL_MAP = texture(normal_tex, uvw).rgb;
	NORMAL_MAP_DEPTH = 1.0 - 0.6 * fresh;
}
