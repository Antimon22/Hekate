shader_type canvas_item;
// Straight copy of the trail map (keeps last frame's result for the update pass).
render_mode blend_disabled, unshaded;

uniform sampler2D src : filter_nearest, repeat_disable;

void fragment() {
	COLOR = texture(src, UV);
}
