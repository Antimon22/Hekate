shader_type canvas_item;
// Trail map update (one ping-pong step). Each texel stores how flattened the
// grass is there and which way it lies:
//   RG = lie direction (world x/z) * 0.5 + 0.5,  B = amount 0..1,  A = 1
// Every step: copy the previous map (shifted when the map recentres), let
// everything recover a little, then stamp the player (and one-shot rings).
render_mode blend_disabled, unshaded;

uniform sampler2D prev : filter_nearest, repeat_disable;
uniform vec2 shift; // (new origin - old origin) / map size
uniform float dt;
uniform float recover_seconds = 25.0; // fully trampled -> upright again
// Continuous stamp (the player's feet): xy uv, z radius (uv), w amount per second.
uniform vec4 stamp;
uniform vec2 stamp_dir; // movement direction (world x/z), zero when standing
// The other players (co-op), same layout; unused slots have w = 0.
const int MAX_OTHERS = 4;
uniform vec4 others[MAX_OTHERS];
uniform vec2 other_dirs[MAX_OTHERS];
// One-shot ring (jump landing): xy uv, z radius (uv), w amount added once.
uniform vec4 ring;

void apply(inout vec2 dir, inout float amt, vec2 uv, vec4 s, vec2 sdir, float add_scale) {
	vec2 off = uv - s.xy;
	float d = length(off);
	float f = 1.0 - smoothstep(s.z * 0.45, s.z, d);
	if (f <= 0.0 || s.w <= 0.0) return;
	// Blades fall forward along the walk and a bit outward from the foot path.
	vec2 radial = off / max(d, 1e-5);
	vec2 sd = normalize(sdir * 1.2 + radial * 0.7 + 1e-5);
	float add = f * s.w * add_scale;
	float w = clamp(add * 2.5, 0.0, 1.0);
	dir = normalize(mix(dir, sd, w) + 1e-5);
	amt = min(1.0, amt + add);
}

void fragment() {
	vec2 suv = UV + shift;
	vec4 o = vec4(0.5, 0.5, 0.0, 1.0);
	if (all(greaterThanEqual(suv, vec2(0.0))) && all(lessThanEqual(suv, vec2(1.0)))) {
		o = texture(prev, suv);
	}
	vec2 dir = o.rg * 2.0 - 1.0;
	float amt = max(o.b - dt / recover_seconds, 0.0);
	apply(dir, amt, UV, stamp, stamp_dir, dt);
	for (int i = 0; i < MAX_OTHERS; i++) {
		apply(dir, amt, UV, others[i], other_dirs[i], dt);
	}
	apply(dir, amt, UV, ring, vec2(0.0), 1.0);
	COLOR = vec4(dir * 0.5 + 0.5, amt, 1.0);
}
