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

// Close up (you can walk out onto the hills and the mountain) the surface
// gets the meadow's ground: short turf of grass and thatch, moss, bare soil;
// on the mountain rock in layers, with cracks and lichen, and scree below;
// a relief that catches the moon. Fades out with distance (detail_far, m).
uniform vec3 grass_color : source_color = vec3(0.13, 0.2, 0.09); // the field's (terrain.gdshader)
uniform vec3 dry_color : source_color = vec3(0.20, 0.19, 0.11);
uniform vec3 thatch_color : source_color = vec3(0.1, 0.14, 0.06);
uniform vec3 moss_color : source_color = vec3(0.07, 0.14, 0.05);
uniform vec3 soil_color : source_color = vec3(0.085, 0.065, 0.05);
uniform vec3 lichen_color : source_color = vec3(0.3, 0.32, 0.26);
uniform float turf_line = 620.0; // m: the mountain is grassy below, bare rock above
uniform float detail_far = 900.0;
uniform float turf_lift = 1.6; // short turf seen from above shows its lit blade tips (like the field's grass)
uniform float turf_translucency = 0.6; // and lets the moon shine through from behind

varying vec3 wpos;
varying vec3 wnormal;

// Stretched noise: fine fibres of dead grass lying in one local direction (as in the field).
float thatch(vec2 p) {
	float a = fx_vnoise2(p * 0.4) * 6.283;
	vec2 d = vec2(cos(a), sin(a));
	vec2 q = vec2(dot(p, d), dot(p, vec2(-d.y, d.x)));
	return fx_vnoise2(q * vec2(2.0, 40.0)) * 0.6 + fx_vnoise2(q * vec2(4.0, 90.0) + 7.0) * 0.4;
}

// Relief of the rock (m): blocks and ledges in layers, broken stones on them.
// Worked out in 3D, so steep faces are not smeared. lod: 0 = all, 1 = coarse only.
float rock_relief(vec3 q, float lod) {
	float blocks = fx_fbm3(q * vec3(0.05, 0.11, 0.05), 3);
	float layer = fract(q.y * 0.22 + blocks * 2.5); // bedding planes, warped
	float ledge = smoothstep(0.0, 0.15, layer) * (1.0 - smoothstep(0.75, 1.0, layer)) * 0.5; // rounded bands, no hard steps
	float h = blocks * 5.0 + ledge;
	if (lod < 1.0) {
		h += (fx_fbm3(q * 0.45, 3) - 0.5) * 0.7 * (1.0 - lod);
	}
	return h;
}

float turf_relief(vec3 q, float lod) {
	float h = fx_fbm3(q * vec3(0.12, 0.3, 0.12), 2) * 0.8; // hummocks
	if (lod < 1.0) {
		h += fx_vnoise3(q * 1.6) * 0.12 * (1.0 - lod); // tussocks
	}
	return h;
}

// Bend the normal n by the slope of a relief, by finite differences (step e).
vec3 relief_normal(vec3 n, vec3 q, float e, float lod, bool rock, float k) {
	float h0 = rock ? rock_relief(q, lod) : turf_relief(q, lod);
	vec3 g = vec3(
		(rock ? rock_relief(q + vec3(e, 0, 0), lod) : turf_relief(q + vec3(e, 0, 0), lod)) - h0,
		(rock ? rock_relief(q + vec3(0, e, 0), lod) : turf_relief(q + vec3(0, e, 0), lod)) - h0,
		(rock ? rock_relief(q + vec3(0, 0, e), lod) : turf_relief(q + vec3(0, 0, e), lod)) - h0) / e;
	g -= dot(g, n) * n; // along the surface only
	return normalize(n - g * k);
}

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
	} else {
		vec2 p = wpos.xz;
		vec3 n = normalize(wnormal);
		float near = 1.0 - smoothstep(detail_far * 0.35, detail_far, dist); // relief
		float near_c = 1.0 - smoothstep(60.0, 320.0, dist); // the meadow's ground colours
		float close = 1.0 - smoothstep(15.0, 45.0, dist); // fibres, cracks, specks
		float lod = smoothstep(25.0, 110.0, dist);
		float e = clamp(dist * 0.006, 0.06, 2.5);
		// Turf: from afar the grey-blue of far grass, close up the field's own ground.
		float fields = fx_fbm2(p * 0.012, 3) * 0.6 + fx_fbm2(p * 0.05, 3) * 0.4;
		vec3 turf_c = meadow_color * mix(0.75, 1.2, fields);
		if (near_c > 0.0) {
			float large = fx_fbm2(p * 0.035, 4);
			float fine = fx_vnoise2(p * 1.3);
			vec3 g = mix(grass_color, dry_color, smoothstep(0.42, 0.72, large));
			float th = thatch(p);
			float moss = smoothstep(0.5, 0.7, fx_fbm2(p * 0.4 + 31.0, 3)) * (1.0 - smoothstep(0.5, 0.7, large));
			float bare = smoothstep(0.62, 0.72, fx_vnoise2(p * 2.7 + 5.0));
			vec3 ground = mix(thatch_color * (0.55 + 0.75 * th), moss_color * (0.8 + 0.4 * fine), moss);
			ground = mix(ground, soil_color, bare * 0.35);
			g = mix(g, ground, 0.45 + 0.4 * close);
			g *= (0.8 + 0.4 * fine) * mix(0.85, 1.15, fx_fbm2(p * 0.15, 2));
			turf_c = mix(turf_c, g * turf_lift, near_c);
		}
		vec3 col;
		float turf;
		if (mode == 2) {
			// Grass on the gentle slopes below a ragged line, scree where it
			// steepens, rock above and on the crags; snow on top.
			float tl = turf_line + (fx_fbm2(p * 0.004 + 9.0, 3) - 0.5) * 300.0;
			float low = 1.0 - smoothstep(tl - 60.0, tl + 60.0, wpos.y);
			turf = smoothstep(0.66, 0.82, n.y + (fx_fbm2(p * 0.06, 2) - 0.5) * 0.12) * low;
			float scree = smoothstep(0.45, 0.62, n.y) * (1.0 - turf) * mix(0.4, 1.0, low);
			vec3 rock = rock_color * mix(0.7, 1.2, fx_fbm2(p * 0.01, 3));
			if (near > 0.0 && turf < 0.99) {
				float blocks = fx_fbm3(wpos * vec3(0.05, 0.11, 0.05), 3);
				float layer = fract(wpos.y * 0.22 + blocks * 2.5);
				vec3 rd = rock_color * (0.75 + 0.7 * fx_fbm3(wpos * 0.21, 3));
				rd *= mix(1.0, 0.8, smoothstep(0.7, 1.0, layer)); // shadowed bedding joints
				rd *= mix(0.85, 1.15, blocks);
				float crack = 1.0 - smoothstep(0.0, 0.02, abs(fx_vnoise3(wpos * vec3(0.6, 0.25, 0.6)) - 0.5)); // fine joints
				rd = mix(rd, rock_color * 0.55, crack * close * 0.5);
				float lichen = smoothstep(0.6, 0.7, fx_fbm3(wpos * 0.9 + 4.0, 3));
				rd = mix(rd, lichen_color, lichen * near_c * 0.45);
				rock = mix(rock, rd, near);
				// scree: broken stones and soil
				float stones = fx_vnoise2(p * 2.5);
				vec3 sc = mix(soil_color * 1.2, rock_color * 1.4, smoothstep(0.45, 0.6, stones));
				sc *= 0.8 + 0.4 * fx_vnoise2(p * 9.0);
				rock = mix(rock, mix(rock, sc, 0.75), scree * near_c);
			}
			col = mix(rock, turf_c, turf);
			// Snow holds on gentle slopes above a ragged line, gullies stay dark.
			float line = snow_line + (fx_fbm2(p * 0.003, 4) - 0.5) * 500.0;
			float flat_ = smoothstep(0.45, 0.75, wnormal.y);
			float snow = smoothstep(line - 120.0, line + 120.0, wpos.y) * flat_;
			snow = max(snow, smoothstep(line + 500.0, line + 700.0, wpos.y) * 0.85); // summit: almost all white
			snow *= smoothstep(0.3, 0.55, fx_fbm2(p * 0.02, 3) + 0.25);
			col = mix(col, snow_color, snow);
		} else {
			float woods = smoothstep(0.5, 0.62, fx_fbm2(p * 0.004 + 5.0, 4));
			// under the woods: dark ground, moss
			vec3 wood = mix(wood_color, moss_color * 0.6 * (0.7 + 0.6 * fx_vnoise2(p * 0.9)), near_c * 0.6);
			col = mix(turf_c, wood, woods);
			turf = 1.0;
		}
		ALBEDO = col;
		BACKLIGHT = col * turf_translucency * turf * near_c;
		if (near > 0.0) {
			vec3 nr = n;
			if (turf < 0.99) {
				nr = relief_normal(n, wpos, e, lod, true, 0.9 * near);
			}
			if (turf > 0.01) {
				vec3 nt = relief_normal(n, wpos, e, lod, false, 0.7 * near);
				nt = normalize(mix(nt, vec3(0.0, 1.0, 0.0), 0.45 * near_c)); // blades stand up, whatever the slope
				nr = normalize(mix(nr, nt, turf));
			}
			if (close > 0.0 && turf > 0.01) { // thatch fibres catch a little light (as in the field)
				float th0 = thatch(p);
				vec2 grad = vec2(thatch(p + vec2(0.01, 0.0)) - th0, thatch(p + vec2(0.0, 0.01)) - th0) * close * turf;
				nr = normalize(nr + vec3(grad.x, 0.0, grad.y) * 0.25); // softer than the field's: no blades over it
			}
			NORMAL = normalize((VIEW_MATRIX * vec4(nr, 0.0)).xyz);
		}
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
