shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
// Tall night grass. Shape, placement, wind, player push and LOD fading all
// happen here; the CPU only moves tiles (see grass_field.gd).

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"

group_uniforms lod; // set per LOD by grass_field.gd
uniform float spacing = 0.13;
uniform vec4 lod_range = vec4(-2.0, -1.0, 22.0, 30.0);
uniform float blade_width = 0.05;
uniform float blade_height = 0.95;

group_uniforms look;
uniform vec3 root_color : source_color = vec3(0.045, 0.055, 0.03);
uniform vec3 mid_color : source_color = vec3(0.13, 0.21, 0.08);
uniform vec3 tip_color : source_color = vec3(0.38, 0.48, 0.26);
uniform vec3 dry_tip_color : source_color = vec3(0.55, 0.52, 0.32);
uniform float translucency = 0.9;
uniform vec3 dead_color : source_color = vec3(0.42, 0.36, 0.24); // old straw-brown blades
uniform float dead_share = 0.14; // fraction of dead blades (more in dry patches)
uniform vec3 fine_tint = vec3(0.82, 0.95, 1.08); // fine-leaved, blue-grey grass patches
uniform vec3 broad_tint = vec3(1.06, 1.06, 0.84); // broad, fresh yellow-green patches
uniform float meadow_short = 1.0; // 1: grass grows short in flower meadows
uniform float max_slope = 0.4; // 1 - normal.y where grass stops growing
uniform float min_pixel_width = 0.8; // blades never get thinner than this many pixels (less shimmer)
uniform float wave_bend = 0.8; // extra lean under a passing wind wave
uniform float wave_bright = 0.7; // how much brighter blades get in a wave (they tilt their faces to the sky)
uniform float sheen = 0.5; // soft silver sheen along blades toward the moon
uniform float trail_flatten = 1.7; // how far trampled blades lie over

group_uniforms motion;
uniform float natural_bend = 0.3;
uniform float wind_bend = 1.1;
uniform float flutter = 0.12;
uniform float player_radius = 0.9;
uniform float player_push = 1.0;
uniform float camera_clear = 1.3; // metres around the camera where blades shrink

varying float v_t;
varying float v_dry;
varying float v_clump;
varying float v_dead;
varying vec3 v_tint;
varying vec3 v_axis; // blade direction (world), for the moon sheen
varying float v_dist;
varying float v_wave;
varying float v_blast;
varying float v_trail;
varying float v_char; // charred by a meteor (fx_burn)

void vertex() {
	vec3 grid = MODEL_MATRIX[3].xyz; // blade's grid slot in world space
	vec3 local = VERTEX - grid; // mesh-local: x across, y along (identity basis)
	float t = UV.y;

	vec2 cell = floor(grid.xz / spacing); // slots sit at cell centres
	vec3 r1 = fx_hash33(vec3(cell, 3.17));
	vec3 r2 = fx_hash33(vec3(cell.yx, 11.31));
	vec2 pos = (cell + (r1.xy - 0.5)) * spacing;

	float ground = fx_terrain_height(pos);
	vec3 tn = fx_terrain_normal(pos);

	// Height: clumps x per-blade variation x meadow patches.
	float clump = fx_vnoise2(pos * 0.45);
	float meadow = fx_fbm2(pos * 0.025 + 11.0, 3);
	float h = blade_height * mix(0.75, 1.15, clump) * mix(0.8, 1.2, r1.z)
			* mix(0.85, 1.1, smoothstep(0.3, 0.65, meadow));
	// Flower meadows: low clearings in the tall grass where the flowers show
	// (same noise as plants.gdshader, kinds 1-4).
	h *= mix(1.0, mix(1.0, 0.3, meadow_short), smoothstep(0.4, 0.54, fx_fbm2(pos * 0.03 + 17.31, 3)));
	h *= 1.0 - smoothstep(max_slope - 0.12, max_slope, 1.0 - tn.y);
	h *= step(abs(pos.x), fx_terrain_size * 0.5) * step(abs(pos.y), fx_terrain_size * 0.5);
	h *= 1.0 - fx_rock_cover(pos); // no blades through boulders
	// Footpath: a bare tread, short trampled grass on its shoulders.
	float path_d = fx_path_dist(pos) + (fx_vnoise2(pos * 0.7 + 5.0) - 0.5) * 0.5;
	h *= smoothstep(0.9, 1.45, path_d) * mix(0.2, 1.0, smoothstep(1.45, 3.8, path_d));

	// LOD band: blades shrink away (dithered per blade) instead of popping.
	float d = distance(pos, fx_camera_pos.xz);
	float vis = smoothstep(lod_range.x, lod_range.y, d) * (1.0 - smoothstep(lod_range.z, lod_range.w, d));
	// Keep blades out of the camera lens: shrink those right next to it.
	h *= mix(0.15, 1.0, smoothstep(camera_clear * 0.4, camera_clear, distance(pos, fx_camera_pos.xz)));
	float thr = r2.x * 0.85;
	h *= smoothstep(thr, thr + 0.15, vis);

	// Grass types: patches of fine blue-grey blades and broad fresh ones.
	float kind = smoothstep(0.25, 0.75, fx_vnoise2(pos * 0.08 + 51.0));
	float wmul = mix(0.55, 1.4, kind) * mix(0.85, 1.15, fract(r1.x * 7.7));
	// Dead blades: shorter, slumped, straw-brown; more of them in dry patches.
	float dry = smoothstep(0.35, 0.75, fx_vnoise2(pos * 0.05 + 3.0));
	float dead = step(fract(r1.x * 17.31), dead_share * (0.6 + 1.2 * dry));
	h *= mix(1.0, 0.7, dead);

	// Orientation.
	float ang = r2.y * TAU;
	vec3 side = vec3(cos(ang), 0.0, sin(ang));
	vec2 face = vec2(-side.z, side.x);

	// Bend vector in xz; its length is the bend angle at the tip (radians).
	vec2 bend = face * (natural_bend * (0.4 + r2.z) + dead * 0.9);
	float gust = fx_wind_gust(pos);
	bend += fx_wind_dir * fx_wind_strength * wind_bend * (0.12 + gust * gust);
	// Wind waves: a crest leans the blades over; flexible tall grass more.
	float wave = fx_wind_wave(pos);
	bend += fx_wind_dir * wave * wave_bend * mix(0.85, 1.15, r1.z);
	v_wave = wave;
	bend += fx_wind_dir * fx_wind_strength * flutter
			* sin(fx_wind_phase * (2.2 + r1.z * 1.6) + dot(pos, vec2(0.7, 0.4)) + r2.y * 6.0);
	vec2 away = pos - fx_player_pos.xz;
	float pd = length(away);
	float near_ground = 1.0 - smoothstep(0.4, 1.8, fx_player_pos.y - ground);
	float push = (1.0 - smoothstep(player_radius * 0.3, player_radius, pd)) * near_ground;
	bend += (away / max(pd, 0.001)) * push * player_push;
	// Trails: trampled blades lie over and only stir a little in the wind.
	vec3 tr = fx_trail(pos);
	// A partly stamped spot already reads as trampled; recovery runs the curve back.
	float trod = smoothstep(0.0, 0.55, tr.z);
	vec2 lie = tr.xy * trail_flatten * mix(0.85, 1.15, r1.z);
	bend = mix(bend, lie + bend * 0.15, trod); // lie flat along the trail, barely stirring
	vec3 sw = fx_shockwave(pos); // meteor impact and other blasts
	bend += sw.xy * sw.z;
	v_wave = max(v_wave, clamp(sw.z, 0.0, 1.5) * 1.0); // the blast front shows as a bright band, like a wind wave
	v_blast = fx_blast_front(pos);
	// Meteor crater: blades burnt away, charred and shrivelled around it.
	vec2 burn = fx_burnt(pos);
	h *= (1.0 - burn.x) * mix(1.0, 0.55, burn.y);
	h *= fx_dry(pos, ground); // nothing grows under the lake
	v_char = burn.y;
	h *= mix(1.0, 0.8, trod); // crushed stems kink and sag
	v_trail = trod;

	float bl = length(bend);
	float b = clamp(bl, 0.02, 1.55);
	vec2 bdir = bend / max(bl, 0.0001);

	// Constant-curvature arc: blade length is preserved however far it bends.
	float a = b * t;
	float horiz = h * (1.0 - cos(a)) / b;
	float vert = h * sin(a) / b;
	float w = blade_width * wmul * (1.0 - 0.8 * t) * clamp(h / (blade_height * 0.25), 0.0, 1.0);
	// Anti-aliasing: far blades are widened to at least ~1 pixel (projected
	// size per metre: 2*tan(fov/2)/screen height), keeping some taper; a
	// sub-pixel sliver flickers on and off as it moves, a 1 px blade does not.
	float cam_d = distance(vec3(pos.x, ground, pos.y), fx_camera_pos);
	float px = cam_d * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	w = max(w, px * min_pixel_width * (1.0 - 0.5 * t) * step(0.001, h));

	VERTEX = vec3(pos.x, ground - 0.03, pos.y) + side * local.x * w + vec3(bdir.x * horiz, vert, bdir.y * horiz);

	vec3 tangent = normalize(vec3(bdir.x * sin(a), cos(a), bdir.y * sin(a)));
	v_axis = tangent;
	v_dist = cam_d;
	vec3 n = normalize(cross(side, tangent));
	n = normalize(n + side * local.x * 1.4); // rounded cross-section
	NORMAL = n;

	v_t = t;
	v_dry = dry;
	v_dead = dead;
	v_tint = mix(fine_tint, broad_tint, kind);
	v_clump = clump;
}

void fragment() {
	vec3 c = mix(root_color, mid_color, smoothstep(0.0, 0.45, v_t));
	vec3 tip = mix(tip_color, dry_tip_color, v_dry);
	c = mix(c, tip, smoothstep(0.45, 1.0, v_t));
	c *= 0.75 + 0.5 * v_clump;
	c *= v_tint;
	c = mix(c, dead_color * mix(0.55, 1.0, v_t) * (0.8 + 0.4 * v_clump), v_dead);
	// Leaning blades show their upper faces to the sky and moon: a wave
	// reads as a band of lighter, silvery grass rolling across the field.
	c *= 1.0 + wave_bright * v_wave * smoothstep(0.2, 0.9, v_t) * (1.0 - v_trail);
	// Trampled blades lie with their broad faces to the sky: a lighter,
	// slightly bruised-yellow lane, like a path pressed through a night meadow.
	c = mix(c, c * vec3(1.45, 1.42, 1.15) + vec3(0.02, 0.025, 0.012), v_trail * 0.85);
	// Pressure-wave front: a pale, dusty band racing over the field.
	c = mix(c, c * 2.6 + vec3(0.05, 0.05, 0.055), v_blast * smoothstep(0.1, 0.8, v_t) * 0.85);
	c = mix(c, vec3(0.03, 0.022, 0.016), v_char * 0.9); // scorched
	ALBEDO = c;

	// Two-sided: face the viewer, then soften toward "up" for a fuller look.
	vec3 nrm = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(nrm, up_view, 0.35));

	AO = mix(mix(0.2, 1.0, smoothstep(0.0, 0.7, v_t)), 1.0, v_trail * 0.7); // lying blades are open to the sky
	AO_LIGHT_AFFECT = 0.5;
	// Specular anti-aliasing: far away a pixel covers many blades, so the
	// highlight is spread out (rougher) instead of sparkling.
	ROUGHNESS = mix(0.55, 0.9, smoothstep(8.0, 60.0, v_dist));
	SPECULAR = 0.4;
	BACKLIGHT = c * translucency * (0.25 + 0.75 * v_t);

	// Moon sheen (Kajiya-Kay style, along the blade): fields seen toward the
	// moon get a soft silver shimmer on the upper blades.
	vec3 view_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 hv = normalize(view_w + fx_moon_dir);
	float th = dot(normalize(v_axis), hv);
	float kk = pow(sqrt(max(1.0 - th * th, 0.0)), 60.0);
	float moon_up = smoothstep(-0.05, 0.2, fx_moon_dir.y);
	EMISSION = fx_moon_color.rgb * kk * sheen * (0.06 + 0.1 * v_wave) * v_t * v_t * (1.0 - v_dead) * moon_up
			* mix(1.0, 0.5, smoothstep(30.0, 120.0, v_dist));
	EMISSION += fx_moon_color.rgb * 0.05 * v_blast * v_t; // readable even on the shadowed side
}
