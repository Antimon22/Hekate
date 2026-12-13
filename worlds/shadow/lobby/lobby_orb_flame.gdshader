shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
// The flame inside the glass orb: a tall teardrop of fire on a quad that
// turns about its upright axis to face the camera. Its edge is torn by
// rising noise, tongues lick off the tip; white-hot in the core, then
// yellow, orange at the rim.

#include "res://shaders/include/noise.gdshaderinc"

uniform float fire = 1.0; // the flicker, set every frame
uniform float seed = 0.0;
uniform float strength = 3.0;
uniform float speed = 1.6; // how fast it licks and sways

void vertex() {
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 side = normalize(cross(up, INV_VIEW_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(side, 0.0), vec4(up, 0.0), vec4(cross(side, up), 0.0), MODEL_MATRIX[3]);
}

float fbm2(vec2 p) {
	return fx_vnoise2(p) * 0.55 + fx_vnoise2(p * 2.1 + 3.7) * 0.3 + fx_vnoise2(p * 4.3 + 7.1) * 0.15;
}

void fragment() {
	float t = TIME * speed + seed * 17.0;
	vec2 p = vec2(UV.x - 0.5, 1.0 - UV.y); // y: 0 at the foot, 1 at the tip
	// the whole flame sways, more towards the tip
	p.x += (fx_vnoise2(vec2(t * 1.3, seed)) - 0.5) * 0.32 * p.y * p.y + (fx_vnoise2(vec2(t * 4.1, seed + 5.0)) - 0.5) * 0.06 * p.y;
	// rising turbulence tears its edge
	float n = fbm2(vec2(p.x * 5.0 + seed, p.y * 3.5 - t * 3.2));
	float n2 = fbm2(vec2(p.x * 11.0 - seed, p.y * 7.0 - t * 5.5));
	float y = p.y + (n - 0.5) * 0.12;
	float width = 0.4 * pow(clamp(1.0 - y, 0.0, 1.0), 1.1) * sqrt(clamp(y / 0.16, 0.0, 1.0));
	float edge = abs(p.x + (n2 - 0.5) * 0.12 * p.y) / max(width, 0.001);
	edge += (n - 0.5) * 0.9 * p.y;
	float body = 1.0 - smoothstep(0.55, 1.0, edge);
	body *= smoothstep(0.0, 0.04, y) * (1.0 - smoothstep(0.82, 1.0, y));
	// tongues breaking off the tip
	body *= mix(1.0, smoothstep(0.3, 0.6, n2), smoothstep(0.45, 0.9, p.y));
	float heat = body * (1.0 - smoothstep(0.0, 0.7, edge)) * (1.0 - 0.7 * p.y);
	vec3 orange = vec3(1.0, 0.32, 0.04);
	vec3 yellow = vec3(1.0, 0.78, 0.25);
	vec3 white = vec3(1.0, 0.97, 0.88);
	vec3 col = mix(orange, yellow, smoothstep(0.0, 0.5, heat));
	col = mix(col, white, smoothstep(0.45, 0.85, heat));
	ALBEDO = col * body * (0.8 + 2.2 * heat) * strength * fire;
}
