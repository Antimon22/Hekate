// What all the blood shares: deep dark red where it is thick, clear red where it
// is a thin film, and a smooth surface that mirrors the sky a little. The sky is
// worked out here: the real one, unshadowed, turned the blood pink in the streets.

const vec3 BLOOD_THICK = vec3(0.042, 0.0008, 0.0014); // linear
const vec3 BLOOD_THIN = vec3(0.13, 0.0022, 0.0022);

// Slope of a slow swell that drifts along `dir` (world x/z): two copies that fade
// into each other, so it can flow for ever. World positions: pieces that lie over
// each other show the same.
vec3 drift(sampler2D tex, vec2 p, vec2 dir, float t) { // xy slope, z height
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 2; i++) {
		float u = fract(t * 0.22 + 0.5 * float(i));
		float w = 1.0 - abs(u * 2.0 - 1.0);
		vec2 q = p - dir * (u - 0.5) * 4.5 + float(i) * vec2(3.7, 1.9);
		float e = 0.12;
		// A blurred level of the noise: thick liquid has no small waves.
		float a = textureLod(tex, q * 0.2, 3.2).r;
		float b = textureLod(tex, (q + vec2(e, 0.0)) * 0.2, 3.2).r;
		float c = textureLod(tex, (q + vec2(0.0, e)) * 0.2, 3.2).r;
		sum += vec3((b - a) / e, (c - a) / e, a) * w;
	}
	return sum;
}

// n, v: in the world, v toward the eye.
vec3 blood_mirror(vec3 n, vec3 v) {
	vec3 r = reflect(-v, n);
	// The sky stands brighter on one side: that shows how the surface bends.
	float light = smoothstep(0.15, 0.9, r.y) * (0.35 + 0.65 * smoothstep(-0.35, 0.45, r.x * 0.8 + r.z * 0.6));
	vec3 sky = mix(vec3(0.030, 0.022, 0.020), vec3(0.62, 0.58, 0.57), light);
	float f = 0.045 + 0.6 * pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 5.0);
	return sky * f * 0.6;
}
