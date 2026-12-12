shader_type spatial;
// The island trees in the east (island_trees.gd): the whole tree bends with
// the FX wind and the meteor's pressure wave, leaves and twigs flutter on top.
// World space; the tree's base is NODE_POSITION_WORLD.
render_mode cull_disabled, world_vertex_coords;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"

uniform int part = 2; // 0 bark, 1 branches (twigs), 2 leaves
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_cut = 0.5;
uniform float translucency = 0.5; // moonlight through the leaves

group_uniforms shape; // set per tree by island_trees.gd
uniform float tree_height = 8.0; // m
uniform float crown_radius = 4.0; // m

group_uniforms motion;
uniform float bend = 0.35; // m the top of the tree leans at wind strength 1
uniform float flutter = 0.09; // m leaves shiver at strength 1
uniform float flutter_speed = 2.2;
uniform float shock_bend = 1.1; // m per radian of fx_shockwave at the top

void vertex() {
	vec3 base = NODE_POSITION_WORLD;
	vec3 p = VERTEX;
	float h = p.y - base.y;
	float hn = clamp(h / tree_height, 0.0, 1.0);
	float rn = clamp(length(p.xz - base.xz) / crown_radius, 0.0, 1.3);
	vec2 dir = normalize(fx_wind_dir + vec2(1e-4, 0.0));
	float s = fx_wind_strength * (0.8 + 0.35 * fx_wind_strength);
	float gust = fx_wind_gust(base.xz);
	float wave = fx_wind_wave(base.xz);
	vec3 sw = fx_shockwave(p.xz);
	vec2 shock = sw.xy * clamp(sw.z, -1.5, 2.5);

	// Whole tree: leans downwind (more in gusts and wave crests) and rocks
	// slowly about that lean; bends more toward the top (h²).
	float push = s * (0.35 + 0.8 * gust + 0.7 * wave);
	float rock = sin(fx_wind_phase * 0.45 + base.x * 0.13 + base.z * 0.07) * (0.25 + 0.4 * gust) * s;
	float bw = hn * hn;
	vec2 lean = (dir * (push + rock) * bend * tree_height / 8.0 + shock * shock_bend) * bw;
	p.xz += lean;
	p.y -= dot(lean, lean) * 0.5 / max(tree_height, 1.0); // bending shortens the tree a little

	// Leaves and twigs: smooth noise flutter (no seams between neighbouring
	// leaves), strongest out at the edge of the crown.
	if (part > 0) {
		float w = smoothstep(0.1, 0.9, rn) * 0.7 + 0.3 * hn;
		w *= part == 2 ? 1.0 : 0.45;
		float t = fx_wind_phase * flutter_speed;
		vec3 q = VERTEX * 1.3;
		vec3 n = vec3(fx_vnoise3(q + vec3(t, 0.0, 0.0)),
			fx_vnoise3(q + vec3(0.0, t * 1.1, 17.0)),
			fx_vnoise3(q + vec3(31.0, 0.0, t * 0.9))) - 0.5;
		float amp = flutter * (0.3 + s) * (0.6 + 0.8 * gust) + abs(sw.z) * 0.12;
		p += n * 2.0 * amp * w + vec3(dir.x, 0.0, dir.y) * amp * 0.6 * w;
	}
	VERTEX = p;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	ALBEDO = a.rgb * tint;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = texture(rough_tex, UV).r;
	METALLIC = 0.0;
	if (part == 2) {
		ALPHA = a.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_cut;
		BACKLIGHT = ALBEDO * translucency;
	}
}
