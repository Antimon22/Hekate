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
#include "res://worlds/shadow/terrain/mist.gdshaderinc"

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

// Scanned ground (Poly Haven, CC0), laid on from the sides and from above
// (triplanar), so nothing is smeared down a steep face. Only their light and
// dark and their relief count; the hue comes from the colours above.
uniform sampler2D cliff_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 stone_color : source_color = vec3(0.235, 0.24, 0.25); // the rock close up
uniform float scan_far = 1500.0; // m: the scans fade into the plain far colours

varying vec3 wpos;
varying vec3 wnormal;

// Value noise with a whole-number hash. The shared fx_vnoise3 loses its
// precision kilometres from the middle: its value jumps from cell to cell, and
// the relief made hard black bars of that along the cells' edges.
float far_hash(ivec3 i) {
	uvec3 v = uvec3(i) * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	return float(v.x >> 8u) / 16777215.0;
}

float far_vnoise3(vec3 p) {
	ivec3 i = ivec3(floor(p));
	vec3 f = p - floor(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(far_hash(i), far_hash(i + ivec3(1, 0, 0)), u.x),
			mix(far_hash(i + ivec3(0, 1, 0)), far_hash(i + ivec3(1, 1, 0)), u.x), u.y),
		mix(mix(far_hash(i + ivec3(0, 0, 1)), far_hash(i + ivec3(1, 0, 1)), u.x),
			mix(far_hash(i + ivec3(0, 1, 1)), far_hash(i + ivec3(1, 1, 1)), u.x), u.y), u.z);
}

float far_fbm3(vec3 p, int octaves) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < octaves; i++) {
		sum += amp * far_vnoise3(p);
		p = p * 2.03 + vec3(17.1, 9.7, 3.3);
		amp *= 0.5;
	}
	return sum;
}

// A scan without its repeats: every spot reads it at one of many random
// offsets, chosen by a slow noise and blended from one to the next, so no
// stain comes back in a grid.
struct Pick { vec3 a; vec3 b; float k; };

vec3 pick_offset(float i) {
	ivec3 v = ivec3(int(i), 17, 5);
	return vec3(far_hash(v), far_hash(v.yzx), far_hash(v.zxy));
}

Pick pick(vec3 q) {
	float l = (far_vnoise3(q * 0.55) + far_vnoise3(q * 1.3 + 9.0) * 0.4) * 9.0;
	float i = floor(l);
	Pick o;
	o.a = pick_offset(i);
	o.b = pick_offset(i + 1.0);
	o.k = smoothstep(0.25, 0.75, l - i);
	return o;
}

vec4 loose(sampler2D t, vec2 uv, vec2 dx, vec2 dy, vec2 a, vec2 b, float k) {
	if (k <= 0.0) { return textureGrad(t, uv + a, dx, dy); }
	if (k >= 1.0) { return textureGrad(t, uv + b, dx, dy); }
	return mix(textureGrad(t, uv + a, dx, dy), textureGrad(t, uv + b, dx, dy), k);
}

// A scan from three sides; q = position / tile size, qx, qy its derivatives, w the sides' weights.
vec3 tri(sampler2D t, vec3 q, vec3 qx, vec3 qy, vec3 w, Pick o) {
	vec3 c = vec3(0.0);
	if (w.x > 0.03) { c += loose(t, q.zy, qx.zy, qy.zy, o.a.zy, o.b.zy, o.k).rgb * w.x; }
	if (w.y > 0.03) { c += loose(t, q.xz, qx.xz, qy.xz, o.a.xz, o.b.xz, o.k).rgb * w.y; }
	if (w.z > 0.03) { c += loose(t, q.xy, qx.xy, qy.xy, o.a.xy, o.b.xy, o.k).rgb * w.z; }
	return c;
}

// Its relief, as a tilt to add to the normal (world space).
vec3 tri_nor(sampler2D t, vec3 q, vec3 qx, vec3 qy, vec3 w, Pick o) {
	vec3 g = vec3(0.0);
	if (w.x > 0.03) { vec2 a = loose(t, q.zy, qx.zy, qy.zy, o.a.zy, o.b.zy, o.k).xy * 2.0 - 1.0; g += vec3(0.0, -a.y, a.x) * w.x; }
	if (w.y > 0.03) { vec2 a = loose(t, q.xz, qx.xz, qy.xz, o.a.xz, o.b.xz, o.k).xy * 2.0 - 1.0; g += vec3(a.x, 0.0, -a.y) * w.y; }
	if (w.z > 0.03) { vec2 a = loose(t, q.xy, qx.xy, qy.xy, o.a.xy, o.b.xy, o.k).xy * 2.0 - 1.0; g += vec3(a.x, -a.y, 0.0) * w.z; }
	return g;
}

float lum(vec3 c) {
	return dot(c, vec3(0.3, 0.6, 0.1));
}

// Stretched noise: fine fibres of dead grass lying in one local direction (as in the field).
float thatch(vec2 p) {
	float a = fx_vnoise2(p * 0.4) * 6.283;
	vec2 d = vec2(cos(a), sin(a));
	vec2 q = vec2(dot(p, d), dot(p, vec2(-d.y, d.x)));
	return fx_vnoise2(q * vec2(2.0, 40.0)) * 0.6 + fx_vnoise2(q * vec2(4.0, 90.0) + 7.0) * 0.4;
}

// Relief of the rock (m): big blocks, broken edges on them (the finer relief
// comes from the scans). In 3D, so steep faces are not smeared.
// lod: 0 = all, 1 = coarse only.
float rock_relief(vec3 q, float lod) {
	float h = far_fbm3(q * vec3(0.05, 0.11, 0.05), 3) * 5.0;
	if (lod < 1.0) {
		h += (far_fbm3(q * 0.45, 3) - 0.5) * 0.7 * (1.0 - lod);
	}
	return h;
}

float turf_relief(vec3 q, float lod) {
	float h = far_fbm3(q * vec3(0.12, 0.3, 0.12), 2) * 0.8; // hummocks
	if (lod < 1.0) {
		h += far_vnoise3(q * 1.6) * 0.12 * (1.0 - lod); // tussocks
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
		// The scans: weights of the three sides, and how much of them still shows.
		vec3 w = pow(abs(n), vec3(5.0));
		w /= w.x + w.y + w.z;
		vec3 px = dFdx(wpos);
		vec3 py = dFdy(wpos);
		float scan = 1.0 - smoothstep(scan_far * 0.4, scan_far, dist);
		float fine_k = 1.0 - smoothstep(40.0, 160.0, dist); // the small tiles only close up
		vec3 tilt_rock = vec3(0.0);
		vec3 tilt_turf = vec3(0.0);
		if (scan > 0.0) { // matted grass, moss and small stones: two sizes against repetition
			Pick o_wide = pick(wpos / 23.0);
			Pick o_mid_t = pick(wpos.zyx / 5.3);
			float ta = lum(tri(turf_diff, wpos / 23.0, px / 23.0, py / 23.0, w, o_wide)) / 0.105;
			float tb = lum(tri(turf_diff, wpos.zyx / 5.3, px.zyx / 5.3, py.zyx / 5.3, w.zyx, o_mid_t)) / 0.105;
			turf_c *= mix(1.0, clamp(mix(ta, ta * tb, fine_k * 0.6), 0.45, 2.0), 0.7 * scan);
			tilt_turf = tri_nor(turf_nor, wpos / 23.0, px / 23.0, py / 23.0, w, o_wide) * 0.6;
			if (fine_k > 0.0) {
				Pick o_mid = pick(wpos / 5.3 + 31.0);
				tilt_turf += tri_nor(turf_nor, wpos / 5.3, px / 5.3, py / 5.3, w, o_mid) * 0.8 * fine_k;
			}
		}
		// Grit right at your feet, on everything: the scans again, small.
		float grit_k = 1.0 - smoothstep(10.0, 45.0, dist);
		float grit = 1.0;
		vec3 tilt_grit = vec3(0.0);
		if (grit_k > 0.0) {
			Pick o_grit = pick(wpos / 1.9);
			grit = mix(1.0, clamp(pow(lum(tri(scree_diff, wpos / 1.9, px / 1.9, py / 1.9, w, o_grit)) / 0.13, 1.3), 0.35, 2.0), grit_k * 0.8);
			tilt_grit = tri_nor(scree_nor, wpos / 1.9, px / 1.9, py / 1.9, w, o_grit) * 1.3 * grit_k;
		}
		vec3 col;
		float turf;
		if (mode == 2) {
			// Grass on the gentle slopes below a ragged line, scree where it
			// steepens, rock above and on the crags; snow on top.
			float tl = turf_line + (fx_fbm2(p * 0.004 + 9.0, 3) - 0.5) * 300.0;
			float low = 1.0 - smoothstep(tl - 60.0, tl + 60.0, wpos.y);
			turf = smoothstep(0.64, 0.88, n.y + (fx_fbm2(p * 0.035, 5) - 0.5) * 0.34) * low;
			float scree = smoothstep(0.7, 0.92, n.y + (fx_fbm2(p * 0.05 + 3.0, 4) - 0.5) * 0.4) * (1.0 - turf) * mix(0.6, 1.0, low);
			vec3 rock = rock_color * mix(0.7, 1.2, fx_fbm2(p * 0.01, 3));
			if (near > 0.0 && turf < 0.99) {
				// Three sizes of rock: broad bands, faces and cracks, the grain underfoot.
				vec3 qa = vec3(1.0 / 71.0, 1.0 / 97.0, 1.0 / 71.0);
				vec3 qb = vec3(1.0 / 15.0, 1.0 / 21.0, 1.0 / 15.0);
				Pick o_a = pick(wpos * qa);
				Pick o_b = pick(wpos * qb);
				float ra = lum(tri(cliff_diff, wpos * qa, px * qa, py * qa, w, o_a)) / 0.09;
				float rb = lum(tri(cliff_diff, wpos * qb, px * qb, py * qb, w, o_b)) / 0.09;
				vec3 rd = stone_color * clamp(pow(mix(0.3, 1.0, ra) * mix(0.2, 1.0, rb), 1.35), 0.08, 2.6);
				tilt_rock = tri_nor(cliff_nor, wpos * qa, px * qa, py * qa, w, o_a) * 1.4
						+ tri_nor(cliff_nor, wpos * qb, px * qb, py * qb, w, o_b) * 1.9;
				if (fine_k > 0.0) {
					Pick o_st = pick(wpos / 4.3);
					vec3 st = tri(stone_diff, wpos / 4.3, px / 4.3, py / 4.3, w, o_st);
					vec3 st_c = mix(vec3(lum(st)), st, 0.35) / 0.32; // a hint of its own warm and pale stains
					rd *= mix(vec3(1.0), clamp(st_c, 0.2, 1.9), fine_k * 0.85);
					tilt_rock += tri_nor(stone_nor, wpos / 4.3, px / 4.3, py / 4.3, w, o_st) * 2.0 * fine_k;
				}
				float lichen = smoothstep(0.6, 0.7, far_fbm3(wpos * 0.9 + 4.0, 3));
				rd = mix(rd, lichen_color, lichen * near_c * 0.3);
				// moss on the ledges, less the higher
				float ledge = smoothstep(0.6, 0.85, n.y + tilt_rock.y * 0.5) * low;
				rd = mix(rd, moss_color * 1.3 * clamp(rb, 0.4, 1.6), ledge * smoothstep(0.45, 0.6, far_fbm3(wpos * 0.23, 3)) * 0.7);
				// scree: broken stones and soil, where it lies less steep
				if (scree > 0.01) {
					Pick o_sc = pick(wpos / 3.1);
					Pick o_sb = pick(wpos.zyx / 17.0);
					vec3 sc = tri(scree_diff, wpos / 3.1, px / 3.1, py / 3.1, w, o_sc);
					sc = mix(vec3(lum(sc)), sc, 0.3) / 0.14;
					float sb = lum(tri(scree_diff, wpos.zyx / 17.0, px.zyx / 17.0, py.zyx / 17.0, w.zyx, o_sb)) / 0.14;
					sc = mix(vec3(1.0), clamp(sc, 0.2, 2.5), fine_k) * clamp(sb, 0.4, 1.8) * stone_color * 0.8;
					float sk = smoothstep(0.35, 0.65, scree * 0.75 + (1.0 - clamp(rb, 0.0, 1.6)) * 0.35); // into the hollows of the rock first
					rd = mix(rd, sc, sk);
					tilt_rock = mix(tilt_rock, tri_nor(scree_nor, wpos / 3.1, px / 3.1, py / 3.1, w, o_sc) * 1.3 * fine_k, sk * 0.8);
				}
				rock = mix(rock, rd, near);
				// Turf holds in the hollows of the rock, its edges stand out bare.
				turf = mix(turf, smoothstep(0.3, 0.7, turf + (1.0 - clamp(rb, 0.3, 1.7)) * 0.45), near * step(0.01, turf));
			}
			col = mix(rock, turf_c, turf) * grit;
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
			col *= grit;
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
			n = nr;
		}
		vec3 tilt = mix(tilt_rock * near, tilt_turf * scan, turf) + tilt_grit;
		tilt -= dot(tilt, n) * n;
		n = normalize(n + tilt);
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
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
	// The mist drifting round the mountains, in front of the haze.
	float mist = mist_amount(wpos, dist, 1900.0);
	FOG = vec4((haze * f * (1.0 - mist) + mist_color(view_dir) * mist) / max(1.0 - (1.0 - f) * (1.0 - mist), 0.001), 1.0 - (1.0 - f) * (1.0 - mist));
}
