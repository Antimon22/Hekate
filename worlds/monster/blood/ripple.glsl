#[compute]
#version 450
// One step of a damped wave equation on a height field: the blood near the
// player. Thick liquid: waves lose strength fast and small ones are smoothed.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, r32f) uniform restrict readonly image2D now_tex;
layout(set = 0, binding = 1, r32f) uniform restrict readonly image2D before_tex;
layout(set = 0, binding = 2, r32f) uniform restrict writeonly image2D next_tex;
layout(set = 0, binding = 3, std430) restrict readonly buffer Stamps { vec4 stamp[64]; }; // x, y (texels), radius, push

layout(push_constant, std430) uniform P {
	ivec2 shift_now;    // the window moved by this many texels since now_tex
	ivec2 shift_before;
	int stamps;
	float damping;
	float smoothing;
	float pad;
} p;

float read_now(ivec2 c) {
	ivec2 s = imageSize(now_tex);
	if (c.x < 0 || c.y < 0 || c.x >= s.x || c.y >= s.y) return 0.0;
	return imageLoad(now_tex, c).r;
}

void main() {
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	ivec2 s = imageSize(now_tex);
	if (c.x >= s.x || c.y >= s.y) return;
	ivec2 n = c + p.shift_now;
	ivec2 b = c + p.shift_before;
	float h = read_now(n);
	float around = (read_now(n + ivec2(1, 0)) + read_now(n - ivec2(1, 0))
		+ read_now(n + ivec2(0, 1)) + read_now(n - ivec2(0, 1))) * 0.25;
	float old = (b.x < 0 || b.y < 0 || b.x >= s.x || b.y >= s.y) ? 0.0 : imageLoad(before_tex, b).r;
	float next = (2.0 * h - old + (around - h) * 0.9) ;
	next = mix(next, around, p.smoothing) * p.damping;
	for (int i = 0; i < p.stamps; i++) {
		float d = distance(vec2(c), stamp[i].xy) / stamp[i].z;
		if (d < 1.0) next -= stamp[i].w * (0.5 + 0.5 * cos(d * 3.14159));
	}
	imageStore(next_tex, c, vec4(clamp(next, -1.0, 1.0)));
}
