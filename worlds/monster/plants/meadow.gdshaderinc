// Where the plants stand: the mountain's own heights (one texel per 4 m, the
// same two triangles per cell as its mesh) and how much may grow there.
uniform sampler2D ground_map : filter_nearest, repeat_disable; // r height, g growth
uniform sampler2D earth_map : filter_linear, repeat_disable; // the swell of the earth, 1 m per texel
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float cell = 4.0;
uniform float half_size = 480.0;

vec2 ground_at(vec2 xz) {
	ivec2 last = textureSize(ground_map, 0) - 2;
	vec2 g = (xz + half_size) / cell;
	// Never read beside the map: what comes back there is undefined.
	if (any(lessThan(g, vec2(0.0))) || any(greaterThanEqual(g, vec2(last + 1)))) {
		return vec2(-300.0, 0.0);
	}
	ivec2 i = ivec2(floor(g));
	vec2 f = fract(g);
	vec2 swell = vec2(textureLod(earth_map, (xz + 240.5) / 481.0, 0.0).r * 2.55, 0.0);
	vec2 a = texelFetch(ground_map, i, 0).rg;
	vec2 b = texelFetch(ground_map, i + ivec2(1, 0), 0).rg;
	vec2 c = texelFetch(ground_map, i + ivec2(0, 1), 0).rg;
	vec2 d = texelFetch(ground_map, i + ivec2(1, 1), 0).rg;
	if (f.x + f.y <= 1.0) {
		return swell + a + (b - a) * f.x + (c - a) * f.y;
	}
	return swell + d + (c - d) * (1.0 - f.x) + (b - d) * (1.0 - f.y);
}

float lot(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
