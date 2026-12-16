class_name CrowVisitor
extends Node3D
## A wild crow that visits the crow man: it comes flying from far away, circles
## him, perhaps lands close by and sits with him a while, then flies off again.
## It lives in the world scene and needs nothing from the world but collision;
## the hooks crow_can_perch and crow_grass_height (CrowFlock) are asked if there.
## Not sent over the network: every game has its own visitors for each crow man.

enum State { COME, CIRCLE, DOWN, LAND, SIT, UP, GO }

const FAR := 85.0 ## from this far (if nothing stands in the way)
const CRUISE := 9.5

var player: Player
var state := State.COME
var will_land := true
var _ap: AnimationPlayer
var _t := 0.0 ## in this state
var _vel := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _r := 3.0 ## the circle round him
var _h := 2.4
var _turn := 1.0 ## which way round
var _laps := 2.0
var _angle := 0.0
var _seat: Node3D ## what it lands on (it may move: a boat)
var _spot := Vector3.ZERO ## there, in its own space
var _spot_yaw := 0.0
var _from := Vector3.ZERO
var _sit_time := 12.0
var _act_in := 2.0
var _away := Vector3.ZERO
var _bend := Vector3.ZERO ## off the wall ahead
var _look := 0.0
var _bob := randf() * TAU
var _flaps := AudioStreamPlayer3D.new()
var _voice := AudioStreamPlayer3D.new()
var _beat := 0.0 ## until it changes between flapping and sailing
var _phase := 0.0 ## of the wingbeat
var _call_in := 1.5

static var _calls: AudioStreamRandomizer
static var _wings: AudioStreamRandomizer


func _ready() -> void:
	var model: Node3D = Crow.SCENE.instantiate()
	add_child(model)
	_ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	for n: String in Crow.LOOPS:
		if _ap.has_animation(n):
			_ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = Crow._feather_material(mi.get_active_material(0))
	if _calls == null:
		_calls = _pool("res://art/crow/audio/crow_call_%d.wav", 0)
		_wings = _pool("res://player/crowman/sounds/flap_%d.wav", 1)
	_flaps.stream = _wings
	_flaps.pitch_scale = 1.7 # much smaller wings than his
	_flaps.volume_db = -15.0
	_flaps.unit_size = 3.0
	_flaps.max_distance = 25.0
	_flaps.max_polyphony = 3
	add_child(_flaps)
	_voice.stream = _calls
	_voice.volume_db = -5.0
	_voice.unit_size = 6.0
	_voice.max_distance = 200.0
	add_child(_voice)
	_r = randf_range(2.3, 4.2)
	_h = randf_range(1.7, 2.6)
	_turn = 1.0 if randf() < 0.5 else -1.0
	_laps = randf_range(1.5, 3.2)
	_sit_time = randf_range(9.0, 24.0)
	var way := _way_out()
	global_position = _middle() + way
	_vel = -way.normalized() * CRUISE
	_yaw = atan2(_vel.x, _vel.z)
	_play("fly")
	_ap.seek(randf() * _ap.current_animation_length, true)
	_set_turn()


static func _pool(path: String, first: int) -> AudioStreamRandomizer:
	var r := AudioStreamRandomizer.new()
	r.random_pitch = 1.12
	r.random_volume_offset_db = 2.0
	while ResourceLoader.exists(path % first):
		r.add_stream(-1, load(path % first))
		first += 1
	return r


func _middle() -> Vector3:
	return player.global_position + Vector3.UP * _h


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	if is_instance_valid(player):
		q.exclude = [player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


## A free way through the air from him to far off: out of a hall or a narrow
## street too. If everything is shut in, the longest one, best out of sight.
func _way_out() -> Vector3:
	var best := Vector3.UP * 3.0
	var best_score := -INF
	var start := _middle()
	var cam := get_viewport().get_camera_3d()
	var turn := randf() * TAU
	for k in 48:
		var up := deg_to_rad([9.0, 20.0, 38.0, 62.0][k / 12])
		var a := turn + TAU * (k % 12) / 12.0
		var dir := Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up))
		var hit := _ray(start, start + dir * FAR)
		var free := FAR if hit.is_empty() else start.distance_to(hit.position) - 1.0
		var score := free - k * 0.1
		if free < 50.0 and cam and cam.is_position_in_frustum(start + dir * free):
			score -= 40.0
		if score > best_score:
			best_score = score
			best = dir * maxf(free, 1.0)
	return best


func _play(clip: String, blend := 0.2, speed := 1.0) -> void:
	_ap.play(clip, blend, speed)


func caw() -> void:
	_voice.play()


func _enter(s: State) -> void:
	state = s
	_t = 0.0


## Off it goes (he left, changed, or it has seen enough).
func leave() -> void:
	_laps = 0.0
	if state == State.SIT or state == State.LAND:
		_rise()
	elif state != State.UP and state != State.GO:
		_fly_off()


func _rise() -> void:
	_enter(State.UP)
	_seat = null
	var d := Vector3.FORWARD
	if is_instance_valid(player):
		d = global_position - player.global_position
	_yaw = atan2(d.x, d.z) + randf_range(-0.6, 0.6)
	_vel = Vector3.ZERO
	_play("takeoff", 0.1)


func _fly_off() -> void:
	_enter(State.GO)
	_seat = null
	_away = global_position + Vector3(60, 40, 60)
	if is_instance_valid(player) and player.is_inside_tree():
		_away = _middle() + _way_out() * 1.3
	if randf() < 0.5:
		caw()


func _process(delta: float) -> void:
	_t += delta
	var alone := not is_instance_valid(player) or not player.is_inside_tree()
	if state < State.UP and (alone or not player.visible):
		leave()
	match state:
		State.COME:
			_come(delta)
		State.CIRCLE:
			_circle(delta)
		State.DOWN:
			_down(delta)
		State.LAND:
			_land()
		State.SIT:
			_sit(delta)
		State.UP:
			if _t > 0.35:
				var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw))
				_vel = _vel.move_toward(fwd * 4.0 + Vector3.UP * 3.2, 9.0 * delta)
				global_position += _vel * delta
			if _t > 1.3:
				_play("fly", 0.25)
				if _laps > 0.5 and not alone:
					_enter(State.COME) # once more round him
				else:
					_fly_off()
		State.GO:
			var d := _away - global_position
			_steer(d.normalized() * CRUISE * 1.1, 8.0, delta)
			if alone or d.length() < 3.0 or _t > 25.0 or global_position.distance_to(player.global_position) > 95.0:
				if not alone or _t > 8.0:
					queue_free()
					return
	_wingbeats()
	_set_turn()


func _come(delta: float) -> void:
	var d := _middle() - global_position
	if Vector2(d.x, d.z).length() < _r + 2.5:
		_angle = atan2(-d.z, -d.x)
		_enter(State.CIRCLE)
	else:
		# Not at him but past him, onto the circle.
		var side := Vector3(d.z, 0.0, -d.x).normalized() * _r * _turn
		_steer((d + side).normalized() * CRUISE, 9.0, delta)
	if _t > 40.0:
		_fly_off()


func _circle(delta: float) -> void:
	var mid := _middle()
	var off := global_position - mid
	var a := atan2(off.z, off.x)
	_laps -= absf(angle_difference(_angle, a)) / TAU
	_angle = a
	var out := Vector3(cos(a), 0.0, sin(a))
	var along := Vector3(-out.z, 0.0, out.x) * _turn
	var r := _r + sin(_t * 0.7 + _bob) * 0.5
	var want := along * 5.6 + out * (r - Vector2(off.x, off.z).length()) * 2.2 \
		+ Vector3(player.velocity.x, 0.0, player.velocity.z)
	want.y = (mid.y + sin(_t * 1.1 + _bob) * 0.45 - global_position.y) * 1.6
	_steer(want, 24.0, delta)
	_call_in -= delta
	if _call_in <= 0.0:
		_call_in = randf_range(3.0, 8.0)
		if randf() < 0.6:
			caw()
	if _laps > 0.0 and _t < 25.0:
		return
	if will_land and Vector2(player.velocity.x, player.velocity.z).length() < 2.0 and _find_spot():
		_enter(State.DOWN)
	elif _t > 12.0 or not will_land:
		_fly_off()
	else:
		_laps = 0.6 # he is running, or there is no place: round again


## A level place one to four metres from him, where he (or you) can see it.
func _find_spot() -> bool:
	var scene := get_tree().current_scene
	var feet := player.global_position
	var front := -player.body.global_basis.z
	for k in 24:
		var dir := front.rotated(Vector3.UP, randfn(0.0, 0.9))
		var at := feet + dir * randf_range(1.5, 4.0)
		if not _ray(feet + Vector3.UP * 1.4, at + Vector3.UP * 1.4).is_empty():
			continue # behind a wall
		var hit := _ray(at + Vector3.UP * 2.2, at + Vector3.DOWN * 1.8)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.8 or hit.collider is CharacterBody3D or not hit.collider is Node3D:
			continue
		if scene and scene.has_method("crow_can_perch") and not scene.crow_can_perch(hit):
			continue
		var free := true
		for o: CrowVisitor in get_tree().get_nodes_in_group("crow_visitors"):
			if o != self and o._seat and o._seat_point().distance_to(hit.position) < 0.8:
				free = false
		if free:
			_seat = hit.collider
			_spot = _seat.to_local(hit.position)
			return true
	return false


func _seat_point() -> Vector3:
	return _seat.to_global(_spot) if is_instance_valid(_seat) else global_position


func _down(delta: float) -> void:
	if not is_instance_valid(_seat) or _t > 9.0:
		_fly_off()
		return
	var d := _seat_point() - global_position
	var flat := Vector2(d.x, d.z).length()
	var want := Vector3(d.x, 0.0, d.z).normalized() * lerpf(2.2, 6.0, clampf(flat / 6.0, 0.0, 1.0))
	want.y = clampf((d.y + 0.35 + flat * 0.25) * 2.2, -3.2, 2.0)
	_steer(want, 20.0, delta, false)
	if _ap.current_animation == "fly" and _vel.y < -0.8:
		_play("glide", 0.3)
	if flat < 1.2 and absf(d.y) < 1.3:
		_enter(State.LAND)
		_from = global_position
		_play("land", 0.15)


func _land() -> void:
	if not is_instance_valid(_seat):
		_rise()
		return
	var u := clampf(_t / 0.55, 0.0, 1.0)
	global_position = _from.lerp(_seat_point(), u * u * (3.0 - 2.0 * u))
	_roll = lerpf(_roll, 0.0, 0.2)
	_pitch = lerpf(_pitch, 0.0, 0.2)
	if _t > 26.0 / 24.0:
		_enter(State.SIT)
		_act_in = randf_range(0.6, 2.0)
		_spot_yaw = _yaw
		_play("idle", 0.3)


func _sit(delta: float) -> void:
	if not is_instance_valid(_seat):
		_rise()
		return
	global_position = _seat_point()
	_roll = 0.0
	_pitch = 0.0
	var d := player.global_position - global_position
	var flat := Vector2(d.x, d.z).length()
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if _t > _sit_time or flat > 13.0 or flat < 0.55 or (speed > 6.5 and flat < 3.5):
		_laps = 1.3 if flat < 13.0 and randf() < 0.45 else 0.0
		will_land = false
		_rise()
		return
	_act_in -= delta
	if not _ap.is_playing():
		_play("idle", 0.25)
	elif _act_in <= 0.0 and _ap.current_animation == "idle":
		_act_in = randf_range(1.2, 4.5)
		var w := randf()
		if w < 0.35:
			_play("peck")
		elif w < 0.6:
			_play("look_around")
		elif w < 0.85: # turns to him with a little hop
			_spot_yaw = atan2(d.x, d.z) + randf_range(-0.5, 0.5)
			_play("hop", 0.1)
		else:
			caw()
	_yaw = lerp_angle(_yaw, _spot_yaw, 1.0 - exp(-7.0 * delta))


## Fly toward a wanted velocity, clear of walls and the ground.
func _steer(want: Vector3, pull: float, delta: float, clear := true) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = 0.08
		_bend = Vector3.ZERO
		if clear:
			var hit := _ray(global_position, global_position + _vel.normalized() * 3.5)
			if not hit.is_empty():
				_bend = (hit.normal as Vector3) * 9.0 + Vector3.UP * 3.0
			var scene := get_tree().current_scene
			var above := 1.1
			if scene and scene.has_method("crow_grass_height"):
				above += scene.crow_grass_height()
			if not _ray(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * above).is_empty():
				_bend += Vector3.UP * 5.0
	_vel = _vel.move_toward(want + _bend, pull * delta)
	global_position += _vel * delta
	var before := _yaw
	if Vector2(_vel.x, _vel.z).length() > 0.4:
		_yaw = lerp_angle(_yaw, atan2(_vel.x, _vel.z), 1.0 - exp(-8.0 * delta))
	var turn := angle_difference(before, _yaw) / maxf(delta, 1e-4)
	_roll = lerpf(_roll, clampf(-turn * 0.3, -0.75, 0.75), 1.0 - exp(-5.0 * delta))
	_pitch = lerpf(_pitch, clampf(_vel.y * 0.07, -0.4, 0.45), 1.0 - exp(-4.0 * delta))
	# Flap in bouts, sail in between.
	_beat -= delta
	if _beat <= 0.0 and state != State.DOWN:
		if _ap.current_animation == "fly" and _vel.y < 0.8:
			_play("glide", 0.35)
			_beat = randf_range(0.5, 1.4)
		else:
			_play("fly", 0.3, randf_range(0.95, 1.1))
			_beat = randf_range(1.4, 3.2)


## A soft clap with every beat of the wings.
func _wingbeats() -> void:
	if _ap.current_animation not in ["fly", "takeoff"] or _ap.current_animation_length <= 0.0:
		return
	var u := _ap.current_animation_position / _ap.current_animation_length
	if u < _phase:
		_flaps.play()
	_phase = u


func _set_turn() -> void:
	global_basis = Basis.from_euler(Vector3(-_pitch, _yaw, _roll))
