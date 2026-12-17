shader_type spatial;
// Vertex-coloured parts of the bound one (moss, veins, hair ...) that move with him.
render_mode cull_disabled;

#include "motion.gdshaderinc"
#include "hand.gdshaderinc"

uniform vec3 albedo : source_color = vec3(1.0);
uniform float rough = 0.8;

void vertex() {
	vec4 turn;
	giant_move(MODEL_MATRIX, VERTEX, NORMAL, TANGENT, BINORMAL, turn);
}

void fragment() {
	ALBEDO = COLOR.rgb * albedo;
	ROUGHNESS = rough;
}
