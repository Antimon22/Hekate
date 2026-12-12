shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
// Rush clumps and wildflowers. Same idea as grass.gdshader: the CPU only moves
// tiles; each grid slot decides here whether it holds a plant, which species,
// its size, facing, sway and LOD. Mesh data layout: see plant_mesh.gd.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"

group_uniforms layer; // set by plant_field.gd
uniform int kind = 0; // 0 rushes, 1 daisy, 2 yarrow, 3 harebell, 4 buttercup,
                      // 5 panicle grass, 6 timothy, 7 ground cover
uniform float spacing = 1.45;
uniform vec4 lod_range = vec4(-2.0, -1.0, 30.0, 40.0);
uniform float plant_height = 2.0;
uniform bool force_show = false; // debug: skip placement/LOD (dev_tools close-ups)
// Out in the tall grass (outside the flower meadows), flowers and seed grasses
// grow this many metres longer stems so their heads reach the grass tops.
// Heads keep their size: the lift follows the sway anchor (UV.x).
uniform float tall_lift = 2.1;

group_uniforms placement;
uniform float patch_scale = 0.03;
uniform vec2 patch_threshold = vec2(0.42, 0.56); // fbm range where patches fade in
uniform float density = 0.6; // chance a slot is filled at the heart of a patch
uniform float scatter = 0.04; // chance of a lone plant outside patches
uniform float tall_scatter = 0.06; // flowers 1-4: extra lone plants out in the tall grass (they stand on lifted stems)
uniform float max_slope = 0.35;
uniform float cattail_chance = 0.45;

group_uniforms look;
uniform vec3 stem_color : source_color = vec3(0.13, 0.21, 0.08);
uniform vec3 stem_tip_color : source_color = vec3(0.36, 0.4, 0.22);
uniform vec3 leaf_color : source_color = vec3(0.15, 0.24, 0.09);
uniform vec3 cattail_color : source_color = vec3(0.27, 0.16, 0.08);
uniform vec3 daisy_ray : source_color = vec3(0.86, 0.87, 0.84);
uniform vec3 daisy_disc : source_color = vec3(0.92, 0.72, 0.12);
uniform vec3 yarrow_cream : source_color = vec3(0.8, 0.78, 0.68);
uniform vec3 yarrow_pink : source_color = vec3(0.78, 0.58, 0.66);
uniform float yarrow_pink_share = 0.2;
uniform vec3 harebell_throat : source_color = vec3(0.34, 0.32, 0.5);
uniform vec3 harebell_mouth : source_color = vec3(0.7, 0.69, 0.86);
uniform vec3 buttercup_petal : source_color = vec3(0.9, 0.72, 0.05);
uniform vec3 buttercup_centre : source_color = vec3(0.6, 0.58, 0.12);
uniform vec3 seed_color : source_color = vec3(0.56, 0.55, 0.45); // ripening grass heads
uniform vec3 seed_tint_purple : source_color = vec3(0.55, 0.42, 0.48); // some heads flush purple
uniform vec3 thatch_color : source_color = vec3(0.36, 0.3, 0.2);
uniform vec3 clover_flower : source_color = vec3(0.86, 0.82, 0.8);
uniform float translucency = 0.8;
uniform float species_zone_size = 22.0; // metres; each species keeps to its own part of a meadow

group_uniforms motion;
uniform float wind_bend = 0.6;
uniform float flutter = 0.06;
uniform float player_radius = 0.8;
uniform float player_push = 1.0;
uniform float camera_clear = 1.0;

varying vec4 v_data; // part, element random, along, per-plant random

void vertex() {
	vec3 grid = MODEL_MATRIX[3].xyz;
	vec3 local = VERTEX - grid; // x,z metres; y = 0..1 of plant height
	float salt = float(kind) * 17.31;

	vec2 cell = floor(grid.xz / spacing);
	vec3 r1 = fx_hash33(vec3(cell, 5.7 + salt));
	vec3 r2 = fx_hash33(vec3(cell.yx, 29.3 + salt));
	vec2 pos = force_show ? grid.xz : (cell + 0.5 + (r1.xy - 0.5) * 0.9) * spacing;

	float ground = fx_terrain_height(pos);
	vec3 tn = fx_terrain_normal(pos);

	// Patches: plants gather in drifts. All flower species share one meadow
	// field (the grass grows shorter there, see grass.gdshader), and each
	// species keeps to its own zones inside it, blending at the edges.
	// Seed grasses (5, 6) spread through the whole field in broad, uneven
	// stands, thinner inside flower meadows. Ground cover (7) is everywhere.
	float dens;
	if (kind == 7) {
		dens = density;
	} else if (kind >= 5) {
		float stand = fx_fbm2(pos * 0.018 + salt, 3);
		dens = density * smoothstep(0.3, 0.6, stand) + scatter;
		dens *= mix(1.0, 0.4, smoothstep(0.42, 0.56, fx_fbm2(pos * 0.03 + 17.31, 3)));
	} else {
		float drift = fx_fbm2(pos * patch_scale + (kind == 0 ? 0.0 : 17.31), 3);
		dens = smoothstep(patch_threshold.x, patch_threshold.y, drift) * density;
		if (kind >= 1) {
			float zone = fract(fx_vnoise2(pos / species_zone_size + 91.0) * 2.6);
			float dz = abs(zone - (float(kind) - 0.5) * 0.25);
			dz = min(dz, 1.0 - dz);
			float w = 1.0 - smoothstep(0.07, 0.17, dz);
			dens = dens * w + scatter * (0.25 + 0.75 * w);
			float meadow = fx_fbm2(pos * 0.025 + 11.0, 3); // same field as grass height
			dens *= mix(1.0, 0.35, smoothstep(0.35, 0.65, meadow));
			if (kind <= 4) {
				dens += tall_scatter * (1.0 - smoothstep(0.4, 0.54, drift)) * (0.4 + 0.6 * w);
			}
		} else {
			dens += scatter;
		}
	}
	float keep = step(r2.x, dens);
	keep *= 1.0 - step(max_slope, 1.0 - tn.y);
	keep *= step(abs(pos.x), fx_terrain_size * 0.5 - 2.0) * step(abs(pos.y), fx_terrain_size * 0.5 - 2.0);
	keep *= 1.0 - step(0.3, fx_rock_cover(pos)); // no plants through boulders
	keep *= step(2.4, fx_path_dist(pos)); // none on the footpath or its trampled edges
	// The lake: rushes crowd the shore and stand out into the shallows; the rest keep to dry ground.
	float above = ground - fx_water_level;
	vec2 lake = fx_lake(pos); // only the lake basin and its shore, not every low hollow
	if (kind == 0) {
		float shore = (1.0 - smoothstep(0.3, 2.5, above)) * lake.g;
		keep = max(keep, step(r2.x, 0.55 * shore * step(fract(r1.z * 7.3), 0.8)) * (1.0 - step(max_slope, 1.0 - tn.y)) * (1.0 - step(0.3, fx_rock_cover(pos))));
		keep *= 1.0 - lake.r * (1.0 - step(-0.45, above));
	} else {
		keep *= 1.0 - lake.r * (1.0 - step(0.25, above));
	}

	// LOD hand-over per plant: near shows u >= fade-out, far shows u < fade-in.
	float d = distance(pos, fx_camera_pos.xz);
	float u = r2.y;
	keep *= 1.0 - step(smoothstep(lod_range.x, lod_range.y, d), u);
	keep *= step(smoothstep(lod_range.z, lod_range.w, d), u);
	keep = force_show ? 1.0 : keep;
	// Optional parts (cattail spikes) on only some clumps.
	keep *= 1.0 - COLOR.a * step(cattail_chance, fract(r1.z * 13.7));

	float cam = force_show || kind == 7 ? 1.0 : smoothstep(camera_clear * 0.3, camera_clear, d);
	float h = plant_height * (force_show ? 1.0 : mix(0.75, 1.15, r1.z)) * keep * mix(0.2, 1.0, cam);
	vec2 burn = fx_burnt(pos); // meteor crater: plants burnt away, shrivelled around it
	h *= (1.0 - burn.x) * mix(1.0, 0.4, burn.y);
	// Tall-grass lift (see tall_lift): none inside the flower meadows, where the
	// grass is short (grass.gdshader uses the same field).
	float lift = 0.0;
	if (kind >= 1 && kind <= 6 && !force_show) {
		float in_meadow = smoothstep(0.4, 0.54, fx_fbm2(pos * 0.03 + 17.31, 3));
		lift = tall_lift * (1.0 - in_meadow) * mix(0.9, 1.1, r2.z) * h / plant_height;
	}
	// Flowers scale evenly (heads keep their shape); rush clumps vary in spread.
	// (h already includes keep and the near-camera shrink.)
	float wscale = kind == 0 ? mix(0.8, 1.25, r2.z) * keep * mix(0.2, 1.0, cam) : h / plant_height;

	float yaw = force_show ? 0.0 : fract(r1.z * 7.13 + r2.z) * TAU;
	mat2 rot = mat2(vec2(cos(yaw), sin(yaw)), vec2(-sin(yaw), cos(yaw)));
	vec2 lxz = rot * local.xz * wscale;

	// Sway: stiff at the base (quadratic), wind + gusts + flutter + player push.
	float gust = fx_wind_gust(pos);
	vec2 bend = fx_wind_dir * fx_wind_strength * wind_bend * (0.15 + gust * gust);
	bend += fx_wind_dir * fx_wind_wave(pos) * 0.6; // ride the same wind waves as the grass
	vec3 tr = fx_trail(pos); // trampled: lie over along the trail
	float trod = smoothstep(0.0, 0.55, tr.z);
	bend = mix(bend, tr.xy * 1.4 + bend * 0.15, trod);
	vec3 sw = fx_shockwave(pos);
	bend += sw.xy * sw.z * 0.9;
	bend += fx_wind_dir * fx_wind_strength * flutter
			* sin(fx_wind_phase * (1.4 + r1.x) + dot(pos, vec2(0.5, 0.3)) + COLOR.g * 3.0);
	vec2 away = pos - fx_player_pos.xz;
	float pd = length(away);
	float near_ground = 1.0 - smoothstep(0.4, 1.8, fx_player_pos.y - ground);
	bend += (away / max(pd, 0.001)) * (1.0 - smoothstep(player_radius * 0.3, player_radius, pd))
			* near_ground * player_push;
	float bl = min(length(bend), 1.2);
	bend = normalize(bend + 1e-5) * bl;
	// Bend by the sway anchor (UV.x): stems curve, flower heads ride rigidly on their tip.
	float ay = UV.x;
	float ht = h + lift;
	vec2 off = bend * ht * ay * ay * 0.6;
	float y = local.y * h + lift * ay - 0.18 * bl * bl * ay * ay * ht;

	VERTEX = vec3(pos.x + lxz.x + off.x, ground - 0.02 + y, pos.y + lxz.y + off.y);
	vec2 nxz = rot * NORMAL.xz;
	NORMAL = normalize(vec3(nxz.x, NORMAL.y, nxz.y));

	v_data = vec4(COLOR.r * 8.0, COLOR.g, COLOR.b, fract(r1.x * 31.7));
}

void fragment() {
	int part = int(round(v_data.x));
	float along = v_data.z;
	float elem = v_data.y; // per petal / stem random
	float plant = v_data.w; // per plant random
	vec3 c;
	float back = translucency * 0.4;
	float rough = 0.6;
	float spec = 0.35;
	if (part == 0) {
		c = mix(stem_color, stem_tip_color, smoothstep(0.3, 1.0, along) * (kind == 0 || kind >= 5 ? 1.0 : 0.25));
	} else if (part == 1) {
		c = leaf_color * mix(0.6, 1.1, along) * mix(0.85, 1.15, elem);
	} else if (part == 5) {
		// Seed heads: straw to purple-bronze, thin and translucent: they catch the moon.
		c = mix(seed_color, seed_tint_purple, smoothstep(0.55, 0.95, plant) * 0.8);
		c *= mix(0.8, 1.05, along) * mix(0.9, 1.1, elem);
		back = translucency * 1.5;
		rough = 0.5;
		if (kind == 6) {
			// Timothy: dense, bristly, matte grey-green spikes. A shiny cylinder
			// would always show a bright vertical highlight line (white sticks).
			// They stick out above the grass facing the low moon, so keep them dark,
			// and break them up into bristly bands instead of a flat lit post.
			c = mix(vec3(0.085, 0.1, 0.065), vec3(0.13, 0.13, 0.09), plant) * mix(0.75, 1.0, along);
			c *= 0.6 + 0.4 * sin(along * 57.0 + elem * 6.3) * sin(along * 23.0 + 1.7);
			back = 0.15;
			rough = 1.0;
			spec = 0.05;
		}
	} else if (part == 6) {
		c = thatch_color * mix(0.6, 1.1, elem) * mix(0.8, 1.0, along);
		back = 0.1;
		rough = 0.9;
	} else if (part == 4) {
		c = cattail_color * mix(0.8, 1.2, elem);
		back = 0.0;
		rough = 0.9;
	} else if (part == 3) {
		c = kind == 4 ? buttercup_centre : daisy_disc * mix(1.0, 0.7, along); // disc darker at its rim
		back = 0.2;
		rough = 0.8;
	} else {
		back = translucency;
		if (kind == 7) {
			c = clover_flower * mix(0.85, 1.0, along);
		} else if (kind == 1) {
			// White rays: faint cream at the base, slight per-ray variation.
			c = mix(daisy_ray * vec3(1.0, 0.95, 0.78), daisy_ray, smoothstep(0.0, 0.35, along));
			c *= mix(0.88, 1.04, elem);
		} else if (kind == 2) {
			c = plant < yarrow_pink_share ? yarrow_pink : yarrow_cream;
			c *= mix(0.85, 1.05, elem) * mix(0.8, 1.0, along);
		} else if (kind == 3) {
			// Bells: deep in the throat, paler at the mouth.
			// Bells: deeper at the top, paler toward the lobes; thin petals glow when backlit.
			c = mix(harebell_throat, harebell_mouth, smoothstep(0.1, 1.0, along)) * mix(0.9, 1.08, plant);
			back = translucency * 1.4;
			rough = 0.45;
			// Looking into the bell: the inside is in its own shade.
			c *= dot(NORMAL, VIEW) < 0.0 ? 0.45 : 1.0;
		} else {
			// Buttercup: greenish base, glossy lacquered petals.
			c = mix(buttercup_centre, buttercup_petal, smoothstep(0.0, 0.4, along)) * mix(0.92, 1.05, elem);
			rough = 0.22;
			spec = 0.8;
		}
	}
	ALBEDO = c;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	if (kind == 6 && part == 5) {
		// Soften: a bristly spike scatters light, it has no hard lit side.
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.5));
	}
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = part >= 2 ? 1.0 : mix(0.35, 1.0, along);
	AO_LIGHT_AFFECT = 0.4;
	BACKLIGHT = c * back;
}
