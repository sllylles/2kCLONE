shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back;
// Pond / river: frozen sheet when thaw = 0, flowing sparkling water when thaw = 1.
uniform float thaw = 0.0;
uniform vec2 flow = vec2(0.0, 0.3);
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wpos.x * 1.3 + TIME * 1.6) * 0.03 * thaw + sin(wpos.z * 1.1 + TIME * 1.3) * 0.03 * thaw;
}
void fragment() {
	vec2 uv = wpos.xz * 0.6 + flow * TIME * thaw;
	float n = noise(uv) * 0.6 + noise(uv * 2.7 + 3.0) * 0.4;
	vec3 water = mix(vec3(0.10, 0.35, 0.45), vec3(0.25, 0.62, 0.68), n);
	vec3 frozen = mix(vec3(0.80, 0.90, 0.98), vec3(0.62, 0.80, 0.95), noise(wpos.xz * 1.5));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(frozen, water, thaw) + fres * 0.2;
	float sp = step(0.97, noise(uv * 6.0)) * thaw;
	EMISSION = vec3(sp * 1.5);
	ALPHA = mix(0.95, 0.82, thaw);
	ROUGHNESS = mix(0.2, 0.05, thaw);
	SPECULAR = 0.9;
}
