class_name CameraRig
extends Node3D
## Third / first person camera. Lives under the player but is top_level and
## follows the player's *interpolated* transform each rendered frame.
## Hierarchy: CameraRig (yaw) > Pitch (pitch) > SpringArm > Camera

enum Mode { THIRD, FIRST }

@export var mode := Mode.FIRST
@export var mouse_sensitivity := 0.0022
@export var pad_sensitivity := 3.0
@export var pitch_min_deg := -75.0
@export var pitch_max_deg := 70.0

@export_group("Third person")
@export var third_distance := 3.8
@export var third_height := 1.9
@export var shoulder_offset := 0.45
@export var third_fov := 70.0
@export var follow_sharpness := 20.0

@export_group("First person")
@export var first_height := 1.62
@export var crouch_drop_first := 0.6 ## eye drop when crouched (first person)
@export var crouch_drop_third := 0.5 ## camera drop when crouched (third person)
@export var first_fov := 80.0
@export var bob_amount := 0.035

@export_group("Juice")
@export var sprint_fov_add := 8.0
@export var land_dip := 0.022 ## metres of dip per m/s of impact

@onready var pitch_node: Node3D = $Pitch
@onready var arm: SpringArm3D = $Pitch/SpringArm
@onready var cam: Camera3D = $Pitch/SpringArm/Camera

var yaw := 0.0
var pitch := -0.12
var player: Player
## F6: third person in which the mouse only turns the camera. The character
## keeps the direction it set off in until other movement keys are pressed.
var free_look := false
var _before_free := Mode.FIRST
var _walk_yaw := 0.0
var _walk_keys := Vector2i.ZERO

var _dip := 0.0
var _dip_vel := 0.0
var _bob_t := 0.0
var _shake := 0.0
var _shake_t := 0.0
var _height := 0.0


func _ready() -> void:
	player = get_parent() as Player
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	arm.add_excluded_object(player.get_rid())
	player.landed.connect(_on_landed)
	FX.shake.connect(func(amount: float) -> void: _shake = maxf(_shake, amount))
	reset_view()


## Face the moon and snap to the player (call after spawning/teleporting).
func reset_view() -> void:
	var m := FX.moon_dir()
	yaw = atan2(-m.x, -m.z)
	pitch = -0.12
	_apply_mode(true)
	global_position = player.global_position + Vector3.UP * _height


func set_view(new_mode: Mode, new_yaw: float, new_pitch: float) -> void:
	yaw = new_yaw
	pitch = new_pitch
	if new_mode == Mode.FIRST:
		free_look = false
	if new_mode != mode:
		mode = new_mode
		_apply_mode(true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		pitch -= event.relative.y * mouse_sensitivity
	elif event.is_action_pressed("free_camera") and not event.is_echo():
		free_look = not free_look
		if free_look:
			_before_free = mode
			mode = Mode.THIRD
		else:
			mode = _before_free
		_walk_keys = Vector2i.ZERO
		_apply_mode(false)
	elif event.is_action_pressed("toggle_camera"):
		free_look = false
		mode = Mode.FIRST if mode == Mode.THIRD else Mode.THIRD
		_apply_mode(false)


## The direction "forward" means for the movement keys.
func walk_yaw(input: Vector2) -> float:
	if not free_look:
		return yaw
	var keys := Vector2i(roundi(input.x), roundi(input.y)) if input.length() > 0.1 else Vector2i.ZERO
	if keys != _walk_keys:
		_walk_keys = keys
		_walk_yaw = yaw
	return _walk_yaw


## Profile changed (eye heights, body meshes): set the view up again.
func reapply_mode() -> void:
	_apply_mode(true)


func _apply_mode(snap: bool) -> void:
	var first := mode == Mode.FIRST
	arm.spring_length = 0.0 if first else third_distance
	arm.position.x = 0.0 if first or free_look else shoulder_offset
	if snap:
		_height = first_height if first else third_height
		cam.fov = first_fov if first else third_fov
	# Keep the body's shadow in first person, hide only its visible surface.
	# get_node: this can run before the player's own @onready vars are set.
	for mi in player.get_node("Body").find_children("*", "GeometryInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if first \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _process(delta: float) -> void:
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	yaw -= look.x * pad_sensitivity * delta
	pitch -= look.y * pad_sensitivity * delta
	pitch = clampf(pitch, deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))
	yaw = wrapf(yaw, -PI, PI)

	var first := mode == Mode.FIRST
	var k := 1.0 - exp(-8.0 * delta)
	var target_h := first_height if first else third_height
	if player.is_crouching:
		target_h -= crouch_drop_first if first else crouch_drop_third
	_height = lerpf(_height, target_h, k)

	# Landing dip: damped spring back to 0. In small steps: in one step of a slow
	# frame (below 13 FPS) it would swing up instead, and throw the camera away.
	var steps := ceili(minf(delta, 0.25) / 0.02)
	for i in steps:
		var dt := minf(delta, 0.25) / steps
		_dip_vel += (-_dip * 180.0 - _dip_vel * 18.0) * dt
		_dip += _dip_vel * dt

	# First-person head bob.
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var bob := Vector3.ZERO
	if first and player.is_on_floor() and speed > 0.5:
		_bob_t += delta * speed * 1.9
		bob = Vector3(cos(_bob_t) * bob_amount * 0.6, absf(sin(_bob_t)) * bob_amount, 0.0)

	var target := player.get_global_transform_interpolated().origin + player.view_up() * (_height + _dip) + Vector3.UP * player.shown_lift()
	if first:
		global_position = target
	else:
		global_position = global_position.lerp(target, 1.0 - exp(-follow_sharpness * delta))

	rotation = Vector3(0.0, yaw, 0.0)
	# Shake (FX.shake): smooth, decaying, two axes.
	_shake = maxf(_shake - delta * 0.55, 0.0) # big shakes rumble on for a few seconds
	_shake_t += delta
	var sk := _shake * _shake * 0.03
	var sh := Vector3(sin(_shake_t * 31.0) + sin(_shake_t * 17.3), sin(_shake_t * 23.7 + 1.0) + sin(_shake_t * 13.1), 0.0) * sk
	pitch_node.rotation = Vector3(pitch + sh.x, sh.y, 0.0)
	pitch_node.position = bob

	var fov_target := first_fov if first else third_fov
	if player.is_sprinting and speed > player.walk_speed + 0.5:
		fov_target += sprint_fov_add
	cam.fov = lerpf(cam.fov, fov_target, 1.0 - exp(-6.0 * delta))


func _on_landed(impact_speed: float) -> void:
	if impact_speed > 3.0:
		_dip_vel -= impact_speed * land_dip * 12.0
