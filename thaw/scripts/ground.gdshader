shader_type spatial;
render_mode cull_back;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = fract(sin(dot(floor(wpos.xz * 6.0), vec2(12.9898, 78.233))) * 43758.5453);
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * (0.94 + n * 0.08);
	ROUGHNESS = 0.92;
}
