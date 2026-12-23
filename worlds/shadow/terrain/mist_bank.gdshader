shader_type spatial;
// A bank of mist (mist_banks.gd): a wide soft card turned to the eye, its
// shape drifting noise. It thins where it meets the ground (no hard line) and
// round the eye, so you walk into it without seeing the card.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

#include "res://shaders/include/fx_common.gdshaderinc"
#include "res://shaders/include/noise.gdshaderinc"
#include "res://worlds/shadow/terrain/mist.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D wisps : filter_linear_mipmap, repeat_enable;
uniform float density = 0.5;
uniform float soft = 70.0; // m: how gently it meets the ground

varying float v_seed;
varying float v_strength;
varying vec3 v_world;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	v_seed = INSTANCE_CUSTOM.r;
	v_strength = INSTANCE_CUSTOM.g;
	// slowly to and fro along the wind
	at.xz += fx_wind_dir * sin(fx_time * 0.011 + v_seed * 40.0) * 90.0;
	at.y += sin(fx_time * 0.017 + v_seed * 23.0) * 8.0;
	vec3 to_eye = CAMERA_POSITION_WORLD - at;
	vec3 right = normalize(vec3(to_eye.z, 0.0, -to_eye.x) + vec3(0.0001, 0.0, 0.0));
	vec3 fwd = normalize(to_eye);
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), cross(fwd, right), 0.6)); // from above it lies down
	v_world = at + right * VERTEX.x * size.x + up * VERTEX.y * size.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(v_world, 1.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float t = fx_time * 0.0035;
	vec2 q = UV * vec2(1.0, 0.36) * 0.8 + vec2(v_seed * 7.3, v_seed * 3.1);
	float a = texture(wisps, q + vec2(t, 0.0)).r;
	float b = texture(wisps, q * 2.3 + vec2(-t * 1.7, t * 0.6)).r;
	float n = a * 0.65 + b * 0.35;
	float shape = 1.0 - smoothstep(0.15, 1.0, length(c * vec2(1.0, 1.05)) + (0.5 - n) * 0.9);
	float edge = (1.0 - smoothstep(0.7, 1.0, abs(c.x))) * (1.0 - smoothstep(0.7, 1.0, abs(c.y)));
	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);
	float back = raw <= 0.0 ? 1e6 : -behind.z / behind.w;
	float mine = -(VIEW_MATRIX * vec4(v_world, 1.0)).z;
	float meet = smoothstep(0.0, soft, back - mine);
	float dist = distance(CAMERA_POSITION_WORLD, v_world);
	float eye = smoothstep(50.0, 260.0, dist);
	ALBEDO = mist_color(normalize(v_world - CAMERA_POSITION_WORLD));
	ALPHA = shape * edge * meet * eye * density * v_strength * smoothstep(0.2, 0.65, n);
}
