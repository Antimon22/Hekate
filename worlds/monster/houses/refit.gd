@tool
extends RefCounted
## Used by chunk_import.gd: the houses came with furniture of plain cubes and a
## stair of posts. This takes it out (picture and collision), builds a worn
## stair, a railing, bedsteads and loose boards from new blocks, and leaves notes
## on the house (meta "places") where furniture.gd puts the rest at run time.
## The houses stand at twice life size; all sizes here are metres in the game.

const GROUND := 0.24 ## top of the floor
const UPPER := 5.8 ## top of the upper floor

var _rng := RandomNumberGenerator.new()
var _climb: Array = []
var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _solid: PackedVector3Array ## triangles of what one can stand on


func rework(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	_rng.seed = hash(str(mi.name)) + 14
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_uv = PackedVector2Array()
	_solid = PackedVector3Array()
	_climb = []
	var gone: Array[AABB] = []
	var keep: Array = [] # per surface: the blocks that stay (first index)
	var treads: Array[AABB] = []
	var rails: Array[AABB] = []
	var boards: Array[AABB] = []
	var shelves := {} # place (x, z, storey) -> lowest board
	var places: Array = []
	var half := Vector2(3, 3)
	var door := INF
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var m := mesh.surface_get_material(s).resource_name if mesh.surface_get_material(s) else ""
		var stay := PackedInt32Array()
		for first in range(0, idx.size() - 35, 36):
			var box := AABB(v[idx[first]], Vector3.ZERO)
			for i in range(first, first + 36):
				box = box.expand(v[idx[i]])
			var c := box.get_center()
			var z := box.size
			var out := true
			if m == "holz" and _is(z, 1.9, 0.14, 1.2):
				places.append(["table", Vector3(c.x, c.y - 1.48, c.z)])
			elif m == "holz" and _is(z, 0.64, 0.12, 0.64):
				places.append(["stool", Vector3(c.x, c.y - 0.88, c.z)])
			elif m == "holz" and _is(z, 0.56, 0.1, 2.0):
				var at := Vector3i(roundi(c.x * 4.0), int(c.y > 5.0), roundi(c.z * 4.0))
				if not shelves.has(at) or shelves[at].y > c.y:
					shelves[at] = c
			elif m == "holz" and _is(z, 3.4, 0.44, 1.6):
				places.append(["bed", Vector3(c.x, c.y - 0.5, c.z)])
			elif m == "holz" and _is(z, 1.4, 0.88, 0.84):
				places.append(["chest", Vector3(c.x, c.y - 0.44, c.z)])
			elif m == "holz" and absf(z.z - 1.7) < 0.05 and absf(z.y - 0.37) < 0.03 and z.x < 1.0:
				treads.append(box)
			elif m == "holz" and (_is(z, 0.14, 1.44, 0.14) or _is(z, 0.1, 0.84, 0.1) or _is(z, 0.14, 3.3, 0.14) or _is(z, 0.16, 1.6, 1.68)):
				pass # legs, uprights, the head of the bed
			elif m == "holz" and absf(z.z - 0.14) < 0.015 and z.x > 0.15 and z.x < 0.4 and box.position.y < 0.05:
				pass # the posts under the steps
			elif m == "holz" and _is(z, 0.12, 1.7, 0.12):
				rails.append(box)
			elif m == "holz" and absf(z.y - 0.14) < 0.02 and absf(z.z - 0.14) < 0.02 and z.x > 1.0 and absf(c.y - 7.5) < 0.1:
				pass # the hand rail
			elif m == "putz" and _is(z, 3.1, 0.28, 1.44) or m == "dach2" and _is(z, 0.7, 0.2, 1.1) or m == "eisen" and _is(z, 0.14, 0.94, 0.9):
				pass
			elif m in ["stein2", "stein3", "dach"] and absf(z.x - 0.28) < 0.015 and absf(z.z - 0.28) < 0.015 and z.y < 0.46:
				pass # the cubes on table and shelves
			else:
				out = false
				if m == "pflaster":
					half = Vector2(z.x, z.z) * 0.5 - Vector2(0.38, 0.38)
				if m == "holz" and absf(z.y - 0.25) < 0.04 and absf(c.y - 5.68) < 0.05:
					boards.append(box)
				if m == "stein3" and absf(z.x - 3.1) < 0.12 and absf(z.z - 1.1) < 0.12 and c.y < 0.2:
					door = c.x
			if out:
				gone.append(box.grow(0.02))
			else:
				stay.append(first)
		keep.append(stay)
	for at: Vector3i in shelves:
		var c: Vector3 = shelves[at]
		places.append(["shelf", Vector3(c.x, GROUND if at.y == 0 else UPPER, c.z)])
	treads.sort_custom(func(a: AABB, b: AABB) -> bool: return a.position.y < b.position.y)
	if treads.size() > 2:
		_stair(treads)
	if rails.size() > 1:
		_railing(rails)
	var left: Array = []
	if not _climb.is_empty(): # the table stood so close that nobody got to the stair
		var need := 0.0
		for p: Array in places:
			if p[0] in ["table", "stool"] and (p[1] as Vector3).y < 3.0:
				need = maxf(need, (_climb[0] as Vector3).z + (3.1 if p[0] == "table" else 2.3) - (p[1] as Vector3).z)
		for p: Array in places:
			if p[0] in ["table", "stool"] and (p[1] as Vector3).y < 3.0:
				p[1] = (p[1] as Vector3) + Vector3(0.3, 0, minf(need, 1.6))
		# Shelf and chest stood right at the first step.
		var clear: Array = []
		for p: Array in places:
			var at: Vector3 = p[1]
			var step: Vector3 = _climb[0]
			if p[0] in ["shelf", "chest"] and at.y < 3.0 and at.x < step.x + 3.0 and at.z < step.z + 2.9:
				at.z = step.z + (2.9 if p[0] == "shelf" else 3.6)
				if at.z > half.y - 1.0:
					continue
				p[1] = at
			clear.append(p)
		places = clear
	for p: Array in places: # upstairs only where the floor still holds
		if (p[1] as Vector3).y < 3.0 or _held(p, boards):
			left.append(p)
			if p[0] == "bed":
				left.append(["mattress", _bed(p[1])])
	_litter(half, door)
	mi.set_meta("places", left)
	if not _climb.is_empty():
		mi.set_meta("stair", _climb) # foot and top, for --housetest
	mi.set_meta("room", [half, door, treads.size() > 0])
	_write(mi, mesh, keep, gone)


func _is(size: Vector3, x: float, y: float, z: float) -> bool:
	return absf(size.x - x) < 0.04 and absf(size.y - y) < 0.03 and absf(size.z - z) < 0.04


func _held(p: Array, boards: Array[AABB]) -> bool:
	var at: Vector3 = p[1]
	var reach := Vector2(1.4, 0.3) if p[0] == "bed" else Vector2(0.45, 0.25)
	for x: float in [-reach.x, 0.0, reach.x]:
		var ok := false
		for b in boards:
			ok = ok or (at.x + x > b.position.x - 0.08 and at.x + x < b.end.x + 0.08 and at.z > b.position.z and at.z < b.end.z)
		if not ok:
			return false
	return true


# --------------------------------------------------------------- blocks ----

## A block from its 8 corners: bit 1 = far x, bit 2 = high, bit 4 = far z.
func _block(c: Array[Vector3], solid := false) -> void:
	var mid := Vector3.ZERO
	for p in c:
		mid += p / 8.0
	for f: Array in [[2, 3, 6, 7], [0, 4, 1, 5], [1, 5, 3, 7], [0, 2, 4, 6], [4, 6, 5, 7], [0, 1, 2, 3]]:
		var q: Array[Vector3] = [c[f[0]], c[f[1]], c[f[2]], c[f[3]]]
		var n := (q[1] - q[0]).cross(q[2] - q[0]).normalized()
		if n.dot((q[0] + q[3]) * 0.5 - mid) < 0.0:
			n = -n
		for tri: Array in [[0, 1, 2], [2, 1, 3]]:
			var o: Array = tri
			if (q[tri[2]] - q[tri[0]]).cross(q[tri[1]] - q[tri[0]]).dot(n) < 0.0:
				o = [tri[0], tri[2], tri[1]]
			for k: int in o:
				_v.append(q[k])
				_n.append(n)
				_uv.append(Vector2(q[k].x + q[k].z, q[k].y) / 3.0)
				if solid:
					_solid.append(q[k])


func _box(at: Transform3D, size: Vector3, solid := false) -> void:
	var c: Array[Vector3] = []
	for i in 8:
		c.append(at * (size * Vector3(0.5 if i & 1 else -0.5, 0.5 if i & 2 else -0.5, 0.5 if i & 4 else -0.5)))
	_block(c, solid)


## Only to walk on: nobody should have to jump where one board is gone.
func _hidden(at: Vector3, size: Vector3) -> void:
	var shown := _v.size()
	_box(Transform3D(Basis.IDENTITY, at), size, true)
	_v.resize(shown)
	_n.resize(shown)
	_uv.resize(shown)


func _beam(a: Vector3, b: Vector3, wide: float, high: float, solid := false) -> void:
	var x := (b - a).normalized()
	var z := x.cross(Vector3.UP if absf(x.y) < 0.95 else Vector3.BACK).normalized()
	_box(Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5), Vector3(a.distance_to(b), high, wide), solid)


func _turn(x: float, y: float, z: float) -> Basis: # degrees at random, up to
	return Basis.from_euler(Vector3(deg_to_rad(_rng.randf_range(-x, x)), deg_to_rad(_rng.randf_range(-y, y)), deg_to_rad(_rng.randf_range(-z, z))))


# ---------------------------------------------------------------- stair ----

## Two stringers with boards between them, two boards for each old step; some
## have gone, some have snapped. It still carries you.
func _stair(old: Array[AABB]) -> void:
	var n := old.size()
	var first := old[0].get_center()
	var run := (old[n - 1].get_center().x - first.x) / (n - 1)
	var x0 := first.x - run * 0.5
	var z0 := first.z
	var whole := n >= 10
	_climb = [Vector3(x0 - 0.9 * signf(run), GROUND, z0), Vector3(x0 + run * n, 0.58 * n, z0)]
	var slope := 0.58 / run
	var end := x0 + run * n
	for side: float in [-1.0, 1.0]:
		var z := z0 + side * 0.78
		var x1 := end - 0.02 if whole else end + _rng.randf_range(0.1, 0.7)
		var c: Array[Vector3] = []
		for i in 8:
			var x := x1 if i & 1 else (x0 - 0.12 if side < 0.0 else x0 + 1.15)
			c.append(Vector3(x, (x - x0) * slope + ((0.38 if side < 0.0 else 0.16) if i & 2 else -0.14), z + (0.06 if i & 4 else -0.06)))
		_block(c, true)
		for u: float in [0.5, 0.93]: # what it stands on
			var x := lerpf(x0, end, u)
			_beam(Vector3(x, GROUND - 0.04, z), Vector3(x + _rng.randf_range(-0.05, 0.05), (x - x0) * slope - 0.08, z), 0.16, 0.16, true)
		if side > 0.0 or whole:
			var x := lerpf(x0, end, 0.5)
			if side > 0.0: # a brace across, under the steps
				_beam(Vector3(x, (x - x0) * slope * 0.45, z0 - 0.76), Vector3(x, (x - x0) * slope - 0.3, z0 + 0.76), 0.09, 0.14)
	# The wall leaves no room in front of the first step: a low block beside it,
	# from which one turns onto the stair.
	for k in 3:
		_box(Transform3D(_turn(0.6, 1.2, 0.6), Vector3(x0 + 0.62, GROUND + 0.25, z0 + 0.98 + k * 0.27)), Vector3(1.16 + _rng.randf_range(-0.04, 0.04), 0.09, 0.25), true)
	for k in 2:
		_box(Transform3D(_turn(0, 2.0, 0), Vector3(x0 + 0.25 + k * 0.75, GROUND + 0.1, z0 + 1.25)), Vector3(0.13, 0.22, 0.72), true)
	var last_gone := true
	for j in range(1, n * 2):
		var at := Vector3(x0 + run * 0.5 * (j + 0.5), 0.29 * (j + 1) - 0.045, z0)
		var luck := _rng.randf()
		if j < n * 2 - 1 and not last_gone and luck < 0.13:
			last_gone = true
			_hidden(at, Vector3(run * 0.5 + 0.09, 0.08, 1.46))
			if luck < 0.07: # snapped: the stump hangs down from one side
				var side := 1.0 if _rng.randf() < 0.5 else -1.0
				var b := Basis(Vector3.RIGHT, side * deg_to_rad(_rng.randf_range(18, 34)))
				_box(Transform3D(b, at + Vector3(0, -0.12, side * 0.42)), Vector3(run * 0.5 + 0.07, 0.08, 0.66))
			continue
		last_gone = false
		_box(Transform3D(_turn(1.5, 2.5, 2.0), at + Vector3(_rng.randf_range(-0.02, 0.02), 0, 0)), Vector3(run * 0.5 + 0.09, 0.08, 1.46), true)
	# The hand rail on the open side.
	var posts: Array[Vector3] = []
	var count := 4 if whole else 3
	for k in count:
		var x := lerpf(x0 + 0.1, end - 0.25, float(k) / (count - 1))
		var foot := Vector3(x, (x - x0) * slope + 0.1, z0 + 0.88)
		var top := foot + Vector3(_rng.randf_range(-0.07, 0.07), 1.2, _rng.randf_range(-0.03, 0.06))
		if _rng.randf() < 0.18: # broken off
			top = foot.lerp(top, _rng.randf_range(0.35, 0.6))
			posts.append(Vector3.INF)
		else:
			posts.append(top)
		_beam(foot, top, 0.1, 0.1)
	_rail_between(posts, 0.62)


## A rail from post to post; where one is missing it has come down.
func _rail_between(posts: Array[Vector3], drop: float) -> void:
	for k in posts.size() - 1:
		var a := posts[k]
		var b := posts[k + 1]
		if a == Vector3.INF and b == Vector3.INF or _rng.randf() < 0.15:
			continue
		if a == Vector3.INF or b == Vector3.INF:
			var held := b if a == Vector3.INF else a
			var way := -1.0 if a == Vector3.INF else 1.0
			_beam(held + Vector3(-0.06 * way, 0.0, 0.02), held + Vector3(way * 0.75, -drop - _rng.randf_range(0.2, 0.4), 0.05), 0.08, 0.11)
		else:
			_beam(a + (a - b).normalized() * 0.07, b + (b - a).normalized() * 0.07, 0.08, 0.11)


func _railing(old: Array[AABB]) -> void:
	old.sort_custom(func(a: AABB, b: AABB) -> bool: return a.position.x < b.position.x)
	var posts: Array[Vector3] = []
	for b in old:
		var foot := Vector3(b.get_center().x, UPPER - 0.1, b.get_center().z)
		var top := foot + Vector3(_rng.randf_range(-0.05, 0.05), 1.15, _rng.randf_range(-0.05, 0.05))
		if _rng.randf() < 0.15:
			top = foot.lerp(top, 0.4)
			posts.append(Vector3.INF)
		else:
			posts.append(top)
		_beam(foot, top, 0.11, 0.11)
	_rail_between(posts, 0.5)


# ------------------------------------------------------------ furniture ----

## A bedstead; gives the place of the straw sack on it.
func _bed(at: Vector3) -> Transform3D:
	const LONG := 2.7
	const WIDE := 1.35
	var frame := Transform3D(Basis.IDENTITY, at + Vector3(-1.62, 0.0, 0.1)) # head end, on the floor
	var sunk := _rng.randf() < 0.5
	if sunk: # the legs at its foot gave way
		frame.basis = Basis(Vector3.BACK, -asin(0.34 / LONG)) * _turn(1.0, 2.0, 0.0)
	for z: float in [-WIDE * 0.5, WIDE * 0.5]:
		for end: int in [0, 1]:
			var high := (1.25 if end == 0 else 0.72) + _rng.randf_range(-0.04, 0.04)
			var low := 0.36 if sunk and end == 1 else 0.0
			_box(frame * Transform3D(Basis.IDENTITY, Vector3(end * LONG, (high + low) * 0.5, z)), Vector3(0.13, high - low, 0.13))
		_box(frame * Transform3D(Basis.IDENTITY, Vector3(LONG * 0.5, 0.42, z)), Vector3(LONG, 0.2, 0.07), true)
	for k in 3: # the head
		if k == 2 and _rng.randf() < 0.4:
			continue
		_box(frame * Transform3D(_turn(0, 0, 0) * Basis(Vector3.RIGHT, deg_to_rad(_rng.randf_range(-2, 2))), Vector3(0.0, 0.55 + k * 0.25, 0.0)), Vector3(0.05, 0.22, WIDE))
	_box(frame * Transform3D(Basis.IDENTITY, Vector3(LONG, 0.5, 0.0)), Vector3(0.05, 0.22, WIDE))
	for k in 9:
		var p := Vector3(0.2 + k * (LONG - 0.4) / 8.0, 0.42, 0.0)
		var luck := _rng.randf()
		if luck < 0.15:
			continue
		if luck < 0.3:
			_box(frame * Transform3D(Basis(Vector3.RIGHT, 0.3), p + Vector3(0, -0.12, 0.1)), Vector3(0.13, 0.04, WIDE * 0.8))
		else:
			_box(frame * Transform3D(_turn(1, 3, 0), p), Vector3(0.14, 0.04, WIDE))
	if _rng.randf() < 0.35: # the sack slid off, half on the floor
		return frame * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-27.0)), Vector3(LONG * 0.5, 0.42, -0.42))
	return frame * Transform3D(_turn(0.5, 2.0, 0.5), Vector3(LONG * 0.5, 0.46, 0.0))


## Boards that came down from roof and ceiling.
func _litter(half: Vector2, door: float) -> void:
	for k in _rng.randi_range(3, 6):
		var long := _rng.randf_range(0.7, 1.9)
		var p := Vector3(_rng.randf_range(-half.x + 0.9, half.x - 0.9), GROUND + 0.05 + k * 0.012, _rng.randf_range(-half.y + 1.0, half.y - 0.8))
		if door != INF and absf(p.x - door) < 1.0 and p.z > half.y - 1.8:
			continue
		_box(Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, PI)) * _turn(2.0, 0.0, 3.0), p), Vector3(long, 0.06, _rng.randf_range(0.14, 0.26)))


# ---------------------------------------------------------------- write ----

func _write(mi: MeshInstance3D, mesh: ArrayMesh, keep: Array, gone: Array[AABB]) -> void:
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var ni := PackedInt32Array()
		for first: int in keep[s]:
			ni.append_array(idx.slice(first, first + 36))
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		if mat and mat.resource_name == "holz":
			# Each block gets its own corners (chunk_import moves them singly).
			for first in range(0, _v.size(), 36):
				var known := {}
				for i in range(first, first + 36):
					var key := [_v[i], _n[i]]
					if not known.has(key):
						known[key] = v.size()
						v.append(_v[i])
						n.append(_n[i])
						uv.append(_uv[i])
					ni.append(known[key])
		if ni.is_empty():
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_INDEX] = ni
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(out.get_surface_count() - 1, mat)
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out
	for cs: CollisionShape3D in mi.find_children("*", "CollisionShape3D", true, false):
		var shape := cs.shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var faces := shape.get_faces()
		var left := PackedVector3Array()
		for t in range(0, faces.size(), 3):
			var inside := false
			for g in gone:
				if g.has_point(faces[t]) and g.has_point(faces[t + 1]) and g.has_point(faces[t + 2]):
					inside = true
					break
			if not inside:
				left.append_array([faces[t], faces[t + 1], faces[t + 2]])
		left.append_array(_solid)
		shape = ConcavePolygonShape3D.new() # houses may share one
		shape.set_faces(left)
		cs.shape = shape
