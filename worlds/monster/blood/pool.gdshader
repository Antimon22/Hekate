shader_type spatial;
// A small lake of blood where a stream lands: it wells out from the middle and
// towards the rim it breaks up and dissolves. UV: -1..1 from the middle,
// UV2.x: radius in metres. Near the player it carries the simulated waves.
render_mode cull_disabled, specular_schlick_ggx, ambient_light_disabled;

#include "ripple.gdshaderinc"

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color = vec3(0.19, 0.0, 0.004);
uniform vec3 bright : source_color = vec3(0.3, 0.006, 0.004);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float keep = 1.0 - smoothstep(0.3, 0.95, length(UV));
	float ring = sin(length(UV) * UV2.x * 4.0 - TIME * 3.2) * (1.0 - smoothstep(0.05, 0.6, length(UV)));
	VERTEX.y += ring * 0.02 + ripple_h(wpos.xz) * 0.13 * ripple_fade(wpos) * keep;
}

void fragment() {
	float r = length(UV);
	vec2 p = UV * UV2.x;
	float n = texture(noise, p * 0.09 + vec2(TIME * 0.012, 0.0)).r;
	float m = texture(noise, p * 0.23 - vec2(0.0, TIME * 0.02)).r;
	float ring = cos(r * UV2.x * 4.0 - TIME * 3.2 + n * 2.0) * (1.0 - smoothstep(0.05, 0.7, r));
	// The rim frays: holes grow outward and drift, the blood is used up.
	float keep = 1.0 - smoothstep(0.45, 1.0, r + (n - 0.5) * 0.7);
	float hole = texture(noise, p * 0.3 + vec2(TIME * 0.025, TIME * 0.017)).r;
	if (UV2.y > 0.5) { // lying in its bowl: a whole puddle, the earth makes the rim
		keep = 1.0 - smoothstep(0.9, 1.05, r + (n - 0.5) * 0.2);
		hole = 0.0;
	}
	float left = keep + 0.25 - hole;
	if (keep <= 0.02 || left < 0.0) {
		discard;
	}
	float fade = ripple_fade(wpos);
	vec2 slope = ripple_slope(wpos.xz) * 0.9 * fade - normalize(UV + vec2(1e-4)) * ring * 0.14;
	vec3 wn = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float thin = smoothstep(0.0, 0.14, left); // the edge of each patch: a dark, thin skin
	vec3 col = mix(deep, bright, smoothstep(0.25, 0.85, m)) * mix(0.45, 1.0, thin);
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	col *= 1.0 + clamp(ripple_h(wpos.xz) * fade * 7.0, -0.55, 1.4); // crests catch the light
	ALBEDO = col;
	ROUGHNESS = mix(0.35, 0.06, thin);
	SPECULAR = 0.25;
	CLEARCOAT = 0.18 * thin;
	CLEARCOAT_ROUGHNESS = 0.05;
	// The flanks of the waves catch the morning light.
	float glint = clamp(dot(ripple_slope(wpos.xz), vec2(0.7, 0.6)) * fade * 0.9, 0.0, 1.0);
	EMISSION = col * 0.4 + vec3(0.05, 0.012, 0.01) * fres + vec3(0.32, 0.07, 0.05) * glint;
}
