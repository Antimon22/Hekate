shader_type spatial;
#include "../giant/motion.gdshaderinc"
// His veins on the walls (chunk_import.gd, _veins): wet skin over dark blood.
// Every heartbeat runs along them as a swelling, and they darken and flush.
// UV = round the vein, metres along it; UV2 = its radius, a number of its own.

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;

varying float beat;
varying vec3 at;

float thump(float t) {
	// lub-dub, then rest
	t = fract(t);
	float a = smoothstep(0.0, 0.07, t) * (1.0 - smoothstep(0.07, 0.26, t));
	float b = smoothstep(0.27, 0.34, t) * (1.0 - smoothstep(0.34, 0.56, t));
	return a + b * 0.55;
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// From his heart outward, so neighbours beat together and the wave travels.
	float far = distance(at, vec3(60.0, 30.0, 10.0));
	beat = thump(TIME * 0.78 - far * 0.055 - UV.y * 0.05);
	VERTEX += NORMAL * UV2.x * (beat * 0.3 - 0.06);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * giant_motion(at);
}

void fragment() {
	float one = UV2.y;
	float thin = 1.0 - smoothstep(0.03, 0.09, UV2.x);
	vec4 big = texture(noise_tex, vec2(UV.y * 0.11 + one * 7.0, UV.x * 0.5 + one));
	vec4 fine = texture(noise_tex, vec2(UV.y * 0.22 + one * 3.0, UV.x * 1.0));
	vec3 dark = mix(vec3(0.04, 0.004, 0.007), vec3(0.028, 0.006, 0.018), smoothstep(0.35, 0.65, big.r));
	vec3 flesh = vec3(0.105, 0.02, 0.018);
	vec3 col = mix(dark, flesh, smoothstep(0.4, 0.75, fine.g * 0.6 + big.b * 0.4) * 0.6);
	col = mix(col, vec3(0.06, 0.005, 0.006), thin * 0.6);
	// thin pale sinews lengthwise
	float line = smoothstep(0.78, 0.95, texture(noise_tex, vec2(UV.y * 0.05 + one, UV.x * 1.7)).a);
	col = mix(col, vec3(0.17, 0.075, 0.055), line * 0.3);
	col = mix(col, vec3(0.17, 0.008, 0.009), beat * 0.5);
	ALBEDO = col;
	float film = smoothstep(0.35, 0.6, big.g);
	ROUGHNESS = mix(0.46, 0.16, film);
	SPECULAR = 0.45;
	float e = 0.035;
	float hx = texture(noise_tex, vec2((UV.y + e) * 0.22 + one * 3.0, UV.x)).g - fine.g;
	float hy = texture(noise_tex, vec2(UV.y * 0.22 + one * 3.0, UV.x + e)).g - fine.g;
	NORMAL = normalize(NORMAL + (TANGENT * hy + BINORMAL * hx) * 0.9);
	BACKLIGHT = vec3(0.05, 0.003, 0.002);
	EMISSION = vec3(0.22, 0.006, 0.004) * beat * 0.06;
}
