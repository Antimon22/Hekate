class_name RockField
extends Node3D
## Boulders and stones lying in the field, mossy on top and on the shaded side.
## A handful of shapes (RockMesh) are built once at two detail levels; each rock
## is one of them at its own size and turn, sunk into the ground and tilted with
## the slope. Outcrops are a big boulder with smaller ones around it; loose
## stones are scattered between. Erratics are lone giants the ice left behind:
## much bigger, sitting high on the ground at an odd lean, with a few chips split
## off at their foot. Small stones are batched (MultiMesh per tile). A cover
## mask (global fx_rock_mask) stops grass
## and plants growing through them; bigger rocks are solid.

@export var terrain: Terrain
@export var rock_seed := 4242
@export var shape_count := 10
@export var outcrops := 1100
@export var outcrop_size := Vector2(1.8, 6.5) ## radius range (m) of the main boulder; big ones are rarer
@export var loose_stones := 7000
@export var erratics := 110
@export var erratic_size := Vector2(5.5, 13.0) ## radius range (m)
## Stones smaller than this (radius, m) are drawn in batches (MultiMesh per
## 64 m tile and shape) with no collision: there are thousands of them.
@export var batch_below := 0.4
@export var field_margin := 70.0 ## keep this far in from the terrain edge (its rim hills)
@export var near_end := 45.0 ## detailed mesh hands over to the simple one here
@export var far_end := 220.0 ## simple meshes end here (+ 60 m per metre of radius)
@export var mask_res := 2 ## mask pixels per metre

## Kept clear (the player's start) and the place for a close outcrop to see first.
var start := Vector3.ZERO
var look_dir := Vector3.FORWARD
## Rocks keep off the footpath.
var path: FootPath

var _near: Array[ArrayMesh] = []
var _far: Array[ArrayMesh] = []
var _hull: Array[PackedVector3Array] = []
var _mat: ShaderMaterial
var _mask: Image
var _rng := RandomNumberGenerator.new()
var _placed := {} # Vector2i cell -> Array of Vector3(x, z, radius), for the spacing checks
var _giants: Array[Vector2] = [] # erratics, kept apart from each other
var _max_r := 0.0 # biggest radius placed so far
var _batches := {} # Vector3i(tile x, tile z, shape) -> Array of Transform3D
var rocks: Array[Dictionary] = [] # for tests: {"pos", "radius"}
var _shapes := {} # Vector2i(shape, size step) -> ConvexPolygonShape3D
const SIZE_STEP := 1.04
const CELL := 16.0 ## spacing grid (m)
const TILE := 64.0 ## batch tile for the small stones (m)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_rng.seed = rock_seed
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://worlds/shadow/rocks/rock.gdshader")
	if FX.moon_light:
		var to_moon := FX.moon_light.global_basis.z
		var away := Vector3(-to_moon.x, 0.0, -to_moon.z).normalized()
		_mat.set_shader_parameter("damp_dir", (away + Vector3.DOWN * 0.15).normalized())
	for i in shape_count:
		var s := RockMesh.shape(rock_seed * 31 + i)
		_near.append(RockMesh.build(s, 4))
		var far := RockMesh.build(s, 2)
		_far.append(far)
		_hull.append(far.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var side := int(terrain.size_m) * mask_res
	_mask = Image.create(side, side, false, Image.FORMAT_L8)
	_scatter()
	_build_batches()
	RenderingServer.global_shader_parameter_set("fx_rock_mask", ImageTexture.create_from_image(_mask))
	print("Rocks: %d placed (%d erratics) in %d ms" % [rocks.size(), rocks.filter(func(r: Dictionary) -> bool: return r.radius > 4.9).size(), Time.get_ticks_msec() - t0])


func _scatter() -> void:
	# A close outcrop off to one side of the first view, and a bigger one beyond.
	var side := look_dir.cross(Vector3.UP).normalized()
	_outcrop(_flat(start + look_dir * 14.0 + side * 8.0), 2.4)
	_outcrop(_flat(start + look_dir * 36.0 - side * 22.0), 3.8)
	# One erratic standing out in the first view, the rest anywhere in the open.
	var e_made := 1 if _erratic(_flat(start + look_dir * 75.0 + side * 30.0), 8.0) else 0
	var e_tries := 0
	while e_made < erratics and e_tries < erratics * 40:
		e_tries += 1
		var c := _random_spot()
		if c.distance_to(Vector2(start.x, start.z)) < 40.0:
			continue
		if terrain.get_normal(c.x, c.y).y < 0.9:
			continue
		# Keep them apart, so each one stands alone.
		var lonely := true
		for g in _giants:
			if c.distance_to(g) < 70.0:
				lonely = false
				break
		if lonely and _erratic(Vector3(c.x, 0, c.y), lerpf(erratic_size.x, erratic_size.y, pow(_rng.randf(), 1.6))):
			e_made += 1
	var tries := 0
	var made := 0
	while made < outcrops and tries < outcrops * 20:
		tries += 1
		var c := _random_spot()
		if terrain.get_normal(c.x, c.y).y < 0.85:
			continue
		# Outcrops crown rises more often than they sit in hollows.
		var h := terrain.get_height(c.x, c.y)
		var around := (terrain.get_height(c.x + 20, c.y) + terrain.get_height(c.x - 20, c.y)
			+ terrain.get_height(c.x, c.y + 20) + terrain.get_height(c.x, c.y - 20)) * 0.25
		if h < around and _rng.randf() < 0.6:
			continue
		if _outcrop(Vector3(c.x, 0, c.y), lerpf(outcrop_size.x, outcrop_size.y, pow(_rng.randf(), 2.2))):
			made += 1
	# Loose stones, mostly small; some in little clusters.
	var i := 0
	while i < loose_stones:
		var c := _random_spot()
		var n := 1 if _rng.randf() < 0.7 else _rng.randi_range(3, 7)
		for j in n:
			var o := Vector2.ZERO if j == 0 else Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.8, 4.0)
			var r := lerpf(0.15, 1.5, pow(_rng.randf(), 2.4))
			_rock(Vector3(c.x + o.x, 0, c.y + o.y), r, 0.35)
			i += 1


func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


func _random_spot() -> Vector2:
	var h := terrain.size_m * 0.5 - field_margin
	return Vector2(_rng.randf_range(-h, h), _rng.randf_range(-h, h))


## A big boulder and a few smaller ones leaning around it.
func _outcrop(c: Vector3, size: float) -> bool:
	if not _rock(c, size, 0.1):
		return false
	for i in _rng.randi_range(2, 6):
		var a := _rng.randf() * TAU
		var r := size * _rng.randf_range(0.2, 0.6)
		var d := size * _rng.randf_range(0.9, 1.5) + r
		_rock(c + Vector3(cos(a), 0, sin(a)) * d, r, 0.25)
	return true


## A lone giant, barely sunk in and leaning, with a few broken-off chips beside it.
func _erratic(c: Vector3, size: float) -> bool:
	if not _rock(c, size, 0.3, Vector2(0.04, 0.1)):
		return false
	_giants.append(Vector2(c.x, c.z))
	for i in _rng.randi_range(1, 4):
		var a := _rng.randf() * TAU
		var r := size * _rng.randf_range(0.08, 0.22)
		var d := size * _rng.randf_range(0.95, 1.2) + r
		_rock(c + Vector3(cos(a), 0, sin(a)) * d, r, 0.5)
	return true


## One rock of the given radius (m) at x/z; tilt in radians at most; bury is the
## range of its height sunk below the lowest ground under it.
func _rock(at: Vector3, radius: float, tilt: float, bury := Vector2(0.1, 0.25)) -> bool:
	if radius > 0.4:
		# Solid rocks come in 4 % size steps, so those of one shape and size
		# share a collision hull (building a hull per rock is slow).
		radius = pow(SIZE_STEP, roundf(log(radius) / log(SIZE_STEP)))
	var xz := Vector2(at.x, at.z)
	if xz.distance_to(Vector2(start.x, start.z)) < radius + 3.0:
		return false
	if path and path.distance(xz.x, xz.y) < radius + 2.0:
		return false # keep the footpath clear
	if terrain.get_height(xz.x, xz.y) < terrain.water_level + 0.3:
		return false # not under the lake
	if _crowded(xz, radius):
		return false
	var cell := Vector2i((xz / CELL).floor())
	if not _placed.has(cell):
		_placed[cell] = []
	_placed[cell].append(Vector3(xz.x, xz.y, radius))
	_max_r = maxf(_max_r, radius)

	var k := _rng.randi() % shape_count
	# Lean with the slope, plus a random tilt, any heading.
	var up := terrain.get_normal(xz.x, xz.y).lerp(Vector3.UP, 0.4).normalized()
	up = (up + Vector3(_rng.randfn(), 0, _rng.randfn()) * tilt).normalized()
	var basis := Basis(Vector3.UP, _rng.randf() * TAU)
	var q := Quaternion(Vector3.UP, up)
	basis = Basis(q) * basis
	# Sink it: the lowest ground under the footprint, then bury 15-35 % of its height.
	var aabb := _far[k].get_aabb()
	var lo := INF
	for j in 9:
		var o := Vector2.ZERO if j == 8 else Vector2.from_angle(j * TAU / 8.0) * radius * 0.8
		lo = minf(lo, terrain.get_height(xz.x + o.x, xz.y + o.y))
	var height := aabb.size.y * radius
	var bottom := lo - height * _rng.randf_range(bury.x, bury.y)
	var origin := Vector3(xz.x, bottom - aabb.position.y * radius, xz.y)
	var xf := Transform3D(basis.scaled_local(Vector3.ONE * radius), origin)

	if radius < batch_below:
		var key := Vector3i(int(floor(xz.x / TILE)), int(floor(xz.y / TILE)), k)
		if not _batches.has(key):
			_batches[key] = []
		_batches[key].append(xf)
		_paint_mask(xf, k, Vector3(xz.x, 0, xz.y))
		rocks.append({"pos": Vector3(xz.x, lo, xz.y), "radius": radius})
		return true

	var mi := MeshInstance3D.new()
	mi.mesh = _near[k] if radius > 0.5 else _far[k]
	mi.material_override = _mat
	mi.transform = xf
	add_child(mi)
	if radius > 0.5:
		# Big rocks keep their detail farther out: their facets are metres wide.
		var near := maxf(near_end, radius * 12.0)
		mi.visibility_range_end = near
		mi.visibility_range_end_margin = 4.0
		var lo_mi := MeshInstance3D.new()
		lo_mi.mesh = _far[k]
		lo_mi.material_override = _mat
		lo_mi.transform = xf
		lo_mi.visibility_range_begin = near
		lo_mi.visibility_range_begin_margin = 4.0
		# Far away only the big ones still read (the haze takes the rest).
		lo_mi.visibility_range_end = far_end + radius * 60.0
		lo_mi.visibility_range_end_margin = 20.0
		add_child(lo_mi)
	else:
		mi.visibility_range_end = 60.0 + radius * 120.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if radius > 0.3 \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if radius > 0.4:
		var skey := Vector2i(k, roundi(log(radius) / log(SIZE_STEP)))
		var shape: ConvexPolygonShape3D = _shapes.get(skey)
		if shape == null:
			var pts := PackedVector3Array()
			for v in _hull[k]:
				pts.append(v * radius)
			shape = ConvexPolygonShape3D.new()
			shape.points = pts
			_shapes[skey] = shape
		var col := CollisionShape3D.new()
		col.shape = shape
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.transform = Transform3D(basis, origin)
		body.add_child(col)
		add_child(body)
	_paint_mask(xf, k, Vector3(xz.x, 0, xz.y))
	rocks.append({"pos": Vector3(xz.x, lo, xz.y), "radius": radius})
	return true


## Too close to a rock already placed?
func _crowded(xz: Vector2, radius: float) -> bool:
	var reach := (radius + _max_r) * 0.8
	var c0 := Vector2i(((xz - Vector2(reach, reach)) / CELL).floor())
	var c1 := Vector2i(((xz + Vector2(reach, reach)) / CELL).floor())
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var list = _placed.get(Vector2i(cx, cz))
			if list == null:
				continue
			for p: Vector3 in list:
				if xz.distance_to(Vector2(p.x, p.y)) < (radius + p.z) * 0.8:
					return true
	return false


## The small stones: one MultiMesh per tile and shape, gone beyond ~2 tiles.
func _build_batches() -> void:
	for key: Vector3i in _batches:
		var xfs: Array = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _far[key.z]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Range is measured to the tile's centre: a stone at the far edge of
		# the tile shows from ~90 m, one at the near edge until ~150 m.
		mmi.visibility_range_end = 120.0 + TILE * 0.5
		mmi.visibility_range_end_margin = 20.0
		add_child(mmi)
	_batches.clear()


## Mark where the rock stands out of the ground, so grass does not grow through it.
## The outline comes from the mesh: farthest above-ground point in each direction.
func _paint_mask(xf: Transform3D, k: int, c: Vector3) -> void:
	const BINS := 24
	var ext := PackedFloat32Array()
	ext.resize(BINS)
	for v in _hull[k]:
		var w := xf * v
		if w.y < terrain.get_height(w.x, w.z) + 0.03:
			continue
		var o := Vector2(w.x - c.x, w.z - c.z)
		var b := int(fposmod(o.angle() / TAU * BINS, BINS))
		ext[b] = maxf(ext[b], o.length())
	# Fill bins no vertex fell in from their neighbours.
	for i in BINS:
		if ext[i] == 0.0:
			ext[i] = maxf(ext[(i + BINS - 1) % BINS], ext[(i + 1) % BINS])
	var rmax := 0.0
	for e in ext:
		rmax = maxf(rmax, e)
	if rmax <= 0.0:
		return
	var half := terrain.size_m * 0.5
	var px := float(mask_res)
	var x0 := int(floor((c.x - rmax + half) * px))
	var x1 := int(ceil((c.x + rmax + half) * px))
	var z0 := int(floor((c.z - rmax + half) * px))
	var z1 := int(ceil((c.z + rmax + half) * px))
	var side := _mask.get_width()
	for iz in range(maxi(z0, 0), mini(z1, side - 1) + 1):
		for ix in range(maxi(x0, 0), mini(x1, side - 1) + 1):
			var o := Vector2((ix + 0.5) / px - half - c.x, (iz + 0.5) / px - half - c.z)
			var f := fposmod(o.angle() / TAU * BINS, BINS)
			var i0 := int(f) % BINS
			var r := lerpf(ext[i0], ext[(i0 + 1) % BINS], f - floor(f))
			# Grass grows right up to the stone: clear only well inside the outline.
			var v := 1.0 - smoothstep(r * 0.72, r * 0.92, o.length())
			if v > 0.0:
				var old := _mask.get_pixel(ix, iz).r
				_mask.set_pixel(ix, iz, Color(maxf(old, v), 0, 0))
