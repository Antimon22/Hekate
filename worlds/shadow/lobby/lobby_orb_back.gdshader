shader_type spatial;
render_mode cull_front, blend_mix, depth_draw_never;
// The orb's far side, seen through the fire (see lobby_orb.gdshaderinc).

#include "res://worlds/shadow/lobby/lobby_orb.gdshaderinc"

void fragment() {
	vec3 n = normalize(opos);
	orb_glass(n, true, TIME, ALBEDO, EMISSION, ALPHA, ROUGHNESS, METALLIC);
}
