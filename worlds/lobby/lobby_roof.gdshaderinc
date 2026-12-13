// The leaded glass roof's pattern, shared by its lead and its glass shader.
// A twelvefold flower seen from below: big pointed petals reaching for the
// arches, interlacing with their neighbours, small ones on the ribs between
// them, buds round the edge, a crown in the middle and a border of short
// panes along the coping. The plain glass between is set in small diamonds.
// Everything is laid out on the floor plan (world XZ).

uniform float apothem = 16.85; // from the middle to the middle of a side
uniform float lead_main = 0.09; // the outlines
uniform float lead_fine = 0.035; // the small panes

varying vec3 wpos;

const float ROOF_SEC = 6.28318530718 / 12.0;

// p seen from the sector whose axis points at angle ang: x along the axis.
vec2 roof_frame(vec2 p, float ang) {
	return vec2(dot(p, vec2(sin(ang), -cos(ang))), dot(p, vec2(cos(ang), sin(ang))));
}

// A pointed petal along x: centre c, half length l, half width w (signed distance).
float roof_petal(vec2 q, float c, float l, float w) {
	vec2 p = abs(vec2(q.y, q.x - c));
	float r = 0.5 * (w + l * l / w);
	float d = r - w;
	return ((p.y - l) * d > p.x * l) ? length(p - vec2(0.0, l)) : length(p - vec2(-d, 0.0)) - r;
}

// Distance to the nearest line spaced `step` apart in the value v.
float roof_steps(float v, float step) {
	return abs(v - step * round(v / step));
}

// x: distance to the nearest outline, y: to the nearest small pane's lead.
vec2 roof_lines(vec2 p) {
	float r = length(p);
	float k = round(atan(p.x, -p.y) / ROOF_SEC);
	vec2 q0 = roof_frame(p, k * ROOF_SEC);
	float main = min(abs(r - 1.1), abs(r - 0.45));
	float fine = 1e3;
	bool plain = true;
	if (r < 1.1) { // the crown: spokes
		plain = false;
		fine = abs(q0.y);
	}
	// big petals
	for (int j = -1; j <= 1; j++) {
		vec2 q = roof_frame(p, (k + float(j)) * ROOF_SEC);
		float sd = roof_petal(q, 5.7, 4.6, 1.8);
		main = min(main, abs(sd));
		if (sd < 0.0) {
			plain = false;
			fine = min(fine, min(abs(q.y), roof_steps(sd, 0.45)));
		}
	}
	// small petals on the ribs
	for (int j = -1; j <= 0; j++) {
		vec2 q = roof_frame(p, (k + float(j) + 0.5) * ROOF_SEC);
		main = min(main, abs(q.y)); // the rib itself
		float sd = roof_petal(q, 9.5, 3.1, 1.05);
		main = min(main, abs(sd));
		if (sd < 0.0) {
			plain = false;
			fine = min(fine, min(abs(q.y), roof_steps(sd, 0.35)));
		}
	}
	main = min(main, abs(r - 10.6));
	// a bud at the end of each big petal
	vec2 b = q0 - vec2(13.0, 0.0);
	float sb = length(b) - 1.15;
	main = min(main, abs(sb));
	if (sb < 0.0) {
		plain = false;
		fine = min(fine, min(abs(length(b) - 0.55), min(abs(b.x + b.y), abs(b.x - b.y)) * 0.7071));
	}
	// the border along the coping
	float edge = apothem - 0.95;
	main = min(main, abs(q0.x - edge));
	if (q0.x > edge) {
		plain = false;
		fine = min(fine, roof_steps(q0.y, 0.7));
	}
	if (plain) { // diamond quarries
		float s = 0.8;
		fine = min(fine, min(roof_steps(q0.x + q0.y, s), roof_steps(q0.x - q0.y, s)) * 0.7071);
	}
	return vec2(main, fine);
}

bool roof_is_lead(vec2 m) {
	return m.x < lead_main * 0.5 || m.y < lead_fine * 0.5;
}
