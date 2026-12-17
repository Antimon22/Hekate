// The bound one is alive: his chest rises and falls (giant_life.gd sets it; only
// the drawing moves). His hand: hand.gdshaderinc.
uniform float breath = 0.0; // 0 out .. 1 in

vec3 giant_motion(vec3 w) {
	vec3 off = vec3(0.0);
	// Chest: strongest in the middle, nothing on the ground under his back,
	// nothing on the arm where the city stands.
	float k = (1.0 - smoothstep(22.0, 72.0, distance(w.xz, vec2(62.0, 12.0))))
		* smoothstep(8.0, 34.0, w.y) * smoothstep(-42.0, -14.0, w.z);
	off.y += breath * 1.5 * k;
	off.xz += normalize(w.xz - vec2(62.0, 12.0) + vec2(1e-3)) * breath * 0.45 * k;
	return off;
}
