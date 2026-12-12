shader_type spatial;
// The willow by the start (willow.gd): its hanging leaf strands swing in the
// same wind as the grass (FX wind globals), the branches sway a little.
// Works in world space; the tree's base is NODE_POSITION_WORLD.
render_mode cull_disabled, world_vertex_coords;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform bool use_rough_tex = false;
uniform float roughness = 0.95;
uniform vec3 tint : source_color = vec3(1.0);
uniform bool leaves = true; // false: the bark (trunk and branches)
uniform float alpha_cut = 0.25;
uniform float translucency = 0.6; // moonlight shining through the leaves

group_uniforms shape; // set by willow.gd from the mesh bounds
uniform float tree_height = 7.5; // m
uniform float crown_radius = 4.5; // m

group_uniforms motion;
uniform float lean = 1.5; // m the strand tips are pushed downwind at strength 1
uniform float flutter = 0.5; // m the strands swing back and forth
uniform float flutter_speed = 1.6;
uniform float branch_sway = 0.3; // m the crown sways at the top at strength 1
uniform float shock_push = 2.2; // m per radian of fx_shockwave at the strand tips
uniform float shock_bend = 0.6; // m per radian at the top of the crown

void vertex() {
	vec3 base = NODE_POSITION_WORLD;
	vec2 rel = VERTEX.xz - base.xz;
	float h = VERTEX.y - base.y;
	float hn = clamp(h / tree_height, 0.0, 1.0);
	float rn = clamp(length(rel) / crown_radius, 0.0, 1.2);
	vec2 dir = normalize(fx_wind_dir + vec2(1e-4, 0.0));
	// Strength 0..~2; above 1 the strands give more than linearly (they fly out).
	float s = fx_wind_strength * (0.8 + 0.35 * fx_wind_strength);
	float gust = fx_wind_gust(VERTEX.xz);
	float wave = fx_wind_wave(base.xz);
	vec2 side = vec2(-dir.y, dir.x);
	// Meteor impact: the pressure wave (xy direction, z amount, < 0 = springing back).
	vec3 sw = fx_shockwave(VERTEX.xz);
	vec2 shock = sw.xy * clamp(sw.z, -1.5, 2.5);

	// The whole crown leans and breathes with the gusts; trunk and branches
	// bend with it (more toward the top), and the strands hang from them.
	float push = s * (0.3 + 0.8 * gust + 0.8 * wave);
	float slow = sin(TIME * 0.55 + base.x * 0.3) * 0.5 + 0.5;
	float crown_w = pow(hn, 1.6);
	vec2 crown = (dir * push * branch_sway * (0.7 + 0.3 * slow) + shock * shock_bend) * crown_w;

	if (leaves) {
		// Strands hang from the crown: the low, outer ends move most,
		// where they hang from the top hardly at all.
		float w = (0.35 + 0.65 * smoothstep(0.05, 1.0, rn)) * pow(1.0 - hn * 0.8, 1.3);
		// Each strand its own phase (cells ~0.7 m across), and the swing runs
		// down the strand like a whip.
		float n = fx_hash12(floor(VERTEX.xz / 0.7));
		float ph = fx_wind_phase * flutter_speed + n * 6.2832 - h * 0.9;
		float swing = sin(ph) * 0.65 + sin(ph * 2.3 + 1.7) * 0.35;
		float fl = flutter * (0.25 + s) * (0.6 + 0.6 * gust);
		vec2 d = dir * (push * lean * (0.75 + 0.25 * slow) + swing * fl * 0.5) * w
			+ side * sin(ph * 0.7 + 2.1) * fl * 0.5 * w
			+ shock * shock_push * w;
		// A strand swung out also swings up (pendulum) and can't reach further
		// than it is long.
		float len = max(tree_height * 0.92 - h, 0.6);
		float dl = length(d);
		if (dl > len * 0.92) {
			d *= len * 0.92 / dl;
			dl = len * 0.92;
		}
		VERTEX.xz += d + crown;
		VERTEX.y += len - sqrt(len * len - dl * dl);
	} else {
		VERTEX.xz += crown * smoothstep(0.0, 0.5, rn + hn * 0.4);
	}
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	ALBEDO = a.rgb * tint;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = use_rough_tex ? texture(rough_tex, UV).g : roughness;
	METALLIC = 0.0;
	if (leaves) {
		ALPHA = a.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_cut;
		BACKLIGHT = ALBEDO * translucency;
	}
}
