shader_type spatial;
render_mode cull_back;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/fx_common.gdshaderinc"

uniform vec3 grass_color : source_color = vec3(0.13, 0.2, 0.09);
uniform vec3 dry_color : source_color = vec3(0.20, 0.19, 0.11);
uniform vec3 soil_color : source_color = vec3(0.085, 0.065, 0.05);
uniform float soil_slope = 0.22;
uniform vec3 path_color : source_color = vec3(0.42, 0.37, 0.28); // packed earth of the footpath (lighter than the grass, so it reads at night)

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

uniform vec3 thatch_color : source_color = vec3(0.1, 0.14, 0.06);
uniform vec3 moss_color : source_color = vec3(0.07, 0.14, 0.05);

// Stretched noise: fine fibres of dead grass lying in one local direction.
float thatch(vec2 p) {
	float a = fx_vnoise2(p * 0.4) * 6.283;
	vec2 d = vec2(cos(a), sin(a));
	vec2 q = vec2(dot(p, d), dot(p, vec2(-d.y, d.x)));
	return fx_vnoise2(q * vec2(2.0, 40.0)) * 0.6 + fx_vnoise2(q * vec2(4.0, 90.0) + 7.0) * 0.4;
}

void fragment() {
	vec2 p = world_pos.xz;
	float slope = 1.0 - world_normal.y;
	float large = fx_fbm2(p * 0.035, 4);
	float fine = fx_vnoise2(p * 1.3);
	float dist = distance(world_pos, CAMERA_POSITION_WORLD);
	// Detail fades with distance (it would only shimmer far away).
	float near = 1.0 - smoothstep(15.0, 40.0, dist);

	vec3 c = mix(grass_color, dry_color, smoothstep(0.42, 0.72, large));
	// Ground layer under the grass: a mat of thatch, moss in damp hollows, bare soil specks.
	float th = thatch(p);
	float moss = smoothstep(0.5, 0.7, fx_fbm2(p * 0.4 + 31.0, 3)) * (1.0 - smoothstep(0.5, 0.7, large));
	float bare = smoothstep(0.62, 0.72, fx_vnoise2(p * 2.7 + 5.0));
	vec3 ground = mix(thatch_color * (0.55 + 0.75 * th), moss_color * (0.8 + 0.4 * fine), moss);
	ground = mix(ground, soil_color, bare * 0.25);
	c = mix(c, ground, 0.85 * near);
	c = mix(c, soil_color, smoothstep(soil_slope - 0.08, soil_slope + 0.1, slope + (fine - 0.5) * 0.12));
	// Footpath (FootPath): packed earth, ragged at the edges.
	float path_d = fx_path_dist(p) + (fx_vnoise2(p * 0.8 + 3.0) - 0.5) * 0.45 + (fine - 0.5) * 0.15;
	float tread = 1.0 - smoothstep(0.9, 1.45, path_d);
	c = mix(c, path_color * (0.8 + 0.4 * fx_vnoise2(p * 4.0 + 9.0)), tread);
	c *= 0.8 + 0.4 * fine;
	ALBEDO = c;
	ROUGHNESS = mix(mix(0.95, 0.7, moss * near), 0.75, tread); // trodden earth has a faint sheen
	SPECULAR = 0.25;
	// Fibres catch a little light: bump the normal across them.
	vec2 eps = vec2(0.01, 0.0);
	vec2 grad = vec2(thatch(p + eps.xy) - th, thatch(p + eps.yx) - th) * near * (1.0 - tread);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(grad.x, 0.0, grad.y, 0.0)).xyz * 0.6);
}