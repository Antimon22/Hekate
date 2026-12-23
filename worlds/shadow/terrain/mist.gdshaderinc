// The mist round the mountains, for all that stands in it (the ground:
// horizon.gdshader, the rocks: rock.gdshader) and for its banks
// (mist_bank.gdshader), so they are all one colour.
// Needs fx_common.gdshaderinc and noise.gdshaderinc.

// How it glows: the haze's own colour, brighter toward the moon, red under a meteor.
vec3 mist_color(vec3 view_dir) {
	float toward = pow(max(dot(view_dir, fx_moon_dir), 0.0), 2.0);
	vec3 c = vec3(0.0212, 0.0395, 0.0953) * (1.0 + 1.6 * toward); // linear of the haze's blue, a little paler
	return mix(c, vec3(0.2, 0.012, 0.006), clamp(fx_meteor.w, 0.0, 1.0) * 0.8);
}

// How much of it lies between the eye and a point of the ground dist away:
// wisps drifting between about 90 and 460 m, only out round the mountains.
float mist_amount(vec3 p, float dist, float out_from) {
	vec2 q = p.xz * 0.0031 + vec2(fx_time * 0.004, fx_time * 0.0023);
	float n = fx_fbm2(q, 3) / 0.875;
	float top = 300.0 + 220.0 * (n - 0.5);
	float band = smoothstep(60.0, 150.0, p.y) * (1.0 - smoothstep(top, top + 190.0, p.y));
	float wisps = smoothstep(0.34, 0.72, n);
	float beyond = smoothstep(out_from, out_from + 350.0, length(p.xz));
	return (1.0 - exp(-max(dist - 12.0, 0.0) * 0.0042)) * band * wisps * beyond * 0.62;
}
