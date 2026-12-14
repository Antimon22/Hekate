shader_type spatial;
render_mode cull_disabled;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
// The city's stone, wood, roofs, plaster and iron: a scanned texture (Poly
// Haven, CC0; colour, normal, AO/roughness), laid on in world space from three
// sides (stone, plaster, iron) or along the model's UVs (planks and roof tiles,
// which have a direction). On top: every block a little different in tone,
// darker in the cracks, moss on what faces up and in the hollows.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap_anisotropic, repeat_enable; // AO, roughness, metal
uniform sampler2D moss_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_uv = false;
uniform float tile = 2.0;          // metres per texture (world space), or UV repeats when use_uv
uniform vec3 tint : source_color = vec3(1.0);
uniform float variation = 0.25;    // how much the tone wanders from block to block
uniform float moss_amount = 0.5;
uniform float metal = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	VERTEX += strand_offset(UV2, MODEL_MATRIX);
	if (UV2.y < 0.5) {
		VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec3 p) {
	return fract(sin(dot(floor(p), vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 col;
	vec3 nrm;
	vec3 arm;
	if (use_uv) {
		vec2 uv = UV * tile;
		col = texture(albedo_tex, uv).rgb;
		nrm = texture(normal_tex, uv).rgb;
		arm = texture(arm_tex, uv).rgb;
	} else {
		vec3 w = pow(abs(n), vec3(6.0));
		w /= w.x + w.y + w.z;
		vec3 q = wpos / tile;
		col = texture(albedo_tex, q.zy).rgb * w.x + texture(albedo_tex, q.xz).rgb * w.y + texture(albedo_tex, q.xy).rgb * w.z;
		arm = texture(arm_tex, q.zy).rgb * w.x + texture(arm_tex, q.xz).rgb * w.y + texture(arm_tex, q.xy).rgb * w.z;
		// Normal: the strongest side only (blending normal maps of three sides smears them).
		vec2 uvn = w.x > max(w.y, w.z) ? q.zy : (w.y > w.z ? q.xz : q.xy);
		nrm = texture(normal_tex, uvn).rgb;
	}
	// Each block (a cell of about a metre) its own shade of the stone.
	float h = hash(wpos * 0.9 + n * 0.3);
	col *= tint * (1.0 + (h - 0.5) * variation);
	col = mix(col, col * vec3(1.04, 1.0, 0.9), step(0.7, h) * variation); // some warmer
	// Cracks and joints (the AO of the scan) darker still.
	col *= mix(0.75, 1.0, smoothstep(0.2, 0.9, arm.r));
	// Moss: on what faces up, and in the hollows; patchy.
	vec2 mp = (abs(n.y) > 0.6 ? wpos.xz : vec2(wpos.x + wpos.z, wpos.y)) * 0.45;
	float patches = vnoise(wpos / 6.0) * 0.6 + vnoise(wpos / 1.7) * 0.4;
	float up = smoothstep(0.35, 0.85, n.y);
	float hollow = 1.0 - smoothstep(0.25, 0.7, arm.r);
	// On the sides it creeps up from below and down from the top in streaks.
	float side = (1.0 - up) * smoothstep(0.4, 0.75, vnoise(vec3((wpos.x + wpos.z) / 1.2, wpos.y / 5.0, 0.0)));
	float m = clamp((up * 0.9 + hollow * 0.45 + side * 0.32) * moss_amount * 1.6 + (patches - 0.5) * 1.4, 0.0, 1.0);
	m = smoothstep(0.35, 0.65, m);
	vec3 moss = texture(moss_tex, mp).rgb * vec3(0.5, 0.56, 0.3); // olive, not lawn
	ALBEDO = mix(col, moss, m);
	NORMAL_MAP = mix(nrm, vec3(0.5, 0.5, 1.0), m * 0.6);
	NORMAL_MAP_DEPTH = 1.2;
	AO = mix(1.0, arm.r, 0.6);
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = mix(arm.g, 1.0, m);
	METALLIC = arm.b * metal;
	SPECULAR = 0.4;
}
