shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// A shred of mist: a card that turns to the eye, torn by drifting noise, thin
// where it meets rock and when you come close, warm toward the sun.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 sun_dir = vec3(0.72, 0.24, 0.63);

varying vec3 one;

void vertex() {
	one = INSTANCE_CUSTOM.rgb;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 mid = MODEL_MATRIX[3].xyz + vec3(sin(TIME * 0.013 + one.x * 6.3), 0.0, cos(TIME * 0.011 + one.y * 6.3)) * 18.0;
	vec4 v = VIEW_MATRIX * vec4(mid, 1.0);
	v.xy += VERTEX.xy * size;
	POSITION = PROJECTION_MATRIX * v;
	VERTEX = v.xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = texture(noise_tex, UV * vec2(0.5, 0.3) + one.xy + vec2(TIME * 0.0025, 0.0)).r;
	float b = texture(noise_tex, UV * vec2(0.8, 0.5) + one.yz - vec2(TIME * 0.004, TIME * 0.001)).g;
	float body = smoothstep(0.32, 0.72, a * 0.65 + b * 0.35) * smoothstep(1.0, 0.25, length(p));
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 hit = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float behind = -hit.z / hit.w + VERTEX.z;
	body *= smoothstep(0.0, 22.0, behind) * smoothstep(8.0, 45.0, -VERTEX.z);
	vec3 eye = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	float toward = pow(max(dot(eye, normalize(sun_dir)), 0.0), 3.0);
	ALBEDO = mix(vec3(0.5, 0.48, 0.5), vec3(0.95, 0.72, 0.5), toward) * (0.75 + 0.4 * (1.0 - UV.y));
	ALPHA = body * 0.85;
}
