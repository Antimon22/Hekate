shader_type spatial;
// Feathers of the crow man: cut-out cards seen from both sides, nearly black,
// with a blue and violet sheen that shifts with the angle of view.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley;

uniform sampler2D farbe : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normale : hint_normal, filter_linear_mipmap_anisotropic;
uniform float hell = 1.0;
uniform float schimmer = 0.55;
uniform vec3 blau : source_color = vec3(0.15, 0.27, 0.52);
uniform vec3 violett : source_color = vec3(0.27, 0.19, 0.46);

varying vec3 art; // brightness, hue, along the feather

void vertex() {
	art = COLOR.rgb;
}

void fragment() {
	vec4 t = texture(farbe, UV);
	float nah = textureQueryLod(farbe, UV).y;
	// Far away the thin barbs average out: lower the threshold, so feathers do not get thinner.
	ALPHA = clamp(t.a * (1.0 + max(nah, 0.0) * 0.25), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	float nv = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float grat = pow(1.0 - nv, 2.0);
	vec3 ton = mix(blau, violett, smoothstep(0.2, 0.8, art.g * 0.8 + grat * 0.5));
	float l = dot(t.rgb, vec3(0.33));
	// Most of the colour lies in the sheen, not in the feather itself.
	vec3 grund = mix(vec3(l), t.rgb, 0.45) * (0.65 + 0.5 * art.r);
	ALBEDO = (grund + ton * l * schimmer * (1.6 + 2.0 * grat)) * hell;
	NORMAL_MAP = texture(normale, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = mix(0.8, 0.62, smoothstep(0.1, 0.6, art.b));
	SPECULAR = 0.2; // the sheen is in the colour; more turns the cloak white in the sun
	AO = mix(0.45, 1.0, smoothstep(0.0, 0.45, art.b));
	AO_LIGHT_AFFECT = 0.6;
}
