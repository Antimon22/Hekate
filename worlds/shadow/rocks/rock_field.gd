class_name RockField
extends Node3D
## Boulders and stones lying in the field, mossy on top and on the shaded side.
## A handful of shapes (RockMesh) are built once at two detail levels; each rock
## is one of them at its own size and turn, sunk into the ground and tilted with
## the slope. Outcrops are a big boulder with smaller ones around it; loose
## stones are scattered between. Erratics are lone giants the ice left behind:
## much bigger, sitting high on the ground at an odd lean, with a few chips split
## off at their foot. A cover mask (global fx_rock_mask) stops grass
## and plants growing through them; bigger rocks are solid.

@export var terrain: Terrain
@export var rock_seed := 4242
@export var shape_count := 10
@export var outcrops := 240
@export var loose_stones := 880
@export var erratics := 30
@export var erratic_size := Vector2(5.5, 10.0) ## radius range (m)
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
var _placed: Array[Vector4] = [] # xz centre, radius, (unused)
var rocks: Array[Dictionary] = [] # for tests: {"pos", "radius"}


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
		for p in _placed:
			if p.z > 4.9 and c.distance_to(Vector2(p.x, p.y)) < 70.0:
				lonely = false
				break
		if lonely and _erratic(Vector3(c.x, 0, c.y), _rng.randf_range(erratic_size.x, erratic_size.y)):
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
		if _outcrop(Vector3(c.x, 0, c.y), _rng.randf_range(1.8, 4.5)):
			made += 1
	for i in loose_stones:
		var c := _random_spot()
		var r := lerpf(0.25, 1.4, pow(_rng.randf(), 2.0))
		_rock(Vector3(c.x, 0, c.y), r, 0.35)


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
	for i in _rng.randi_range(1, 4):
		var a := _rng.randf() * TAU
		var r := size * _rng.randf_range(0.08, 0.22)
		var d := size * _rng.randf_range(0.95, 1.2) + r
		_rock(c + Vector3(cos(a), 0, sin(a)) * d, r, 0.5)
	return true


## One rock of the given radius (m) at x/z; tilt in radians at most; bury is the
## range of its height sunk below the lowest ground under it.
func _rock(at: Vector3, radius: float, tilt: float, bury := Vector2(0.1, 0.25)) -> bool:
	var xz := Vector2(at.x, at.z)
	if xz.distance_to(Vector2(start.x, start.z)) < radius + 3.0:
		return false
	if path and path.distance(xz.x, xz.y) < radius + 1.5:
		return false # keep the footpath clear
	if terrain.get_height(xz.x, xz.y) < terrain.water_level + 0.3:
		return false # not under the lake
	for p in _placed:
		if xz.distance_to(Vector2(p.x, p.y)) < (radius + p.z) * 0.8:
			return false
	_placed.append(Vector4(xz.x, xz.y, radius, 0))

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
		var pts := PackedVector3Array()
		for v in _hull[k]:
			pts.append(v * radius)
		var shape := ConvexPolygonShape3D.new()
		shape.points = pts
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
