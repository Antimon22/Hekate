shader_type spatial;
render_mode cull_disabled;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
#include "hand.gdshaderinc"
#include "surface.gdshaderinc"
// Vertex-coloured parts (scales, sinews): colour from the mesh, surface structure from a world-space rock detail layer.
uniform sampler2D detail_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_big = 1.6;
uniform float tile_small = 0.3;
uniform float rough = 0.72;
uniform float darken = 0.8;
uniform float fade_end = 200.0;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float moss_amount = 0.6;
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
	float k = 1.0 - smoothstep(20.0, fade_end, length(VERTEX));
	float da = tri(detail_a, wpos, w, tile_big).r * 0.6 + tri(detail_a, wpos, w, tile_small).r * 0.4;
	vec3 big = tri_rgb(noise_tex, wpos / 31.0, w);
	vec3 small = tri_rgb(noise_tex, wpos / 5.0, w);
	// Horn: browner and darker than painted, each patch its own, pale where worn.
	vec3 col = COLOR.rgb;
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(vec3(lum) * vec3(0.95, 0.82, 0.62), col, 0.45) * darken * (0.6 + 0.75 * big.r);
	col *= mix(1.0, clamp(da * 2.0, 0.2, 1.5), 0.85 * k);
	float gloss = smoothstep(0.45, 0.75, small.g * 0.6 + big.b * 0.4);
	float want = smoothstep(0.1, 0.85, n.y) * 0.5 + (big.g - 0.5) * 1.0 + (small.r - 0.5) * 0.5 + (0.5 - da) * 0.3;
	float m = smoothstep(0.42, 0.6, want * (0.5 + moss_amount)) * step(0.01, moss_amount);
	col = mix(col, mix(vec3(0.035, 0.05, 0.012), vec3(0.17, 0.19, 0.05), small.b * 0.6 + da * 0.5), m);
	vec3 bend = (tri_bend(detail_n, wpos / tile_big, w) * 1.2 + tri_bend(detail_n, wpos / tile_small, w)) * k;
	ALBEDO = col;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(turned(normalize(turn), bend), 0.0)).xyz);
	ROUGHNESS = mix(mix(rough, 0.38, gloss * 0.7), 0.95, m);
	SPECULAR = 0.45;
}
