shader_type spatial;
#include "motion.gdshaderinc"
// The city's stones, beams, tiles, plaster and iron. Each block knows its sides
// (chunk_import.gd, _mark_blocks), so every one gets
// - its own piece of a scanned texture (Poly Haven, CC0), turned and toned a
//   little differently: colour, normal, and AO / roughness / height (arh);
// - rounded, chipped, worn edges and a dark joint around it;
// - depth up close: the texture is sunk in by its height (parallax);
// - weather: streaks of dirt down the walls, damp patches that shine, moss that
//   starts in the joints and hollows and closes over what faces up.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arh_tex : filter_linear_mipmap_anisotropic, repeat_enable; // AO, roughness, height
uniform sampler2D moss_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable; // four kinds of noise
uniform float tile = 2.0;          // metres per texture
uniform vec3 tint : source_color = vec3(1.0);
uniform float grey = 0.0;          // 1 = the scan's own colour taken out
uniform float variation = 0.3;     // how much the tone differs from block to block
uniform float moss_amount = 0.5;
uniform float metal = 0.0;
uniform float relief = 0.03;       // metres from the hollows to the tops
uniform float edge = 0.06;         // metres of rounding at the edges
uniform bool turn = true;          // may the texture lie either way (stone yes, wood no)
uniform float damp = 0.5;
uniform float bump = 1.2;

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 side;
varying flat vec3 id;

void vertex() {
	VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	side = CUSTOM0;
	id = COLOR.rgb;
}

void fragment() {
	vec3 T = normalize(TANGENT);
	vec3 B = normalize(BINORMAL);
	vec3 N = normalize(NORMAL);
	vec3 n = normalize(wnrm);
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(9.0, 16.0, dist);

	// This block's piece of the texture.
	vec2 p = side.xy;
	bool turned = turn && id.y > 0.5;
	vec2 base = p / tile;
	vec2 eye = vec2(dot(VIEW, T), dot(VIEW, B));
	if (turned) {
		base = vec2(base.y, -base.x);
		eye = vec2(eye.y, -eye.x);
	}
	base += id.xy * vec2(7.31, 3.77) + floor(n * 1.5 + 0.5).xz * 0.37;
	vec2 ddx = dFdx(base);
	vec2 ddy = dFdy(base);
	vec2 uv = base;
	float h;
	if (near > 0.0 && relief > 0.0) {
		// Parallax: follow the eye's ray down until it is under the surface.
		float steps = mix(10.0, 5.0, abs(dot(VIEW, N)));
		vec2 step_uv = -eye / max(abs(dot(VIEW, N)), 0.25) * relief * near / tile / steps;
		float level = 1.0;
		h = textureGrad(arh_tex, uv, ddx, ddy).b;
		float before = h;
		for (int i = 0; i < 10 && h < level; i++) {
			before = h;
			uv += step_uv;
			level -= 1.0 / steps;
			h = textureGrad(arh_tex, uv, ddx, ddy).b;
		}
		float over = h - level;
		float under = level + 1.0 / steps - before;
		uv -= step_uv * clamp(over / max(over + under, 1e-3), 0.0, 1.0);
	}
	vec3 arh = textureGrad(arh_tex, uv, ddx, ddy).rgb;
	h = arh.b;
	vec3 col = textureGrad(albedo_tex, uv, ddx, ddy).rgb;
	// Far off, the scan's light and dark would only be unrest.
	col = mix(col, textureLod(albedo_tex, uv, 7.0).rgb, 0.6 * smoothstep(25.0, 110.0, dist));
	vec2 nt = (textureGrad(normal_tex, uv, ddx, ddy).xy * 2.0 - 1.0) * bump;
	if (turned) {
		nt = vec2(-nt.y, nt.x);
	}

	// Noise: broad patches, and fine ones.
	vec2 wall = abs(n.y) > 0.6 ? wpos.xz : vec2(wpos.x * 0.8 + wpos.z * 0.8, wpos.y);
	vec4 broad = texture(noise_tex, wall / 37.0);
	vec4 fine = texture(noise_tex, wall / 5.3);

	// Rounded and chipped edges: the normal leans outward near them.
	vec2 to_edge = side.zw - abs(p);
	float round_ = min(edge * (0.6 + 0.9 * id.x), min(side.z, side.w) * 0.45);
	to_edge += (h - 0.5 + (fine.g - 0.5) * 1.5) * round_ * 0.9; // wobbles, chips
	float px = max(length(fwidth(p)), 1e-4);
	float seen = clamp(round_ / px, 0.0, 1.0); // too far away to be drawn
	vec2 lean = (1.0 - smoothstep(vec2(0.0), vec2(round_), to_edge)) * seen;
	nt += sign(p) * lean * 0.95;
	float rim = max(lean.x, lean.y);
	float joint = 1.0 - smoothstep(0.0, round_ * 0.35, min(to_edge.x, to_edge.y));
	joint *= seen;

	// Tone: each block its own, worn bright on the edges, dark in the joints.
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(col, vec3(lum) * vec3(1.02, 1.0, 0.95), grey) * tint;
	col *= 1.0 + (id.x - 0.5) * 2.0 * variation;
	col *= mix(vec3(1.0), vec3(1.05, 1.0, 0.94), step(0.6, id.y) * step(0.01, variation));
	col *= 1.0 + rim * 0.22 * (1.0 - joint);
	col *= mix(0.6, 1.0, smoothstep(0.15, 0.85, arh.r)) * (0.72 + 0.4 * smoothstep(0.1, 0.6, h));
	col *= 1.0 - joint * 0.6;
	// Streaks of dirt running down the walls.
	float steep = 1.0 - smoothstep(0.3, 0.7, abs(n.y));
	float streak = texture(noise_tex, vec2((wpos.x + wpos.z) / 17.0, wpos.y / 70.0)).g;
	col *= 1.0 - steep * 0.35 * smoothstep(0.45, 0.8, streak);

	// Damp: darker, and smooth enough to catch the sun; deepest in the hollows.
	float up = smoothstep(0.35, 0.85, n.y);
	float wet = damp * smoothstep(0.5, 0.72, broad.r + (0.5 - h) * 0.25 + steep * (streak - 0.5) * 0.6);
	float rough = mix(arh.g, 0.95, rim * 0.3);
	col *= 1.0 - wet * 0.42;
	rough = mix(rough, 0.28 + 0.3 * h, wet);
	nt *= 1.0 - wet * up * 0.4 * (1.0 - h);

	// Moss: it starts in the joints and hollows and closes over the tops.
	float want = up * 0.62 + (1.0 - up) * steep * smoothstep(0.45, 0.8, streak) * 0.4 + rim * 0.2 + joint * 0.2;
	want = want * moss_amount + (broad.g - 0.5) * 0.9 + (broad.b - 0.5) * 0.25 + (0.5 - h) * 0.3 + (fine.b - 0.5) * 0.25;
	want -= 0.3 * step(n.y, -0.5);
	float m = smoothstep(0.28, 0.42, want) * step(0.01, moss_amount);
	vec2 mp = wall / 1.1;
	vec3 moss = texture(moss_tex, mp).rgb;
	float ml = dot(moss, vec3(0.3, 0.6, 0.1));
	moss = mix(vec3(0.035, 0.05, 0.012), vec3(0.17, 0.19, 0.05), smoothstep(0.08, 0.5, ml)) * (0.7 + 0.6 * fine.r);
	float thick = smoothstep(0.28, 0.75, want);
	col = mix(col, moss * mix(0.65, 1.1, thick), m);
	// At its edge the cushion bulges.
	vec2 mn = (texture(moss_n, mp).xy * 2.0 - 1.0) * 1.4;
	nt = mix(nt, mn + nt * 0.35, m);
	rough = mix(rough, 0.93, m);

	ALBEDO = col;
	NORMAL = normalize(T * nt.x + B * nt.y + N);
	AO = mix(1.0, arh.r, 0.7) * (1.0 - joint * 0.5);
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = metal * (1.0 - m) * smoothstep(0.75, 0.45, arh.g);
	// What leans down sees the ground, not the sky: no bright rims there.
	float below = smoothstep(0.05, 0.55, -n.y);
	SPECULAR = mix(0.45, 0.2, m) * (1.0 - below);
	AO *= 1.0 - 0.6 * below;
	AO_LIGHT_AFFECT = mix(0.4, 0.8, below);
}
