extends Node3D
## Grass and thickets on the mountain. One tile of plants per kind is drawn over
## and over on a grid around the camera; the shaders put every plant on the
## ground and decide how it looks there (meadow.gdshaderinc), so nothing has to
## be placed when the world loads and only what is near costs anything.

const NOISE := preload("res://worlds/monster/giant/tex/rauschen.png")

var mountain: Node3D
var _kinds: Array = [] ## [tile size, tiles (MultiMeshInstance3D), grid offsets, last cell]
var _map: ImageTexture


func _ready() -> void:
	refresh()
	_kind(_tuft(9, 0.36, 0.11, 0.014), 12.0, 2200, 3, preload("grass.gdshader"), {"reach": 34.0, "height": 1.0})
	_kind(_tuft(9, 0.55, 0.32, 0.035), 20.0, 1100, 5, preload("grass.gdshader"), {"reach": 92.0, "begin": 22.0, "height": 1.15})
	_kind(_shrub(), 28.0, 260, 5, preload("shrub.gdshader"), {"reach": 135.0, "size": 1.35, "leaf": load("res://worlds/monster/plants/leaf_broad.png")})
	_kind(_shrub(), 80.0, 620, 6, preload("shrub.gdshader"), {"reach": 470.0, "begin": 120.0, "size": 2.3, "leaf": load("res://worlds/monster/plants/leaf_broad.png")})


## Read the mountain's heights (again, after the blood has dug its bowls).
func refresh() -> void:
	var img: Image = mountain.growth_map()
	if _map == null:
		_map = ImageTexture.create_from_image(img)
	else:
		_map.update(img)


func _kind(mesh: Mesh, size: float, count: int, rings: int, shader: Shader, values: Dictionary) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("ground_map", _map)
	mat.set_shader_parameter("noise_tex", NOISE)
	mat.set_shader_parameter("earth_map", mountain._earth_tex)
	for k: String in values:
		mat.set_shader_parameter(k, values[k])
	mesh.surface_set_material(0, mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	for i in count:
		var b := Basis(Vector3.UP, rng.randf() * TAU)
		mm.set_instance_transform(i, Transform3D(b, Vector3(rng.randf() * size, 0.0, rng.randf() * size)))
	var tiles: Array = []
	var at: Array[Vector2i] = []
	for z in range(-rings, rings + 1):
		for x in range(-rings, rings + 1):
			if Vector2(x, z).length() > rings + 0.5:
				continue
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			# The shader lifts the plants onto the ground.
			mmi.custom_aabb = AABB(Vector3(-2, -60, -2), Vector3(size + 4, 100, size + 4))
			add_child(mmi)
			tiles.append(mmi)
			at.append(Vector2i(x, z))
	_kinds.append([size, tiles, at, Vector2i(1 << 20, 0)])


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for k: Array in _kinds:
		var here := Vector2i(floori(cam.global_position.x / k[0]), floori(cam.global_position.z / k[0]))
		if here == k[3]:
			continue
		k[3] = here
		for i in k[1].size():
			var c: Vector2i = here + k[2][i]
			k[1][i].position = Vector3(c.x * k[0], 0.0, c.y * k[0])


## A tuft: blades leaning out of one spot, each bent over toward its tip.
func _tuft(blades: int, tall: float, spread: float, wide: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blades:
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-out.z, 0.0, out.x).rotated(Vector3.UP, rng.randf_range(-0.6, 0.6))
		var root := out * rng.randf() * spread
		var h := tall * rng.randf_range(0.55, 1.1)
		var lean := rng.randf_range(0.1, 0.55) * h
		var rows: Array = []
		for s in 4:
			var t := s / 3.0
			var p := root + Vector3.UP * h * (t - 0.12 * t * t) + out * lean * t * t
			rows.append([p - side * wide * (1.0 - t) * 0.5, p + side * wide * (1.0 - t) * 0.5, t])
		for s in 3:
			for q: Array in ([[s, 0], [s + 1, 0], [s, 1], [s, 1], [s + 1, 0], [s + 1, 1]] if s < 2 else [[s, 0], [s + 1, 0], [s, 1]]):
				st.set_normal((out + Vector3.UP * 0.3).normalized())
				st.set_uv(Vector2(q[1], rows[q[0]][2]))
				st.add_vertex(rows[q[0]][q[1]])
	st.index()
	return st.commit()


## A low plant: leaf cards standing and leaning round its middle.
func _shrub() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in 13:
		var a := c * 2.4 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0.0, sin(a))
		var tilt := rng.randf_range(0.25, 1.15)
		var n := (out * sin(tilt) + Vector3.UP * cos(tilt)).normalized()
		var x := n.cross(Vector3.UP).normalized().rotated(n, rng.randf_range(-0.5, 0.5))
		var y := x.cross(n)
		var mid := out * rng.randf_range(0.1, 0.55) + Vector3.UP * rng.randf_range(0.22, 0.6)
		var s := rng.randf_range(0.3, 0.46)
		for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			st.set_normal(n)
			st.set_uv(k * 0.5 + Vector2(0.5, 0.5))
			st.add_vertex(mid + (x * k.x + y * k.y) * s + n * 0.12 * k.x * k.y)
	st.index()
	return st.commit()
