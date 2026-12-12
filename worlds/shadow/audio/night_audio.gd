class_name NightAudio
extends Node3D
## The night soundscape, driven by the same wind the grass shows (FX).
##
## Layers (sounds are synthesised by tools/gen_audio.gd):
##  - Wind body + howl: 2D stereo beds. Loudness, low-pass cutoff and howl
##    pitch follow wind strength, the gust at the listener and passing wind
##    waves; the stereo balance follows where the wind comes from.
##  - Grass: four rustle sources ~7 m around the listener (upwind, downwind,
##    left, right). Each is as loud as the wind wave at its own spot, so you
##    hear a wave hiss toward you through the grass and pass by.
##  - Crickets: individual 3D crickets in the field that fall silent when you
##    come close, plus a soft distant chorus; strong wind quiets them.
##  - Owl: now and then, far away, from a random direction.
##  - Crows: their calls come from CrowFlock (bus "Crows", audio/crow/*.wav).
##  - Footsteps: a soft soil pat (heel + toe) per stride, louder when sprinting,
##    softer crouching; a heavier one on landing. No grass swish: it sounded
##    harsh and unnatural; the pat alone reads as walking on soft ground.

@export_group("Mix (dB)")
@export var master_db := 0.0
@export var overall_db := -9.0 ## added to every group below (keeps the relative mix)
@export var wind_db := -6.0
@export var ground_wind_db := -5.0 ## extra wind cut on foot; flying keeps the full wind
@export var grass_db := 1.0
@export var crickets_db := -16.0
@export var chorus_db := -27.0
@export var owl_db := -16.0
@export var crows_db := -10.0 ## crow calls (CrowFlock plays them on this bus)
@export var steps_db := -8.0
@export var footsteps := false ## off for now: no step/landing sound the user liked yet
@export_group("Crickets")
@export var cricket_count := 6
@export var cricket_radius := Vector2(9.0, 32.0) ## min/max distance from the listener
@export var cricket_shy_distance := 3.5 ## they stop chirping when you are this close
@export_group("Owl")
@export var owl_interval := Vector2(35.0, 110.0) ## seconds between calls

const GEN := "res://worlds/shadow/audio/gen/"

var _wind_low: AudioStreamPlayer
var _wind_howl: AudioStreamPlayer
var _chorus: AudioStreamPlayer
var _rustles: Array[AudioStreamPlayer3D] = []
var _crickets: Array[Dictionary] = []
var _steps: Array[AudioStream] = []
var _land: AudioStream
var _step_player: AudioStreamPlayer3D
var _owl: AudioStreamPlayer3D
var _owl_streams: Array[AudioStream] = []
var _owl_timer := 20.0

var _lp_wind: AudioEffectLowPassFilter
var _bp_howl: AudioEffectBandPassFilter
var _pan_wind: AudioEffectPanner
var _lp_grass: AudioEffectLowPassFilter
var _intensity := 0.0 # smoothed wind loudness at the listener
var _ground_cut := 0.0 # smoothed dB offset for the wind: ground_wind_db on foot, 0 in flight
var _stride := 0.0
var _hooked: Player


func _ready() -> void:
	_setup_buses()
	_wind_low = _bed("wind_low", "Wind")
	_wind_howl = _bed("wind_howl", "WindHowl")
	_chorus = _bed("night_chorus", "Night")
	var rustle := _load_loop("grass_rustle")
	for i in 4:
		var p := _player3d(rustle, "Grass", 6.0, 40.0)
		p.play(randf() * 10.0)
		_rustles.append(p)
	for i in 6:
		_steps.append(load(GEN + "step_grass_%d.wav" % i))
	_land = load(GEN + "land_grass.wav")
	_step_player = _player3d(null, "Steps", 2.0, 25.0)
	_step_player.max_polyphony = 4
	_owl = _player3d(null, "Distant", 12.0, 400.0)
	_owl_streams = [load(GEN + "owl_call.wav"), load(GEN + "owl_hoot.wav")]
	_owl_timer = randf_range(12.0, 30.0)
	var kinds := ["cricket_field_a", "cricket_field_b", "cricket_field_c", "cricket_trill"]
	for i in cricket_count:
		var p := _player3d(_load_loop(kinds[i % kinds.size()]), "Crickets", 3.0, 45.0)
		p.pitch_scale = randf_range(0.92, 1.1)
		p.attenuation_filter_cutoff_hz = 6000.0 # air takes the top off at distance
		p.attenuation_filter_db = -12.0
		_crickets.append({"p": p, "gain": 0.0, "quiet": 0.0, "placed": false})


func _setup_buses() -> void:
	# Master -> Night (ambience) / Wind / WindHowl / Grass / Crickets / Steps / Distant(reverb)
	_bus("Wind", wind_db)
	_lp_wind = AudioEffectLowPassFilter.new()
	_lp_wind.cutoff_hz = 400.0
	_pan_wind = AudioEffectPanner.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Wind"), _lp_wind)
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Wind"), _pan_wind)
	_bus("WindHowl", wind_db - 8.0)
	_bp_howl = AudioEffectBandPassFilter.new()
	_bp_howl.cutoff_hz = 800.0
	_bp_howl.resonance = 0.6
	AudioServer.add_bus_effect(AudioServer.get_bus_index("WindHowl"), _bp_howl)
	var pan2 := AudioEffectPanner.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index("WindHowl"), pan2)
	_bus("Grass", grass_db)
	# Grass gets only a little brighter in strong wind; never hissy.
	_lp_grass = AudioEffectLowPassFilter.new()
	_lp_grass.cutoff_hz = 1200.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Grass"), _lp_grass)
	_bus("Night", chorus_db)
	_bus("Crickets", crickets_db)
	_bus("Steps", steps_db)
	var lp_steps := AudioEffectLowPassFilter.new()
	lp_steps.cutoff_hz = 450.0 # footsteps are felt more than heard: keep them low
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Steps"), lp_steps)
	_bus("Distant", owl_db)
	var verb := AudioEffectReverb.new()
	verb.room_size = 0.9
	verb.damping = 0.6
	verb.wet = 0.35
	verb.dry = 0.8
	verb.predelay_msec = 60.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Distant"), verb)
	_bus("Crows", crows_db)
	var air := AudioEffectReverb.new() # open air: a short, faint tail
	air.room_size = 0.6
	air.damping = 0.7
	air.wet = 0.14
	air.dry = 0.95
	air.predelay_msec = 40.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Crows"), air)
	AudioServer.set_bus_volume_db(0, master_db)
	var lim := AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(0, lim)


func _bus(name: String, db: float) -> void:
	var idx := AudioServer.get_bus_index(name)
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, name)
		AudioServer.set_bus_send(idx, "Master")
	AudioServer.set_bus_volume_db(idx, db + overall_db)


func _load_loop(name: String) -> AudioStream:
	var s: AudioStreamWAV = load(GEN + name + ".wav")
	s = s.duplicate()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = int(s.get_length() * s.mix_rate)
	return s


func _bed(name: String, bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = _load_loop(name)
	p.bus = bus
	p.volume_db = -40.0
	add_child(p)
	p.play(randf() * 8.0)
	return p


func _player3d(stream: AudioStream, bus: String, unit: float, max_d: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.bus = bus
	p.unit_size = unit
	p.max_distance = max_d
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.panning_strength = 1.0
	p.top_level = true
	add_child(p)
	return p


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var lpos := cam.global_position
	var lxz := Vector2(lpos.x, lpos.z)
	var s := clampf((FX.wind_strength - 0.08) / (FX.wind_storm - 0.08), 0.0, 1.0)
	var gust := FX.wind_gust_at(lxz)
	var wave := FX.wind_wave_at(lxz)
	var target := s * (0.45 + 0.55 * gust * gust) + 0.45 * wave * s + 0.01
	# Fast attack, slower release: gusts arrive suddenly and die away.
	var k := 1.0 - exp(-delta * (3.0 if target > _intensity else 0.8))
	_intensity = lerpf(_intensity, target, k)
	var i := _intensity

	# Wind body: louder and brighter as it picks up.
	# A calm night is almost silent: the body only builds with real wind.
	# On foot the wind sits a little lower; in flight it gets its full level.
	var bird := cam.get_parent() as BirdCam
	var flying := bird != null and bird.active
	_ground_cut = lerpf(_ground_cut, 0.0 if flying else ground_wind_db, 1.0 - exp(-delta * 1.5))
	_wind_low.volume_db = linear_to_db(0.015 + 0.85 * pow(i, 1.4)) + _ground_cut
	_lp_wind.cutoff_hz = 90.0 + 600.0 * i * i
	# Howl: only in real wind, its resonance rises with strength.
	_wind_howl.volume_db = linear_to_db(0.002 + 0.35 * pow(i, 2.0)) + _ground_cut
	_bp_howl.cutoff_hz = 280.0 + 280.0 * i + 50.0 * sin(Time.get_ticks_msec() * 0.0003)
	_wind_howl.pitch_scale = 0.92 + 0.1 * i
	_lp_grass.cutoff_hz = 380.0 + 1100.0 * pow(i, 1.5) # weak wind: a low murmur
	# Stereo: wind coming from your right is louder in the right ear.
	var right := cam.global_basis.x
	var from := -FX.wind_dir_now
	_pan_wind.pan = clampf(from.dot(Vector2(right.x, right.z)), -1.0, 1.0) * 0.35

	# Grass rustle around the listener, each source following the wave at its spot.
	var d := FX.wind_dir_now
	var offsets := [d * 7.0, -d * 7.0, Vector2(-d.y, d.x) * 7.0, Vector2(d.y, -d.x) * 7.0]
	for n in 4:
		var at: Vector2 = lxz + offsets[n]
		var p := _rustles[n]
		var gy := lpos.y - 1.0
		p.global_position = Vector3(at.x, gy, at.y)
		var w := FX.wind_wave_at(at)
		var g := FX.wind_gust_at(at)
		var loud := s * (0.2 + 0.45 * g * g) + w * (0.25 + 0.55 * s) + 0.004
		p.volume_db = lerpf(p.volume_db, linear_to_db(loud), 1.0 - exp(-delta * 4.0))
		p.pitch_scale = 0.92 + 0.08 * loud

	# Night chorus: quieter in strong wind (masked, and insects shelter).
	_chorus.volume_db = linear_to_db(lerpf(1.0, 0.35, s))

	_update_crickets(delta, lpos, s)
	_update_owl(delta, lpos)
	_update_steps(delta)


func _update_crickets(delta: float, lpos: Vector3, s: float) -> void:
	var player_pos := lpos
	if is_instance_valid(FX.player):
		player_pos = FX.player.global_position
	for c in _crickets:
		var p: AudioStreamPlayer3D = c.p
		var rel := Vector2(p.global_position.x - lpos.x, p.global_position.z - lpos.z)
		if not c.placed or rel.length() > cricket_radius.y * 1.3:
			_place_cricket(c, lpos)
			continue
		# Shy: go quiet when the player comes near, resume a while later.
		var near := Vector2(p.global_position.x - player_pos.x, p.global_position.z - player_pos.z).length()
		if near < cricket_shy_distance:
			c.quiet = randf_range(5.0, 12.0)
		c.quiet = maxf(c.quiet - delta, 0.0)
		var want := 0.0 if c.quiet > 0.0 else lerpf(1.0, 0.4, s)
		c.gain = move_toward(c.gain, want, delta * (4.0 if want < c.gain else 0.3))
		p.volume_db = linear_to_db(maxf(c.gain, 0.0005))


func _place_cricket(c: Dictionary, lpos: Vector3) -> void:
	var p: AudioStreamPlayer3D = c.p
	var a := randf() * TAU
	var r := randf_range(cricket_radius.x, cricket_radius.y)
	var x := lpos.x + cos(a) * r
	var z := lpos.z + sin(a) * r
	var y := _ground(x, z) + 0.1
	p.global_position = Vector3(x, y, z)
	c.gain = 0.0
	c.placed = true
	if not p.playing:
		p.play(randf() * 10.0)


func _update_owl(delta: float, lpos: Vector3) -> void:
	_owl_timer -= delta
	if _owl_timer > 0.0:
		return
	_owl_timer = randf_range(owl_interval.x, owl_interval.y)
	var a := randf() * TAU
	var r := randf_range(70.0, 140.0)
	var x := lpos.x + cos(a) * r
	var z := lpos.z + sin(a) * r
	_owl.global_position = Vector3(x, _ground(x, z) + 8.0, z)
	_owl.stream = _owl_streams[0 if randf() < 0.7 else 1]
	_owl.pitch_scale = randf_range(0.95, 1.05)
	_owl.play()


func _update_steps(delta: float) -> void:
	if not footsteps:
		return
	var p := FX.player as Player
	if not is_instance_valid(p):
		return
	if p != _hooked:
		_hooked = p
		p.landed.connect(_on_landed)
	var feet := p.global_position + Vector3(0, 0.2, 0)
	_step_player.global_position = feet
	var hv := Vector2(p.velocity.x, p.velocity.z).length()
	var on_floor := p.is_on_floor()
	# Strides: one step sound per stride length travelled.
	if not on_floor or hv < 0.3:
		_stride = 0.0
		return
	var stride_len := 0.55 if p.is_crouching else (1.6 if p.is_sprinting else 1.15)
	_stride += hv * delta
	if _stride >= stride_len:
		_stride -= stride_len
		_step_player.stream = _steps[randi() % _steps.size()]
		_step_player.pitch_scale = randf_range(0.9, 1.0)
		var vol := clampf(hv / 8.0, 0.25, 1.0) * (0.4 if p.is_crouching else 1.0)
		_step_player.volume_db = linear_to_db(vol)
		_step_player.play()


func _on_landed(impact_speed: float) -> void:
	if impact_speed < 2.0:
		return
	_step_player.stream = _land
	_step_player.pitch_scale = randf_range(0.9, 1.05)
	_step_player.volume_db = linear_to_db(clampf(impact_speed / 8.0, 0.3, 1.0))
	_step_player.play()


func _ground(x: float, z: float) -> float:
	var w := get_tree().current_scene
	if w and w.has_node("Terrain"):
		return (w.get_node("Terrain") as Terrain).get_height(x, z)
	return 0.0
