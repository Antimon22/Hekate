shader_type spatial;
// Firefly lantern glow: a camera-facing, additive soft dot per MultiMesh
// instance. COLOR.rgb = tint, COLOR.a = brightness; INSTANCE_CUSTOM.x = radius (m).
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float min_pixel_angle = 0.003; // radians: stays a visible dot far away

varying vec4 v_col;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float dist = length(center - cam);
	float r = max(INSTANCE_CUSTOM.x, dist * min_pixel_angle);
	// Spread the same light over a bigger dot when it is clamped, so far
	// fireflies don't get brighter in total.
	float spread = INSTANCE_CUSTOM.x / r;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = center + (right * VERTEX.x + up * VERTEX.y) * 2.0 * r;
	// Pull slightly toward the camera so the dot is not hidden inside the body.
	world += normalize(cam - center) * min(r, 0.012);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	v_col = vec4(COLOR.rgb, COLOR.a * mix(spread, 1.0, 0.18));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d2 = dot(p, p);
	float core = exp(-d2 * 28.0) * 3.0;
	float halo = exp(-d2 * 4.5) * 0.35 * (1.0 - smoothstep(0.7, 1.0, d2));
	ALBEDO = v_col.rgb * (core + halo) * v_col.a;
}
