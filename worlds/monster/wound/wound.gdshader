shader_type spatial;
#include "res://worlds/monster/giant/surface.gdshaderinc"
// The torn flesh around the guts (tools/make_wound.py): strands of muscle,
// yellowish fat and skins between them, blood in every hollow and running down.
// COLOR: r out on the rim, g how hollow, b lumps.

uniform sampler2D relief_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 rest;
varying vec3 wnrm;

void vertex() {
	rest = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Blurred levels of the noise: its grain made the flesh look like felt.
vec4 tri4(vec3 q, vec3 w) {
	return texture(noise_tex, q.zy, 2.5) * w.x + texture(noise_tex, q.xz, 2.5) * w.y + texture(noise_tex, q.xy, 2.5) * w.z;
}

// Fibres: the noise drawn out long, down the wound. `size` metres across.
float fibres(vec3 p, vec3 w, float size) {
	vec2 k = vec2(0.09, 0.009) / size;
	p.xz += sin(p.y * 0.35 + p.zx * 0.2) * 0.35; // not ruler-straight
	return textureLod(noise_tex, p.zy * k, 1.5).r * w.x + textureLod(noise_tex, p.xz * k * vec2(1.0, 4.0), 1.5).r * w.y
		+ textureLod(noise_tex, p.xy * k, 1.5).r * w.z;
}

float strands(vec3 p, vec3 w, out float tone) {
	tone = smoothstep(0.3, 0.7, fibres(p, w, 2.2));
	return smoothstep(0.25, 0.75, fibres(p, w, 0.9) * 0.6 + tone * 0.4);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 w = tri_weights(n);
	vec4 big = tri4(rest / 23.0, w);
	vec4 small = tri4(rest / 8.0, w);
	float tone;
	float none;
	float h = strands(rest, w, tone); // 0 in the furrows .. 1
	float e = 0.06;
	float near = 1.0 - smoothstep(35.0, 110.0, length(VERTEX)); // fine strands would flicker far off
	vec3 slope = vec3(strands(rest + vec3(e, 0.0, 0.0), w, none), strands(rest + vec3(0.0, e, 0.0), w, none),
		strands(rest + vec3(0.0, 0.0, e), w, none)) - h;
	slope = clamp(slope / e, -4.0, 4.0) * 0.07 * near;

	vec3 col = mix(vec3(0.075, 0.003, 0.004), vec3(0.2, 0.032, 0.026), tone * 0.6 + small.r * 0.4);
	col *= mix(1.0, 0.55 + 0.5 * h, near) * mix(1.1, 0.6, smoothstep(0.4, 0.75, COLOR.g));
	// Fat and skins: only here and there.
	float fat = smoothstep(0.62, 0.74, big.g * 0.5 + small.b * 0.5) * (1.0 - COLOR.g * 0.5);
	col = mix(col, vec3(0.34, 0.13, 0.06) * (0.7 + 0.5 * small.g), fat * 0.5);
	float skin = smoothstep(0.6, 0.7, big.b * 0.6 + small.r * 0.4);
	col = mix(col, vec3(0.2, 0.035, 0.035), skin * 0.45);
	col = mix(col, vec3(0.1, 0.006, 0.02), smoothstep(0.88, 0.97, small.a) * 0.7); // vessels

	// Pale sinew on the backs of the ridges.
	float ridge = smoothstep(0.42, 0.2, COLOR.g);
	col = mix(col, vec3(0.2, 0.05, 0.036), ridge * smoothstep(0.4, 0.95, tone) * (0.2 + 0.35 * h));

	// Blood: in the hollows, under overhangs, along the rim, and in runs down.
	vec3 q = rest * vec3(0.5, 0.06, 0.5);
	float runs = texture(noise_tex, vec2(q.x + q.z * 0.7, q.y)).r * 0.6 + texture(noise_tex, vec2(q.x * 2.3 + q.z * 1.9, q.y * 1.7)).g * 0.4;
	float wet = smoothstep(0.3, 0.56, (COLOR.g - 0.5) * 1.1 + runs * 0.62 + max(-n.y, 0.0) * 0.25 + COLOR.r * 0.35 + small.g * 0.2);
	col = mix(col, mix(vec3(0.1, 0.0014, 0.0016), vec3(0.035, 0.0006, 0.001), smoothstep(0.5, 0.9, wet * runs + COLOR.g * 0.4)), wet * 0.85);

	vec3 fold = tri_bend(relief_n, rest / 6.0, w) * 0.22 * (1.0 - wet * 0.6);
	vec3 bent = normalize(n + fold - slope * (1.0 - wet * 0.55) * (1.0 - fat * 0.7));
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	ALBEDO = col * 0.55;
	ROUGHNESS = mix(0.4, 0.16, wet);
	SPECULAR = mix(0.22, 0.4, wet) * smoothstep(-0.75, 0.15, n.y) * mix(1.0, 0.25, smoothstep(0.45, 0.8, COLOR.g));
	AO = clamp(1.35 - COLOR.g * 0.8, 0.0, 1.0) * mix(1.0, 0.65 + 0.35 * h, near);
	AO_LIGHT_AFFECT = 0.5;
	// The wound lies in the shade of his own body: light that has gone through
	// the flesh keeps it from turning black.
	EMISSION = col * vec3(0.34, 0.16, 0.16);
	BACKLIGHT = col * vec3(0.16, 0.04, 0.03);
}
