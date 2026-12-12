shader_type spatial;
// Vertex-coloured parts of the bound one (moss, veins, hair ...) that move with him.
render_mode cull_disabled;

#include "motion.gdshaderinc"

uniform vec3 albedo : source_color = vec3(1.0);
uniform float rough = 0.8;

void vertex() {
	VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	ALBEDO = COLOR.rgb * albedo;
	ROUGHNESS = rough;
}
