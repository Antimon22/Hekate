shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;
// The sea of cloud: a flat sheet that looks like heaped cloud tops. Heights come
// from three sizes of noise (banks, heaps, puffs); their slope gives the normal,
// so the sun lights the heaps and the cliffs' shadows fall on them. Hollows are
// darker, edges toward the sun glow, and where the sheet meets rock it fades.
// Up close the ray is marched down through the heaps (parallax), so they hide
// each other and cast shadows into the hollows.

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D cells : repeat_enable, filter_linear_mipmap; // Worley: round heaps
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 top_color : source_color = vec3(0.56, 0.53, 0.52);
uniform vec3 hollow_color : source_color = vec3(0.26, 0.26, 0.32);
uniform float relief = 80.0;   // metres from the hollows to the tops (as the light sees it)
uniform float cover = 1.0;     // 1 = closed sheet, less = holes
uniform float soft = 30.0;     // metres over which it fades into rock
uniform float drift = 1.0;
uniform vec3 haze_color : source_color = vec3(0.6, 0.52, 0.5);
uniform vec3 sun_dir = vec3(0.72, 0.24, 0.63); // toward the sun (as look.gd SUN_DIR)

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float heap(vec2 p) {
	vec2 w = vec2(TIME * 0.0012, TIME * 0.0005) * drift;
	float bank = texture(noise, p / 2200.0 + w).r;
	// Round heaps: one minus the distance to the nearest cell centre, domed.
	float big = sqrt(clamp(1.0 - texture(cells, p / 950.0 + vec2(0.37, 0.11) + w * 2.0).r, 0.0, 1.0));
	float puff = sqrt(clamp(1.0 - texture(cells, p / 280.0 + vec2(0.71, 0.53) + w * 3.0).r, 0.0, 1.0));
	return smoothstep(0.2, 0.85, smoothstep(0.15, 0.8, bank) * 0.45 + big * 0.43 + puff * 0.12);
}

void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD;
	float dist = length(wp - cam);
	vec3 d = normalize(wp - cam);
	vec3 p = wp;
	float h = heap(p.xz);
	// March down through the layer of heaps (the sheet is its top): where the
	// ray first goes under the surface is what you see. Near only: far away
	// the heaps are too small on screen to need it.
	float near = 1.0 - smoothstep(1200.0, 2500.0, dist);
	if (near > 0.0 && d.y < -0.01) {
		float len = min(relief / -d.y, 900.0);
		float dt = len / 28.0;
		float t = 0.0;
		float prev = 0.0;
		for (int i = 0; i < 28; i++) {
			vec3 q = wp + d * t;
			float hq = heap(q.xz);
			if (q.y <= wp.y - relief * (1.0 - hq)) {
				// Refine between the last step above and this one.
				float a = prev;
				float b = t;
				for (int k = 0; k < 4; k++) {
					float m = (a + b) * 0.5;
					vec3 r = wp + d * m;
					if (r.y <= wp.y - relief * (1.0 - heap(r.xz))) b = m; else a = m;
				}
				t = b;
				break;
			}
			prev = t;
			t += dt;
		}
		p = wp + d * t * near;
		h = heap(p.xz);
	}
	float e = max(2.5, dist * 0.004); // step for the slope: wider far away (no shimmer)
	float hx = heap(p.xz + vec2(e, 0.0));
	float hz = heap(p.xz + vec2(0.0, e));
	vec3 n = normalize(vec3(-(hx - h) * relief / e, 1.0, -(hz - h) * relief / e));
	// Far away the heaps flatten into a smooth floor to the horizon.
	n = normalize(mix(n, vec3(0.0, 1.0, 0.0), smoothstep(2000.0, 7000.0, dist)));
	// Shadow of the heaps toward the sun.
	float lit = 1.0;
	if (near > 0.0) {
		float y = wp.y - relief * (1.0 - h);
		for (int i = 1; i <= 6; i++) {
			vec3 q = vec3(p.x, y, p.z) + sun_dir * float(i) * relief * 0.35;
			float top = wp.y - relief * (1.0 - heap(q.xz));
			lit = min(lit, clamp(1.0 - (top - q.y) / (relief * 0.15), 0.0, 1.0));
		}
		lit = mix(1.0, lit, near);
	}
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
	ALBEDO = mix(hollow_color, top_color, smoothstep(0.1, 0.9, h)) * mix(0.4, 1.0, lit);
	// Far off the heaps soften into the warm haze over the sea of cloud.
	float far_ = smoothstep(500.0, 5000.0, dist);
	ALBEDO = mix(ALBEDO, haze_color, far_ * 0.55);
	ROUGHNESS = 1.0;
	BACKLIGHT = vec3(0.22, 0.17, 0.13) * lit; // light through the thin edges
	RIM = 0.25;
	RIM_TINT = 0.8;
	AO = mix(0.35, 1.0, smoothstep(0.1, 0.7, h));
	AO_LIGHT_AFFECT = 0.4;
	float a = smoothstep(0.32 - cover * 0.3, 0.5 - cover * 0.3, h);
	// Fade where the sheet goes into rock, so no hard line shows.
	float z = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float behind = -v.z / v.w - (-VERTEX.z);
	a *= clamp(behind / soft, 0.0, 1.0);
	ALPHA = a;
}
