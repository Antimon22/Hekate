extends Node
## Styles the imported mannequin as the shadow figure: dark rim-lit body
## and two glowing eyes attached to the head bone.

@export var model_path := NodePath("../Model")
@export var body_shader: Shader
@export var eye_color := Color(0.45, 0.85, 1.0)
@export var eye_energy := 6.0
@export var eye_spacing := 0.034
@export var eye_height_above_head_bone := 0.115


func _ready() -> void:
	var model := get_node(model_path)
	var mi := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var sk := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

	var mat := ShaderMaterial.new()
	mat.shader = body_shader
	mi.material_override = mat

	var head := sk.find_bone("Head")
	var head_rest := sk.get_bone_global_rest(head)
	# Forward = from ankle toward ball of the foot (model space).
	var fwd_z := signf(sk.get_bone_global_rest(sk.find_bone("ball_l")).origin.z
		- sk.get_bone_global_rest(sk.find_bone("foot_l")).origin.z)
	var eye_y := head_rest.origin.y + eye_height_above_head_bone
	var face_z := _face_depth(mi, eye_y, fwd_z)

	var att := BoneAttachment3D.new()
	att.bone_name = "Head"
	sk.add_child(att)
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color.BLACK
	eye_mat.emission_enabled = true
	eye_mat.emission = eye_color
	eye_mat.emission_energy_multiplier = eye_energy
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.014
	eye_mesh.height = 0.028
	eye_mesh.radial_segments = 12
	eye_mesh.rings = 6
	eye_mesh.material = eye_mat
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var model_space := Transform3D(Basis.from_scale(Vector3(1.3, 0.75, 0.5)),
			Vector3(side * eye_spacing, eye_y, face_z - fwd_z * 0.004))
		eye.transform = head_rest.affine_inverse() * model_space
		att.add_child(eye)


## Front-most point of the face around eye height (mesh space == skeleton space).
func _face_depth(mi: MeshInstance3D, y: float, fwd: float) -> float:
	var best := 0.0
	for s in mi.mesh.get_surface_count():
		var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for v in verts:
			if absf(v.y - y) < 0.03 and absf(v.x) < 0.05:
				best = maxf(best, v.z * fwd)
	return best * fwd
