shader_type spatial;
// The crow man's head with eyelids. The eyes are painted on the mesh; lid.png says
// where (R across, G up the eye, B inside it, A which eye), so the lids can be
// drawn over them: the upper one comes down, the lower one a little way up.
render_mode diffuse_burley;

uniform sampler2D farbe : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normale : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D lid : filter_linear;
uniform vec3 ton : source_color = vec3(0.85, 0.85, 0.87);
uniform vec3 lid_ton : source_color = vec3(0.19, 0.185, 0.215);
uniform float zu_links : hint_range(0.0, 1.0) = 0.0;
uniform float zu_rechts : hint_range(0.0, 1.0) = 0.0;

float korn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7)),
		dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7)), dot(i + vec2(1.0), vec2(127.1, 311.7)))) * 43758.5);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void fragment() {
	vec3 c = texture(farbe, UV).rgb * ton;
	vec3 o = texture(orm, UV).rgb;
	float rough = o.g;
	float tief = 1.0;
	vec4 l = texture(lid, UV);
	float w = max(fwidth(l.g), 0.004);
	float zu = l.a > 0.5 ? zu_links : zu_rechts;
	if (l.b > 0.01 && zu > 0.001) {
		float bogen = 1.0 - pow(abs(l.r - 0.5) * 2.0, 2.0); // the edges are arched
		float naht = 0.36 - 0.10 * bogen; // where they meet
		float oben = mix(1.08 - 0.06 * (1.0 - bogen), naht, zu);
		float unten = mix(-0.08, naht, zu);
		float haut = max(smoothstep(oben - w, oben + w, l.g), 1.0 - smoothstep(unten - w, unten + w, l.g));
		float rand = min(abs(l.g - oben), abs(l.g - unten));
		// Fine folds along the lid, a paler rim, round over the eyeball.
		float hoch = l.g + 0.16 * bogen;
		float falten = 0.55 + 0.55 * korn(vec2(l.r * 5.0, hoch * 17.0)) + 0.3 * korn(vec2(l.r * 26.0, hoch * 34.0));
		float rund = 0.72 + 0.5 * smoothstep(0.1, 0.62, l.g) - 0.35 * smoothstep(0.75, 1.0, l.g);
		vec3 h = lid_ton * falten * rund * (1.0 + 0.5 * (1.0 - smoothstep(0.02, 0.06, rand)));
		h *= 1.0 - 0.8 * (1.0 - smoothstep(0.0, 0.022, rand)) * step(0.97, zu); // the line between them
		float schatten = 1.0 - 0.55 * (1.0 - smoothstep(0.0, 0.16, oben - l.g)); // of the lid on the eye
		vec3 auge = c * mix(1.0, schatten, smoothstep(0.0, 0.2, zu));
		c = mix(c, mix(auge, h, haut), l.b);
		rough = mix(rough, 0.6, haut * l.b);
		tief = 1.0 - 0.7 * haut * l.b;
	}
	ALBEDO = c;
	NORMAL_MAP = texture(normale, UV).rgb;
	NORMAL_MAP_DEPTH = tief;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	AO = o.r;
}
