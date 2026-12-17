extends Node3D
## The passage behind the stair at the ridge and the cave at the end of the high
## bridge (hollows.gd): rock walls, boulders around the mouths, candles, and in
## the cave crystals and a still pool.

const Hollows := preload("res://worlds/monster/caves/hollows.gd")
const ROUND := 40 ## corners of a ring
const TEX := "res://worlds/monster/giant/tex/stadt/"

var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _lights: Array[OmniLight3D] = []
var _candles: Array = [] ## [foot, height]
var _t := 0.0


func _ready() -> void:
	_rng.seed = 31
	_noise.seed = 12
	_noise.frequency = 0.45
	_noise.fractal_octaves = 4
	var rock := _rock("mossy_rock", Color(0.62, 0.57, 0.5), 0.3)
	var stone := _rock("rock_boulder_dry", Color(0.5, 0.46, 0.41), 0.36)
	_tube(Hollows.PASSAGE, rock, 0.16)
	_tube(Hollows.CAVE, rock, 0.34)
	for k in 2:
		_mouth(Hollows.PASSAGE[k], Hollows.PASSAGE[2], stone, 0.5 + 0.12 * k, 14 + k)
		_mouth(Hollows.PASSAGE[6 - k], Hollows.PASSAGE[4], stone, 0.5 + 0.12 * k, 14 + k)
	_mouth(Hollows.CAVE[1], Hollows.CAVE[2], stone, 0.75, 16)
	# Candles on both sides of the passage, a few in the cave.
	_cluster(Hollows.PASSAGE[2], Hollows.PASSAGE[3], 0.78)
	_cluster(Hollows.PASSAGE[4], Hollows.PASSAGE[3], 0.78)
	_cluster(Hollows.CAVE[3], Hollows.CAVE[4], 0.95)
	_candle_light(Vector3(-26.45, 49.1, -66.25), 5.0)
	_candle_light(Vector3(36.2, 55.0, -62.9), 5.0)
	_altar(Vector3(44.3, 53.5, -59.0), stone)
	_candle_light(Vector3(43.7, 55.1, -59.0), 8.0)
	_burn()
	_crystals()
	_pool(Vector3(41.4, 53.555, -57.9))


func _rock(pic: String, tint: Color, size: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + pic + "_diff_2k.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(TEX + pic + "_nor_gl_2k.jpg")
	m.normal_scale = 1.4
	m.roughness_texture = load(TEX + pic + "_arh_2k.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.ao_enabled = true
	m.ao_texture = m.roughness_texture
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * size
	m.vertex_color_use_as_albedo = true
	return m


## Rock around a line of rings, seen from inside, with collision.
func _tube(line: Array, mat: Material, rough: float) -> void:
	var curve := Curve3D.new()
	for i in line.size():
		var p: Vector3 = line[i][0]
		var before: Vector3 = line[maxi(i - 1, 0)][0]
		var after: Vector3 = line[mini(i + 1, line.size() - 1)][0]
		curve.add_point(p, (before - after) / 6.0, (after - before) / 6.0)
	var rings: Array[PackedVector3Array] = []
	var steps := (line.size() - 1) * 5
	for s in steps + 1:
		var f := float(s) / 5.0
		var i := mini(int(f), line.size() - 2)
		var mid := curve.sample(i, f - i)
		var ahead := curve.sample(mini(int(f + 0.1), line.size() - 2), f + 0.1 - mini(int(f + 0.1), line.size() - 2)) if s < steps else mid
		var back := curve.sample(maxi(int(maxf(f - 0.1, 0.0)), 0), fposmod(maxf(f - 0.1, 0.0), 1.0)) if s > 0 else mid
		var d := (ahead - back)
		d.y = 0.0
		d = d.normalized()
		var side := d.cross(Vector3.UP)
		var t := smoothstep(0.0, 1.0, f - i)
		var r := lerpf(line[i][1], line[i + 1][1], t)
		var ring := PackedVector3Array()
		for k in ROUND:
			var a := TAU * k / ROUND
			var out := side * cos(a) + Vector3.UP * sin(a) * Hollows.HIGH
			var p := mid + Vector3.UP * r * 0.75 + out * r
			var bump := _noise.get_noise_3dv(p) * rough * minf(r, 2.5) + absf(_noise.get_noise_3dv(p * 2.7)) * rough * 0.5
			p += out.normalized() * maxf(bump, -0.12 * r)
			var floor_ := mid.y + _noise.get_noise_2d(p.x * 2.0, p.z * 2.0) * 0.07
			if p.y < floor_:
				p.y = floor_
			ring.append(p)
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for s in rings.size() - 1:
		for k in ROUND:
			var a := rings[s][k]
			var b := rings[s][(k + 1) % ROUND]
			var c := rings[s + 1][k]
			var e := rings[s + 1][(k + 1) % ROUND]
			for p: Vector3 in [a, c, b, b, c, e]:
				var low := clampf((p.y - (line[0][0] as Vector3).y) / 1.2, 0.0, 1.0)
				st.set_color(Color.WHITE * lerpf(0.5, 1.0, low))
				st.set_smooth_group(0)
				st.add_vertex(p)
				faces.append(p)
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	# Which way it is wound depends on the line: look at one normal.
	var arr := mi.mesh.surface_get_arrays(0)
	var mid0: Vector3 = (line[1][0] as Vector3) + Vector3.UP * float(line[1][1]) * 0.75
	var near := 0
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		if verts[i].distance_squared_to(mid0) < verts[near].distance_squared_to(mid0):
			near = i
	if (arr[Mesh.ARRAY_NORMAL][near] as Vector3).dot(mid0 - verts[near]) < 0.0:
		push_warning("caves: wound inside out")
	mi.material_override = mat
	add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_body(shape, Transform3D.IDENTITY)


func _body(shape: Shape3D, at: Transform3D) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	body.transform = at
	add_child(body)


## Boulders, each its own, in an arch around an opening; `to` lies further in.
func _mouth(at: Array, to: Array, mat: Material, size: float, count: int) -> void:
	var d := (to[0] as Vector3) - (at[0] as Vector3)
	d.y = 0.0
	d = d.normalized()
	var side := d.cross(Vector3.UP)
	var r: float = at[1]
	for k in count:
		var a := lerpf(-0.5, PI + 0.5, float(k) / (count - 1))
		var out := side * cos(a) + Vector3.UP * sin(a) * Hollows.HIGH
		var big := size * _rng.randf_range(0.85, 1.25)
		var p := (at[0] as Vector3) + Vector3.UP * r * 0.75 + out * (r + big * 0.62) + d * _rng.randf_range(-0.1, 0.25)
		_boulder(p, Vector3(big, big * _rng.randf_range(0.75, 1.0), big * 1.15), mat)


func _boulder(p: Vector3, size: Vector3, mat: Material) -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 28
	ball.rings = 16
	var arr := ball.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var off := Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * 90.0
	# Cut flat by a few planes, then a little noise: broken rock, not a ball.
	var planes: Array[Vector3] = []
	for i in 9:
		planes.append(Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized())
	for i in v.size():
		var q := v[i]
		for n in planes:
			var over := q.dot(n) - 0.68
			if over > 0.0:
				q -= n * over * 0.92
		v[i] = q * (1.0 + _noise.get_noise_3dv(q * 2.6 + off) * 0.16)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i: int in arr[Mesh.ARRAY_INDEX]:
		st.set_color(Color.WHITE)
		st.add_vertex(v[i].snappedf(0.0005))
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	var turn := Basis.from_euler(Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf() * TAU, _rng.randf_range(-0.4, 0.4)))
	mi.transform = Transform3D(turn.scaled_local(size), p)
	add_child(mi)
	var hull := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for i in range(0, v.size(), 5):
		pts.append(v[i] * size)
	hull.points = pts
	_body(hull, Transform3D(turn, p))


## A few candles on the ground at both walls.
func _cluster(at: Array, to: Array, out: float) -> void:
	var d := ((to[0] as Vector3) - (at[0] as Vector3)).normalized()
	var side := d.cross(Vector3.UP).normalized()
	for s: float in [-1.0, 1.0]:
		for i in _rng.randi_range(3, 5):
			var p := (at[0] as Vector3) + side * s * (out + _rng.randf_range(-0.12, 0.1)) + d * _rng.randf_range(-0.32, 0.32)
			_candles.append([p - Vector3.UP * 0.03, _rng.randf_range(0.1, 0.34)])


func _candle_light(p: Vector3, reach: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.28)
	l.omni_range = reach
	l.omni_attenuation = 1.3
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 40.0
	l.distance_fade_length = 15.0
	l.position = p
	add_child(l)
	_lights.append(l)


## Wax and flames of all candles.
func _burn() -> void:
	var wax := StandardMaterial3D.new()
	wax.albedo_color = Color(0.86, 0.78, 0.62)
	wax.roughness = 0.45
	wax.emission_enabled = true
	wax.emission = Color(1.0, 0.45, 0.15)
	wax.emission_energy_multiplier = 0.25
	var stick := CylinderMesh.new()
	stick.top_radius = 0.032
	stick.bottom_radius = 0.042
	stick.height = 1.0
	stick.radial_segments = 10
	stick.material = wax
	var flame := ShaderMaterial.new()
	flame.shader = preload("res://worlds/monster/fire/flame.gdshader")
	flame.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	var card := QuadMesh.new()
	card.material = flame
	for part in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = stick if part == 0 else card
		mm.instance_count = _candles.size()
		for i in _candles.size():
			var foot: Vector3 = _candles[i][0]
			var h: float = _candles[i][1]
			if part == 0:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1, h, 1)), foot + Vector3.UP * h * 0.5))
			else:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(0.085, 0.17, 0.085)), foot + Vector3.UP * (h - 0.02)))
			mm.set_instance_custom_data(i, Color(_rng.randf(), 0, 0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.visibility_range_end = 60.0
		if part == 1:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


## A block of stone at the end of the cave with candles on it.
func _altar(p: Vector3, mat: Material) -> void:
	for b: Array in [[Vector3(0, 0.42, 0), Vector3(0.55, 0.5, 0.95)], [Vector3(-0.02, 0.98, 0), Vector3(0.75, 0.16, 1.3)]]:
		_boulder_block(p + b[0], b[1], mat)
	for i in 9:
		_candles.append([p + Vector3(_rng.randf_range(-0.45, 0.35), 1.1, -1.0 + i * 0.25 + _rng.randf_range(-0.06, 0.06)), _rng.randf_range(0.1, 0.4)])


func _boulder_block(p: Vector3, half: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = half * 2.0
	box.subdivide_depth = 12
	box.subdivide_width = 8
	box.subdivide_height = 6
	var arr := box.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i: int in arr[Mesh.ARRAY_INDEX]:
		var q := v[i].snappedf(0.001)
		var r := 0.07 # rounded, worn
		var core := q.clamp(-half + Vector3.ONE * r, half - Vector3.ONE * r)
		q = core + (q - core).normalized() * r if q.distance_to(core) > 0.001 else q
		q += (q / half).normalized() * _noise.get_noise_3dv((q + p) * 3.0) * 0.09
		st.set_color(Color.WHITE)
		st.add_vertex(q)
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.position = p
	add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = half * 2.0
	_body(shape, Transform3D(Basis.IDENTITY, p))


func _crystals() -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.04, 0.2, 0.22)
	glass.roughness = 0.12
	glass.metallic_specular = 0.8
	glass.emission_enabled = true
	glass.emission = Color(0.08, 0.6, 0.62)
	glass.emission_energy_multiplier = 0.22
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for c: Vector3 in [Vector3(39.4, 53.5, -62.3), Vector3(42.6, 53.5, -62.7), Vector3(43.4, 53.5, -55.9), Vector3(39.2, 53.5, -57.4)]:
		var mid := Vector3(41.6, 53.5, -59.4)
		for i in _rng.randi_range(6, 9):
			var lean := (mid - c).normalized() * _rng.randf_range(-0.1, 0.7) + Vector3(_rng.randfn(), 0, _rng.randfn()) * 0.28 + Vector3.UP
			var up := lean.normalized()
			var h := _rng.randf_range(0.35, 1.35)
			var r := h * _rng.randf_range(0.09, 0.15)
			var foot := c + Vector3(_rng.randfn(), 0, _rng.randfn()) * 0.3 - up * 0.2
			var x := up.cross(Vector3.RIGHT).normalized()
			var z := up.cross(x)
			for k in 6:
				var a := (x * cos(TAU * k / 6.0) + z * sin(TAU * k / 6.0)) * r
				var b := (x * cos(TAU * (k + 1) / 6.0) + z * sin(TAU * (k + 1) / 6.0)) * r
				var top := foot + up * h
				var tip := foot + up * (h + r * 1.9)
				for q: Vector3 in [foot + a * 0.8, foot + b * 0.8, top + a, top + a, foot + b * 0.8, top + b, top + a, top + b, tip]:
					st.add_vertex(q)
		var l := OmniLight3D.new()
		l.light_color = Color(0.3, 0.95, 1.0)
		l.light_energy = 1.3
		l.omni_range = 5.0
		l.distance_fade_enabled = true
		l.distance_fade_begin = 35.0
		l.distance_fade_length = 10.0
		l.position = c.lerp(mid, 0.2) + Vector3.UP * 0.9
		add_child(l)
	st.generate_normals()
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = glass
	add_child(mi)


func _pool(p: Vector3) -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 1.9
	disc.bottom_radius = 1.9
	disc.height = 0.06
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.008, 0.01)
	m.roughness = 0.07
	m.metallic_specular = 0.7
	disc.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = disc
	mi.scale = Vector3(1.0, 1.0, 0.7)
	mi.position = p
	add_child(mi)


func _process(delta: float) -> void:
	_t += delta
	for i in _lights.size():
		var a := _t * 8.0 + i * 5.1
		_lights[i].light_energy = 1.6 + sin(a) * 0.2 + sin(a * 2.3 + 1.0) * 0.15
