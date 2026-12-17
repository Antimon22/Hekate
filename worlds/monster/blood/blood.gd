extends Node3D
## Blood in the city: it wells up at the heads of the old water channels, runs
## along them and down their chutes, pours off the arm into small lakes where it
## dissolves, and runs from the veins of the arm, the stump and the guts.
## The channels are read from the creature's meshes (material "rinne").

const SPEED := 0.8 ## m/s in the channels: a bit slower than water
const LIFT := 0.13 ## the surface above the channel bed

var _flow_mat: ShaderMaterial
var _pool_mat: ShaderMaterial
## The surfaces are cut into blocks of CHUNK metres, each in two versions:
## finely divided for when you are close (so the waves can move it), coarse
## beyond NEAR_RANGE.
const CHUNK := 10.0
const NEAR_RANGE := 16.0
var _near := {} ## Vector3i block -> SurfaceTool (flow)
var _far := {}
var _pool_near := {}
var _pool_far := {}
var _falls := SurfaceTool.new()
var _ripples: Node
var _wet := {} ## Vector3i metre cell -> surface height (where one can stand in blood)
var _impacts: Array[Vector3] = [] ## where streams land
var _wells: Array[Vector3] = [] ## springs
var _splash: GPUParticles3D
var _t := 0.0
var _strips := 0
var _space: PhysicsDirectSpaceState3D
var _pools: Array[Vector4] = [] ## xyz + radius, so they do not pile up
var _rng := RandomNumberGenerator.new()
var _mountain: Node
var _hollows: Array = [] ## [centre, radius] of the lakes lying in the ground
var wounds: Array = [] ## [position, outward] of the arm veins (for the pictures)
var _drop_mesh: Mesh
var _spill: RefCounted ## lays the blood over steps
var _spills: Array = [] ## [where, how far]: laid out once the ground is dug
var _not: Array[RID] = [] ## what the rays pass through
var stats := {"beds": 0, "chutes": 0, "falls": 0, "springs": 0, "pools": 0, "veins": 0, "guts": 0, "vessels": 0}


func _ready() -> void:
	_rng.seed = 555
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	fn.fractal_octaves = 3
	tex.noise = fn
	_flow_mat = ShaderMaterial.new()
	_flow_mat.shader = preload("res://worlds/monster/blood/flow.gdshader")
	_flow_mat.set_shader_parameter("noise", tex)
	_pool_mat = ShaderMaterial.new()
	_pool_mat.shader = preload("res://worlds/monster/blood/pool.gdshader")
	_pool_mat.set_shader_parameter("noise", tex)
	var dm := SphereMesh.new()
	dm.radius = 0.038
	dm.height = 0.13
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.36, 0.01, 0.012)
	dmat.roughness = 0.2
	dmat.metallic_specular = 0.3 # the bright morning sky turned the drops pink
	dmat.disable_ambient_light = true
	dmat.emission_enabled = true
	dmat.emission = Color(0.1, 0.0, 0.0)
	dm.material = dmat
	_drop_mesh = dm
	await get_tree().physics_frame
	await get_tree().physics_frame
	_space = get_world_3d().direct_space_state
	_mountain = get_parent().get_node("Mountain")
	for body: CollisionObject3D in get_tree().get_nodes_in_group("furniture"):
		_not.append(body.get_rid()) # the blood does not climb the tables
	if is_instance_valid(FX.player):
		_not.append((FX.player as Player).get_rid())
	_spill = preload("res://worlds/monster/blood/spill.gd").new(self)
	_falls.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ripples = preload("res://worlds/monster/blood/ripples.gd").new()
	_ripples.materials = [_flow_mat, _pool_mat] as Array[ShaderMaterial]
	add_child(_ripples)
	# What the drops near you hit: the real ground around the camera.
	var field := GPUParticlesCollisionHeightField3D.new()
	field.size = Vector3(24.0, 14.0, 24.0)
	field.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	field.follow_camera_enabled = true
	add_child(field)
	_splash = _make_drops(40, 2.2, 0.18)
	_splash.emitting = false
	_splash.visibility_range_end = 0.0
	add_child(_splash)
	var giant := get_parent().get_node("Giant")
	var beds: Array[Dictionary] = []
	var chutes: Array[AABB] = []
	for mi: MeshInstance3D in giant.find_children("*Kanaele*", "MeshInstance3D", true, false):
		_read_channels(mi, beds, chutes)
	_channels(beds)
	_chutes(chutes, beds)
	_arm_veins(giant)
	_strand_blood(giant)
	var runnels := _runnels()
	# Bowls in the ground under the lakes, then the lakes into them.
	_mountain.dig(_hollows)
	for h: Array in _hollows:
		_level_lake(h[0], h[1])
	await get_tree().physics_frame
	await get_tree().physics_frame
	for s: Array in _spills:
		_spill.pour(s[0], s[1])
	_ponds()
	for r: PackedVector3Array in runnels:
		_runnel(r)
	for pair: Array in [[_near, _flow_mat, true], [_far, _flow_mat, false], [_pool_near, _pool_mat, true], [_pool_far, _pool_mat, false]]:
		for key: Vector3i in pair[0]:
			_commit(pair[0][key], pair[1], (Vector3(key) + Vector3.ONE * 0.5) * CHUNK, pair[2])
	_commit(_falls, _flow_mat)
	print("[blood] %s" % stats)
	var kinds := {}
	for s: Dictionary in giant.strands.strands:
		kinds[s.kind] = kinds.get(s.kind, 0) + 1
	print("[blood] strands %s" % kinds)


## near: null = always drawn, true = only close, false = only far.
func _commit(st: SurfaceTool, mat: Material, centre := Vector3.ZERO, near: Variant = null) -> void:
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	var mesh := st.commit()
	if near != null:
		# Positions relative to the block's middle: the draw distance counts from there.
		var arr := mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i] -= centre
		arr[Mesh.ARRAY_VERTEX] = v
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mi.position = centre
		if near:
			mi.visibility_range_end = NEAR_RANGE
		else:
			mi.visibility_range_begin = NEAR_RANGE
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.0
	add_child(mi)


func _tool(set_: Dictionary, at: Vector3) -> SurfaceTool:
	var key := Vector3i((at / CHUNK).floor())
	if not set_.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_color(Color(0.5, 0.5, 0.0)) # every vertex needs one, or spill.gd's are refused
		set_[key] = st
	return set_[key]


func _wet_at(p: Vector3) -> void:
	_wet[Vector3i(floori(p.x), floori(p.y + 0.5), floori(p.z))] = p


func _process(delta: float) -> void:
	_t += delta
	var player := FX.player as Player
	if not is_instance_valid(player):
		return
	var at := player.global_position
	# Feet in the blood: push waves and throw drops.
	var moving := Vector2(player.velocity.x, player.velocity.z).length()
	var wading := false
	for dy in [0, -1, 1]:
		var k := Vector3i(floori(at.x), floori(at.y + 0.5) + dy, floori(at.z))
		if _wet.has(k) and absf((_wet[k] as Vector3).y - at.y) < 0.45:
			wading = true
	if wading:
		_ripples.stamp(at, 0.4, 0.03 + moving * 0.03)
		_splash.global_position = at + Vector3.UP * 0.1
	_splash.emitting = wading and moving > 1.0
	for p in _impacts:
		if p.distance_squared_to(at) < 144.0:
			_ripples.stamp(p + Vector3(randf() - 0.5, 0.0, randf() - 0.5) * 0.3, 0.3, 0.09 * randf())
	for p in _wells:
		if p.distance_squared_to(at) < 144.0:
			_ripples.stamp(p, 0.25, 0.07 * maxf(0.0, sin(_t * 4.0 + p.x)))
	# Now and then a heavy drip somewhere near you keeps the surface alive.
	for i in 6:
		var k := Vector3i(floori(at.x) + randi_range(-8, 8), floori(at.y + 0.5) + randi_range(-2, 1), floori(at.z) + randi_range(-8, 8))
		if _wet.has(k):
			_ripples.stamp(_wet[k], 0.16, 0.22)
			break


# ------------------------------------------------------------- channels ----

## The channel pieces are boxes; find the flat beds (a segment each) and the
## upright backs of the chutes.
func _read_channels(mi: MeshInstance3D, beds: Array[Dictionary], chutes: Array[AABB]) -> void:
	for s in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(s)
		if mat == null or mat.resource_name != "rinne":
			continue
		var arr := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		# The boxes follow each other in the index list, 12 triangles each.
		for first in range(0, idx.size() - 35, 36):
			var box := {}
			for i in range(first, first + 36):
				var p := v[idx[i]]
				box[Vector3i((p * 500.0).round())] = mi.global_transform * p
			_classify(box.values(), beds, chutes)


func _classify(pts: Array, beds: Array[Dictionary], chutes: Array[AABB]) -> void:
	if pts.size() != 8:
		return
	var bounds := AABB(pts[0], Vector3.ZERO)
	for p: Vector3 in pts:
		bounds = bounds.expand(p)
	# The four highest corners are the top face, unless the box stands upright.
	pts.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y > b.y)
	# (The model is built at twice the size of the plan: a channel is 1.24 m wide.)
	var a: Vector3 = pts[0]
	if bounds.size.y > 1.2:
		var thin := 1e9
		for i in range(1, 8):
			thin = minf(thin, a.distance_to(pts[i]))
		if thin < 0.4 and minf(bounds.size.x, bounds.size.z) < 2.0:
			chutes.append(bounds)
			return
	var others: Array = [pts[1], pts[2], pts[3]]
	others.sort_custom(func(x: Vector3, y: Vector3) -> bool: return a.distance_to(x) < a.distance_to(y))
	var e1: Vector3 = others[0]
	var e2: Vector3 = others[1]
	var d1 := a.distance_to(e1)
	var d2 := a.distance_to(e2)
	# The side that measures like a channel is across, the other one along.
	var across := e1
	var along := e2
	var width := d1
	var length := d2
	if absf(d2 - 1.2) < absf(d1 - 1.2):
		across = e2
		along = e1
		width = d2
		length = d1
	if width < 0.95 or width > 1.45 or length < 0.4:
		return
	beds.append({"a": (a + across) * 0.5, "b": (along + (others[2] as Vector3)) * 0.5, "w": width})


## Join the pieces end to end, find which way is downstream, lay the blood in,
## put springs at the heads and streams at the outlets.
func _channels(beds: Array[Dictionary]) -> void:
	stats.beds = beds.size()
	var ends: Array[Vector3] = []
	for b in beds:
		ends.append(b.a)
		ends.append(b.b)
	var grid := {}
	for i in ends.size():
		var k := Vector3i((ends[i] / 1.0).floor())
		if not grid.has(k):
			grid[k] = []
		grid[k].append(i)
	# Neighbouring ends of other pieces.
	var near: Array = []
	for i in ends.size():
		var list: Array[int] = []
		var k := Vector3i(ends[i].floor())
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for j: int in grid.get(k + Vector3i(dx, dy, dz), []):
						if j / 2 != i / 2 and Vector2(ends[i].x - ends[j].x, ends[i].z - ends[j].z).length() < 1.0 and absf(ends[i].y - ends[j].y) < 0.8:
							list.append(j)
		near.append(list)
	# An end is open if no piece goes on past it. (The last piece of a channel can
	# be so short that the end before it lies close by too.)
	var open: Array[bool] = []
	for i in ends.size():
		var out := _outward(ends, i)
		open.append((near[i] as Array).all(func(j: int) -> bool:
			return (ends[j] - ends[i]).dot(out) < 0.3 and (ends[j ^ 1] - ends[i]).dot(out) < 0.3))
	# Outlets: open ends with a drop below just past them.
	var dist := PackedFloat32Array()
	dist.resize(ends.size())
	dist.fill(1e9)
	var queue: Array[int] = []
	var outlets: Array[int] = []
	for i in ends.size():
		if not open[i]:
			continue
		var out := _outward(ends, i)
		var past := ends[i] + out * 0.9
		var hit := _ray(past + Vector3.UP * 0.2, past + Vector3.DOWN * 120.0)
		if hit.is_empty() or ends[i].y - hit.position.y > 2.5:
			outlets.append(i)
			dist[i] = 0.0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var step: Array = [[i ^ 1, ends[i].distance_to(ends[i ^ 1])]]
		for j: int in near[i]:
			step.append([j, 0.01])
		for s: Array in step:
			var d: float = dist[i] + s[1]
			if d < dist[s[0]] - 0.001:
				dist[s[0]] = d
				queue.append(s[0])
	for n in beds.size():
		var a := ends[n * 2]
		var b := ends[n * 2 + 1]
		var from := a
		var to := b
		var u := dist[n * 2]
		var v := dist[n * 2 + 1]
		# Downhill; where it is level, toward the nearest outlet.
		if (absf(a.y - b.y) > 0.04 and b.y > a.y) or (absf(a.y - b.y) <= 0.04 and v > u):
			from = b
			to = a
			var t := u
			u = v
			v = t
		var w: float = beds[n].w
		var along := (to - from).normalized()
		# UV.y falls towards the outlet's distance, so neighbours join seamlessly.
		var start := -u if u < 1e8 else (from.x + from.z)
		_strip(from - along * 0.04 + Vector3.UP * LIFT, to + along * 0.04 + Vector3.UP * LIFT, w - 0.08, start, SPEED)
	var poured: Array[Vector3] = []
	for i in outlets:
		if poured.any(func(p: Vector3) -> bool: return p.distance_to(ends[i]) < 2.6):
			continue
		poured.append(ends[i])
		var out := _outward(ends, i)
		_fall(ends[i] + Vector3.UP * LIFT, out * 1.8, 0.95)
	var springs: Array[Vector3] = []
	for i in ends.size():
		if not open[i] or not (near[i] as Array).is_empty() or outlets.has(i):
			continue
		# A head: the channel's other end is not higher than this one.
		if ends[i ^ 1].y > ends[i].y + 0.05:
			continue
		if springs.any(func(p: Vector3) -> bool: return p.distance_to(ends[i]) < 8.0):
			continue
		springs.append(ends[i])
		_spring(ends[i].lerp(ends[i ^ 1], 0.25) + Vector3.UP * LIFT)


func _outward(ends: Array[Vector3], i: int) -> Vector3:
	var d := ends[i] - ends[i ^ 1]
	d.y = 0.0
	return d.normalized()


func _strip(a: Vector3, b: Vector3, width: float, start: float, speed: float) -> void:
	var side := (b - a).cross(Vector3.UP).normalized() * width * 0.5
	_strips += 1 # (where pieces lie over each other, one must be the upper one)
	a.y += 0.004 * (_strips % 4)
	b.y += 0.004 * (_strips % 4)
	var len := a.distance_to(b)
	var mid := (a + b) * 0.5
	var dir := Color((b - a).normalized().x * 0.5 + 0.5, (b - a).normalized().z * 0.5 + 0.5, 0.0)
	for fine: bool in [true, false]:
		var st := _tool(_near if fine else _far, mid)
		var nx := 8 if fine else 1
		var ny := maxi(int(ceil(len / 0.16)), 1) if fine else 1
		for j in ny:
			for i in nx:
				var q: Array = []
				for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
					var u := float(i + c.x) / nx
					var v := float(j + c.y) / ny
					q.append([a.lerp(b, v) + side * (u * 2.0 - 1.0), Vector2(u, start + len * v)])
				for k: int in [0, 2, 1, 1, 2, 3]:
					st.set_color(dir)
					st.set_uv(q[k][1])
					st.set_uv2(Vector2(speed, 0.0))
					st.add_vertex(q[k][0])
	for i in 3:
		_wet_at(a.lerp(b, (i + 0.5) / 3.0))


func _chutes(chutes: Array[AABB], beds: Array[Dictionary]) -> void:
	for c in chutes:
		var mid := c.get_center()
		var foot := Vector3(mid.x, c.position.y, mid.z)
		# The landing piece of the chute shows on which side the blood falls.
		var best := Vector3.ZERO
		var best_d := 4.0
		for b in beds:
			var p: Vector3 = (b.a + b.b) * 0.5
			var d := p.distance_to(foot)
			if d < best_d and d > 0.1:
				best_d = d
				best = Vector3(p.x - foot.x, 0.0, p.z - foot.z).normalized()
		if best == Vector3.ZERO:
			continue
		stats.chutes += 1
		var top := Vector3(mid.x, c.end.y, mid.z) + best * 0.28
		_ribbon(PackedVector3Array([top - best * 0.12, top + best * 0.08 + Vector3.DOWN * 0.15,
			foot + best * 0.5 + Vector3.UP * 0.25]), 1.1, 1.6)
		_drops(foot + best * 0.5 + Vector3.UP * 0.3, 12, 1.4, 0.5)


## A falling stream: a round tube along the points, thinner as it falls faster.
func _ribbon(path: PackedVector3Array, width: float, speed: float) -> void:
	# Divide long steps, so that the lumps can run down it.
	var pts := PackedVector3Array([path[0]])
	for i in range(1, path.size()):
		var n := maxi(int(ceil(path[i].distance_to(path[i - 1]) / 0.22)), 1)
		for k in n:
			pts.append(path[i - 1].lerp(path[i], float(k + 1) / n))
	const SIDES := 14
	# It leaves the channel as a flat sheet and draws together while it falls.
	var level := (path[1] - path[0]) * Vector3(1, 0, 1)
	var x := level.cross(Vector3.UP).normalized() if level.length() > 0.01 else Vector3.RIGHT
	var along := 0.0
	var prev: Array = []
	for i in pts.size():
		var dir := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var y := dir.cross(x).normalized()
		if i > 0:
			along += pts[i].distance_to(pts[i - 1])
		var r := width * 0.32 * lerpf(1.0, 0.5, minf(along / 14.0, 1.0))
		r *= 1.0 + 0.7 * smoothstep(pts.size() - 4.0, pts.size() - 1.0, i) # spreads where it lands
		var round_ := smoothstep(0.1, 1.9, along)
		var now: Array = []
		for s in SIDES + 1:
			var a := TAU * s / SIDES
			now.append([pts[i] + x * cos(a) * r * lerpf(1.45, 1.0, round_) + y * sin(a) * r * lerpf(0.16, 1.0, round_), Vector2(float(s) / SIDES, along)])
		if i > 0:
			for s in SIDES:
				var q: Array = [prev[s], prev[s + 1], now[s], now[s + 1]]
				for k: int in [0, 2, 1, 1, 2, 3]:
					_falls.set_uv(q[k][1])
					_falls.set_uv2(Vector2(speed, 1.0))
					_falls.add_vertex(q[k][0])
		prev = now


## The way of a stream from `from`: [points, what it hits ({} = nothing)].
func _throw(from: Vector3, vel: Vector3) -> Array:
	var path := PackedVector3Array([from - vel.normalized() * 0.15, from])
	var p := from
	var v := vel
	for i in 200:
		var dt := clampf(1.2 / maxf(v.length(), 1.0), 0.03, 0.22)
		v += Vector3.DOWN * 9.8 * dt
		var q := p + v * dt
		var hit := _ray(p, q)
		if not hit.is_empty() and from.y - hit.position.y > 0.4:
			path.append(hit.position + Vector3.UP * 0.05)
			return [path, hit]
		p = q
		path.append(p)
		if p.y < -20.0:
			break
	return [path, {}]


## Does the whole stream land on one flat piece of stone, not half beside it?
func _lands_well(hit: Dictionary, r: float) -> bool:
	if hit.is_empty() or hit.normal.y < 0.85 or _mountain.is_ground(hit.collider):
		return false
	for k in 6:
		var rim: Vector3 = hit.position + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 6.0) * r
		var at := _ray(rim + Vector3.UP * 0.3, rim + Vector3.DOWN * 0.3)
		if at.is_empty() or absf(at.position.y - hit.position.y) > 0.09:
			return false
	return true


## Does it land half on, half beside a step? (Plain earth is fine as it is.)
func _on_edge(hit: Dictionary, r: float) -> bool:
	if not _mountain.is_ground(hit.collider):
		return not _lands_well(hit, r)
	for k in 8:
		var rim: Vector3 = hit.position + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 8.0) * r * 1.6
		var at := _ray(rim + Vector3.UP * 0.5, rim + Vector3.DOWN * 0.3)
		if not at.is_empty() and not _mountain.is_ground(at.collider):
			return true
	return false


## Pour from `from` with a starting velocity until it hits something; a small
## lake where it lands.
func _fall(from: Vector3, vel: Vector3, width: float) -> void:
	var way := _throw(from, vel)
	if not way[1].is_empty() and _on_edge(way[1], width * 0.18):
		# Half on the edge of a step: thrown a little differently it lands on it,
		# best of all so high up that it has steps to run down.
		var best := 2.6
		var first := way
		for i in 15 * 15:
			var k := 0.8 + (i % 15) * 0.05
			@warning_ignore("integer_division")
			var turn := (i / 15 - 7) * 0.075
			var other := _throw(from, (Vector3(vel.x, 0, vel.z) * k).rotated(Vector3.UP, turn) + Vector3.UP * vel.y)
			if not _lands_well(other[1], width * 0.18):
				continue
			var rise: float = other[1].position.y - first[1].position.y
			var off := (other[1].position as Vector3).distance_to(first[1].position) - (1.3 if rise > 0.3 and rise < 1.2 else 0.0)
			if off < best:
				best = off
				way = other
		if way != first:
			stats["moved"] = stats.get("moved", 0) + 1
	var path: PackedVector3Array = way[0]
	var landed: Dictionary = way[1]
	if path.size() < 3:
		return
	stats.falls += 1
	_ribbon(path, width, 3.0)
	_drops(from, 8, 0.6, width * 0.3)
	if not landed.is_empty():
		var height := from.y - (landed.position as Vector3).y
		var radius := clampf(1.2 + height * 0.09, 1.2, 5.0)
		_lake(landed.position, radius)
		_drops(landed.position + Vector3.UP * 0.1, 44, 2.6, width * 0.5)
		_drops(landed.position + Vector3.UP * 0.08, 36, 3.4, width * 0.4, 74.0, 1.7) # flat and wide, in lumps
		_impacts.append(landed.position)


## A pool laid onto the ground, point by point.
func _lake(at: Vector3, radius: float) -> void:
	for p in _pools:
		if Vector3(p.x, p.y, p.z).distance_to(at) < (p.w + radius) * 0.45:
			return
	_pools.append(Vector4(at.x, at.y, at.z, radius))
	stats.pools += 1
	# On the earth it lies in a bowl, level; on stone it is laid on the surface.
	var under := _ray(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.8)
	if not under.is_empty() and _mountain.is_ground(under.collider) and (under.normal as Vector3).y > 0.85:
		_hollows.append([under.position, radius])
		return
	_spills.append([at, clampf(radius, 1.6, 3.0)])


## A level pool filling a bowl of the ground.
func _level_lake(at: Vector3, radius: float) -> void:
	var y: float = at.y - 0.24
	for fine: bool in [true, false]:
		var rings := maxi(int(radius / 0.22), 8) if fine else 4
		var spokes := 56 if fine else 24
		var st := _tool(_pool_near if fine else _pool_far, at)
		for r in rings:
			for s in spokes:
				var q: Array = []
				for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
					var a := TAU * (s + c.x) / spokes
					var uv := Vector2(cos(a), sin(a)) * float(r + c.y) / rings
					var reach: float = radius * 1.05 * _mountain.wobble(a, at)
					q.append([Vector3(at.x + uv.x * reach, y, at.z + uv.y * reach), uv])
				for k: int in [0, 1, 2, 1, 3, 2]:
					st.set_uv(q[k][1])
					st.set_uv2(Vector2(radius, 1.0))
					st.add_vertex(q[k][0])
				if fine and r % 3 == 0 and r < rings * 2 / 3:
					_wet_at(q[0][0])


## The wide hollows of the ground, filled: the shore is where the ground comes up.
func _ponds() -> void:
	var y: float = _mountain.POND
	for box: Rect2 in _mountain.basins:
		for fine: bool in [true, false]:
			var step := 0.5 if fine else 1.0
			var deep := {} # corner -> metres of blood over the ground
			var nx := int(ceil(box.size.x / step))
			var nz := int(ceil(box.size.y / step))
			for j in nz + 1:
				for i in nx + 1:
					deep[Vector2i(i, j)] = y - _mountain.get_height(box.position.x + i * step, box.position.y + j * step)
			for j in nz:
				for i in nx:
					var c: Array[Vector2i] = [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)]
					if c.all(func(k: Vector2i) -> bool: return deep[k] <= 0.0):
						continue
					var st := _tool(_pool_near if fine else _pool_far, Vector3(box.position.x + (i + 0.5) * step, y, box.position.y + (j + 0.5) * step))
					for k: int in [0, 1, 2, 1, 3, 2]:
						st.set_uv(Vector2(deep[c[k]], 0.0))
						st.set_uv2(Vector2(1.0, 2.0))
						st.add_vertex(Vector3(box.position.x + c[k].x * step, y, box.position.y + c[k].y * step))
					if fine and i % 2 == 0 and j % 2 == 0 and deep[c[0]] > 0.05:
						_wet_at(Vector3(box.position.x + i * step, y, box.position.y + j * step))


## From the lakes near a pond the blood runs on into it: winding lines over the ground.
func _runnels() -> Array:
	var out: Array = []
	var spots: Array[Vector3] = [] # well inside the ponds
	for box: Rect2 in _mountain.basins:
		for j in int(box.size.y):
			for i in int(box.size.x):
				var p := Vector3(box.position.x + i, _mountain.POND, box.position.y + j)
				if _mountain.get_height(p.x, p.z) < _mountain.POND - 0.25:
					spots.append(p)
	for h: Array in _hollows:
		var from: Vector3 = h[0]
		if from.y > 1.5:
			continue
		var to := Vector3.INF
		for p: Vector3 in spots:
			if from.distance_to(p) < from.distance_to(to):
				to = p
		if to == Vector3.INF or from.distance_to(to) > 46.0:
			continue
		var d := (to - from) * Vector3(1, 0, 1)
		var side := d.normalized().cross(Vector3.UP)
		for bend: float in [0.0, 3.0, -3.0, 6.0, -6.0, 10.0, -10.0]: # round what stands in the way
			var path := PackedVector3Array()
			var n := int(d.length() / 0.4)
			var free := true
			for i in n + 1:
				var u := float(i) / n
				var ease_ := sin(PI * u)
				var p := from + d * u + side * ease_ * (bend + 1.3 * sin(u * d.length() * 0.33 + from.x) + 0.5 * sin(u * d.length() * 0.9))
				p.y = _mountain.get_height(p.x, p.z)
				if p.y < _mountain.POND - 0.1:
					break
				path.append(p)
				if u > 0.1:
					var hit := _ray(p + Vector3.UP * 2.0, p + Vector3.DOWN * 0.5)
					if not hit.is_empty() and not _mountain.is_ground(hit.collider):
						free = false
						break
			if free and path.size() > 4:
				out.append(path)
				break
	stats["runnels"] = out.size()
	_mountain.keep_bare = out
	return out


func _runnel(path: PackedVector3Array) -> void:
	var along := 0.0
	var before: Array = []
	for i in path.size():
		var d := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]) * Vector3(1, 0, 1)
		var side := d.normalized().cross(Vector3.UP)
		var w := 0.34 + 0.16 * sin(i * 0.31 + path[0].x) + 0.1 * sin(i * 0.83)
		var dir := Color(d.normalized().x * 0.5 + 0.5, d.normalized().z * 0.5 + 0.5, 0.0)
		var row: Array = []
		for k in 5:
			var u := k / 4.0
			var p := path[i] + side * (u * 2.0 - 1.0) * w
			p.y = _mountain.get_height(p.x, p.z)
			# Over the lip of the bowl it comes from, and into the pond.
			p.y = maxf(maxf(_mountain.pressed_height(p), p.y - 0.25) + 0.05 * (1.0 - pow(absf(u * 2.0 - 1.0), 3.0)) + 0.012, _mountain.POND + 0.003)
			row.append([p, Vector2(u, along)])
		if i > 0:
			for set_: Dictionary in [_near, _far]:
				var st := _tool(set_, path[i])
				for k in 4:
					var q: Array = [before[k], before[k + 1], row[k], row[k + 1]]
					for c: int in [0, 1, 2, 1, 3, 2]:
						st.set_color(dir)
						st.set_uv(q[c][1])
						st.set_uv2(Vector2(0.5, 0.0))
						st.add_vertex(q[c][0])
			along += path[i].distance_to(path[i - 1])
		before = row
		_wet_at(path[i])


## Blood welling up, again and again.
func _spring(at: Vector3) -> void:
	stats.springs += 1
	var radius := 0.52
	for fine: bool in [true, false]:
		var st := _tool(_pool_near if fine else _pool_far, at)
		var rings := 9 if fine else 4
		var spokes := 28 if fine else 12
		for r in rings:
			for k in spokes:
				var q: Array = []
				for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
					q.append(Vector2.from_angle(TAU * (k + c.x) / spokes) * float(r + c.y) / rings)
				for c: int in [0, 1, 2, 1, 3, 2]:
					st.set_uv(q[c])
					st.set_uv2(Vector2(radius, 3.0))
					st.add_vertex(at + Vector3(q[c].x * radius, 0.012, q[c].y * radius))
	_wells.append(at)
	_drops(at + Vector3.UP * 0.12, 7, 1.5, 0.08)


func _drops(at: Vector3, amount: int, speed: float, spread: float, wide := 45.0, size := 1.0) -> void:
	var p := _make_drops(amount, speed, spread)
	var pm := p.process_material as ParticleProcessMaterial
	pm.spread = wide
	pm.scale_min *= size
	pm.scale_max *= size
	p.position = at
	add_child(p)


## Drops that fly, hit the real ground (near the camera), creep and stick:
## thick liquid, stretched along the way they move.
func _make_drops(amount: int, speed: float, spread: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.4
	p.preprocess = 1.0
	p.visibility_range_end = 45.0
	p.visibility_aabb = AABB(Vector3(-4, -5, -4), Vector3(8, 9, 8))
	p.collision_base_size = 0.03
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = maxf(spread, 0.05)
	pm.direction = Vector3.UP
	pm.spread = 45.0
	pm.initial_velocity_min = speed * 0.35
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0.0, -9.0, 0.0)
	pm.damping_min = 0.3
	pm.damping_max = 0.9
	pm.scale_min = 0.35
	pm.scale_max = 1.2
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.04
	pm.collision_friction = 0.85
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.7, 0.85))
	shrink.add_point(Vector2(1.0, 0.0))
	var ct := CurveTexture.new()
	ct.curve = shrink
	pm.scale_curve = ct
	p.process_material = pm
	p.draw_pass_1 = _drop_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = _not
	return _space.intersect_ray(q)


# ------------------------------------------------------ the creature ----

## Open veins on the flanks of the arm: a thick dark vein over the flesh, and a
## stream from its end.
func _arm_veins(giant: Node) -> void:
	var arm := giant.find_child("Arm*", true, false)
	if arm == null:
		return
	var made: Array[Vector3] = []
	for x: float in [-132.0, -122.0, -112.0, -100.0, -88.0, -75.0, -62.0, -48.0, -36.0, -22.0, -10.0, 2.0, 16.0, 30.0, 42.0, 55.0]:
		for from_z: float in [-170.0, -135.0, 20.0, 60.0]:
			var y := _rng.randf_range(5.0, 30.0)
			var a := Vector3(x + _rng.randf_range(-6.0, 6.0), y, from_z)
			var hit := _ray(a, Vector3(a.x, y, -55.0))
			if hit.is_empty() or not arm.is_ancestor_of(hit.collider):
				continue
			var at: Vector3 = hit.position
			var n: Vector3 = hit.normal
			if n.y < -0.5 or made.size() >= 10 or made.any(func(p: Vector3) -> bool: return p.distance_to(at) < 16.0):
				continue
			made.append(at)
			wounds.append([at, Vector3(n.x, 0.0, n.z).normalized()])
			# The vein climbs the flank from the wound.
			var pts: Array[Vector3] = [at + n * 0.5]
			var side := n.cross(Vector3.UP).normalized()
			for i in range(1, 7):
				var p := at + Vector3.UP * i * 1.5 + side * sin(i * 1.3 + x) * 0.9
				var h := _ray(p + n * 9.0, p - n * 9.0)
				if h.is_empty():
					break
				pts.append(h.position + h.normal * 0.15)
			_vein(pts, 0.55)
			stats.veins += 1
			var out := Vector3(n.x, 0.0, n.z).normalized()
			_fall(at + n * 0.95, out * 2.2, 0.8)


func _vein(pts: Array[Vector3], radius: float) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.19, 0.015, 0.06)
	m.roughness = 0.35
	for i in pts.size() - 1:
		var d := pts[i + 1] - pts[i]
		if d.length() < 0.05 or d.length() > 5.0:
			continue
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.bottom_radius = radius * (1.0 - 0.13 * i)
		cm.top_radius = radius * (1.0 - 0.13 * (i + 1))
		cm.height = d.length() + radius * 0.6
		cm.radial_segments = 10
		mi.mesh = cm
		mi.material_override = m
		var y := d.normalized()
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		mi.transform = Transform3D(Basis(x, y, x.cross(y)), (pts[i] + pts[i + 1]) * 0.5)
		add_child(mi)


## The open vessels of the stump and the highest loops of the guts keep bleeding.
func _strand_blood(giant: GefesselterGott) -> void:
	var used: Array[Vector3] = []
	for s: Dictionary in giant.strands.strands:
		var rest: PackedVector3Array = s.rest
		var r: float = s.r
		var at := Vector3.ZERO
		var out := Vector3.ZERO
		var width := 0.0
		if s.kind == "gut":
			var best := 0
			for i in rest.size():
				if rest[i].y > rest[best].y:
					best = i
			var along := rest[mini(best + 1, rest.size() - 1)] - rest[maxi(best - 1, 0)]
			out = along.cross(Vector3.UP).normalized()
			at = rest[best] + out * r * 0.95 + Vector3.UP * r * 0.2
			width = clampf(r * 0.3, 0.3, 0.9)
		elif s.kind != "chain":
			at = rest[rest.size() - 1]
			out = (at - rest[rest.size() - 2]).normalized()
			width = clampf(r * 0.9, 0.25, 0.9)
		else:
			continue
		at = giant.to_global(at)
		if at.y < 1.0 or used.any(func(p: Vector3) -> bool: return p.distance_to(at) < 5.0):
			continue
		used.append(at)
		_fall(at, Vector3(out.x, 0.0, out.z).normalized() * 1.0, width)
		stats["guts" if s.kind == "gut" else "vessels"] += 1
	_gut_rim(giant)
	for d: Array in get_parent().get_node("Wound").drips:
		var away: Vector3 = d[1] * Vector3(1, 0, 1)
		var from: Vector3 = d[0] + d[1] * 0.1
		var lands: Dictionary = _throw(from, away.normalized() * 0.5)[1]
		if not lands.is_empty() and _mountain.is_ground(lands.collider):
			_fall(from, away.normalized() * 0.5, _rng.randf_range(0.3, 0.8))
			stats["guts"] += 1
		else:
			_drops(from, 10, 0.5, 0.4) # only drips onto his own flesh


## All round the heap of guts: blood runs from the outermost loops and gathers
## in lakes beside them, where you can see it.
func _gut_rim(giant: GefesselterGott) -> void:
	var pts: Array = [] # [world position, radius]
	var mid := Vector3.ZERO
	for s: Dictionary in giant.strands.strands:
		if s.kind == "gut":
			for p: Vector3 in s.rest:
				pts.append([giant.to_global(p), float(s.r)])
				mid += giant.to_global(p)
	if pts.is_empty():
		return
	mid /= pts.size()
	for sector in 14:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * sector / 14.0)
		var best: Array = []
		var reach := -1e9
		for p: Array in pts:
			var off: Vector3 = p[0] - mid
			off.y = 0.0
			var along := off.dot(dir)
			if along > reach and off.normalized().dot(dir) > 0.9:
				reach = along
				best = p
		if best.is_empty():
			continue
		var r: float = best[1]
		var side: Vector3 = (best[0] as Vector3) + dir * r * 0.95
		# The lake first (the stream's own small one would else take its place).
		var c: Vector3 = (best[0] as Vector3) + dir * (r + 1.8)
		var hit := _ray(Vector3(c.x, 3.0, c.z), Vector3(c.x, -3.0, c.z))
		if not hit.is_empty() and hit.position.y < 1.5:
			_lake(hit.position, _rng.randf_range(4.0, 6.0))
		if side.y > 1.0:
			_fall(side, dir * 1.6, 0.8)
