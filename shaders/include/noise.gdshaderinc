// Shared hash / noise helpers (no textures needed). Prefix fx_ to avoid clashes.

float fx_hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float fx_hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 fx_hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float fx_vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = fx_hash12(i);
	float b = fx_hash12(i + vec2(1.0, 0.0));
	float c = fx_hash12(i + vec2(0.0, 1.0));
	float d = fx_hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fx_vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = fx_hash13(i);
	float n100 = fx_hash13(i + vec3(1, 0, 0));
	float n010 = fx_hash13(i + vec3(0, 1, 0));
	float n110 = fx_hash13(i + vec3(1, 1, 0));
	float n001 = fx_hash13(i + vec3(0, 0, 1));
	float n101 = fx_hash13(i + vec3(1, 0, 1));
	float n011 = fx_hash13(i + vec3(0, 1, 1));
	float n111 = fx_hash13(i + vec3(1, 1, 1));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

float fx_fbm2(vec2 p, int octaves) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < octaves; i++) {
		sum += amp * fx_vnoise2(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		amp *= 0.5;
	}
	return sum;
}

float fx_fbm3(vec3 p, int octaves) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < octaves; i++) {
		sum += amp * fx_vnoise3(p);
		p = p * 2.03 + vec3(17.1, 9.7, 3.3);
		amp *= 0.5;
	}
	return sum;
}
