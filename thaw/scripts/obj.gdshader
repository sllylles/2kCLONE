shader_type spatial;
render_mode cull_back;
// Shared material for buildings, props and discoveries. frost 1 = frozen white/blue, 0 = restored colours.
// COLOR.a marks special parts: 1 normal, 0.75 icicle (only while frozen), 0.5 light (glows when lit),
// 0.25 snow cap (only while frozen), 0.6 glass.
uniform float frost : hint_range(0.0, 1.0) = 1.0;
uniform float lit = 0.0;
uniform float glow = 0.0;
varying vec3 wpos;
varying vec3 wnorm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float m = COLOR.a;
	if (m > 0.7 && m < 0.8 && frost < 0.45) discard;
	if (m > 0.2 && m < 0.3 && frost < 0.35) discard;
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float n = fract(sin(dot(floor(wpos.xz * 3.0 + wpos.y * 2.0), vec2(12.9898, 78.233))) * 43758.5453);
	// frost: icy blue-white, heavier on upward faces
	float f = clamp(frost * (0.75 + 0.35 * max(wnorm.y, 0.0)) + (n - 0.5) * 0.15 * frost, 0.0, 1.0);
	vec3 icy = mix(vec3(0.78, 0.86, 0.95), vec3(0.95, 0.97, 1.0), max(wnorm.y, 0.0));
	if (m > 0.7 && m < 0.8) icy = vec3(0.7, 0.88, 1.0);
	c = mix(c, icy, f * 0.82);
	bool is_light = m > 0.45 && m < 0.55;
	bool is_glass = m > 0.55 && m < 0.65;
	ALBEDO = c;
	ROUGHNESS = is_glass ? 0.15 : mix(0.75, 0.35, f);
	SPECULAR = is_glass ? 0.8 : 0.4;
	vec3 e = vec3(0.0);
	if (is_light) e = COLOR.rgb * 2.2 * lit * (1.0 - frost);
	e += vec3(1.0, 0.85, 0.4) * glow;
	EMISSION = e;
}
