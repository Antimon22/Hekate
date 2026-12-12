shader_type spatial;
// Leaf cards of the plants: a photographed sprig cut out by its alpha, tinted
// by the old leaf colour, lit through from behind and stirring in the wind.
// UV.x < 0: a solid blade without a picture (grass).
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D leaf : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

#include "../giant/motion.gdshaderinc"

varying vec3 tone;

void vertex() {
	tone = COLOR.rgb;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float loose = UV.x < 0.0 ? 0.0 : clamp(length(UV - 0.5) * 1.6, 0.0, 1.0);
	VERTEX.x += sin(TIME * 1.7 + w.x * 0.9 + w.y * 1.3) * 0.045 * loose;
	VERTEX.z += sin(TIME * 1.3 + w.z * 1.1 + w.y * 0.7) * 0.045 * loose;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion(w);
}

void fragment() {
	vec3 hue = normalize(tone + 0.015) * 1.75;
	if (UV.x < 0.0) {
		ALBEDO = tone * 0.85;
	} else {
		vec4 t = texture(leaf, UV);
		// Far away the smaller mip levels thin the leaves out: make up for it.
		float a = t.a * (1.0 + max(textureQueryLod(leaf, UV).y, 0.0) * 0.25);
		ALPHA = a;
		ALPHA_SCISSOR_THRESHOLD = 0.45;
		ALPHA_ANTIALIASING_EDGE = 0.3;
		ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(leaf, 0));
		ALBEDO = t.rgb * mix(vec3(1.15), hue, 0.45);
	}
	ROUGHNESS = 0.62;
	SPECULAR = 0.3;
	BACKLIGHT = ALBEDO * 0.7;
}
