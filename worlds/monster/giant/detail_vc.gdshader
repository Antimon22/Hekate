shader_type spatial;
render_mode cull_disabled;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
// Vertex-coloured parts (scales, sinews): colour from the mesh, surface structure from a world-space rock detail layer.
uniform sampler2D detail_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_big = 1.6;
uniform float tile_small = 0.3;
uniform float rough = 0.72;
uniform float darken = 0.8;
uniform float fade_end = 200.0;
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
vec4 tri(sampler2D t, vec3 p, vec3 w, float s) {
	vec3 q = p / s;
	return texture(t, q.zy) * w.x + texture(t, q.xz) * w.y + texture(t, q.xy) * w.z;
}
void fragment() {
	vec3 w = pow(abs(normalize(wnrm)), vec3(6.0));
	w /= (w.x + w.y + w.z);
	float k = 1.0 - smoothstep(20.0, fade_end, length(VERTEX));
	float da = tri(detail_a, wpos, w, tile_big).r * 0.6 + tri(detail_a, wpos, w, tile_small).r * 0.4;
	ALBEDO = COLOR.rgb * darken * mix(1.0, clamp(da * 2.0, 0.2, 1.5), 0.85 * k);
	vec3 n1 = tri(detail_n, wpos, w, tile_big).xyz;
	vec3 n2 = tri(detail_n, wpos, w, tile_small).xyz;
	NORMAL_MAP = vec3(0.5 + ((n1.xy - 0.5) * 1.2 + (n2.xy - 0.5) * 1.6) * 0.5 * k, 1.0);
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
