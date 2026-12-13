shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_opaque;
// The orb's near side, in front of the fire (see lobby_orb.gdshaderinc).

#include "res://worlds/shadow/lobby/lobby_orb.gdshaderinc"

void fragment() {
	vec3 n = normalize(opos);
	orb_glass(n, false, TIME, ALBEDO, EMISSION, ALPHA, ROUGHNESS, METALLIC);
	SPECULAR = 0.7;
}
