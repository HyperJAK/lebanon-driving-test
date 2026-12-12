shader_type spatial;
render_mode cull_disabled;
// Light cars (tools/cars/build_lite.gd): everything in one surface.
// COLOR.rgb = colour, UV = roughness / metal, UV2.x = part: .25 paint, .5 tail lamp, .75 headlamp, 1 window.
// Single cars take their paint and lamps from instance uniforms. Parked cars are MultiMeshes: their paint comes from
// the custom data and they have no instance uniforms at all (Vehicle.parked_mat() removes the next line), because
// values nobody sets can hold anything, and one bad number makes the whole car glow white.
#define SINGLE
#ifdef SINGLE
instance uniform vec4 paint : source_color = vec4(1.0, 1.0, 1.0, 0.0);   // a > 0: repaint
instance uniform float tail = 0.0;                                       // glow of the tail lamps
instance uniform float head = 0.0;
#endif
varying vec4 coat;
varying flat float part;

void vertex() {
#ifdef SINGLE
	coat = paint;
#else
	coat = vec4(pow(max(INSTANCE_CUSTOM.rgb, vec3(0.0)), vec3(2.2)), INSTANCE_CUSTOM.a);
#endif
	part = UV2.x;
}

void fragment() {
	vec3 c = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));      // with MSAA a dark colour can be a hair below 0 at an edge
	float is_paint = 1.0 - step(0.06, abs(part - 0.25));
	ALBEDO = mix(c, coat.rgb, is_paint * step(0.5, coat.a));
	ROUGHNESS = clamp(mix(UV.x, 0.28, is_paint), 0.12, 1.0);      // smoother than this and the sun glint blows out
	METALLIC = UV.y * mix(1.0, 0.5, is_paint);
	SPECULAR = 0.5;
#ifdef SINGLE
	EMISSION = vec3(1.0, 0.05, 0.02) * tail * (1.0 - step(0.06, abs(part - 0.5))) + vec3(1.0, 0.94, 0.82) * head * (1.0 - step(0.06, abs(part - 0.75)));
#endif
}
