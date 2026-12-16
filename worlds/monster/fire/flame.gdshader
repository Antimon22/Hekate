shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// A torch flame: a card that turns round its upright axis to the eye; tongues
// of fire climb it, torn off and flickering, hot and pale inside.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying float one;

void vertex() {
	one = INSTANCE_CUSTOM.r;
	vec3 mid = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - mid;
	vec3 side = normalize(vec3(to.z, 0.0, -to.x) + vec3(1e-4));
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	float sway = sin(TIME * 3.1 + one * 40.0) * 0.05 + sin(TIME * 7.7 + one * 17.0) * 0.025;
	float h = 1.0 - UV.y;
	vec3 w = mid + side * (VERTEX.x * size.x + sway * h * h * size.y) + vec3(0.0, h * size.y, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	float h = 1.0 - UV.y;
	float t = TIME * 0.75 + one * 13.0;
	float a = texture(noise_tex, vec2(UV.x * 0.22 + one, h * 0.16 - t * 0.33)).g;
	float b = texture(noise_tex, vec2(UV.x * 0.45 - one, h * 0.3 - t * 0.6)).g;
	float x = (UV.x - 0.5) * 2.0 + (a - 0.5) * 1.5 * h;
	float wide = 0.62 * pow(max(h + 0.02, 0.0), 0.35) * pow(max(1.0 - h, 0.0), 0.75) * 1.5;
	float body = 1.0 - abs(x) / max(wide, 0.01);
	float fire = body + (b - 0.55) * 2.6 * smoothstep(0.1, 1.0, h);
	fire *= smoothstep(0.0, 0.06, h);
	float k = smoothstep(0.0, 0.5, fire);
	float hot = smoothstep(0.35, 1.0, fire) * (1.0 - h * 0.7);
	vec3 c = mix(vec3(1.0, 0.14, 0.01), vec3(1.0, 0.4, 0.06), smoothstep(0.1, 0.6, fire));
	c = mix(c, vec3(1.0, 0.7, 0.28), hot);
	ALBEDO = c * (1.2 + 1.8 * hot);
	ALPHA = k * (1.0 - smoothstep(0.75, 1.0, h));
}
