shader_type spatial;
// Player skin: one shader for every player. The detail map (baked by
// tools/blender/player_detail.py in the body UVs) marks lips, nails, eyebrows
// and the beard zone; colors come from the roster's skin and hair colors.
render_mode cull_back;

uniform vec3 skin_color : source_color = vec3(0.63, 0.47, 0.35);
uniform vec3 hair_color : source_color = vec3(0.1, 0.08, 0.06);
uniform sampler2D detail : hint_default_black, filter_linear_mipmap;
uniform float brow_density = 0.85;
uniform float beard = 0.0;        // 0 clean-shaven, ~0.3 stubble, 1 full beard
uniform float sweat = 0.0;        // late-game sheen

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 d = texture(detail, UV);
	vec3 col = skin_color;
	// Subtle tone variation so large areas of skin don't look flat.
	float n = hash(floor(UV * 512.0)) * 0.04 - 0.02;
	col *= 1.0 + n;
	// Lips: deeper and a touch redder than the skin.
	col = mix(col, col * vec3(0.78, 0.6, 0.58), d.r * 0.85);
	// Nails: lighter, pinker.
	col = mix(col, mix(col, vec3(0.92, 0.78, 0.74), 0.55), d.g);
	// Beard: patchy stubble at low values, solid at high values.
	float grain = hash(floor(UV * 2048.0));
	// Stubble is a soft shadow; past ~0.45 it grows into a solid beard.
	float shadow = d.a * smoothstep(0.0, 0.35, beard) * 0.35;
	col = mix(col, col * 0.55 + hair_color * 0.25, shadow);
	float full = smoothstep(0.45, 0.85, beard);
	float coverage = smoothstep(0.25, 0.6, d.a) * full;
	col = mix(col, hair_color, coverage * (0.8 + 0.2 * grain));
	// Eyebrows: hair colored, slightly feathered.
	col = mix(col, hair_color * 0.9, clamp(d.b * brow_density * (0.75 + 0.5 * grain), 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = mix(0.52, 0.32, sweat) + d.r * -0.12 - d.g * 0.2;
	SPECULAR = 0.42;
	// Cheap subsurface look: light bleeding through thin areas reads warm.
	BACKLIGHT = col * vec3(0.55, 0.22, 0.15) * 0.35;
	RIM = 0.18;
	RIM_TINT = 0.55;
}
