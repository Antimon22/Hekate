shader_type spatial;
// Sky birds (SkyFlock): thousands of simple crows, placed and flapped here.
// Each instance belongs to a group (CrowFlock.groups) and flies along that
// group's recent path (the history texture: one row per group, one column
// per sample, xyz = position, w = group spread), `delay` seconds behind its
// head, so a group is a long stream that bends where its head turned.
// INSTANCE_CUSTOM: x group, y side offset, z up offset, w delay (s).
// Mesh: COLOR.r = 1 on the wings, COLOR.g = how far out (tip 1).
// Lit like the real crows (an unshaded colour would be brightened by the
// night's auto exposure): near black, matte, the same moonlight.
render_mode cull_disabled, shadows_disabled;

uniform sampler2D hist : filter_nearest;
uniform float head; // newest complete sample, with fraction
uniform int hist_len;
uniform float rate; // samples per second
uniform vec3 burst_origin;
uniform float bloom_t = 10.0; // seconds since they burst out of the body
uniform float size = 1.0; // 0: drawn but invisible (to compile the shader at load)

float hash(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

vec4 hist_at(float s, int g) {
	float s0 = floor(s);
	float f = s - s0;
	int i0 = int(mod(s0, float(hist_len)));
	int i1 = int(mod(s0 + 1.0, float(hist_len)));
	return mix(texelFetch(hist, ivec2(i0, g), 0), texelFetch(hist, ivec2(i1, g), 0), f);
}

void vertex() {
	vec4 cd = INSTANCE_CUSTOM;
	int g = int(cd.x + 0.5);
	float id = float(INSTANCE_ID);
	float sa = hash(id + 0.17);
	float sb = hash(id + 3.71);
	float s = head - cd.w * rate;
	vec4 a = hist_at(s, g);
	vec4 b = hist_at(s - 1.5, g);
	vec3 dir = a.xyz - b.xyz;
	float dl = length(dir);
	dir = dl > 0.001 ? dir / dl : vec3(0.0, 0.0, 1.0);
	vec3 side = cross(vec3(0.0, 1.0, 0.0), dir);
	side = length(side) > 0.01 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	vec3 up = cross(dir, side);
	vec3 wob = vec3(sin(TIME * 0.7 + sa * 40.0), 0.5 * sin(TIME * 0.9 + sb * 30.0), cos(TIME * 0.6 + sa * 20.0)) * 0.7;
	vec3 center = a.xyz + side * cd.y * a.w + up * cd.z * a.w + wob;
	// Out of the body at the transformation, each at its own pace.
	float bl = clamp(bloom_t * (0.6 + 0.8 * sb) / 1.8, 0.0, 1.0);
	bl = 1.0 - pow(1.0 - bl, 3.0);
	vec3 out_dir = normalize(vec3(sa - 0.5, 0.6 + sb, hash(id + 9.1) - 0.5));
	center = mix(burst_origin + vec3(0.0, 1.2, 0.0) + out_dir * (2.0 + 2.0 * sa), center, bl);
	// Wings: beat or glide (each bird switches now and then), tips lag.
	float flapping = smoothstep(-0.3, 0.3, sin(TIME * (0.25 + 0.2 * sa) + sb * 30.0));
	float ph = TIME * (8.0 + 4.0 * sa) + sb * 50.0;
	vec3 v = VERTEX;
	if (COLOR.r > 0.5) {
		float ax = abs(v.x);
		float ang = mix(0.08, sin(ph) * 0.5 + 0.08, flapping) + COLOR.g * sin(ph - 0.9) * 0.25 * flapping;
		v = vec3(sign(v.x) * ax * cos(ang), v.y + ax * sin(ang), v.z);
	}
	// Bank a little into the turn (side wobble), then into the world.
	float roll = 0.35 * sin(TIME * 0.6 + sa * 20.0);
	vec3 bx = side * cos(roll) + up * sin(roll);
	vec3 by = up * cos(roll) - side * sin(roll);
	// None close to the camera: up close they look crude (the real crows fly
	// there), and right at it they would fill the view.
	v *= size * smoothstep(3.0, 5.5, distance(center, CAMERA_POSITION_WORLD));
	VERTEX = center + bx * v.x + by * v.y + dir * v.z;
	NORMAL = by;
}

void fragment() {
	ALBEDO = vec3(0.005, 0.0055, 0.007);
	ROUGHNESS = 0.95;
	SPECULAR = 0.05;
}
