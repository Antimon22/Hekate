shader_type spatial;
// Old household things in the ruins: greyed, with dust and a little moss on
// whatever looks up, damp and dark near the floor.
render_mode specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform bool only_rough = false; // the third picture holds roughness alone
uniform vec3 tint = vec3(0.6, 0.55, 0.5);
uniform float grey : hint_range(0.0, 1.0) = 0.35;
uniform float dust = 0.6;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	vec3 arm = texture(arm_tex, UV).rgb;
	c = mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))), grey) * tint;
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 p = abs(wn.y) > 0.6 ? wpos.xz : vec2(wpos.x + wpos.z, wpos.y);
	float a = texture(noise_tex, p * 0.9).r;
	float b = texture(noise_tex, p * 0.23 + 0.37).r;
	c *= 0.72 + 0.56 * b; // stains
	float lies = smoothstep(0.35, 0.9, wn.y) * smoothstep(0.25, 0.65, a * 0.6 + b * 0.5);
	vec3 dirt = mix(vec3(0.16, 0.135, 0.105), vec3(0.055, 0.07, 0.025), smoothstep(0.5, 0.68, b));
	float k = lies * dust;
	ALBEDO = mix(c, dirt, k);
	float rough = only_rough ? arm.r : arm.g;
	ROUGHNESS = mix(clamp(rough + 0.15, 0.0, 1.0), 1.0, k);
	METALLIC = only_rough ? 0.0 : arm.b * (1.0 - k) * 0.7;
	AO = only_rough ? 1.0 : arm.r;
	SPECULAR = 0.35;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0 - 0.6 * k;
}
