shader_type spatial;
// The tower's floors (StoneTower): small old paving stones with moss in the joints
// (textures/mossy_cobblestone_*, Poly Haven, CC0), laid in world XZ. Two
// layers turned against each other hide the repetition; on top, our own
// moss grows thick in patches and by the wall, the stones are walked pale
// between ring_a and ring_b, and they darken towards the hole's edge.
// The slab's cut edges (normals not facing up) are plain layered rock.

#include "res://shaders/include/noise.gdshaderinc"

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable; // AO, rough, metal
uniform float tile = 2.6; // metres one texture repeat covers
uniform float brightness = 0.8;
uniform float saturation = 0.95; // the photo's moss is a very fresh green
uniform vec3 stone_a : source_color = vec3(0.36, 0.355, 0.34);
uniform vec3 stone_b : source_color = vec3(0.25, 0.26, 0.27);
uniform vec3 moss_dark : source_color = vec3(0.09, 0.13, 0.035);
uniform vec3 moss_light : source_color = vec3(0.24, 0.32, 0.08);
uniform float moss_amount = 1.0;
// Radii (from the island's middle): the hole's edge, the walked ring, the wall.
uniform float hole_radius = 0.8;
uniform float ring_a = 4.0;
uniform float ring_b = 9.0;
uniform float outer_radius = 12.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = VERTEX; // in the tower's own space (its meshes sit at its origin): turned with it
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

// One texture layer: albedo, world normal, ao, roughness. rot turns the
// layer a quarter (0 or 1) so that its rows run the other way.
void layer(vec2 p, float rot, vec2 off, out vec3 alb, out vec3 nw, out float ao, out float rough) {
	vec2 q = rot > 0.5 ? vec2(p.y, -p.x) : p;
	vec2 uv = q / tile + off;
	alb = texture(tex_albedo, uv).rgb;
	vec3 arm = texture(tex_arm, uv).rgb;
	ao = arm.r;
	rough = arm.g;
	vec3 n = texture(tex_normal, uv).rgb * 2.0 - 1.0; // OpenGL: green = up in the image
	// uv.x runs along q.x, image-up along -q.y; turn back into world XZ
	vec3 t = rot > 0.5 ? vec3(0.0, 0.0, -1.0) : vec3(1.0, 0.0, 0.0);
	vec3 b = rot > 0.5 ? vec3(-1.0, 0.0, 0.0) : vec3(0.0, 0.0, -1.0);
	nw = normalize(t * n.x + b * n.y + vec3(0.0, 1.0, 0.0) * n.z);
}

void fragment() {
	vec3 col;
	float rough;
	float ao = 1.0;
	vec3 nw = wnrm;
	if (wnrm.y > 0.7) {
		vec2 p = wpos.xz;
		vec3 a1, n1, a2, n2;
		float o1, r1, o2, r2;
		layer(p, 0.0, vec2(0.0), a1, n1, o1, r1);
		layer(p, 1.0, vec2(0.37, 0.61), a2, n2, o2, r2);
		float w = smoothstep(0.47, 0.53, fbm2(p * 0.12 + 3.0));
		col = mix(a1, a2, w);
		nw = normalize(mix(n1, n2, w));
		ao = mix(o1, o2, w);
		rough = mix(r1, r2, w);
		// tame the photo: darker, less green, a little patchy
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(l), col, saturation) * brightness;
		col *= 0.85 + 0.3 * fbm2(p * 0.35 + 11.0);

		float r = length(p);
		// walked smooth and pale along the ring between the hole and the doors
		float worn = smoothstep(ring_a - 1.5, ring_a + 0.5, r) * (1.0 - smoothstep(ring_b - 1.5, ring_b + 0.5, r));
		col = mix(col, col * 1.08 + 0.01, worn * 0.4);
		rough -= worn * 0.08;
		// damp and dark towards the hole's edge
		if (hole_radius > 0.5) {
			col *= mix(0.65, 1.0, smoothstep(hole_radius, hole_radius + 0.8, r));
		}

		// more moss: in patches, thick by the wall, little where people walk
		float mpatch = fbm2(p * 0.55 + 4.0);
		float nearwall = smoothstep(outer_radius - 3.0, outer_radius - 0.4, r);
		float fuzz = fbm2(p * 22.0);
		float moss = smoothstep(0.62, 0.72, mpatch + fuzz * 0.15 + nearwall * 0.25 - worn * 0.2);
		moss *= moss_amount * smoothstep(0.35, 0.65, 1.0 - ao + fbm2(p * 3.0)); // settles in the low parts first
		vec3 mc = mix(moss_dark, moss_light, fbm2(p * 9.0 + 2.0));
		col = mix(col, mc, clamp(moss, 0.0, 1.0));
		rough = mix(rough, 1.0, moss);
		nw = normalize(mix(nw, vec3(0.0, 1.0, 0.0) + (vec3(fuzz, 0.0, fbm2(p * 22.0 + 5.0)) - 0.5) * 0.6, moss * 0.6));
	} else {
		// the cut edge of the slab: layered rock
		vec3 q = wpos * vec3(1.6, 6.0, 1.6);
		float n = fx_vnoise3(q) * 0.5 + fx_vnoise3(q * 2.3) * 0.3 + fx_vnoise3(wpos * 11.0) * 0.2;
		col = mix(stone_b * 0.6, stone_a * 0.8, n);
		rough = 0.95;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.0, 1.0);
	AO = ao;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
