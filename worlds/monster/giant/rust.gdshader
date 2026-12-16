shader_type spatial;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
#include "surface.gdshaderinc"
// Chains, shackles, brackets: old iron. Where it rubs, dark bare metal that
// mirrors; elsewhere scabs of rust, rough and orange-brown; on top some moss.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arh_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile = 2.5;
uniform float rusty = 0.55;
uniform float moss_amount = 0.5;

varying vec3 rest;
varying vec3 wnrm;

void vertex() {
	rest = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	VERTEX += strand_offset(UV2, MODEL_MATRIX);
	if (UV2.y < 0.5) {
		VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion(rest);
	}
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 w = tri_weights(n);
	vec3 q = rest / tile;
	vec3 scan = tri_rgb(albedo_tex, q, w);
	vec3 arh = tri_rgb(arh_tex, q, w);
	vec3 big = tri_rgb(noise_tex, rest / 23.0, w);
	vec3 small = tri_rgb(noise_tex, rest / 3.1, w);
	float lum = dot(scan, vec3(0.3, 0.59, 0.11));
	scan = mix(vec3(lum), scan, 0.72);
	float r = smoothstep(0.36, 0.6, small.r * 0.5 + big.g * 0.3 + arh.b * 0.2 + (rusty - 0.5));
	vec3 iron = vec3(0.12, 0.112, 0.105) * (0.6 + 0.8 * small.b);
	vec3 rust = scan * mix(vec3(0.42, 0.4, 0.4), vec3(0.85, 0.74, 0.62), smoothstep(0.35, 0.75, small.g));
	vec3 col = mix(iron, rust, r) * (0.65 + 0.6 * arh.b);
	float rough = mix(0.3 + 0.25 * small.b, 0.62 + 0.35 * arh.g, r);
	// Damp runs along the undersides and dries on top.
	float wet = smoothstep(0.45, 0.7, big.r - n.y * 0.12);
	col *= 1.0 - 0.35 * wet;
	rough = mix(rough, 0.3, wet * 0.6);
	vec3 turf = tri_rgb(moss_tex, rest / 1.6, w);
	float tl = dot(turf, vec3(0.3, 0.59, 0.11));
	float m = smoothstep(0.58, 0.72, (tl - 0.35) * 0.9 + smoothstep(0.2, 0.9, n.y) * 0.5 + (big.g - 0.5) * 0.9 + (small.g - 0.5) * 0.5 + moss_amount * 0.2);
	col = mix(col, mix(vec3(0.018, 0.026, 0.006), vec3(0.14, 0.15, 0.045), smoothstep(0.1, 0.6, tl)), m);
	vec3 bend = tri_bend(normal_tex, q, w) * mix(0.9, 2.6, r) + tri_bend(normal_tex, q * 0.31, w) * 1.6;
	bend = mix(bend, tri_bend(moss_n, rest / 1.6, w) * 1.8, m);
	ALBEDO = col;
	NORMAL = normalize((VIEW_MATRIX * vec4(n + bend, 0.0)).xyz);
	METALLIC = (1.0 - r) * (1.0 - m) * 0.9;
	ROUGHNESS = mix(rough, 0.95, m);
	SPECULAR = 0.5;
	AO = arh.r;
	AO_LIGHT_AFFECT = 0.3;
}
