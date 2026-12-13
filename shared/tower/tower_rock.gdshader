shader_type spatial;
// Weathered cut stone for the tower's arches, pillars, wall and fire bowl:
// world-space (triplanar) grain and pitting, a tint of its own per block,
// streaks of damp running down, moss settling on the faces that look up.

#include "res://shaders/include/noise.gdshaderinc"

uniform vec3 stone_a : source_color = vec3(0.31, 0.305, 0.29);
uniform vec3 stone_b : source_color = vec3(0.22, 0.22, 0.235);
uniform vec3 moss_dark : source_color = vec3(0.09, 0.13, 0.035);
uniform vec3 moss_light : source_color = vec3(0.24, 0.32, 0.08);
uniform float moss_amount = 1.0;
uniform float grain_scale = 1.0;
uniform float bump = 1.0;

varying vec3 wpos;
varying vec3 wnrm;
varying float block;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	block = fx_hash13(floor(MODEL_MATRIX[3].xyz * 7.0) + COLOR.r * 97.0);
}

float fbm3(vec3 p) {
	float s = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * fx_vnoise3(p);
		p = p * 2.07 + vec3(5.3, 1.7, 9.1);
		a *= 0.5;
	}
	return s;
}

float rock_h(vec3 p) {
	float g = fbm3(p * 3.0 * grain_scale);
	float pit = smoothstep(0.7, 0.82, fx_vnoise3(p * 18.0 * grain_scale));
	return g * 0.6 - pit * 0.1 + fx_vnoise3(p * 40.0) * 0.08;
}

void fragment() {
	vec3 n = normalize(wnrm);
	// bump from the noise gradient, projected onto the surface
	float e = 0.01;
	float h = rock_h(wpos);
	vec3 grad = vec3(rock_h(wpos + vec3(e, 0, 0)) - h, rock_h(wpos + vec3(0, e, 0)) - h, rock_h(wpos + vec3(0, 0, e)) - h) / e;
	grad -= n * dot(grad, n);
	vec3 nw = normalize(n - grad * 0.012 * bump);

	vec3 base = mix(stone_a, stone_b, block);
	base *= 0.8 + 0.45 * fbm3(wpos * 0.9 + block * 10.0);
	base *= 0.85 + 0.3 * h;
	// damp streaks running down the sides
	float streak = fbm3(vec3(wpos.x * 4.0, wpos.y * 0.4, wpos.z * 4.0));
	base *= mix(1.0, 0.72, smoothstep(0.5, 0.75, streak) * (1.0 - abs(n.y)));
	// lichen dots, pale
	float lich = smoothstep(0.8, 0.86, fx_vnoise3(wpos * 9.0 + 3.0)) * fx_vnoise3(wpos * 40.0);
	base = mix(base, vec3(0.38, 0.39, 0.33), lich * 0.15);

	// moss on what faces up, plus a little where it is shaded and damp
	float up = smoothstep(0.25, 0.85, n.y);
	float mp = fbm3(wpos * 1.3 + 7.0);
	float fuzz = fx_vnoise3(wpos * 14.0);
	float moss = smoothstep(0.6, 0.72, mp + up * 0.32 + (fuzz - 0.5) * 0.14) * moss_amount;
	moss *= smoothstep(-0.6, 0.0, n.y); // none on the undersides
	vec3 mc = mix(moss_dark, moss_light, fbm3(wpos * 8.0));

	ALBEDO = mix(base, mc, moss);
	ROUGHNESS = mix(0.9, 1.0, moss);
	vec3 fz = vec3(fuzz, fx_vnoise3(wpos * 14.0 + 4.0), fx_vnoise3(wpos * 14.0 + 8.0)) - 0.5;
	nw = normalize(mix(nw, normalize(n + fz * 0.8), moss * 0.6));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	AO = mix(1.0, 0.8, moss);
}
