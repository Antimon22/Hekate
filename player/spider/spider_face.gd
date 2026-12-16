class_name SpiderFace
extends Node
## Her face (MetaHuman, blend shapes): she blinks, licks her lips now and then
## when nothing much happens, and opens her mouth when she makes a sound.

@export var blink_every := Vector2(2.2, 6.5) ## seconds
@export var lick_every := Vector2(16.0, 38.0)
const LICK_TIME := 1.9

var model: Node3D
var licks := 0 ## how often so far (tests)
var blinks := 0
var _mesh: MeshInstance3D
var _ix := {}
var _blink_in := 1.5
var _blink := -1.0 ## seconds into a blink, < 0 = eyes open
var _twice := false
var _lick_in := 10.0
var _lick := -1.0
var _mouth := 0.0 ## open this wide ...
var _mouth_t := 0.0 ## ... for this long
var _open := 0.0


func _ready() -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.get_blend_shape_count() > 0:
			_mesh = mi
			for i in mi.get_blend_shape_count():
				_ix[String((mi.mesh as ArrayMesh).get_blend_shape_name(i))] = i
	set_process(_mesh != null)
	_lick_in = randf_range(8.0, 16.0)


func blink() -> void:
	_blink = 0.0
	blinks += 1


func lick() -> void:
	if _lick < 0.0:
		_lick = 0.0
		licks += 1


## Open the mouth for a sound: how wide (0 to 1), how long.
func speak(wide: float, time: float) -> void:
	_mouth = wide
	_mouth_t = time
	_lick = -1.0


func _shape(shape: String, v: float) -> void:
	if _ix.has(shape):
		_mesh.set_blend_shape_value(_ix[shape], v)


func _process(delta: float) -> void:
	# Blink: shut in 0.07 s, a moment closed, open again a little slower.
	_blink_in -= delta
	if _blink_in <= 0.0:
		_twice = not _twice and randf() < 0.18
		_blink_in = 0.32 if _twice else randf_range(blink_every.x, blink_every.y)
		blink()
	var lid := 0.0
	if _blink >= 0.0:
		_blink += delta
		lid = smoothstep(0.0, 0.07, _blink) * (1.0 - smoothstep(0.11, 0.24, _blink))
		if _blink > 0.25:
			_blink = -1.0
	# The lid turns round the eyeball: over a half-way shape, not straight through it.
	var half := 1.0 - absf(lid * 2.0 - 1.0)
	var shut := maxf(lid * 2.0 - 1.0, 0.0)
	for side: String in ["L", "R"]:
		_shape("blinzeln_halb_" + side, half)
		_shape("blinzeln_" + side, shut)

	_lick_in -= delta
	if _lick_in <= 0.0:
		_lick_in = randf_range(lick_every.x, lick_every.y)
		if _mouth_t <= 0.0:
			lick()
	_mouth_t -= delta
	var want := _mouth if _mouth_t > 0.0 else 0.0
	var out := 0.0
	var over := 0.0
	var across := 0.0
	if _lick >= 0.0:
		_lick += delta
		var u := _lick / LICK_TIME
		want = smoothstep(0.0, 0.16, u) * (1.0 - smoothstep(0.84, 1.0, u))
		out = smoothstep(0.10, 0.24, u) * (1.0 - smoothstep(0.78, 0.92, u)) # tongue forward
		over = smoothstep(0.20, 0.34, u) * (1.0 - smoothstep(0.70, 0.82, u)) # up onto the lip
		across = lerpf(-1.0, 1.0, smoothstep(0.26, 0.76, u)) # from one corner to the other
		if u >= 1.0:
			_lick = -1.0
	_open = lerpf(_open, want, 1.0 - exp(-18.0 * delta))
	_shape("mund_auf", _open)
	_shape("zunge_vor", out * (1.0 - over))
	_shape("zunge_mitte", out * over * (1.0 - absf(across)))
	_shape("zunge_rechts", out * over * maxf(-across, 0.0))
	_shape("zunge_links", out * over * maxf(across, 0.0))
