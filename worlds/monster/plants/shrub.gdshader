shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;
#include "meadow.gdshaderinc"
// Low broad-leaved plants that cover the ground in thickets and hang over the
// rims of the cliffs: cards with a photographed sprig, dark and waxy.

uniform sampler2D leaf : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float reach = 170.0;
uniform float begin = 0.0;
uniform float size = 1.0;

varying float tone;
varying float up;

void vertex() {
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 g = ground_at(root.xz);
	float r = lot(floor(root.xz * 10.0));
	float patches = textureLod(noise_tex, root.xz / 67.0 + 0.3, 0.0).r * 0.7 + textureLod(noise_tex, root.xz / 19.0, 0.0).g * 0.3;
	float far_ = distance(root.xz, CAMERA_POSITION_WORLD.xz);
	// The thickets stand back from where you arrive.
	float free = smoothstep(10.0, 22.0, distance(root.xz, vec2(-58.0, -9.0)));
	float rim = smoothstep(-0.4, -3.0, g.x) * step(-60.0, g.x); // over the rims they always grow
	float grown = max(g.y, rim * 0.9) * smoothstep(0.38, 0.5, patches + rim * 0.12 + r * 0.1) * free;
	grown *= 1.0 - smoothstep(reach * 0.75, reach, far_ + r * reach * 0.15);
	grown *= step(begin, far_ + r * 15.0);
	up = clamp(VERTEX.y, 0.0, 1.0);
	VERTEX *= grown * size * mix(0.55, 1.5, r * r);
	if (grown < 0.1) {
		VERTEX = vec3(0.0, -300.0, 0.0);
	}
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w.y += mix(g.x, ground_at(w.xz).x, 0.7);
	w.x += sin(TIME * 1.4 + w.x * 0.9 + w.z * 1.3) * 0.04 * up;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	NORMAL = normalize(NORMAL * 0.6 + vec3(0.0, 0.7, 0.0));
	tone = r;
}

void fragment() {
	vec4 t = texture(leaf, UV);
	ALPHA = t.a * (1.0 + max(textureQueryLod(leaf, UV).y, 0.0) * 0.25);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	float g = dot(t.rgb, vec3(0.3, 0.59, 0.11));
	vec3 c = mix(vec3(0.02, 0.035, 0.008), vec3(0.2, 0.25, 0.06), smoothstep(0.02, 0.6, g));
	c = mix(c, c * vec3(1.6, 1.1, 0.6), smoothstep(0.75, 1.0, tone));
	ALBEDO = c * (0.7 + 0.6 * fract(tone * 7.3));
	AO = 0.35 + 0.65 * up;
	AO_LIGHT_AFFECT = 0.6;
	ROUGHNESS = 0.55;
	SPECULAR = 0.14;
	BACKLIGHT = c * 0.6;
}
