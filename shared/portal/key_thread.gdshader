shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// A glowing thread round the HomeKey's key: UV.x runs along it. A pulse
// of light travels along the thread, white-hot at its head, trailing off
// in orange; the whole thread turns slowly round the key's shaft (Z).

uniform vec4 warm : source_color = vec4(1.0, 0.62, 0.3, 1.0);
uniform float speed = 0.7;   // pulses per second (sign = direction)
uniform float offset = 0.0;
uniform float spin = 1.0;    // radians per second round the shaft
uniform float energy = 3.0;

void vertex() {
	float a = TIME * spin;
	VERTEX.xy = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
}

void fragment() {
	float u = speed > 0.0 ? UV.x : 1.0 - UV.x;
	float head = fract(TIME * abs(speed) + offset) * 1.6 - 0.3;
	float d = head - u; // > 0: behind the head
	float tail = d >= 0.0 ? exp(-d * 3.5) : exp(d * 60.0);
	float hot = d >= 0.0 ? exp(-d * 25.0) : exp(d * 60.0);
	float ends = smoothstep(0.0, 0.08, UV.x) * smoothstep(1.0, 0.92, UV.x);
	vec3 c = mix(warm.rgb, vec3(1.0, 0.97, 0.9), hot);
	ALBEDO = c * (tail * energy + 0.035) * ends;
}
