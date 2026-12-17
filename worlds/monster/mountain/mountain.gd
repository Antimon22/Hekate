extends Node3D
## The crumbled mountain under the bound god. footprint.png (400 x 400 px,
## 2 m per pixel, centred) marks where the creature, its chains' pillars and
## its city touch the ground: there the top is flat. Around that the rock
## breaks away in ledges down into a sea of cloud. The pillars far out stand
## on spires of their own.

const CELL := 4.0
const HALF := 480.0
const TOP := -0.25
const RIM := 18.0 ## flat ground kept round the footprint (m)
const DEPTH := 190.0
const ASSETS := "res://worlds/monster/assets/"
const FINE := 8 ## a cell with a hollow in it is cut into FINE x FINE
const EARTH_HALF := 240 ## earth.png: one pixel per metre, +- this, one step = 1 cm
const HOLLOW := 0.62 ## depth of the bowls under the blood

var _side := int(HALF * 2.0 / CELL) + 1
var _dist := PackedFloat32Array() ## metres to the footprint
var _h := PackedFloat32Array()
var _base := PackedFloat32Array() ## _h without the swell of the earth
var _earth := PackedByteArray()
var _earth_tex: Texture2D
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _ground_mi: MeshInstance3D
var _ground_body: StaticBody3D
var _ground_mat: Material
var _meadow: Node3D
const POND := -0.95 ## level of the blood in the wide hollows
const POND_FLOOR := -1.55 ## (less than 1.5 m below the ground round them)
var basins: Array[Rect2] = [] ## those hollows, x/z
var keep_bare: Array = [] ## lines (PackedVector3Array) where little may grow
var _sunk := PackedFloat32Array() ## 0..1: part of such a hollow
var _hollows: Array = [] ## [centre (y = level of the ground), radius]


func _ready() -> void:
	_noise.seed = 91
	_noise.frequency = 0.018
	_noise.fractal_octaves = 4
	_rng.seed = 91
	_distances()
	_heights()
	_ground_mat = _rock_material()
	_build_ground()
	_build_boulders()
	_build_clouds()
	_build_mist()
	_meadow = preload("res://worlds/monster/plants/meadow.gd").new()
	_meadow.name = "Meadow"
	_meadow.mountain = self
	add_child(_meadow)


## Is this the body of the mountain's ground (blood asks, to dig there)?
func is_ground(body: Object) -> bool:
	return body == _ground_body


## The outline of a bowl is not a circle: how far it reaches at this angle.
func wobble(angle: float, at: Vector3) -> float:
	return 1.0 + 0.17 * sin(angle * 3.0 + at.x) + 0.1 * sin(angle * 7.0 + at.z)


## Press bowls into the ground where the blood collects, and rebuild it.
func dig(hollows: Array) -> void:
	_hollows = hollows
	_build_ground()
	if _meadow != null:
		_meadow.refresh()


## For the plants: red = height, green = how much may grow (0 on cliffs and in
## the blood), one pixel per cell corner.
func growth_map() -> Image:
	var data := PackedFloat32Array()
	data.resize(_side * _side * 2)
	for iz in _side:
		for ix in _side:
			var i := iz * _side + ix
			var l := _h[iz * _side + maxi(ix - 1, 0)]
			var r := _h[iz * _side + mini(ix + 1, _side - 1)]
			var a := _h[maxi(iz - 1, 0) * _side + ix]
			var b := _h[mini(iz + 1, _side - 1) * _side + ix]
			var steep := Vector2(r - l, b - a).length() / (CELL * 2.0)
			data[i * 2] = _base[i] # the plants add the earth themselves
			data[i * 2 + 1] = 1.0 - (smoothstep(2.0, 3.2, steep) if _h[i] > TOP - 1.0 else smoothstep(0.5, 1.0, steep)) if _h[i] > -60.0 else 0.0
	for i in _side * _side:
		data[i * 2 + 1] *= 1.0 - smoothstep(0.2, 0.6, _sunk[i])
	for line: PackedVector3Array in keep_bare:
		for p in line:
			data[(int(round((p.z + HALF) / CELL)) * _side + int(round((p.x + HALF) / CELL))) * 2 + 1] *= 0.93
	for h: Array in _hollows:
		var at: Vector3 = h[0]
		var reach: float = h[1] + 2.5
		for iz in range(floori((at.z - reach + HALF) / CELL), ceili((at.z + reach + HALF) / CELL) + 1):
			for ix in range(floori((at.x - reach + HALF) / CELL), ceili((at.x + reach + HALF) / CELL) + 1):
				if ix >= 0 and iz >= 0 and ix < _side and iz < _side:
					data[(iz * _side + ix) * 2 + 1] = 0.0
	return Image.create_from_data(_side, _side, false, Image.FORMAT_RGF, data.to_byte_array())


## Where the rim came too close to the middle, the rock had broken away in deep
## pits in the midst of the level ground. Fill them: wide shallow hollows with a
## soft shore, in which the blood gathers (blood.gd). The real cliffs reach the
## edge of the map and stay.
func _fill_pits() -> void:
	_sunk.resize(_side * _side)
	_sunk.fill(0.0)
	var seen := PackedByteArray()
	seen.resize(_side * _side)
	for start in _side * _side:
		if seen[start] or _h[start] > TOP - 0.45:
			continue
		var pit: Array[int] = [start]
		seen[start] = 1
		var outside := false
		var n := 0
		while n < pit.size():
			var i := pit[n]
			n += 1
			var ix := i % _side
			var iz := i / _side
			if ix == 0 or iz == 0 or ix == _side - 1 or iz == _side - 1:
				outside = true
				continue
			for j: int in [i - 1, i + 1, i - _side, i + _side]:
				if not seen[j] and _h[j] <= TOP - 0.45:
					seen[j] = 1
					pit.append(j)
		if outside:
			continue
		var lo := Vector2(1e9, 1e9)
		var hi := -lo
		for i in pit:
			_h[i] = TOP
			if pit.size() < 6:
				continue # a hole, not a hollow: just closed
			var depth := 0
			for j: int in [i - 1, i + 1, i - _side, i + _side]:
				depth += 1 if pit.has(j) else 0
			_sunk[i] = 1.0 if depth >= 3 else 0.72
			var p := Vector2((i % _side) * CELL - HALF, (i / _side) * CELL - HALF)
			lo = lo.min(p)
			hi = hi.max(p)
		if pit.size() >= 6:
			basins.append(Rect2(lo, hi - lo).grow(CELL * 2.0))
	for i in _side * _side:
		if _sunk[i] > 0.0:
			_h[i] = lerpf(TOP, POND_FLOOR, _sunk[i])


func _distances() -> void:
	var img: Image = (load("res://worlds/monster/mountain/footprint.png") as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	_dist.resize(_side * _side)
	_dist.fill(100000.0)
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).r > 0.5:
				var ix := clampi(int(round((x * 2.0 - 400.0 + HALF) / CELL)), 0, _side - 1)
				var iz := clampi(int(round((y * 2.0 - 400.0 + HALF) / CELL)), 0, _side - 1)
				_dist[iz * _side + ix] = 0.0
	# Two chamfer passes.
	for pass_ in 2:
		var dir := 1 if pass_ == 0 else -1
		for k in _side:
			var z := k if dir == 1 else _side - 1 - k
			for j in _side:
				var x := j if dir == 1 else _side - 1 - j
				var i := z * _side + x
				var best := _dist[i]
				for o in [Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]:
					var nx: int = x + o.x * dir
					var nz: int = z + o.y * dir
					if nx >= 0 and nz >= 0 and nx < _side and nz < _side:
						var step := CELL * (1.414 if o.x != 0 and o.y != 0 else 1.0)
						best = minf(best, _dist[nz * _side + nx] + step)
				_dist[i] = best


func _heights() -> void:
	_h.resize(_side * _side)
	for iz in _side:
		for ix in _side:
			var x := ix * CELL - HALF
			var z := iz * CELL - HALF
			var i := iz * _side + ix
			var d := _dist[i] + _noise.get_noise_2d(x, z) * 22.0
			var h := TOP
			if d > RIM and _dist[i] > 8.0:
				var drop := (d - RIM) * 3.0
				# Broken ledges: mostly terraces, a little slope.
				var ledge := 17.0 + _noise.get_noise_2d(z * 0.7, x * 0.7) * 8.0
				drop = lerpf(drop, floorf(drop / ledge) * ledge, 0.75)
				drop += _noise.get_noise_2d(x * 4.0, z * 4.0) * 9.0
				h = TOP - clampf(drop, 0.5, DEPTH + _noise.get_noise_2d(x * 2.0, z * 2.0) * 30.0)
			_h[i] = h
	# The ground swells up under the back of the bound one, so he lies on it
	# (raise.png: worked out from the underside of the body, 4 m per pixel).
	var up: Image = (load("res://worlds/monster/mountain/raise.png") as Texture2D).get_image()
	if up.is_compressed():
		up.decompress()
	var lifted := PackedFloat32Array()
	lifted.resize(_side * _side)
	for iz in _side:
		for ix in _side:
			var x := ix * CELL - HALF
			var z := iz * CELL - HALF
			var u := clampf((x + 400.0) / 4.0 - 0.5, 0.0, 198.9)
			var v := clampf((z + 400.0) / 4.0 - 0.5, 0.0, 198.9)
			var a := int(u)
			var b := int(v)
			var lift := lerpf(lerpf(up.get_pixel(a, b).r, up.get_pixel(a + 1, b).r, u - a),
				lerpf(up.get_pixel(a, b + 1).r, up.get_pixel(a + 1, b + 1).r, u - a), v - b) * 255.0 / 8.0
			lifted[iz * _side + ix] = lift
	# Round it off: a few passes of averaging with the neighbours.
	for pass_ in 7:
		var soft := lifted.duplicate()
		for iz in range(1, _side - 1):
			for ix in range(1, _side - 1):
				var i := iz * _side + ix
				soft[i] = (lifted[i] * 2.0 + lifted[i - 1] + lifted[i + 1] + lifted[i - _side] + lifted[i + _side]) / 6.0
		lifted = soft
	for iz in _side:
		for ix in _side:
			var i := iz * _side + ix
			if lifted[i] > 0.05 and _h[i] > -40.0:
				# (where the cliff had already broken away, the swell fills it again)
				_h[i] = maxf(_h[i], TOP) + lifted[i] * 1.08 + _noise.get_noise_2d(ix * 9.0, iz * 9.0) * minf(lifted[i], 1.0) * 0.45


	_fill_pits()
	# The flat top is earth, not a floor: it swells and dips a little, and rises
	# round everything that stands on it (earth.png, worked out from the feet of
	# the city's walls and pillars).
	_base = _h.duplicate()
	_earth_tex = load("res://worlds/monster/mountain/earth.png")
	var img := _earth_tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_L8)
	_earth = img.get_data()
	for iz in _side:
		for ix in _side:
			_h[iz * _side + ix] += _swell(ix * CELL - HALF, iz * CELL - HALF)


func _earth_at(ix: int, iz: int) -> float:
	if absi(ix) > EARTH_HALF or absi(iz) > EARTH_HALF:
		return 0.0
	return _earth[(iz + EARTH_HALF) * (EARTH_HALF * 2 + 1) + ix + EARTH_HALF] * 0.01


## How high the earth has swelled at world x/z (two triangles per metre).
func _swell(x: float, z: float) -> float:
	var ix := floori(x)
	var iz := floori(z)
	var fx := x - ix
	var fz := z - iz
	if fx == 0.0 and fz == 0.0:
		return _earth_at(ix, iz)
	var b := _earth_at(ix + 1, iz)
	var c := _earth_at(ix, iz + 1)
	if fx + fz <= 1.0:
		var a := _earth_at(ix, iz)
		return a + (b - a) * fx + (c - a) * fz
	var d := _earth_at(ix + 1, iz + 1)
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)


func _swells(ix: int, iz: int) -> bool:
	var x := int(ix * CELL - HALF)
	var z := int(iz * CELL - HALF)
	for i: int in [iz * _side + ix, iz * _side + ix + 1, (iz + 1) * _side + ix, (iz + 1) * _side + ix + 1]:
		if _sunk[i] > 0.0:
			return true
	for j in range(z, z + 5):
		for i in range(x, x + 5):
			if _earth_at(i, j) > 0.0:
				return true
	return false


## Height of the mountain at world x/z (the two triangles of the cell).
func get_height(x: float, z: float) -> float:
	return _tri(_base, x, z) + _swell(x, z) + _shore(x, z)


## The hollows' ground is uneven, so their shore winds.
func _shore(x: float, z: float) -> float:
	var s := _tri(_sunk, x, z)
	return _noise.get_noise_2d(x * 9.0, z * 9.0) * 0.75 * s * (1.35 - s) if s > 0.001 else 0.0


func _tri(_h: PackedFloat32Array, x: float, z: float) -> float:
	var gx := clampf((x + HALF) / CELL, 0.0, _side - 1.001)
	var gz := clampf((z + HALF) / CELL, 0.0, _side - 1.001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var i := iz * _side + ix
	if fx + fz <= 1.0:
		return _h[i] + (_h[i + 1] - _h[i]) * fx + (_h[i + _side] - _h[i]) * fz
	return _h[i + _side + 1] + (_h[i + _side] - _h[i + _side + 1]) * (1.0 - fx) + (_h[i + 1] - _h[i + _side + 1]) * (1.0 - fz)


func _rock_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://worlds/monster/mountain/mountain.gdshader")
	for part: String in ["ground", "cliff"]:
		for map: String in ["albedo", "normal", "rough"]:
			m.set_shader_parameter(part + "_" + map, load(ASSETS + part + "_" + map + ".jpg"))
	for k: String in [["albedo", "diff"], ["normal", "nor_gl"], ["arh", "arh"]].map(func(a: Array) -> String: return a[0] + ":" + a[1]):
		m.set_shader_parameter("turf_" + k.get_slice(":", 0), load("res://worlds/monster/giant/tex/stadt/aerial_grass_rock_%s_2k.jpg" % k.get_slice(":", 1)))
	m.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	return m


func _vertex(ix: int, iz: int) -> Vector3:
	var p := Vector3(ix * CELL - HALF, _h[iz * _side + ix], iz * CELL - HALF)
	if p.y < TOP - 1.0 and _sunk[iz * _side + ix] == 0.0: # ragged sideways too, on the cliffs only: bays, ribs and
		# columns (the fine part changes fast with height: overhangs, cracks)
		var k := clampf((TOP - 1.0 - p.y) / 6.0, 0.0, 1.0) # none at the very rim
		p.x += (_noise.get_noise_3d(p.x * 3.0, p.y * 3.0, p.z) * 6.0 + _noise.get_noise_3d(p.x * 11.0, p.y * 4.0, p.z * 11.0) * 2.5) * k
		p.z += (_noise.get_noise_3d(p.z * 3.0, p.y * 3.0, p.x) * 6.0 + _noise.get_noise_3d(p.z * 11.0, p.y * 4.0, p.x * 11.0) * 2.5) * k
	return p


## Height at p with the bowls pressed in.
func pressed_height(p: Vector3) -> float:
	return _pressed(Vector3(p.x, get_height(p.x, p.z), p.z)).y


## Where a point of the ground lies once the hollows are pressed in.
func _pressed(p: Vector3) -> Vector3:
	for h: Array in _hollows:
		var at: Vector3 = h[0]
		var r: float = h[1]
		var off := Vector2(p.x - at.x, p.z - at.z)
		var d := off.length() / wobble(off.angle(), at)
		if d < r + 1.0:
			var inside := 1.0 - smoothstep(r * 0.72, r + 0.15, d)
			p.y = lerpf(p.y, at.y - HOLLOW, inside)
			# A low lip of earth round the bowl.
			p.y += 0.17 * maxf(0.0, 1.0 - absf(d - r - 0.45) / 0.5)
	return p


func _build_ground() -> void:
	if _ground_mi:
		_ground_mi.queue_free()
		_ground_body.queue_free()
	var fine := {}
	for h: Array in _hollows:
		var at: Vector3 = h[0]
		var r: float = h[1] * 1.3 + 1.2
		for iz in range(int((at.z - r + HALF) / CELL), int((at.z + r + HALF) / CELL) + 1):
			for ix in range(int((at.x - r + HALF) / CELL), int((at.x + r + HALF) / CELL) + 1):
				fine[Vector2i(ix, iz)] = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1) # faceted: broken rock
	var faces := PackedVector3Array()
	var soft := [PackedVector3Array(), PackedVector3Array(), PackedColorArray(), PackedInt32Array()]
	for iz in _side - 1:
		for ix in _side - 1:
			var a := _vertex(ix, iz)
			var b := _vertex(ix + 1, iz)
			var c := _vertex(ix, iz + 1)
			var d := _vertex(ix + 1, iz + 1)
			if maxf(a.y, maxf(b.y, maxf(c.y, d.y))) < -DEPTH + 40.0:
				continue # hidden under the cloud
			var tris: Array = [a, b, c, b, d, c]
			if not fine.has(Vector2i(ix, iz)) and _swells(ix, iz):
				_earth_cell(ix, iz, soft, faces)
				continue
			if fine.has(Vector2i(ix, iz)):
				tris = []
				for j in FINE:
					for i in FINE:
						var q: Array = []
						for o: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
							var u := float(i + o.x) / FINE
							var v := float(j + o.y) / FINE
							var p: Vector3 = a + (b - a) * u + (c - a) * v if u + v <= 1.0 else d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)
							p.y += _swell(p.x, p.z) - _tri(_h, p.x, p.z) + _tri(_base, p.x, p.z)
							q.append(_pressed(p))
						tris.append_array([q[0], q[1], q[2], q[1], q[3], q[2]])
			for p: Vector3 in tris:
				var shade := clampf(1.0 + minf(p.y, 0.0) / 220.0, 0.25, 1.0)
				shade *= 0.88 + 0.12 * _noise.get_noise_2d(p.x * 2.0, p.z * 2.0 + p.y * 4.0)
				st.set_color(Color(shade, shade, shade))
				st.set_smooth_group(0 if p.y > TOP - 1.0 else -1)
				st.add_vertex(p)
				faces.append(p)
	st.generate_normals()
	_ground_mi = MeshInstance3D.new()
	var mesh := st.commit()
	if not soft[3].is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = soft[0]
		arr[Mesh.ARRAY_NORMAL] = soft[1]
		arr[Mesh.ARRAY_COLOR] = soft[2]
		arr[Mesh.ARRAY_INDEX] = soft[3]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_ground_mi.mesh = mesh
	_ground_mi.material_override = _ground_mat
	add_child(_ground_mi)
	_ground_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	cs.shape = shape
	_ground_body.add_child(cs)
	add_child(_ground_body)


## One cell of the swelling earth: 4 x 4 pieces, softly lit.
func _earth_cell(ix: int, iz: int, soft: Array, faces: PackedVector3Array) -> void:
	var first: int = soft[0].size()
	for j in 5:
		for i in 5:
			var x := ix * CELL - HALF + i
			var z := iz * CELL - HALF + j
			var y := get_height(x, z)
			soft[0].append(Vector3(x, y, z))
			soft[1].append(Vector3(get_height(x - 1.0, z) - get_height(x + 1.0, z), 2.0, get_height(x, z - 1.0) - get_height(x, z + 1.0)).normalized())
			var shade := 0.88 + 0.12 * _noise.get_noise_2d(x * 2.0, z * 2.0 + y * 4.0)
			soft[2].append(Color(shade, shade, shade))
	for j in 4:
		for i in 4:
			var a := first + j * 5 + i
			for k: int in [a, a + 1, a + 5, a + 1, a + 6, a + 5]:
				soft[3].append(k)
				faces.append(soft[0][k])


## The mesh of a downloaded model: the biggest piece in it.
func _model(name_: String) -> Array:
	var scene := (load(ASSETS + name_ + "/" + name_ + ".gltf") as PackedScene).instantiate()
	var best: Array = []
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var s := mi.mesh.get_aabb().size
		best.append([mi.mesh, maxf(s.x, maxf(s.y, s.z))])
	scene.free()
	return best


## Scanned rocks (Poly Haven, CC0) along the rim and on the ledges, dead wood
## and roots between them, and fern on the flat ground (grass: plants/meadow.gd).
func _build_boulders() -> void:
	_scatter(_model("boulder_01") + _model("rock_moss_set_01"), 900, 12.0, 70.0, 1.0, 9.0, 260.0)
	_scatter(_model("root_cluster_01") + _model("dead_tree_trunk"), 90, 10.0, 30.0, 2.0, 6.0, 200.0)
	_scatter(_model("fern_02"), 1800, 0.0, 30.0, 0.8, 2.0, 75.0)


## `count` pieces of `models`, between near and far (m) from the footprint,
## each sized from small to big (m across), drawn up to `range_`.
func _scatter(models: Array, count: int, near: float, far: float, small: float, big: float, range_: float) -> void:
	# Grouped into squares, so the far ones can be left out.
	var sets := {} # [model, square] -> transforms
	var tries := 0
	var made := 0
	while made < count and tries < count * 80:
		tries += 1
		var x := _rng.randf_range(-260.0, 260.0)
		var z := _rng.randf_range(-260.0, 260.0)
		var i := clampi(int(round((z + HALF) / CELL)), 0, _side - 1) * _side + clampi(int(round((x + HALF) / CELL)), 0, _side - 1)
		var d := _dist[i]
		if d < near or d > far:
			continue
		var y := get_height(x, z)
		if y < -90.0:
			continue
		if near < 1.0 and (absf(y - TOP) > 0.6 or _noise.get_noise_2d(x * 1.7, z * 1.7) < 0.08 or Vector2(x + 58.0, z + 9.0).length() < 12.0):
			continue # tufts grow in patches on level ground, not where you arrive
		var k := _rng.randi() % models.size()
		var r := lerpf(small, big, pow(_rng.randf(), 2.5))
		var scale: float = r / models[k][1]
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * scale)
		var key := [k, Vector2i(floori(x / 60.0), floori(z / 60.0))]
		if not sets.has(key):
			sets[key] = []
		# The pieces lie side by side in their file: put each one's own foot here.
		var box: AABB = (models[k][0] as Mesh).get_aabb()
		var foot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
		if _tri(_sunk, x, z) > 0.05:
			made += 1
			continue # it would stand in the blood
		sets[key].append(Transform3D(basis, Vector3(x, y - r * 0.06, z) - basis * foot))
		made += 1
	for key: Array in sets:
		var list: Array = sets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = models[key[0]][0]
		mm.instance_count = list.size()
		var mid := Vector3((key[1].x + 0.5) * 60.0, 0.0, (key[1].y + 0.5) * 60.0)
		for n in list.size():
			var t: Transform3D = list[n]
			t.origin -= mid
			mm.set_instance_transform(n, t)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = mid
		mmi.visibility_range_end = range_
		if range_ < 100.0:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


## Shreds of mist that hang in the gorges and drift along the foot of the cliffs.
func _build_mist() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/monster/mountain/mist.gdshader")
	mat.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	var quad := QuadMesh.new()
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	var spots: Array[Transform3D] = []
	var tries := 0
	while spots.size() < 70 and tries < 6000:
		tries += 1
		var x := _rng.randf_range(-330.0, 330.0)
		var z := _rng.randf_range(-330.0, 330.0)
		var y := get_height(x, z)
		if y > -45.0 or _dist[clampi(int(round((z + HALF) / CELL)), 0, _side - 1) * _side + clampi(int(round((x + HALF) / CELL)), 0, _side - 1)] > 130.0:
			continue
		var s := _rng.randf_range(60.0, 130.0)
		spots.append(Transform3D(Basis.from_scale(Vector3(s, s * 0.55, s)), Vector3(x, _rng.randf_range(-62.0, -28.0), z)))
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
		mm.set_instance_custom_data(i, Color(_rng.randf(), _rng.randf(), _rng.randf(), 1.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Mist"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.extra_cull_margin = 80.0
	add_child(mmi)


## The sea of cloud: a lit sheet of heaped tops (clouds.gdshader) a little
## below the ledges, and a darker one further down that shows through its gaps.
func _build_clouds() -> void:
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.012
	fn.fractal_octaves = 4
	tex.noise = fn
	var cells := NoiseTexture2D.new()
	cells.width = 512
	cells.height = 512
	cells.seamless = true
	cells.generate_mipmaps = true
	var cn := FastNoiseLite.new()
	cn.noise_type = FastNoiseLite.TYPE_CELLULAR
	cn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	cn.frequency = 0.02
	cn.fractal_type = FastNoiseLite.FRACTAL_FBM
	cn.fractal_octaves = 3
	cn.fractal_gain = 0.4
	cells.noise = cn
	var shader := preload("res://worlds/monster/mountain/clouds.gdshader")
	for layer: Array in [[-80.0, 1.0, Color(0.47, 0.44, 0.43)], [-125.0, 1.6, Color(0.4, 0.39, 0.43)]]:
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("noise", tex)
		mat.set_shader_parameter("cells", cells)
		mat.set_shader_parameter("top_color", layer[2])
		mat.set_shader_parameter("cover", layer[1])
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(16000, 16000)
		mi.mesh = pm
		mi.material_override = mat
		mi.position.y = layer[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 50.0
		add_child(mi)