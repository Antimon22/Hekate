extends SkeletonModifier3D
## Runs after the spring bones: no feather bends further from its place than it
## can (a quick arm would otherwise throw the sleeves over the shoulder).

const CLOAK_ROOT := 85.0 ## degrees; crouching bends his back level
const CLOAK := 26.0
const SLEEVE_ROOT := 48.0
const SLEEVE := 24.0

var _bones: PackedInt32Array = []
var _max: PackedFloat32Array = []


func setup(skeleton: Skeleton3D) -> void:
	for b in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(b)
		if not n.begins_with("FED_"):
			continue
		var root := n.ends_with("_0")
		var deg := (CLOAK_ROOT if root else CLOAK) if n.begins_with("FED_M") else (SLEEVE_ROOT if root else SLEEVE)
		_bones.append(b)
		_max.append(deg_to_rad(deg))


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	for i in _bones.size():
		var b := _bones[i]
		var rest := sk.get_bone_rest(b).basis.get_rotation_quaternion()
		var now := sk.get_bone_pose_rotation(b)
		var angle := rest.angle_to(now)
		# Soft stop: full play up to 60 % of the limit, then it gets tighter.
		var free := _max[i] * 0.6
		if angle > free:
			var rest_play := _max[i] - free
			var to := free + rest_play * (1.0 - exp(-(angle - free) / rest_play))
			sk.set_bone_pose_rotation(b, rest.slerp(now, to / angle))
