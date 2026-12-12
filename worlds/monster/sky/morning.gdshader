shader_type sky;
// A bright early morning: clear blue above, peach along the horizon, the low
// sun with its halo and a few soft clouds.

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
	vec3 horizon = mix(vec3(0.80, 0.82, 0.90), vec3(1.0, 0.74, 0.50), pow(toward, 2.0));
	vec3 col = mix(horizon, vec3(0.42, 0.66, 0.95), pow(up, 0.45));
	col = mix(col, vec3(0.16, 0.38, 0.78), pow(up, 1.3));
	col += vec3(1.0, 0.72, 0.42) * (pow(toward, 12.0) * 0.45 + pow(toward, 250.0) * 1.1);
	if (d.y > 0.01) {
		vec2 p = d.xz / (d.y + 0.12) * 1.4 + vec2(TIME * 0.004, 0.0);
		float c = smoothstep(0.52, 0.85, fbm(p)) * smoothstep(0.01, 0.16, d.y);
		vec3 lit = mix(vec3(0.95, 0.95, 1.0), vec3(1.15, 0.88, 0.68), pow(toward, 3.0));
		col = mix(col, lit, c * 0.8);
	}
	col += vec3(1.0, 0.92, 0.75) * smoothstep(0.99975, 0.99988, dot(d, sun)) * 14.0;
	// Below the horizon: the pale haze over the sea of cloud.
	col = mix(col, vec3(0.74, 0.76, 0.84), smoothstep(0.0, -0.12, d.y));
	COLOR = col;
}
