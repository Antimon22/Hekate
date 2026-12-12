// Moving parts (guts, stump vessels, pillar chains): every vertex knows its strand (UV2.y) and the place along it (UV2.x).
// The simulation in giant_strands.gd writes one row of offsets per strand into strand_tex.
uniform sampler2D strand_tex : filter_linear, repeat_disable, hint_default_black;
uniform float strand_count = 0.0;

vec3 strand_offset(vec2 uv2, mat4 model) {
	if (strand_count < 0.5 || uv2.y < 0.5) {
		return vec3(0.0);
	}
	float row = floor(uv2.y + 0.5) - 1.0;
	vec3 off = textureLod(strand_tex, vec2((clamp(uv2.x, 0.0, 1.0) * 31.0 + 0.5) / 32.0, (row + 0.5) / strand_count), 0.0).xyz;
	return inverse(mat3(model)) * off;
}
