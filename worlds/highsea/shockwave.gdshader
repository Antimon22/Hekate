shader_type canvas_item;
// The leviathan's roar, felt: a ring of pressed air running out from its
// mouth over the whole picture (sea, sky, boat), bending it as it passes,
// and a moment of smear when it goes through you.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 center = vec2(0.5); // the mouth on the screen
uniform float aspect = 1.78;
uniform float radius = 0.0;
uniform float width = 0.16;
uniform float strength = 0.0;
uniform float smear = 0.0;

void fragment() {
	vec2 d = (SCREEN_UV - center) * vec2(aspect, 1.0);
	float r = length(d);
	vec2 dir = d / max(r, 1e-4) / vec2(aspect, 1.0);
	float x = (r - radius) / width;
	float ring = exp(-x * x) * strength;
	float bend = -x * ring * 0.11; // squeezed ahead of the front, stretched behind
	vec2 uv = SCREEN_UV + dir * bend;
	vec3 c = vec3(0.0);
	for (int i = 0; i < 7; i++) {
		float k = (float(i) / 6.0 - 0.5) * (smear * 0.07 + ring * 0.02);
		c += textureLod(screen_tex, uv + dir * k * r, 0.0).rgb;
	}
	COLOR = vec4(c / 7.0 * (1.0 + ring * 0.16), 1.0);
}
