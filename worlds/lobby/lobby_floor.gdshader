shader_type spatial;
// The lobby floor: worn flagstones laid in rings around the fire bowl,
// mortar joints with moss growing in them and creeping onto the edges.
// The ring boundaries meet the two glowing inlays (r = 4 and r = 9).
// Works in world XZ (the island sits at the origin).

#include "res://shaders/include/noise.gdshaderinc"

uniform vec3 stone_a : source_color = vec3(0.36, 0.355, 0.34);
uniform vec3 stone_b : source_color = vec3(0.25, 0.26, 0.27);
uniform vec3 mortar : source_color = vec3(0.10, 0.095, 0.09);
uniform vec3 moss_dark : source_color = vec3(0.09, 0.13, 0.035);
uniform vec3 moss_light : source_color = vec3(0.24, 0.32, 0.08);
uniform float moss_amount = 1.0;
// Rings of stones between these radii (the inlays and the hole lie on them).
// Inside hole_radius: one round stone (or nothing, where the floor has a hole).
uniform float hole_radius = 0.8;
uniform float ring_a = 4.0;
uniform float ring_b = 9.0;
uniform float outer_radius = 12.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float fbm2(vec2 p) {
	float s = 0.0, a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * fx_vnoise2(p);
		p = p * 2.03 + vec2(17.1, 3.7);
		a *= 0.5;
	}
	return s;
}

// The ring (course) a radius falls in: x = index, y = inner, z = outer radius.
vec3 band(float r, float r0, float r1, float first) {
	float n = max(1.0, floor((r1 - r0) / 0.95 + 0.5));
	float w = (r1 - r0) / n;
	float i = clamp(floor((r - r0) / w), 0.0, n - 1.0);
	return vec3(first + i, r0 + i * w, r0 + (i + 1.0) * w);
}

vec3 course(float r) {
	if (r < hole_radius) return vec3(0.0, 0.0, hole_radius);
	if (r < ring_a) return band(r, hole_radius, ring_a, 1.0);
	if (r < ring_b) return band(r, ring_a, ring_b, 20.0);
	return band(r, ring_b, outer_radius, 40.0);
}

// Flagstone at p: x = distance to its edge (m), y = stone id, z = height.
vec3 flag(vec2 p) {
	// wobble so the joints are not drawn with a compass
	vec2 q = p + (vec2(fx_vnoise2(p * 1.7), fx_vnoise2(p * 1.7 + 9.3)) - 0.5) * 0.07;
	float r = length(q);
	vec3 c = course(r);
	if (c.x < 0.5) {
		float d = c.z - r;
		return vec3(d, 0.5, 0.0);
	}
	float rm = 0.5 * (c.y + c.z);
	float n = max(4.0, floor(TAU * rm / mix(1.1, 1.6, fx_hash12(vec2(c.x, 3.0)))));
	float th = atan(q.y, q.x) / TAU + 0.5; // 0..1
	float s = th * n + fx_hash12(vec2(c.x, 7.0)) * n;
	float k = floor(s);
	float jk = k + 0.38 * (fx_hash12(vec2(c.x, mod(k, n))) - 0.5);
	if (s < jk) { k -= 1.0; jk = k + 0.38 * (fx_hash12(vec2(c.x, mod(k, n))) - 0.5); }
	float jn = k + 1.0 + 0.38 * (fx_hash12(vec2(c.x, mod(k + 1.0, n))) - 0.5);
	float arc = TAU * r / n; // metres per unit of s
	float d = min(min(r - c.y, c.z - r), min((s - jk) * arc, (jn - s) * arc));
	float id = fx_hash12(vec2(c.x * 13.1, mod(k, n)));
	// each stone sits a little crooked: a tiny tilt and height of its own
	vec2 tilt = (vec2(fx_hash12(vec2(id, 1.0)), fx_hash12(vec2(id, 2.0))) - 0.5) * 0.012;
	float h = fx_hash12(vec2(id, 3.0)) * 0.012 + dot(p, tilt) * 0.3;
	return vec3(d, id, h);
}

// Surface height (metres) incl. rounded, chipped edges and grain.
float height_at(vec2 p, out vec3 info) {
	info = flag(p);
	float chip = fbm2(p * 9.0) * 0.03;
	float edge = smoothstep(0.004, 0.028 + chip * 0.6, info.x);
	float grain = fbm2(p * 6.0 + info.y * 50.0) * 0.016 + fbm2(p * 1.3 + info.y * 20.0) * 0.025 + fx_vnoise2(p * 40.0) * 0.002;
	return (info.z + grain) * edge - 0.02 * (1.0 - edge);
}

void fragment() {
	vec3 col;
	float rough;
	vec3 nw = wnrm;
	if (wnrm.y > 0.7) {
		vec2 p = wpos.xz;
		vec3 info;
		float h = height_at(p, info);
		float e = 0.006;
		vec3 tmp;
		float hx = height_at(p + vec2(e, 0.0), tmp);
		float hz = height_at(p + vec2(0.0, e), tmp);
		nw = normalize(vec3(-(hx - h) / e, 1.0, -(hz - h) / e));

		float d = info.x;
		float id = info.y;
		float joint = 1.0 - smoothstep(0.004, 0.016 + fbm2(p * 7.0) * 0.018, d);
		// stone colour: per-stone tint, mottling, a few darker veins
		vec3 base = mix(stone_a, stone_b, fx_hash12(vec2(id, 9.0)));
		float kind = fx_hash12(vec2(id, 13.0));
		base *= kind < 0.25 ? vec3(1.05, 1.0, 0.9) : (kind > 0.8 ? vec3(0.9, 0.95, 1.05) : vec3(1.0));
		base *= 0.85 + 0.3 * fx_hash12(vec2(id, 11.0));
		float mott = fbm2(p * 2.5 + id * 31.0);
		base *= 0.75 + 0.5 * mott;
		float vein = smoothstep(0.02, 0.0, abs(fbm2(p * 3.0 + id * 7.0) - 0.5)) * step(0.6, fx_hash12(vec2(id, 5.0)));
		base *= 1.0 - 0.35 * vein;
		// walked smooth and pale along the ring between the inner circle and the doors
		float r = length(p);
		float worn = smoothstep(ring_a - 1.5, ring_a + 0.5, r) * (1.0 - smoothstep(ring_b - 1.5, ring_b + 0.5, r));
		base = mix(base, base * 1.08 + 0.01, worn * 0.4);
		// grime near the edges of each stone
		base *= mix(0.82, 1.0, smoothstep(0.0, 0.06, d));
		col = mix(base, mortar, joint);
		rough = mix(0.82 - worn * 0.12, 1.0, joint);

		// moss: in the joints, creeping out onto stones, thick by the wall
		float mpatch = fbm2(p * 0.55 + 4.0);
		float nearwall = smoothstep(outer_radius - 3.0, outer_radius - 0.4, r);
		float trodden = worn * 0.8;
		float reach = (0.03 * smoothstep(0.3, 0.7, fbm2(p * 2.3 + 1.0)) + 0.2 * smoothstep(0.5, 0.75, mpatch) + 0.3 * nearwall * smoothstep(0.35, 0.65, fbm2(p * 1.1 + 8.0))) * moss_amount * (1.0 - trodden);
		float fuzz = fbm2(p * 22.0);
		float moss = smoothstep(reach + 0.002, reach * 0.4, d + (fuzz - 0.5) * 0.05);
		moss = max(moss, nearwall * smoothstep(0.62, 0.7, mpatch + fuzz * 0.15) * moss_amount);
		moss *= smoothstep(0.25, 0.45, mpatch + 0.3 * joint + 0.25 * nearwall);
		moss = max(moss, joint * 0.8 * smoothstep(0.45, 0.65, fbm2(p * 4.0 + 3.0)) * moss_amount);
		vec3 mc = mix(moss_dark, moss_light, fbm2(p * 9.0 + 2.0));
		col = mix(col, mc, moss);
		rough = mix(rough, 1.0, moss);
		nw = normalize(mix(nw, vec3(0.0, 1.0, 0.0) + (vec3(fuzz, 0.0, fbm2(p * 22.0 + 5.0)) - 0.5) * 0.6, moss * 0.7));
		AO = mix(1.0, 0.55, joint) * mix(1.0, 0.85, moss);
	} else {
		// the cut edge of the slab: layered rock
		vec3 q = wpos * vec3(1.6, 6.0, 1.6);
		float n = fx_vnoise3(q) * 0.5 + fx_vnoise3(q * 2.3) * 0.3 + fx_vnoise3(wpos * 11.0) * 0.2;
		col = mix(stone_b * 0.6, stone_a * 0.8, n);
		rough = 0.95;
		AO = 1.0;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
