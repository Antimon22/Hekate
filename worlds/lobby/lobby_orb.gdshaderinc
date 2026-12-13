// The glass orb over the middle of the lobby: panes of white, slightly milky
// glass in lead, laid out as irregular cells on the sphere (Voronoi of
// jittered Fibonacci points, in the orb's own space, so they turn with it).
// The fire inside has dulled it a little: a faint brownish haze, most up top where the smoke
// gathers and along the lead. The panes glow warm from the flame behind.
// Used by lobby_orb_back (far side, drawn first) and lobby_orb_front.

#include "res://shaders/include/noise.gdshaderinc"

uniform float fire = 1.0; // the fire's flicker, set every frame
uniform float cells = 60.0;

varying vec3 opos; // on the glass, turning with it
varying vec3 wdir; // the same point seen from the middle, not turning

float orb_hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

vec3 orb_point(float i) {
	float y = 1.0 - (i + 0.5) / cells * 2.0;
	float r = sqrt(max(1.0 - y * y, 0.0));
	float a = i * 2.39996323 + (orb_hash(i) - 0.5) * 0.9;
	y += (orb_hash(i + 7.0) - 0.5) * 1.2 / cells;
	return normalize(vec3(cos(a) * r, y, sin(a) * r));
}

void vertex() {
	opos = VERTEX;
	wdir = normalize(mat3(MODEL_MATRIX) * VERTEX);
}

// x: distance to the lead, y: cell index.
vec2 orb_cell(vec3 n) {
	float d1 = 9.0, d2 = 9.0, id = 0.0;
	for (float i = 0.0; i < cells; i += 1.0) {
		float d = distance(n, orb_point(i));
		if (d < d1) {
			d2 = d1;
			d1 = d;
			id = i;
		} else if (d < d2) {
			d2 = d;
		}
	}
	return vec2(d2 - d1, id);
}

// The flame's light on the glass, moving as it flickers: brightest low down.
float orb_flicker(vec3 w, float t) {
	vec3 p = w * 1.8;
	p.y -= t * 1.4;
	float n = fx_vnoise3(p) * 0.6 + fx_vnoise3(p * 2.3 + vec3(t * 0.4, 0.0, 0.0)) * 0.4;
	return (0.35 + 0.65 * n) * (0.45 + 0.55 * smoothstep(0.9, -0.5, w.y));
}

void orb_glass(vec3 n, bool back, float t, out vec3 albedo, out vec3 emission, out float alpha,
		out float rough, out float metal) {
	vec2 c = orb_cell(n);
	float wob = fx_vnoise2(n.xz * 9.0 + n.y * 5.0) * 0.012;
	float lead = 1.0 - smoothstep(0.022, 0.034, c.x + wob);
	// each pane a little different: clearer or milkier, whiter or more cream
	float milk = 0.15 + 0.3 * orb_hash(c.y + 11.0) + 0.1 * fx_vnoise2(n.xy * 16.0 + c.y);
	vec3 white = mix(vec3(0.97, 0.97, 0.95), vec3(0.98, 0.92, 0.8), orb_hash(c.y + 5.0) * 0.7);
	// soot: only a soft brownish haze, thickest at the top (no dark specks)
	float sn = fx_vnoise3(n * 2.2) * 0.7 + fx_vnoise3(n * 5.0 + 3.1) * 0.3;
	float soot = smoothstep(0.35, 1.0, sn + 0.4 * smoothstep(0.0, 1.0, n.y));
	soot *= 0.4;
	vec3 warm = vec3(1.0, 0.62, 0.28);
	float f = orb_flicker(normalize(wdir), t) * fire;
	albedo = mix(mix(white * 0.7, vec3(0.42, 0.36, 0.3), soot), vec3(0.03, 0.028, 0.025), lead);
	emission = warm * white * f * (0.25 + 0.9 * milk) * (1.0 - 0.4 * soot) * (back ? 0.5 : 1.0) * (1.0 - lead);
	alpha = mix(mix(back ? 0.15 : 0.18, 0.5, milk) + soot * 0.2, 1.0, lead);
	alpha = min(alpha, 1.0);
	rough = mix(mix(0.05, 0.3, milk), 0.6, max(lead, soot));
	metal = lead * 0.5;
}
