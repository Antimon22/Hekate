class_name LobbyFireSound
extends AudioStreamPlayer3D
## The fire in the lobby's glass orb, made live from noise (no sound files):
## a low roar that breathes, the whoosh of the flames, a little hiss, and
## crackling: small ticks, in bursts, now and then a loud snap.
## The lobby sets `heat` (about 0.7..1.8) every frame from the flicker.

const RATE := 22050.0

var heat := 1.0
var _pb: AudioStreamGeneratorPlayback
var _roar := 0.0
var _roar2 := 0.0
var _body_a := 0.0
var _body_b := 0.0
var _hiss_lp := 0.0
var _breath := 0.6
var _breath_to := 0.6
var _breath_t := 0.0
var _burst := 0.5 ## how busy the crackling is right now
var _burst_to := 0.5
var _burst_t := 0.0
var _tick := 0.0 ## envelope of the small ticks
var _snap := 0.0 ## envelope of a loud snap
var _snap_lp := 0.0


func _ready() -> void:
	var g := AudioStreamGenerator.new()
	g.mix_rate = RATE
	g.buffer_length = 0.25
	stream = g
	unit_size = 7.0
	max_distance = 45.0
	volume_db = 2.0
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(n)
	var dt := 1.0 / RATE
	var h := clampf(heat, 0.3, 2.0)
	var tick_rate := (30.0 + 50.0 * h) * dt
	var snap_rate := (0.4 + 0.8 * h) * dt
	for i in n:
		# slow wandering: the fire breathes, the crackling comes in bursts
		_breath_t -= dt
		if _breath_t <= 0.0:
			_breath_to = randf_range(0.35, 1.0)
			_breath_t = randf_range(0.3, 1.2)
		_breath += (_breath_to - _breath) * 0.0004
		_burst_t -= dt
		if _burst_t <= 0.0:
			_burst_to = randf_range(0.1, 1.0)
			_burst_t = randf_range(0.2, 1.5)
		_burst += (_burst_to - _burst) * 0.001
		var white := randf() * 2.0 - 1.0
		# roar: deep, twice low-passed noise
		_roar += (white - _roar) * 0.012
		_roar2 += (_roar - _roar2) * 0.03
		var s := _roar2 * 9.0 * _breath * (0.5 + 0.5 * h)
		# whoosh: a band of noise, brighter when it flares
		_body_a += (white - _body_a) * (0.12 + 0.08 * _breath)
		_body_b += (_body_a - _body_b) * 0.02
		s += (_body_a - _body_b) * 0.35 * _breath * h
		# hiss
		_hiss_lp += (white - _hiss_lp) * 0.5
		s += (white - _hiss_lp) * 0.025 * h
		# crackle: tiny sharp ticks...
		if randf() < tick_rate * (0.3 + 1.4 * _burst):
			_tick = maxf(_tick, randf_range(0.05, 1.0) ** 2.0)
		_tick *= 0.93
		s += white * _tick * 0.55
		# ...and now and then a loud snap with a little body to it
		if randf() < snap_rate:
			_snap = randf_range(0.6, 1.0)
		_snap *= 0.9965
		_snap_lp += (white - _snap_lp) * 0.35
		s += _snap_lp * _snap * 0.6
		s = clampf(s, -1.0, 1.0)
		buf[i] = Vector2(s, s)
	_pb.push_buffer(buf)
