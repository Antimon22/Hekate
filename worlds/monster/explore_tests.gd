extends Node
## --explore=<dir> (with --world=monster): map where one can walk in the city,
## then walk there for --minutes (default 5), log every spot where the player
## gets stuck, take pictures, and quit. --mapping only prints the map.

const CELL := 0.5
const AREA := Rect2(-125.0, -130.0, 200.0, 145.0) ## x/z of the city
const UP := 0.92 ## highest step
const DOWN := 2.5 ## highest drop to walk off

var dir := ""
var minutes := 5.0
var _space: PhysicsDirectSpaceState3D
var _nodes: Array[Vector3] = []
var _cells := {} # Vector2i -> Array of node indices
var _from := PackedInt32Array()
var _reach: Array[int] = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(3.0)
	var p := FX.player as Player
	_space = p.get_world_3d().direct_space_state
	_build(p)
	_flood(_nearest(p.global_position))
	var top := 0.0
	var lo := Vector2(1e9, 1e9)
	var hi := -lo
	for i in _reach:
		top = maxf(top, _nodes[i].y)
		lo = lo.min(Vector2(_nodes[i].x, _nodes[i].z))
		hi = hi.max(Vector2(_nodes[i].x, _nodes[i].z))
	print("[explore] surfaces %d, reachable %d, highest %.1f, x/z %s .. %s" % [_nodes.size(), _reach.size(), top, lo, hi])
	_print_levels()
	_frontier()
	if "--ladders" in OS.get_cmdline_user_args():
		_plan_ladders()
	elif "--mapping" not in OS.get_cmdline_user_args():
		await _walk(p)
	get_tree().quit()


func _print_levels() -> void:
	var all := {}
	var got := {}
	for n in _nodes:
		all[int(n.y / 10.0)] = all.get(int(n.y / 10.0), 0) + 1
	for i in _reach:
		got[int(_nodes[i].y / 10.0)] = got.get(int(_nodes[i].y / 10.0), 0) + 1
	var keys := all.keys()
	keys.sort()
	for k in keys:
		print("[explore] height %d-%d m: %d of %d spots reachable" % [k * 10, k * 10 + 10, got.get(k, 0), all[k]])


## Where the walking ends high up: the nearest unreached ground above it.
func _frontier() -> void:
	var found: Array[Vector3] = []
	var reached := {}
	for i in _reach:
		reached[i] = true
	for i in _reach:
		var a := _nodes[i]
		if a.y < 46.0:
			continue
		var key := Vector2i(int(round((a.x - AREA.position.x) / CELL)), int(round((a.z - AREA.position.y) / CELL)))
		for dx in range(-6, 7):
			for dz in range(-6, 7):
				for j: int in _cells.get(key + Vector2i(dx, dz), []):
					var b := _nodes[j]
					if reached.has(j) or b.y - a.y < 0.9 or b.y - a.y > 3.5 or b.y < 55.0:
						continue
					if found.all(func(f: Vector3) -> bool: return f.distance_to(b) > 9.0) and found.size() < 14:
						found.append(b)
						print("[explore] gap: from %s up to %s (rise %.1f)" % [a, b, b.y - a.y])


## Greedy: the ladder that opens up the most (and highest) new ground, again
## and again. Prints the list for ladders.gd.
func _plan_ladders() -> void:
	var reached := {}
	for i in _reach:
		reached[i] = true
	var picked := 0
	var tried := {}
	while picked < 30:
		# Pieces of ground not reached yet.
		var comp := {}
		var comps: Array = []
		for start in _nodes.size():
			if reached.has(start) or comp.has(start):
				continue
			var list: Array[int] = [start]
			comp[start] = true
			var head := 0
			var high := 0.0
			while head < list.size():
				var i := list[head]
				head += 1
				high = maxf(high, _nodes[i].y)
				for j: int in _next(i):
					if not comp.has(j) and not reached.has(j):
						comp[j] = true
						list.append(j)
			if list.size() > 120 and high > 4.0:
				comps.append({"list": list, "high": high, "score": list.size() * (1.0 + maxf(0.0, high - 40.0) / 8.0)})
		comps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
		var found := false
		for c: Dictionary in comps:
			var best := []
			var best_cost := 1e9
			var list: Array = c.list
			for n in range(0, list.size(), 2):
				var b: Vector3 = _nodes[list[n]]
				var key := _key(b)
				for dx in range(-5, 6):
					for dz in range(-5, 6):
						for j: int in _cells.get(key + Vector2i(dx, dz), []):
							if not reached.has(j):
								continue
							var a := _nodes[j]
							var dy := b.y - a.y
							var run := Vector2(b.x - a.x, b.z - a.z).length()
							if dy < 0.9 or dy > 26.0 or run < 0.6 or run > 2.6:
								continue
							var cost := dy + run * 3.0
							if cost < best_cost and not tried.has([j, list[n]]) and _ladder_fits(a, b):
								best_cost = cost
								best = [j, list[n]]
			if best.is_empty():
				continue
			tried[best] = true
			var before := reached.size()
			var queue: Array[int] = [best[1]]
			reached[best[1]] = true
			var head := 0
			while head < queue.size():
				for j: int in _next(queue[head]):
					if not reached.has(j):
						reached[j] = true
						queue.append(j)
				head += 1
			picked += 1
			found = true
			print("[ladder] %s %s  +%d up to %.0f" % [_nodes[best[0]], _nodes[best[1]], reached.size() - before, c.high])
			break
		if not found:
			break
	var top := 0.0
	for i: int in reached:
		top = maxf(top, _nodes[i].y)
	print("[explore] with %d ladders: %d spots, highest %.1f" % [picked, reached.size(), top])


func _key(a: Vector3) -> Vector2i:
	return Vector2i(int(round((a.x - AREA.position.x) / CELL)), int(round((a.z - AREA.position.y) / CELL)))


func _next(i: int) -> Array[int]:
	var out: Array[int] = []
	var a := _nodes[i]
	var key := _key(a)
	for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		for j: int in _cells.get(key + o, []):
			var b := _nodes[j]
			var dy := b.y - a.y
			if dy > UP or dy < -DOWN:
				continue
			var h := maxf(a.y, b.y) + 1.0
			var q := PhysicsRayQueryParameters3D.create(Vector3(a.x, h, a.z), Vector3(b.x, h, b.z), 1)
			if _space.intersect_ray(q).is_empty():
				out.append(j)
	return out


## Free air straight up from a, over to b at the top, and a wall to lean on.
func _ladder_fits(a: Vector3, b: Vector3) -> bool:
	var top := Vector3(a.x, b.y + 1.3, a.z)
	if not _clear(a + Vector3.UP * 0.4, top) or not _clear(top, b + Vector3.UP * 1.3) or not _clear(b + Vector3.UP * 0.2, b + Vector3.UP * 1.8):
		return false
	var to := Vector3(b.x - a.x, 0.0, b.z - a.z)
	for h: float in [0.35, 0.75]:
		var at := a + Vector3.UP * maxf(0.5, (b.y - a.y) * h)
		if not _clear(at, at + to.normalized() * (to.length() + 0.5)):
			return true
	return false


func _clear(a: Vector3, b: Vector3) -> bool:
	return _space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty()


## Every walkable surface with head room, column by column.
func _build(p: Player) -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.2
	cap.height = 1.0
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.collision_mask = 1
	sq.exclude = [p.get_rid()]
	for ix in int(AREA.size.x / CELL):
		for iz in int(AREA.size.y / CELL):
			var x := AREA.position.x + ix * CELL
			var z := AREA.position.y + iz * CELL
			var y := 120.0
			for k in 24:
				var q := PhysicsRayQueryParameters3D.create(Vector3(x, y, z), Vector3(x, -1.0, z), 1)
				q.hit_back_faces = false
				var h := _space.intersect_ray(q)
				if h.is_empty():
					break
				y = h.position.y - 0.15
				if h.normal.y < 0.7:
					continue
				sq.transform = Transform3D(Basis(), h.position + Vector3.UP * 1.25)
				if _space.intersect_shape(sq, 1).is_empty():
					var key := Vector2i(ix, iz)
					if not _cells.has(key):
						_cells[key] = []
					_cells[key].append(_nodes.size())
					_nodes.append(h.position)


func _nearest(at: Vector3) -> int:
	var best := 0
	for i in _nodes.size():
		if _nodes[i].distance_squared_to(at) < _nodes[best].distance_squared_to(at):
			best = i
	return best


func _flood(start: int) -> void:
	_from.resize(_nodes.size())
	_from.fill(-1)
	_from[start] = start
	_reach = [start]
	var head := 0
	while head < _reach.size():
		var i := _reach[head]
		head += 1
		var a := _nodes[i]
		var key := Vector2i(int(round((a.x - AREA.position.x) / CELL)), int(round((a.z - AREA.position.y) / CELL)))
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			for j: int in _cells.get(key + o, []):
				if _from[j] >= 0:
					continue
				var b := _nodes[j]
				var dy := b.y - a.y
				if dy > UP or dy < -DOWN:
					continue
				# Nothing in the way at chest height.
				var h := maxf(a.y, b.y) + 1.0
				var q := PhysicsRayQueryParameters3D.create(Vector3(a.x, h, a.z), Vector3(b.x, h, b.z), 1)
				if not _space.intersect_ray(q).is_empty():
					continue
				_from[j] = i
				_reach.append(j)


func _path(to: int) -> Array[int]:
	var out: Array[int] = []
	var i := to
	while _from[i] != i:
		out.push_front(i)
		i = _from[i]
	return out


## Walk to far-apart places (high ones first) with the real controls.
func _walk(p: Player) -> void:
	var start := Time.get_ticks_msec()
	var seen: Array[Vector3] = [p.global_position]
	var stuck := 0
	var goals := 0
	var shots := 0
	var shot_at := 0
	while Time.get_ticks_msec() - start < minutes * 60000.0:
		var here := _nearest(p.global_position)
		_flood(here)
		var goal := -1
		var best := 0.0
		for i in _reach:
			var d := 1e9
			for s in seen:
				d = minf(d, _nodes[i].distance_to(s))
			var score := d + _nodes[i].y * 0.15
			if d > 8.0 and score > best and _path(i).size() < 420:
				best = score
				goal = i
		if goal < 0:
			print("[explore] dead end at %s: back to the start" % p.global_position)
			p.global_position = _nodes[_nearest(Vector3(-58.5, 0.0, -9.0))] + Vector3.UP * 0.1
			seen = [p.global_position]
			await _wait(0.5)
			continue
		goals += 1
		var path := _path(goal)
		var k := 0
		var last_k := 0
		var since := Time.get_ticks_msec()
		Input.action_press("move_forward")
		while k < path.size() and Time.get_ticks_msec() - start < minutes * 60000.0:
			await get_tree().physics_frame
			var at := p.global_position
			# The furthest of the next few waypoints we are already at.
			for n in range(k, mini(k + 4, path.size())):
				var w := _nodes[path[n]]
				if Vector2(w.x - at.x, w.z - at.z).length() < 0.6 and absf(w.y - at.y) < 1.2:
					k = n + 1
					seen.append(w)
			if k >= path.size():
				break
			var to := _nodes[path[k]] - at
			p.rig.yaw = atan2(-to.x, -to.z)
			p.rig.pitch = -0.1
			if k != last_k:
				last_k = k
				since = Time.get_ticks_msec()
			if Time.get_ticks_msec() - since > 2500:
				stuck += 1
				print("[explore] STUCK %d at %s, next point %s (rise %.2f)" % [stuck, at, _nodes[path[k]], _nodes[path[k]].y - at.y])
				await _shot("stuck_%02d" % stuck)
				seen.append(_nodes[goal])
				seen.append(_nodes[path[k]])
				p.global_position = _nodes[path[mini(k + 1, path.size() - 1)]] + Vector3.UP * 0.1
				p.reset_physics_interpolation()
				break
			if Time.get_ticks_msec() - shot_at > 20000:
				shot_at = Time.get_ticks_msec()
				shots += 1
				print("[explore] walking at %s" % at)
				await _shot("walk_%02d" % shots)
		Input.action_release("move_forward")
		seen.append(_nodes[goal])
	print("[explore] done: %d places tried, stuck %d times" % [goals, stuck])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])
