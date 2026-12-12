shader_type spatial;
// Particles drifting in the water (plankton, "marine snow"): tiny specks in
// a box that wraps around the camera, always a few metres under the
// surface. They give the water depth when you look into it.
render_mode unshaded, skip_vertex_transform, cull_disabled;

uniform float box = 26.0;
uniform float top = -1.6; // below this (and the troughs of a calm sea)
uniform float depth = 13.0;
uniform float wave_time = 0.0;
uniform float fade = 1.0; // 0 hides them (storm: the sea is churned up, troughs reach down)

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	origin.xz += vec2(sin(wave_time * 0.05 + origin.y), cos(wave_time * 0.04 + origin.x)) * 0.6;
	vec3 p;
	p.xz = cam.xz + mod(origin.xz - cam.xz + box * 0.5, box) - box * 0.5;
	p.y = top - mod(origin.y + wave_time * 0.03, depth);
	vec3 local = mat3(MODEL_MATRIX) * VERTEX * fade;
	VERTEX = (VIEW_MATRIX * vec4(p + local, 1.0)).xyz;
}

void fragment() {
	ALBEDO = vec3(0.55, 0.62, 0.6);
}
