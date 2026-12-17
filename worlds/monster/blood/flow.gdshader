shader_type spatial;
// Thick blood running along a surface. UV.x: across (0..1), UV.y: metres along
// the flow; UV2.x: speed (m/s), UV2.y: 1 = falling stream (a tube); COLOR.rg: which
// way it runs (world x/z). Near the player it also carries the simulated waves.
render_mode cull_disabled, specular_schlick_ggx, ambient_light_disabled;

#include "ripple.gdshaderinc"
#include "wet.gdshaderinc"

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;

varying float fall;
varying vec3 wpos;
varying vec2 dir;

float n(vec2 p) {
	return textureLod(noise, p, 0.0).r;
}

void vertex() {
	fall = UV2.y;
	dir = COLOR.rg * 2.0 - 1.0;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (fall > 0.5) {
		// The stream swells, necks and sways while it falls.
		float s = UV.y - TIME * UV2.x;
		float lump = n(vec2(s * 0.13, UV.x * 0.5)) - 0.5;
		VERTEX += NORMAL * lump * 0.16;
		VERTEX.x += sin(s * 1.3) * 0.04;
		VERTEX.z += cos(s * 1.1) * 0.04;
	} else {
		float edge = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 4.0); // held by the walls
		VERTEX.y += ripple_h(wpos.xz) * 0.13 * ripple_fade(wpos) * edge;
	}
}

void fragment() {
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 col;
	vec3 wn;
	if (fall > 0.5) {
		// Long smooth strands, drawn out by the fall.
		float y = UV.y - TIME * UV2.x;
		float e = 0.04;
		float a = texture(noise, vec2(UV.x * 1.0, y * 0.06)).r;
		float b = texture(noise, vec2(UV.x * 1.0 + e, y * 0.06)).r;
		float c = texture(noise, vec2(UV.x * 1.0, y * 0.06 + e)).r;
		float far_ = smoothstep(8.0, 35.0, length(VERTEX));
		NORMAL = normalize(NORMAL + (TANGENT * (a - b) * 5.0 + BINORMAL * (a - c) * 1.5) * (1.0 - far_));
		col = mix(BLOOD_THICK, BLOOD_THIN, 0.1 + 0.4 * smoothstep(0.35, 0.7, a));
		wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	} else {
		float side = abs(UV.x * 2.0 - 1.0);
		float fade = ripple_fade(wpos);
		vec3 d = drift(noise, wpos.xz, dir, TIME * UV2.x);
		vec2 slope = d.xy * 0.42 + ripple_slope(wpos.xz) * 0.9 * fade;
		wn = normalize(vec3(-slope.x, 1.0, -slope.y));
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		col = BLOOD_THICK;
		col = mix(col, BLOOD_THIN, 0.4 * smoothstep(0.72, 0.95, side)); // thinner along the stone
		col *= 1.0 - 0.35 * smoothstep(0.93, 1.0, side); // and dried on at its very edge
		col += BLOOD_THIN * smoothstep(0.1, 0.6, ripple_h(wpos.xz) * fade) * 0.5;
	}
	ALBEDO = col;
	ROUGHNESS = 0.1;
	SPECULAR = 0.45;
	CLEARCOAT = 0.3;
	CLEARCOAT_ROUGHNESS = 0.04;
	EMISSION = col * 0.25 + blood_mirror(wn, v);
}
