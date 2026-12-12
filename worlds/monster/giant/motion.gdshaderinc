// The bound one is alive: his chest rises and falls, the shackled hand closes
// now and then. giant_life.gd sets both values; only the drawing moves.
uniform float breath = 0.0; // 0 out .. 1 in
uniform float grip = 0.0;   // 0 open .. 1 closed

vec3 giant_motion(vec3 w) {
	vec3 off = vec3(0.0);
	// Chest: strongest in the middle, nothing on the ground under his back,
	// nothing on the arm where the city stands.
	float k = (1.0 - smoothstep(22.0, 72.0, distance(w.xz, vec2(62.0, 12.0))))
		* smoothstep(8.0, 34.0, w.y) * smoothstep(-42.0, -14.0, w.z);
	off.y += breath * 1.5 * k;
	off.xz += normalize(w.xz - vec2(62.0, 12.0) + vec2(1e-3)) * breath * 0.45 * k;
	// Hand: the fingers, beyond the palm, turn up and back toward its middle.
	const vec3 PALM = vec3(-147.0, 29.0, -16.0);
	float in_hand = (1.0 - smoothstep(-146.0, -134.0, w.x)) * (1.0 - smoothstep(42.0, 54.0, distance(w, vec3(-160.0, 38.0, -14.0))));
	if (in_hand > 0.0) {
		vec2 from = w.xz - PALM.xz;
		float r = length(from);
		vec2 dir = from / max(r, 0.001);
		float s = max(r - 9.0, 0.0);
		float t = w.y - PALM.y;
		float a = grip * 0.62 * smoothstep(-2.0, 22.0, s + max(t, 0.0) * 0.8) * in_hand;
		float s2 = s * cos(a) - max(t, 0.0) * sin(a);
		float t2 = s * sin(a) + max(t, 0.0) * cos(a);
		off.xz += dir * (s2 - s);
		off.y += t2 - max(t, 0.0);
	}
	return off;
}
