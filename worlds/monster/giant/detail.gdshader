shader_type spatial;
render_mode cull_disabled;
#include "strands.gdshaderinc"
#include "motion.gdshaderinc"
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
	float dist = length(VERTEX);
	float k = detail_strength * (1.0 - smoothstep(fade_start, fade_end, dist));
	vec3 base = texture(albedo_tex, UV).rgb;
	// pull the AI skin texture towards beige-grey (pink / marbled patches look unnatural); strong reds (wounds) stay
	float lum = dot(base, vec3(0.30, 0.59, 0.11));
	float redness = smoothstep(0.75, 1.3, base.r / (base.g + base.b + 0.02));
	float hi = smoothstep(0.35, 0.7, lum);
	float cl = 0.30 * tanh(lum / 0.30);
	vec3 calm = vec3(cl) * tint * 0.85;
	base = mix(base, calm, desat * (1.0 - redness));
	float da = tri(detail_a, wpos, w, tile_big).r * 0.6 + tri(detail_a, wpos, w, tile_small).r * 0.4;
	ALBEDO = base * mix(1.0, clamp(da * 2.0, 0.25, 1.6), color_strength * k);
	vec3 n0 = texture(normal_tex, UV).xyz;
	vec3 n1 = tri(detail_n, wpos, w, tile_big).xyz;
	vec3 n2 = tri(detail_n, wpos, w, tile_small).xyz;
	vec3 nd = vec3((n1.xy - 0.5) * 0.9 + (n2.xy - 0.5) * 1.2, 0.0) * k;
	vec3 nn = vec3((n0.xy - 0.5) * 2.0 + nd.xy, 1.0);
	NORMAL_MAP = vec3(nn.xy * 0.5 + 0.5, n0.z);
	NORMAL_MAP_DEPTH = 1.0;
	vec3 orm = texture(orm_tex, UV).rgb;
	AO = mix(1.0, orm.r, 0.45);
	AO_LIGHT_AFFECT = 0.3;
	ROUGHNESS = clamp(max(orm.g * (0.9 + 0.2 * da) * rough_mul, rough_min), 0.05, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.35;
}
