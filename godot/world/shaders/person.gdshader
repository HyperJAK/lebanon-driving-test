shader_type spatial;
// People in one surface: COLOR.rgb = colour, COLOR.a < 1 = skin (a * 2 = how light), tinted per person.
instance uniform vec4 skin : source_color = vec4(0.7, 0.45, 0.3, 1.0);

void fragment() {
	vec3 c = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	ALBEDO = COLOR.a < 0.9 ? skin.rgb * COLOR.a * 2.0 : c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
