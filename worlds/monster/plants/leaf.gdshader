shader_type spatial;
// Leaf cards of the plants: a photographed sprig cut out by its alpha, tinted
// by the old leaf colour, lit through from behind and stirring in the wind.
// UV.x < 0: a solid blade without a picture (grass).
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D leaf : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

#include "../giant/motion.gdshaderinc"
#include "../giant/hand.gdshaderinc"

varying vec3 tone;
varying vec3 here;

void vertex() {
	tone = COLOR.rgb;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	here = w;
	float loose = UV.x < 0.0 ? 0.0 : clamp(length(UV - 0.5) * 1.6, 0.0, 1.0);
	VERTEX.x += sin(TIME * 1.7 + w.x * 0.9 + w.y * 1.3) * 0.045 * loose;
	VERTEX.z += sin(TIME * 1.3 + w.z * 1.1 + w.y * 0.7) * 0.045 * loose;
	vec4 turn;
	giant_move(MODEL_MATRIX, VERTEX, NORMAL, TANGENT, BINORMAL, turn);
}

void fragment() {
	vec3 hue = normalize(tone + 0.015) * 1.75;
	float lot = fract(sin(dot(floor(here * 0.7), vec3(12.99, 78.23, 37.72))) * 43758.55); // clump by clump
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
		float g = dot(t.rgb, vec3(0.3, 0.59, 0.11));
		// Deep, waxy green; the sprigs' own pale photograph only gives the drawing.
		vec3 leafy = mix(vec3(0.022, 0.04, 0.009), vec3(0.16, 0.21, 0.055), smoothstep(0.02, 0.6, g));
		leafy = mix(leafy, leafy * vec3(1.35, 1.05, 0.6), smoothstep(0.7, 1.0, lot)); // some yellowed
		ALBEDO = mix(leafy, t.rgb * hue * 0.3, 0.25) * (0.7 + 0.5 * lot);
	}
	ROUGHNESS = 0.6;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * vec3(0.5, 0.6, 0.2);
}
