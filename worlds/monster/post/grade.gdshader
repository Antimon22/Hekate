shader_type canvas_item;
// Film look for City of Life: a touch of sharpening, cool shadows against warm
// light, an S-curve, darker corners and fine grain. One pass over the finished picture.

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float sharpen = 0.35;
uniform float vignette = 0.24;
uniform float grain = 0.018;
uniform float contrast = 0.22;
uniform vec2 sun_uv = vec2(-2.0); // where the sun is in the picture
uniform float sun_amount = 0.0;   // 0 when hidden or behind you

// A soft round spot, in picture heights.
float spot(vec2 p, vec2 at, float r, float soft) {
	return 1.0 - smoothstep(r * (1.0 - soft), r, length(p - at));
}

vec3 flare(vec2 uv, float aspect) {
	vec2 k = vec2(aspect, 1.0);
	vec2 p = (uv - 0.5) * k;
	vec2 s = (sun_uv - 0.5) * k;
	float d = length(p - s);
	vec3 f = vec3(1.0, 0.82, 0.55) * (0.12 * exp(-d * 9.0) + 0.55 * exp(-d * 38.0)); // glare
	float a = atan(p.y - s.y, p.x - s.x);
	f += vec3(1.0, 0.86, 0.62) * pow(abs(sin(a * 4.0 + 0.4)), 40.0) * exp(-d * 11.0) * 0.35; // rays
	f += vec3(0.95, 0.75, 0.55) * exp(-abs(p.y - s.y) * 160.0) * exp(-abs(p.x - s.x) * 4.5) * 0.3; // streak
	// Reflections inside the lens, along the line through the middle.
	f += vec3(0.35, 0.55, 1.0) * spot(p, -s * 0.35, 0.035, 0.35) * 0.13;
	f += vec3(0.5, 1.0, 0.6) * spot(p, -s * 0.7, 0.07, 0.25) * 0.07;
	f += vec3(1.0, 0.55, 0.35) * spot(p, -s * 1.15, 0.11, 0.18) * 0.07;
	f += vec3(0.7, 0.5, 1.0) * spot(p, s * 0.45, 0.022, 0.5) * 0.16;
	float ring = length(p + s * 0.2) - 0.36;
	f += vec3(0.5 + ring * 14.0, 0.6, 0.5 - ring * 14.0) * exp(-ring * ring * 2500.0) * 0.06;
	return f * sun_amount;
}

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 c = texture(screen, SCREEN_UV).rgb;
	vec3 around = texture(screen, SCREEN_UV + vec2(px.x, 0.0)).rgb + texture(screen, SCREEN_UV - vec2(px.x, 0.0)).rgb
		+ texture(screen, SCREEN_UV + vec2(0.0, px.y)).rgb + texture(screen, SCREEN_UV - vec2(0.0, px.y)).rgb;
	c += clamp(c - around * 0.25, -0.08, 0.08) * sharpen;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	// Cool, deep shadows against warm light, then a gentle S-curve for contrast.
	c += mix(vec3(-0.01, 0.0, 0.018), vec3(0.018, 0.008, -0.014), smoothstep(0.08, 0.7, l));
	vec3 cc = clamp(c, 0.0, 1.0);
	c = mix(c, cc * cc * (3.0 - 2.0 * cc), contrast);
	c += flare(SCREEN_UV, SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x) * (1.0 - c * 0.5);
	vec2 d = SCREEN_UV - 0.5;
	c *= 1.0 - vignette * smoothstep(0.25, 0.75, length(d));
	float n = fract(sin(dot(FRAGCOORD.xy + fract(TIME * 7.0) * 113.0, vec2(12.9898, 78.233))) * 43758.5453);
	c += (n - 0.5) * grain;
	COLOR = vec4(c, 1.0);
}
