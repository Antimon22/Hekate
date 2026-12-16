class_name SpiderAim
extends SkeletonModifier3D
## After the animation: turns torso and head toward what she looks at, and the
## abdomen toward what she shoots at.

var look_point := Vector3.ZERO      ## world point
var look_weight := 0.0
var shoot_point := Vector3.ZERO
var shoot_weight := 0.0
var slope := 0.0                  ## pitch of the ground or thread under her: the torso stays upright
var tip := Vector3.ZERO     ## the spinneret in the world, after all turning
var _yaw := 0.0
var _pitch := 0.0

const YAW := {"spine1": 0.22, "spine2": 0.30, "neck": 0.16, "head": 0.32}
const PITCH := {"spine2": 0.2, "neck": 0.3, "head": 0.5}


func _turn(s: Skeleton3D, n: String, b: Basis) -> void:
	var i := s.find_bone(n)
	var g := s.get_bone_global_pose(i)
	g.basis = b * g.basis
	s.set_bone_global_pose(i, g)


func _process_modification_with_delta(delta: float) -> void:
	var s := get_skeleton()
	if s == null:
		return
	if absf(slope) > 0.01:
		_turn(s, "spine1", Basis(Vector3.RIGHT, slope * 0.4))
		_turn(s, "spine2", Basis(Vector3.RIGHT, slope * 0.35))
	var inv := s.global_transform.affine_inverse()
	var head := s.get_bone_global_pose(s.find_bone("head")).origin
	var d := inv * look_point - head
	var yaw := atan2(d.x, d.z)
	if absf(yaw) > 2.4 and signf(yaw) != signf(_yaw) and absf(_yaw) > 0.3:
		yaw = signf(_yaw) * PI               # straight behind: stay on the side she was turned to
	yaw = clampf(yaw, -2.25, 2.25) * look_weight
	var pitch := clampf(-atan2(d.y, Vector2(d.x, d.z).length()), -0.8, 0.6) * look_weight
	var k := 1.0 - exp(-7.0 * delta)
	_yaw = lerpf(_yaw, yaw, k)
	_pitch = lerpf(_pitch, pitch, k)
	for n in YAW:
		_turn(s, n, Basis(Vector3.UP, _yaw * YAW[n]))
	var side := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	for n in PITCH:
		_turn(s, n, Basis(side, _pitch * PITCH[n]))
	var a := s.find_bone("abdomen")
	var a2 := s.find_bone("abdomen2")
	var spinneret := Vector3(0, 0.725, 0)
	if shoot_weight > 0.01:
		var h := s.get_bone_global_pose(a).origin
		var now := (s.get_bone_global_pose(a2) * spinneret - h).normalized()
		var want := (inv * shoot_point - h).normalized()
		var axis := now.cross(want)
		if axis.length() > 0.001:
			var w := minf(now.angle_to(want), 0.95) * shoot_weight
			_turn(s, "abdomen", Basis(axis.normalized(), w))
	tip = s.global_transform * (s.get_bone_global_pose(a2) * spinneret)
