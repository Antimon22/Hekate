extends RefCounted
## Where a stream lands on stone: a puddle that stays on its own level, pours
## over the edge of the step onto the next one, and spatters around it.
## Found with rays on the real steps; laid out along the edge of the step, so
## that the sheets lie on its front.

const CELL := 0.13
const LIFT := 0.035
const LEVEL := 0.075 ## less than this is still the same level
const DEEP := 1.4 ## no blood further down than this

var blood: Node3D
var _o: Vector3
var _x: Vector3
var _z: Vector3
var _h := {} ## cell -> height (NAN: nothing there)
var _cost := {} ## cell -> how used up the blood is there
var _noise := FastNoiseLite.new()


func _init(of: Node3D) -> void:
	blood = of
	_noise.seed = 3
	_noise.frequency = 0.9


## Blood landing at `at`, enough for `reach` metres on the flat.
func pour(at: Vector3, reach: float) -> void:
	_o = at
	_h.clear()
	_cost.clear()
	_x = _front(at)
	_z = Vector3(-_x.z, 0.0, _x.x)
	_spread(reach)
	_build(reach)
	_spatter(at, reach)


func _p(c: Vector2i) -> Vector3:
	return _o + _x * (c.x * CELL) + _z * (c.y * CELL)


## The direction the nearest step looks: across its front.
func _front(at: Vector3) -> Vector3:
	for r: float in [0.25, 0.5, 0.8, 1.2]:
		for k in 12:
			var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 12.0)
			var down: Dictionary = blood._ray(at + d * r + Vector3.UP * 0.4, at + d * r + Vector3.DOWN * DEEP)
			if down.is_empty() or at.y - down.position.y < 0.2:
				continue
			var y: float = (at.y + down.position.y) * 0.5
			var out := Vector3(at.x + d.x * r, y, at.z + d.z * r)
			var hit: Dictionary = blood._ray(out, out - d * r * 1.2)
			if not hit.is_empty() and absf(hit.normal.y) < 0.3:
				return (hit.normal * Vector3(1, 0, 1)).normalized()
	return Vector3.RIGHT


## Height of the stone under a cell, looking down from just above `from`.
func _height(c: Vector2i, from: float) -> float:
	if not _h.has(c):
		var p := _p(c)
		var hit: Dictionary = blood._ray(Vector3(p.x, from + 0.35, p.z), Vector3(p.x, from - DEEP, p.z))
		_h[c] = hit.position.y if not hit.is_empty() and hit.normal.y > 0.6 else NAN
	return _h[c]


## Outward from where it lands, the cheapest way first: not up, gladly down.
func _spread(reach: float) -> void:
	var heap: Array = [[0.0, Vector2i.ZERO]]
	_h[Vector2i.ZERO] = _o.y
	var best := {Vector2i.ZERO: 0.0}
	while not heap.is_empty() and _cost.size() < 1500:
		var top: Array = heap.pop_front()
		var c: Vector2i = top[1]
		if _cost.has(c):
			continue
		_cost[c] = top[0]
		var y: float = _h[c]
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n := c + d
			if _cost.has(n):
				continue
			var to := _height(n, y)
			if is_nan(to) or to > y + LEVEL:
				continue
			var p := _p(n)
			# Uneven stone: fingers instead of a disc.
			var rough := 0.45 + 1.5 * clampf(_noise.get_noise_2d(p.x * 1.7, p.z * 1.7) + 0.45, 0.0, 1.0)
			var cost: float = top[0] + CELL * rough * (1.0 if to > y - LEVEL else 0.5)
			if cost < reach and cost < best.get(n, INF):
				best[n] = cost
				var i := heap.bsearch_custom([cost], func(a: Array, b: Array) -> bool: return a[0] < b[0])
				heap.insert(i, [cost, n])


func _build(reach: float) -> void:
	var exts := {}
	for c: Vector2i in _cost:
		var e := {}
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			e[d] = _edge(c, d, _h[c])
		exts[c] = e
	for near: bool in [true, false]:
		var st: SurfaceTool = blood._tool(blood._pool_near if near else blood._pool_far, _o)
		for c: Vector2i in _cost:
			var y: float = _h[c]
			var ext: Dictionary = exts[c]
			var q: Array = []
			for k: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
				var s := Vector2(_rim(exts, c, Vector2i(k.x, 0), Vector2i(0, k.y)) * k.x, _rim(exts, c, Vector2i(0, k.y), Vector2i(k.x, 0)) * k.y)
				var p := _p(c) + _x * s.x + _z * s.y
				p.y = _corner(c, k, y) + LIFT
				q.append([p, 1.0 - _used(c, k, y) / reach])
			_quad(st, q[0], q[1], q[2], q[3], 0.0, Vector3.UP)
			if near and (c.x + c.y * 2) % 5 == 0 and _cost[c] < reach * 0.6:
				blood._wet_at(_p(c) * Vector3(1, 0, 1) + Vector3.UP * y)
			# Over the edge and down the front.
			for d: Vector2i in ext:
				if not ext[d][1]:
					continue
				var a: Array = q[(1 if d.x > 0 else 0) if d.x != 0 else (2 if d.y > 0 else 0)]
				var b: Array = q[(3 if d.x > 0 else 2) if d.x != 0 else (3 if d.y > 0 else 1)]
				var out := _x * d.x + _z * d.y
				var low: float = ext[d][2]
				var fades := is_nan(low)
				var drop := minf(0.45, DEEP) if fades else y - low
				var rows: Array = [[0.045, -0.02], [0.07, -0.075]] # the worn rim
				var parts := maxi(int(drop / 0.25), 1)
				for k in parts:
					rows.append([0.05, lerpf(-0.075, -drop + 0.06, float(k + 1) / parts)])
				if not fades: # its foot runs out on the next tread
					rows.append([0.085, -drop + 0.035 + LIFT * 0.6])
					rows.append([0.17, -drop + LIFT * 0.9])
				var last := [a, b]
				for r: Array in rows:
					var gone: float = 0.0 if not fades else -r[1] / drop
					var now: Array = []
					for e: Array in [a, b]:
						now.append([e[0] + out * r[0] + Vector3.UP * r[1], e[1] * (1.0 - gone)])
					_quad(st, last[0], last[1], now[0], now[1], 1.0 if r[1] < -0.05 else 0.4, out + Vector3.UP * 0.2)
					last = now


## [how far the cell reaches toward d, does it pour over there, height below].
func _edge(c: Vector2i, d: Vector2i, y: float) -> Array:
	var n := c + d
	var half := CELL * 0.5
	var to := _height(n, y) if not _h.has(n) else _h[n] as float
	var dir := _x * d.x + _z * d.y
	if not is_nan(to) and to > y + LEVEL: # a riser or wall: right up to it
		var p := _p(c) + Vector3.UP * (y - _o.y + 0.1)
		var hit: Dictionary = blood._ray(p, p + dir * CELL * 1.1)
		return [(hit.position - p).dot(dir) + 0.02 if not hit.is_empty() else half, false, 0.0]
	if is_nan(to) or to < y - LEVEL:
		var out := _p(n) + Vector3.UP * (y - _o.y - 0.12)
		var hit: Dictionary = blood._ray(out, out - dir * CELL * 1.6)
		if hit.is_empty() or absf(hit.normal.y) > 0.5:
			return [half, true, to]
		return [(hit.position - _p(c)).dot(dir) - 0.03, true, to]
	return [half, false, 0.0]


## How far the cell reaches toward d at its corner on the side `along`: the edge
## of the step goes on in the next cell, or in the one diagonally before or behind it.
func _rim(exts: Dictionary, c: Vector2i, d: Vector2i, along: Vector2i) -> float:
	var here: Array = exts[c][d]
	if not here[1]:
		return here[0]
	for shift: int in [0, 1, -1]:
		var n := c + along + d * shift
		if exts.has(n) and exts[n][d][1] and absf(_h[n] - _h[c]) < LEVEL:
			return (here[0] + exts[n][d][0] + CELL * shift) * 0.5
	return here[0]


## Height and use at a corner: the mean of the cells that share it on this level.
func _corner(c: Vector2i, k: Vector2i, y: float) -> float:
	var sum := 0.0
	var n := 0
	for o: Vector2i in [Vector2i.ZERO, Vector2i(k.x, 0), Vector2i(0, k.y), k]:
		var h: float = _h.get(c + o, NAN)
		if not is_nan(h) and absf(h - y) < LEVEL:
			sum += h
			n += 1
	return sum / n


func _used(c: Vector2i, k: Vector2i, y: float) -> float:
	var sum := 0.0
	var n := 0
	for o: Vector2i in [Vector2i.ZERO, Vector2i(k.x, 0), Vector2i(0, k.y), k]:
		var h: float = _h.get(c + o, NAN)
		if not is_nan(h) and absf(h - y) < LEVEL:
			sum += _cost.get(c + o, _cost[c] + CELL * 1.5)
			n += 1
	return sum / n


func _quad(st: SurfaceTool, a: Array, b: Array, c: Array, d: Array, hangs: float, outward: Vector3) -> void:
	# All wound the same way round, or the normals cancel out at the rim.
	var n: Vector3 = (a[0] - d[0]).cross(a[0] - b[0]) + (a[0] - c[0]).cross(a[0] - d[0])
	var tri := [a, b, c, b, d, c] if n.dot(outward) > 0.0 else [a, c, b, b, c, d]
	for e: Array in tri:
		var away: Vector3 = e[0] - _o
		st.set_color(Color(clampf(away.x / 8.0 + 0.5, 0, 1), clampf(away.z / 8.0 + 0.5, 0, 1), hangs))
		st.set_uv(Vector2(e[1], hangs))
		st.set_uv2(Vector2(1.0, 4.0))
		st.add_vertex(e[0])


## Drops that flew off and stuck: on the treads, the fronts, the walls near by.
func _spatter(at: Vector3, reach: float) -> void:
	var rng: RandomNumberGenerator = blood._rng
	var st: SurfaceTool = blood._tool(blood._pool_near, at)
	for i in 46:
		var dir := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		dir.y = rng.randf_range(-0.12, 0.75)
		var a := at + Vector3.UP * 0.22
		var far := reach * rng.randf_range(0.5, 1.35)
		var hit: Dictionary = blood._ray(a, a + dir.normalized() * far)
		if hit.is_empty(): # it came down again
			var p := a + dir.normalized() * far
			hit = blood._ray(p, p + Vector3.DOWN * 2.5)
		if hit.is_empty():
			continue
		var n: Vector3 = hit.normal
		var along := dir - n * dir.dot(n)
		along = along.normalized() if along.length() > 0.05 else n.cross(Vector3.RIGHT).normalized()
		if n.y < 0.5:
			along = (Vector3.DOWN - n * Vector3.DOWN.dot(n)).normalized() # runs down the wall
		var side := n.cross(along)
		var r := 0.018 + 0.065 * pow(rng.randf(), 2.2)
		var long := r * rng.randf_range(1.1, 2.4)
		var mid: Vector3 = hit.position + n * 0.03
		const N := 14
		for k in N:
			for u: float in [-1.0, float(k), float(k + 1)]:
				var p := mid
				if u >= 0.0:
					var w := TAU * u / N
					var bulge := 1.0 + 0.25 * sin(w * 3.0 + i)
					p += side * cos(w) * r * bulge + along * sin(w) * long * (bulge if sin(w) > 0.0 else 1.0)
				st.set_color(Color(0.5, 0.5, 1.0))
				st.set_uv(Vector2(1.0 if u < 0.0 else 0.3, 1.0))
				st.set_uv2(Vector2(1.0, 5.0))
				st.add_vertex(p)
