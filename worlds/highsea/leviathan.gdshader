shader_type spatial;
// The leviathan's wet hide. Three parts (head, front, back) have a colour
// and a normal map of their own; over both lie fine scales that repeat
// along the body (UV2 = metres round it, metres along it), so the skin
// stays sharp right beside the boat. Fades in and out with `presence`
// (dithered, so it stays solid and the see-through sea shows it).
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
// rg = slope, b = height, a = tone of each scale
uniform sampler2D scales_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float presence = 1.0;
uniform float scale_size = 1.7; // metres the pattern covers (15 scales)
uniform float relief = 0.45;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	if (hash(floor(FRAGCOORD.xy)) > presence) {
		discard;
	}
	vec3 c = texture(albedo_tex, UV).rgb;
	vec4 big = texture(scales_tex, UV2 / scale_size);
	// A second, finer layer, turned, for pores and wrinkles on the scales.
	vec4 small = texture(scales_tex, vec2(UV2.y, -UV2.x) / (scale_size * 0.23) + 0.37);

	// Normal map, then the scales' slope laid on it in view space.
	vec3 nt = texture(normal_tex, UV).xyz * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * nt.x + BINORMAL * nt.y + NORMAL * max(nt.z, 0.05));
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	vec2 ux = dFdx(UV2);
	vec2 uy = dFdy(UV2);
	float det = ux.x * uy.y - ux.y * uy.x;
	// Fins and spines squeeze or stretch UV2: there the pattern fades out.
	float fits = abs(det) / max(length(cross(px, py)), 1e-12);
	float face = smoothstep(2.5, 7.5, UV2.y); // finer on the head
	float w = smoothstep(0.3, 0.75, fits) * (1.0 - smoothstep(1.8, 3.5, fits)) * mix(0.35, 1.0, face);
	vec2 slope = ((big.rg * 2.0 - 1.0) + (small.rg * 2.0 - 1.0) * 0.4) * relief * w;
	if (abs(det) > 1e-12) {
		vec3 tu = normalize((px * uy.y - py * ux.y) * sign(det) + 1e-9);
		vec3 tv = normalize((py * ux.x - px * uy.x) * sign(det) + 1e-9);
		n = normalize(n - tu * slope.x - tv * slope.y);
	}
	NORMAL = n;

	float moss = smoothstep(0.0, 0.08, c.g - max(c.r, c.b));
	float h = big.b * 0.75 + small.b * 0.25;
	h = mix(0.8, h, w);
	vec3 skin = c * mix(0.5, 1.2, h) * mix(1.0, mix(0.85, 1.15, big.a), w);
	ALBEDO = mix(skin, c * mix(0.7, 1.0, h), moss) * 1.2;
	ROUGHNESS = mix(mix(0.62, 0.36, h), 0.8, moss);
	SPECULAR = 0.5;
	AO = mix(0.65, 1.0, h);
	AO_LIGHT_AFFECT = 0.3;
}
