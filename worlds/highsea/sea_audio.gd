extends AudioStreamPlayer
## The sound of the open sea, made live from noise (no sound files): wind
## that gusts and, in a storm, howls in the rigging; the sea washing along
## the hull; rain; thunder rolling in after lightning.
## The world sets wind, sea and rain (0..1) and calls thunder().

const RATE := 22050.0

var wind := 0.25
var sea := 0.3
var rain := 0.0
var groan := 0.0 ## 0..1: the giant passing below
var _groan_ph := 0.0
var _pb: AudioStreamGeneratorPlayback
var _t := 0.0
var _gust := 0.5
var _gust_to := 0.5
var _gust_t := 0.0
var _lp := 0.0 # wind body
var _bp_low := 0.0 # howl (state-variable filter)
var _bp_band := 0.0
var _sea_lp := 0.0
var _sea_lp2 := 0.0
var _rain_lp := 0.0
var _brown := 0.0
var _thunder: Array = [] # [samples until it starts (negative = playing), strength, age]


func _ready() -> void:
	var g := AudioStreamGenerator.new()
	g.mix_rate = RATE
	g.buffer_length = 0.25
	stream = g
	volume_db = -4.0
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback


## Thunder after `delay` seconds; strength 0..1 (1 = close: a crack first).
func thunder(delay: float, strength: float) -> void:
	_thunder.append([int(delay * RATE), strength, 0])


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(n)
	var dt := 1.0 / RATE
	var w2 := wind * wind
	for i in n:
		_t += dt
		_gust_t -= dt
		if _gust_t <= 0.0:
			_gust_to = randf_range(0.25, 1.0)
			_gust_t = randf_range(0.4, 2.0) * (1.4 - wind)
		_gust += (_gust_to - _gust) * 0.00025
		var white := randf() * 2.0 - 1.0
		_brown = (_brown + white * 0.02) * 0.997

		# Wind: low-passed noise whose brightness follows the gusts...
		var g := _gust * (0.4 + wind)
		_lp += (white - _lp) * (0.015 + 0.09 * g)
		var s := _lp * (0.25 + 0.9 * wind) * (0.5 + g)
		# ...and a howl: a narrow band of noise sliding with the gusts.
		var f := 2.0 * sin(PI * (260.0 + 700.0 * g) / RATE)
		var high := white - _bp_low - 0.06 * _bp_band
		_bp_band += f * high
		_bp_low += f * _bp_band
		s += _bp_band * 0.012 * w2 * g

		# The sea along the hull: deep noise swelling with the waves.
		_sea_lp += (white - _sea_lp) * 0.02
		_sea_lp2 += (_sea_lp - _sea_lp2) * 0.05
		var swell := 0.55 + 0.45 * sin(_t * 0.9) * sin(_t * 0.37 + 1.0)
		s += _sea_lp2 * (1.6 + sea * 4.0) * swell

		# Rain: bright hiss.
		_rain_lp += (white - _rain_lp) * 0.3
		s += (white - _rain_lp) * 0.22 * rain

		# Thunder.
		for th in _thunder:
			if th[0] > 0:
				th[0] -= 1
				continue
			th[2] += 1
			var age: float = th[2] * dt
			var env: float = exp(-age / 2.2) * (1.0 - exp(-age * 6.0))
			var roll: float = 0.6 + 0.4 * sin(age * 3.1) * sin(age * 1.3 + 0.5)
			s += _brown * 9.0 * th[1] * env * roll
			if th[1] > 0.75 and age < 0.25:
				s += white * 0.6 * th[1] * exp(-age / 0.05)
		# Something huge below: a deep, slowly bending moan under a rumble.
		if groan > 0.001:
			var hz := 38.0 + 9.0 * sin(_t * 0.23) + 5.0 * sin(_t * 0.61)
			_groan_ph += TAU * hz * dt
			var tone := sin(_groan_ph) + 0.45 * sin(_groan_ph * 2.01) + 0.2 * sin(_groan_ph * 3.03)
			var swell2 := 0.55 + 0.45 * sin(_t * 0.4)
			s += (tone * 0.32 + _brown * 4.0) * groan * swell2
		buf[i] = Vector2(s, s) * 0.8
	_pb.push_buffer(buf)
	_thunder = _thunder.filter(func(th: Array) -> bool: return th[2] * dt < 9.0)
