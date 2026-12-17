@tool
extends EditorScenePostImport
## Runs when the creature's models are imported: cuts the huge meshes into
## blocks of CELL metres, each with its own levels of detail. So what is near is
## drawn finely and what is far (or behind you) coarsely or not at all. The
## result lives in .godot/ only; the .glb files stay as they are.

const BIG_LEAF := 0.42 ## half the width of the biggest leaf (m)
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

## Little bridges from the landings of the great stairs over the blood channel to
## the ring of houses: [on the landing (x, z), at the houses (x, z), level of the
## ground, metres along it to the channel's outer wall, to its inner wall, a side
## channel that ended on the landing goes].
const BRIDGES := [
	[Vector2(-42.4, -12.6), Vector2(-43.6, -17.1), 12.0, 2.3, 3.9, true],
	[Vector2(-23.6, -11.7), Vector2(-22.7, -15.5), 32.0, 1.2, 2.9, false],
	[Vector2(-45.7, -19.4), Vector2(-46.9, -23.3), 32.0, 0.95, 2.8, false],
	[Vector2(-3.1, -8.3), Vector2(-0.2, -11.5), 32.0, 1.4, 3.4, false],
	[Vector2(-68.0, -107.3), Vector2(-66.8, -102.5), 12.0, 2.3, 4.0, true],
	[Vector2(-38.2, -111.1), Vector2(-38.0, -107.0), 12.0, 1.1, 2.7, false],
	[Vector2(-3.6, -107.9), Vector2(-4.2, -103.4), 32.0, 1.3, 2.85, false],
	[Vector2(-68.8, -102.3), Vector2(-68.0, -99.3), 32.0, 1.2, 2.6, false],
	[Vector2(38.6, -91.2), Vector2(36.5, -87.6), 32.0, 1.2, 3.0, false],
]
const BRIDGE_HALF := 1.05 ## half its width

const HandRig := preload("res://worlds/monster/hand/hand_rig.gd")
const Hollows := preload("res://worlds/monster/caves/hollows.gd")
const Wound := preload("res://worlds/monster/wound/wound.gd")
const BridgeEnds := preload("res://worlds/monster/bridge_ends.gd")

const CUSTOM_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

var _leaf_mats := {}
var _loose := {} ## half-metre cell -> [[middle, how far it falls]]
var _dents := FastNoiseLite.new()


func _post_import(scene: Node) -> Object:
	_leaf_mats.clear()
	var list := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		list.append(scene)
	_square_and_clear(list)
	if scene.name == "koerper" or scene.name == "arm":
		for mi: MeshInstance3D in list:
			_hollow_out(mi)
			if scene.name == "koerper":
				_little_finger(mi, scene)
				_hand_out(mi, scene)
	if scene.name == "schuppen_moos" or scene.name == "bewuchs":
		var bare := Wound.Bare.new()
		for mi: MeshInstance3D in list:
			_strip_wound(mi, bare)
	for mi: MeshInstance3D in list:
		if str(mi.name).begins_with("Adern_Mauern"):
			_veins(mi)
		if str(mi.name).begins_with("Deko_Moosblatt"):
			_little_finger(mi, scene)
		_leafify(mi)
		if scene.name == "stadt":
			if mi.mesh != null and (str(mi.name).begins_with("Schutt") or str(mi.name).begins_with("Kleinzeug")):
				_settle(mi)
			if str(mi.name).begins_with("Haus_") or str(mi.name).begins_with("Steghaus_"):
				preload("res://worlds/monster/houses/refit.gd").new().rework(mi)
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
	if str(mi.name).begins_with("Haus") or str(mi.name).begins_with("Steghaus"):
		_clay(mesh, out)
	if not KEEP.any(func(k: String) -> bool: return str(mi.name).begins_with(k)):
		out.generate_lods(60.0, 25.0, [])
	mi.mesh = out.get_mesh()


## The stones of the houses do not touch: fill the joints with clay, badly done.
## Between every two neighbours lies a lump from the middle of one stone to the
## middle of the other, a hand's breadth behind their faces, uneven and crumbling.
func _clay(mesh: ArrayMesh, out: ImporterMesh) -> void:
	var stones: Array = [] # [middle, outline, bottom, top, two level directions, half sizes along them]
	var grid := {}
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		if mat == null or not mat.resource_name.begins_with("stein"):
			continue
		var arr := mesh.surface_get_arrays(s)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for first in range(0, idx.size() - 35, 36):
			var pts := _corners(arr[Mesh.ARRAY_VERTEX], idx, first)
			if pts.size() != 8:
				continue
			var box := AABB(pts[0], Vector3.ZERO)
			for p in pts:
				box = box.expand(p)
			if box.size.y > 1.3 or box.size.y < 0.25 or maxf(box.size.x, box.size.z) > 2.6:
				continue
			var o := _outline(pts)
			var a := Vector2.ZERO # along the longest edge
			for i in o.size():
				var e := o[(i + 1) % o.size()] - o[i]
				if e.length() > a.length():
					a = e
			a = a.normalized()
			var mid := Vector2(box.get_center().x, box.get_center().z)
			var n := stones.size()
			stones.append([box.get_center(), o, box.position.y, box.end.y, a, a.orthogonal(), _half(o, mid, a), _half(o, mid, a.orthogonal())])
			var key := Vector3i((box.get_center() / 1.5).floor())
			if not grid.has(key):
				grid[key] = []
			grid[key].append(n)
	if stones.is_empty():
		return
	var to := [PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(), PackedInt32Array()]
	var above: Array = []
	var runs: Array = [] # how much the wall runs along each of a stone's two directions
	runs.resize(stones.size())
	runs.fill(Vector2.ZERO)
	for i in stones.size():
		var a: Array = stones[i]
		var at: Vector3 = a[0]
		var k := Vector3i((at / 1.5).floor())
		for dx in [-2, -1, 0, 1, 2]:
			for dy in [-1, 0, 1]:
				for dz in [-2, -1, 0, 1, 2]:
					for j: int in grid.get(k + Vector3i(dx, dy, dz), []):
						if i == j:
							continue
						var b: Array = stones[j]
						var d := Vector2(b[0].x - at.x, b[0].z - at.z)
						if absf(b[0].y - at.y) < 0.28 and d.length() > 0.3:
							if i > j:
								continue
							var along := d.normalized()
							var gap := d.length() - _half(a[1], Vector2(at.x, at.z), along) - _half(b[1], Vector2(b[0].x, b[0].z), along)
							if gap > 0.5:
								continue
							for e: Array in [[i, a], [j, b]]:
								runs[e[0]] += Vector2(absf(along.dot(e[1][4])), absf(along.dot(e[1][5])))
							var half := minf(minf(a[6], a[7]), minf(b[6], b[7])) - 0.1
							var w := along.orthogonal() * half
							var p0 := Vector2(at.x, at.z)
							var p1 := Vector2(b[0].x, b[0].z)
							_lump(to, [p0 + w, p1 + w, p1 - w, p0 - w], minf(a[2], b[2]) - 0.14, maxf(a[3], b[3]) + 0.14, true)
						elif b[2] > a[3] - 0.2 and b[2] < a[3] + 0.65 and d.length() < 1.8:
							above.append([i, j])
	for pair: Array in above:
		var a: Array = stones[pair[0]]
		var b: Array = stones[pair[1]]
		var parts := Geometry2D.intersect_polygons(a[1], b[1])
		if parts.is_empty() or _area(parts[0]) < 0.06:
			continue
		var run: Vector2 = runs[pair[0]] + Vector2(0.01, 0.0)
		var lo := Vector2(1e9, 1e9)
		var hi := -lo
		for p: Vector2 in parts[0]:
			var q := Vector2(p.dot(a[4]), p.dot(a[5]))
			lo = lo.min(q)
			hi = hi.max(q)
		# Back behind the faces, but on along the wall.
		var by := Vector2(-0.08, 0.1) if run.x > run.y else Vector2(0.1, -0.08)
		lo += by
		hi -= by
		if hi.x - lo.x < 0.1 or hi.y - lo.y < 0.1:
			continue
		var c: Array = []
		for q: Vector2 in [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]:
			c.append((a[4] as Vector2) * q.x + (a[5] as Vector2) * q.y)
		_lump(to, c, a[3] - 0.2, maxf(b[2], a[3]) + 0.2, false)
	if (to[3] as PackedInt32Array).is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = to[0]
	arr[Mesh.ARRAY_NORMAL] = to[1]
	var n: int = (to[0] as PackedVector3Array).size()
	var nt := PackedFloat32Array()
	var nc := PackedColorArray()
	nc.resize(n)
	nc.fill(Color(0.5, 0.4, 1.0))
	var nu := PackedVector2Array()
	nu.resize(n)
	var flat: PackedFloat32Array = to[2] # per point: direction of the face (x, z)
	for i in n:
		nt.append_array([flat[i * 4], flat[i * 4 + 1], flat[i * 4 + 2], flat[i * 4 + 3]])
	var c0 := PackedFloat32Array()
	for i in n: # no edges: one mass, the texture runs on through all of it
		var p: Vector3 = to[0][i]
		var x := Vector3(nt[i * 4], nt[i * 4 + 1], nt[i * 4 + 2])
		var level := absf((to[1][i] as Vector3).y) > 0.75
		c0.append_array([p.dot(x), p.z if level else p.y, 1000.0, 1000.0])
	arr[Mesh.ARRAY_TANGENT] = nt
	arr[Mesh.ARRAY_TEX_UV] = nu
	arr[Mesh.ARRAY_COLOR] = nc
	arr[Mesh.ARRAY_CUSTOM0] = c0
	arr[Mesh.ARRAY_INDEX] = to[3]
	var mat := StandardMaterial3D.new()
	mat.resource_name = "lehm"
	out.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mat, "lehm", CUSTOM_FLAGS)


## How far an outline reaches from mid in the direction d.
func _half(o: PackedVector2Array, mid: Vector2, d: Vector2) -> float:
	var far := 0.0
	for p in o:
		far = maxf(far, (p - mid).dot(d))
	return far


## A lump of clay over four corners (x, z), its sides uneven. open: its ends lie
## inside the stones and are left out, its top and bottom may show.
func _lump(to: Array, c: Array, low: float, high: float, open: bool) -> void:
	var mid := (c[0] + c[1] + c[2] + c[3]) * 0.25 as Vector2
	for i in 4:
		if open and i % 2 == 1:
			continue
		var a: Vector2 = c[i]
		var b: Vector2 = c[(i + 1) % 4]
		_clay_face(to, Vector3(a.x, low, a.y), Vector3(b.x, low, b.y), Vector3(a.x, high, a.y), Vector3((a + b).x * 0.5 - mid.x, 0.0, (a + b).y * 0.5 - mid.y), not open)
	if open:
		for y: float in [low, high]:
			_clay_face(to, Vector3(c[0].x, y, c[0].y), Vector3(c[1].x, y, c[1].y), Vector3(c[3].x, y, c[3].y), Vector3(0.0, y - (low + high) * 0.5, 0.0), false)


func _clay_face(to: Array, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, round_u: bool) -> void:
	var u := b - a
	var v := c - a
	var n := u.cross(v).normalized()
	if n.dot(outward) < 0.0:
		n = -n
	# One direction for the texture on all faces that look the same way.
	var x := Vector3.UP.cross(n).normalized() if absf(n.y) < 0.7 else Vector3.RIGHT
	var nx := clampi(int(ceil(u.length() / 0.42)), 2, 5)
	var ny := clampi(int(ceil(v.length() / 0.42)), 2, 4)
	var first: int = (to[0] as PackedVector3Array).size()
	for j in ny + 1:
		for i in nx + 1:
			var p := a + u * (float(i) / nx) + v * (float(j) / ny)
			var h := _crumb(p)
			var slope := Vector3(_crumb(p + Vector3(0.07, 0, 0)) - h, _crumb(p + Vector3(0, 0.07, 0)) - h, _crumb(p + Vector3(0, 0, 0.07)) - h) / 0.07
			# Where two faces meet, the rim is worn off; both bring it to the same place.
			var dir := n
			if round_u and (i == 0 or i == nx):
				dir = (n + u.normalized() * (1.0 if i > 0 else -1.0)).normalized()
			elif not round_u and (j == 0 or j == ny):
				dir = (n + v.normalized() * (1.0 if j > 0 else -1.0)).normalized()
			to[0].append(p + dir * (h if dir == n else h - 0.06))
			to[1].append((dir - (slope - dir * slope.dot(dir))).normalized())
			to[2].append_array([x.x, x.y, x.z, 1.0])
	var flip := u.cross(v).dot(n) > 0.0 # front faces run clockwise
	for j in ny:
		for i in nx:
			var q := first + j * (nx + 1) + i
			var w := nx + 1
			to[3].append_array([q, q + w, q + 1, q + 1, q + w, q + w + 1] if flip else [q, q + 1, q + w, q + 1, q + w + 1, q + w])


## The clay stands out here, has crumbled away there (m).
func _crumb(p: Vector3) -> float:
	return clampf(_dents.get_noise_3dv(p * 45.0) * 0.16 + _dents.get_noise_3dv(p * 160.0) * 0.09, -0.13, 0.1)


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
	# Six faces in a row may also belong to two neighbours (after a landing that
	# was cut into odd shapes): in a block every face has one across from it.
	for side: Array in out:
		if not out.any(func(other: Array) -> bool: return (side[1] as Vector3).dot(other[1]) < -0.6):
			return []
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
		elif n.begins_with("Stege_Mauern") or n.begins_with("Stege_Kanaele"):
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
	var steps := _steps(ways)
	var beds := _beds(walls)
	var removed := 0
	for mi: MeshInstance3D in ways + walls:
		removed += _rework(mi, floor_, ways.has(mi), steps, beds)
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


## The corners of the block that starts at `first`, each once.
func _corners(v: PackedVector3Array, idx: PackedInt32Array, first: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in range(first, first + 36):
		var p := v[idx[i]]
		var known := false
		for q in out:
			known = known or q.distance_squared_to(p) < 1e-6
		if not known:
			out.append(p)
	return out


func _outline(pts: PackedVector3Array) -> PackedVector2Array:
	var flat := PackedVector2Array()
	for p in pts:
		flat.append(Vector2(p.x, p.z))
	flat = Geometry2D.convex_hull(flat)
	flat.remove_at(flat.size() - 1)
	return flat


## The beds of the channels by square metre: [end, end (x, z), height].
func _beds(walls: Array) -> Dictionary:
	var out := {}
	for mi: MeshInstance3D in walls:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat == null or mat.resource_name != "rinne":
				continue
			var arr: Array = mi.mesh.surface_get_arrays(s)
			for first in range(0, (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() - 35, 36):
				var pts := _corners(arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_INDEX], first)
				var o := _outline(pts)
				if o.size() != 4:
					continue
				var top := -1e9
				for p in pts:
					top = maxf(top, p.y)
				# Across it is about 1.24 m wide.
				var k := 0 if absf(o[0].distance_to(o[1]) - 1.24) < absf(o[1].distance_to(o[2]) - 1.24) else 1
				var a := (o[k] + o[k + 1]) * 0.5
				var b := (o[(k + 2) % 4] + o[(k + 3) % 4]) * 0.5
				for i in 5:
					var key := Vector2i(a.lerp(b, i / 4.0).floor())
					if not out.has(key):
						out[key] = []
					if not (out[key] as Array).has([a, b, top]):
						out[key].append([a, b, top])
	return out


## Does this side stone of a channel lie across the blood of another one?
func _dams(pts: PackedVector3Array, beds: Dictionary) -> bool:
	var o := _outline(pts)
	if o.size() < 4:
		return false
	var y := pts[0].y
	for p in pts:
		y = minf(y, p.y)
	var k := 0 if o[0].distance_to(o[1]) < o[1].distance_to(o[2]) else 1
	var a := (o[k] + o[k + 1]) * 0.5
	var b := (o[(k + 2) % 4] + o[(k + 3) % 4]) * 0.5
	for i in 7:
		var p := a.lerp(b, i / 6.0)
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				for bed: Array in beds.get(Vector2i(p.floor()) + Vector2i(dx, dz), []):
					if y > bed[2] - 0.6 and y < bed[2] + 0.7 and Geometry2D.get_closest_point_to_segment(p, bed[0], bed[1]).distance_to(p) < 0.4:
						return true
	return false


## All the paving that is no landing: [outline, top].
func _steps(ways: Array) -> Array:
	var out: Array = []
	for mi: MeshInstance3D in ways:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat == null or mat.resource_name != "pflaster" or not str(mi.name).begins_with("Stege_Wege"):
				continue
			var arr: Array = mi.mesh.surface_get_arrays(s)
			for first in range(0, (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() - 35, 36):
				var pts := _corners(arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_INDEX], first)
				var box := AABB(pts[0], Vector3.ZERO)
				for p in pts:
					box = box.expand(p)
				if maxf(box.size.x, box.size.z) < 5.0:
					out.append([_outline(pts), box.end.y, box.get_center()])
	return out


## The great landings lay over the last steps of the stairs that lead up to
## them: cut them back to the edge of the top step. Gives the pieces that stay
## (outlines), or nothing if no stair runs under this block.
func _cut_landing(pts: PackedVector3Array, top: float, steps: Array) -> Array:
	var slab := _outline(pts)
	var under: Array = []
	var last: Array = []
	for st: Array in steps:
		var covered := 0.0
		for part: PackedVector2Array in Geometry2D.intersect_polygons(slab, st[0]):
			covered += _area(part)
		if covered < 0.3:
			continue
		if absf(st[1] - top) < 0.2:
			last.append(st)
		elif st[1] < top - 0.3 and st[1] > top - 2.6:
			under.append(st)
	if under.is_empty():
		return []
	under.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var high: Array = under[-1]
	# The way the stair climbs: across its steps, upward.
	var up := Vector2.ZERO
	var longest := 0.0
	for i in 4:
		var e: Vector2 = high[0][(i + 1) % high[0].size()] - high[0][i]
		if e.length() > longest:
			longest = e.length()
			up = e.orthogonal().normalized()
	var mid := Vector2(high[2].x, high[2].z)
	for st: Array in under + last:
		var d := Vector2(st[2].x, st[2].z) - mid
		if absf(st[1] - high[1]) > 0.3 and d.length() < 4.0 and d.dot(up) * (st[1] - high[1]) < 0.0:
			up = -up
			break
	var side := up.orthogonal()
	var front := -1e9
	var lo := 1e9
	var hi := -1e9
	for st: Array in under:
		for p: Vector2 in st[0]:
			front = maxf(front, (p - mid).dot(up))
			lo = minf(lo, (p - mid).dot(side))
			hi = maxf(hi, (p - mid).dot(side))
	front -= 0.62 # the next step lies that far over this one
	lo -= 0.12
	hi += 0.12
	var far := 40.0
	var out: Array = []
	for rect: Array in [[front, far, -far, far], [-far, front, hi, far], [-far, front, -far, lo]]:
		var cut := PackedVector2Array([mid + up * rect[0] + side * rect[2], mid + up * rect[1] + side * rect[2],
			mid + up * rect[1] + side * rect[3], mid + up * rect[0] + side * rect[3]])
		for part: PackedVector2Array in Geometry2D.intersect_polygons(slab, cut):
			if _area(part) > 0.5:
				out.append(part)
	return out


func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return absf(a) * 0.5


## An outline as a solid slab: triangles, each corner in clockwise order.
func _solid(poly: PackedVector2Array, low: float, high: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := poly.size()
	var centre := Vector3.ZERO
	for p in poly:
		centre += Vector3(p.x, (low + high) * 0.5, p.y) / n
	var quads: Array = []
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		quads.append([Vector3(a.x, low, a.y), Vector3(b.x, low, b.y), Vector3(b.x, high, b.y), Vector3(a.x, high, a.y)])
	for y: float in [high, low]:
		var face: Array = []
		for p in poly:
			face.append(Vector3(p.x, y, p.y))
		quads.append(face)
	for f: Array in quads:
		for k in range(1, f.size() - 1):
			var a: Vector3 = f[0]
			var b: Vector3 = f[k]
			var c: Vector3 = f[k + 1]
			var out_ := (a + b + c) / 3.0 - centre
			if (c - a).cross(b - a).dot(out_) < 0.0:
				out.append_array([a, c, b])
			else:
				out.append_array([a, b, c])
	return out


func _add_solid(st: SurfaceTool, tris: PackedVector3Array) -> void:
	for t in range(0, tris.size(), 3):
		var n := (tris[t + 2] - tris[t]).cross(tris[t + 1] - tris[t]).normalized()
		for k in 3:
			var p := tris[t + k]
			st.set_normal(n)
			st.set_uv(Vector2(p.x, p.z) / 3.0 if absf(n.y) > 0.5 else Vector2(p.x + p.z, p.y) / 3.0)
			st.add_vertex(p)


## The stones of all the bridges: [triangles].
func _bridges() -> Array:
	var out: Array = []
	for b: Array in BRIDGES:
		var a: Vector2 = b[0]
		var d: Vector2 = ((b[1] as Vector2) - a).normalized()
		var side := d.orthogonal()
		var y: float = b[2]
		var block := func(s0: float, s1: float, w0: float, w1: float, low: float, high: float) -> void:
			out.append(_solid(PackedVector2Array([a + d * s0 + side * w0, a + d * s1 + side * w0, a + d * s1 + side * w1, a + d * s0 + side * w1]), low, high))
		var s0: float = b[3] - 0.3
		var s1: float = b[4] + 0.3
		var w := BRIDGE_HALF
		for k in 3: # three long slabs side by side
			var l := -w + k * w * 2.0 / 3.0
			block.call(s0 - 0.04 * (k % 2), s1 + 0.05 * (k % 2), l + 0.01, l + w * 2.0 / 3.0 - 0.01, y + 0.58, y + 0.88 + 0.015 * k)
		block.call(s0 - 0.5, s0 + 0.12, -w - 0.06, w + 0.04, y - 0.12, y + 0.45) # a step up
		block.call(s1 - 0.12, s1 + 0.5, -w - 0.03, w + 0.07, y - 0.05, y + 0.54) # and down
		block.call(b[3] - 0.17, b[3] + 0.17, -w - 0.2, w + 0.2, y - 0.1, y + 0.62) # the channel's wall under it
	for b: Array in BridgeEnds.STONES:
		out.append(_solid(PackedVector2Array(b[0]), b[1], b[2]))
	return out


## The wood of a bridge whose end is taken back (bridge_ends.gd): 0 = as it was,
## 1 = made shorter (in v), -1 = gone.
func _shorten(v: PackedVector3Array, idx: PackedInt32Array, first: int, box: AABB) -> int:
	var c := box.get_center()
	var changed := 0
	for b: Array in BridgeEnds.CUTS:
		var a: Vector2 = b[0]
		var d: Vector2 = b[1]
		if absf(c.y - b[2] - 0.6) > 1.6:
			continue
		var side := Vector2(-d.y, d.x)
		var mid := (Vector2(c.x, c.z) - a).dot(side)
		if absf(mid) > 2.4:
			continue
		var far: float = b[3]
		if box.end.y > b[2] + 0.3: # railing and posts
			far = b[5] if mid > 0.0 else b[4]
		var low := 1e9
		var high := -1e9
		for i in range(first, first + 36):
			var s := (Vector2(v[idx[i]].x, v[idx[i]].z) - a).dot(d)
			low = minf(low, s)
			high = maxf(high, s)
		if far <= 0.0 or low >= far or high < -3.0:
			continue
		if high - low < 5.0:
			if (low + high) * 0.5 < far:
				return -1
			continue
		var done := {}
		for i in range(first, first + 36):
			var k := idx[i]
			if done.has(k):
				continue
			done[k] = true
			var s := (Vector2(v[k].x, v[k].z) - a).dot(d)
			if s < far:
				v[k] += Vector3(d.x, 0.0, d.y) * (far - s)
		changed = 1 # its other end may have to go too
	return changed


## The veins on the walls, smooth and lying on them: veins.bin holds lines of
## [x, y, z, radius, wall's normal], each behind [points, own number, 1 = a thin
## branch, 0...]; measured in the running world from the model's crooked ones.
func _veins(mi: MeshInstance3D) -> void:
	var d := FileAccess.get_file_as_bytes("res://worlds/monster/veins/veins.bin").to_float32_array()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var tan := PackedFloat32Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var i := 0
	while i < d.size():
		var count := int(d[i])
		var one := d[i + 1]
		var sides := 5 if d[i + 2] > 0.5 else 9
		i += 7
		var first := v.size()
		var along := 0.0
		for k in count:
			var o := i + k * 7
			var p := Vector3(d[o], d[o + 1], d[o + 2])
			var r := d[o + 3]
			var a := i + maxi(k - 1, 0) * 7
			var b := i + mini(k + 1, count - 1) * 7
			var dir := (Vector3(d[b], d[b + 1], d[b + 2]) - Vector3(d[a], d[a + 1], d[a + 2])).normalized()
			var wall := Vector3(d[o + 4], d[o + 5], d[o + 6])
			wall = (wall - dir * wall.dot(dir)).normalized()
			if wall.length_squared() < 0.5:
				wall = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.8 else Vector3.UP).normalized()
			var side := dir.cross(wall)
			if k > 0:
				along += p.distance_to(Vector3(d[a], d[a + 1], d[a + 2]))
			for j in sides + 1:
				var t := TAU * j / sides
				var out := side * cos(t) * 1.12 + wall * sin(t) * 0.8
				v.append(p + out * r)
				n.append((side * cos(t) / 1.12 + wall * sin(t) / 0.8).normalized())
				var round_ := (wall * cos(t) - side * sin(t)).normalized()
				tan.append_array([round_.x, round_.y, round_.z, 1.0])
				uv.append(Vector2(float(j) / sides, along))
				uv2.append(Vector2(r, one))
		for k in count - 1:
			for j in sides:
				var q := first + k * (sides + 1) + j
				idx.append_array([q, q + 1, q + sides + 1, q + 1, q + sides + 2, q + sides + 1])
		i += count * 7
	# Front faces run clockwise.
	if (v[idx[2]] - v[idx[0]]).cross(v[idx[1]] - v[idx[0]]).dot(n[idx[0]]) < 0.0:
		for t in range(0, idx.size(), 3):
			var q := idx[t + 1]
			idx[t + 1] = idx[t + 2]
			idx[t + 2] = q
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TANGENT] = tan
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	var mat := mi.mesh.surface_get_material(0)
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, mat)
	out.surface_set_name(0, "Ader")
	mi.mesh = out
	print("[chunk_import] veins: %d triangles" % (idx.size() / 3))


func _in_hollow(a: Vector3, b: Vector3, c: Vector3) -> bool:
	var mid := (a + b + c) / 3.0
	for p: Vector3 in [mid, a, b, c, (a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5, (mid + a) * 0.5, (mid + b) * 0.5, (mid + c) * 0.5]:
		if Hollows.inside(p):
			return true
	return false


## The skin goes where a passage or a cave leads through it (caves/hollows.gd).
func _hollow_out(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var out := ArrayMesh.new()
	var n := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var left := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			if _in_hollow(v[idx[t]], v[idx[t + 1]], v[idx[t + 2]]):
				n += 1
			else:
				left.append_array([idx[t], idx[t + 1], idx[t + 2]])
		arr[Mesh.ARRAY_INDEX] = left
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	mi.mesh = out
	for cs: CollisionShape3D in mi.find_children("*", "CollisionShape3D", true, false):
		var shape := cs.shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var faces := shape.get_faces()
		var left := PackedVector3Array()
		for t in range(0, faces.size(), 3):
			if not _in_hollow(faces[t], faces[t + 1], faces[t + 2]):
				left.append_array([faces[t], faces[t + 1], faces[t + 2]])
		shape.set_faces(left)
	print("[chunk_import] %d triangles of the skin taken out for the caves" % n)


## A whole little finger for a hollow one (hand_rig.gd).
func _little_finger(mi: MeshInstance3D, scene: Node) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var at := _in_scene(mi, scene)
	var back := at.affine_inverse()
	var out := ArrayMesh.new()
	var gone := 0
	var made := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var tan := PackedFloat32Array()
		if arr[Mesh.ARRAY_TANGENT] != null:
			tan = arr[Mesh.ARRAY_TANGENT]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var left := PackedInt32Array()
		var copies := {}
		var source := PackedInt32Array()
		var first := v.size()
		for t in range(0, idx.size(), 3):
			var mid := at * ((v[idx[t]] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0)
			var p := HandRig.place(mid)
			if HandRig.is_shell(p):
				gone += 1
				continue
			left.append_array([idx[t], idx[t + 1], idx[t + 2]])
			if not HandRig.is_ring(p) or HandRig.off_little(HandRig.ring_to_little(mid, p).origin) > (3.5 if p.y < 1.0 else 5.0):
				continue
			made += 1
			for e in 3:
				var i := idx[t + e]
				if not copies.has(i):
					copies[i] = first + source.size()
					source.append(i)
				left.append(copies[i])
		for i in source:
			var w := at * v[i]
			var to := HandRig.ring_to_little(w, HandRig.place(w))
			var turn := back.basis * to.basis * at.basis
			v.append(back * to.origin)
			nrm.append((turn * nrm[i]).normalized())
			if not tan.is_empty():
				var d := (turn * Vector3(tan[i * 4], tan[i * 4 + 1], tan[i * 4 + 2])).normalized()
				tan.append_array([d.x, d.y, d.z, tan[i * 4 + 3]])
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nrm
		if not tan.is_empty():
			arr[Mesh.ARRAY_TANGENT] = tan
		for a: int in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			if arr[a] != null:
				var uv: PackedVector2Array = arr[a]
				for i in source:
					uv.append(uv[i])
				arr[a] = uv
		if arr[Mesh.ARRAY_COLOR] != null:
			var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			for i in source:
				col.append(col[i])
			arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = left
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	mi.mesh = out
	for cs: CollisionShape3D in mi.find_children("*", "CollisionShape3D", true, false):
		var shape := cs.shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var here := _in_scene(cs, scene)
		var home := here.affine_inverse()
		var faces := shape.get_faces()
		var left := PackedVector3Array()
		for t in range(0, faces.size(), 3):
			var mid := here * ((faces[t] + faces[t + 1] + faces[t + 2]) / 3.0)
			var p := HandRig.place(mid)
			if HandRig.is_shell(p):
				continue
			left.append_array([faces[t], faces[t + 1], faces[t + 2]])
			if HandRig.is_ring(p) and HandRig.off_little(HandRig.ring_to_little(mid, p).origin) < (3.5 if p.y < 1.0 else 5.0):
				for e in 3:
					var w := here * faces[t + e]
					left.append(home * HandRig.ring_to_little(w, HandRig.place(w)).origin)
		shape.set_faces(left)
	print("[chunk_import] little finger: %d triangles of the shell gone, %d new" % [gone, made])


func _in_scene(n: Node, scene: Node) -> Transform3D:
	var at := Transform3D.IDENTITY
	while n != null and n != scene:
		if n is Node3D:
			at = (n as Node3D).transform * at
		n = n.get_parent()
	return at


## The collision of his fingers leaves the resting body and goes, in slices, onto
## bodies that hand/hand.gd moves with the bones ("Hand_<finger>_<slice>").
func _hand_out(mi: MeshInstance3D, scene: Node) -> void:
	for cs: CollisionShape3D in mi.find_children("*", "CollisionShape3D", true, false):
		var shape := cs.shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var at := _in_scene(cs, scene)
		var faces := shape.get_faces()
		var left := PackedVector3Array()
		var slices := {}
		for t in range(0, faces.size(), 3):
			var a := at * faces[t]
			var b := at * faces[t + 1]
			var c := at * faces[t + 2]
			var p := HandRig.place((a + b + c) / 3.0)
			var i := 0.0
			if p.x >= 0.0:
				i = p.y * (p.z if p.y < 1.0 else 1.0) * HandRig.STEPS
			if i < 0.85:
				left.append_array([faces[t], faces[t + 1], faces[t + 2]])
			# A little more than its share, so nothing gapes when the finger bends.
			for s in range(maxi(1, roundi(i - 0.35)), mini(HandRig.SLICES, roundi(i + 0.35)) + 1):
				var key := "Hand_%d_%d" % [int(p.x), s]
				if not slices.has(key):
					slices[key] = PackedVector3Array()
				slices[key].append_array([a, b, c])
		shape.set_faces(left)
		var old := cs.get_parent() as StaticBody3D
		for key: String in slices:
			var body := AnimatableBody3D.new()
			body.name = key
			body.collision_layer = old.collision_layer
			body.collision_mask = 0
			var part := CollisionShape3D.new()
			var cut := ConcavePolygonShape3D.new()
			cut.backface_collision = true
			cut.set_faces(slices[key])
			part.shape = cut
			body.add_child(part)
			scene.add_child(body)
			body.owner = scene
			part.owner = scene
		print("[chunk_import] hand: %d slices, %d triangles stay" % [slices.size(), left.size() / 3])


## Rubble that hung in the air lies down on what is below it, or goes.
func _settle(mi: MeshInstance3D) -> void:
	var list := FileAccess.get_file_as_bytes(BridgeEnds.LOOSE).to_float32_array()
	if _loose.is_empty():
		for i in range(0, list.size(), 4):
			var p := Vector3(list[i], list[i + 1], list[i + 2])
			var key := Vector3i((p * 2.0).floor())
			if not _loose.has(key):
				_loose[key] = []
			_loose[key].append([p, list[i + 3]])
	var at := mi.transform
	var up := mi.get_parent() as Node3D
	while up != null:
		at = up.transform * at
		up = up.get_parent() as Node3D
	var down := at.basis.inverse() * Vector3.DOWN
	var mesh := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var left := PackedInt32Array()
		for first in range(0, idx.size() - 35, 36):
			var box := AABB(at * v[idx[first]], Vector3.ZERO)
			var own := {}
			for i in range(first, first + 36):
				box = box.expand(at * v[idx[i]])
				own[idx[i]] = true
			var fall := _falls(box.get_center())
			if fall < 0.0 or _cleared(box.get_center()):
				continue
			for k: int in own:
				v[k] += down * fall
			left.append_array(idx.slice(first, first + 36))
		if left.is_empty():
			continue
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_INDEX] = left
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out if out.get_surface_count() > 0 else null


func _falls(p: Vector3) -> float:
	var near := Vector3i((p * 2.0).floor())
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				for l: Array in _loose.get(near + Vector3i(x, y, z), []):
					if p.distance_squared_to(l[0]) < 0.0006:
						return l[1]
	return 0.0


## Does this block of the walls or channels stand where a bridge leads through?
func _bars_bridge(box: AABB, is_moss: bool, is_channel: bool) -> bool:
	var c := box.get_center()
	for b: Array in BRIDGES:
		var a: Vector2 = b[0]
		var y: float = b[2]
		if absf(c.y - y - 1.0) > 2.2 or a.distance_to(Vector2(c.x, c.z)) > 9.0:
			continue
		var d: Vector2 = ((b[1] as Vector2) - a).normalized()
		var off := Vector2(c.x, c.z) - a
		var s := off.dot(d)
		var w := absf(off.dot(d.orthogonal()))
		var reach := minf(maxf(box.size.x, box.size.z) * 0.5, 1.5)
		if is_moss:
			if w < BRIDGE_HALF + 0.2 and s > -0.5 and s < b[4] + 1.0 and box.end.y > y + 0.25:
				return true
		elif is_channel:
			if b[5] and s < b[3] + 0.45 and s > -1.5 and w < 1.8:
				return true
		elif box.end.y > y + 0.7 and box.position.y < y + 2.6 and box.size.y < 2.4 and w < BRIDGE_HALF + reach * 0.7 and s > -0.5 and s < b[4] + 1.0:
			return true
	return false


func _rework(mi: MeshInstance3D, floor_: Dictionary, is_way: bool, steps: Array, beds: Dictionary) -> int:
	var mesh := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var gone: Array[AABB] = []
	var cut: Array[PackedVector3Array] = [] ## corners of landings that were cut
	var more := PackedVector3Array() ## new solid stone
	var is_wall := str(mi.name).begins_with("Stege_Mauern")
	var is_channel := str(mi.name).begins_with("Stege_Kanaele")
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var before := v.duplicate()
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
			var material := mat.resource_name if mat else ""
			if is_wall and material == "holz":
				var shorter := _shorten(v, idx, first, box)
				if shorter != 0:
					cut.append(_corners(before, idx, first))
					if shorter < 0:
						continue
					for i in range(first, first + 36):
						more.append(v[idx[i]])
			if (is_wall or is_channel) and _bars_bridge(box, material == "moos", is_channel and material != "moos"):
				gone.append(box.grow(0.02))
				continue
			if is_channel and material.begins_with("stein") and _dams(_corners(v, idx, first), beds):
				gone.append(box.grow(0.02))
				continue
			if top_of_way and str(mi.name).begins_with("Stege_Wege") and maxf(box.size.x, box.size.z) > 5.0:
				var pts := _corners(v, idx, first)
				var pieces := _cut_landing(pts, box.end.y, steps)
				if not pieces.is_empty():
					cut.append(pts)
					kept += 1
					for poly: PackedVector2Array in pieces:
						var tris := _solid(poly, box.position.y + 0.02, box.end.y - 0.03)
						_add_solid(st, tris)
						more.append_array(tris)
					print("[chunk_import] landing at %s cut into %d" % [box.get_center().round(), pieces.size()])
					continue
			if not is_channel and not top_of_way and _in_the_way(box, floor_):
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
		if square and str(mi.name).begins_with("Stege_Wege"):
			for tris: PackedVector3Array in _bridges():
				_add_solid(st, tris)
				more.append_array(tris)
		if kept == 0:
			continue
		st.index()
		if square:
			st.generate_tangents()
		out = st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, mat)
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out
	if not gone.is_empty() or not more.is_empty():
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
				for pts in cut:
					inside = inside or (_is_corner(pts, faces[t]) and _is_corner(pts, faces[t + 1]) and _is_corner(pts, faces[t + 2]))
				if not inside:
					left.append_array([faces[t], faces[t + 1], faces[t + 2]])
			left.append_array(more)
			more = PackedVector3Array()
			shape.set_faces(left)
	return gone.size()


func _is_corner(pts: PackedVector3Array, p: Vector3) -> bool:
	for q in pts:
		if q.distance_squared_to(p) < 1e-4:
			return true
	return false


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


## No scales, moss or leaves on the raw flesh.
func _strip_wound(mi: MeshInstance3D, bare: Wound.Bare) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var out := ArrayMesh.new()
	var gone := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var keep := PackedInt32Array()
		for t in range(0, idx.size() - 2, 3):
			var a := mi.transform * v[idx[t]]
			var b := mi.transform * v[idx[t + 1]]
			var c := mi.transform * v[idx[t + 2]]
			if bare.at((a + b + c) / 3.0) or bare.at(a) or bare.at(b) or bare.at(c):
				gone += 1
			else:
				keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
		if keep.is_empty():
			continue
		arr[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	if gone:
		mi.mesh = out
		print("[chunk_import] ", mi.name, ": ", gone, " triangles taken off the wound")


## Nothing grows in front of the cave.
func _cleared(p: Vector3) -> bool:
	return p.x > 31.5 and p.x < 40.0 and p.y > 52.0 and p.y < 58.5 and p.z > -80.0 and p.z < -63.0 and Vector2(p.x - 35.7, (p.z + 70.0) * 0.35).length() < 4.2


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
			# A leaf is no bigger than a hand or two: several for a large square.
			var own := minf(half, BIG_LEAF)
			var many := clampi(roundi(pow(half / own, 1.6)), 1, 7)
			var flat := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			for leaf in many:
				var at := mid
				var n := normal
				if many > 1:
					at += flat.rotated(normal, rng.randf() * TAU) * sqrt(rng.randf()) * (half - own) + normal * rng.randf_range(-0.2, 0.2)
					n = (normal + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.3).normalized()
				if _cleared(at):
					continue
				var start := nv.size()
				var x := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
				x = x.rotated(n, rng.randf() * TAU)
				var y := n.cross(x)
				# Cupped a little, so it does not vanish when seen edge on.
				for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
					var lift := n * own * 0.22 * (c.x * c.y)
					nv.append(at + (x * c.x + y * c.y) * own + lift)
					nn.append(n)
					nc.append(tone)
					nu.append(c * 0.5 + Vector2(0.5, 0.5))
				for k: int in [0, 1, 2, 2, 1, 3]:
					ni.append(start + k)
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
