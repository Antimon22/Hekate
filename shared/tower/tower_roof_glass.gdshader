shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_opaque;
// The clear panes of the glass roof (between the lead of tower_roof_lead):
// old hand-made glass, a little wavy, almost invisible straight on and
// mirroring the sky at a slant.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shared/tower/tower_roof.gdshaderinc"

void vertex() {
	wpos = VERTEX; // in the tower's own space (its meshes sit at its origin): turned with it
}

void fragment() {
	if (roof_is_lead(roof_lines(wpos.xz))) {
		discard;
	}
	vec2 wave = vec2(fx_vnoise2(wpos.xz * 1.9), fx_vnoise2(wpos.xz * 1.9 + 9.3)) - 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wave.x, 0.0, wave.y, 0.0)).xyz * 0.12);
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 4.0);
	ALBEDO = vec3(0.86, 0.9, 0.9) * 0.1;
	ALPHA = 0.07 + 0.5 * fres;
	ROUGHNESS = 0.03;
	SPECULAR = 0.6;
}
