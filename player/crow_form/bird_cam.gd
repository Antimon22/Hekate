class_name BirdCam
extends Node3D
## Key 1: free flight as a bird (first person). The player stays where it
## stood; press 1 again to go back to it.
##   mouse / right stick  steer (look where you fly)
##   W                    fly faster (Shift: dive speed), S slow down to a hover
##   A / D                slip sideways (banks the view)
##   Space / Ctrl         climb / sink
## Come down slowly close over a rock or boulder (whatever the world lets a
## crow stand on: CrowFlock.can_perch) and you land on it: you sit
## at crow height, look around and walk a little with W A S D (only on the
## stone, not off its edge). Space takes off again.
## The view banks into turns and bobs a little with the wing beats.
## In the flock (CrowFlock) you cruise at its pace and its stream carries you;
## let go of the controls and it takes you along, the view turning with it.

signal landed(at: Vector3)
signal took_off

enum Phase { FLYING, LANDING, LANDED }

@export var cruise_speed := 9.0
@export var fast_speed := 22.0
@export var dive_speed := 38.0 ## W + Shift
@export var climb_speed := 7.0
@export var slip_speed := 6.0
@export var mouse_sensitivity := 0.0022
@export var pad_sensitivity := 2.5
@export var clearance := 0.9 ## lowest height over the ground or the lake
@export var speed_fov_add := 14.0
@export_group("Flock")
## How strongly the flock (CrowFlock.flow_for) carries you once you let go
## of the controls; while you steer it still pulls a little (flock_pull_steering),
## braking with S lets you out of it (to hover or land).
@export var flock_pull := 0.85
@export var flock_pull_steering := 0.1
@export var flock_turn := 1.4 ## how fast the view swings with the flock when you let go
@export_group("Landing")
@export var land_height := 2.2 ## a rock this close below you, and you land
@export var land_max_speed := 14.0 ## ...if you are not faster than this
@export var eye_height := 0.3 ## sitting on the rock, like a crow
@export var land_time := 0.7
@export var walk_speed := 0.6 ## m/s, a crow's walk

var velocity := Vector3.ZERO
var active := false
var phase := Phase.FLYING
var cam: Camera3D
## Steering for scripts and tests: turn by this many radians per second.
var steer := Vector2.ZERO
## The flock that carries you (set by CrowForm); it also knows the world.
var flock: CrowFlock

var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _speed := 0.0
var _base_fov := 80.0
var _beat_t := 0.0
var _beat := 0.0
var _land_from := Vector3.ZERO
var _land_to := Vector3.ZERO
var _land_t := 0.0
var _no_land := 0.0 ## seconds after take-off before landing is possible again
var _walk_t := 0.0
var _walk := 0.0
var _idle := 0.0 ## seconds since you last steered


func _ready() -> void:
	cam = Camera3D.new()
	cam.name = "Camera"
	add_child(cam)
	set_process(false)
	set_process_unhandled_input(false)


## Takes over from `from` (the player's camera): same place, same view,
## launched forward and a little upward.
func enter(from: Camera3D) -> void:
	global_position = from.global_position
	var fwd := -from.global_basis.z
	_yaw = atan2(-fwd.x, -fwd.z)
	_pitch = clampf(asin(clampf(fwd.y, -1.0, 1.0)), -0.6, 0.6)
	_roll = 0.0
	_speed = cruise_speed
	velocity = Vector3(fwd.x, 0.0, fwd.z).normalized() * cruise_speed + Vector3.UP * 5.0
	phase = Phase.FLYING
	_no_land = 1.0
	_base_fov = from.fov
	cam.fov = from.fov
	cam.near = minf(from.near, 0.03) # close to the rock and the crows beside you
	cam.far = from.far
	cam.attributes = from.attributes
	cam.environment = from.environment
	cam.cull_mask = from.cull_mask
	global_basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	cam.make_current()
	active = true
	set_process(true)
	set_process_unhandled_input(true)


func exit() -> void:
	active = false
	phase = Phase.FLYING
	set_process(false)
	set_process_unhandled_input(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch -= event.relative.y * mouse_sensitivity
		_idle = 0.0


func _process(delta: float) -> void:
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	var yaw_before := _yaw
	_yaw = wrapf(_yaw - (look.x * pad_sensitivity + steer.x) * delta, -PI, PI)
	_pitch = clampf(_pitch - (look.y * pad_sensitivity + steer.y) * delta, -1.35, 1.35)
	_no_land = maxf(0.0, _no_land - delta)
	_idle += delta
	if look.length() > 0.1 or steer != Vector2.ZERO or Input.get_vector("move_left", "move_right", "move_back", "move_forward").length() > 0.1 \
			or Input.is_action_pressed("jump") or Input.is_action_pressed("crouch"):
		_idle = 0.0
	match phase:
		Phase.FLYING:
			_fly(delta, yaw_before)
		Phase.LANDING:
			_landing(delta)
		Phase.LANDED:
			_sitting(delta)


func _fly(delta: float, yaw_before: float) -> void:
	var throttle := Input.get_axis("move_back", "move_forward")
	# In the flock: cruise at its pace, and let its stream carry you.
	var flow: Dictionary = flock.flow_for(global_position) if flock else {}
	var target := cruise_speed
	if not flow.is_empty():
		target = clampf((flow.vel as Vector3).length(), 6.0, fast_speed)
	if throttle > 0.1:
		target = dive_speed if Input.is_action_pressed("sprint") else fast_speed
	elif throttle < -0.1:
		target = 0.0
	_speed = move_toward(_speed, target, (10.0 if target > _speed else 14.0) * delta)

	var b := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var slip := Input.get_axis("move_left", "move_right")
	var lift := (1.0 if Input.is_action_pressed("jump") else 0.0) - (1.0 if Input.is_action_pressed("crouch") else 0.0)
	var want := -b.z * _speed + b.x * slip * slip_speed + Vector3.UP * lift * climb_speed
	if not flow.is_empty():
		var letgo := smoothstep(0.6, 2.2, _idle) # your steering holds a while before the flock takes over
		var carry := lerpf(flock_pull_steering, flock_pull, letgo)
		if throttle < -0.1:
			carry = 0.0 # braking (S): out of the stream, e.g. to land on a rock
		var to_stream := ((flow.point as Vector3) - global_position) * 0.6
		var stream_v: Vector3 = (flow.vel as Vector3) + to_stream.limit_length(14.0) # left behind: catch up
		want = want.lerp(stream_v, carry)
		# Unless you use W/S, you always fly at the flock's pace (blending your heading
		# with the stream's would slow you), steering or not; never below 7 m/s.
		var match_speed := 1.0 if absf(throttle) < 0.1 else letgo
		if match_speed > 0.0 and want.length() > 0.1:
			want = want.normalized() * maxf(lerpf(want.length(), stream_v.length(), match_speed), 7.0 * match_speed)
		# Let go and the view swings with the flock, so you feel its turns.
		var v := velocity if velocity.length() > 1.0 else stream_v
		if letgo > 0.0 and v.length() > 1.0:
			var k := 1.0 - exp(-flock_turn * letgo * delta)
			_yaw = lerp_angle(_yaw, atan2(-v.x, -v.z), k)
			_pitch = lerpf(_pitch, clampf(asin(clampf(v.y / v.length(), -1.0, 1.0)) * 0.7, -0.6, 0.6), k)
	velocity = velocity.lerp(want, 1.0 - exp(-3.0 * delta))
	var step := velocity * delta
	# Walls, roofs, rock faces: slide along them instead of flying through.
	var hit := _hit_along(global_position, step)
	if not hit.is_empty():
		var n: Vector3 = hit.normal
		velocity -= n * minf(velocity.dot(n), 0.0)
		global_position = (hit.position as Vector3) + n * 0.25
	else:
		global_position += step

	# Never into the ground, a rock or the lake, never off the map.
	var floor_y := flock.ground(global_position.x, global_position.z, global_position.y)
	var rock := _rock_below()
	if not rock.is_empty():
		floor_y = maxf(floor_y, rock.position.y)
	if global_position.y < floor_y + clearance:
		global_position.y = floor_y + clearance
		velocity.y = maxf(velocity.y, 0.0)
	var ar := flock.area()
	var off := Vector2(global_position.x - ar.center.x, global_position.z - ar.center.z)
	if off.length() > ar.radius:
		off = off.normalized() * float(ar.radius)
		global_position.x = ar.center.x + off.x
		global_position.z = ar.center.z + off.y

	# Close over a rock, not too fast and not climbing: land on it. Where the
	# world has no special perches (any floor will do), only when you mean to:
	# braking (S) or sinking (Ctrl).
	if not rock.is_empty() and _no_land <= 0.0 and lift <= 0.0 \
			and global_position.y - rock.position.y < land_height \
			and velocity.length() < land_max_speed and rock.normal.y > 0.5 \
			and (flock.lands_easily() or lift < 0.0 or _speed < 3.0):
		_start_landing(rock.position)
		return

	# Bank into turns and slips, like a bird leaning on its wings.
	var turn := angle_difference(yaw_before, _yaw) / maxf(get_process_delta_time(), 1e-4)
	var bank := clampf(turn * 0.18 - slip * 0.25, -0.7, 0.7)
	_roll = lerpf(_roll, bank, 1.0 - exp(-4.0 * delta))
	global_basis = Basis.from_euler(Vector3(_pitch, _yaw, _roll))

	# Wing beats: a soft bob while speeding up or climbing, none when gliding.
	var flapping := throttle > 0.1 or lift > 0.1 or _speed < cruise_speed * 0.5
	_beat = lerpf(_beat, 1.0 if flapping else 0.0, 1.0 - exp(-3.0 * delta))
	_beat_t += delta * 7.0
	cam.position = Vector3(0.0, sin(_beat_t) * 0.05 * _beat, 0.0)
	cam.fov = _base_fov + clampf((velocity.length() - cruise_speed) / (dive_speed - cruise_speed), 0.0, 1.0) * speed_fov_add


## Something to stand on (CrowFlock.can_perch: in Shadow a rock) straight
## below, within 6 m: {position, normal}.
func _rock_below() -> Dictionary:
	var from := global_position + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 6.5)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not flock.can_perch(hit):
		return {}
	return hit


func _start_landing(surface: Vector3) -> void:
	phase = Phase.LANDING
	_land_from = global_position
	_land_to = surface + Vector3.UP * eye_height
	_land_t = 0.0
	velocity = Vector3.ZERO
	_speed = 0.0
	landed.emit(surface)


## A short flare down onto the rock: ease in, the view levels out.
func _landing(delta: float) -> void:
	_land_t += delta / land_time
	var u := clampf(_land_t, 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	global_position = _land_from.lerp(_land_to, e) + Vector3.UP * sin(u * PI) * 0.25
	_roll = lerpf(_roll, 0.0, 1.0 - exp(-6.0 * delta))
	_beat = lerpf(_beat, 0.0, 1.0 - exp(-6.0 * delta))
	global_basis = Basis.from_euler(Vector3(_pitch, _yaw, _roll))
	cam.position = Vector3.ZERO
	cam.fov = lerpf(cam.fov, _base_fov, 1.0 - exp(-4.0 * delta))
	if u >= 1.0:
		phase = Phase.LANDED


## On the rock: look around, walk a little with W A S D (a small step bob);
## Space takes off.
func _sitting(delta: float) -> void:
	_beat_t += delta
	global_basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var mv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var moved := false
	if mv.length() > 0.1:
		var feet := global_position - Vector3.UP * eye_height
		var step := Basis(Vector3.UP, _yaw) * Vector3(mv.x, 0.0, mv.y) * walk_speed * delta
		var hit := _rock_at(feet + step, feet.y)
		# Only on the stone, not too steep, no big steps: the edge stops you.
		if not hit.is_empty() and hit.normal.y > 0.7 and absf(hit.position.y - feet.y) < 0.15:
			global_position = hit.position + Vector3.UP * eye_height
			moved = true
	_walk = lerpf(_walk, 1.0 if moved else 0.0, 1.0 - exp(-10.0 * delta))
	_walk_t += delta * 9.0 * _walk
	cam.position = Vector3(sin(_walk_t * 0.5) * 0.012 * _walk, absf(sin(_walk_t)) * 0.02 * _walk + sin(_beat_t * 1.6) * 0.006, 0.0)
	if Input.is_action_pressed("jump"):
		take_off()


## The rock surface at x/z of `p`, searched near height `y`: {position, normal}.
func _rock_at(p: Vector3, y: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 0.5, p.z), Vector3(p.x, y - 0.6, p.z))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not flock.can_perch(hit):
		return {}
	return hit


## What the bird would fly into on this step (not other players): {} if nothing.
func _hit_along(from: Vector3, step: Vector3) -> Dictionary:
	if step.length() < 1e-4:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, from + step + step.normalized() * 0.25)
	if FX.player:
		q.exclude = [(FX.player as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider is CharacterBody3D or not flock.blocks(hit):
		return {}
	return hit


## Up off the rock: a jump into the air, forward the way you look.
func take_off() -> void:
	if phase != Phase.LANDED:
		return
	var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw)) * -1.0
	velocity = Vector3.UP * 6.0 + fwd * 4.0
	_speed = cruise_speed * 0.6
	_pitch = maxf(_pitch, 0.1)
	_no_land = 1.5
	phase = Phase.FLYING
	took_off.emit()
