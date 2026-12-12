shader_type sky;
// Sky over the open sea: blue gradient, sun, and clouds drifting with the
// wind. `storm` closes them into a low, dark overcast; `flash` is lightning.

uniform vec3 zenith : source_color = vec3(0.12, 0.3, 0.62);
uniform vec3 horizon : source_color = vec3(0.64, 0.73, 0.8);
uniform vec3 storm_zenith : source_color = vec3(0.05, 0.055, 0.06);
uniform vec3 storm_horizon : source_color = vec3(0.11, 0.12, 0.13);
uniform vec3 below : source_color = vec3(0.03, 0.07, 0.1);
uniform float storm = 0.0;
uniform float flash = 0.0;
uniform float cloud_time = 0.0;
uniform vec2 wind = vec2(1.0, 0.0);
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(mix(horizon, zenith, pow(h, 0.45)), mix(storm_horizon, storm_zenith, pow(h, 0.6)), storm);

	// Sun: disk and glow, hidden by cloud.
	vec3 sun = LIGHT0_DIRECTION;
	float sd = dot(d, sun);
	vec3 sun_col = LIGHT0_COLOR * LIGHT0_ENERGY;
	float disk = smoothstep(0.99985, 0.99995, sd);
	float glow = pow(max(sd, 0.0), 300.0) * 0.6 + pow(max(sd, 0.0), 12.0) * 0.12;

	float cover = 0.0;
	if (d.y > 0.0) {
		// Clouds on a flat layer high above: thin near the horizon.
		vec2 uv = d.xz / (d.y + 0.06);
		uv += wind * cloud_time * (0.004 + storm * 0.01);
		float n = texture(cloud_noise, uv * 0.09).r * 0.65 + texture(cloud_noise, uv * 0.31 + vec2(0.37, 0.11)).r * 0.35;
		float coverage = mix(0.38, 1.05, storm);
		cover = smoothstep(1.0 - coverage, 1.0 - coverage + 0.28 - storm * 0.1, n);
		cover *= mix(smoothstep(0.0, 0.1, d.y), 1.0, storm);
		float dense = smoothstep(0.4, 1.0, n);
		vec3 lit = mix(vec3(1.0, 0.98, 0.95), vec3(0.14, 0.15, 0.16), storm);
		vec3 shade = mix(vec3(0.62, 0.67, 0.74), vec3(0.035, 0.04, 0.045), storm);
		vec3 cc = mix(lit, shade, dense * 0.8);
		cc += sun_col * pow(max(sd, 0.0), 8.0) * 0.25 * (1.0 - dense) * (1.0 - storm);
		col = mix(col, cc, cover);
	} else {
		col = mix(col, below * (1.0 - storm * 0.6), smoothstep(0.0, -0.08, d.y));
	}
	col += sun_col * (disk * 8.0 + glow) * (1.0 - cover) * (1.0 - storm) * step(0.0, d.y);
	col += vec3(0.75, 0.8, 1.0) * flash * (0.4 + cover);
	COLOR = col;
}
