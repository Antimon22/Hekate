extends RefCounted
## What carries a torch of the city: an iron bracket on a wall, or a stand on
## the ground. Both have their origin at the foot of the flame; the wall is at
## z = -WALL behind it, the ground at y = -GROUND below.

const WALL := 0.42
const GROUND := 1.75

var _st: SurfaceTool


static func bracket() -> Mesh:
	var me := new()
	me._begin()
	# plate with two rivets, an arm that swings down and out, a ring, the torch
	me._box(Vector3(0, -0.42, -WALL + 0.0), Vector3(0.13, 0.46, 0.07))
	for y: float in [-0.25, -0.59]:
		me._tube([Vector3(0, y, -WALL + 0.02), Vector3(0, y, -WALL + 0.06)], [0.026, 0.016], 6)
	var arm: Array[Vector3] = []
	for k in 9:
		var t := k / 8.0
		arm.append(Vector3(0, -0.56 - sin(t * PI) * 0.1 + t * 0.14, lerpf(-WALL + 0.02, -0.06, t)))
	me._tube(arm, [0.022], 7)
	me._tube([Vector3(0, -0.28, -WALL + 0.02), Vector3(0, -0.27, -0.06)], [0.016], 6)
	me._torch(-0.62)
	return me._end()


static func stand() -> Mesh:
	var me := new()
	me._begin()
	me._tube([Vector3(0, -GROUND + 0.3, 0), Vector3(0, -0.3, 0)], [0.028, 0.024], 8)
	for k in 3:
		var d := Vector3(sin(TAU * k / 3.0), 0, cos(TAU * k / 3.0))
		me._tube([Vector3(0, -GROUND + 0.62, 0), Vector3(0, -GROUND + 0.4, 0) + d * 0.1, Vector3(0, -GROUND + 0.1, 0) + d * 0.32, Vector3(0, -GROUND - 0.12, 0) + d * 0.42], [0.02, 0.022, 0.02, 0.016], 6)
	me._torch(-0.5)
	return me._end()


## The burning end: a wooden shaft, a basket of bars, two rings.
func _torch(low: float) -> void:
	_tube([Vector3(0, low, 0), Vector3(0, 0.0, 0)], [0.026, 0.04], 8)
	_tube([Vector3(0, -0.12, 0), Vector3(0, -0.02, 0), Vector3(0, 0.05, 0)], [0.05, 0.075, 0.05], 9)
	for k in 6:
		var d := Vector3(sin(TAU * k / 6.0), 0, cos(TAU * k / 6.0))
		_tube([Vector3(0, -0.24, 0) + d * 0.03, Vector3(0, -0.12, 0) + d * 0.085, Vector3(0, 0.1, 0) + d * 0.1, Vector3(0, 0.16, 0) + d * 0.125], [0.009], 4)
	for y: float in [-0.13, 0.05]:
		var ring: Array[Vector3] = []
		for k in 13:
			ring.append(Vector3(sin(TAU * k / 12.0) * 0.095, y, cos(TAU * k / 12.0) * 0.095))
		_tube(ring, [0.012], 5)


func _begin() -> void:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


func _end() -> Mesh:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.085, 0.07, 0.06)
	m.metallic = 0.55
	m.roughness = 0.62
	_st.set_material(m)
	return _st.commit()


func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	# Front faces run clockwise.
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var p := b
		b = c
		c = p
		p = nb
		nb = nc
		nc = p
	for q: Array in [[a, na], [b, nb], [c, nc]]:
		_st.set_normal(q[1])
		_st.add_vertex(q[0])


func _tube(points: Array[Vector3], radii: Array[float], sides: int) -> void:
	var rings: Array = []
	for k in points.size():
		var dir := (points[mini(k + 1, points.size() - 1)] - points[maxi(k - 1, 0)]).normalized()
		var x := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.7 else Vector3.UP).normalized()
		var y := dir.cross(x)
		var ring: Array = []
		for j in sides:
			var t := TAU * j / sides
			var n := x * cos(t) + y * sin(t)
			ring.append([points[k] + n * radii[mini(k, radii.size() - 1)], n])
		rings.append(ring)
	for k in points.size() - 1:
		for j in sides:
			var a: Array = rings[k][j]
			var b: Array = rings[k][(j + 1) % sides]
			var c: Array = rings[k + 1][j]
			var d: Array = rings[k + 1][(j + 1) % sides]
			_tri(a[0], b[0], c[0], a[1], b[1], c[1])
			_tri(b[0], d[0], c[0], b[1], d[1], c[1])
	for e: int in [0, points.size() - 1]:
		var n := (points[e] - points[1 if e == 0 else e - 1]).normalized()
		for j in sides:
			_tri(points[e], rings[e][j][0], rings[e][(j + 1) % sides][0], n, n, n)


func _box(mid: Vector3, size: Vector3) -> void:
	for axis in 3:
		for way: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = way
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = size[(axis + 1) % 3] * 0.5
			var w := Vector3.ZERO
			w[(axis + 2) % 3] = size[(axis + 2) % 3] * 0.5
			var c := mid + n * size[axis] * 0.5
			_tri(c - u - w, c + u - w, c + u + w, n, n, n)
			_tri(c - u - w, c + u + w, c - u + w, n, n, n)
