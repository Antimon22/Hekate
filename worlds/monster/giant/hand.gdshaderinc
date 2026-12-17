// His hand closes to a fist (hand/hand_rig.gd: the same skeleton and numbers,
// there for the collision). Each point of the skin belongs to the finger whose
// bone is nearest and turns with it; near a joint it takes a share of the bend.
uniform float hand_alive = 0.0;
uniform vec4 hand_turns[15];
uniform vec3 hand_places[15];

const vec3 HAND_J[20] = {vec3(-153.0, 28.5, -21.0), vec3(-170.0, 33.5, -19.5), vec3(-176.0, 43.0, -11.5), vec3(-175.0, 53.0, -6.5), vec3(-151.0, 27.5, -5.0), vec3(-168.5, 31.5, -1.5), vec3(-172.0, 44.5, 5.5), vec3(-168.0, 57.0, 7.0), vec3(-147.5, 26.5, 4.0), vec3(-161.5, 31.0, 11.5), vec3(-165.5, 43.0, 19.5), vec3(-159.0, 55.0, 19.3), vec3(-139.5, 25.0, 11.0), vec3(-149.0, 30.0, 22.5), vec3(-155.5, 41.0, 28.5), vec3(-149.5, 52.0, 26.5), vec3(-141.5, 42.0, -30.0), vec3(-151.5, 48.0, -23.5), vec3(-158.5, 51.5, -19.5), vec3(-165.0, 55.5, -13.0)};
const vec4 HAND_R[5] = {vec4(7.5, 6.5, 4.5, 1.5), vec4(7.5, 6.3, 4.2, 1.5), vec4(7.0, 6.0, 3.5, 1.5), vec4(6.0, 5.0, 4.0, 2.5), vec4(6.5, 5.3, 4.8, 1.8)};

vec3 turned(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

// Returns where the point goes, and by how much the skin turns there.
vec3 hand_motion(vec3 w, out vec4 turn) {
	turn = vec4(0.0, 0.0, 0.0, 1.0);
	if (hand_alive < 0.5 || w.x > -134.0 || distance(w, vec3(-158.0, 38.0, 0.0)) > 62.0) {
		return w;
	}
	float far[5];
	float at[5];
	float near = 1e9;
	float free = 0.0;
	for (int f = 0; f < 5; f++) {
		far[f] = 1e9;
		for (int k = 0; k < 3; k++) {
			vec3 j = HAND_J[f * 4 + k];
			vec3 e = HAND_J[f * 4 + k + 1] - j;
			float t = clamp(dot(w - j, e) / dot(e, e), k == 0 ? -1.2 : 0.0, k == 2 ? 1.3 : 1.0);
			float d = length(w - j - e * t) - mix(HAND_R[f][k], HAND_R[f][k + 1], clamp(t, 0.0, 1.0));
			if (d < far[f]) {
				far[f] = d;
				at[f] = float(k) + t;
			}
		}
		if (far[f] < near) {
			near = far[f];
			free = smoothstep(0.5, 1.3, at[f]);
		}
	}
	float on = 1.0 - smoothstep(3.5 + 4.0 * free, 10.0 + 3.0 * free, near);
	if (on <= 0.0) {
		return w;
	}
	vec3 sum = vec3(0.0);
	vec4 qsum = vec4(0.0);
	float total = 0.0;
	for (int f = 0; f < 5; f++) {
		float weight = exp(-min(far[f] - near, 30.0) / 0.8);
		if (weight < 0.002) {
			continue;
		}
		int k = clamp(int(round(at[f])), 0, 2);
		vec3 j = HAND_J[f * 4 + k];
		vec3 along = normalize(HAND_J[f * 4 + k + 1] - j);
		vec4 a = vec4(0.0, 0.0, 0.0, 1.0);
		if (k > 0) {
			along = normalize(along + normalize(j - HAND_J[f * 4 + k - 1]));
			a = hand_turns[f * 3 + k - 1];
		}
		vec3 widths = f == 4 ? vec3(5.0, 3.5, 3.0) : vec3(7.5, 5.5, 3.5);
		vec4 q = normalize(mix(a, hand_turns[f * 3 + k], smoothstep(-widths[k], widths[k], dot(w - j, along))));
		sum += weight * (hand_places[f * 3 + k] + turned(q, w - j));
		qsum += weight * (dot(qsum, q) < 0.0 ? -q : q);
		total += weight;
	}
	turn = normalize(mix(turn, normalize(qsum), on));
	return mix(w, sum / total, on);
}

// The whole movement of the bound one for a vertex: place, normal, tangents.
// Colours and patterns are to be read at the place where the point RESTS.
void giant_move(mat4 model, inout vec3 v, inout vec3 n, inout vec3 t, inout vec3 b, out vec4 turn) {
	mat3 to = mat3(model);
	mat3 back = inverse(to);
	vec3 w = (model * vec4(v, 1.0)).xyz;
	vec3 goal = hand_motion(w, turn) + giant_motion(w);
	v += back * (goal - w);
	if (turn.w < 0.9999) {
		n = normalize(back * turned(turn, to * n));
		t = normalize(back * turned(turn, to * t));
		b = normalize(back * turned(turn, to * b));
	}
}
