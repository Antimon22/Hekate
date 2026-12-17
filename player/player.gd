class_name Player
extends CharacterBody3D
## Run & jump controller: acceleration curves, sprint, coyote time,
## jump buffering, variable jump height, heavier fall, hold-to-crouch sneak.

signal jumped
signal landed(impact_speed: float)

@export_group("Movement")
@export var walk_speed := 5.36 ## default jog speed (matches the Jog_Fwd clip)
@export var sprint_speed := 8.25 ## matches the Sprint clip
@export var ground_accel := 40.0
@export var ground_decel := 50.0
@export var air_accel := 12.0
@export var turn_sharpness := 12.0

@export_group("Crouch")
@export var crouch_speed := 1.1 ## sneak speed (Crouch_Fwd clip is sped up to match)
@export var crouch_height := 1.15 ## capsule height while crouched

@export_group("Jump")
@export var jump_height := 1.5 ## metres, when the button is held
@export var rise_gravity := 22.0
@export var fall_gravity := 36.0
@export_range(0.0, 1.0) var jump_cut := 0.45 ## velocity kept when releasing early
@export var coyote_time := 0.12
@export var jump_buffer := 0.15
@export var max_fall_speed := 40.0

@onready var rig: CameraRig = get_node_or_null("CameraRig") # null on a remote puppet
@onready var body: Node3D = $Body
@onready var _shape: CapsuleShape3D = $Collision.shape
@onready var _stand_height: float = _shape.height

var is_sprinting := false
var is_crouching := false
var _coyote := 0.0
var _buffer := 0.0
var _rising_from_jump := false

## Another player's puppet (see Net): no input, no camera; it only follows
## the state that player's game sends (apply_remote). Set before add_child.
var is_remote := false
## Key 1: turn into crows and fly (local player only; null on a puppet).
var crow_form: CrowForm
## Worlds with big steps turn this on: body and camera then glide over the
## steps as over a ramp, while the collider still goes from step to step.
var smooth_steps := false
const STEP_WINDOW := 0.4 ## looked at this far ahead and behind
var _seen_y := 0.0 ## height at which the body is shown
var _seen_at := Vector3.INF
var _lift := 0.0 ## shown height minus real height, now and one tick ago
var _lift_before := 0.0
var _steady := 0.0
var _remote_floor := true
var _net_have := false
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_yaw := 0.0
var _net_age := 0.0
var _net_fall := 0.0


func _enter_tree() -> void:
	if not is_remote:
		FX.player = self


func _ready() -> void:
	if is_remote:
		set_physics_process(false)
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # smoothed in _process
		collision_layer = 0 # nothing here should mistake it for the local player
	else:
		set_process(false)
		# Key 1: the crow form goes with the character into every world.
		crow_form = CrowForm.new()
		crow_form.name = "CrowForm"
		add_child(crow_form)
		apply_profile(Profiles.current)
		Profiles.changed.connect(func(_p) -> void: apply_profile(Profiles.current))


## Which profile (Profiles.list) this player is: its body, eye height,
## movement. Profiles with their own model get it next to the mannequin,
## which stays (hidden) and drives the new model through a Retarget.
var profile_index := 0
## The body of a profile that moves by itself (the spider), or null.
var form: Node3D

func apply_profile(i: int) -> void:
	var p := Profiles.get_profile(i)
	profile_index = Profiles.list.find(p)
	var mannequin := body.get_node("Model") as Node3D
	if is_instance_valid(form):
		form.leave()
	form = null
	for old in [body.get_node_or_null("AltModel"), get_node_or_null("Retarget")]:
		if old:
			old.get_parent().remove_child(old)
			old.queue_free()
	var alt: Node3D = null
	if p.model:
		alt = p.model.instantiate() as Node3D
		alt.name = "AltModel"
		alt.transform = mannequin.transform # same facing as the mannequin
		body.add_child(alt)
		var r := Retarget.new()
		r.name = "Retarget"
		add_child(r)
		r.setup(mannequin.find_children("*", "Skeleton3D", true, false)[0],
			alt.find_children("*", "Skeleton3D", true, false)[0], p.bone_map, p.scale_ratio)
	elif p.form:
		form = p.form.new()
		form.name = "AltModel"
		form.setup(self)
		alt = form
		body.add_child(alt)
	var tag := get_node_or_null("NameTag") as Node3D
	if tag:
		tag.position.y = p.tag_height
	for gi: GeometryInstance3D in mannequin.find_children("*", "GeometryInstance3D", true, false):
		gi.visible = alt == null # the eyes too
	walk_speed = p.walk_speed
	sprint_speed = p.sprint_speed
	jump_height = p.jump_height
	if rig:
		rig.first_height = p.eye_height
		rig.third_height = p.third_height
		rig.third_distance = p.third_distance
		rig.reapply_mode()
		var hands := rig.get_node_or_null("Pitch/SpringArm/Camera/Hands")
		if hands:
			hands.set("enabled", p.shadow_hands)


## On the ground: a puppet takes it from the network, as it never moves itself.
func grounded() -> bool:
	return _remote_floor if is_remote else is_on_floor()


## What the other games need besides position and velocity (see Net._state).
func net_flags() -> int:
	return (1 if is_crouching else 0) | (2 if is_sprinting else 0) \
		| (4 if grounded() else 0) | (8 if visible else 0) | (profile_index << 4) \
		| ((form.net_bits() & 15) << 8 if form else 0)


## Puppet: a new state from its player's game (about 20 a second).
func apply_remote(pos: Vector3, yaw: float, vel: Vector3, flags: int) -> void:
	if not _net_have or pos.distance_to(global_position) > 6.0:
		global_position = pos # first state, or a teleport: no sliding across the map
		body.rotation.y = yaw
		_net_have = true
	var floor_now := flags & 4 != 0
	if floor_now and not _remote_floor:
		landed.emit(maxf(_net_fall, 0.0))
	elif not floor_now and _remote_floor and vel.y > 1.0:
		jumped.emit()
	if not floor_now:
		_net_fall = -vel.y
	_remote_floor = floor_now
	is_crouching = flags & 1 != 0
	is_sprinting = flags & 2 != 0
	if clampi((flags >> 4) & 15, 0, Profiles.list.size() - 1) != profile_index:
		apply_profile((flags >> 4) & 15) # they switched profile: their new body
	if form:
		form.apply_bits((flags >> 8) & 15)
	visible = flags & 8 != 0
	_net_pos = pos
	_net_vel = vel
	_net_yaw = yaw
	_net_age = 0.0
	velocity = vel


## Puppet only: glide toward where its player is now (last state carried
## forward a little by its velocity), so 20 updates a second look smooth.
func _process(delta: float) -> void:
	if not _net_have:
		return
	_net_age += delta
	if _net_age > 1.0:
		velocity = Vector3.ZERO # nothing heard for a second: stand still
	var ahead := _net_pos + _net_vel * minf(_net_age, 0.15)
	var k := 1.0 - exp(-14.0 * delta)
	global_position = global_position.lerp(ahead, k)
	body.rotation.y = lerp_angle(body.rotation.y, _net_yaw, k)


## Action state for the local player's controls; off while typing in a menu field.
func _held(action: StringName) -> bool:
	return not Net.typing and Input.is_action_pressed(action)


## Away from what it stands on: up, or off the wall for the spider.
func view_up() -> Vector3:
	return form.surface_up() if form else Vector3.UP


## How much higher (or lower) than the collider the player is shown.
func shown_lift() -> float:
	return lerpf(_lift_before, _lift, Engine.get_physics_interpolation_fraction())


## The world has lifted it onto a step: as good as ground under its feet.
func stepped() -> void:
	_steady = 0.25


func _smooth_steps(delta: float) -> void:
	_lift_before = _lift
	var y := global_position.y
	# Just lifted onto a step it hangs in the air for a moment: that counts.
	_steady = 0.2 if is_on_floor() else (_steady - delta if velocity.y < 0.5 else 0.0)
	if _seen_at.distance_to(global_position) > 1.6: # spawned or teleported
		_seen_y = y
		_lift = 0.0
		_lift_before = 0.0
	elif form and form.clinging():
		_lift *= exp(-10.0 * delta)
	elif _steady > 0.0:
		# The mean ground around the feet along the way: straight on a ramp, and
		# on stairs too, if the stretch is about as long as one tread.
		var run := Vector3(velocity.x, 0.0, velocity.z)
		var reach := STEP_WINDOW * clampf(run.length() / 2.0, 0.0, 1.0)
		var goal := y
		if reach > 0.05:
			run = run.normalized()
			var space := get_world_3d().direct_space_state
			var sum := 0.0
			for i in 16:
				var at := global_position + run * reach * ((i + 0.5) / 8.0 - 1.0)
				var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN, 1)
				q.exclude = [get_rid()]
				var hit := space.intersect_ray(q)
				sum += hit.position.y if not hit.is_empty() and hit.normal.y > 0.5 else y
			goal = sum / 16.0
		_seen_y = lerpf(_seen_y, goal, 1.0 - exp(-20.0 * delta))
		_lift = clampf(_seen_y - y, -1.2, 1.2)
	else:
		_lift *= exp(-10.0 * delta)
	_seen_y = y + _lift
	_seen_at = global_position
	body.position.y = _lift


func _physics_process(delta: float) -> void:
	_move(delta)
	if smooth_steps:
		_smooth_steps(delta)


func _move(delta: float) -> void:
	var input := Vector2.ZERO if Net.typing \
		else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish := Basis(Vector3.UP, rig.walk_yaw(input)) * Vector3(input.x, 0.0, input.y)
	if form: # it moves by itself
		form.drive(delta, wish, _held("sprint"), _held("crouch"))
		return
	var on_floor := is_on_floor()
	_update_crouch(on_floor)
	is_sprinting = _held("sprint") and input.length() > 0.1 and not is_crouching
	var speed := crouch_speed if is_crouching else (sprint_speed if is_sprinting else walk_speed)
	var target := wish * speed

	var accel := air_accel
	if on_floor:
		accel = ground_accel if wish.length_squared() > 0.0001 else ground_decel
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(target, accel * delta)

	# Timers
	if on_floor:
		_coyote = coyote_time
		_rising_from_jump = false
	else:
		_coyote -= delta
	if not Net.typing and Input.is_action_just_pressed("jump"):
		_buffer = jump_buffer
	else:
		_buffer -= delta

	var vy := velocity.y
	if _buffer > 0.0 and _coyote > 0.0:
		vy = sqrt(2.0 * rise_gravity * jump_height)
		if is_crouching:
			is_crouching = false # jumping stands you up
			_shape.height = _stand_height
			$Collision.position.y = _stand_height * 0.5
		_buffer = 0.0
		_coyote = 0.0
		_rising_from_jump = true
		jumped.emit()
	elif not on_floor:
		if _rising_from_jump and vy > 0.0 and not _held("jump"):
			vy *= jump_cut # variable jump height
			_rising_from_jump = false
		vy -= (rise_gravity if vy > 0.0 else fall_gravity) * delta
		vy = maxf(vy, -max_fall_speed)

	velocity = Vector3(hv.x, vy, hv.z)
	var fall_speed := -vy
	move_and_slide()

	if is_on_floor() and not on_floor:
		landed.emit(maxf(fall_speed, 0.0))

	_orient_body(hv, delta)


## Hold to crouch; only stand back up if there is room above.
func _update_crouch(on_floor: bool) -> void:
	var want := _held("crouch") and on_floor
	if want == is_crouching:
		return
	if not want and test_move(global_transform, Vector3.UP * (_stand_height - crouch_height)):
		return # something overhead; stay crouched
	is_crouching = want
	_shape.height = crouch_height if want else _stand_height
	$Collision.position.y = _shape.height * 0.5


func _orient_body(hv: Vector3, delta: float) -> void:
	var target_yaw := body.rotation.y
	if rig.mode == CameraRig.Mode.FIRST:
		target_yaw = rig.yaw
	elif hv.length_squared() > 0.25:
		target_yaw = atan2(-hv.x, -hv.z) # body faces -Z
	body.rotation.y = lerp_angle(body.rotation.y, target_yaw, 1.0 - exp(-turn_sharpness * delta))
