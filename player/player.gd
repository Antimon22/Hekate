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

@onready var rig: CameraRig = $CameraRig
@onready var body: Node3D = $Body
@onready var _shape: CapsuleShape3D = $Collision.shape
@onready var _stand_height: float = _shape.height

var is_sprinting := false
var is_crouching := false
var _coyote := 0.0
var _buffer := 0.0
var _rising_from_jump := false


func _enter_tree() -> void:
	FX.player = self


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish := Basis(Vector3.UP, rig.yaw) * Vector3(input.x, 0.0, input.y)
	var on_floor := is_on_floor()
	_update_crouch(on_floor)
	is_sprinting = Input.is_action_pressed("sprint") and input.length() > 0.1 and not is_crouching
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
	if Input.is_action_just_pressed("jump"):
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
		if _rising_from_jump and vy > 0.0 and not Input.is_action_pressed("jump"):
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
	var want := Input.is_action_pressed("crouch") and on_floor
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
