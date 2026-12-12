// The simulated height of the blood around the player (ripples.gd), fading
// out between 8 and 10 m: further off only the moving pattern is drawn.
global uniform vec3 fx_player_pos;
uniform sampler2D ripples : filter_linear, repeat_disable, hint_default_black;
uniform vec2 ripple_origin = vec2(0.0);
uniform float ripple_size = 24.0;

float ripple_fade(vec3 world) {
	return 1.0 - smoothstep(8.0, 10.0, distance(world.xz, fx_player_pos.xz));
}

float ripple_h(vec2 xz) {
	return textureLod(ripples, (xz - ripple_origin) / ripple_size, 0.0).r;
}

// Slope of the surface in world x/z, ready to bend the normal.
vec2 ripple_slope(vec2 xz) {
	float e = ripple_size / 384.0;
	return vec2(ripple_h(xz + vec2(e, 0.0)) - ripple_h(xz - vec2(e, 0.0)),
		ripple_h(xz + vec2(0.0, e)) - ripple_h(xz - vec2(0.0, e))) / (2.0 * e);
}
