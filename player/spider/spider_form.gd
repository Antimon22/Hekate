class_name SpiderForm
extends Node3D
## The spider woman (profile "spider"): her body, and how she moves. The Player
## hands its physics over to drive() while this profile is on; she walks, runs
## (Shift), crouches (Ctrl) and jumps like the others, and has a thread:
##
##   left mouse  shoots one at what the crosshair points at (4 to 45 m). She
##               turns her back to it, shoots, and sticks the near end to the ground.
##   E           climbs onto a thread close by; W / S walk along it, at its far
##               end she jumps up onto what it hangs from; Space jumps off.
##   walls       walk against a slope that is too steep to stand on, or a wall: she
##               goes up it, round its edges and along it; Space jumps off.
##
## On another player's puppet the same node only shows her (_show_remote): what
## she does comes with the player's flags (net_bits), her threads as "spider"
## events (Net hands them to net_event).
## Model space: she looks along +Z, so this node is turned half round (the
## player's body looks along -Z). It also tilts her with the ground or thread.

enum State { GROUND, CROUCH_JUMP, AIR, LANDING, LOOKING, TURNING, SHOOTING, GLUING, CLIMBING, THREAD, LEAVING, CLING }

const MODEL := preload("res://art/spider/spider_woman.glb")
const CLIPS := "res://player/spider/clips.json"
const SIZE := 2.3 / 2.6 ## the model is 2.6 m tall, she is 2.3 m
const GRAVITY := 17.0
const JUMP_SPEED := 8.2
const REACH := Vector2(4.0, 45.0) ## how far a thread goes
const MAX_THREADS := 5
const STAND := Vector2(0.45, 2.2) ## capsule radius, height
const CROUCHED := 1.7
const STEEP := 0.7 ## normal.y below this is a wall to her, above it ground
const OVERHANG := -0.3 ## as far as she leans out over nothing
const BELLY := 0.5 ## from here she feels for the wall

var player: Player
var anim: AnimationPlayer
var feet: SpiderFeet
var aim: SpiderAim
var face: SpiderFace
var sound: SpiderSound
var clips: Dictionary
var state := State.GROUND
var threads: Array[SpiderThread] = []
var thread: SpiderThread ## the one she is making or standing on
var s := 0.0 ## where on it, metres from its near end
var message := ""
var landing_spot := Vector3.INF ## where the leap from a thread's end goes

var _ids := {} # SpiderThread -> number, the same in every game
var _next_id := 1
var _along := 1.0 ## +1: she looks toward the thread's far end
var _t := 0.0
var _target := Vector3.ZERO
var _normal := Vector3.UP
var _from := Vector3.ZERO
var _from_yaw := 0.0
var _from_tilt := Vector2.ZERO
var _leap := Vector3.ZERO
var _aimed_leap := false
var _shot := false
var _tilt := Vector2.ZERO ## x pitch (nose up), y roll
var _last_pos := Vector3.INF
var _share_t := 0.0
var _shape := CapsuleShape3D.new()
var _old_shape: Shape3D
var _was_captured := false
var _queue := {} ## wishes from the keys until the next physics step
var _old_yaw := 0.0
var _up := Vector3.UP ## away from what she walks on
var _crawl := Vector3.ZERO ## her speed on a wall
var _bend := {} ## from one face to another: from, from_up, to, up, t, time
var _let_go := 0.0 ## > 0: she just jumped off a wall


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	clips = JSON.parse_string(FileAccess.get_file_as_string(CLIPS))
	var m := MODEL.instantiate() as Node3D
	m.scale = Vector3.ONE * SIZE
	add_child(m)
	anim = m.find_children("*", "AnimationPlayer", true, false)[0]
	for n: String in clips:
		if anim.has_animation(n) and clips[n].schleife:
			anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		mi.extra_cull_margin = 2.0
	var sk := m.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	feet = SpiderFeet.new() # first the feet: the body may sink a little with them
	feet.form = self
	sk.add_child(feet)
	aim = SpiderAim.new()
	sk.add_child(aim)
	face = SpiderFace.new()
	face.model = m
	add_child(face)
	sound = SpiderSound.new()
	sound.form = self
	add_child(sound)
	anim.play("idle")
	_apply_tilt()
	if player.is_remote:
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--spiderwatch="):
				var w := preload("res://player/spider/spider_tests.gd").new()
				w.watched = self
				w.dir = a.get_slice("=", 1)
				add_child(w)
		return
	# Her own capsule while she is on; the player's comes back afterwards.
	var col := player.get_node("Collision") as CollisionShape3D
	_old_shape = col.shape
	col.shape = _shape
	_set_height(STAND.y)
	player.is_crouching = false
	var hint := SpiderHint.new()
	hint.form = self
	add_child(hint)
	for a in OS.get_cmdline_user_args():
		if (a.begins_with("--spidertest") or a.begins_with("--feettest") or a.begins_with("--walltest")) and not get_tree().root.has_meta("spidertest"):
			get_tree().root.set_meta("spidertest", true)
			var t := preload("res://player/spider/spider_tests.gd").new()
			t.dir = a.get_slice("=", 1) if "=" in a else ""
			get_tree().root.add_child.call_deferred(t)


## Another profile is picked: give the player its own shape back (Player.apply_profile).
func leave() -> void:
	for t in threads:
		if is_instance_valid(t):
			t.queue_free()
	threads.clear()
	if player.is_remote or _old_shape == null:
		return
	var col := player.get_node("Collision") as CollisionShape3D
	col.shape = _old_shape
	col.position.y = (_old_shape as CapsuleShape3D).height * 0.5
	player.is_crouching = false
	Net.send_event("spider", [[]])


func _exit_tree() -> void:
	for t in threads: # a puppet that went away takes its threads along
		if is_instance_valid(t):
			t.queue_free()


func _set_height(h: float) -> void:
	_shape.radius = STAND.x
	_shape.height = h
	(player.get_node("Collision") as CollisionShape3D).position.y = h * 0.5


# ------------------------------------------------------------------- keys ----

func _unhandled_input(event: InputEvent) -> void:
	if player.is_remote or Net.typing or not player.visible or not player.is_physics_processing():
		return
	if event.is_action_pressed("web_shoot") and (_was_captured or not event is InputEventMouseButton):
		_queue.shoot = true # the click that catches the mouse does not shoot
	elif event.is_action_pressed("web_climb"):
		_queue.climb = true
	elif event.is_action_pressed("jump"):
		_queue.jump = true


func _process(delta: float) -> void:
	_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if player.is_remote:
		_show_remote(delta)
		return
	if not threads.is_empty():
		_share_t -= delta
		if _share_t <= 0.0:
			_share() # again now and then: for those who joined or arrived later


## What the camera looks at, for the thread.
func crosshair() -> Dictionary:
	var cam := player.rig.cam
	var a := cam.global_position
	return ray(a, a - cam.global_basis.z * (REACH.y + player.rig.third_distance))


## Can a thread hold there? Not on something that moves (Highsea's boat).
func can_hold(hit: Dictionary) -> bool:
	if hit.is_empty() or hit.collider is AnimatableBody3D \
			or not (hit.collider is StaticBody3D or hit.collider is CSGShape3D):
		return false
	var d := (hit.position as Vector3).distance_to(player.global_position)
	return d >= REACH.x and d <= REACH.y


func ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q)


# ---------------------------------------------------------------- commands ----

func _jump(wish: Vector3) -> void:
	# (Off the floor for a moment, over an edge or a bump, she can still push off.)
	if state == State.GROUND and not player.is_crouching:
		_go(State.CROUCH_JUMP)
		anim.play("jump_start", 0.08)
		anim.speed_scale = 1.6
		player.jumped.emit()
	elif state == State.CLING:
		_let_go = 0.45
		player.velocity = _up * 5.0 + Vector3.UP * 4.5 + _crawl * 0.4
		_aimed_leap = false
		_go(State.AIR)
		_play("jump_air", 0.15)
		player.jumped.emit()
	elif state == State.THREAD:
		var r := wish if wish.length() > 0.1 else forward()
		leave_thread(r.normalized() * 4.5 + Vector3.UP * 6.5, false)


func shoot(hit: Dictionary) -> bool:
	if state != State.GROUND or not player.is_on_floor():
		return false
	if not can_hold(hit):
		var far: bool = hit.is_empty() or (hit.position as Vector3).distance_to(player.global_position) > REACH.x
		message = "Da hält kein Faden" if far else "Zu nah"
		return false
	var under := ray(player.global_position + Vector3.UP, player.global_position + Vector3.DOWN)
	if under and under.collider is AnimatableBody3D:
		message = "Hier schwankt der Boden"
		return false
	_target = hit.position
	_normal = hit.normal
	_go(State.LOOKING)
	_play("idle", 0.25)
	return true


## [distance, thread, place on it] of the nearest thread she can step onto.
func nearest_thread() -> Array:
	var best := [INF, null, 0.0]
	var at := player.global_position
	for f in threads:
		if not f.fixed or f.length() < 3.2:
			continue
		for i in 41:
			var q: float = lerpf(1.15, f.length() - 1.15, i / 40.0)
			var p := f.point_at(q)
			var h := p.y - at.y
			var w := Vector2(p.x - at.x, p.z - at.z).length()
			if h > -1.0 and h < 2.2 and w < 4.0 and w + absf(h) < best[0]:
				best = [w + absf(h), f, q]
	return best


func climb() -> bool:
	if state != State.GROUND or not player.is_on_floor():
		return false
	var b := nearest_thread()
	if b[1] == null:
		message = "Kein Faden in der Nähe"
		return false
	thread = b[1]
	s = b[2]
	# She turns in the leap to where you look, so W goes on; up the thread if unclear.
	_along = 1.0 if (Basis(Vector3.UP, player.rig.yaw) * Vector3.FORWARD).dot(thread.tangent_at(s)) >= -0.3 else -1.0
	_from = player.global_position
	_from_yaw = player.body.rotation.y
	_from_tilt = _tilt
	player.velocity = Vector3.ZERO
	_go(State.CLIMBING)
	anim.play("rope_on", 0.12)
	anim.speed_scale = 1.0
	return true


func leave_thread(v: Vector3, aimed: bool) -> void:
	_leap = v
	_aimed_leap = aimed
	_go(State.LEAVING)
	anim.play("rope_off", 0.12)
	anim.speed_scale = 1.25


# ------------------------------------------------------------------ moving ----

func forward() -> Vector3:
	return -player.body.global_basis.z


func _play(n: String, blend := 0.2, speed := 1.0) -> void:
	if anim.current_animation != n:
		anim.play(n, blend)
	anim.speed_scale = speed


func _go(to: State) -> void:
	state = to
	_t = 0.0


static func _yaw_of(v: Vector3) -> float:
	return atan2(-v.x, -v.z)


func _on_thread() -> bool:
	return state in [State.CLIMBING, State.THREAD, State.LEAVING]


## One physics step of the local player. wish: where the keys point, in the world.
func drive(delta: float, wish: Vector3, running: bool, crouching: bool) -> void:
	_t += delta
	var at := player.global_position
	if _on_thread() and (not is_instance_valid(thread) or at.distance_to(_last_pos) > 3.0):
		if is_instance_valid(thread):
			thread.release()
		_go(State.AIR) # put somewhere else (a door, a fall): not on the thread any more
	if state == State.CLING and at.distance_to(_last_pos) > 3.0:
		_go(State.AIR)
	_let_go -= delta
	if _queue.has("shoot"):
		shoot(crosshair())
	if _queue.has("climb"):
		climb()
	if _queue.has("jump"):
		_jump(wish)
	_queue.clear()
	var look := 0.75
	var shooting := 0.0
	var tilt := Vector2.ZERO
	var cam := player.rig.cam
	var look_point := cam.global_position - cam.global_basis.z * 20.0
	aim.shoot_point = _target
	player.is_sprinting = running and wish.length() > 0.1 and state in [State.GROUND, State.THREAD, State.CLING]
	if state != State.GROUND:
		_crouch(false)
	match state:
		State.GROUND:
			_ground(delta, wish, running, crouching)
			look = 0.45 if running and wish.length() > 0.1 else 0.8
			tilt = _ground_tilt()
		State.CROUCH_JUMP:
			_move(Vector3(player.velocity.x, 0.0, player.velocity.z), delta, false)
			tilt = _ground_tilt()
			if _t >= clips.jump_start.absprung / 1.6:
				player.velocity.y = JUMP_SPEED
				_aimed_leap = false
				_go(State.AIR)
		State.AIR:
			if anim.current_animation != "jump_air" and (not anim.is_playing() or anim.current_animation != "jump_start"):
				_play("jump_air", 0.25)
			var v := player.velocity
			if not _aimed_leap:
				var w := wish * maxf(3.0, Vector2(v.x, v.z).length())
				v.x = move_toward(v.x, w.x, 5.0 * delta)
				v.z = move_toward(v.z, w.z, 5.0 * delta)
			else: # up past the edge first, then over it and down onto the spot
				var over := at.y - landing_spot.y
				var flat := (landing_spot - at) * Vector3(1, 0, 1)
				if over < 0.1:
					if v.y > 0.0:
						flat = flat.limit_length(0.3)
					else:
						_aimed_leap = false # missed it: steer freely
				else:
					flat /= maxf((v.y + sqrt(v.y * v.y + 2.0 * GRAVITY * over)) / GRAVITY, 0.05)
				if _aimed_leap:
					v.x = flat.x
					v.z = flat.z
			v.y = maxf(v.y - GRAVITY * delta, -player.max_fall_speed)
			player.velocity = v
			if (_aimed_leap or wish.length() > 0.1) and Vector2(v.x, v.z).length() > 1.0:
				_turn_to(_yaw_of(v), 4.0, delta)
			player.move_and_slide()
			if _catch_wall(wish):
				pass
			elif player.is_on_floor() and _t > 0.1:
				if _aimed_leap: # she meant this spot, do not slide off the far side
					player.velocity = Vector3.ZERO
				_go(State.LANDING)
				anim.play("jump_land", 0.08)
				anim.speed_scale = 1.15
				player.landed.emit(maxf(-v.y, 0.0))
		State.LANDING:
			var v := player.velocity.lerp(Vector3.ZERO, 1.0 - exp(-7.0 * delta))
			_move(Vector3(v.x, 0.0, v.z), delta, false)
			tilt = _ground_tilt()
			if _t > 0.42 or (_t > 0.2 and wish.length() > 0.1):
				_go(State.GROUND)
		State.LOOKING:
			look_point = _target
			look = 1.0
			tilt = _ground_tilt()
			_move(Vector3.ZERO, delta)
			if _t > 0.4:
				_go(State.TURNING)
		State.TURNING:
			look_point = _target
			look = 1.0
			tilt = _ground_tilt()
			_move(Vector3.ZERO, delta)
			var away := wrapf(_yaw_of(at - _target) - player.body.rotation.y, -PI, PI)
			var step: float = deg_to_rad(absf(clips.turn_l.grad)) * 1.35 * delta
			if absf(away) <= step or _t > 2.5:
				player.body.rotation.y += away
				_go(State.SHOOTING)
				_shot = false
				anim.play("web_shoot", 0.18)
				anim.speed_scale = 1.0
			else:
				_play("turn_l" if away > 0.0 else "turn_r", 0.12, 1.35)
				player.body.rotation.y += signf(away) * step
		State.SHOOTING:
			look_point = _target
			look = 1.0
			shooting = smoothstep(0.0, 0.35, _t)
			tilt = _ground_tilt()
			_move(Vector3.ZERO, delta)
			if not _shot and _t >= clips.web_shoot.schuss:
				_shot = true
				_clear_line()
				thread = _new_thread(_next_id, _target, _normal, aim.tip)
				_next_id += 1
				_share()
			if _shot and _t >= clips.web_shoot.dauer and thread.arrived:
				_go(State.GLUING)
				anim.play("web_attach", 0.1)
		State.GLUING:
			look = 0.5
			look_point = at - forward() * 1.3 # a glance back and down
			shooting = 1.0 - smoothstep(0.0, 0.3, _t)
			tilt = _ground_tilt()
			_move(Vector3.ZERO, delta)
			if not thread.fixed and _t >= clips.web_attach.klebt:
				var p := aim.tip
				var h := ray(p + Vector3.UP, p + Vector3.DOWN * 1.5)
				thread.glue(h.position if h else p, h.normal if h else Vector3.UP)
				_share()
			if _t >= clips.web_attach.dauer:
				_go(State.GROUND)
		State.CLIMBING:
			var c: Dictionary = clips.rope_on
			var q := clampf((_t - c.absprung) / (c.landung - c.absprung), 0.0, 1.0)
			var to := thread.point_at(s)
			player.global_position = _from.lerp(to, q) + Vector3.UP * 4.0 * q * (1.0 - q) * maxf(0.5, (to.y - _from.y) * 0.5 + 0.4)
			var e := smoothstep(0.0, 1.0, clampf(_t / c.landung, 0.0, 1.0))
			player.body.rotation.y = lerp_angle(_from_yaw, _yaw_of(_thread_dir()), e)
			tilt = _from_tilt.lerp(Vector2(_thread_pitch(), 0.0), e)
			_tilt = tilt
			if q >= 1.0:
				if thread.load_s < 0.0:
					thread.press(s, 2.2)
				player.global_position = thread.point_at(s)
			if _t >= c.dauer:
				_go(State.THREAD)
		State.THREAD:
			_walk_thread(delta, wish, running)
			tilt = Vector2(_thread_pitch(), 0.0)
		State.CLING:
			_climb_wall(delta, wish, running)
			look = 0.0
		State.LEAVING:
			tilt = Vector2(_thread_pitch(), 0.0)
			player.global_position = thread.point_at(s)
			if _t >= clips.rope_off.absprung / 1.25:
				thread.release()
				player.velocity = _leap
				_go(State.AIR)
				_play("jump_air", 0.2)
	if is_instance_valid(thread) and not thread.fixed and state in [State.SHOOTING, State.GLUING]:
		thread.end = aim.tip
	_last_pos = player.global_position
	if state != State.CLING:
		_up = _tip(_up, Vector3.UP, 1.0 - exp(-10.0 * delta))
	_pose(delta, tilt, look, look_point, shooting)


## The thread will run from the ground behind her, flatter than she looked:
## it sticks to the first thing in its way instead of going through it.
func _clear_line() -> void:
	var foot := Vector3(aim.tip.x, player.global_position.y + 0.3, aim.tip.z)
	var h := ray(foot, _target)
	if can_hold(h) and (h.position as Vector3).distance_to(_target) > 0.4:
		_target = h.position
		_normal = h.normal


func _move(v: Vector3, delta: float, smooth := true) -> void:
	if smooth:
		player.velocity.x = move_toward(player.velocity.x, v.x, 30.0 * delta)
		player.velocity.z = move_toward(player.velocity.z, v.z, 30.0 * delta)
	else:
		player.velocity.x = v.x
		player.velocity.z = v.z
	player.velocity.y = player.velocity.y - GRAVITY * delta if not player.is_on_floor() else -0.5
	player.move_and_slide()


func _turn_to(yaw: float, sharp: float, delta: float) -> void:
	player.body.rotation.y = lerp_angle(player.body.rotation.y, yaw, 1.0 - exp(-sharp * delta))


func _crouch(want: bool) -> void:
	if want == player.is_crouching:
		return
	if not want and player.test_move(player.global_transform, Vector3.UP * (STAND.y - CROUCHED)):
		return # something overhead
	player.is_crouching = want
	_set_height(CROUCHED if want else STAND.y)


func _ground(delta: float, wish: Vector3, running: bool, crouching: bool) -> void:
	_aimed_leap = false
	if not crouching and wish.length() > 0.1:
		var wall := _wall_ahead(wish.normalized())
		if wall:
			_cling_to(wall)
			return
	if not player.is_on_floor() and _t > 0.1:
		var under := ray(player.global_position + Vector3.UP * 0.6, player.global_position + Vector3.DOWN * 0.9)
		if _holds(under) and under.normal.y < STEEP and under.normal.y > 0.2:
			_cling_to(under) # over the brim and down a steep slope
			return
	if not player.is_on_floor() and _t > 0.15 and not player.test_move(player.global_transform, Vector3.DOWN * 0.5):
		_go(State.AIR)
		return
	_crouch(crouching)
	var clip := "crouch_walk" if player.is_crouching else ("run" if running else "walk")
	var speed: float = clips[clip].tempo * SIZE
	var first := player.rig.mode == CameraRig.Mode.FIRST
	var turn_rate: float = deg_to_rad(absf(clips.turn_l.grad))
	if wish.length() > 0.1:
		var v := wish * speed
		if first:
			_turn_to(player.rig.yaw, 12.0, delta) # eight legs also go sideways and back
		else:
			var w := wrapf(_yaw_of(wish) - player.body.rotation.y, -PI, PI)
			if absf(w) > 1.2 and Vector2(player.velocity.x, player.velocity.z).length() < 1.0 and not player.is_crouching:
				_play("turn_l" if w > 0.0 else "turn_r", 0.12, 2.0)
				player.body.rotation.y += signf(w) * minf(absf(w), turn_rate * 2.0 * delta)
				_move(Vector3.ZERO, delta)
				return
			player.body.rotation.y += clampf(w, -6.0 * delta, 6.0 * delta)
			v = forward() * speed * wish.length() * clampf(cos(w), 0.3, 1.0)
		_move(v, delta)
		var now := Vector2(player.velocity.x, player.velocity.z)
		var back := first and now.dot(Vector2(forward().x, forward().z)) < -0.3 * speed
		_play(clip, 0.18, clampf(now.length() / speed, 0.35, 1.3) * (-1.0 if back else 1.0))
	else:
		_move(Vector3.ZERO, delta)
		var w := wrapf(player.rig.yaw - player.body.rotation.y, -PI, PI) if first else 0.0
		if absf(w) > 0.6 or (absf(w) > 0.05 and anim.current_animation in ["turn_l", "turn_r"]):
			_play("turn_l" if w > 0.0 else "turn_r", 0.12, 1.6) # looking round: she follows
			player.body.rotation.y += signf(w) * minf(absf(w), turn_rate * 1.6 * delta)
		elif Vector2(player.velocity.x, player.velocity.z).length() < 0.8:
			_play("crouch" if player.is_crouching else "idle", 0.25)


# ------------------------------------------------------------------- walls ----

## Which way is up for her now (the camera stands off the wall with it).
func surface_up() -> Vector3:
	return _up


## On a wall: worlds that lift or push the player leave her alone then.
func clinging() -> bool:
	return state == State.CLING


## a turned toward b, also if they point opposite ways.
static func _tip(a: Vector3, b: Vector3, k: float) -> Vector3:
	if a.dot(b) > 0.99999:
		return b
	if a.dot(b) < -0.999:
		a = (a + Vector3(0.05, 0.0, 0.03)).normalized()
	return a.slerp(b, k).normalized()


## From flat ground to the surface she is on: directions are kept as if flat,
## so "against the wall" becomes "up the wall".
func _arc() -> Basis:
	return Basis(Quaternion(Vector3.UP, _up)) if _up.dot(Vector3.UP) > -0.999 else Basis.IDENTITY


func _holds(hit: Dictionary) -> bool:
	return not hit.is_empty() and not hit.collider is AnimatableBody3D \
			and (hit.collider is StaticBody3D or hit.collider is CSGShape3D)


## Something steep in front of her, wide and high enough to walk up, and no stairs.
func _wall_ahead(dir: Vector3) -> Dictionary:
	var at := player.global_position
	var side := dir.cross(Vector3.UP)
	var hits: Array[Dictionary] = []
	for o: Vector3 in [Vector3.UP * 0.45, Vector3.UP * 1.05, Vector3.UP * 0.75 + side * 0.3, Vector3.UP * 0.75 - side * 0.3]:
		var h := ray(at + o, at + o + dir * 1.7)
		if not _holds(h) or h.normal.y > STEEP or h.normal.y < OVERHANG or h.normal.dot(dir) > -0.35:
			return {}
		hits.append(h)
	if hits[0].position.distance_to(at + Vector3.UP * 0.45) > STAND.x + 0.35:
		return {}
	var n: Vector3 = (hits[0].normal + hits[1].normal).normalized()
	if absf((hits[1].position - hits[0].position).normalized().dot(n)) > 0.4:
		return {} # the faces of steps: their edges lie on another slope than they do
	return hits[0]


## In the air against something: she gets hold of it.
func _catch_wall(wish: Vector3) -> bool:
	if _let_go > 0.0 or _aimed_leap or player.is_on_floor():
		return false
	for i in player.get_slide_collision_count():
		var c := player.get_slide_collision(i)
		var n := c.get_normal()
		if n.y > STEEP or n.y < OVERHANG or not (n.y > 0.35 or wish.dot(-n) > 0.3):
			continue
		if n.y < 0.35 and _wall_ahead((-n * Vector3(1, 0, 1)).normalized()).is_empty():
			continue # only the edge of a step, or a post
		var h := ray(c.get_position() + n * 0.4, c.get_position() - n * 0.4)
		if _holds(h) and h.normal.y < STEEP and h.normal.y > OVERHANG:
			_cling_to(h)
			return true
	return false


func _cling_to(hit: Dictionary) -> void:
	_crawl = Vector3.ZERO
	_go(State.CLING)
	_bend_to(hit, 4.0)


## Over an edge or into a corner: from this face to that one.
func _bend_to(hit: Dictionary, speed: float) -> void:
	var at := player.global_position
	_bend = {from = at, from_up = _up, to = hit.position, up = hit.normal, t = 0.0,
		time = clampf(at.distance_to(hit.position) / maxf(speed, 1.5), 0.16, 0.5)}


## The surface under her as a whole, from five places: single stones stick out.
func _face(at: Vector3, f: Vector3, middle: Vector3) -> Vector3:
	var r := f.cross(_up)
	var p: Array = []
	for d: Vector3 in [f, -f, r, -r]:
		var a := at + _up * BELLY + d * 0.55
		var h := ray(a, a - _up * (BELLY + 0.7))
		p.append(h.position if h else null)
	if p[0] == null or p[1] == null or p[2] == null or p[3] == null:
		return middle
	var n: Vector3 = ((p[2] as Vector3) - p[3]).cross((p[0] as Vector3) - p[1]).normalized()
	if n.dot(_up) < 0.0:
		n = -n
	return n if n.dot(_up) > 0.35 else middle


func _climb_wall(delta: float, wish: Vector3, running: bool) -> void:
	var clip := "run" if running else "walk"
	var speed: float = clips[clip].tempo * SIZE * 0.9
	var first := player.rig.mode == CameraRig.Mode.FIRST
	if first:
		_turn_to(player.rig.yaw, 10.0, delta)
	elif wish.length() > 0.1:
		_turn_to(_yaw_of(wish), 9.0, delta)
	if not _bend.is_empty():
		_bend.t += delta
		var u := clampf(_bend.t / _bend.time, 0.0, 1.0)
		var e := smoothstep(0.0, 1.0, u)
		_up = _tip(_bend.from_up, _bend.up, e)
		player.global_position = (_bend.from as Vector3).lerp(_bend.to, e) + _up * 0.15 * sin(PI * u)
		_play("walk", 0.15, 1.2)
		if u >= 1.0:
			_bend = {}
			_crawl = _arc() * wish * speed
			if _up.y > STEEP + 0.05:
				_stand_up()
		return
	var want := _arc() * wish * speed
	_crawl = _crawl.move_toward(want, 30.0 * delta)
	_crawl -= _up * _crawl.dot(_up)
	var at := player.global_position
	var belly := at + _up * BELLY
	var go := _crawl.length()
	var d := _crawl / go if go > 0.15 else Vector3.ZERO
	if d != Vector3.ZERO:
		var h := ray(belly, belly + d * (0.6 + go * delta))
		if h and h.normal.dot(d) < -0.35:
			if _holds(h) and h.normal.y > OVERHANG and h.normal.dot(_up) < 0.8:
				_bend_to(h, go)
				return
			if h.normal.dot(_up) < 0.5: # a ceiling, or something that moves
				var lip := _over_lip(belly, d)
				if lip:
					_bend_to(lip, go)
					return
				_crawl = Vector3.ZERO
				go = 0.0
	var next := belly + _crawl * delta
	var under := ray(next, next - _up * (BELLY + 0.6))
	if _holds(under):
		var n := _face(under.position, d if d != Vector3.ZERO else _arc() * forward(), under.normal)
		if n.y < OVERHANG and _crawl.y * signf(n.y - _up.y + 0.001) < 0.0 and d != Vector3.ZERO and n.y < _up.y:
			var lip := _over_lip(belly, d)
			if lip:
				_bend_to(lip, go)
				return
			_crawl = Vector3.ZERO # it leans out too far
		else:
			at += _crawl * delta
			at += _up * (under.position - at).dot(_up) * (1.0 - exp(-16.0 * delta))
			_up = _tip(_up, n, 1.0 - exp(-9.0 * delta))
	else: # the edge: feel round it
		var o := next - _up * (BELLY + 0.35) + d * 0.1
		var round_ := ray(o, o - d * 1.3) if d != Vector3.ZERO else {}
		if _holds(round_) and round_.normal.y > OVERHANG:
			_bend_to(round_, go)
			return
		_crawl = Vector3.ZERO
		if not ray(belly, belly - _up * (BELLY + 0.8)):
			_go(State.AIR) # nothing left to hold on to
			return
	player.global_position = at
	player.velocity = _crawl
	if go > 0.3:
		var back := first and wish.dot(forward()) < -0.3
		_play(clip, 0.18, clampf(_crawl.length() / speed, 0.35, 1.2) * (-1.0 if back else 1.0))
	else:
		_play("idle", 0.25)
	if _up.y > STEEP + 0.08:
		_stand_up()


## Something juts out above her, not too far: the front of it.
func _over_lip(belly: Vector3, d: Vector3) -> Dictionary:
	for out: float in [0.5, 0.9, 1.3, 1.7]:
		var a := belly + _up * out
		if ray(belly, a):
			return {}
		if ray(a, a + d * 1.3):
			continue
		for on: float in [0.9, 1.2, 0.7]:
			var h := ray(a + d * on, a + d * on - _up * (out + 0.3))
			if _holds(h) and h.normal.y > OVERHANG:
				return h
	return {}


## Back on ground she can stand on.
func _stand_up() -> void:
	player.global_position += Vector3.UP * (0.05 + STAND.x * (1.0 / maxf(_up.y, 0.5) - 1.0))
	player.velocity = Vector3(_crawl.x, 0.0, _crawl.z)
	_go(State.GROUND)


## Puppet: what is it on? The nearest steep face round its place.
func _feel_wall(delta: float) -> void:
	var at := player.global_position
	var best := ray(at + _up * 0.7, at - _up * 0.6)
	if best.is_empty() or _up.y > STEEP:
		var near := INF
		for i in 16:
			var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0) + Vector3.DOWN * (0.6 if i % 2 else 0.0)
			var h := ray(at - d * 0.7, at + d * 0.5)
			if h and h.normal.y < STEEP and at.distance_to(h.position) < near:
				near = at.distance_to(h.position)
				best = h
	if best:
		_up = _tip(_up, _face(at, _arc() * forward(), best.normal), 1.0 - exp(-9.0 * delta))


func _thread_dir() -> Vector3:
	return thread.tangent_at(s) * _along


func _thread_pitch() -> float:
	return asin(clampf(_thread_dir().y, -0.95, 0.95))


func _walk_thread(delta: float, wish: Vector3, running: bool) -> void:
	var v := _thread_dir()
	var go := 0.0
	if wish.length() > 0.1:
		var along := Vector3(v.x, 0.0, v.z).normalized().dot(wish)
		go = signf(along) if absf(along) > 0.25 else 0.0
	var factor := 2.4 if running else 1.55
	var speed: float = clips.rope_walk.tempo * SIZE * factor
	s += go * _along * speed * delta
	if absf(go) > 0.0:
		if anim.current_animation != "rope_walk":
			anim.play("rope_walk", 0.2)
		anim.speed_scale = factor * go
	else:
		_play("rope_idle", 0.3)
	var l := thread.length()
	if s > l - 1.02:
		s = l - 1.02
		if go * _along > 0.0:
			_off_the_top()
	elif s < 1.0:
		s = 1.0
		if go * _along < 0.0:
			leave_thread((-thread.direction() * Vector3(1, 0, 1)).normalized() * 3.0 + Vector3.UP * 3.5, false)
	thread.press(s)
	_turn_to(_yaw_of(v), 9.0, delta)
	player.velocity = v * go * speed # for the camera and the other games
	player.global_position = thread.point_at(s)


## At the far end: onto what is above or behind the place it hangs from.
func _off_the_top() -> void:
	var r := (thread.direction() * Vector3(1, 0, 1)).normalized()
	var best := {}
	var most := 0
	for i in 9: # the spot with the most level ground round it, on this side first
		var p := thread.target + r * (0.4 + 0.2 * i) + Vector3.UP * 3.0
		var h := ray(p, p + Vector3.DOWN * 4.5)
		if h.is_empty() or h.normal.y < 0.7 or h.position.y < thread.target.y - 1.0:
			continue
		var room := 1
		for d: Vector3 in [r * 0.5, -r * 0.5, r * 1.0, -r * 1.0]:
			var g := ray(h.position + d + Vector3.UP, h.position + d + Vector3.DOWN)
			if g and absf(g.position.y - h.position.y) < 0.4:
				room += 1
		if room > most:
			most = room
			best = h
	if most > 0:
		landing_spot = best.position
		var high := maxf(landing_spot.y - player.global_position.y, 0.0) + 0.9
		leave_thread(Vector3.UP * sqrt(2.0 * GRAVITY * high), true)
		return
	message = "Hier geht es nicht weiter. Leertaste: abspringen"


# ---------------------------------------------------------------- her pose ----

## The slope under her eight feet: x pitch (nose up), y roll.
func _ground_tilt() -> Vector2:
	var at := player.global_position
	var f := forward()
	var r := f.cross(Vector3.UP)
	var h: Array[float] = []
	for d: Vector3 in [f, -f, r, -r]:
		var hit := ray(at + d * 0.9 + Vector3.UP * 0.9, at + d * 0.9 + Vector3.DOWN * 0.9)
		h.append(hit.position.y - at.y if hit else 0.0)
	return Vector2(clampf(atan2(h[0] - h[1], 1.8), -0.5, 0.5), clampf(atan2(h[2] - h[3], 1.8), -0.4, 0.4))


func _pose(delta: float, tilt: Vector2, look: float, look_point: Vector3, shooting: float) -> void:
	_tilt = _tilt.lerp(tilt, 1.0 - exp(-9.0 * delta))
	_apply_tilt()
	# In the air and on a thread the clips know best.
	feet.want = 0.0 if state == State.AIR or _on_thread() else 1.0
	var k := 1.0 - exp(-6.0 * delta)
	aim.look_point = look_point
	aim.look_weight = lerpf(aim.look_weight, look, k)
	aim.shoot_weight = shooting
	aim.slope = _tilt.x
	if state == State.CLING: # her torso keeps leaning toward the sky
		aim.slope = clampf(asin(clampf((_arc() * forward()).y, -1.0, 1.0)), -0.9, 0.9)
	feet.up = _up


func _apply_tilt() -> void:
	basis = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -_tilt.x) * Basis(Vector3.BACK, -_tilt.y)
	if _up.y < 0.99999:
		var b := player.body.global_basis.orthonormalized()
		basis = b.inverse() * _arc() * b * basis


## What is she standing on, for the sound of her feet? A world may tell
## (ground_is_soft(collider) -> bool); hard otherwise.
func on_soft_ground() -> bool:
	var scene := get_tree().current_scene
	if scene == null or not scene.has_method("ground_is_soft"):
		return false
	var at := player.global_position
	var hit := ray(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.6)
	return not hit.is_empty() and scene.ground_is_soft(hit.collider)


# ------------------------------------------------------------------- co-op ----

## Four more bits in the player's flags: what she is doing.
func net_bits() -> int:
	return state


func _new_thread(id: int, to: Vector3, n: Vector3, from: Vector3) -> SpiderThread:
	var t := SpiderThread.new()
	t.target = to
	t.target_normal = n
	t.end = from
	var world := player.owner if player.owner else player.get_parent()
	world.add_child(t)
	threads.append(t)
	_ids[t] = id
	while threads.size() > MAX_THREADS:
		var old: SpiderThread = threads.pop_front()
		_ids.erase(old)
		old.queue_free()
	return t


## Tell the other games every thread I have. They make theirs match, so one
## kind of message does for new, glued and gone, and for players who come later.
func _share() -> void:
	_share_t = 4.0
	var list := []
	for t in threads:
		list.append([_ids[t], t.target, t.target_normal, t.end, t.fixed])
	Net.send_event("spider", [list])


## Puppet: its player's threads (see _share).
func net_event(args: Array) -> void:
	var have := {}
	for t in threads:
		have[_ids[t]] = t
	for e: Array in args[0]:
		var t: SpiderThread = have.get(e[0])
		have.erase(e[0])
		if t == null:
			t = _new_thread(e[0], e[1], e[2], e[3])
			t.arrived = e[4] # hung there before I came: no flight
			thread = t
		if e[4] and not t.fixed:
			t.glue(e[3], Vector3.UP)
	for id: int in have: # gone
		var t: SpiderThread = have[id]
		threads.erase(t)
		_ids.erase(t)
		t.queue_free()


## Puppet: what its player is doing now.
func apply_bits(bits: int) -> void:
	var to := clampi(bits & 15, 0, State.size() - 1) as State
	if to == state:
		return
	var was_on := _on_thread()
	_go(to)
	if was_on and not _on_thread():
		for t in threads:
			t.release()
	anim.speed_scale = 1.0
	match to:
		State.CROUCH_JUMP: anim.play("jump_start", 0.08, 1.6)
		State.AIR: anim.play("jump_air", 0.2)
		State.LANDING: anim.play("jump_land", 0.08, 1.15)
		State.SHOOTING: anim.play("web_shoot", 0.18)
		State.GLUING: anim.play("web_attach", 0.1)
		State.CLIMBING: anim.play("rope_on", 0.12)
		State.LEAVING: anim.play("rope_off", 0.12, 1.25)


func _show_remote(delta: float) -> void:
	_t += delta
	var v := player.velocity
	var speed := Vector2(v.x, v.z).length()
	var tilt := Vector2.ZERO
	var shooting := 0.0
	var look_point := player.global_position + forward() * 10.0 + Vector3.UP * 2.0
	var turned := wrapf(player.body.rotation.y - _old_yaw, -PI, PI) / maxf(delta, 0.001)
	_old_yaw = player.body.rotation.y
	var last: SpiderThread = threads.back() if not threads.is_empty() else null
	if last:
		aim.shoot_point = last.target
	match state:
		State.GROUND, State.LOOKING, State.TURNING:
			tilt = _ground_tilt()
			if speed > 0.4:
				var clip := "crouch_walk" if player.is_crouching else ("run" if player.is_sprinting else "walk")
				var back := v.dot(forward()) < -0.3 * speed
				_play(clip, 0.18, clampf(speed / (clips[clip].tempo * SIZE), 0.35, 1.3) * (-1.0 if back else 1.0))
			elif absf(turned) > 0.6:
				_play("turn_l" if turned > 0.0 else "turn_r", 0.12, 1.3)
			else:
				_play("crouch" if player.is_crouching else "idle", 0.25)
		State.SHOOTING:
			tilt = _ground_tilt()
			shooting = smoothstep(0.0, 0.35, _t) if last else 0.0
		State.GLUING:
			tilt = _ground_tilt()
			shooting = 1.0 - smoothstep(0.0, 0.3, _t)
		State.CLIMBING, State.THREAD, State.LEAVING:
			var best := INF
			for t in threads:
				var q := clampf((player.global_position - t.end).dot(t.direction()), 1.0, maxf(t.length() - 1.0, 1.0))
				var d := t.point_at(q).distance_to(player.global_position)
				if t.fixed and d < best:
					best = d
					thread = t
					s = q
			if best < 2.5:
				_along = 1.0 if forward().dot(thread.direction()) >= 0.0 else -1.0
				tilt = Vector2(_thread_pitch(), 0.0)
				if state == State.THREAD:
					thread.press(s)
			if state == State.THREAD:
				if v.length() > 0.4:
					_play("rope_walk", 0.2, v.length() / (clips.rope_walk.tempo * SIZE) * (1.0 if v.dot(forward()) >= 0.0 else -1.0))
				else:
					_play("rope_idle", 0.3)
	if last and not last.fixed and state in [State.SHOOTING, State.GLUING]:
		last.end = aim.tip
	if state == State.CLING:
		_feel_wall(delta)
		if v.length() > 0.4:
			_play("run" if player.is_sprinting else "walk", 0.18, clampf(v.length() / (clips["run" if player.is_sprinting else "walk"].tempo * SIZE), 0.35, 1.3))
		else:
			_play("idle", 0.25)
	else:
		_up = _tip(_up, Vector3.UP, 1.0 - exp(-10.0 * delta))
	_pose(delta, tilt, 0.0 if state == State.CLING else 0.5, look_point, shooting)
