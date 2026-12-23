shader_type spatial;
render_mode cull_back;
// Weathered field boulders: grey granite with dark cracks, pale and orange crust
// lichens, and cushions of moss on the tops, the damp shaded side, in hollows
// and around the foot. All patterns are 3D noise in world space (no UVs, no
// seams). Moss is raised a few centimetres off the stone and has a velvet rim.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"
#include "res://worlds/shadow/terrain/mist.gdshaderinc"

group_uniforms stone;
uniform vec3 rock_color : source_color = vec3(0.27, 0.265, 0.25);
uniform vec3 rock_dark : source_color = vec3(0.1, 0.098, 0.092);
uniform vec3 soil_color : source_color = vec3(0.075, 0.06, 0.045);
uniform vec3 lichen_color : source_color = vec3(0.38, 0.4, 0.34);
uniform vec3 orange_lichen : source_color = vec3(0.42, 0.24, 0.07);

group_uniforms moss;
uniform vec3 moss_dark : source_color = vec3(0.03, 0.06, 0.018);
uniform vec3 moss_light : source_color = vec3(0.15, 0.25, 0.055);
uniform vec3 moss_tip : source_color = vec3(0.25, 0.32, 0.08);
uniform vec3 moss_dry : source_color = vec3(0.17, 0.15, 0.07);
uniform float moss_amount = 0.6;
uniform float moss_thickness = 0.04; // metres the cushions stand off the stone
uniform vec3 damp_dir = vec3(0.0, 0.0, -1.0); // the shaded side, where moss grows best (set from the moon)

varying vec3 w_pos;
varying vec3 w_nrm;
varying float v_cav;
varying float v_moss;
varying float v_seed;
// Rocks out on the hills (HorizonRocks, MultiMesh) bring the ground height
// under them in INSTANCE_CUSTOM.r: the field's height map ends at its edge.
uniform bool custom_ground = false;
varying float v_ground;


// Where moss can grow, before the fine breakup (0..1).
float moss_field(vec3 p, vec3 n, float cav, float seed, float ground) {
	float top = smoothstep(-0.15, 0.7, n.y); // tops catch the damp and the litter
	float shade = smoothstep(-0.3, 0.9, dot(n, damp_dir)) * 0.45;
	float foot = (1.0 - smoothstep(0.0, 0.5, p.y - ground)) * 0.5;
	float hollow = clamp((cav - 0.5) * 2.0, 0.0, 1.0) * 0.4;
	float patches = fx_fbm3(p * 0.7 + seed * 17.0, 3); // some stones carry a lot, others little
	float m = (top * 1.05 + shade + foot + hollow) * moss_amount * 1.5;
	m += (patches - 0.5) * 2.6 - 0.12;
	return clamp(m, 0.0, 1.0);
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_cav = COLOR.r;
	v_seed = fx_hash13(MODEL_MATRIX[3].xyz);
	v_ground = custom_ground ? INSTANCE_CUSTOM.r : 0.0;
	v_moss = moss_field(w_pos, w_nrm, v_cav, v_seed, custom_ground ? v_ground : fx_terrain_height(w_pos.xz));
	// Raise the cushions: lumpy, thickest in the middle of a patch.
	float scale = length(MODEL_MATRIX[0].xyz);
	float lumps = 0.55 + 0.45 * fx_vnoise3(w_pos * 7.0);
	float thick = moss_thickness * smoothstep(0.25, 0.8, v_moss) * lumps;
	VERTEX += NORMAL * thick / scale;
	w_pos += w_nrm * thick;
}

// Stone surface relief (for the bump).
float stone_height(vec3 p) {
	return fx_fbm3(p * 5.0, 2) * 0.6 + fx_vnoise3(p * 24.0) * 0.3 + fx_vnoise3(p * 70.0) * 0.1;
}

// Moss relief: cushions, then the fuzz of individual shoots.
float moss_height(vec3 p) {
	return fx_fbm3(p * 11.0, 2) * 0.55 + fx_vnoise3(p * 45.0) * 0.3 + fx_vnoise3(p * 130.0) * 0.15;
}

void fragment() {
	vec3 p = w_pos;
	vec3 n = normalize(w_nrm);
	float dist = distance(p, CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(12.0, 45.0, dist); // fine detail only up close (it shimmers far away)
	float s = v_seed;

	// --- Stone ---
	float mott = fx_fbm3(p * 1.4 + s * 31.0, 4);
	float grain = fx_vnoise3(p * 26.0);
	float speck = smoothstep(0.78, 0.86, fx_vnoise3(p * 60.0 + 3.0)) * near; // feldspar / quartz grains
	vec3 stone = mix(rock_dark, rock_color, smoothstep(0.2, 0.8, mott));
	stone *= 0.82 + 0.3 * mix(0.5, grain, near);
	stone = mix(stone, rock_color * 1.35, speck * 0.5);
	// Hollows darker (shadowed, damp), tops a little bleached.
	float cav = v_cav;
	stone *= mix(1.0, 0.45, clamp((cav - 0.5) * 2.2, 0.0, 1.0));
	stone *= 1.0 + 0.12 * smoothstep(0.3, 1.0, n.y);
	// Dirt and damp at the foot, where soil splashes up.
	float above = p.y - (custom_ground ? v_ground : fx_terrain_height(p.xz));
	stone = mix(soil_color, stone, smoothstep(0.02, 0.35, above + (grain - 0.5) * 0.1));

	// --- Lichen (only on bare stone, mostly the drier lit side) ---
	float lich_n = fx_fbm3(p * 7.5 + s * 11.0, 3);
	float lich = smoothstep(0.64, 0.665, lich_n) * smoothstep(-0.4, 0.4, n.y + 0.3);
	lich *= 0.7 + 0.3 * fx_vnoise3(p * 40.0);
	float orange = smoothstep(0.7, 0.72, fx_fbm3(p * 9.0 + s * 23.0 + 50.0, 2)) * smoothstep(0.0, 0.7, n.y);
	vec3 c = mix(stone, lichen_color * (0.8 + 0.3 * grain), lich * 0.6);
	c = mix(c, orange_lichen, orange * 0.8);

	// --- Moss ---
	float edge_n = fx_fbm3(p * 5.0 + s * 3.0, 3);
	float m = smoothstep(0.32, 0.52, v_moss + (edge_n - 0.5) * 0.7);
	float mh = moss_height(p);
	float cushion = fx_fbm3(p * 11.0, 2);
	float fuzz = mix(0.5, fx_vnoise3(p * 130.0), near);
	vec3 moss = mix(moss_dark, moss_light, smoothstep(0.25, 0.75, cushion));
	moss = mix(moss, moss_tip, smoothstep(0.5, 0.85, fx_fbm3(p * 22.0, 2)) * 0.4);
	moss *= 0.85 + 0.3 * fuzz;
	// Dark gaps between the cushions.
	moss *= mix(0.55, 1.0, smoothstep(0.25, 0.5, cushion));
	// Drier, browner moss in patches and on the thin edges of each mat.
	float dry = smoothstep(0.55, 0.8, fx_vnoise3(p * 1.6 + s * 9.0)) * 0.6 + (1.0 - smoothstep(0.0, 0.5, m)) * 0.5;
	moss = mix(moss, moss_dry * (0.7 + 0.5 * fuzz), clamp(dry, 0.0, 1.0) * 0.7);
	// Hollows inside the moss stay dark.
	moss *= mix(1.0, 0.6, clamp((cav - 0.5) * 2.0, 0.0, 1.0));
	c = mix(c, moss, m);

	// Out on the mountains the rocks stand in the same mist as their ground.
	float mist = custom_ground ? mist_amount(p, dist, 1900.0) : 0.0;
	ALBEDO = c * (1.0 - mist);
	EMISSION = mist_color(normalize(p - CAMERA_POSITION_WORLD)) * mist;
	ROUGHNESS = mix(mix(0.82, 0.68, speck * 0.4), 1.0, m);
	SPECULAR = mix(0.4, 0.2, m);
	// Velvet: moss shoots catch light at grazing angles, a little light passes the thin tips.
	RIM = 0.55 * m * (1.0 - mist);
	RIM_TINT = 0.7;
	BACKLIGHT = moss_tip * 0.25 * m * (1.0 - mist);

	// Bump: stone relief, moss cushions and fuzz (only up close: it costs 8 noise lookups).
	vec3 bn = n;
	if (near > 0.0) {
		vec2 e = vec2(0.006, 0.0);
		float h0 = mix(stone_height(p), moss_height(p) * 1.6, m);
		vec3 g = vec3(
		mix(stone_height(p + e.xyy), moss_height(p + e.xyy) * 1.6, m) - h0,
		mix(stone_height(p + e.yxy), moss_height(p + e.yxy) * 1.6, m) - h0,
		mix(stone_height(p + e.yyx), moss_height(p + e.yyx) * 1.6, m) - h0) / e.x;
		g -= n * dot(g, n);
		bn = normalize(n - g * 0.012 * near);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(bn, 0.0)).xyz);
}
