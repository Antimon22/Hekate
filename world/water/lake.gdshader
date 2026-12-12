shader_type spatial;
render_mode cull_back, fog_disabled;
// Night lake that mirrors the sky and moves with the wind.
// The environment's reflection cubemap is too coarse for stars, so the water
// evaluates the sky shader itself (shared include) along the reflected view
// ray: stars, milky way, moon disc and halo, broken up by the ripples.
// Wind (effect bus): ripples run downwind at a speed set by the wind, rougher
// in gusts (dark cat's paws sweeping over the water) and on the rolling wind
// waves; in a lull the lake goes glassy and the stars come out in it.
// The moon's glitter path comes from the ripple slopes: the rougher the
// water, the wider and longer the path. Opaque, so the night grade still
// covers it.

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"
#include "res://shaders/include/night_sky.gdshaderinc"

uniform vec3 deep_color : source_color = vec3(0.004, 0.009, 0.012);
uniform vec3 shallow_color : source_color = vec3(0.035, 0.032, 0.022);
uniform float shallow_depth = 1.6; // metres over which the bed shows through
group_uniforms wind;
uniform float ripple_strength = 0.16; // slope per unit of wind
uniform float calm = 0.05; // ripples left in a dead calm
uniform float gust_rough = 1.6; // extra roughness under gusts
uniform float wave_rough = 0.8; // extra roughness on the rolling wind waves
group_uniforms reflection;
uniform float mirror = 1.0; // how much of the sky the water gives back (x fresnel)
uniform float mirror_floor = 0.3; // least reflectance looking down (real water: 0.02; more reads better at night)
uniform float glitter_strength = 3.0;
uniform vec3 skyline_color : source_color = vec3(0.012, 0.018, 0.034); // reflected far hills
uniform float skyline_deg = 0.6; // their height above the horizon (degrees)
uniform float star_gain = 2.2; // reflected stars brighter than the rest of the mirrored sky, so they read
uniform float star_floor = 1.0; // keep stars in the low mirror angle (the sky fades them near the horizon)
// Own, thinner haze: the scene's ground fog pools in the lake basin and
// would wash the mirror out completely.
uniform vec3 haze_color : source_color = vec3(0.075, 0.1, 0.17);
uniform float haze_density = 0.0045;
uniform vec3 meteor_color : source_color = vec3(1.0, 0.16, 0.06);
group_uniforms blast;
// The meteor's pressure wave (FX.pulse, fx_shockwave) whips the lake up: a
// crest rolls out with the front, spray flies off it, and choppy water
// behind it settles over several seconds.
uniform float crest_height = 2.4; // metres, at the front
uniform float shock_rough = 1.4; // extra roughness in the churned water
uniform vec3 spray_color : source_color = vec3(0.55, 0.6, 0.66);
// After the front has crossed, the lake sloshes: the whole surface tips back
// and forth (a seiche), and a surge wave runs to the far shore, rebounds and
// runs back, losing height each time. Meteor.gd throws spray off the same
// wave (keep slosh_speed in step with Meteor.SLOSH_SPEED).
uniform vec2 lake_center; // set by Lake.gd
uniform float lake_radius = 100.0;
uniform float slosh_height = 0.25; // metres at the shore, at first
uniform float slosh_period = 30.0; // seconds for one tip there and back (a real seiche: slow)
uniform float surge_height = 0.45; // the swell running across
uniform float slosh_speed = 12.0; // m/s (shallow-water wave speed, ~sqrt(g * depth))
group_uniforms;

varying vec3 world_pos;

// The slosh after the blast (0 before and long after it). Lake axis x runs
// from the near shore (-1, the impact side) to the far one (+1).
float surge(vec2 p) {
	float t = fx_time - fx_pulse.w;
	if (fx_pulse.w <= 0.0 || t < 0.0 || t > 70.0) {
		return 0.0;
	}
	vec2 to_l = lake_center - fx_pulse.xz;
	float dl = max(length(to_l), 1.0);
	vec2 u = to_l / dl;
	vec2 w = vec2(-u.y, u.x);
	float x = dot(p - lake_center, u) / lake_radius;
	float y = dot(p - lake_center, w) / lake_radius;
	// Seiche: the front shoves the water to the far side, it swings back...
	float ts = max(t - dl / 70.0, 0.0);
	float on = smoothstep(0.0, 1.2, ts);
	float h = slosh_height * on * exp(-ts / 40.0)
			* (x * sin(6.2832 * ts / slosh_period)
			+ 0.35 * y * sin(6.2832 * ts / (slosh_period * 0.72) + 1.3));
	// ...and the surge wave rebounds from shore to shore.
	float run = max(t - (dl - lake_radius) / 70.0, 0.0) * slosh_speed;
	float span = 2.0 * lake_radius;
	float m = mod(run, 2.0 * span);
	float xc = (m < span ? m : 2.0 * span - m) / lake_radius - 1.0;
	float fade = exp(-run / (span * 0.7)) * smoothstep(0.0, 20.0, run) * (1.0 - smoothstep(span * 0.8, span, run)); // crosses once
	float band = (x - xc) * lake_radius / (14.0 + 4.0 * sin(y * 5.0 + 1.0));
	h += surge_height * fade * exp(-band * band) * (1.0 + 0.2 * sin(y * 11.0 + t));
	return h;
}

// Height of the blast crest (0 when there is none). Smaller in the
// shallows, so it never lifts the water edge out over the bank.
float crest(vec2 p) {
	float depth = fx_water_level - fx_terrain_height(p);
	// (The slosh is not damped there: it runs up the bank and drains off again.)
	return fx_blast_front(p) * crest_height * smoothstep(0.2, 2.0, depth) + surge(p);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float c = crest(wp.xz);
	VERTEX.y += c;
	// The grid reaches up the bank for the slosh to run up; past the shore it
	// stays tucked under the ground unless a wave is lifting it.
	VERTEX.y -= (1.0 - fx_lake(wp.xz).r) * 4.0 * (1.0 - smoothstep(0.15, 0.8, c));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Slope of the wind ripples: three octaves of a normal map made from the same
// noise as fx_wind_noise (Lake.gd), crests stretched across the wind, all
// drifting downwind with fx_wind_scroll (whole-number multiples, so its
// wrap-around stays seamless), faster in strong wind. (Not finite
// differences of the 8-bit wind noise: those come out in steps that show as
// straight lines across the water.)
uniform sampler2D ripple_normals : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float ripple_norm_scale = 32.0; // normal-map slope -> height per texture unit

vec2 octave(vec2 uv) {
	vec3 n = texture(ripple_normals, uv).xyz * 2.0 - 1.0;
	return n.xy / max(n.z, 0.2) * ripple_norm_scale;
}

vec2 wave_slope(vec2 p) {
	vec2 d = fx_wind_dir;
	vec2 s = vec2(-d.y, d.x);
	vec2 q = d * dot(p, d) + s * dot(p, s) * 0.45; // long crests across the wind
	vec2 gq = octave(q * 0.045 - fx_wind_scroll * 1.0) * (0.045 * 0.5)
			+ octave(q * 0.13 + vec2(0.37, 0.61) - fx_wind_scroll * 3.0) * (0.13 * 0.32)
			+ octave(q * 0.37 + vec2(0.71, 0.13) - fx_wind_scroll * 7.0) * (0.37 * 0.18);
	return d * dot(gq, d) + s * dot(gq, s) * 0.45; // back to world space (dq/dp is symmetric)
}

void fragment() {
	vec2 p = world_pos.xz;
	float dist = distance(world_pos, CAMERA_POSITION_WORLD);
	float depth = max(fx_water_level - fx_terrain_height(p), 0.0);

	// How rough the water is here: the wind, gust patches, rolling wind waves.
	float gust = fx_wind_gust(p);
	float rough = calm + fx_wind_strength * (0.35 + gust_rough * gust * gust)
			* (1.0 + wave_rough * fx_wind_wave(p));
	vec3 shock = fx_shockwave(p);
	float chop = clamp(abs(shock.z), 0.0, 2.5) * step(0.0, fx_pulse.w) * step(fx_pulse.w, fx_time);
	rough += shock_rough * chop;
	float strength = ripple_strength * rough;
	// Far away the ripples are smaller than a pixel: keep their slope only in
	// the glitter width, not in the normal (it would shimmer).
	float far = smoothstep(60.0, 260.0, dist);
	vec2 g = wave_slope(p);
	g *= strength * (1.0 - 0.85 * far);
	// The blast crest: its slope tips the mirror (it shows as a moving band).
	float c0 = crest(p);
	vec2 cg = vec2(crest(p + vec2(0.6, 0.0)) - c0, crest(p + vec2(0.0, 0.6)) - c0) / 0.6;
	g += cg;
	float surging = length(cg); // steep slosh: churned, rough, foaming
	rough += 2.5 * smoothstep(0.03, 0.25, surging);

	// Wading: rings spreading from the player when they stand in the water.
	vec2 to_p = p - fx_player_pos.xz;
	float pd = length(to_p);
	float wading = step(fx_player_pos.y, fx_water_level + 0.3) * step(fx_water_level - 1.8, fx_player_pos.y);
	float moving = clamp(length(fx_player_vel.xz) * 0.4, 0.15, 1.0);
	float ring = sin(pd * 7.0 - fx_time * 5.0) * exp(-pd * 0.35) * (1.0 - smoothstep(4.0, 9.0, pd));
	g += (to_p / max(pd, 0.01)) * ring * 0.35 * wading * moving;

	vec3 n = normalize(vec3(-g.x, 1.0, -g.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// The mirrored sky.
	vec3 v = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 r = reflect(v, n);
	r.y = abs(r.y); // a ripple can tip the ray below the horizon: fold it back up
	r = normalize(r);
	// Star size from the flat mirror (same angular pixel size as the sky):
	// the ripples move the stars about instead of smearing them out.
	float px = length(fwidth(reflect(v, vec3(0.0, 1.0, 0.0))));
	vec3 sky = night_sky_color(r, fx_moon_dir, px, false, star_floor, star_gain);
	// The far hills ring the lake: rays this low see their dark skyline.
	float az = atan(r.z, r.x);
	float ridge = radians(skyline_deg) * (0.7 + 0.5 * fx_vnoise2(vec2(az * 9.0, 0.0)) + 0.3 * fx_vnoise2(vec2(az * 40.0, 3.0)));
	float hill = 1.0 - smoothstep(-0.002, 0.002, asin(r.y) - ridge);
	sky = mix(sky, skyline_color, hill);
	// Meteor glow mirrored too.
	if (fx_meteor.w > 0.0) {
		sky *= 1.0 - 0.92 * clamp(fx_meteor.w, 0.0, 1.0);
		vec3 md = normalize(fx_meteor.xyz - world_pos);
		float ma = acos(clamp(dot(r, md), -1.0, 1.0));
		sky += meteor_color * fx_meteor.w * (0.8 * exp(-ma * 30.0) + 0.12 * exp(-ma * 4.0) + 0.012);
		sky += mix(meteor_color, vec3(1.0, 0.75, 0.5), 0.5) * fx_meteor.w * 6.0 * exp(-ma * 250.0); // the head itself
		// Its glowing train: the reflected ray's angular distance to the
		// segment tail -> head (closest approach of the ray and the segment).
		if (fx_meteor_tail.w > 0.0) {
			vec3 a = fx_meteor_tail.xyz - world_pos;
			vec3 ab = fx_meteor.xyz - fx_meteor_tail.xyz;
			float k = clamp((dot(a, r) * dot(ab, r) - dot(a, ab)) / max(dot(ab, ab) - dot(ab, r) * dot(ab, r), 1e-3), 0.0, 1.0);
			vec3 q = a + ab * k; // nearest train point (from this water point)
			float ta = acos(clamp(dot(r, normalize(q)), -1.0, 1.0));
			sky += mix(meteor_color, vec3(1.0, 0.7, 0.4), 0.5 * k) * fx_meteor.w * (0.3 + 1.7 * k * k)
					* (exp(-ta * 160.0) * 1.5 + exp(-ta * 25.0) * 0.25);
		}
	}
	float cos_v = clamp(dot(-v, n), 0.0, 1.0);
	float fresnel = mix(mirror_floor, 1.0, pow(1.0 - cos_v, 5.0));

	// Moon glitter path: the share of ripple facets tilted just right to
	// throw the moon at the eye (slope distribution ~ how rough the water is),
	// lit up as sparkles that run with the waves.
	vec3 hv = normalize(-v + fx_moon_dir);
	vec2 need = hv.xz / max(hv.y, 0.05) + g; // slope still needed beyond this pixel's own normal
	float sigma = 0.012 + 0.11 * rough;
	float facets = exp(-dot(need, need) / (2.0 * sigma * sigma));
	float spark = smoothstep(0.52, 0.8, texture(fx_wind_noise, p * 0.9 - fx_wind_scroll * 13.0).r);
	spark = mix(spark, 0.35, far); // tiny sparkles merge into a smooth band far off
	float f_moon = 0.02 + 0.98 * pow(1.0 - clamp(dot(-v, hv), 0.0, 1.0), 5.0);
	float glint = facets * spark * f_moon * glitter_strength * step(0.0, fx_moon_dir.y);
	// The meteor throws its own glitter column across the ripples.
	vec3 met_glint = vec3(0.0);
	if (fx_meteor.w > 0.0) {
		vec3 md2 = normalize(fx_meteor.xyz - world_pos);
		vec3 hm = normalize(-v + md2);
		vec2 need_m = hm.xz / max(hm.y, 0.05) + g;
		float sm = sigma * 1.3;
		float fm = exp(-dot(need_m, need_m) / (2.0 * sm * sm));
		met_glint = mix(meteor_color, vec3(1.0, 0.7, 0.45), 0.4) * fm * mix(spark, 1.0, 0.5) * fx_meteor.w * 2.5;
	}

	// Colour: the bed showing through in the shallows, black water further out.
	float shallow = 1.0 - smoothstep(0.0, shallow_depth, depth);
	ALBEDO = mix(deep_color, shallow_color, shallow * shallow) * (1.0 - fresnel);
	// Spray off the blast crest and foam streaks in the churned water behind it.
	float bf = fx_blast_front(p);
	float froth = texture(fx_wind_noise, p * 0.35 + vec2(fx_time * 0.05, 0.0)).r;
	float foam = clamp(bf * 1.4 * smoothstep(0.3, 0.7, froth) + chop * 0.22 * smoothstep(0.55, 0.85, froth), 0.0, 1.0);
	foam *= smoothstep(0.05, 0.6, depth);
	// White water on the steep face of the slosh, and where it runs up the bank.
	float su = surge(p);
	foam += smoothstep(0.06, 0.3, surging) * smoothstep(0.35, 0.75, froth) * 0.9;
	foam += smoothstep(0.2, 0.9, su) * (1.0 - smoothstep(0.0, 1.2, depth)) * smoothstep(0.25, 0.6, froth);
	foam = clamp(foam, 0.0, 1.0);
	ALBEDO = mix(ALBEDO, spray_color, foam);
	EMISSION = (sky * fresnel * mirror * (1.0 - foam) + fx_moon_color.rgb * glint + met_glint) * mix(1.0, 0.6, shallow);
	// Whitecaps and spray catch the moonlight (and the fire, if it still burns).
	EMISSION += spray_color * foam * (fx_moon_color.rgb * 0.18 + meteor_color * fx_meteor.w * 0.2);
	// The mirror image replaces the engine's own reflections.
	ROUGHNESS = 0.3;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	FOG = vec4(haze_color, 1.0 - exp(-dist * haze_density));
}
