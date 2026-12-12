shader_type spatial;
// The light of another world in an open doorway (Portal): a soft, slowly
// drifting glow, brightest low in the middle, fading at the edges of the
// frame. `open` (0..1) follows the door leaf.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.45, 0.62, 1.0, 1.0);
uniform float open = 0.0;
uniform float energy = 1.3;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV;
	float edge = smoothstep(0.0, 0.18, uv.x) * smoothstep(0.0, 0.18, 1.0 - uv.x)
		* smoothstep(0.0, 0.06, uv.y) * smoothstep(0.0, 0.04, 1.0 - uv.y);
	float t = TIME * 0.25;
	float n = noise(uv * vec2(3.0, 5.0) + vec2(t, -t * 1.7)) * 0.6
		+ noise(uv * vec2(7.0, 11.0) - vec2(t * 1.3, t * 2.2)) * 0.4;
	float core = 0.55 + 0.45 * smoothstep(1.0, 0.25, uv.y); // brighter toward the floor
	float a = edge * core * (0.65 + 0.7 * n) * open;
	ALBEDO = tint.rgb * energy * a;
}
