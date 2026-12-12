shader_type spatial;
// "Shadow figure" skin: near-black matte body with a cool moonlit rim,
// stronger on the side facing the moon (reads the effect bus).

#include "res://shaders/include/fx_common.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.03, 0.033, 0.045);
uniform vec3 rim_color : source_color = vec3(0.35, 0.55, 1.0);
uniform float rim_power = 3.0;
uniform float rim_strength = 0.55;

void fragment() {
	ALBEDO = base_color;
	ROUGHNESS = 0.7;
	SPECULAR = 0.3;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	vec3 moon_v = normalize((VIEW_MATRIX * vec4(fx_moon_dir, 0.0)).xyz);
	float moon_side = 0.3 + 0.7 * clamp(dot(NORMAL, moon_v) * 0.5 + 0.5, 0.0, 1.0);
	EMISSION = rim_color * fres * rim_strength * moon_side;
}
