shader_type sky;
// Late low sun: deep blue above, gold along the horizon, the sun with its
// halo and heaps of soft cloud, gold toward the sun.

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += noise(p) * a;
		p = p * 2.07 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 sun = LIGHT0_DIRECTION;
	float toward = max(dot(d, sun), 0.0);
	vec3 horizon = mix(vec3(0.74, 0.66, 0.64), vec3(1.0, 0.7, 0.44), pow(toward, 1.6));
	vec3 col = mix(horizon, vec3(0.36, 0.5, 0.74), pow(up, 0.35));
	col = mix(col, vec3(0.16, 0.28, 0.56), pow(up, 1.2));
	col += vec3(1.0, 0.66, 0.34) * (pow(toward, 10.0) * 0.6 + pow(toward, 250.0) * 1.2);
	if (d.y > 0.005) {
		// Heaps of evening cloud: grey-violet bodies, gold where the sun gets at
		// them (the side toward it, and all of them near it).
		vec2 p = d.xz / (d.y + 0.1) * 1.2 + vec2(TIME * 0.004, 0.0);
		float f = fbm(p);
		float c = smoothstep(0.4, 0.62, f) * smoothstep(0.005, 0.12, d.y);
		vec2 to_sun = normalize(sun.xz + vec2(1e-4)) * 0.08;
		float lit_side = clamp((f - fbm(p + to_sun)) * 6.0 + 0.35, 0.0, 1.0);
		vec3 body = mix(vec3(0.42, 0.42, 0.5), vec3(0.7, 0.55, 0.5), pow(toward, 2.0));
		vec3 lit = mix(vec3(0.95, 0.86, 0.8), vec3(1.3, 0.9, 0.6), pow(toward, 2.0));
		vec3 cloud = mix(body, lit, lit_side);
		col = mix(col, cloud, c * 0.92);
	}
	col += vec3(1.0, 0.9, 0.7) * smoothstep(0.99975, 0.99988, dot(d, sun)) * 14.0;
	// Below the horizon: the haze over the sea of cloud.
	col = mix(col, vec3(0.62, 0.55, 0.54), smoothstep(0.0, -0.12, d.y));
	COLOR = col;
}
