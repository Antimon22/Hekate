shader_type spatial;
// Thick blood running along a surface. UV.x: across (0..1), UV.y: metres along
// the flow; UV2.x: speed (m/s), UV2.y: 1 = falling stream (a tube).
// Near the player the surface also carries the simulated waves.
render_mode cull_disabled, specular_schlick_ggx, ambient_light_disabled;

#include "ripple.gdshaderinc"

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color = vec3(0.14, 0.0, 0.004);
uniform vec3 bright : source_color = vec3(0.42, 0.008, 0.006);

varying float fall;
varying vec3 wpos;

float n(vec2 p) {
	return textureLod(noise, p, 0.0).r;
}

void vertex() {
	fall = UV2.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (fall > 0.5) {
		// Lumps running down: the stream swells, necks and sways.
		float s = UV.y - TIME * UV2.x;
		float lump = n(vec2(s * 0.21, UV.x * 0.9)) - 0.5;
		VERTEX += NORMAL * (lump * 0.2 + sin(s * 3.1 + UV.x * 6.283) * 0.018);
		VERTEX.x += sin(s * 1.3) * 0.04;
		VERTEX.z += cos(s * 1.1) * 0.04;
	} else {
		float edge = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 4.0); // held by the walls
		float slow = n(vec2(UV.x * 0.5, (UV.y - TIME * UV2.x) * 0.3)) - 0.5;
		VERTEX.y += (slow * 0.045 + ripple_h(wpos.xz) * 0.13 * ripple_fade(wpos)) * edge;
	}
}

void fragment() {
	float t = TIME * UV2.x;
	vec2 a = vec2(UV.x * 0.8, (UV.y - t) * 0.34);
	vec2 b = vec2(UV.x * 1.7 + 0.37, (UV.y - t * 0.72) * 0.75);
	float h = texture(noise, a).r * 0.65 + texture(noise, b).r * 0.35;
	float e = 0.02;
	vec2 g = vec2(texture(noise, a + vec2(e, 0.0)).r - texture(noise, a).r, texture(noise, a + vec2(0.0, e)).r - texture(noise, a).r)
		+ 0.5 * vec2(texture(noise, b + vec2(e, 0.0)).r - texture(noise, b).r, texture(noise, b + vec2(0.0, e)).r - texture(noise, b).r);
	vec3 col = mix(deep, bright, smoothstep(0.32, 0.74, h));
	if (fall > 0.5) {
		// Drawn out long by the fall; far off one dark, wet strand.
		float s = texture(noise, vec2(UV.x * 0.6, (UV.y - t) * 0.05)).r;
		float far_ = smoothstep(6.0, 30.0, length(VERTEX));
		col = mix(deep, bright, 0.12 + 0.55 * smoothstep(0.35, 0.7, mix(h * 0.35 + s * 0.65, s, far_)));
		g *= 1.0 - far_;
		NORMAL_MAP = vec3(0.5 - g.x * 2.6, 0.5 - g.y * 2.6, 1.0);
	} else {
		float side = abs(UV.x * 2.0 - 1.0);
		col *= 1.0 - 0.5 * smoothstep(0.7, 1.0, side); // thick dark rim along the stone
		float fade = ripple_fade(wpos);
		vec2 wave = ripple_slope(wpos.xz) * 0.9 * fade;
		vec3 wn = normalize(vec3(-wave.x + g.x * 1.6, 1.0, -wave.y + g.y * 1.6));
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		col += bright * clamp(ripple_h(wpos.xz) * fade * 3.0, 0.0, 1.0) * 0.7;
	}
	// Seen flat it mirrors the sky, seen from above it is dark and deep.
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	ALBEDO = col;
	ROUGHNESS = 0.07 + 0.12 * (1.0 - h);
	SPECULAR = 0.25;
	CLEARCOAT = 0.18;
	CLEARCOAT_ROUGHNESS = 0.05;
	EMISSION = col * 0.45 + vec3(0.05, 0.012, 0.01) * fres;
}
