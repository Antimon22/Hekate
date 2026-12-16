@tool
extends EditorScenePostImport
## Runs when the creature's models are imported: cuts the huge meshes into
## blocks of CELL metres, each with its own levels of detail. So what is near is
## drawn finely and what is far (or behind you) coarsely or not at all. The
## result lives in .godot/ only; the .glb files stay as they are.

const CELL := 40.0
const MIN_SIZE := 48.0 ## smaller meshes stay whole
## Small dressing: casts no shadow and is left out beyond this distance.
const DRESSING := {"Deko_Moosblatt": 170.0, "Pflanzen": 170.0, "Kleinzeug": 140.0, "Haengeranken": 220.0,
	"Ranken": 260.0, "Adern_Mauern": 220.0, "Fackelhalter": 160.0, "Moos_Kopf": 260.0}
## Left as they are: the blood reads the channels from these.
const KEEP := ["Kanaele", "Stege_Kanaele"]
## Leaf materials of the model (flat squares) become photographed sprigs:
## material -> [picture, size against the old square].
const LEAVES := {"Laub": ["leaf_ivy", 2.1], "Moosblatt": ["leaf_moss", 1.9]}

## Stones get truly rounded, worn edges and an uneven face:
## material -> [radius (m), steps of the curve, how deep the dents are (m)].
const ROUND := {"pflaster": [0.11, 3, 0.055], "stein1": [0.13, 1, 0.11], "stein2": [0.13, 1, 0.11], "stein3": [0.12, 1, 0.1],
	"holz": [0.05, 1, 0.05], "dunkel": [0.05, 1, 0.05], "dach": [0.04, 1, 0.04], "dach2": [0.04, 1, 0.04]}
## Nothing was nailed on quite straight: material -> [turned (degrees), shifted (m), bent (m)].
const CROOKED := {"holz": [1.6, 0.02, 0.16], "dunkel": [1.6, 0.02, 0.16], "dach": [6.0, 0.045, 0.09], "dach2": [6.0, 0.045, 0.09]}
## Walls one walks right past: a finer curve.
const FINE := ["Stege_Mauern", "Pfeiler", "Bruecken"]

const CUSTOM_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

var _leaf_mats := {}
var _dents := FastNoiseLite.new()


func _post_import(scene: Node) -> Object:
	_leaf_mats.clear()
	var list := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		list.append(scene)
	_square_and_clear(list)
	for mi: MeshInstance3D in list:
		_leafify(mi)
		if scene.name == "stadt":
			_mark_blocks(mi)
		_chunk(mi, scene)
	return scene


## The city is built of some 45000 blocks: stones, beams, tiles, each 12
## triangles. Here every side of every block learns where on it you are, so
## city.gdshader can round and wear its edges and give each its own piece of
## the texture: CUSTOM0 = metres from the middle of the side (along its longer
## edge, along the shorter) and half its size; tangent = along the longer edge;
## COLOR = two random numbers of the block, its thickness (m / 2).
func _mark_blocks(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var out := ImporterMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(mi.name))
	var plaster := _plaster(mesh)
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var nv := PackedVector3Array()
		var nn := PackedVector3Array()
		var nt := PackedFloat32Array()
		var nu := PackedVector2Array()
		var nc := PackedColorArray()
		var c0 := PackedFloat32Array()
		var ni := PackedInt32Array()
		var mat := mesh.surface_get_material(s)
		var round_: Array = ROUND.get(mat.resource_name if mat else "", [])
		var crooked: Array = CROOKED.get(mat.resource_name if mat else "", [])
		var t := 0
		while t < idx.size():
			var sides: Array = _sides(v, idx, t)
			var flats: Array[Vector3] = []
			if not sides.is_empty() and not crooked.is_empty():
				flats = _against(v, idx, t, plaster)
				_shift_block(v, idx, t, crooked, flats, rng)
				sides = _sides(v, idx, t)
			var id := Color(rng.randf(), rng.randf(), 1.0)
			if sides.is_empty(): # not a block: one triangle, without edges
				var a := v[idx[t]]
				var n := (v[idx[t + 2]] - a).cross(v[idx[t + 1]] - a).normalized()
				var x := n.cross(Vector3.UP if absf(n.y) < 0.8 else Vector3.RIGHT).normalized()
				var y := n.cross(x)
				for k in 3:
					var p := v[idx[t + k]]
					ni.append(nv.size())
					nv.append(p)
					nn.append(n)
					nt.append_array([x.x, x.y, x.z, 1.0])
					nu.append(uv[idx[t + k]] if not uv.is_empty() else Vector2.ZERO)
					nc.append(Color(0.5, 0.5, 1.0))
					c0.append_array([p.dot(x), p.dot(y), 1000.0, 1000.0])
				t += 3
				continue
			var thin := 100.0
			for side: Array in sides:
				thin = minf(thin, minf(side[3], side[4]))
			id.b = clampf(thin, 0.0, 1.0)
			if not round_.is_empty():
				var steps: int = round_[1]
				if steps < 2 and FINE.any(func(k: String) -> bool: return str(mi.name).begins_with(k)):
					steps = 2
				if _round_block(v, idx, t, sides, round_[0], thin, steps, round_[2], crooked[2] if not crooked.is_empty() else 0.0, flats, id, nv, nn, nt, nu, nc, c0, ni):
					t += 36
					continue
			for f in 6:
				var side: Array = sides[f] # [corner of each of the 6 entries, normal, along, half, half, sign]
				var first := nv.size()
				var place := {}
				for k in 6:
					var i := idx[t + f * 6 + k]
					var at: Vector2 = side[0][k]
					if not place.has(at):
						place[at] = first + place.size()
						nv.append(v[i])
						nn.append(side[1])
						nt.append_array([side[2].x, side[2].y, side[2].z, side[5]])
						nu.append(uv[i] if not uv.is_empty() else Vector2.ZERO)
						nc.append(id)
						c0.append_array([at.x * side[3], at.y * side[4], side[3], side[4]])
					ni.append(place[at])
			t += 36
		var a2 := []
		a2.resize(Mesh.ARRAY_MAX)
		a2[Mesh.ARRAY_VERTEX] = nv
		a2[Mesh.ARRAY_NORMAL] = nn
		a2[Mesh.ARRAY_TANGENT] = nt
		a2[Mesh.ARRAY_TEX_UV] = nu
		a2[Mesh.ARRAY_COLOR] = nc
		a2[Mesh.ARRAY_CUSTOM0] = c0
		a2[Mesh.ARRAY_INDEX] = ni
		out.add_surface(Mesh.PRIMITIVE_TRIANGLES, a2, [], {}, mesh.surface_get_material(s), mesh.surface_get_name(s), CUSTOM_FLAGS)
	if not KEEP.any(func(k: String) -> bool: return str(mi.name).begins_with(k)):
		out.generate_lods(60.0, 25.0, [])
	mi.mesh = out.get_mesh()


## A worn block: every side is drawn as a grid that bends over its rims, half
## way round to the next side. Every point is the nearest one of a smaller
## block, pushed out by the radius, which differs from corner to corner; then
## dents and bulges move it in or out. Both sides of an edge come to the same
## points, as everything depends on the place alone.
func _round_block(v: PackedVector3Array, idx: PackedInt32Array, t: int, sides: Array, radius: float, thin: float,
		steps: int, deep: float, bent: float, flats: Array[Vector3], id: Color,
		nv: PackedVector3Array, nn: PackedVector3Array, nt: PackedFloat32Array, nu: PackedVector2Array, nc: PackedColorArray,
		c0: PackedFloat32Array, ni: PackedInt32Array) -> bool:
	var corners: Array = []
	for f in 6:
		var c := {}
		for k in 6:
			c[sides[f][0][k]] = v[idx[t + f * 6 + k]]
		if c.size() != 4:
			return false
		corners.append(c)
	# How many points lie between the corners, for each of the three directions.
	var axes: Array[Vector3] = [sides[0][2], (sides[0][1] as Vector3).cross(sides[0][2]), sides[0][1]]
	var size := [sides[0][3], sides[0][4], 0.0]
	for side: Array in sides:
		if absf(axes[2].dot(side[2])) > 0.7:
			size[2] = maxf(size[2], side[3])
		elif absf(axes[2].dot((side[1] as Vector3).cross(side[2]))) > 0.7:
			size[2] = maxf(size[2], side[4])
	var between: Array[int] = []
	for k in 3:
		between.append(clampi(int(size[k] * (2.4 if steps > 1 else 1.4)), 0, 4))
	deep = minf(deep, thin * 0.35)
	var off := Vector3(id.r, id.g, id.r + id.g) * 50.0
	for f in 6:
		var side: Array = sides[f]
		var c: Dictionary = corners[f]
		var n: Vector3 = side[1]
		var x: Vector3 = side[2]
		var mid: Vector3 = (c[Vector2(-1, -1)] + c[Vector2(1, -1)] + c[Vector2(-1, 1)] + c[Vector2(1, 1)]) * 0.25
		var y: Vector3 = ((c[Vector2(-1, 1)] - c[Vector2(-1, -1)]) + (c[Vector2(1, 1)] - c[Vector2(1, -1)])).normalized()
		# The corners of the smaller block, and how round each one is.
		var inner := {}
		var out := {}
		var round_ := {}
		for key: Vector2 in c:
			var p: Vector3 = c[key]
			var ex: Vector3 = (p - c[Vector2(-key.x, key.y)]).normalized()
			var ey: Vector3 = (p - c[Vector2(key.x, -key.y)]).normalized()
			var luck := float(absi(hash(Vector3i((p * 100.0).round()))) % 1000) / 1000.0
			var r := minf(radius * (0.6 + 0.8 * luck + (0.9 if luck > 0.85 else 0.0)), thin * 0.6)
			round_[key] = r
			inner[key] = p - (ex + ey + n) * r
			out[key] = [ex, ey]
		var lx := _rows(steps, between[_axis(axes, x)])
		var ly := _rows(steps, between[_axis(axes, y)])
		var first := nv.size()
		for row: Vector2 in ly:
			for col: Vector2 in lx:
				var p := Vector3.ZERO
				var ex := Vector3.ZERO
				var ey := Vector3.ZERO
				var r := 0.0
				for key: Vector2 in c:
					var w := (col.x if key.x > 0.0 else 1.0 - col.x) * (row.x if key.y > 0.0 else 1.0 - row.x)
					if w > 0.0:
						p += inner[key] * w
						r += round_[key] * w
						ex += out[key][0] * w * key.x
						ey += out[key][1] * w * key.y
				var dir := (n + ex * tan(col.y * PI * 0.25) + ey * tan(row.y * PI * 0.25)).normalized()
				p += dir * r
				var h := _dent(p + off)
				# The light has to follow the dents.
				var slope := Vector3(_dent(p + off + Vector3(0.08, 0, 0)) - h, _dent(p + off + Vector3(0, 0.08, 0)) - h,
					_dent(p + off + Vector3(0, 0, 0.08)) - h) * deep / 0.08
				p += _along(dir * h * deep, flats)
				if bent > 0.0: # the whole beam swings a little
					p += _along(Vector3(_dents.get_noise_3dv(p * 35.0 + off), _dents.get_noise_3dv(p * 35.0 - off),
						_dents.get_noise_3dv(p * 35.0 + off * 3.0)) * bent, flats)
				dir = (dir - (slope - dir * slope.dot(dir))).normalized()
				nv.append(p)
				nn.append(dir)
				var along := (x - dir * x.dot(dir)).normalized()
				nt.append_array([along.x, along.y, along.z, side[5]])
				nu.append(Vector2.ZERO)
				nc.append(id)
				c0.append_array([(p - mid).dot(x), (p - mid).dot(y), side[3], side[4]])
		var wide := lx.size()
		var flip := x.cross(y).dot(n) > 0.0 # front faces run clockwise
		for j in ly.size() - 1:
			for i in wide - 1:
				var a := first + j * wide + i
				var quad := [a, a + wide, a + 1, a + 1, a + wide, a + wide + 1] if flip \
					else [a, a + 1, a + wide, a + 1, a + wide + 1, a + wide]
				for k: int in quad:
					ni.append(k)
	return true


## The plastered walls of a house: [box, direction through the wall].
func _plaster(mesh: ArrayMesh) -> Array:
	var out: Array = []
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		if mat == null or mat.resource_name != "putz":
			continue
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, idx.size() - 35, 36):
			var sides := _sides(v, idx, t)
			var best := 0.0
			var through := Vector3.ZERO
			for side: Array in sides: # the largest side looks through the wall
				if side[3] * side[4] > best:
					best = side[3] * side[4]
					through = side[1]
			if best > 0.0:
				out.append([_block_box(v, idx, t), through])
	return out


func _block_box(v: PackedVector3Array, idx: PackedInt32Array, t: int) -> AABB:
	var box := AABB(v[idx[t]], Vector3.ZERO)
	for k in 36:
		box = box.expand(v[idx[t + k]])
	return box


## The directions through the walls this beam sits in: it may not move along
## them, or it would sink into the plaster.
func _against(v: PackedVector3Array, idx: PackedInt32Array, t: int, plaster: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var box := _block_box(v, idx, t).grow(0.12)
	for wall: Array in plaster:
		if box.intersects(wall[0]) and not out.any(func(d: Vector3) -> bool: return absf(d.dot(wall[1])) > 0.7):
			out.append(wall[1])
	return out


func _along(move: Vector3, flats: Array[Vector3]) -> Vector3:
	for d in flats:
		move -= d * move.dot(d)
	return move


## Turns and shifts one block a little about its middle.
func _shift_block(v: PackedVector3Array, idx: PackedInt32Array, t: int, crooked: Array, flats: Array[Vector3],
		rng: RandomNumberGenerator) -> void:
	var own := {}
	var mid := Vector3.ZERO
	for k in 36:
		own[idx[t + k]] = true
		mid += v[idx[t + k]] / 36.0
	var reach := 0.0
	for i: int in own:
		reach = maxf(reach, v[i].distance_to(mid))
	# A long beam's end must not wander off: 9 cm at the most.
	var angle := minf(deg_to_rad(crooked[0]), 0.09 / maxf(reach, 0.01))
	var axis := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
	if flats.size() == 1:
		axis = flats[0]
	elif flats.size() > 1:
		angle = 0.0
	var turn := Basis(axis, rng.randf_range(-angle, angle))
	var by := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * float(crooked[1])
	by = _along(by, flats)
	for i: int in own:
		v[i] = mid + turn * (v[i] - mid) + by


func _axis(axes: Array[Vector3], d: Vector3) -> int:
	var best := 0
	for k in 3:
		if absf(axes[k].dot(d)) > absf(axes[best].dot(d)):
			best = k
	return best


## The points along one direction of a side: [place 0..1 between the corners,
## tilt -1..1 over the rims].
func _rows(steps: int, between: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for k in steps + 1:
		out.append(Vector2(0.0, float(k) / steps - 1.0))
	for k in between:
		out.append(Vector2(float(k + 1) / (between + 1), 0.0))
	for k in steps + 1:
		out.append(Vector2(1.0, float(k) / steps))
	return out


## -1 (a deep dent) .. 0.45 (a bulge)
func _dent(p: Vector3) -> float:
	return clampf(_dents.get_noise_3dv(p * 70.0) * 1.5 - 0.2 + 0.5 * _dents.get_noise_3dv(p * 210.0), -1.0, 0.45)


## The six sides of the block that starts at index t, or nothing if it is none.
func _sides(v: PackedVector3Array, idx: PackedInt32Array, t: int) -> Array:
	if t + 36 > idx.size():
		return []
	var out: Array = []
	var mid := Vector3.ZERO
	for k in 36:
		mid += v[idx[t + k]] / 36.0
	for f in 6:
		var q: Array[Vector3] = []
		for k in 6:
			q.append(v[idx[t + f * 6 + k]])
		# The two triangles share two corners; the others lie across from each other.
		var shared: Array[int] = []
		var lone := -1
		for a in 3:
			var twin := false
			for b in range(3, 6):
				twin = twin or q[a].distance_squared_to(q[b]) < 1e-8
			if twin:
				shared.append(a)
			else:
				lone = a
		if shared.size() != 2 or lone < 0:
			return []
		var p := q[lone]
		var e1 := q[shared[0]] - p
		var e2 := q[shared[1]] - p
		if e1.length() < e2.length():
			var swap := e1
			e1 = e2
			e2 = swap
		var far := p
		for b in range(3, 6):
			if q[b].distance_squared_to(q[shared[0]]) > 1e-8 and q[b].distance_squared_to(q[shared[1]]) > 1e-8:
				far = q[b]
		# Average the opposite edges: the blocks are a little crooked.
		var along := (e1 + (far - p - e2)) * 0.5
		var across := (e2 + (far - p - e1)) * 0.5
		if along.length() < 0.001 or across.length() < 0.001:
			return []
		var n := along.cross(across).normalized()
		if n.dot((p + far) * 0.5 - mid) < 0.0:
			n = -n
		var corner: Array = []
		for k in 6:
			var d := q[k] - (p + far) * 0.5
			corner.append(Vector2(1.0 if d.dot(along) > 0.0 else -1.0, 1.0 if (d - along * d.dot(along) / along.length_squared()).dot(across) > 0.0 else -1.0))
		out.append([corner, n, along.normalized(), along.length() * 0.5, across.length() * 0.5,
			1.0 if n.cross(along).dot(across) > 0.0 else -1.0])
	return out


## The paving and stairs of the city were built of crooked blocks. Here every
## block of the ways is squared off (clean, straight steps) and given a scanned
## stone texture, and whatever beam or block sticks into the middle of a way is
## taken out, from the picture and from the collision.
func _square_and_clear(list: Array) -> void:
	var ways: Array = []
	var walls: Array = []
	for mi: MeshInstance3D in list:
		var n := str(mi.name)
		if mi.mesh == null:
			continue
		if n.begins_with("Wege") or n.begins_with("Stege_Wege"):
			ways.append(mi)
		elif n.begins_with("Stege_Mauern"):
			walls.append(mi)
	if ways.is_empty():
		return
	# Where one walks: the tops of the paving, on a half-metre grid.
	var floor_ := {} # Vector2i -> Array of heights
	for mi: MeshInstance3D in ways:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat == null or mat.resource_name != "pflaster":
				continue
			var arr: Array = (mi.mesh as ArrayMesh).surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var a := v[idx[t]]
				var b := v[idx[t + 1]]
				var c := v[idx[t + 2]]
				var normal := (c - a).cross(b - a)
				if normal.normalized().y < 0.85:
					continue
				for u in 5:
					for w in 5 - u:
						var p := a + (b - a) * (u / 4.0) + (c - a) * (w / 4.0)
						var key := Vector2i(floori(p.x * 2.0), floori(p.z * 2.0))
						if not floor_.has(key):
							floor_[key] = []
						floor_[key].append(p.y)
	var removed := 0
	for mi: MeshInstance3D in ways + walls:
		removed += _rework(mi, floor_, ways.has(mi))
	print("[chunk_import] ways squared, %d blocks taken out of the way" % removed)


## Is there paving at about this height on this cell?
func _paved(floor_: Dictionary, key: Vector2i, y: float) -> bool:
	for h: float in floor_.get(key, []):
		if absf(h - y) < 0.45:
			return true
	return false


## Does the box stand or hang in the walking space in the middle of a way?
func _in_the_way(box: AABB, floor_: Dictionary) -> bool:
	if maxf(box.size.x, maxf(box.size.y, box.size.z)) > 5.0:
		return false
	var found := 0
	for ix in range(floori(box.position.x * 2.0), floori(box.end.x * 2.0) + 1):
		for iz in range(floori(box.position.z * 2.0), floori(box.end.z * 2.0) + 1):
			var key := Vector2i(ix, iz)
			for y: float in floor_.get(key, []):
				if box.end.y < y + 0.45 or box.position.y > y + 1.7:
					continue
				# Paved a step further on every side: not the rim of the way.
				if _paved(floor_, key + Vector2i(2, 0), y) and _paved(floor_, key - Vector2i(2, 0), y) \
						and _paved(floor_, key + Vector2i(0, 2), y) and _paved(floor_, key - Vector2i(0, 2), y):
					found += 1
					break
	return found >= 2


func _rework(mi: MeshInstance3D, floor_: Dictionary, is_way: bool) -> int:
	var mesh := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var gone: Array[AABB] = []
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var kept := 0
		var square := is_way and mat != null and mat.resource_name == "pflaster"
		# The blocks follow each other in the list, 12 triangles each.
		for first in range(0, idx.size() - 35, 36):
			var box := AABB(v[idx[first]], Vector3.ZERO)
			for i in range(first, first + 36):
				box = box.expand(v[idx[i]])
			var top_of_way := is_way and mat != null and mat.resource_name == "pflaster"
			if not top_of_way and _in_the_way(box, floor_):
				gone.append(box.grow(0.02))
				continue
			kept += 1
			if square:
				_add_square(st, v, idx, first)
			else:
				for i in range(first, first + 36):
					var k := idx[i]
					for a: int in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TANGENT]:
						if arr[a] == null:
							continue
						if a == Mesh.ARRAY_NORMAL:
							st.set_normal(arr[a][k])
						elif a == Mesh.ARRAY_TEX_UV:
							st.set_uv(arr[a][k])
						else:
							st.set_tangent(Plane(arr[a][k * 4], arr[a][k * 4 + 1], arr[a][k * 4 + 2], arr[a][k * 4 + 3]))
					st.add_vertex(v[k])
		if kept == 0:
			continue
		st.index()
		if square:
			st.generate_tangents()
		out = st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, mat)
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out
	if not gone.is_empty():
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
			shape.set_faces(left)
	return gone.size()


## A crooked block as a straight one: its three main directions from its faces,
## its size from the corners, flat sides and sharp edges.
func _add_square(st: SurfaceTool, v: PackedVector3Array, idx: PackedInt32Array, first: int) -> void:
	var axes: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var guess: Array[Vector3] = []
	var mid := Vector3.ZERO
	for i in range(first, first + 36):
		mid += v[idx[i]] / 36.0
	for t in range(first, first + 36, 6): # one face: two triangles
		var n := Vector3.ZERO
		for k in [0, 3]:
			var a := v[idx[t + k]]
			n += (v[idx[t + k + 2]] - a).cross(v[idx[t + k + 1]] - a).normalized()
		n = n.normalized()
		var found := false
		for j in guess.size():
			if absf(guess[j].dot(n)) > 0.7:
				axes[j] += n * signf(guess[j].dot(n))
				found = true
		if not found and guess.size() < 3:
			axes[guess.size()] = n
			guess.append(n)
	if guess.size() < 3:
		return
	# Square them: keep the one closest to upright, straighten the others to it.
	var up := 0
	for j in 3:
		if absf(axes[j].normalized().y) > absf(axes[up].normalized().y):
			up = j
	var y := axes[up].normalized() * signf(axes[up].y if axes[up].y != 0.0 else 1.0)
	var x := axes[(up + 1) % 3].normalized()
	x = (x - y * x.dot(y)).normalized()
	var z := x.cross(y)
	var lo := Vector3.ONE * 1e9
	var hi := -lo
	for i in range(first, first + 36):
		var d := v[idx[i]] - mid
		var q := Vector3(d.dot(x), d.dot(y), d.dot(z))
		lo = lo.min(q)
		hi = hi.max(q)
	# The jitter pulls the corners out: take a little off, keep the top level.
	lo += Vector3(0.03, 0.0, 0.03)
	hi -= Vector3(0.03, 0.02, 0.03)
	var c: Array[Vector3] = []
	for i in 8:
		c.append(mid + x * (hi.x if i & 1 else lo.x) + y * (hi.y if i & 2 else lo.y) + z * (hi.z if i & 4 else lo.z))
	for f: Array in [[2, 3, 6, 7, y], [0, 4, 1, 5, -y], [1, 5, 3, 7, x], [0, 2, 4, 6, -x], [4, 6, 5, 7, z], [0, 1, 2, 3, -z]]:
		var n: Vector3 = f[4]
		var q: Array = [c[f[0]], c[f[1]], c[f[2]], c[f[3]]]
		for tri: Array in [[0, 1, 2], [2, 1, 3]]:
			var order: Array = tri
			if (q[tri[2]] - q[tri[0]]).cross(q[tri[1]] - q[tri[0]]).dot(n) < 0.0:
				order = [tri[0], tri[2], tri[1]]
			for k: int in order:
				var p: Vector3 = q[k]
				st.set_normal(n)
				st.set_uv(Vector2(p.dot(x), p.dot(z)) / 3.0 if absf(n.y) > 0.5 else Vector2(p.dot(x) + p.dot(z), p.y) / 3.0)
				st.add_vertex(p)


## Every square of a leaf material (two triangles, four corners) is rebuilt as a
## bigger card with a leaf picture on it, turned a little differently each.
func _leafify(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var has := false
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		has = has or (m != null and LEAVES.has(m.resource_name))
	if not has:
		return
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		if mat != null and LEAVES.has(mat.resource_name):
			var kind: Array = LEAVES[mat.resource_name]
			var pic: String = kind[0]
			# The bushes and small trees get broad leaves, what hangs and climbs ivy.
			if mat.resource_name == "Laub" and str(mi.name).begins_with("Pflanzen"):
				pic = "leaf_broad"
			arr = _cards(arr, kind[1])
			mat = _leaf_material(pic)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mat)
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out


func _leaf_material(pic: String) -> ShaderMaterial:
	if not _leaf_mats.has(pic):
		var m := ShaderMaterial.new()
		m.resource_name = "Blattbild"
		m.shader = load("res://worlds/monster/plants/leaf.gdshader")
		m.set_shader_parameter("leaf", load("res://worlds/monster/plants/%s.png" % pic))
		_leaf_mats[pic] = m
	return _leaf_mats[pic]


func _cards(arr: Array, scale: float) -> Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var col: Variant = arr[Mesh.ARRAY_COLOR]
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nc := PackedColorArray()
	var nu := PackedVector2Array()
	var ni := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var t := 0
	while t < idx.size():
		var tone: Color = col[idx[t]] if col != null else Color(0.1, 0.18, 0.05)
		var unique := {}
		if t + 6 <= idx.size():
			for k in 6:
				unique[idx[t + k]] = true
		var normal := (v[idx[t + 2]] - v[idx[t]]).cross(v[idx[t + 1]] - v[idx[t]]).normalized()
		var first := nv.size()
		if unique.size() == 4:
			var mid := Vector3.ZERO
			var half := 0.0
			for i: int in unique:
				mid += v[i] * 0.25
			for i: int in unique:
				half = maxf(half, v[i].distance_to(mid))
			half *= scale * 0.71
			var x := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			x = x.rotated(normal, rng.randf() * TAU)
			var y := normal.cross(x)
			# Cupped a little, so it does not vanish when seen edge on.
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				var lift := normal * half * 0.22 * (c.x * c.y)
				nv.append(mid + (x * c.x + y * c.y) * half + lift)
				nn.append(normal)
				nc.append(tone)
				nu.append(c * 0.5 + Vector2(0.5, 0.5))
			for k: int in [0, 1, 2, 2, 1, 3]:
				ni.append(first + k)
			t += 6
		else:
			for k in 3:
				nv.append(v[idx[t + k]])
				nn.append(normal)
				nc.append(tone)
				nu.append(Vector2(-1.0, -1.0))
				ni.append(first + k)
			t += 3
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_COLOR] = nc
	out[Mesh.ARRAY_TEX_UV] = nu
	out[Mesh.ARRAY_INDEX] = ni
	return out


func _chunk(mi: MeshInstance3D, scene: Node) -> void:
	var name_ := str(mi.name)
	if mi.mesh == null or KEEP.any(func(k: String) -> bool: return name_.begins_with(k)):
		return
	var far := 0.0
	for k: String in DRESSING:
		if name_.begins_with(k):
			far = DRESSING[k]
	var box := mi.mesh.get_aabb()
	if maxf(box.size.x, box.size.z) < MIN_SIZE:
		if far > 0.0:
			_range(mi, far)
		return
	var mesh := mi.mesh as ArrayMesh
	var cells := {} # Vector2i -> ImporterMesh
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var tris := {} # Vector2i -> indices of this block
		for t in range(0, idx.size(), 3):
			var c := (v[idx[t]] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0
			var key := Vector2i(floori(c.x / CELL), floori(c.z / CELL))
			if not tris.has(key):
				tris[key] = PackedInt32Array()
			tris[key].append(t)
		var remap := PackedInt32Array()
		remap.resize(v.size())
		for key: Vector2i in tris:
			remap.fill(-1)
			var used := PackedInt32Array()
			var out := PackedInt32Array()
			for t: int in tris[key]:
				for e in 3:
					var i := idx[t + e]
					if remap[i] < 0:
						remap[i] = used.size()
						used.append(i)
					out.append(remap[i])
			var part := []
			part.resize(Mesh.ARRAY_MAX)
			part[Mesh.ARRAY_INDEX] = out
			part[Mesh.ARRAY_VERTEX] = _pick(v, used)
			for a: int in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR]:
				if arr[a] != null:
					part[a] = _pick(arr[a], used)
			if arr[Mesh.ARRAY_TANGENT] != null:
				var from: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
				var tan := PackedFloat32Array()
				tan.resize(used.size() * 4)
				for n in used.size():
					for k in 4:
						tan[n * 4 + k] = from[used[n] * 4 + k]
				part[Mesh.ARRAY_TANGENT] = tan
			var flags := 0
			if arr[Mesh.ARRAY_CUSTOM0] != null:
				var from0: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0]
				var c0 := PackedFloat32Array()
				for n in used:
					c0.append_array(from0.slice(n * 4, n * 4 + 4))
				part[Mesh.ARRAY_CUSTOM0] = c0
				flags = CUSTOM_FLAGS
			if not cells.has(key):
				cells[key] = ImporterMesh.new()
			(cells[key] as ImporterMesh).add_surface(Mesh.PRIMITIVE_TRIANGLES, part, [], {},
				mesh.surface_get_material(s), mesh.surface_get_name(s), flags)
	for key: Vector2i in cells:
		var im: ImporterMesh = cells[key]
		im.generate_lods(60.0, 25.0, [])
		var child := MeshInstance3D.new()
		child.name = "%s_%d_%d" % [name_, key.x, key.y]
		child.mesh = im.get_mesh()
		child.cast_shadow = mi.cast_shadow
		if far > 0.0:
			_range(child, far)
		mi.add_child(child)
		child.owner = scene
	mi.mesh = null


func _pick(from: Variant, used: PackedInt32Array) -> Variant:
	var out: Variant = from.duplicate()
	out.resize(used.size())
	for n in used.size():
		out[n] = from[used[n]]
	return out


func _range(mi: MeshInstance3D, far: float) -> void:
	mi.visibility_range_end = far
	mi.visibility_range_end_margin = 12.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
