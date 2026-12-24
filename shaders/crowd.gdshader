shader_type spatial;
// Instanced spectators (assets/props/fan_hi.glb / fan_lo.glb, built in Blender).
// Mesh UV: u = arm weight (0 body, 0.5 upper arm, 1 forearm), v = part
// (0 shirt, 0.33 pants, 0.66 skin, 1 hair/shoes). COLOR = shirt color.
// INSTANCE_CUSTOM: r = skin tone, g = phase, b = how energetic this fan is,
// a = shirt brightness.

render_mode cull_back, diffuse_lambert, specular_disabled;

uniform float excitement = 0.2;      // 0 calm .. 1 everyone on their feet
uniform vec3 skin_light : source_color = vec3(0.93, 0.76, 0.62);
uniform vec3 skin_dark : source_color = vec3(0.29, 0.17, 0.10);
uniform float near_fade = 11.0;      // meters: fans closer than this to the camera dissolve

varying vec3 v_shirt;
varying vec3 v_pants;
varying float v_skin;
varying float v_part;

void vertex() {
	float phase = INSTANCE_CUSTOM.g * 6.2831;
	float energy = INSTANCE_CUSTOM.b;
	float e = clamp(excitement * (0.5 + energy), 0.0, 1.0);
	float bounce = max(0.0, sin(TIME * (5.0 + energy * 4.0) + phase)) * 0.12 * e;
	float stand = smoothstep(0.55, 0.9, e) * 0.25;
	VERTEX.y += bounce + stand;
	// Arms go up when the building gets loud; forearms more than upper arms.
	float arm = UV.x;
	float raise = e * (0.6 + 0.4 * sin(TIME * 7.0 + phase));
	VERTEX.y += arm * raise * 0.42;
	VERTEX.z -= arm * raise * 0.12;
	VERTEX.x += sin(TIME * 0.8 + phase) * 0.02;
	v_shirt = COLOR.rgb * INSTANCE_CUSTOM.a;
	// Pants: denim, khaki or black, picked from the instance's random values.
	float pick = fract(INSTANCE_CUSTOM.r * 7.31 + INSTANCE_CUSTOM.g * 3.17);
	v_pants = pick < 0.45 ? vec3(0.12, 0.16, 0.26) : (pick < 0.7 ? vec3(0.45, 0.38, 0.27) : vec3(0.05, 0.05, 0.06));
	v_skin = INSTANCE_CUSTOM.r;
	v_part = 1.0 - UV.y;   // glTF flips V on export
}

void fragment() {
	vec3 skin = mix(skin_light, skin_dark, v_skin);
	// Dissolve fans right in front of the lens (broadcast camera sits in the stands).
	float fade = smoothstep(near_fade * 0.7, near_fade, length(VERTEX));
	vec2 cell = mod(floor(FRAGCOORD.xy), 2.0);
	float dither = (cell.x * 2.0 + cell.y + 0.5) / 4.0;
	if (fade < dither) {
		discard;
	}
	vec3 col = v_shirt;
	col = v_part > 0.2 ? v_pants : col;
	col = v_part > 0.5 ? skin : col;
	col = v_part > 0.85 ? vec3(0.04, 0.035, 0.03) : col;
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
