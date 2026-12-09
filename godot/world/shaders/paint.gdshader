shader_type spatial;
render_mode cull_disabled;
// Road paint, chipped and faded in places (alpha-scissored so it never sorts badly).
#include "res://world/shaders/noise.gdshaderinc"
uniform vec3 paint : source_color = vec3(0.92, 0.92, 0.88);
uniform float wear = 0.28;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float worn = fbm(wpos.xz * 1.7) * 0.75 + vnoise(wpos.xz * 9.0) * 0.25;
	ALBEDO = paint * (0.82 + 0.18 * vnoise(wpos.xz * 4.0));
	ROUGHNESS = 0.55;
	ALPHA = step(wear * 0.75, worn) ;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
