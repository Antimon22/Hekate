shader_type spatial;
// Earth on the flat, broken grey rock on the steep, moss over the edges and on
// the ledges: two scanned textures (Poly Haven, CC0) laid on from the sides and
// above (triplanar), the rock stretched downwards into columns.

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
	float big = texture(ground_albedo, wp.xz / 47.0).g;
	vec3 ground = texture(ground_albedo, g).rgb * (0.65 + 0.7 * big);
	// Cliffs: the rock stretched downwards (columns and cracks run down the
	// faces), and once more at a larger size for broad bands of rock.
	vec2 sx = wp.zy / vec2(9.0, 30.0);
	vec2 sz = wp.xy / vec2(9.0, 30.0);
	vec3 cliff = texture(cliff_albedo, sx).rgb * w.x + texture(cliff_albedo, wp.xz / 14.0).rgb * w.y
		+ texture(cliff_albedo, sz).rgb * w.z;
	float band = texture(cliff_albedo, vec2(wp.x + wp.z, wp.y) / vec2(90.0, 40.0)).g;
	cliff *= 0.6 + 0.75 * band;
	cliff = mix(vec3(dot(cliff, vec3(0.3, 0.6, 0.1))), cliff, 0.25) * vec3(0.95, 0.97, 1.0); // grey rock
	// Moss: on the ledges and over the upper edge of every face, hanging down
	// in tongues; less of it further down where the cloud keeps the sun off.
	float tongues = texture(ground_albedo, vec2(wp.x + wp.z, wp.y * 0.25) / 11.0).g;
	float below_top = -wp.y;
	float rim = 1.0 - smoothstep(2.0, 9.0 + tongues * 14.0, below_top);
	float ledge = smoothstep(0.3, 0.6, n.y) * (1.0 - smoothstep(60.0, 150.0, below_top));
	float moss = clamp(max(rim, ledge) * (0.55 + 0.9 * big) - 0.15, 0.0, 1.0) * (1.0 - flat_);
	vec3 moss_col = mix(vec3(0.07, 0.1, 0.03), vec3(0.2, 0.27, 0.08), texture(ground_albedo, wp.xy / 3.0 + wp.zy / 3.0).g);
	cliff = mix(cliff, moss_col, smoothstep(0.2, 0.55, moss));
	ALBEDO = mix(cliff, ground, flat_) * COLOR.rgb;
	vec3 gn = texture(ground_normal, g).rgb * 2.0 - 1.0;
	vec3 cx = texture(cliff_normal, sx).rgb * 2.0 - 1.0;
	vec3 cz = texture(cliff_normal, sz).rgb * 2.0 - 1.0;
	vec3 bend = mix(vec3(0.0, cx.y, cx.x) * w.x + vec3(cz.x, cz.y, 0.0) * w.z, vec3(gn.x, 0.0, -gn.y), flat_);
	NORMAL = normalize((VIEW_MATRIX * vec4(n + bend * 1.1, 0.0)).xyz);
	ROUGHNESS = mix(mix(texture(cliff_rough, sx).r, 1.0, moss), texture(ground_rough, g).r, flat_);
	SPECULAR = 0.25;
}
