// A texture laid on from three sides (world space), colour and normal.
// The normal comes back in world space, bent around the surface's own.
vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(6.0));
	return w / (w.x + w.y + w.z);
}

vec3 tri_rgb(sampler2D t, vec3 q, vec3 w) {
	return texture(t, q.zy).rgb * w.x + texture(t, q.xz).rgb * w.y + texture(t, q.xy).rgb * w.z;
}

vec3 tri_bend(sampler2D t, vec3 q, vec3 w) {
	vec2 a = texture(t, q.zy).xy * 2.0 - 1.0;
	vec2 b = texture(t, q.xz).xy * 2.0 - 1.0;
	vec2 c = texture(t, q.xy).xy * 2.0 - 1.0;
	return vec3(0.0, a.y, a.x) * w.x + vec3(b.x, 0.0, b.y) * w.y + vec3(c.x, c.y, 0.0) * w.z;
}
