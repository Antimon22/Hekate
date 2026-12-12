shader_type sky;
// Night sky: gradient, big moon (follows the first DirectionalLight3D),
// halo, twinkling stars, faint milky way. Stars are skipped in the
// radiance cubemap pass so ambient light stays clean.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/night_sky.gdshaderinc"

global uniform vec4 fx_meteor; // xyz position, w brightness (world/fx/meteor.gd)
uniform vec3 meteor_color : source_color = vec3(1.0, 0.16, 0.06);

void sky() {
	vec3 dir = EYEDIR;
	vec3 moon_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(0.0, 0.35, -1.0));
	float up = dir.y;
	float px = AT_CUBEMAP_PASS ? 0.0 : length(fwidth(dir));
	vec3 col = night_sky_color(dir, moon_dir, px, AT_CUBEMAP_PASS, 0.0, 1.0);

	// Meteor: a red glow around it, and a red wash over the whole sky while it
	// burns (the sky also feeds the ambient light, so the land turns red too).
	// It outshines everything: moon, halo and stars fade while it burns.
	if (fx_meteor.w > 0.0) {
		col *= 1.0 - 0.92 * clamp(fx_meteor.w, 0.0, 1.0);
		vec3 md = normalize(fx_meteor.xyz - POSITION);
		float ma = acos(clamp(dot(dir, md), -1.0, 1.0));
		vec3 mc = meteor_color * fx_meteor.w;
		col += mc * (0.8 * exp(-ma * 30.0) + 0.12 * exp(-ma * 4.0) + 0.012);
	}

	col = mix(col, ground_color, smoothstep(0.0, -0.06, up));
	COLOR = col;
}
