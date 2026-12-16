class_name CrowmanSound
extends Node3D
## Everything the crow man sounds like. It only listens to the Player and to his
## feet, so it works for another player's puppet as well. Files and where they
## come from: player/crowman/sounds/LICENSES.md (tools/make_crowman_sounds.py).

const DIR := "res://player/crowman/sounds/"
const FILES := {step_hard = 10, step_soft = 8, rustle = 6, flap = 5, jump = 3, land = 3, crouch = 3, rise = 2,
	croak = 4, hup = 3, grumble = 3, knock = 3}
const LOUD := {step_hard = -11.0, step_soft = -10.0, rustle = -20.0, flap = -9.0, jump = -9.0, land = -8.0, crouch = -9.0, rise = -12.0,
	croak = -6.0, hup = -8.0, grumble = -9.0, knock = -16.0}
const VOICE := ["croak", "hup", "grumble", "knock"] ## from the beak, one at a time
const FEET := ["DEF-toe.L", "DEF-toe.R"]

var player: Player
var skeleton: Skeleton3D
var count := {} ## how often each was played (tests)
var _players := {}
var _flutter := AudioStreamPlayer3D.new()
var _gust := 0.0
var _feet: PackedInt32Array = []
var _low: PackedFloat32Array = [1.0, 1.0] ## lowest each foot has been lately
var _up: Array[bool] = [false, false]
var _gap := 0.0 ## since the last step
var _crouched := false
var _quiet := 7.0
var _soft := false
var _soft_t := 0.0


func _ready() -> void:
	process_priority = 110 # after the Retarget has put the feet down
	for n: String in FILES:
		var r := AudioStreamRandomizer.new()
		r.random_pitch = 1.1 if n.begins_with("step") else 1.06
		r.random_volume_offset_db = 2.0 if n.begins_with("step") else 1.0
		for i: int in FILES[n]:
			r.add_stream(-1, load(DIR + "%s_%d.wav" % [n, i + 1]))
		var p := AudioStreamPlayer3D.new()
		p.stream = r
		p.max_polyphony = 1 if n in VOICE else 4
		_place(p, Vector3(0, 1.8, 0.2) if n in VOICE else Vector3(0, 0.2 if n.begins_with("step") or n == "land" else 1.1, 0))
		_players[n] = p
	var loop := (load(DIR + "flutter.wav") as AudioStreamWAV).duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = int(loop.get_length() * loop.mix_rate)
	_flutter.stream = loop
	_flutter.volume_db = -80.0
	_place(_flutter, Vector3(0, 1.2, -0.3))
	for b: String in FEET:
		_feet.append(skeleton.find_bone(b))
	player.jumped.connect(_jumped)
	player.landed.connect(_landed)


func _place(p: AudioStreamPlayer3D, at: Vector3) -> void:
	p.unit_size = 7.0
	p.max_db = 0.0 # not louder right at the ear, in first person
	p.max_distance = 60.0
	p.panning_strength = 0.6
	p.position = at
	add_child(p)


func play(n: String, db := 0.0) -> void:
	if n in VOICE:
		for m: String in VOICE:
			_players[m].stop()
		_quiet = randf_range(9.0, 20.0)
	var p: AudioStreamPlayer3D = _players[n]
	p.volume_db = LOUD[n] + db
	p.play()
	count[n] = count.get(n, 0) + 1


func _shown() -> bool:
	return player.visible and is_visible_in_tree()


func _jumped() -> void:
	if not _shown():
		return
	play("jump")
	if randf() < 0.6:
		play("hup")


func _landed(impact: float) -> void:
	if not _shown() or impact < 2.5 or _gap < 0.0: # just a step down, or still bouncing
		return
	play("land", lerpf(-9.0, 1.0, clampf((impact - 2.5) / 11.0, 0.0, 1.0)))
	_up = [false, false] # the feet are down, that was this sound
	_gap = -0.12


func _process(delta: float) -> void:
	if not _shown():
		_flutter.stop()
		return
	var v := Vector3(player.velocity.x, 0.0, player.velocity.z).length()
	_steps(delta, v)
	if player.is_crouching != _crouched:
		_crouched = player.is_crouching
		play("crouch" if _crouched else "rise")
		if _crouched and randf() < 0.4:
			play("grumble", -4.0)
	# The cloak in the wind of a sprint or a long fall.
	var fall := 0.0 if player.grounded() else absf(player.velocity.y)
	var want := clampf((maxf(v, fall) - 5.8) / 5.0, 0.0, 1.0)
	_gust = move_toward(_gust, want, delta * (1.6 if want > _gust else 2.6))
	if _gust > 0.01:
		if not _flutter.playing:
			_flutter.play(randf() * 2.0)
		_flutter.volume_db = linear_to_db(_gust) - 16.0
		_flutter.pitch_scale = 0.85 + 0.3 * _gust
	elif _flutter.playing:
		_flutter.stop()
	# Standing about: a croak, a knock of the beak, a grumble, feathers put in order.
	_quiet -= delta * (1.0 if v < 0.3 else 0.4)
	if _quiet <= 0.0 and player.grounded():
		var w := randf()
		if player.is_crouching:
			play("grumble", -5.0)
		elif w < 0.35:
			play("knock")
		elif w < 0.65:
			play("grumble", -2.0)
		elif w < 0.85:
			play("croak", -2.0)
		else:
			play("rustle", 6.0)
			_quiet = randf_range(6.0, 12.0)


## A step each time a foot that was lifted is down again.
func _steps(delta: float, v: float) -> void:
	_gap += delta
	_soft_t -= delta
	if _soft_t <= 0.0:
		_soft_t = 0.3
		_soft = _on_soft_ground()
	for i in 2:
		var y := skeleton.get_bone_global_pose(_feet[i]).origin.y
		_low[i] = minf(_low[i] + 0.04 * delta, y)
		if not player.grounded():
			_up[i] = false
		elif y > _low[i] + 0.05:
			_up[i] = true
		elif _up[i] and y < _low[i] + 0.022:
			_up[i] = false
			if v > 0.4 and _gap > 0.1:
				_gap = 0.0
				var db := -11.0 if player.is_crouching else (3.0 if player.is_sprinting else 0.0)
				play("step_soft" if _soft else "step_hard", db)
				play("rustle", -4.0 if player.is_crouching else clampf(v - 5.0, -3.0, 3.0))


## Earth and grass, or stone and wood? A world may say (ground_is_soft).
func _on_soft_ground() -> bool:
	var scene := get_tree().current_scene
	if scene == null or not scene.has_method("ground_is_soft"):
		return false
	var at := player.global_position
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.6)
	q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and scene.ground_is_soft(hit.collider)
