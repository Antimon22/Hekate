class_name CrowmanFace
extends Node
## His eyes: he blinks, quick like a bird, and winks with one eye: now and then
## while he stands about, and on key B (the others in co-op see that one too).

@export var blink_every := Vector2(1.6, 5.5) ## seconds
@export var wink_every := Vector2(25.0, 60.0)
const WINK_TIME := 0.55

var head: ShaderMaterial ## art/crowman/kopf.gdshader
var blinks := 0 ## how often so far (tests)
var winks := 0
var _blink_in := 2.0
var _blink := -1.0 ## seconds into a blink, < 0 = eyes open
var _twice := false
var _wink_in := 20.0
var _wink := -1.0
var _left := false ## the winking eye


func blink() -> void:
	_blink = 0.0
	blinks += 1


func wink(left: bool) -> void:
	_left = left
	_wink = 0.0
	winks += 1
	_blink = -1.0
	_blink_in = maxf(_blink_in, 1.2) # no blink right after it


## The eye that whoever is watching can see better (+X of the model is his left).
func eye_to_camera(body: Node3D) -> bool:
	var cam := body.get_viewport().get_camera_3d()
	return cam == null or body.to_local(cam.global_position).x > 0.0


## Counts down to the next wink of his own; true when it is time.
func wants_to_wink(delta: float, idle: bool) -> bool:
	if idle:
		_wink_in -= delta
	if _wink_in > 0.0:
		return false
	_wink_in = randf_range(wink_every.x, wink_every.y)
	return true


func _process(delta: float) -> void:
	_blink_in -= delta
	if _blink_in <= 0.0 and _wink < 0.0:
		_twice = not _twice and randf() < 0.22
		_blink_in = 0.26 if _twice else randf_range(blink_every.x, blink_every.y)
		blink()
	var both := 0.0
	if _blink >= 0.0:
		_blink += delta
		both = smoothstep(0.0, 0.06, _blink) * (1.0 - smoothstep(0.09, 0.2, _blink))
		if _blink > 0.2:
			_blink = -1.0
	var one := 0.0
	if _wink >= 0.0: # slower than a blink, so it is meant
		_wink += delta
		one = smoothstep(0.0, 0.1, _wink) * (1.0 - smoothstep(WINK_TIME - 0.17, WINK_TIME, _wink))
		if _wink > WINK_TIME:
			_wink = -1.0
	if head:
		# The other eye narrows a little with a wink.
		head.set_shader_parameter("zu_links", maxf(both, one * (1.0 if _left else 0.18)))
		head.set_shader_parameter("zu_rechts", maxf(both, one * (0.18 if _left else 1.0)))
