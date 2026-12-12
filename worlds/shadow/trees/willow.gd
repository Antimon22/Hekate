class_name Willow
extends Node3D
## A weeping willow on the start hill (art/willow, "Willow" by evolveduk,
## CC-BY 4.0). Its materials are swapped for willow.gdshader so the hanging
## strands swing in the FX wind like the grass. A thin collider keeps the
## player out of the trunk; the strands can be walked through.

const MODEL := preload("res://worlds/shadow/art/willow/willow.gltf")
const SHADER := preload("res://worlds/shadow/trees/willow.gdshader")

@export var height := 9.0 ## m; the model is 7.4 m, scaled to this
@export var trunk_radius := 0.35


func _ready() -> void:
	var model := MODEL.instantiate() as Node3D
	model.name = "Model"
	add_child(model)
	var meshes: Array[MeshInstance3D] = []
	_collect(model, meshes)
	# Bounds in the model's own space (the gltf nests cm meshes under scaled nodes).
	var to_model := model.global_transform.affine_inverse()
	var aabb := AABB()
	for mi in meshes:
		var box := (to_model * mi.global_transform) * mi.get_aabb()
		aabb = box if aabb.size == Vector3.ZERO else aabb.merge(box)
	var s := height / maxf(aabb.end.y, 0.1)
	model.scale = Vector3.ONE * s
	var crown := maxf(maxf(-aabb.position.x, aabb.end.x), maxf(-aabb.position.z, aabb.end.z)) * s
	for mi in meshes:
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as BaseMaterial3D
			if src == null:
				continue
			var m := ShaderMaterial.new()
			m.shader = SHADER
			var leafy := src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
			m.set_shader_parameter("leaves", leafy)
			m.set_shader_parameter("albedo_tex", src.albedo_texture)
			m.set_shader_parameter("normal_tex", src.normal_texture)
			if src.roughness_texture:
				m.set_shader_parameter("rough_tex", src.roughness_texture)
				m.set_shader_parameter("use_rough_tex", true)
			m.set_shader_parameter("roughness", src.roughness)
			m.set_shader_parameter("alpha_cut", src.alpha_scissor_threshold if leafy else 0.5)
			m.set_shader_parameter("tree_height", height)
			m.set_shader_parameter("crown_radius", crown)
			if not leafy:
				m.set_shader_parameter("tint", Color(0.85, 0.85, 0.85))
			mi.set_surface_override_material(i, m)
		# The strands move up to ~3 m (meteor blast): keep them from being culled at the edge.
		mi.extra_cull_margin = 4.0
	var body := StaticBody3D.new()
	body.name = "Trunk"
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = trunk_radius
	cyl.height = 3.0
	col.shape = cyl
	col.position.y = 1.5
	body.add_child(col)
	add_child(body)


func _collect(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)


## A spot on the start hill: a ring around the start, on the left of the first
## view (the moon and the lake are on the right, the path farther left), as
## high as possible and clear of the footpath.
static func spot(terrain: Terrain, start: Vector3, yaw: float, path: FootPath) -> Vector3:
	var best := Vector3.ZERO
	var best_score := -INF
	for deg in range(35, 85, 5):
		for d: float in [6.5, 7.5, 8.5, 9.5]:
			var a := yaw + deg_to_rad(deg) # + = to the left (yaw turns left)
			var xz := Vector2(start.x, start.z) + Vector2(-sin(a), -cos(a)) * d
			if path and path.distance(xz.x, xz.y) < 7.0:
				continue
			var y := terrain.get_height(xz.x, xz.y)
			if y < terrain.water_level + 0.5:
				continue
			var score := y - absf(deg - 55.0) * 0.01 - absf(d - 7.5) * 0.05
			if score > best_score:
				best_score = score
				best = Vector3(xz.x, y, xz.y)
	if best_score == -INF:
		var a := yaw + deg_to_rad(55.0)
		best = start + Vector3(-sin(a), 0.0, -cos(a)) * 7.5
		best.y = terrain.get_height(best.x, best.z)
	return best
