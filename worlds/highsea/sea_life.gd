extends Node3D
## Life under the boat, to see when you look into the water: a school of
## small silvery fish that keeps to the shade under the drifting boat (as
## fish do under anything that floats) and dives deeper in a storm, and
## specks drifting in the water. Both are solid, so the see-through sea
## shows them, refracted and fading blue with depth.

const FISH := 90

var boat: Node3D ## the school follows it
var storm := 0.0
var fright := 0.0 ## 0..1: something huge is near, the school scatters and dives
var _school: MultiMeshInstance3D
var _specks: MultiMeshInstance3D
var _fish_mat: ShaderMaterial
var _speck_mat: ShaderMaterial
var _pos: PackedVector3Array = []
var _vel: PackedVector3Array = []
var _slot: Array[Vector3] = [] # each fish's place in the school
var _center := Vector3.ZERO
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(caustic_tex: Texture2D, wind: Vector3) -> void:
	_rng.seed = 42
	_fish_mat = ShaderMaterial.new()
	_fish_mat.shader = preload("res://worlds/highsea/fish.gdshader")
	_fish_mat.set_shader_parameter("caustic_tex", caustic_tex)
	_fish_mat.set_shader_parameter("wind_dir", Vector2(wind.x, wind.z))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _fish_mesh()
	mm.instance_count = FISH
	_school = MultiMeshInstance3D.new()
	_school.name = "Fish"
	_school.multimesh = mm
	_school.material_override = _fish_mat
	_school.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_school)
	_center = boat.global_position + Vector3(0, -3.5, 0)
	for i in FISH:
		# A loose lens-shaped school, about 5 m across.
		var r := pow(_rng.randf(), 0.6) * 2.6
		var a := _rng.randf() * TAU
		_slot.append(Vector3(cos(a) * r, _rng.randf_range(-0.7, 0.7) * (1.0 - r / 3.5), sin(a) * r * 0.7))
		_pos.append(_center + _slot[i])
		_vel.append(Vector3.FORWARD * 0.5)

	_speck_mat = ShaderMaterial.new()
	_speck_mat.shader = preload("res://worlds/highsea/specks.gdshader")
	var sm := MultiMesh.new()
	sm.transform_format = MultiMesh.TRANSFORM_3D
	var dot := BoxMesh.new()
	dot.size = Vector3.ONE * 0.022
	sm.mesh = dot
	sm.instance_count = 900
	for i in sm.instance_count:
		var b := Basis(Vector3(_rng.randf(), _rng.randf(), _rng.randf()).normalized(), _rng.randf() * TAU)
		sm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.5, 1.6)),
			Vector3(_rng.randf() * 26.0, _rng.randf() * 13.0, _rng.randf() * 26.0)))
	_specks = MultiMeshInstance3D.new()
	_specks.name = "Specks"
	_specks.multimesh = sm
	_specks.material_override = _speck_mat
	_specks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_specks.custom_aabb = AABB(Vector3(-1e5, -100, -1e5), Vector3(2e5, 200, 2e5))
	add_child(_specks)


func update(delta: float, wave_time: float, sun_dir: Vector3) -> void:
	_t += delta
	_fish_mat.set_shader_parameter("wave_time", wave_time)
	_fish_mat.set_shader_parameter("sun_dir", sun_dir)
	_fish_mat.set_shader_parameter("storm", storm)
	_speck_mat.set_shader_parameter("wave_time", wave_time)
	_speck_mat.set_shader_parameter("fade", 1.0 - smoothstep(0.2, 0.5, storm))

	# The school wanders slowly around under the boat, deeper in a storm.
	var depth := lerpf(3.2, 9.0, maxf(storm, fright)) + sin(_t * 0.13) * 0.8
	var wander := Vector3(sin(_t * 0.071) * 3.5, -depth, cos(_t * 0.053) * 2.5)
	var target := Vector3(boat.global_position.x, 0.0, boat.global_position.z) + wander
	_center = _center.lerp(target, 1.0 - exp(-delta * 0.4))
	var turn := Basis(Vector3.UP, _t * 0.09)
	var mm := _school.multimesh
	for i in FISH:
		var want := _center + turn * _slot[i] * (1.0 + fright * 1.5)
		want += Vector3(sin(_t * 0.7 + i), sin(_t * 0.9 + i * 2.1) * 0.3, cos(_t * 0.6 + i * 1.3)) * 0.35
		var steer := (want - _pos[i]) * 0.9
		var v := _vel[i].lerp(steer.limit_length(1.6 + fright * 2.5), 1.0 - exp(-delta * (1.8 + fright * 3.0)))
		# Keep swimming: a fish never just hangs still.
		if v.length() < 0.35:
			v = v.normalized() * 0.35 if v.length() > 0.001 else Vector3.FORWARD * 0.35
		_vel[i] = v
		_pos[i] += v * delta
		var fwd := Vector3(v.x, v.y * 0.4, v.z).normalized()
		var b := Basis.looking_at(fwd, Vector3.UP) if absf(fwd.y) < 0.95 else Basis.IDENTITY
		mm.set_instance_transform(i, Transform3D(b, _pos[i]))


## A small fish about 30 cm long, nose toward -Z: a body flattened from the
## sides, a forked tail, a small dorsal fin. UV.x runs nose (0) to tail (1).
static func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 12
	var seg := 10
	var length := 0.26
	var pts: Array[PackedVector3Array] = []
	var us := PackedFloat32Array()
	for r in rings + 1:
		var t := float(r) / rings
		var z := -length * 0.5 + t * length
		var rad := 0.036 * pow(sin(PI * clampf(t * 0.92 + 0.04, 0.0, 1.0)), 0.75)
		if t > 0.8:
			rad *= lerpf(1.0, 0.35, (t - 0.8) / 0.2)
		var ring := PackedVector3Array()
		for s in seg:
			var a := TAU * s / seg
			ring.append(Vector3(cos(a) * rad * 0.55, sin(a) * rad * 1.15, z))
		pts.append(ring)
		us.append(t * 0.82)
	for r in rings:
		for s in seg:
			var s2 := (s + 1) % seg
			var a := pts[r][s]
			var b := pts[r][s2]
			var c := pts[r + 1][s2]
			var d := pts[r + 1][s]
			for v in [[a, us[r], s], [c, us[r + 1], s2], [b, us[r], s2], [a, us[r], s], [d, us[r + 1], s], [c, us[r + 1], s2]]:
				st.set_uv(Vector2(v[1], float(v[2]) / seg))
				st.add_vertex(v[0])
	# Forked tail.
	var base := length * 0.5
	for side in [-1.0, 1.0]:
		var p0 := Vector3(0.0, 0.0, base - 0.01)
		var p1 := Vector3(0.0, side * 0.055, base + 0.07)
		var p2 := Vector3(0.0, side * 0.012, base + 0.045)
		for v in [[p0, 0.82], [p1, 1.0], [p2, 0.97]]:
			st.set_uv(Vector2(v[1], 0.5))
			st.add_vertex(v[0])
	# Dorsal fin.
	for v in [[Vector3(0, 0.035, -0.02), 0.45], [Vector3(0, 0.06, 0.02), 0.55], [Vector3(0, 0.03, 0.04), 0.6]]:
		st.set_uv(Vector2(v[1], 0.25))
		st.add_vertex(v[0])
	st.generate_normals()
	var mesh := st.commit()
	return mesh
