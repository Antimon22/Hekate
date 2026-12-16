class_name SpiderHint
extends CanvasLayer
## For the local player as the spider: a small crosshair (bright where a thread
## would hold) and a line of text: what the keys do, or why something does not work.

var form: SpiderForm
var _dot: Label
var _text: Label
var _help_t := 12.0
var _msg := ""
var _msg_t := 0.0
var _look_t := 0.0


func _ready() -> void:
	layer = 50
	_dot = _label(26, Control.PRESET_CENTER)
	_dot.text = "+"
	_text = _label(20, Control.PRESET_CENTER_BOTTOM, 70)


func _label(size: int, preset: Control.LayoutPreset, margin := 0) -> Label:
	var l := Label.new()
	l.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, margin)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.grow_vertical = Control.GROW_DIRECTION_BOTH if preset == Control.PRESET_CENTER else Control.GROW_DIRECTION_BEGIN
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _physics_process(delta: float) -> void:
	visible = form.player.visible
	if not visible:
		return
	_help_t -= delta
	_msg_t -= delta
	if form.message != "":
		_msg = form.message
		form.message = ""
		_msg_t = 2.5
	_look_t -= delta
	if _look_t > 0.0:
		return
	_look_t = 0.1
	var on_ground := form.state == SpiderForm.State.GROUND
	_dot.visible = on_ground
	if on_ground:
		_dot.modulate = Color(0.75, 1.0, 0.8, 0.95) if form.can_hold(form.crosshair()) else Color(1, 1, 1, 0.3)
	if _msg_t > 0.0:
		_text.text = _msg
	elif form.state == SpiderForm.State.THREAD:
		_text.text = "W / S: laufen   Leertaste: abspringen"
	elif on_ground and not form.threads.is_empty() and form.nearest_thread()[1] != null:
		_text.text = "E: auf den Faden"
	elif _help_t > 0.0:
		_text.text = "Linke Maustaste: Faden schießen   E: auf den Faden   V: Kamera"
	else:
		_text.text = ""
