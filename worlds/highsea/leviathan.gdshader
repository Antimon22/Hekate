shader_type spatial;
// The great body under the boat: dark slate skin, paler and blotched below,
// slow up-and-down beats of the tail (whales swim with horizontal flukes).
// Fades in and out with `presence` (dithered, so it stays solid).
render_mode cull_disabled;

uniform float length = 44.0;
uniform float presence = 1.0;

varying float v_u;
varying vec3 v_local;

void vertex() {
	float t = UV.x;
	float beat = sin(TIME * 0.9 - t * 4.0);
	VERTEX.y += beat * 1.6 * smoothstep(0.45, 1.0, t);
	VERTEX.y += sin(TIME * 0.9 + 1.2) * 0.4 * (1.0 - t);
	v_u = t;
	v_local = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// Dither out as it fades in and out of view.
	float d = hash(floor(FRAGCOORD.xy));
	if (d > presence) {
		discard;
	}
	float under = smoothstep(0.5, -0.6, v_local.y);
	float blotch = sin(v_local.x * 1.3) * sin(v_local.z * 0.7 + v_local.x) * 0.5 + 0.5;
	vec3 back = vec3(0.035, 0.05, 0.06);
	vec3 belly = mix(vec3(0.1, 0.12, 0.12), vec3(0.16, 0.18, 0.17), blotch);
	ALBEDO = mix(back, belly, under * 0.7);
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
}
