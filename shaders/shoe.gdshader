shader_type spatial;
// Sneakers: the mesh's vertex colors (tools/blender/build_player.py shoe_paint)
// are masks: R sole, G accent stripe, B collar.
render_mode cull_back;

uniform vec3 upper_color : source_color = vec3(0.08, 0.08, 0.09);
uniform vec3 sole_color : source_color = vec3(0.95, 0.95, 0.93);
uniform vec3 accent_color : source_color = vec3(0.85, 0.1, 0.15);
uniform vec3 collar_color : source_color = vec3(0.08, 0.08, 0.09);

void fragment() {
	vec3 m = COLOR.rgb;
	vec3 col = upper_color;
	col = mix(col, collar_color, m.b);
	col = mix(col, accent_color, m.g);
	col = mix(col, sole_color, m.r);
	ALBEDO = col;
	ROUGHNESS = mix(0.42, 0.7, m.r);
	SPECULAR = 0.5;
}
