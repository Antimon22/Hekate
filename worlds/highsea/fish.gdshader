shader_type spatial;
render_mode cull_disabled;
// A small silvery fish (mackerel-like): dark blue-green back with faint
// bars, silver belly; its tail beats, more toward the end. Lit from above
// by the drifting caustics (same pattern as the sea's shafts).

uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;
uniform float wave_time = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform vec3 sun_dir = vec3(0.43, 0.5, 0.75);
uniform float storm = 0.0;

varying vec3 v_world;
varying float v_up;

void vertex() {
	float t = UV.x; // 0 nose .. 1 tail tip
	float ph = float(INSTANCE_ID) * 1.73;
	float speed = 11.0 + fract(float(INSTANCE_ID) * 0.37) * 5.0;
	VERTEX.x += sin(TIME * speed + ph - VERTEX.z * 16.0) * 0.028 * (0.15 + t * t * 1.6);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}

float caustics(vec2 p) {
	float a = texture(caustic_tex, p * 0.19 + wind_dir * wave_time * 0.021).r;
	float b = texture(caustic_tex, p * 0.23 + vec2(-wind_dir.y, wind_dir.x) * wave_time * 0.017 + vec2(0.37, 0.61)).r;
	return pow((a + b) * 0.5, 2.0) * 2.6;
}

void fragment() {
	float back = smoothstep(-0.1, 0.45, v_up);
	float bars = smoothstep(0.3, 0.7, sin(UV.x * 38.0 + UV.y * 9.0) * 0.5 + 0.5) * back;
	vec3 belly = vec3(0.78, 0.82, 0.84);
	vec3 top = mix(vec3(0.05, 0.16, 0.2), vec3(0.02, 0.07, 0.09), bars);
	ALBEDO = mix(belly, top, back);
	METALLIC = mix(0.75, 0.2, back);
	ROUGHNESS = mix(0.25, 0.5, back);
	vec3 sun_w = -refract(-sun_dir, vec3(0.0, 1.0, 0.0), 1.0 / 1.33);
	vec2 q = v_world.xz + sun_w.xz / max(sun_w.y, 0.1) * max(-v_world.y, 0.0);
	EMISSION = ALBEDO * caustics(q) * clamp(v_up, 0.0, 1.0) * 0.35 * (1.0 - storm);
}
