class_name FirstPersonHands
extends Node3D
## First-person hands (art/hands/hands.glb, built by tools/blender/make_hands.py).
## Lives under the camera. F3 ("inspect_hands") lifts both hands into view with
## their backs to you, then slowly turns them inward until the palms face you;
## press again to lower them. Fingers are posed procedurally from the bone rests.

@export var hands_scene: PackedScene = preload("res://art/hands/hands.glb")
## Off for profiles without the shadow hands (F3 then does nothing).
var enabled := true
@export var lift_time := 0.8 ## seconds to raise / lower
@export var turn_delay := 0.9 ## look at the backs this long before turning
@export var turn_time := 1.8 ## seconds to turn the palms toward you
@export var turn_angle_deg := 160.0 ## forearm roll from backs to palms
@export_group("Skin")
@export var subsurface := 0.45
@export var translucency := Color(0.045, 0.011, 0.006) ## light shining through thin fingers (Godot applies it evenly, so keep it faint)

const FINGERS := ["index", "middle", "ring", "little"]
const DIGITS := ["thumb", "index", "middle", "ring", "little"]
## Thumb nail direction at rest in skeleton space (left hand; make_hands.py THUMB_DORSAL, Y-up).
const THUMB_DORSAL_L := Vector3(0.8, 0.6, 0.0)

var rig: CameraRig
var skeleton: Skeleton3D
var inspecting := false ## target state (toggled by F3)

var _lift := {"L": 0.0, "R": 0.0} ## 0 lowered .. 1 up
var _turn := {"L": 0.0, "R": 0.0}
var _up_time := 0.0 ## seconds both hands have been up
var _t := 0.0
var _since_toggle := 99.0
var _b := {} ## bone name -> index
var _rest_g := {} ## bone index -> global rest Transform3D
var _flex_axis := {} ## bone index -> local axis (rotate by -angle to curl)
var _spread_axis := {} ## bone index -> local axis


func _ready() -> void:
	rig = _find_rig()
	var model := hands_scene.instantiate() as Node3D
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		_style(mi as MeshInstance3D)
	for i in skeleton.get_bone_count():
		_b[skeleton.get_bone_name(i)] = i
		_rest_g[i] = skeleton.get_bone_global_rest(i)
	for side in ["L", "R"]:
		var sx := 1.0 if side == "L" else -1.0
		for d in DIGITS:
			var dorsal := Vector3(THUMB_DORSAL_L.x * sx, THUMB_DORSAL_L.y, 0.0) if d == "thumb" else Vector3.UP
			for k in 3:
				_setup_axes(_bone(d, k, side), dorsal)
		_setup_axes(_b["hand." + side], Vector3.UP)
	visible = false


func _find_rig() -> CameraRig:
	var n := get_parent()
	while n != null and not (n is CameraRig):
		n = n.get_parent()
	return n as CameraRig


func _style(mi: MeshInstance3D) -> void:
	var src := mi.get_active_material(0) as StandardMaterial3D
	if src == null:
		return
	var mat := src.duplicate() as StandardMaterial3D
	mat.subsurf_scatter_enabled = subsurface > 0.0
	mat.subsurf_scatter_strength = subsurface
	mat.subsurf_scatter_skin_mode = true
	mat.backlight_enabled = true
	mat.backlight = translucency
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.extra_cull_margin = 0.5 # posed far from the rest pose


func _bone(digit: String, k: int, side: String) -> int:
	return _b["%s_0%d.%s" % [digit, k + 1, side]]


## Curl axis = bone direction x dorsal, expressed in the bone's local rest frame.
func _setup_axes(i: int, dorsal_skel: Vector3) -> void:
	var g: Transform3D = _rest_g[i]
	var kids := skeleton.get_bone_children(i)
	var dir: Vector3
	if kids.size() > 0 and skeleton.get_bone_name(i).begins_with("hand") == false:
		dir = (_rest_g[kids[0]].origin - g.origin).normalized()
	elif skeleton.get_bone_name(i).begins_with("hand"):
		dir = (_rest_g[_b["middle_01." + skeleton.get_bone_name(i).get_slice(".", 1)]].origin - g.origin).normalized()
	else:
		dir = (g.origin - _rest_g[skeleton.get_bone_parent(i)].origin).normalized()
	var dorsal := (dorsal_skel - dir * dorsal_skel.dot(dir)).normalized()
	var inv := g.basis.orthonormalized().inverse()
	_flex_axis[i] = (inv * dir.cross(dorsal)).normalized()
	_spread_axis[i] = (inv * dorsal).normalized()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inspect_hands"):
		inspecting = not inspecting
		_since_toggle = 0.0
		if inspecting and rig and rig.mode != CameraRig.Mode.FIRST:
			rig.set_view(CameraRig.Mode.FIRST, rig.yaw, rig.pitch)


func _process(delta: float) -> void:
	_t += delta
	var first := rig == null or rig.mode == CameraRig.Mode.FIRST
	var want := inspecting and first and enabled
	# The right hand trails the left a little: two hands never move as one.
	_since_toggle += delta
	for side in ["L", "R"]:
		var lag := 0.0 if side == "L" else 0.12
		var target: float = (1.0 if want else 0.0) if _since_toggle > lag else _lift[side]
		_lift[side] = move_toward(_lift[side], target, delta / lift_time)
	_up_time = _up_time + delta if minf(_lift["L"], _lift["R"]) >= 1.0 else 0.0
	for side in ["L", "R"]:
		var lag := 0.0 if side == "L" else 0.15
		var t_turn := 0.0
		if want and _up_time > turn_delay + lag:
			t_turn = 1.0
		var spd := delta / (turn_time if t_turn > _turn[side] else lift_time * 0.8)
		_turn[side] = move_toward(_turn[side], t_turn, spd)
	visible = first and (_lift["L"] > 0.0 or _lift["R"] > 0.0)
	if not visible:
		return
	for side in ["L", "R"]:
		_pose_side(side)


func _pose_side(side: String) -> void:
	var sx := -1.0 if side == "L" else 1.0 # screen side
	var lift := _ease(_lift[side])
	var turn := _ease(_turn[side])
	var ph := _t + (0.0 if side == "L" else 1.7)
	# Breathing / hand tremor: tiny, slow, never perfectly still.
	var sway := Vector3(sin(ph * 0.9) * 0.004, sin(ph * 1.3 + 0.5) * 0.005, sin(ph * 0.7) * 0.003)

	# Raised: backs to the eyes, fingers up and leaning a little in.
	var up_wrist := Vector3(sx * 0.105, -0.205, -0.335) + sway
	var up_dir := Vector3(-sx * 0.2, 1.0, -0.36).normalized()
	# Lowered: hanging forward, just below the view.
	var low_wrist := Vector3(sx * 0.2, -0.62, -0.16)
	var low_dir := Vector3(-sx * 0.15, 0.25, -1.0).normalized()
	# The path arcs forward on the way up instead of sliding straight.
	var wrist := low_wrist.lerp(up_wrist, lift) + Vector3(0, 0, -0.08 * sin(lift * PI))
	var dir := low_dir.slerp(up_dir, lift)
	# Turning inward: forearm rolls about its own axis; pull in a touch closer meanwhile.
	wrist += Vector3(-sx * 0.012, 0.01, 0.025) * turn
	var hand_centre := wrist + dir * 0.09
	var dorsal_hint := (-hand_centre).normalized() # back of the hand faces the eye
	var roll := deg_to_rad(turn_angle_deg) * turn * (-1.0 if side == "L" else 1.0)
	roll += sin(ph * 0.8) * 0.03 * lift
	var dorsal := (dorsal_hint - dir * dorsal_hint.dot(dir)).normalized().rotated(dir, roll)
	# Rest pose (skeleton space): fingers -Z, back of hand +Y, wrist at the origin.
	var basis := Basis(dorsal.cross(-dir), dorsal, -dir)
	var place := Transform3D(basis, wrist)
	var fa: int = _b["forearm." + side]
	var g: Transform3D = place * _rest_g[fa]
	skeleton.set_bone_pose_position(fa, g.origin)
	skeleton.set_bone_pose_rotation(fa, g.basis.get_rotation_quaternion())

	# Wrist: slight extension while looking at the backs, neutral as the palm turns.
	var wrist_ext := lerpf(-0.25, 0.12 - 0.1 * turn, lift)
	_rotate(_b["hand." + side], [[_flex_axis, -wrist_ext]])

	# Fingers: relaxed curl when lowered, open and gently alive when looked at.
	var curl := lerpf(0.42, 0.09 + 0.03 * turn, lift)
	var spread := lerpf(0.0, 0.07 + 0.05 * turn, lift)
	var thumb_side := 1.0 if side == "L" else -1.0 # rest thumb is +X on the left hand
	for f in FINGERS.size():
		var name: String = FINGERS[f]
		var wave := sin(ph * 1.1 - f * 0.6) * 0.04 * lift * turn
		var c := curl * (1.0 + f * 0.12) + wave
		var ab: float = spread * [1.0, 0.15, -0.6, -1.3][f] * thumb_side
		_rotate(_bone(name, 0, side), [[_flex_axis, -c * 0.8], [_spread_axis, -ab]])
		_rotate(_bone(name, 1, side), [[_flex_axis, -c * 1.2]])
		_rotate(_bone(name, 2, side), [[_flex_axis, -c * 0.7]])
	var tc := lerpf(0.3, 0.05, lift)
	_rotate(_bone("thumb", 0, side), [[_spread_axis, -lerpf(0.0, 0.12, lift) * thumb_side], [_flex_axis, -tc * 0.3]])
	_rotate(_bone("thumb", 1, side), [[_flex_axis, -tc * 0.8]])
	_rotate(_bone("thumb", 2, side), [[_flex_axis, -tc]])


## rots: [[axis_dict, angle], ...] applied in the bone's local rest frame.
func _rotate(i: int, rots: Array) -> void:
	var q := skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
	for r in rots:
		var axis: Vector3 = r[0][i]
		q = q * Quaternion(axis, r[1])
	skeleton.set_bone_pose_rotation(i, q)


func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
