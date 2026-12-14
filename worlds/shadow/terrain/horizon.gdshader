shader_type spatial;
// Distant country around the field (world/terrain/horizon.gd).
// mode 0: hill surface: dark meadow and darker woods, lit by the moon.
// mode 1: tree lines: vertical cards whose top edge is cut into a row of
//         rounded crowns (mostly broadleaf, a few conifers).
// mode 2: mountains: dark rock, snow on the upper slopes where it can lie.
// All use their own haze instead of the environment fog: over kilometres
// that fog saturates to a pale glow brighter than the sky, while real
// distant hills at night sit a little darker than the sky behind them.
render_mode cull_disabled;

#include "res://shaders/include/fx_common.gdshaderinc"
#include "res://shaders/include/noise.gdshaderinc"

uniform int mode = 0;
uniform vec3 meadow_color : source_color = vec3(0.15, 0.18, 0.2); // grey-blue like the far grass, not green
uniform vec3 wood_color : source_color = vec3(0.07, 0.085, 0.09);
uniform vec3 tree_color : source_color = vec3(0.05, 0.065, 0.07);
uniform vec3 rock_color : source_color = vec3(0.09, 0.095, 0.11);
uniform vec3 snow_color : source_color = vec3(0.62, 0.66, 0.74);
uniform float snow_line = 950.0; // metres
uniform float tree_spacing = 11.0; // metres between crowns
uniform vec3 haze_color : source_color = vec3(0.13, 0.18, 0.3); // sRGB-picked; rather dim after the shader's scale
uniform float haze_energy = 0.4; // the even fog
uniform float vol_energy = 0.95; // the volumetric fog near the field: moonlit, brighter
uniform float haze_density = 0.0028; // per metre (the hills get the field fog's, Horizon.match_fog)
// The field also has volumetric fog, but only out to vol_length: beyond it
// adds the same as there. The hills copy it, so field and hills meet seamlessly.
uniform float vol_density = 0.0;
uniform float vol_length = 300.0;
uniform float haze_max = 0.95;
// The fog lies low: above haze_fade_height.x (m) it thins away, by 1/e every
// haze_fade_height.y metres, so mountains rise out of the fog band over the
// field: their feet in it as thick as the far field, their slopes clearing.
uniform vec2 haze_fade_height = vec2(60.0, 220.0);
uniform float moon_side_haze = 2.2; // volumetric part brighter toward the moon (forward scattering, like the field's)

varying vec3 wpos;
varying vec3 wnormal;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float crowns(float x) {
	float cell = floor(x / tree_spacing);
	float best = 0.0;
	for (int i = -2; i <= 2; i++) {
		float c = cell + float(i);
		float h1 = fx_hash12(vec2(c, 3.7));
		float h2 = fx_hash12(vec2(c, 11.3));
		float h3 = fx_hash12(vec2(c, 29.1));
		float xc = (c + 0.5 * h1) * tree_spacing;
		float w = tree_spacing * mix(0.7, 1.4, h2);
		float top = mix(0.6, 1.0, h3);
		float dx = (x - xc) / w;
		if (abs(dx) < 1.0) {
			float dome = sqrt(1.0 - dx * dx);
			// About 1 in 10 is a conifer: narrower, with a softly pointed top.
			float shape = h1 > 0.9 ? pow(1.0 - abs(dx), 1.2) : dome * (0.75 + 0.25 * dome);
			best = max(best, top * shape);
		}
	}
	return best;
}

void fragment() {
	vec3 to_cam = fx_camera_pos - wpos;
	float dist = length(to_cam);
	if (mode == 1) {
		float x = UV.x;
		float y = UV.y;
		// Leafy, lumpy outline instead of clean geometry.
		float fringe = (fx_vnoise2(vec2(x * 0.6, y * 4.0)) - 0.5) * 0.1;
		if (y > crowns(x) + fringe) {
			discard;
		}
		ALBEDO = tree_color * mix(0.75, 1.15, fx_vnoise2(vec2(x * 0.25, y * 2.5)));
		// Crowns catch a little moonlight on top, like the hills around them.
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz + NORMAL * 0.6);
	} else if (mode == 2) {
		vec2 p = wpos.xz;
		// Snow holds on gentle slopes above a ragged line, gullies stay dark.
		float line = snow_line + (fx_fbm2(p * 0.003, 4) - 0.5) * 500.0;
		float flat_ = smoothstep(0.45, 0.75, wnormal.y);
		float snow = smoothstep(line - 120.0, line + 120.0, wpos.y) * flat_;
		snow = max(snow, smoothstep(line + 500.0, line + 700.0, wpos.y) * 0.85); // summit: almost all white
		snow *= smoothstep(0.3, 0.55, fx_fbm2(p * 0.02, 3) + 0.25);
		vec3 rock = rock_color * mix(0.7, 1.2, fx_fbm2(p * 0.01, 3));
		ALBEDO = mix(rock, snow_color, snow);
	} else {
		vec2 p = wpos.xz;
		float woods = smoothstep(0.5, 0.62, fx_fbm2(p * 0.004 + 5.0, 4));
		float fields = fx_fbm2(p * 0.012, 3) * 0.6 + fx_fbm2(p * 0.05, 3) * 0.4; // fields and hedges
		ALBEDO = mix(meadow_color * mix(0.75, 1.2, fields), wood_color, woods);
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;

	// Two layers, like the field's fog: the dark, even fog (haze_density) and
	// the moonlit volumetric fog in front of it (vol_density, only out to
	// vol_length, so it stops thickening there).
	float thin = exp(-max(wpos.y - haze_fade_height.x, 0.0) / haze_fade_height.y);
	float a_far = 1.0 - exp(-dist * haze_density * thin);
	float a_vol = 1.0 - exp(-min(dist, vol_length) * vol_density * thin);
	float f = min(1.0 - (1.0 - a_far) * (1.0 - a_vol), haze_max);
	vec3 view_dir = -to_cam / max(dist, 0.001);
	float toward_moon = pow(max(dot(view_dir, fx_moon_dir), 0.0), 2.0);
	// A burning meteor (fx_meteor.w) outshines the moon: the haze turns dim and red.
	float mdim = clamp(fx_meteor.w, 0.0, 1.0);
	float lit = 1.0 + moon_side_haze * toward_moon;
	vec3 haze = haze_color * (vol_energy * a_vol * lit + haze_energy * a_far * (1.0 - a_vol))
			/ max(1.0 - (1.0 - a_far) * (1.0 - a_vol), 0.001);
	haze = mix(haze, vec3(0.5, 0.05, 0.02) * haze_energy, mdim * 0.85);
	FOG = vec4(haze, f);
}
