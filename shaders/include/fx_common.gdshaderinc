// Effect bus: global uniforms written every frame by autoload/fx.gd.
// Include this in any spatial / particle shader that should react to the world.

global uniform float fx_time;
global uniform vec3 fx_player_pos;
global uniform vec3 fx_player_vel;
global uniform vec2 fx_wind_dir;
global uniform float fx_wind_strength;
global uniform vec2 fx_wind_scroll; // accumulated gust-field offset (moves faster in strong wind)
global uniform float fx_wind_phase; // accumulated flutter phase (speeds up in strong wind)
global uniform vec2 fx_wind_wave_offset; // travelling wave offsets (two noise scales)
global uniform sampler2D fx_wind_noise : filter_linear_mipmap, repeat_enable;
global uniform vec3 fx_moon_dir;
global uniform vec4 fx_moon_color;
global uniform sampler2D fx_interact_map : filter_linear, repeat_disable;
global uniform vec2 fx_interact_origin;
global uniform float fx_interact_size;
global uniform vec4 fx_pulse; // one-shot world event: xyz position, w start time (fx_time)
global uniform vec4 fx_meteor; // xyz meteor position, w brightness (0 = none)
global uniform vec4 fx_meteor_tail; // xyz a point some way back along its train, w 1 while it flies
global uniform vec4 fx_burn; // burnt patch (meteor crater): xyz centre, w radius (0 = none)
global uniform vec3 fx_camera_pos;
global uniform sampler2D fx_height_map : filter_linear, repeat_disable;
global uniform float fx_terrain_size;
global uniform sampler2D fx_rock_mask : filter_linear, repeat_disable; // 1 where a rock stands (no grass)
global uniform sampler2D fx_path_mask : filter_linear, repeat_disable; // distance to the footpath / fx_path_max (FootPath)
global uniform float fx_path_max;
global uniform float fx_water_level; // lake surface height (very low when there is no lake)

global uniform sampler2D fx_lake_mask : filter_linear, repeat_disable; // r = lake basin, g = shore zone (see terrain.gd)

// r: 1 inside the lake basin, g: 1 near its shore (0 elsewhere).
vec2 fx_lake(vec2 world_xz) {
	vec2 uv = (world_xz + fx_terrain_size * 0.5 + 1.0) / (fx_terrain_size + 2.0);
	return textureLod(fx_lake_mask, uv, 0.0).rg;
}

// 1 on dry ground, 0 under the lake (soft over the last few cm of the shore).
// Hollows below the water level elsewhere in the field stay grassy.
float fx_dry(vec2 world_xz, float ground) {
	float wet = 1.0 - smoothstep(fx_water_level + 0.02, fx_water_level + 0.25, ground);
	return 1.0 - wet * fx_lake(world_xz).r;
}

// Terrain height at world x/z (same bilinear data the collision uses).
float fx_terrain_height(vec2 world_xz) {
	vec2 uv = (world_xz + fx_terrain_size * 0.5 + 0.5) / (fx_terrain_size + 1.0);
	return textureLod(fx_height_map, uv, 0.0).r;
}

vec3 fx_terrain_normal(vec2 world_xz) {
	float e = 1.0;
	return normalize(vec3(
		fx_terrain_height(world_xz - vec2(e, 0.0)) - fx_terrain_height(world_xz + vec2(e, 0.0)),
		2.0 * e,
		fx_terrain_height(world_xz - vec2(0.0, e)) - fx_terrain_height(world_xz + vec2(0.0, e))));
}

// Large-scale wind gust strength at a world position (0..1-ish), scrolling with the wind.
float fx_wind_gust(vec2 world_xz) {
	vec2 uv = world_xz * 0.012 - fx_wind_scroll;
	return texture(fx_wind_noise, uv).r;
}


// Wind waves: long bands, stretched across the wind, rolling downwind over
// the field. Returns 0 (trough) .. 1 (crest), already scaled by how windy it is.
float fx_wind_wave(vec2 world_xz) {
	vec2 d = fx_wind_dir;
	float along = dot(world_xz, d);
	float across = dot(world_xz, vec2(-d.y, d.x));
	float a = texture(fx_wind_noise, vec2(along * 0.035 - fx_wind_wave_offset.x, across * 0.009)).r;
	float b = texture(fx_wind_noise, vec2(along * 0.021 - fx_wind_wave_offset.y + 0.37, across * 0.006 + 0.61)).r;
	float w = a * 0.6 + b * 0.4;
	return smoothstep(0.5, 0.78, w) * smoothstep(0.08, 0.7, fx_wind_strength);
}

// Trampled vegetation (trail map, see world/interaction/trail_map.gd).
// xy = direction the plants lie (world x/z, unit), z = amount 0..1.
vec3 fx_trail(vec2 world_xz) {
	vec2 uv = (world_xz - fx_interact_origin) / fx_interact_size + 0.5;
	vec2 e = min(uv, 1.0 - uv);
	float edge = smoothstep(0.0, 0.06, min(e.x, e.y)); // fade out at the map border
	vec4 t = textureLod(fx_interact_map, uv, 0.0);
	vec2 dir = t.rg * 2.0 - 1.0;
	float l = length(dir);
	return vec3(l > 0.01 ? dir / l : vec2(0.0), clamp(t.b, 0.0, 1.0) * edge);
}

// Shockwave from the last FX.pulse(): a pressure wave racing outward that
// pushes the vegetation over like a hard gust, then lets it spring back.
// Within crater_r of the centre it stays flattened (scorched ground).
// xy = direction to lean (world x/z, unit), z = amount (radians at the tip).
// 0..1 band at the pressure-wave front (same speed as fx_shockwave): blades
// under it are flung over and catch the moonlight, a pale band racing outward.
float fx_blast_front(vec2 world_xz) {
	float t = fx_time - fx_pulse.w;
	if (fx_pulse.w <= 0.0 || t < 0.0 || t > 20.0) {
		return 0.0;
	}
	float ahead = length(world_xz - fx_pulse.xz) - t * 70.0;
	float band = ahead > 0.0 ? exp(-pow(ahead / 10.0, 2.0)) : exp(-pow(ahead / 35.0, 2.0));
	return band * smoothstep(12.0, 30.0, t * 70.0) * exp(-t * 0.03);
}

vec3 fx_shockwave(vec2 world_xz) {
	float t = fx_time - fx_pulse.w;
	if (fx_pulse.w <= 0.0 || t < 0.0) {
		return vec3(0.0);
	}
	vec2 d = world_xz - fx_pulse.xz;
	float dist = length(d);
	vec2 dir = dist > 0.01 ? d / dist : vec2(1.0, 0.0);
	const float speed = 70.0; // m/s, slowed for the eye (Meteor.WAVE_SPEED must match)
	const float crater_r = 9.0;
	float reach = 1.0 / (1.0 + dist * 0.001); // nearly full strength across the whole field
	// A pressure wave like a hard gust: blades lean out as the front comes
	// (soft 25 m edge), stay pushed over for a moment, then spring back and settle.
	float ahead = dist - t * speed; // > 0: the front has not arrived yet
	float since = max(-ahead / speed, 0.0);
	float gust = ahead > 0.0
			? exp(-pow(ahead / 25.0, 2.0)) * 1.9
			: 1.9 * exp(-since * 0.9);
	// Behind the front the blast wind keeps the grass whipping back and forth:
	// a big slow sway (each patch a bit out of step) that settles over ~10 s,
	// plus a fast shiver that dies sooner.
	float ph = dot(world_xz, vec2(0.11, 0.07)) + sin(dot(world_xz, vec2(0.031, -0.047))) * 2.0;
	float behind = ahead > 0.0 ? 0.0 : smoothstep(0.0, 0.2, since);
	float sway = 0.95 * sin(since * 3.4 + ph) * exp(-since * 0.22);
	float shiver = 0.4 * sin(fx_time * 19.0 + dot(world_xz, vec2(0.41, 0.27)) * 2.5) * exp(-since * 0.5);
	float whip = (sway + shiver) * behind;
	gust += whip;
	float wave = gust * reach * exp(-t * 0.02) * step(t, 30.0);
	float flat_ = (1.0 - smoothstep(crater_r * 0.6, crater_r, dist)) * smoothstep(0.0, 0.15, t) * 1.5;
	return vec3(dir, wave + flat_); // negative = springing back toward the centre
}


// Burnt patch left by a meteor (fx_burn). x = 1 where the vegetation is burnt
// away (ragged edge), y = 1 in the charred band just outside it.
vec2 fx_burnt(vec2 world_xz) {
	if (fx_burn.w <= 0.0) {
		return vec2(0.0);
	}
	vec2 d = world_xz - fx_burn.xz;
	float a = atan(d.y, d.x);
	float r = fx_burn.w * (1.0 + 0.14 * sin(a * 3.0 + 1.3) + 0.09 * sin(a * 7.0 + 4.1) + 0.05 * sin(a * 13.0));
	float dist = length(d);
	float gone = 1.0 - smoothstep(r * 0.82, r, dist);
	float charred = 1.0 - smoothstep(r, r * 1.45, dist);
	return vec2(gone, charred);
}

// Rock cover at world x/z: 1 inside a boulder's outline (RockField), 0 elsewhere.
float fx_rock_cover(vec2 world_xz) {
	vec2 uv = (world_xz + fx_terrain_size * 0.5) / fx_terrain_size;
	return textureLod(fx_rock_mask, uv, 0.0).r;
}

// Distance (m) from world x/z to the footpath centreline (FootPath), capped at fx_path_max.
float fx_path_dist(vec2 world_xz) {
	vec2 uv = (world_xz + fx_terrain_size * 0.5) / fx_terrain_size;
	return textureLod(fx_path_mask, uv, 0.0).r * fx_path_max;
}
