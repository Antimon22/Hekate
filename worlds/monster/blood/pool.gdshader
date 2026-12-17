shader_type spatial;
// Blood that stands. UV2.x: radius in metres, UV2.y: what it is:
//  0  laid onto stone where a stream lands: frays and dissolves towards the rim
//  1  a puddle in its bowl in the earth
//  2  a pond: UV.x = how deep it is (m), the shore comes from the ground
//  3  a spring in a channel: it wells up in the middle
//  4  spilled over steps (spill.gd): UV.x = how much blood is left, UV.y = 1 where
//     it hangs down a front; COLOR.rg = way from where the stream lands, / 8 m + 0.5
//  5  a drop that stuck
// UV (0, 1, 3): -1..1 from the middle. Near the player it carries the waves.
render_mode cull_disabled, specular_schlick_ggx, ambient_light_disabled;

#include "ripple.gdshaderinc"
#include "wet.gdshaderinc"

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;

varying vec3 wpos;
varying vec2 away;

float well(float r, float seed) { // height of the welling middle
	float pulse = 0.75 + 0.25 * sin(TIME * 2.1 + seed) + 0.12 * sin(TIME * 5.3 + seed * 2.0);
	return 0.15 * pulse * exp(-r * r * 9.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float r = length(UV);
	away = (COLOR.rg - 0.5) * 8.0;
	if (UV2.y > 3.5) {
		VERTEX.y += ripple_h(wpos.xz) * 0.09 * ripple_fade(wpos) * (1.0 - UV.y) * smoothstep(0.1, 0.5, UV.x) * (1.0 - step(4.5, UV2.y));
	} else if (UV2.y > 2.5) {
		VERTEX.y += well(r, floor(wpos.x * 0.2));
	} else if (UV2.y > 1.5) {
		VERTEX.y += ripple_h(wpos.xz) * 0.13 * ripple_fade(wpos);
	} else {
		float ring = sin(r * UV2.x * 4.0 - TIME * 3.2) * (1.0 - smoothstep(0.05, 0.6, r));
		VERTEX.y += ring * 0.015 + ripple_h(wpos.xz) * 0.13 * ripple_fade(wpos) * (1.0 - smoothstep(0.3, 0.95, r));
	}
}

void fragment() {
	float r = length(UV);
	float fade = ripple_fade(wpos);
	vec3 d = drift(noise, wpos.xz, vec2(0.12, 0.07), TIME * 0.35);
	vec2 slope = d.xy * 0.3 + ripple_slope(wpos.xz) * 0.9 * fade;
	float thick = 1.0;
	vec3 up = vec3(0.0, 1.0, 0.0);
	if (UV2.y > 4.5) {
		up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		slope = vec2(0.0);
		thick = smoothstep(0.25, 0.8, UV.x);
	} else if (UV2.y > 3.5) {
		up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float side = wpos.x * 0.83 + wpos.z * 0.56 + (wpos.x - wpos.z) * 0.35;
		// On the flat it frays; down a front it runs in strands.
		float flat_ = texture(noise, wpos.xz * 0.27 + vec2(TIME * 0.006, TIME * 0.004)).r;
		float run = texture(noise, vec2(side * 0.75, wpos.y * 0.05 + TIME * 0.045)).r;
		float left = UV.x * 1.5 - mix(flat_, run, UV.y) * 0.95;
		left = max(left, 1.0 - smoothstep(0.25, 0.75, length(away)) - UV.y);
		if (left <= 0.0) {
			discard;
		}
		thick = smoothstep(0.0, 0.3, left);
		float d0 = length(away);
		vec2 o = away / max(d0, 0.05);
		slope -= o * cos(d0 * 11.0 - TIME * 7.0) * 0.22 * smoothstep(0.1, 0.3, d0) * (1.0 - smoothstep(0.4, 1.3, d0)) * (1.0 - UV.y);
		// Rounded where it ends.
		float e = 0.03;
		slope += vec2(texture(noise, (wpos.xz + vec2(e, 0.0)) * 0.27).r - flat_, texture(noise, (wpos.xz + vec2(0.0, e)) * 0.27).r - flat_) / e * 0.25 * (1.0 - thick);
		float w0 = textureLod(noise, vec2(side * 0.75, wpos.y * 0.05 + TIME * 0.045), 2.5).r;
		float w1 = textureLod(noise, vec2(side * 0.75 + e, wpos.y * 0.05 + TIME * 0.045), 2.5).r;
		slope += vec2(0.8, 0.5) * (w1 - w0) / e * 0.14 * UV.y;
	} else if (UV2.y > 2.5) {
		if (r > 0.97) {
			discard;
		}
		vec2 o = UV / max(r, 0.001);
		float seed = floor(wpos.x * 0.2);
		float e = 0.03;
		slope += o * (well(r + e, seed) - well(r, seed)) / (e * UV2.x);
		slope -= o * cos(r * 15.0 - TIME * 4.5) * 0.10 * (1.0 - smoothstep(0.3, 0.95, r)) * smoothstep(0.1, 0.3, r);
	} else if (UV2.y > 1.5) {
		thick = smoothstep(0.0, 0.16, UV.x);
	} else {
		float m = texture(noise, wpos.xz * 0.09).r;
		float left;
		if (UV2.y > 0.5) { // the earth makes the rim
			left = 1.0 - smoothstep(0.9, 1.05, r + (m - 0.5) * 0.2);
		} else { // holes grow outward and drift: the blood is used up
			float hole = texture(noise, wpos.xz * 0.3 + vec2(TIME * 0.012, TIME * 0.008)).r;
			float keep = 1.0 - smoothstep(0.45, 1.0, r + (m - 0.5) * 0.7);
			left = keep <= 0.02 ? -1.0 : keep + 0.25 - hole;
		}
		if (left <= 0.0) {
			discard;
		}
		thick = smoothstep(0.0, 0.3, left);
		slope -= UV / max(r, 0.001) * cos(r * UV2.x * 4.0 - TIME * 3.2) * (1.0 - smoothstep(0.05, 0.7, r)) * 0.10;
	}
	vec3 wn = normalize(up + vec3(-slope.x, 0.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	vec3 col = mix(BLOOD_THIN * 0.75, BLOOD_THICK, thick);
	col += BLOOD_THIN * smoothstep(0.1, 0.6, ripple_h(wpos.xz) * fade) * 0.5; // crests let light through
	ALBEDO = col;
	ROUGHNESS = mix(0.25, 0.09, thick);
	SPECULAR = 0.45;
	CLEARCOAT = 0.3 * thick;
	CLEARCOAT_ROUGHNESS = 0.04;
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	EMISSION = col * 0.25 + blood_mirror(wn, v) * mix(0.4, 1.0, thick);
}
