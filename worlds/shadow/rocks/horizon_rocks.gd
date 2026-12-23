class_name HorizonRocks
extends Node3D
## Boulders, outcrops and erratics out on the hills and the mountain flanks
## beyond the field (Horizon), like the field's RockField: the same shapes
## (RockMesh) and stone shader, a big boulder with smaller ones leaning round
## it, loose stones between, lone giants the ice left behind. Thousands of
## them, so they are drawn in batches: one MultiMesh per tile and shape, a
## detailed one near and a simple one far. The bigger ones are solid.
## Fewer the further out (the haze hides them there) and few on steep slopes.

@export var rock_seed := 7171
@export var shape_count := 6
@export var outcrops := 2200
@export var outcrop_size := Vector2(1.6, 6.0) ## radius range (m) of the main boulder
@export var erratics := 220
@export var erratic_size := Vector2(5.0, 14.0)
@export var loose_stones := 5000
@export var reach := 3900.0 ## out to this distance from the middle (m)
@export var tile := 400.0 ## batch tile (m)
@export var near_range := 380.0 ## detailed meshes to here (from the tile's middle)
@export var far_range := 3200.0
@export var solid_above := 0.45 ## rocks bigger than this (radius, m) are solid

var horizon: Horizon
var field_half := 1536.0 ## the field's own rocks stay inside this square
var keep_clear := Vector3.INF ## x, z, radius: no rocks here (the tower)

var _rng := RandomNumberGenerator.new()
var _near: Array[ArrayMesh] = []
var _far: Array[ArrayMesh] = []
var _hull: Array[PackedVector3Array] = []
var _mat: ShaderMaterial
var _batches := {} ## Vector3i(tile x, tile z, shape) -> Array of [Transform3D, ground y]
var _placed := {} ## Vector2i cell -> Array of Vector3(x, z, radius)
var _max_r := 0.0
var _body: StaticBody3D
var _shapes := {}
var count := 0
var _space: PhysicsDirectSpaceState3D
var _ray: PhysicsRayQueryParameters3D
const CELL := 24.0
const SIZE_STEP := 1.05


func _ready() -> void:
	_rng.seed = rock_seed # the same solid rocks in the same places in every game (co-op)
	_scatter.call_deferred()


## After the first physics frame (the hills' collision is in place by then:
## the rocks are set on it with rays, which follow the ground mesh exactly).
func _scatter() -> void:
	await get_tree().physics_frame
	var t0 := Time.get_ticks_msec()
	_space = get_world_3d().direct_space_state
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = 1
	_ray.collide_with_areas = false
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://worlds/shadow/rocks/rock.gdshader")
	_mat.set_shader_parameter("custom_ground", true)
	if FX.moon_light:
		var to_moon := FX.moon_light.global_basis.z
		var away := Vector3(-to_moon.x, 0.0, -to_moon.z).normalized()
		_mat.set_shader_parameter("damp_dir", (away + Vector3.DOWN * 0.15).normalized())
	for i in shape_count:
		var s := RockMesh.shape(rock_seed * 13 + i)
		_near.append(RockMesh.build(s, 3))
		var far := RockMesh.build(s, 2)
		_far.append(far)
		_hull.append(far.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	_body = StaticBody3D.new()
	_body.name = "Solid"
	_body.collision_layer = 1
	_body.collision_mask = 0
	for i in erratics * 4:
		if i >= erratics * 4 or _erratic_count >= erratics:
			break
		var p := _spot(0.85)
		if p != Vector2.INF:
			_erratic(p, lerpf(erratic_size.x, erratic_size.y, pow(_rng.randf(), 2.0)))
	for i in outcrops * 3:
		if _outcrop_count >= outcrops:
			break
		var p := _spot(0.75)
		if p != Vector2.INF:
			_outcrop(p, lerpf(outcrop_size.x, outcrop_size.y, pow(_rng.randf(), 2.5)))
	for i in loose_stones * 2:
		var p := _spot(0.7)
		if p != Vector2.INF:
			_rock(p, _rng.randf_range(0.15, 0.6) * (1.0 + 1.5 * pow(_rng.randf(), 4.0)), 0.4)
		if count >= outcrops * 4 + loose_stones:
			break
	_build_batches()
	add_child(_body) # all its shapes at once (Jolt rebuilds a body on every added shape)
	print("HorizonRocks: %d placed in %d ms" % [count, Time.get_ticks_msec() - t0])


var _erratic_count := 0
var _outcrop_count := 0


## A random place out on the hills: denser near the field, none on cliffs
## (`flat`: smallest normal.y), none in the field or round the tower.
## Vector2.INF = try again.
func _spot(flat: float) -> Vector2:
	var r0 := field_half
	var r := sqrt(_rng.randf_range(r0 * r0, reach * reach))
	if _rng.randf() > lerpf(1.0, 0.3, (r - r0) / (reach - r0)):
		return Vector2.INF
	var p := Vector2.from_angle(_rng.randf() * TAU) * r
	if maxf(absf(p.x), absf(p.y)) < field_half + 6.0:
		return Vector2.INF
	if keep_clear != Vector3.INF and p.distance_to(Vector2(keep_clear.x, keep_clear.y)) < keep_clear.z:
		return Vector2.INF
	if _normal(p).y < flat:
		return Vector2.INF
	return p


## The ground straight below x, z: {} where there is none.
func _hit(x: float, z: float) -> Dictionary:
	_ray.from = Vector3(x, 4000.0, z)
	_ray.to = Vector3(x, -500.0, z)
	return _space.intersect_ray(_ray)


func _normal(p: Vector2) -> Vector3:
	var h := _hit(p.x, p.y)
	return h.normal if _on_hills(h) else Vector3.ZERO


func _y(x: float, z: float) -> float:
	var h := _hit(x, z)
	return (h.position as Vector3).y if _on_hills(h) else -500.0


func _on_hills(h: Dictionary) -> bool:
	return not h.is_empty() and h.collider is Node and horizon.is_ancestor_of(h.collider)


func _outcrop(c: Vector2, size: float) -> void:
	if not _rock(c, size, 0.12):
		return
	_outcrop_count += 1
	for i in _rng.randi_range(2, 6):
		var a := _rng.randf() * TAU
		var r := size * _rng.randf_range(0.2, 0.6)
		var d := size * _rng.randf_range(0.9, 1.5) + r
		_rock(c + Vector2.from_angle(a) * d, r, 0.25)


func _erratic(c: Vector2, size: float) -> void:
	if not _rock(c, size, 0.3, Vector2(0.05, 0.12)):
		return
	_erratic_count += 1
	for i in _rng.randi_range(1, 4):
		var a := _rng.randf() * TAU
		var r := size * _rng.randf_range(0.08, 0.22)
		var d := size * _rng.randf_range(0.95, 1.2) + r
		_rock(c + Vector2.from_angle(a) * d, r, 0.5)


## One rock: sunk into the lowest ground under it, leaning with the slope.
func _rock(xz: Vector2, radius: float, tilt: float, bury := Vector2(0.15, 0.3)) -> bool:
	if radius > solid_above: # size steps: those of one shape and size share a hull
		radius = pow(SIZE_STEP, roundf(log(radius) / log(SIZE_STEP)))
	if maxf(absf(xz.x), absf(xz.y)) < field_half + 3.0:
		return false
	if keep_clear != Vector3.INF and xz.distance_to(Vector2(keep_clear.x, keep_clear.y)) < keep_clear.z:
		return false
	if _crowded(xz, radius):
		return false
	var cell := Vector2i((xz / CELL).floor())
	if not _placed.has(cell):
		_placed[cell] = []
	_placed[cell].append(Vector3(xz.x, xz.y, radius))
	_max_r = maxf(_max_r, radius)
	var k := _rng.randi() % shape_count
	var up := _normal(xz).lerp(Vector3.UP, 0.4).normalized()
	up = (up + Vector3(_rng.randfn(), 0, _rng.randfn()) * tilt).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, _rng.randf() * TAU)
	var aabb := _far[k].get_aabb()
	var lo := INF
	var sum := 0.0
	for j in 9:
		var o := Vector2.ZERO if j == 8 else Vector2.from_angle(j * TAU / 8.0) * radius * 0.8
		var g := _y(xz.x + o.x, xz.y + o.y)
		lo = minf(lo, g)
		sum += g
	if lo < -400.0:
		return false # off the hills (or on the tower)
	var height := aabb.size.y * radius
	var bottom := lo - height * _rng.randf_range(bury.x, bury.y) - 0.1
	var origin := Vector3(xz.x, bottom - aabb.position.y * radius, xz.y)
	var key := Vector3i(int(floor(xz.x / tile)), int(floor(xz.y / tile)), k)
	if not _batches.has(key):
		_batches[key] = []
	_batches[key].append([Transform3D(basis.scaled_local(Vector3.ONE * radius), origin), sum / 9.0])
	if radius > solid_above:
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
		col.transform = Transform3D(basis, origin)
		_body.add_child(col)
	count += 1
	return true


func _crowded(xz: Vector2, radius: float) -> bool:
	var r := (radius + _max_r) * 0.8
	var c0 := Vector2i(((xz - Vector2(r, r)) / CELL).floor())
	var c1 := Vector2i(((xz + Vector2(r, r)) / CELL).floor())
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var list = _placed.get(Vector2i(cx, cz))
			if list == null:
				continue
			for p: Vector3 in list:
				if xz.distance_to(Vector2(p.x, p.y)) < (radius + p.z) * 0.8:
					return true
	return false


## Per tile and shape: a detailed batch near, a simple one beyond. Each
## instance carries the ground height under it (for the moss and dirt at its foot).
func _build_batches() -> void:
	for key: Vector3i in _batches:
		var list: Array = _batches[key]
		var centre := Vector3((key.x + 0.5) * tile, 0.0, (key.y + 0.5) * tile)
		centre.y = maxf(_y(centre.x, centre.z), 0.0)
		for lod in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = _near[key.z] if lod == 0 else _far[key.z]
			mm.instance_count = list.size()
			for i in list.size():
				var xf: Transform3D = list[i][0]
				xf.origin -= centre
				mm.set_instance_transform(i, xf)
				mm.set_instance_custom_data(i, Color(list[i][1], 0.0, 0.0, 0.0))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = _mat
			mmi.position = centre
			if lod == 0:
				mmi.visibility_range_end = near_range
				mmi.visibility_range_end_margin = 30.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			else:
				mmi.visibility_range_begin = near_range
				mmi.visibility_range_begin_margin = 30.0
				mmi.visibility_range_end = far_range
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
	_batches.clear()
