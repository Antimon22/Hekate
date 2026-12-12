shader_type spatial;
// The open sea, see-through.
//
// Surface: Gerstner waves (waves.gd), each fading out with distance by its
// own length. Three meshes share this shader (lod): a fine grid around the
// camera (carries the ripples), a coarse one out to 800 m, and a flat plane
// to the horizon; each leaves out the square of the one inside it.
//
// Light, after the usual real-time water model (Beer-Lambert):
// - reflection: Godot's own specular (sun, sky) with water's F0 ≈ 0.02;
// - what lies below (the screen behind the water, refracted by the normal)
//   loses light per colour channel along its path through the water and on
//   the way down to it: red first, blue last;
// - light scattered back out of the water itself (the blue-green glow), with
//   sun shafts marched along the refracted view ray through a moving
//   caustic pattern, and light through thin wave crests.
// The storm stirs the water up: more scattering, less clear.
render_mode cull_back, depth_draw_always, specular_schlick_ggx;

const int N = 14;
uniform vec4 wave_a[N]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[N]; // speed, horizontal amplitude, wavelength, 0
uniform float wave_time = 0.0;
uniform float storm = 0.0;
uniform vec3 sun_dir = vec3(0.43, 0.5, 0.75); // toward the sun
uniform vec3 sun_light = vec3(1.4); // colour × energy
uniform vec3 ambient = vec3(0.45, 0.55, 0.7); // light from the sky
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform vec2 near_center = vec2(0.0);
uniform float near_half = 96.0;
uniform vec2 mid_center = vec2(0.0);
uniform float mid_half = 800.0;
instance uniform float lod = 0.0; // 0 fine grid, 1 coarse grid, 2 horizon plane
// No water inside the boat: its inverse transform and size (boat.gd).
uniform mat4 boat_inv;
uniform vec3 boat_size = vec3(2.1, 0.95, 6.4); // beam, height of the rail, length

// Per metre. Clear open ocean: red is gone after a few metres, blue reaches far.
uniform vec3 absorption = vec3(0.42, 0.075, 0.035);
uniform vec3 scattering = vec3(0.006, 0.016, 0.032);
uniform vec3 storm_absorption = vec3(0.5, 0.17, 0.15);
uniform vec3 storm_scattering = vec3(0.07, 0.085, 0.08);
uniform vec3 crest_color : source_color = vec3(0.05, 0.42, 0.38);
uniform vec3 foam_color : source_color = vec3(0.9, 0.93, 0.95);
uniform float refraction = 0.05;
uniform float shaft_strength = 4.0;
// Something huge below: (centre x, z, heading x, z), (length, width, depth, strength).
uniform vec4 shade_a = vec4(0.0);
uniform vec4 shade_b = vec4(1.0, 1.0, 15.0, 0.0);

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D detail_a : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_b : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;

varying vec3 v_world;
varying vec3 v_normal;
varying float v_height;
varying float v_fold;
varying float v_dist;

void vertex() {
	vec3 w = VERTEX + MODEL_MATRIX[3].xyz; // the meshes are only ever moved, never turned
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float dist = distance(w.xz, cam.xz);
	vec3 d = vec3(0.0);
	vec3 dx = vec3(1.0, 0.0, 0.0);
	vec3 dz = vec3(0.0, 0.0, 1.0);
	float amp_sum = 0.001;
	for (int i = 0; i < N; i++) {
		float lam = wave_b[i].z;
		float fade = 1.0 - smoothstep(min(lam * 4.0, 380.0), min(lam * 10.0, 760.0), dist);
		if (fade <= 0.0) {
			continue;
		}
		vec2 dir = wave_a[i].xy;
		float k = wave_a[i].z;
		float a = wave_a[i].w * fade;
		float h = wave_b[i].y * fade;
		float f = k * (dot(dir, w.xz) - wave_b[i].x * wave_time);
		float c = cos(f);
		float s = sin(f);
		d += vec3(h * dir.x * c, a * s, h * dir.y * c);
		dx += vec3(-h * k * dir.x * dir.x * s, a * k * dir.x * c, -h * k * dir.x * dir.y * s);
		dz += vec3(-h * k * dir.x * dir.y * s, a * k * dir.y * c, -h * k * dir.y * dir.y * s);
		amp_sum += a;
	}
	w += d;
	VERTEX = w - MODEL_MATRIX[3].xyz;
	v_normal = normalize(cross(dz, dx));
	NORMAL = v_normal;
	v_world = w;
	v_height = d.y / amp_sum;
	v_fold = dx.x * dz.z - dx.z * dz.x; // < 1 where the surface is squeezed (crests)
	v_dist = dist;
}

// Same as boat.gd half_width().
float boat_half(float t) {
	float b = boat_size.x * 0.5;
	if (t < 0.5) return b * pow(sin(t / 0.5 * PI * 0.5), 0.65);
	return mix(b, b * 0.72, smoothstep(0.5, 1.0, t));
}

// Distance from the camera to whatever the depth buffer holds at uv (huge for sky).
vec3 scene_view_pos(vec2 uv, mat4 inv_proj) {
	float depth = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, depth, 1.0);
	if (abs(v.w) < 1e-7) {
		return vec3(0.0, 0.0, -1e5);
	}
	return v.xyz / v.w;
}

// Bright web of focused sunlight, drifting.
float caustics(vec2 p) {
	float t = wave_time;
	float a = texture(caustic_tex, p * 0.19 + wind_dir * t * 0.021).r;
	float b = texture(caustic_tex, p * 0.23 + vec2(-wind_dir.y, wind_dir.x) * t * 0.017 + vec2(0.37, 0.61)).r;
	return pow((a + b) * 0.5, 2.0) * 2.6;
}

void fragment() {
	if (lod > 0.5) {
		vec2 g = abs(v_world.xz - (lod < 1.5 ? near_center : mid_center));
		if (max(g.x, g.y) < (lod < 1.5 ? near_half : mid_half) - 1.0) {
			discard;
		}
	}
	vec3 bl = (boat_inv * vec4(v_world, 1.0)).xyz;
	float bt = bl.z / boat_size.z + 0.5;
	if (bt > 0.0 && bt < 1.0 && bl.y < boat_size.y && abs(bl.x) < boat_half(bt) - 0.03) {
		discard;
	}

	// Normal: waves plus two drifting ripple maps, weaker far away.
	vec2 uv = v_world.xz;
	vec2 across = vec2(-wind_dir.y, wind_dir.x);
	vec3 na = texture(detail_a, uv * 0.055 + wind_dir * wave_time * 0.014).xyz * 2.0 - 1.0;
	vec3 nb = texture(detail_b, uv * 0.16 + wind_dir * wave_time * 0.03 + across * wave_time * 0.007).xyz * 2.0 - 1.0;
	float near = 1.0 - smoothstep(60.0, 500.0, v_dist);
	float ripple = mix(0.12, 0.35 + storm * 0.15, near);
	vec3 n = normalize(v_normal + vec3(na.x + nb.x, 0.0, na.y + nb.y) * ripple);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 look = normalize(v_world - cam);
	// At grazing angles a ripple can face away from the eye: its mirror ray
	// would point into the sea and show up black. Tip it back.
	float facing = dot(n, -look);
	n = normalize(n + (-look) * max(0.12 - facing, 0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float cos_v = clamp(dot(n, -look), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - cos_v, 5.0);

	vec3 sig_a = mix(absorption, storm_absorption, storm);
	vec3 sig_s = mix(scattering, storm_scattering, storm);
	vec3 sig_t = sig_a + sig_s;

	// What lies below: refracted screen, re-checked so that things in front
	// of the water are not pulled in.
	float surf = length(VERTEX);
	vec2 ruv = SCREEN_UV + NORMAL.xy * refraction * near / max(1.0, surf * 0.08);
	vec3 sp = scene_view_pos(ruv, INV_PROJECTION_MATRIX);
	if (length(sp) < surf) {
		ruv = SCREEN_UV;
		sp = scene_view_pos(ruv, INV_PROJECTION_MATRIX);
	}
	float thick = clamp(length(sp) - surf, 0.0, 400.0);
	vec3 scene_world = (INV_VIEW_MATRIX * vec4(sp, 1.0)).xyz;
	float below = clamp(v_world.y - scene_world.y, 0.0, 400.0);
	vec3 behind = textureLod(screen_tex, ruv, storm * 2.5).rgb;
	vec3 transmitted = behind * exp(-sig_t * (thick + below));

	// Light scattered back out of the water: daylight from above, fading with
	// depth; an infinitely deep, uniform sea gives sig_s / (sig_t · 2).
	vec3 light_in = sun_light * max(sun_dir.y, 0.0) * 0.6 + ambient;
	vec3 glow = light_in * sig_s / (sig_t * 2.0) * (1.0 - exp(-sig_t * thick * 2.0)) * 0.5;

	// Sun shafts: march the refracted ray; at each point look up along the
	// (refracted) sun ray to the surface and see how much focused light the
	// caustic pattern sends down there.
	vec3 rd = refract(look, n, 1.0 / 1.33);
	vec3 sun_w = -refract(-sun_dir, vec3(0.0, 1.0, 0.0), 1.0 / 1.33);
	float reach = min(thick, 28.0) * near;
	vec3 shafts = vec3(0.0);
	if (reach > 0.1 && sun_w.y > 0.05) {
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		const int STEPS = 10;
		float step_len = reach / float(STEPS);
		for (int i = 0; i < STEPS; i++) {
			float t = (float(i) + jitter) * step_len;
			vec3 p = v_world + rd * t;
			float depth_here = max(v_world.y - p.y, 0.0);
			vec2 q = p.xz + sun_w.xz / sun_w.y * depth_here;
			float c = caustics(q) * smoothstep(0.0, 1.5, depth_here);
			shafts += exp(-sig_t * (t + depth_here / sun_w.y)) * c;
		}
		shafts *= step_len * sig_s * shaft_strength * sun_light * (1.0 - storm * 0.85);
	}

	// Something huge below (leviathan.gd): it blocks the light that would
	// otherwise come back up out of the deep. Where the refracted view ray
	// passes its depth, inside its outline, the water goes dark.
	if (shade_b.w > 0.001) {
		float down = (v_world.y + shade_b.z) / max(-rd.y, 0.08);
		vec2 q = (v_world + rd * down).xz - shade_a.xy;
		vec2 dir = shade_a.zw;
		float along = dot(q, dir) / (shade_b.x * 0.5);
		float side = dot(q, vec2(-dir.y, dir.x)) / (shade_b.y * 0.5);
		// Fuller toward the head, narrow toward the tail.
		side *= mix(1.0, 2.2, smoothstep(0.2, -1.0, along)); // + along = toward the head
		float e = along * along + side * side;
		float mask = (1.0 - smoothstep(0.25, 1.0, e)) * shade_b.w * (1.0 - storm * 0.5);
		glow *= 1.0 - mask * 0.85;
		shafts *= 1.0 - mask;
	}

	// Light through the thin tops of the waves, strongest looking toward the sun.
	float crest = clamp(v_height * 0.5 + 0.5, 0.0, 1.0);
	vec3 sun_flat = normalize(vec3(sun_dir.x, 0.0, sun_dir.z) + 0.0001);
	float toward_sun = pow(clamp(dot(look, sun_flat), 0.0, 1.0), 3.0);
	vec3 sss = crest_color * (toward_sun * 0.7 + 0.15) * pow(crest, 3.0) * (sun_light * 0.5 + ambient * 0.4) * (1.0 - storm * 0.6);

	// Foam: where the waves fold over; in a storm also sparse streaks along the wind.
	float fn = texture(foam_tex, uv * 0.11 + wind_dir * wave_time * 0.025).r;
	float fold = 1.0 - smoothstep(0.15, 0.62 + storm * 0.3, v_fold);
	float foam = clamp(fold * (0.35 + fn * 1.1), 0.0, 1.0);
	float streak = texture(foam_tex, vec2(dot(uv, wind_dir) * 0.018, dot(uv, across) * 0.09)).r;
	float patchy = texture(foam_tex, uv * 0.025 + vec2(0.3, 0.7)).r;
	foam += storm * smoothstep(0.8, 0.95, streak) * smoothstep(0.45, 0.75, patchy) * 0.45 * smoothstep(0.4, 0.9, crest);
	foam = clamp(foam, 0.0, 1.0) * mix(0.35, 1.0, near);

	vec3 water = (transmitted + glow + shafts + sss) * (1.0 - fresnel);
	ALBEDO = foam_color * foam * (1.0 - storm * 0.3);
	EMISSION = water * (1.0 - foam);
	// Smooth up close; further away the ripples are too small to see and
	// blur the sun's reflection instead.
	ROUGHNESS = mix(mix(0.12, 0.03 + storm * 0.08, near), 0.8, foam);
	SPECULAR = 0.35; // F0 = 0.02, water
	METALLIC = 0.0;
	ALPHA = 1.0;
}
