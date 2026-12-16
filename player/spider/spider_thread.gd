class_name SpiderThread
extends Node3D
## A spider thread: flies to its target, then hangs between two points and carries
## the spider (it gives way under her, straight for the span of her legs).

const THICKNESS := 0.016
const PARTS := 40
const FLY_SPEED := 48.0

var target := Vector3.ZERO
var target_normal := Vector3.UP
var end := Vector3.ZERO            ## near end (the spinneret, later the ground)
var fixed := false                   ## the near end is glued down
var arrived := false
var load_s := -1.0                  ## where the spider stands on it (m from the near end), -1 = nobody
var load_depth := 0.0
var _load_at := 0.0
var _load_want := 0.0
var _load_v := 0.0
var _flown := 0.0
var _sag := 0.0
var _sag_v := 0.0
var _t := 0.0
var _mesh := ArrayMesh.new()
var _mat: StandardMaterial3D


func _ready() -> void:
	top_level = true
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.93, 0.95, 1.0)
	_mat.emission_enabled = true
	_mat.emission = Color(0.55, 0.62, 0.75)
	_mat.emission_energy_multiplier = 0.35
	_mat.roughness = 0.35
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	add_child(mi)


func length() -> float:
	return end.distance_to(target)


func direction() -> Vector3:
	return (target - end).normalized()


func press(s: float, kick := 0.0) -> void:
	load_s = s
	_load_at = s
	_load_want = clampf(length() * 0.022, 0.08, 0.45) * sin(PI * clampf(s / length(), 0.05, 0.95))
	_load_v += kick


func release() -> void:
	_sag_v = -3.0
	load_s = -1.0
	_load_want = 0.0


func _free_point(s: float) -> Vector3:
	var u := s / maxf(length(), 0.01)
	return end.lerp(target, u) + Vector3.DOWN * _sag * 4.0 * u * (1.0 - u)


func _slope_at(s: float) -> Vector3:
	return (_free_point(minf(s + 0.3, length())) - _free_point(maxf(s - 0.3, 0))).normalized()


## A point on the loaded thread. Under the spider it is straight, so all eight feet touch.
func point_at(s: float) -> Vector3:
	var g := _free_point(s)
	var amount := 1.0 if load_s >= 0.0 else clampf(load_depth / 0.1, 0, 1)
	if amount <= 0.0:
		return g
	var m := _load_at
	var ds := s - m
	var half := minf(1.02, minf(m, length() - m) * 0.95)
	var middle := _free_point(m) + Vector3.DOWN * load_depth
	var t := _slope_at(m)
	if absf(ds) <= half:
		return g.lerp(middle + t * ds, amount)
	var edge := m + signf(ds) * half
	var offset := middle + t * (signf(ds) * half) - _free_point(edge)
	var rest := (length() - edge) if ds > 0 else edge
	return g + offset * clampf(1.0 - (absf(ds) - half) / maxf(rest, 0.01), 0, 1) * amount


func tangent_at(s := -1.0) -> Vector3:
	return _slope_at(load_s if s < 0.0 and load_s >= 0.0 else maxf(s, 0.5))


func _process(delta: float) -> void:
	delta = minf(delta, 0.03)
	_t += delta
	var dist := length()
	if not arrived:
		_flown += FLY_SPEED * delta
		if _flown >= dist:
			arrived = true
			_sag = 0.5
			_patch(target, target_normal, 0.55)
	var want := dist * (0.012 if fixed else 0.03)
	_sag_v += ((want - _sag) * 90.0 - _sag_v * 5.0) * delta
	_sag += _sag_v * delta
	_load_v += ((_load_want - load_depth) * 70.0 - _load_v * 6.0) * delta
	load_depth = maxf(load_depth + _load_v * delta, 0.0)
	_build()


func glue(p: Vector3, n: Vector3) -> void:
	end = p
	fixed = true
	_sag_v = 2.5
	_patch(p, n, 0.42)


func _build() -> void:
	var pts := PackedVector3Array()
	var dist := length()
	for i in PARTS + 1:
		var u := i / float(PARTS)
		if arrived:
			pts.append(point_at(u * dist))
		else:      # in flight: waves
			var s := u * minf(_flown, dist)
			var d := direction()
			var q := d.cross(Vector3.UP).normalized()
			var a := 0.28 * sin(PI * u)
			pts.append(end + d * s + (q * sin(u * 17.0 - _t * 40.0) + Vector3.UP * cos(u * 13.0 - _t * 33.0)) * a)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var ix := PackedInt32Array()
	const E := 7
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if t.length() < 0.5:
			t = direction()
		var a := t.cross(Vector3.UP if absf(t.y) < 0.95 else Vector3.RIGHT).normalized()
		var b := t.cross(a)
		for k in E:
			var w := TAU * k / E
			var o := a * cos(w) + b * sin(w)
			v.append(pts[i] + o * THICKNESS - Vector3.UP * THICKNESS)
			n.append(o)
			if i < pts.size() - 1:
				var p := i * E + k
				var p2 := i * E + (k + 1) % E
				ix.append_array([p, p + E, p2, p2, p + E, p2 + E])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_INDEX] = ix
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## A little web that holds it to a surface
func _patch(p: Vector3, n: Vector3, r: float) -> void:
	var a := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var b := n.cross(a)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = int(p.x * 100 + p.z * 77)
	var tips: Array[Vector3] = []
	for k in 9:
		var w := TAU * k / 9.0 + rnd.randf_range(-0.2, 0.2)
		tips.append((a * cos(w) + b * sin(w)) * r * rnd.randf_range(0.7, 1.15))
	for k in 9:
		_strand(p + n * 0.05, p + tips[k] + n * 0.01, 0.014)
		for f in [0.35, 0.65]:
			_strand(p + tips[k] * f + n * 0.03, p + tips[(k + 1) % 9] * f + n * 0.03, 0.007)


func _strand(p: Vector3, q: Vector3, d: float) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = d * 0.6
	c.bottom_radius = d
	c.height = p.distance_to(q)
	c.radial_segments = 5
	c.rings = 1
	mi.mesh = c
	mi.material_override = _mat
	add_child(mi)
	var y := (q - p).normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
	mi.global_transform = Transform3D(Basis(x, y, x.cross(y)), (p + q) / 2)
