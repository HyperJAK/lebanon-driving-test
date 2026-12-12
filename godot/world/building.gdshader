shader_type spatial;
render_mode cull_disabled;
// Lebanese apartment walls. UV.x = metres along the wall, UV.y = metres above the ground floor.
// COLOR.rgb = per-building tint, COLOR.a = style seed (0..1):
//   < 0.38 plaster with concrete floor bands and green / brown wooden shutters
//   < 0.68 sandstone cladding (ashlar blocks), arched windows on some
//   < 0.88 raw grey concrete (half-finished look), dark stains
//   else   newer building with glass window bands
// Ground floor (UV.y < 3.6): shopfronts with roller shutters and coloured sign boards.
#include "res://world/shaders/noise.gdshaderinc"
uniform sampler2D plaster : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night = 0.0;
uniform float floor_h = 3.1;
varying vec3 wpos;

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 uv = UV;
	float style = COLOR.a;
	float bseed = fract(style * 97.13);
	float bay_w = 3.0 + bseed * 1.2;
	vec3 tex = texture(plaster, uv / 3.0).rgb;
	vec3 base = tex * COLOR.rgb;
	int kind = style < 0.38 ? 0 : (style < 0.68 ? 1 : (style < 0.88 ? 2 : 3));
	if (kind == 1) {   // sandstone blocks
		vec2 b = vec2(uv.x / 0.9 + step(1.0, mod(floor(uv.y / 0.45), 2.0)) * 0.5, uv.y / 0.45);
		vec2 bf = fract(b);
		float joint = step(bf.x, 0.03) + step(bf.y, 0.06);
		base = mix(vec3(0.86, 0.76, 0.58), vec3(0.78, 0.66, 0.48), hash12(floor(b))) * (0.85 + 0.25 * tex.r);
		base *= 1.0 - 0.25 * clamp(joint, 0.0, 1.0);
	} else if (kind == 2) {   // raw concrete
		base = vec3(0.56, 0.55, 0.53) * (0.75 + 0.45 * tex.r) * (0.85 + 0.3 * fbm(uv * vec2(0.6, 0.3)));
	}
	vec2 cell = vec2(uv.x / bay_w, uv.y / floor_h);
	vec2 f = fract(cell);
	vec2 id = floor(cell);
	bool shop = uv.y < 3.6;
	// window shape per style
	float wx0 = kind == 3 ? 0.04 : 0.24 + bseed * 0.06;
	float win = shop ? step(0.06, f.x) * step(f.x, 0.94) * step(0.15, uv.y) * step(uv.y, 2.75)
	                 : step(wx0, f.x) * step(f.x, 1.0 - wx0) * step(0.26, f.y) * step(f.y, 0.86);
	if (kind == 1 && !shop && bseed > 0.5) {   // arched tops
		vec2 q = vec2((f.x - 0.5) / (0.5 - wx0), (f.y - 0.72) / 0.14);
		win *= step(f.y, 0.72) + step(0.72, f.y) * step(length(q), 1.0);
	}
	float frame = shop ? 0.0 : step(wx0 - 0.03, f.x) * step(f.x, 1.03 - wx0) * step(0.22, f.y) * step(f.y, 0.9) - win;
	// concrete floor slabs show as bands on plaster / concrete buildings
	float slab = (kind == 0 || kind == 2) && !shop ? step(fract(uv.y / floor_h), 0.07) : 0.0;
	// wooden shutters (green or brown) open beside the windows on plaster buildings, closed on some
	float sh_open = kind == 0 && !shop ? (step(wx0 - 0.16, f.x) * step(f.x, wx0 - 0.01) + step(1.01 - wx0, f.x) * step(f.x, 1.16 - wx0)) * step(0.26, f.y) * step(f.y, 0.86) : 0.0;
	vec3 shutter_col = mix(vec3(0.16, 0.32, 0.2), vec3(0.36, 0.22, 0.12), step(0.5, hash12(vec2(bseed, 7.0))));
	float closed = step(0.7, hash12(id + 3.0));
	vec3 glass = vec3(0.05, 0.07, 0.09) + 0.05 * hash12(id) + 0.06 * fbm(uv * 0.5);
	vec3 roller = vec3(0.55, 0.52, 0.47) * (0.85 + 0.15 * step(0.5, fract(uv.y * 8.0)));
	vec3 wincol = shop ? mix(glass, roller, step(2.0 - 1.6 * step(0.6, hash12(id + 5.0)), uv.y))
	                   : mix(glass, kind == 0 ? shutter_col * (0.8 + 0.2 * step(0.5, fract(uv.y * 10.0))) : roller, closed);
	vec3 col = mix(base, base * (kind == 3 ? 0.4 : 0.62), frame);
	col = mix(col, base * 1.15 + 0.04, slab);
	col = mix(col, shutter_col * (0.8 + 0.2 * step(0.5, fract(uv.y * 10.0))), sh_open);
	col = mix(col, wincol, win);
	// shop sign boards above the shopfronts (bright colours with fake lettering)
	float sign_zone = shop && uv.y > 2.85 && uv.y < 3.5 ? step(0.08, f.x) * step(f.x, 0.92) * step(0.35, hash12(id + 9.0)) : 0.0;
	vec3 sign_col = 0.5 + 0.5 * cos(6.2831 * (hash12(id + 13.0) + vec3(0.0, 0.33, 0.67)));
	// lettering: upright strokes joined by a few bars, in words of random length, so it reads as writing
	vec2 lp = vec2(uv.x / 0.2, (uv.y - 3.02) / 0.3);
	vec2 lf = vec2(fract(lp.x), lp.y);
	float lh = hash12(vec2(floor(lp.x), id.x + 21.0));
	float stroke = step(abs(lf.x - 0.28), 0.1) + step(abs(lf.x - 0.66), 0.1) * step(0.35, lh)
		+ step(0.18, lf.x) * step(lf.x, 0.76) * (step(0.84, lf.y) * step(0.3, fract(lh * 7.0)) + step(lf.y, 0.16) * step(0.4, fract(lh * 13.0)) + step(abs(lf.y - 0.5), 0.08) * step(0.5, fract(lh * 29.0)));
	float letters = clamp(stroke, 0.0, 1.0) * step(0.0, lp.y) * step(lp.y, 1.0) * step(0.16, lh);
	letters *= 1.0 - smoothstep(0.25, 0.6, fwidth(lp.x));              // too far away to read: plain board
	col = mix(col, mix(sign_col * 0.75, vec3(0.95), letters * step(0.16, f.x) * step(f.x, 0.84)), sign_zone);
	// rain streaks under windows and grime toward the ground
	float streak = smoothstep(0.55, 0.85, vnoise(vec2(uv.x * 2.5, uv.y * 0.15 + bseed * 9.0))) * (1.0 - win);
	col *= 1.0 - streak * (kind == 2 ? 0.35 : 0.18);
	col *= mix(0.74, 1.0, smoothstep(0.0, 4.0, uv.y));
	ALBEDO = col;
	float is_glass = win * (shop ? step(uv.y, 2.0) : 1.0 - closed);
	ROUGHNESS = mix(0.9, 0.08, is_glass);
	METALLIC = mix(0.0, 0.3, is_glass);
	SPECULAR = mix(0.4, 0.8, is_glass);
	float lit = is_glass * step(0.55, hash12(id + 11.0)) * night;
	EMISSION = lit * vec3(1.0, 0.72, 0.42) * 1.4 + sign_zone * night * sign_col * 0.8;
}
