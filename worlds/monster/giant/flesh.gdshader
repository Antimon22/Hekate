shader_type spatial;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
#include "surface.gdshaderinc"
// Guts and the open stump: a wet skin. The painted colour, deepened; mottled,
// with fine vessels under the skin, blood in the folds, and over it all a film
// that mirrors the sky in some places and has dried dull in others.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pale = 0.0; // the stump keeps its whites (bone, fat)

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

vec4 tri4(vec3 q, vec3 w) {
	return texture(noise_tex, q.zy) * w.x + texture(noise_tex, q.xz) * w.y + texture(noise_tex, q.xy) * w.z;
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 w = tri_weights(n);
	vec3 base = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	vec4 big = tri4(rest / 19.0, w);
	vec4 small = tri4(rest / 4.3, w);
	float lum = dot(base, vec3(0.3, 0.59, 0.11));
	float white = pale * smoothstep(0.35, 0.6, lum) * (1.0 - smoothstep(1.15, 1.6, base.r / max(base.g, 0.02)));
	vec3 deep = base * mix(vec3(0.62, 0.5, 0.5), vec3(0.78, 0.74, 0.7), smoothstep(0.35, 0.7, big.r));
	deep = mix(deep, vec3(0.2, 0.028, 0.03), 0.4 * smoothstep(0.55, 0.8, small.g * 0.6 + big.g * 0.4)); // bruises
	float vessel = smoothstep(0.9, 0.985, small.a) * smoothstep(0.35, 0.6, big.g);
	deep = mix(deep, vec3(0.16, 0.012, 0.025), vessel * 0.7);
	// Blood gathers underneath and in the folds.
	float pooled = smoothstep(0.45, 0.75, big.b * 0.3 + (1.0 - orm.r) * 0.9 + max(-n.y, 0.0) * 0.45 + small.r * 0.2);
	deep = mix(deep, vec3(0.13, 0.004, 0.006), pooled * 0.6);
	vec3 col = mix(deep, base * vec3(0.8, 0.74, 0.62), white);
	// Where the guts come out of him they are covered in blood (wound/).
	float torn = 1.0 - smoothstep(16.0, 62.0, distance(rest, vec3(-16.0, 24.0, 88.0)) + (big.r - 0.5) * 34.0);
	float run = texture(noise_tex, vec2((rest.x + rest.z * 0.7) * 0.21, rest.y * 0.035)).r;
	float gore = torn * smoothstep(0.62, 0.36, run * 0.6 + small.g * 0.4 - torn * 0.22);
	col = mix(col, mix(vec3(0.15, 0.003, 0.004), vec3(0.05, 0.001, 0.002), smoothstep(0.35, 0.7, small.r)), gore * 0.9);
	pooled = max(pooled, gore);
	float film = smoothstep(0.34, 0.6, big.g * 0.55 + small.r * 0.45 + pooled * 0.2);
	vec3 fold = tri_bend(relief_n, rest / 2.6, w) * 0.55 + tri_bend(relief_n, rest / 0.7, w) * 0.3 * (1.0 - film * 0.6);
	vec2 nt = texture(normal_tex, UV).xy * 2.0 - 1.0;
	vec3 view_n = normalize(TANGENT * nt.x * 1.3 + BINORMAL * nt.y * 1.3 + NORMAL);
	NORMAL = normalize(view_n + (VIEW_MATRIX * vec4(fold, 0.0)).xyz);
	ALBEDO = col * 0.72;
	ROUGHNESS = mix(0.5, 0.13, film) + white * 0.2;
	SPECULAR = 0.36 * smoothstep(-0.75, 0.15, n.y);
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	// Light that goes in and comes out red at the edge of the shadow.
	BACKLIGHT = col * vec3(0.35, 0.1, 0.08) * (1.0 - white);
}
