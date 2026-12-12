class_name Retarget
extends Node
## Plays one skeleton's animation on another, every frame: the source (the
## UAL mannequin, hidden, still driven by the CharacterAnimator) moves, and
## each mapped target bone copies how far its source bone has turned from
## rest, in model space. Works between rigs with different bone names,
## counts and proportions as long as both rest in a similar pose (T-pose)
## and face the same way. Bones without a parent in the target (Rigify DEF
## export: thighs, arms, pelvis are loose) also follow the source bone's
## position, so they move with the hips.

var source: Skeleton3D
var target: Skeleton3D
## target bone name -> source bone name
var map := {}
## Target size / source size (hip heights); scales the loose bones' motion.
var scale_ratio := 1.0

var _order: PackedInt32Array = [] # target bones, parents before children
var _src: PackedInt32Array = [] # per target bone: source bone or -1
var _parent: PackedInt32Array = []
var _rest_local: Array[Transform3D] = []
var _rest_q: Array[Quaternion] = [] # target global rest rotation
var _src_rest_q_inv: Array[Quaternion] = [] # per target bone: inverse source global rest rotation
var _anchor: Array[Vector3] = [] # loose bones: rest position in the source bone's rest frame
var _global: Array[Transform3D] = []


func setup(src: Skeleton3D, tgt: Skeleton3D, bone_map: Dictionary, ratio: float) -> void:
	source = src
	target = tgt
	map = bone_map
	scale_ratio = ratio
	process_priority = 100 # after the AnimationTree has posed the source
	var n := tgt.get_bone_count()
	_src.resize(n)
	_parent.resize(n)
	_rest_local.resize(n)
	_rest_q.resize(n)
	_src_rest_q_inv.resize(n)
	_anchor.resize(n)
	_global.resize(n)
	for i in n:
		_parent[i] = tgt.get_bone_parent(i)
		_rest_local[i] = tgt.get_bone_rest(i)
		var g := tgt.get_bone_global_rest(i)
		_rest_q[i] = g.basis.get_rotation_quaternion()
		var s := src.find_bone(map.get(tgt.get_bone_name(i), ""))
		_src[i] = s
		if s >= 0:
			var sg := src.get_bone_global_rest(s)
			_src_rest_q_inv[i] = sg.basis.get_rotation_quaternion().inverse()
			_anchor[i] = sg.affine_inverse() * (g.origin / scale_ratio)
	# Parents first.
	var done := {}
	while _order.size() < n:
		for i in n:
			if not done.has(i) and (_parent[i] < 0 or done.has(_parent[i])):
				done[i] = true
				_order.append(i)


func _process(_delta: float) -> void:
	if not is_instance_valid(source) or not is_instance_valid(target):
		return
	for i in _order:
		var p := _parent[i]
		var parent_g := _global[p] if p >= 0 else Transform3D.IDENTITY
		var g: Transform3D
		var s := _src[i]
		if s >= 0:
			var sp := source.get_bone_global_pose(s)
			var q := sp.basis.get_rotation_quaternion() * _src_rest_q_inv[i] * _rest_q[i]
			var o: Vector3
			if p < 0:
				o = (sp * _anchor[i]) * scale_ratio # loose bone: rides on its source bone
			else:
				o = parent_g * _rest_local[i].origin
			g = Transform3D(Basis(q), o)
		else:
			g = parent_g * _rest_local[i] # unmapped: keeps its rest pose on the moving parent
		_global[i] = g
		var local := parent_g.affine_inverse() * g
		target.set_bone_pose_position(i, local.origin)
		target.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
