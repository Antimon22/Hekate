shader_type spatial;
render_mode cull_disabled;
// The lead cames of the glass roof (tower_roof.gdshaderinc): opaque, so they
// cast the moon's shadow onto the floor; the glass between is cut away here
// and drawn by tower_roof_glass.gdshader.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shared/tower/tower_roof.gdshaderinc"

void vertex() {
	wpos = VERTEX; // in the tower's own space (its meshes sit at its origin): turned with it
}

void fragment() {
	vec2 m = roof_lines(wpos.xz);
	if (!roof_is_lead(m)) {
		discard;
	}
	// old lead: dark grey, a pale bloom of oxide here and there
	float bloom = smoothstep(0.55, 0.85, fx_vnoise2(wpos.xz * 2.5));
	ALBEDO = mix(vec3(0.075, 0.075, 0.08), vec3(0.3, 0.31, 0.3), bloom * 0.45);
	METALLIC = 0.5;
	ROUGHNESS = 0.45 + bloom * 0.3;
}
