shader_type spatial;
// The light shock wave when his fist shuts: a thin shell of pressed air that
// bends what is seen through its rim.
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float strength = 0.0;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = smoothstep(0.55, 0.12, facing) * smoothstep(0.0, 0.1, facing);
	vec2 bend = normalize(NORMAL).xy * vec2(1.0, -1.0) * rim * strength * 0.035;
	ALBEDO = textureLod(screen, SCREEN_UV - bend, 0.0).rgb * (1.0 + rim * strength * 0.12);
	ALPHA = smoothstep(0.0, 0.2, rim * strength);
}
