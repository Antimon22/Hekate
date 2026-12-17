extends Node3D
## The torches of the city: where the model has its paper flames
## ("Fackelflammen"), a burning one each (flame.gdshader) and a light that
## flickers on the walls. Far away only the flame is left.
## The model hung many of them in the air, so each looks for the nearest wall
## and gets an iron bracket there, or a stand on the ground (torch_iron.gd).

const Iron := preload("res://worlds/monster/fire/torch_iron.gd")
const SEEK := 4.5 ## metres up to which a wall is looked for
const REACH := 70.0 ## metres up to which a torch lights its surroundings

var giant: Node3D
var _lights: Array[OmniLight3D] = []
var _t := 0.0


func _ready() -> void:
	var spots: Array = [] # [foot, height]
	for mi: MeshInstance3D in giant.find_children("Fackelflammen*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		mi.visible = false
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for first in range(0, idx.size() - 35, 36): # a paper flame: 12 triangles
				var box := AABB(v[idx[first]], Vector3.ZERO)
				for i in range(first, first + 36):
					box = box.expand(v[idx[i]])
				var foot := mi.global_transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)
				if box.size.length() < 2.5 and not spots.any(func(q: Array) -> bool: return foot.distance_to(q[0]) < 0.3):
					spots.append([foot, box.size.y])
	for mi: MeshInstance3D in giant.find_children("Fackelhalter*", "MeshInstance3D", true, false):
		mi.visible = false
	# The walls can be asked once the physics has run.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var on_wall: Array[Transform3D] = []
	var on_ground: Array[Transform3D] = []
	var kept: Array = []
	for q: Array in spots:
		var at := _hang(q[0])
		if at.is_empty() or kept.any(func(k: Array) -> bool: return (at[0] as Transform3D).origin.distance_to(k[0]) < 1.6):
			continue
		var where: Transform3D = at[0]
		(on_wall if at[1] else on_ground).append(where)
		kept.append([where.origin, q[1]])
	print("[torches] %d on walls, %d on stands, %d of %d left out" % [on_wall.size(), on_ground.size(), spots.size() - kept.size(), spots.size()])
	spots = kept
	_place(Iron.bracket(), on_wall)
	_place(Iron.stand(), on_ground)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/monster/fire/flame.gdshader")
	mat.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	var quad := QuadMesh.new()
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = spots.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in spots.size():
		var h: float = maxf(spots[i][1], 0.6) * 1.9
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(h * 0.62, h, h)), spots[i][0] - Vector3.UP * 0.12))
		mm.set_instance_custom_data(i, Color(rng.randf(), 0, 0))
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.56, 0.25)
		light.omni_range = 10.0
		light.omni_attenuation = 1.2
		light.light_specular = 0.6
		light.light_volumetric_fog_energy = 2.0
		light.distance_fade_enabled = true
		light.distance_fade_begin = REACH * 0.7
		light.distance_fade_length = REACH * 0.3
		light.position = spots[i][0] + Vector3.UP * h * 0.45
		add_child(light)
		_lights.append(light)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.extra_cull_margin = 4.0
	add_child(mmi)


func _place(mesh: Mesh, where: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = where.size()
	for i in where.size():
		mm.set_instance_transform(i, where[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.hit_back_faces = false
	return get_world_3d().direct_space_state.intersect_ray(q)


## Where the torch meant for `foot` can really be: [transform of its flame's
## foot, true = on a wall]. Empty if there is neither wall nor ground.
func _hang(foot: Vector3) -> Array:
	var best := {}
	var near := INF
	for drop: float in [0.0, 0.7, 1.4, 2.2, 3.0]:
		var from := foot + Vector3(0, -0.4 - drop, 0)
		for k in 24:
			var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 24.0)
			var hit := _ray(from, from + d * SEEK)
			if hit.is_empty() or absf(hit.normal.y) > 0.35:
				continue
			var far: float = from.distance_to(hit.position) + drop * 0.8
			if far >= near:
				continue
			# Flat and solid: the same wall a bit above, below and to the sides,
			# and free room for the flame in front of it.
			var n := Vector3(hit.normal.x, 0, hit.normal.z).normalized()
			var side := n.cross(Vector3.UP)
			var firm := 0
			for o: Vector3 in [Vector3.UP * 0.25, Vector3.DOWN * 0.25, side * 0.12, -side * 0.12]:
				var h := _ray(hit.position + o + n * 0.5, hit.position + o - n * 0.3)
				firm += int(not h.is_empty() and absf((h.position - hit.position).dot(n)) < 0.28)
			var fire: Vector3 = hit.position + n * Iron.WALL + Vector3.UP * 0.4
			if firm < 3 or not _ray(fire, fire + Vector3.UP * 1.3).is_empty() or not _ray(fire, fire + Vector3.DOWN * 1.0).is_empty():
				continue
			near = far
			best = {"at": fire - n * 0.03, "n": n}
	if not best.is_empty():
		var n: Vector3 = best.n
		return [Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), best.at), true]
	var ground := _ray(foot, foot + Vector3.DOWN * 7.0)
	if not ground.is_empty() and ground.normal.y > 0.8:
		return [Transform3D(Basis.IDENTITY, ground.position + Vector3.UP * Iron.GROUND), false]
	return []


func _process(delta: float) -> void:
	_t += delta
	for i in _lights.size():
		var a := _t * 9.0 + i * 7.3
		_lights[i].light_energy = 5.0 + sin(a) * 0.9 + sin(a * 2.3 + 1.0) * 0.3 + sin(a * 0.37) * 0.3
