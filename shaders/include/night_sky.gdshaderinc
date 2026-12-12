// Night sky, shared by the sky shader (world/sky/night_sky.gdshader) and the
// lake (world/water/lake.gdshader), which mirrors it: gradient, big moon,
// halo, twinkling stars, milky way, shooting stars. Needs noise.gdshaderinc.
// Each shader gets its own copy of these uniforms: change a default here
// and both follow.

group_uniforms sky;
uniform vec3 zenith_color : source_color = vec3(0.004, 0.008, 0.026);
uniform vec3 horizon_color : source_color = vec3(0.028, 0.045, 0.09);
uniform vec3 ground_color : source_color = vec3(0.006, 0.008, 0.014);
uniform float moon_side_glow = 0.8;

group_uniforms moon;
uniform float moon_radius_deg = 1.38; // real moon is 0.26 deg; a little larger reads right on screen
uniform vec3 moon_tint : source_color = vec3(0.93, 0.95, 1.0);
uniform float moon_energy = 1.6;
uniform vec3 moon_phase_light = vec3(-0.25, 0.15, 1.0); // z=1 -> full moon
uniform vec3 halo_color : source_color = vec3(0.42, 0.56, 0.95);
uniform float halo_tight = 0.4;
uniform float halo_wide = 0.10;

group_uniforms stars;
uniform float star_brightness = 3.0;
uniform float star_density = 0.35;
uniform float twinkle_speed = 2.5;
uniform float milky_way_strength = 1.0;
uniform vec3 milky_way_axis = vec3(0.35, 0.55, 0.75);

group_uniforms shooting_stars;
uniform float shooting_star_chance = 0.25; // per time slot (two channels of 7 s and 11 s): one every ~17 s on average
uniform float shooting_star_brightness = 7.0;
uniform vec4 shooting_star_focus = vec4(0.0); // tests only: w > 0 starts them near direction xyz, every slot
group_uniforms;

// Ordinary shooting stars: now and then a thin streak darts across a short
// stretch of sky in under a second, its tail fading behind the head.
// Two independent channels of fixed time slots; each slot may hold one.
vec3 shooting_star(vec3 dir, float px, float slot_len, float seed) {
	float slot = floor(TIME / slot_len);
	vec3 h = fx_hash33(vec3(slot, seed, 17.3));
	vec3 h2 = fx_hash33(vec3(slot + 31.7, seed * 3.1, 5.1));
	bool forced = shooting_star_focus.w > 0.0;
	if (!forced && h.x > shooting_star_chance) {
		return vec3(0.0);
	}
	float dur = mix(0.35, 1.1, h2.x);
	float t0 = slot * slot_len + h.y * (slot_len - dur - 0.1);
	float prog = (TIME - t0) / dur;
	if (prog < 0.0 || prog > 1.0) {
		return vec3(0.0);
	}
	// Start point: anywhere 20-70 deg up (or near the test focus).
	float az = h.z * 6.2831853;
	float el = radians(mix(20.0, 70.0, h2.y));
	vec3 d0 = vec3(cos(el) * cos(az), sin(el), cos(el) * sin(az));
	if (forced) {
		d0 = normalize(shooting_star_focus.xyz + (h - 0.5) * 0.35);
	}
	// Direction of travel: mostly sideways and down, along a great circle.
	vec3 side = normalize(cross(d0, vec3(0.0, 1.0, 0.0)));
	vec3 down = cross(side, d0); // tangent pointing toward the horizon
	float tilt = mix(-0.5, 1.2, h2.z);
	vec3 d1 = normalize(side * (fract(h.x * 7.13) < 0.5 ? 1.0 : -1.0) * cos(tilt) + down * sin(tilt) * 0.9);
	vec3 n = normalize(cross(d0, d1));
	d1 = cross(n, d0);
	float len = radians(mix(6.0, 22.0, h2.y * h2.z + 0.2 * h.y));
	float head = len * prog;
	float tail = max(min(head, len * 0.45), 1e-4);
	// Where the pixel is relative to the streak.
	float off = asin(clamp(dot(dir, n), -1.0, 1.0));
	float phi = atan(dot(dir, d1), dot(dir, d0));
	float behind = head - phi; // 0 at the head, grows along the tail
	if (behind < -0.01 || behind > tail + 0.01) {
		return vec3(0.0);
	}
	float w = max(px * 0.8, 0.0006);
	float line = exp(-off * off / (w * w));
	float along = smoothstep(-w * 2.0, 0.0, behind) * pow(clamp(1.0 - behind / tail, 0.0, 1.0), 1.6);
	float env = sin(3.14159 * prog); // brightens, then burns out
	env *= env * (0.7 + 0.6 * h.y);
	vec3 tint = mix(vec3(1.0, 0.95, 0.85), vec3(0.75, 1.0, 0.85), step(0.8, h2.x)); // now and then a greenish one
	// The head is a touch brighter and wider.
	float head_glow = exp(-(off * off + behind * behind) / (w * w * 2.5));
	return tint * shooting_star_brightness * env * (line * along + head_glow * 0.4);
}

vec3 star_layer(vec3 dir, float scale, float density, float px) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 h = fx_hash33(cell);
	if (h.x > density) {
		return vec3(0.0);
	}
	vec3 center = cell + 0.25 + 0.5 * fx_hash33(cell + 17.31);
	float d = length(p - center);
	float size = mix(0.035, 0.11, h.y * h.y);
	float r = max(size, px * 1.25); // never smaller than ~a pixel -> no shimmer
	float s = clamp(1.0 - d / r, 0.0, 1.0);
	s = s * s * (size * size) / (r * r);
	float tw = 0.6 + 0.4 * sin(TIME * twinkle_speed * (0.4 + 2.0 * h.z) + h.y * 40.0);
	vec3 tint = mix(vec3(1.0, 0.8, 0.62), vec3(0.72, 0.84, 1.0), h.z);
	return tint * s * tw * (0.25 + 3.0 * h.y * h.y * h.y);
}

// Sky colour seen along dir (unit). cubemap: the radiance pass, which skips
// stars so the ambient light stays clean. px: angular size of a pixel.
// star_floor: least star visibility near the horizon (the sky fades them
// there; the lake keeps some, or its low mirror angle would show none).
// star_gain: star brightness factor (the lake lifts its reflected stars).
vec3 night_sky_color(vec3 dir, vec3 moon_dir, float px, bool cubemap, float star_floor, float star_gain) {
	float up = dir.y;

	// Gradient + brighter horizon on the moon side.
	float t = pow(clamp(up, 0.0, 1.0), 0.45);
	vec3 col = mix(horizon_color, zenith_color, t);
	float to_moon = dot(dir, moon_dir);
	col += horizon_color * moon_side_glow * pow(max(to_moon, 0.0), 4.0) * (1.0 - t);

	// Halo around the moon.
	float ang = acos(clamp(to_moon, -1.0, 1.0));
	float r = radians(moon_radius_deg);
	col += halo_color * (halo_tight * exp(-max(ang - r, 0.0) * 28.0) + halo_wide * exp(-ang * 2.2));

	if (!cubemap) {

		// Moonlight washes out the sky around it: faint stars vanish far from the
		// disc, only bright ones survive close in (applied per layer below).
		float star_mask = max(smoothstep(-0.01, 0.2, up), star_floor);
		float wash = 1.0 - smoothstep(r * 2.0, r * 22.0, ang); // 1 near the moon
		// Milky way band.
		float band_d = dot(dir, normalize(milky_way_axis));
		float band = exp(-band_d * band_d / 0.045);
		float clouds = fx_fbm3(dir * 5.0, 5);
		float lanes = smoothstep(0.35, 0.6, fx_fbm3(dir * 9.0 + 4.0, 4));
		vec3 mw = vec3(0.30, 0.34, 0.5) * band * smoothstep(0.3, 0.75, clouds) * (1.0 - 0.7 * lanes);
		vec3 stars = star_layer(dir, 160.0, star_density * 0.5, px * 160.0) * (1.0 - 0.85 * wash * wash);
		stars += star_layer(dir, 360.0, star_density, px * 360.0) * 0.6 * (1.0 - wash);
		stars += star_layer(dir, 700.0, star_density * band * 1.5, px * 700.0) * 0.5 * (1.0 - smoothstep(0.0, 0.5, wash));
		col += (stars * star_brightness * star_gain + mw * 0.06 * milky_way_strength * (1.0 - wash)) * star_mask * step(r * 1.2, ang);
		vec3 ss = shooting_star(dir, px, 7.0, 1.0) + shooting_star(dir, px, 11.0, 2.0);
		col += ss * star_mask * (1.0 - 0.6 * wash);
	}

	// Moon disc.
	if (ang < r * 1.05) {
		vec3 helper = abs(moon_dir.y) > 0.95 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
		vec3 tx = normalize(cross(helper, moon_dir));
		vec3 ty = cross(moon_dir, tx);
		vec2 uv = vec2(dot(dir, tx), dot(dir, ty)) / tan(r);
		float d = length(uv);
		float edge_px = cubemap ? 0.05 : max(length(fwidth(uv)), 0.002);
		float disc = 1.0 - smoothstep(1.0 - edge_px, 1.0 + edge_px, d);

		vec3 n = vec3(uv, sqrt(max(1.0 - d * d, 0.0)));
		// Surface: dark maria, brighter highlands, fine speckle, crater-ish bumps.
		float maria = fx_fbm2(uv * 1.3 + vec2(3.1, 7.7), 5);
		float albedo = mix(1.0, 0.58, smoothstep(0.42, 0.6, maria));
		float bumps = fx_fbm2(uv * 9.0, 4);
		albedo *= 0.82 + 0.3 * bumps;
		albedo *= 0.9 + 0.1 * fx_vnoise2(uv * 40.0);
		// Small bump-mapped normal for terminator detail.
		vec2 g = vec2(fx_fbm2(uv * 9.0 + vec2(0.02, 0.0), 4) - bumps,
				fx_fbm2(uv * 9.0 + vec2(0.0, 0.02), 4) - bumps) / 0.02;
		n = normalize(n - vec3(g * 0.015, 0.0));

		float lit = max(dot(n, normalize(moon_phase_light)), 0.0);
		lit = pow(lit, 0.55); // moon looks flat-lit, not like a lambert sphere
		vec3 moon = moon_tint * moon_energy * albedo * lit;
		moon += halo_color * 0.15 * (1.0 - n.z); // slight blue limb
		col = mix(col, moon, disc);
	}
	return col;
}
