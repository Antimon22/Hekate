shader_type spatial;
// Earth on the flat, broken rock on the steep: two scanned textures (Poly
// Haven, CC0) laid on from the sides and above (triplanar).

uniform sampler2D ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wn);
	float flat_ = smoothstep(0.58, 0.82, n.y);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	// Ground from above, 6 m a tile (and once more, larger, against repetition).
	vec2 g = wp.xz / 6.0;
	vec3 ground = texture(ground_albedo, g).rgb * (0.65 + 0.7 * texture(ground_albedo, wp.xz / 47.0).g);
	vec3 cliff = texture(cliff_albedo, wp.zy / 14.0).rgb * w.x + texture(cliff_albedo, wp.xz / 14.0).rgb * w.y
		+ texture(cliff_albedo, wp.xy / 14.0).rgb * w.z;
	cliff = mix(vec3(dot(cliff, vec3(0.3, 0.6, 0.1))), cliff, 0.45); // less orange
	ALBEDO = mix(cliff, ground, flat_) * COLOR.rgb;
	vec3 gn = texture(ground_normal, g).rgb * 2.0 - 1.0;
	vec3 cx = texture(cliff_normal, wp.zy / 14.0).rgb * 2.0 - 1.0;
	vec3 cz = texture(cliff_normal, wp.xy / 14.0).rgb * 2.0 - 1.0;
	vec3 bend = mix(vec3(0.0, cx.y, cx.x) * w.x + vec3(cz.x, cz.y, 0.0) * w.z, vec3(gn.x, 0.0, -gn.y), flat_);
	NORMAL = normalize((VIEW_MATRIX * vec4(n + bend * 0.8, 0.0)).xyz);
	ROUGHNESS = mix(texture(cliff_rough, wp.zy / 14.0).r, texture(ground_rough, g).r, flat_);
	SPECULAR = 0.25;
}
