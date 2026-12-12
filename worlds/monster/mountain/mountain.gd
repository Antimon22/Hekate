extends Node3D
## The crumbled mountain under the bound god. footprint.png (400 x 400 px,
## 2 m per pixel, centred) marks where the creature, its chains' pillars and
## its city touch the ground: there the top is flat. Around that the rock
## breaks away in ledges down into a sea of cloud. The pillars far out stand
## on spires of their own.

const CELL := 4.0
const HALF := 480.0
const TOP := -0.25
const RIM := 18.0 ## flat ground kept round the footprint (m)
const DEPTH := 190.0
const ROCK_TEX := "res://worlds/monster/giant/model/stadt_tile_stein2_"

var _side := int(HALF * 2.0 / CELL) + 1
var _dist := PackedFloat32Array() ## metres to the footprint
var _h := PackedFloat32Array()
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_noise.seed = 91
	_noise.frequency = 0.018
	_noise.fractal_octaves = 4
	_rng.seed = 91
	_distances()
	_heights()
	var mat := _rock_material()
	_build_ground(mat)
	_build_boulders(mat)
	_build_clouds()


func _distances() -> void:
	var img: Image = (load("res://worlds/monster/mountain/footprint.png") as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	_dist.resize(_side * _side)
	_dist.fill(100000.0)
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).r > 0.5:
				var ix := clampi(int(round((x * 2.0 - 400.0 + HALF) / CELL)), 0, _side - 1)
				var iz := clampi(int(round((y * 2.0 - 400.0 + HALF) / CELL)), 0, _side - 1)
				_dist[iz * _side + ix] = 0.0
	# Two chamfer passes.
	for pass_ in 2:
		var dir := 1 if pass_ == 0 else -1
		for k in _side:
			var z := k if dir == 1 else _side - 1 - k
			for j in _side:
				var x := j if dir == 1 else _side - 1 - j
				var i := z * _side + x
				var best := _dist[i]
				for o in [Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]:
					var nx: int = x + o.x * dir
					var nz: int = z + o.y * dir
					if nx >= 0 and nz >= 0 and nx < _side and nz < _side:
						var step := CELL * (1.414 if o.x != 0 and o.y != 0 else 1.0)
						best = minf(best, _dist[nz * _side + nx] + step)
				_dist[i] = best


func _heights() -> void:
	_h.resize(_side * _side)
	for iz in _side:
		for ix in _side:
			var x := ix * CELL - HALF
			var z := iz * CELL - HALF
			var i := iz * _side + ix
			var d := _dist[i] + _noise.get_noise_2d(x, z) * 22.0
			var h := TOP
			if d > RIM and _dist[i] > 8.0:
				var drop := (d - RIM) * 3.0
				# Broken ledges: mostly terraces, a little slope.
				var ledge := 17.0 + _noise.get_noise_2d(z * 0.7, x * 0.7) * 8.0
				drop = lerpf(drop, floorf(drop / ledge) * ledge, 0.75)
				drop += _noise.get_noise_2d(x * 4.0, z * 4.0) * 9.0
				h = TOP - clampf(drop, 0.5, DEPTH + _noise.get_noise_2d(x * 2.0, z * 2.0) * 30.0)
			_h[i] = h


## Height of the mountain at world x/z.
func get_height(x: float, z: float) -> float:
	var ix := clampi(int(round((x + HALF) / CELL)), 0, _side - 1)
	var iz := clampi(int(round((z + HALF) / CELL)), 0, _side - 1)
	return _h[iz * _side + ix]


func _rock_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(ROCK_TEX + "albedo.jpg")
	m.albedo_color = Color(0.72, 0.64, 0.58)
	m.vertex_color_use_as_albedo = true
	m.normal_enabled = true
	m.normal_texture = load(ROCK_TEX + "normal.jpg")
	m.normal_scale = 1.4
	m.roughness = 0.95
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / 14.0
	return m


func _vertex(ix: int, iz: int) -> Vector3:
	var p := Vector3(ix * CELL - HALF, _h[iz * _side + ix], iz * CELL - HALF)
	if p.y < TOP - 1.0: # ragged sideways too, on the cliffs only
		p.x += _noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z) * 5.0
		p.z += _noise.get_noise_3d(p.z * 3.0, p.y * 3.0, p.x) * 5.0
	return p


func _build_ground(mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1) # faceted: broken rock
	var faces := PackedVector3Array()
	for iz in _side - 1:
		for ix in _side - 1:
			var a := _vertex(ix, iz)
			var b := _vertex(ix + 1, iz)
			var c := _vertex(ix, iz + 1)
			var d := _vertex(ix + 1, iz + 1)
			if maxf(a.y, maxf(b.y, maxf(c.y, d.y))) < -DEPTH + 40.0:
				continue # hidden under the cloud
			for p: Vector3 in [a, b, c, b, d, c]:
				var shade := clampf(1.0 + p.y / 220.0, 0.25, 1.0)
				shade *= 0.85 + 0.15 * _noise.get_noise_2d(p.x * 2.0, p.z * 2.0 + p.y * 4.0)
				st.set_color(Color(shade, shade, shade))
				st.add_vertex(p)
				faces.append(p)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## A jagged boulder of radius about 1.
func _boulder_mesh(seed_: int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 9
	sphere.rings = 5
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.frequency = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in idx:
		var v := verts[i]
		st.set_color(Color.WHITE)
		st.add_vertex(v * (1.0 + n.get_noise_3dv(v) * 0.8))
	st.generate_normals()
	return st.commit()


## Fallen rock along the rim and on the ledges.
func _build_boulders(mat: Material) -> void:
	var sets: Array = [[], [], [], []]
	var tries := 0
	var count := 0
	while count < 1400 and tries < 60000:
		tries += 1
		var x := _rng.randf_range(-HALF + 8.0, HALF - 8.0)
		var z := _rng.randf_range(-HALF + 8.0, HALF - 8.0)
		var i := clampi(int(round((z + HALF) / CELL)), 0, _side - 1) * _side + clampi(int(round((x + HALF) / CELL)), 0, _side - 1)
		var d := _dist[i]
		if d < 10.0 or d > 70.0:
			continue
		var y := get_height(x, z)
		if y < -150.0:
			continue
		var r := pow(_rng.randf(), 3.0) * (7.0 if d > 22.0 else 2.2) + 0.5
		var basis := Basis.from_euler(Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)) \
			.scaled(Vector3(r, r * _rng.randf_range(0.5, 1.1), r * _rng.randf_range(0.7, 1.3)))
		sets[count % 4].append(Transform3D(basis, Vector3(x, y + r * 0.15, z)))
		count += 1
	for k in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _boulder_mesh(200 + k)
		mm.instance_count = sets[k].size()
		for i in sets[k].size():
			mm.set_instance_transform(i, sets[k][i])
			var s := clampf(1.0 + sets[k][i].origin.y / 220.0, 0.3, 1.0)
			mm.set_instance_color(i, Color(s, s, s))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		add_child(mmi)


func _build_clouds() -> void:
	var shader := Shader.new()
	shader.code = "shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(noise, wp.xz / 900.0 + vec2(TIME * 0.0016, 0.0)).r * 0.65
		+ texture(noise, wp.xz / 260.0 - vec2(0.0, TIME * 0.004)).r * 0.35;
	ALBEDO = mix(vec3(0.45, 0.52, 0.66), vec3(1.0, 0.9, 0.82), smoothstep(0.25, 0.75, n));
	ALPHA = smoothstep(0.2, 0.6, n) * 0.92;
}"
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.012
	tex.noise = fn
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("noise", tex)
	for y in [-95.0, -120.0, -150.0]:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(6000, 6000)
		mi.mesh = pm
		mi.material_override = mat
		mi.position.y = y
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
