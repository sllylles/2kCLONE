shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;
// Snow and ice surface. COLOR = material colour (alpha < 1 = translucent ice), UV.x = crack amount.
uniform float warmth = 0.0;
varying vec3 wpos;
varying float vcrack;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453); }
float voronoi_edge(vec2 x) {
	vec2 n = floor(x); vec2 f = fract(x);
	float md = 8.0; vec2 mr = vec2(0.0);
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j)); vec2 r = g + hash2(n + g) - f;
		float d = dot(r, r); if (d < md) { md = d; mr = r; }
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j)); vec2 r = g + hash2(n + g) - f;
		if (dot(mr - r, mr - r) > 0.0001) md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
	}
	return md;
}
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcrack = UV.x;
}
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float a = COLOR.a;
	float ice = 1.0 - smoothstep(0.85, 0.98, a); // 1 for ice, 0 for snow
	// gentle drift ripples on snow
	float rip = sin(wpos.x * 1.7 + sin(wpos.z * 0.9) * 2.0) * 0.5 + 0.5;
	c *= 1.0 - (1.0 - ice) * rip * 0.06;
	float grain = hash(floor(wpos.xz * 3.0));
	c *= 0.96 + grain * 0.05;
	// sparkles: tiny glints that twinkle with time and view
	vec2 g = floor(wpos.xz * 9.0);
	float s = hash(g);
	float tw = step(0.985, s) * (0.5 + 0.5 * sin(TIME * (2.0 + s * 6.0) + s * 40.0 + dot(VIEW, vec3(3.0))));
	// cracks spread as UV.x rises
	float cr = 0.0;
	if (vcrack > 0.02) {
		float e = voronoi_edge(wpos.xz * 2.6);
		cr = (1.0 - smoothstep(0.0, 0.03 + vcrack * 0.05, e)) * clamp(vcrack * 1.4, 0.0, 1.0);
	}
	c = mix(c, vec3(1.0), cr * 0.9);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	c += vec3(0.25, 0.35, 0.45) * fres * ice;
	c = mix(c, c * vec3(1.06, 1.0, 0.94), warmth);
	ALBEDO = c;
	ALPHA = clamp(a + cr * 0.4 + fres * 0.25 * ice, 0.0, 1.0);
	ROUGHNESS = mix(0.8, 0.08, ice);
	SPECULAR = mix(0.35, 0.8, ice);
	EMISSION = vec3(1.0, 0.98, 0.9) * tw * 1.6 + vec3(0.6, 0.85, 1.0) * cr * 0.25;
}
