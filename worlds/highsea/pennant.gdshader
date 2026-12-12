shader_type spatial;
// The pennant at the masthead: a strip of cloth along +X that flutters in
// the wind. strength 0 = a breath (it droops), 1 = gale (straight, snapping).
render_mode cull_disabled;

uniform vec3 color : source_color = vec3(0.5, 0.07, 0.05);
uniform float strength = 0.3;

void vertex() {
	float x = UV.x; // 0 at the mast, 1 at the tip
	float speed = 5.0 + strength * 16.0;
	float wave = sin(x * (5.0 + strength * 4.0) - TIME * speed) + 0.4 * sin(x * 13.0 - TIME * speed * 1.7);
	VERTEX.z += wave * x * (0.05 + 0.07 * strength);
	VERTEX.y -= x * x * 0.35 * (1.0 - strength); // droops when the wind drops
	VERTEX.x *= 1.0 - 0.15 * (1.0 - strength);
	VERTEX.y += (UV.y - 0.5) * 0.0;
}

void fragment() {
	// Swallow-tailed end.
	if (UV.x > 0.82 && abs(UV.y - 0.5) < (UV.x - 0.82) * 1.4) {
		discard;
	}
	ALBEDO = color * (0.8 + 0.2 * sin(UV.x * 40.0));
	ROUGHNESS = 0.9;
	BACKLIGHT = color * 0.6;
}
