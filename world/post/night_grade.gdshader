shader_type spatial;
// Night vision grading (full-screen, drawn by world.gd as a screen quad).
// In dim light the eye switches from cones to rods: colour fades and what
// is left shifts toward blue-grey (Purkinje shift). Bright things (moon,
// flowers in moonlight, the character's eyes) keep more of their colour.
// Works on the linear HDR image before tonemapping and exposure.
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float strength : hint_range(0.0, 1.0) = 0.6;
uniform vec3 rod_tint : source_color = vec3(0.62, 0.74, 1.0); // colour of rod vision
uniform vec2 rod_range = vec2(0.015, 0.35); // luminance: below x fully rods, above y fully cones
uniform float keep_saturation = 0.3; // colour kept even in full rod vision

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0); // QuadMesh 2x2 -> covers the screen
}

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float photopic = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float scotopic = dot(c, vec3(0.03, 0.55, 0.42)); // rods favour blue-green
	float rods = 1.0 - smoothstep(rod_range.x, rod_range.y, photopic);
	vec3 rod_vision = mix(vec3(scotopic), c, keep_saturation) * rod_tint * 1.1;
	ALBEDO = mix(c, rod_vision, rods * strength);
	ALPHA = 1.0;
}
