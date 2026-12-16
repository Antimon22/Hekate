shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;
#include "meadow.gdshaderinc"
// Tufts of grass. A tile of them is drawn again and again around the player
// (meadow.gd); here each tuft finds its ground, its size and its colour.
// UV.y: 0 at the root, 1 at the tip. UV2: the blade's root within the tuft.

uniform float reach = 60.0;       // gone beyond this
uniform float begin = 0.0;        // and before this (the far, coarser kind)
uniform float height = 1.0;
global uniform vec3 fx_player_pos;

varying float tip;
varying float tone;
varying float dry;

void vertex() {
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 g = ground_at(root.xz);
	float r = lot(floor(root.xz * 10.0));
	float patches = textureLod(noise_tex, root.xz / 41.0, 0.0).r * 0.6 + textureLod(noise_tex, root.xz / 13.0, 0.0).g * 0.4;
	float far_ = distance(root.xz, CAMERA_POSITION_WORLD.xz);
	float grown = g.y * smoothstep(0.3, 0.5, patches + r * 0.12);
	grown *= 1.0 - smoothstep(reach * 0.65, reach, far_ + r * reach * 0.2);
	grown *= step(begin, far_ + r * 6.0);
	float tall = height * grown * mix(0.45, 1.35, r) * mix(0.6, 1.25, smoothstep(0.4, 0.7, patches));
	VERTEX *= vec3(mix(0.7, 1.0, grown), tall, mix(0.7, 1.0, grown));
	if (grown < 0.08) {
		VERTEX = vec3(0.0, -200.0, 0.0);
	}
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w.y += ground_at(w.xz).x - 0.03;
	float bend = UV.y * UV.y * tall;
	// Wind in slow gusts across the meadow, and a flutter.
	float gust = textureLod(noise_tex, w.xz / 60.0 - vec2(TIME * 0.035, TIME * 0.02), 0.0).r;
	w.xz += vec2(0.8, 0.5) * bend * (gust - 0.35) * 0.9;
	w.x += sin(TIME * 2.3 + w.x * 1.7 + w.z * 2.1) * 0.05 * bend;
	// Whoever walks through pushes it aside.
	vec2 off = w.xz - fx_player_pos.xz;
	float push = (1.0 - smoothstep(0.2, 1.1, length(off))) * step(abs(w.y - fx_player_pos.y), 1.6);
	w.xz += normalize(off + vec2(1e-3)) * push * bend * 0.8;
	w.y -= push * bend * 0.45;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz * 0.45 + vec3(0.0, 1.0, 0.0)));
	tip = UV.y;
	tone = r;
	dry = smoothstep(0.5, 0.8, textureLod(noise_tex, root.zx / 29.0, 0.0).g * 0.75 + r * 0.3);
}

void fragment() {
	vec3 low = vec3(0.014, 0.019, 0.005);
	vec3 high = mix(vec3(0.1, 0.13, 0.03), vec3(0.19, 0.16, 0.06), dry) * (0.7 + 0.6 * tone);
	ALBEDO = mix(low, high, smoothstep(0.0, 0.9, tip));
	AO = smoothstep(-0.1, 0.6, tip);
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = 0.6;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * 0.9;
}
