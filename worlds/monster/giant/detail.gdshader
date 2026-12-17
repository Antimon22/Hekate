shader_type spatial;
render_mode cull_disabled;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
#include "hand.gdshaderinc"
#include "surface.gdshaderinc"
// Baked colour / normal / ORM of the model + a world-space (triplanar) rock detail layer so that surfaces stay sharp up close.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_big = 4.0;     // metres per detail tile, coarse
uniform float tile_small = 0.7;   // metres per detail tile, fine
uniform float detail_strength = 1.0;
uniform float color_strength = 0.75;
uniform float fade_start = 40.0;
uniform float fade_end = 260.0;
uniform float desat = 0.0;
uniform float rough_min = 0.0;
uniform float rough_mul = 1.0;
uniform vec3 tint = vec3(1.0, 0.82, 0.60);
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float moss_amount = 0.5;
uniform vec3 shade = vec3(0.6, 0.56, 0.5); // the painted skin is too bright in the sun

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 turn;

void vertex() {
	VERTEX += strand_offset(UV2, MODEL_MATRIX);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	turn = vec4(0.0, 0.0, 0.0, 1.0);
	if (UV2.y < 0.5) {
		giant_move(MODEL_MATRIX, VERTEX, NORMAL, TANGENT, BINORMAL, turn);
	}
}

vec4 tri(sampler2D t, vec3 p, vec3 w, float s) {
	vec3 q = p / s;
	return texture(t, q.zy) * w.x + texture(t, q.xz) * w.y + texture(t, q.xy) * w.z;
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 w = tri_weights(n);
	float dist = length(VERTEX);
	float k = detail_strength * (1.0 - smoothstep(fade_start, fade_end, dist));
	vec3 base = texture(albedo_tex, UV).rgb;
	// pull the AI skin texture towards beige-grey (pink / marbled patches look unnatural); strong reds (wounds) stay
	float lum = dot(base, vec3(0.30, 0.59, 0.11));
	float redness = smoothstep(0.75, 1.3, base.r / (base.g + base.b + 0.02));
	float cl = 0.30 * tanh(lum / 0.30);
	base = mix(base, vec3(cl) * tint * 0.85, desat * (1.0 - redness));
	base *= mix(shade, vec3(1.0), redness);
	vec3 big = tri_rgb(noise_tex, wpos / 31.0, w);
	vec3 small = tri_rgb(noise_tex, wpos / 6.0, w);
	float da = tri(detail_a, wpos, w, tile_big).r * 0.6 + tri(detail_a, wpos, w, tile_small).r * 0.4;
	vec3 col = base * mix(1.0, clamp(da * 2.0, 0.25, 1.6), color_strength * k);
	col *= 0.75 + 0.5 * big.r; // patches, as weather leaves them
	// Dirt runs down him, and it is damp underneath.
	float steep = 1.0 - smoothstep(0.35, 0.75, abs(n.y));
	float streak = texture(noise_tex, vec2((wpos.x + wpos.z) / 19.0, wpos.y / 110.0)).g;
	col *= 1.0 - 0.4 * steep * smoothstep(0.46, 0.72, streak);
	float wet = smoothstep(0.5, 0.72, big.g * 0.6 + streak * 0.4 - n.y * 0.1);
	vec2 n0 = texture(normal_tex, UV).xy * 2.0 - 1.0;
	vec3 bend = (tri_bend(detail_n, wpos / tile_big, w) * 1.1 + tri_bend(detail_n, wpos / tile_small, w) * 0.8) * k;
	vec3 orm = texture(orm_tex, UV).rgb;
	float rough = clamp(max(orm.g * (0.9 + 0.2 * da) * rough_mul, rough_min), 0.05, 1.0);
	rough = mix(rough, 0.35, wet * 0.6);
	col *= 1.0 - 0.3 * wet;
	// Moss and lichen settle on what faces up and in the folds.
	float want = smoothstep(0.25, 0.9, n.y) * 0.5 + (1.0 - orm.r) * 0.5 + (big.g - 0.5) * 0.9 + (small.g - 0.5) * 0.5 + (0.5 - da) * 0.4;
	float m = smoothstep(0.5, 0.78, want * (0.6 + moss_amount)) * step(0.01, moss_amount) * (1.0 - redness);
	col = mix(col, mix(vec3(0.025, 0.034, 0.01), vec3(0.105, 0.108, 0.035), small.b * 0.6 + da * 0.5), m);
	ALBEDO = col;
	NORMAL = normalize(TANGENT * n0.x + BINORMAL * n0.y + NORMAL + (VIEW_MATRIX * vec4(turned(normalize(turn), bend), 0.0)).xyz);
	AO = mix(1.0, orm.r, 0.6);
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = mix(rough, 0.95, m);
	SPECULAR = 0.4;
}
