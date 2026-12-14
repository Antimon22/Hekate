class_name StoneTower
extends Node3D
## A round stone tower (the lobby's), built in code round its own origin:
## on top a paved floor (y = 0) ringed by twelve mossy stone arches with a
## low wall, coping and a leaded glass roof; in the middle a wide hole looks
## down through BASEMENTS storeys, each floor's rim carried by a ring of
## arches on the floor beneath. Outside a facade of blind arches with a
## cornice per storey, and the ornament (tower_ornament.gd): turrets,
## buttresses with gargoyles, statues, urns, optionally a second tower with
## bridges. Torches flicker on its pillars. Collision on everything you can
## stand on; an invisible wall round the hole. Any world may use it.

const RADIUS := 18.0
const DOOR_RING := 15.8
## The arcade of the ground floor stands on the outer wall.
const ARCH_RING := RADIUS - 0.55
const SLAB := 0.6 ## thickness of each floor
const STOREY := 6.0 ## from one floor's top to the next one's
const BASEMENTS := 21 ## storeys below the ground floor
const HOLE := 9.5 ## the hole in the ground floor
const NARROW := 0.35 ## each storey's hole this much narrower than the one above
const GALLERY := 3.0 ## behind each ring of arches, a gallery this deep
## The facade's arcade stands on this ring; the tower's wall comes out to the
## middle of its arches and pillars, so they are half sunk into it.
const FACADE_RING := RADIUS + 0.45
const FACADE_WALL := RADIUS + 0.3
const FLOOR_SHADER := preload("res://shared/tower/tower_floor.gdshader")
const ROCK_SHADER := preload("res://shared/tower/tower_rock.gdshader")
## Paving stones with moss (Poly Haven "Mossy Cobblestone", CC0).
const PAVING_ALBEDO := preload("res://shared/tower/textures/mossy_cobblestone_diff_2k.jpg")
const PAVING_NORMAL := preload("res://shared/tower/textures/mossy_cobblestone_nor_gl_2k.jpg")
const PAVING_ARM := preload("res://shared/tower/textures/mossy_cobblestone_arm_2k.jpg")
## On the ground floor's arches: the spandrels walled up flat to ROOF_WALL,
## a low wall and a row of coping stones on that, up to ROOF_BASE, where the
## leaded glass roof starts; it rises ROOF_RISE to its crown.
const ROOF_WALL := 8.6
const ROOF_BASE := 9.8
const ROOF_RISE := 5.5
const LEAD_SHADER := preload("res://shared/tower/tower_roof_lead.gdshader")
const GLASS_SHADER := preload("res://shared/tower/tower_roof_glass.gdshader")
const FIRE := Color(1.0, 0.55, 0.22)

## Torches fade out (lights) and vanish (flames) beyond this distance; 0 = never.
@export var fade_distance := 0.0
## The second, lower tower and its bridges (behind +Z).
@export var twin := true
## Where the second tower stands, degrees round the main one (0 = behind,
## +Z; 90 = to the side, +X). Its bridges turn with it.
@export var twin_angle := 0.0
## Urns on the parapet, at these angles (degrees, 0 = -Z): not in front of doors.
@export var urn_angles: Array[float] = [30.0, 60.0, 120.0, 150.0, 180.0, 210.0, 240.0, 300.0, 330.0]
## A plinth under the foot of this many storeys (0 = none), built like the
## facade: each storey plinth_growth times as big as the one above. The
## first stands almost flush with the tower's wall; below they widen slowly
## at first and ever faster (plinth_curve: metres of depth over which the
## widening grows e-fold), out to plinth_upper_radius; the lowest storey
## reaches out to plinth_radius, and round its wide level top runs a
## crenellated wall with round towers, like a castle. The second tower and
## the pier reach down onto it.
@export var plinth_storeys := 0
@export var plinth_growth := 1.12
@export var plinth_upper_radius := 45.0
@export var plinth_curve := 90.0
@export var plinth_radius := 60.0
## The stone on the outside (facade, buttresses, turrets, second tower,
## bridges, plinth) this much darker or lighter; the top stays as it is.
@export var outer_tint := 1.0
## How far the second tower stands from the main one's axis.
@export var twin_dist := 58.0
## A way up through the tower (needs a plinth of two storeys or more, and
## the twin): the lowest plinth storey is a hall of pillars (a slot in its
## floor for a tunnel from below, hall_slot()); in the second tower a
## spiral stair from the hall up to its roof; over the top bridge a door
## into the main tower, and inside its wall a spiral ramp up to the lobby,
## coming out behind the start (angle 180°).
@export var way := false
## The tunnel coming up into the hall runs round the axis at this radius.
@export var way_tunnel_r := 50.0

const WAY := preload("res://shared/tower/tower_way.gd")
const WAY_BRIDGE_STOREY := 7 ## the top bridge (tower_ornament BRIDGES[0], TWIN_LOWER)
const WAY_RAMP := Vector2(13.0, 16.8) ## the spiral ramp in the main tower's wall
const WAY_TWIN_STAIR := Vector2(2.4, 9.5) ## newel and inner wall of the second tower
const WAY_SLOT_LOBBY := 34.0 ## degrees of the opening at the top of the ramp
const WAY_SLOT_TWIN := 85.0
const WAY_TWIN_EXIT := 300.0 ## degrees (second tower's own, 0 = toward the main tower)

var _torches: Array[OmniLight3D] = []
## Torches and flames are placed through this (the turned second tower).
var build_xf := Transform3D.IDENTITY
var _t := 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var mat := _rock()
	_build_floors()
	_parapet()
	# the ground floor: tall arches on the outer wall, a torch on every pillar
	_arcade(ARCH_RING, 0.0, 12, 3.2, 0.9, 0.72, 15, ROOF_WALL, 1, 2.35, -1.0, mat, rng)
	_crown(mat, rng)
	_collision_ring(HOLE, 64, 3.0, 0.4, "HoleWall") # invisible: nobody falls in
	_rubble(0.0, RADIUS - 1.6, RADIUS - 0.8, 8, mat, rng)
	# below: under each hole's rim, a ring of arches carrying it
	for k in range(1, BASEMENTS + 1):
		var ring := _hole(k - 1) + 0.4
		var count := maxi(8, int(round(TAU * ring / 3.1 / 2.0)) * 2) # arches about 3 m apart
		_arcade(ring, -STOREY * k, count, 3.4, 0.8, 0.5, 11, STOREY - SLAB, 2, 2.0, -1.0, mat, rng)
		_rubble(-STOREY * k, ring + 0.8, _outer(k) - 0.4, 4, mat, rng)
	# moonlight pooling at the bottom
	var pool := OmniLight3D.new()
	pool.light_color = Color(0.55, 0.65, 1.0)
	pool.light_energy = 0.7
	pool.omni_range = 10.0
	pool.position = Vector3(0.0, -BASEMENTS * STOREY + 3.5, 0.0)
	add_child(pool)
	_facade(rng)
	_wall_collision()
	if plinth_storeys > 0:
		_plinth(rng)
	if way:
		_way_main(rng)
	# turrets, buttresses, gargoyles, statues, urns
	var orn := preload("res://shared/tower/tower_ornament.gd").new()
	orn.name = "Ornament"
	orn.tower = self
	add_child(orn)
	# the second tower and its bridges, turned to twin_angle
	if twin:
		var tw := preload("res://shared/tower/tower_ornament.gd").new()
		tw.name = "Twin"
		tw.tower = self
		tw.twin_only = true
		tw.rotation.y = deg_to_rad(twin_angle)
		build_xf = tw.transform
		add_child(tw)
		build_xf = Transform3D.IDENTITY


## Horizontal direction for an angle around the tower (0 = -Z).
static func _dir(a: float) -> Vector3:
	return Vector3(sin(a), 0.0, -cos(a))


func _process(delta: float) -> void:
	_t += delta
	for i in _torches.size():
		var l := _torches[i]
		var f := 0.82 + 0.1 * sin(_t * 9.0 + i * 1.7) + 0.08 * sin(_t * 23.0 + i * 4.1)
		l.light_energy = l.get_meta("base") * f


## The outer wall from the bottom up to the floor: a ring of boxes, so birds
## do not fly into it between the pillars of the facade.
func _wall_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Wall"
	add_child(body)
	var bottom := -BASEMENTS * STOREY - SLAB
	var n := 48
	var door := -1 # the box where the top bridge's doorway is, split round it
	if way:
		door = posmod(int(round(way_bridge_angle() / TAU * n)), n)
	var y_door := -STOREY * WAY_BRIDGE_STOREY
	for i in n:
		var a := TAU * i / n
		var spans: Array[Vector2] = [Vector2(bottom, 0.0)]
		if i == door:
			spans = [Vector2(bottom, y_door), Vector2(y_door + 3.6, 0.0)]
		for sp in spans:
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(TAU * FACADE_WALL / n + 0.1, sp.y - sp.x, 1.0)
			cs.shape = box
			cs.position = _dir(a) * (FACADE_WALL - 0.5) + Vector3.UP * (sp.x + sp.y) * 0.5
			cs.rotation.y = -a
			body.add_child(cs)


## Weathered stone with moss on what faces up (tower_rock.gdshader).
func _rock(tint := 1.0, moss := 1.0, grain := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ROCK_SHADER
	m.set_shader_parameter("stone_a", Color(0.40, 0.39, 0.37) * tint)
	m.set_shader_parameter("stone_b", Color(0.27, 0.27, 0.29) * tint)
	m.set_shader_parameter("moss_amount", moss)
	m.set_shader_parameter("grain_scale", grain)
	return m


## The stone of the outside: like _rock, darkened by outer_tint, a little
## less moss the darker it is.
func outer_rock(tint := 1.0, moss := 1.0, grain := 1.0) -> ShaderMaterial:
	return _rock(tint * outer_tint, moss * lerpf(0.6, 1.0, clampf(outer_tint, 0.0, 1.0)), grain)


## Paving (tower_floor.gdshader); the radii place its wear, moss and dark rim.
func _flagstones(hole: float, ring_a: float, ring_b: float, outer: float, moss := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FLOOR_SHADER
	m.set_shader_parameter("tex_albedo", PAVING_ALBEDO)
	m.set_shader_parameter("tex_normal", PAVING_NORMAL)
	m.set_shader_parameter("tex_arm", PAVING_ARM)
	m.set_shader_parameter("hole_radius", hole)
	m.set_shader_parameter("ring_a", ring_a)
	m.set_shader_parameter("ring_b", ring_b)
	m.set_shader_parameter("outer_radius", outer)
	m.set_shader_parameter("moss_amount", moss)
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_floors() -> void:
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outside := SurfaceTool.new()
	outside.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom := -BASEMENTS * STOREY - SLAB
	for k in BASEMENTS + 1:
		var hole := _hole(k)
		var outer := _outer(k)
		var y := -STOREY * k
		var mat: ShaderMaterial
		if k == 0:
			mat = _flagstones(hole, DOOR_RING - 2.5, DOOR_RING, outer - 0.45)
		elif k < BASEMENTS:
			mat = _flagstones(hole, _hole(k - 1), _hole(k - 1) + 1.5, outer, 1.6)
		else:
			mat = _flagstones(1.2, 2.0, _hole(k - 1), outer, 1.8)
		if k == 0 and way: # the lobby floor, open where the ramp comes up
			_mesh(_lobby_floor()[0], mat, Vector3.ZERO)
		else:
			_mesh(_ring_slab(hole, outer, y), mat, Vector3.ZERO)
		# the wall closing the gallery round this storey (up to the floor above),
		# or, on top, the island's outer cliff down to the rock below
		if k == 0:
			var gap := Vector4.ZERO
			if way: # the doorway where the top bridge comes in
				var a := way_bridge_angle()
				var y_door := -STOREY * WAY_BRIDGE_STOREY
				gap = Vector4(a - deg_to_rad(5.0), a + deg_to_rad(5.0), y_door, y_door + 3.6)
			_tube(outside, FACADE_WALL, bottom, 0.0, 1.0, gap)
		else:
			_tube(walls, outer, y, y + STOREY - SLAB, -1.0)
	_mesh(walls.commit(), _rock(0.75, 0.8), Vector3.ZERO)
	_mesh(outside.commit(), outer_rock(0.75, 0.8), Vector3.ZERO)
	var body := StaticBody3D.new()
	body.name = "Floor"
	add_child(body)
	var cs := CollisionShape3D.new()
	var top := ConcavePolygonShape3D.new()
	top.set_faces(_ring_slab(HOLE, RADIUS, 0.0).get_faces())
	cs.shape = _lobby_floor()[1] if way else top
	body.add_child(cs)
	# The rock it was cut from, tapering into the dark below (not on a plinth).
	if plinth_storeys <= 0:
		var under := CylinderMesh.new()
		under.top_radius = FACADE_WALL
		under.bottom_radius = 3.5
		under.height = 10.0
		under.radial_segments = 64
		under.rings = 6
		_mesh(under, outer_rock(0.6, 0.5, 0.35), Vector3(0.0, bottom - 5.0, 0.0))
	# Inlaid ring, faintly glowing: the circle of the doors.
	var inlay := StandardMaterial3D.new()
	inlay.albedo_color = Color(0.1, 0.12, 0.16)
	inlay.emission_enabled = true
	inlay.emission = Color(0.35, 0.5, 0.9)
	inlay.emission_energy_multiplier = 0.6
	var ring := TorusMesh.new()
	ring.inner_radius = DOOR_RING - 0.06
	ring.outer_radius = DOOR_RING + 0.06
	ring.rings = 192
	var mi := _mesh(ring, inlay, Vector3(0.0, -0.02, 0.0))
	mi.scale = Vector3(1.0, 0.25, 1.0)


## The hole in storey k (0 = ground floor); the lowest floor has none.
static func _hole(k: int) -> float:
	return 0.0 if k >= BASEMENTS else HOLE - NARROW * k


## How far storey k's floor reaches: the island's edge on top; below, the
## gallery wall behind the arches that carry the rim above.
static func _outer(k: int) -> float:
	return RADIUS if k == 0 else _hole(k - 1) + GALLERY


## The tower's sheer outer wall: a blind arcade on every storey, the arches
## in the same stone as the arches on top, with a cornice at each floor.
func _facade(rng: RandomNumberGenerator) -> void:
	var mat := outer_rock(0.9, 0.9)
	var ledge := outer_rock(0.85, 1.3)
	for k in BASEMENTS + 1:
		_mesh(_ring_slab(RADIUS, RADIUS + 1.3, -STOREY * k, 0.32), ledge, Vector3.ZERO)
	for k in range(1, BASEMENTS + 1):
		# torches: every 4th pillar up top, sparser further down
		_arcade(FACADE_RING, -STOREY * k, 24, 2.9, 0.9, 0.6, 13, STOREY, 4 if k <= 7 else 8, 2.2, 1.0, mat, rng)


## A floor slab shaped like a ring (a disc if hole is 0), top at height y.
func _ring_slab(hole: float, outer: float, y: float, thick := SLAB) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 160
	var up := Vector3.UP * y
	var dn := Vector3.UP * (y - thick)
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var am := (a0 + a1) * 0.5
		var i0 := _dir(a0) * hole
		var i1 := _dir(a1) * hole
		var o0 := _dir(a0) * outer
		var o1 := _dir(a1) * outer
		_quad(st, i0 + up, o0 + up, o1 + up, i1 + up, Vector3.UP)
		_quad(st, i0 + dn, o0 + dn, o1 + dn, i1 + dn, Vector3.DOWN)
		if hole > 0.0:
			_quad(st, i0 + up, i1 + up, i1 + dn, i0 + dn, -_dir(am))
	return st.commit()


## A round wall at radius r from y0 to y1, facing outwards (side 1) or in (-1).
func _tube(st: SurfaceTool, r: float, y0: float, y1: float, side: float, gap := Vector4.ZERO) -> void:
	var segs := 128
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var n := _dir((a0 + a1) * 0.5) * side
		var spans: Array[Vector2] = [Vector2(y0, y1)]
		# gap: (a0, a1, y0, y1), an opening left out of the segments it touches
		if gap != Vector4.ZERO and absf(angle_difference((a0 + a1) * 0.5, (gap.x + gap.y) * 0.5)) \
				< (gap.y - gap.x) * 0.5 + TAU / segs * 0.5:
			spans = [Vector2(y0, gap.z), Vector2(gap.w, y1)]
		for sp in spans:
			_quad(st, _dir(a0) * r + Vector3.UP * sp.x, _dir(a1) * r + Vector3.UP * sp.x,
				_dir(a1) * r + Vector3.UP * sp.y, _dir(a0) * r + Vector3.UP * sp.y, n)


## A low wall round the outer edge, solid, so nobody walks off into the void.
func _parapet() -> void:
	var wall := TorusMesh.new()
	wall.inner_radius = RADIUS - 0.45
	wall.outer_radius = RADIUS
	wall.rings = 160
	var mi := _mesh(wall, _rock(0.85, 1.2), Vector3(0.0, 0.2, 0.0))
	mi.scale = Vector3(1.0, 2.2, 1.0)
	_collision_ring(RADIUS - 0.22, 72, 1.4, 0.5)


## A ring of box colliders (radius r, n boxes, height h, thickness t) on the floor.
func _collision_ring(r: float, n: int, h: float, t: float, body_name := "Ring") -> void:
	var body := StaticBody3D.new()
	body.name = body_name
	add_child(body)
	for i in n:
		var a := TAU * i / n
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(TAU * r / n + 0.1, h, t)
		cs.shape = box
		cs.position = _dir(a) * r + Vector3.UP * h * 0.5
		cs.rotation.y = -a
		body.add_child(cs)


## A ring of round stone arches on pillars, at radius ring and height y0.
## Pillars sit between the arches; the arches are centred on angles
## 0, 1/count, ... of a turn (so one frames the Shadow door). fill > 0 walls
## up the spandrels to that height above y0 (where a floor rests on them).
## Torches on every torch_every-th pillar, on the side facing torch_side
## (1 = outwards, -1 = towards the middle). The ring stands round `center`;
## all its stones go into one mesh.
func _arcade(ring: float, y0: float, count: int, pillar_h: float, pillar_w: float, depth: float, stones: int,
		fill: float, torch_every: int, torch_h: float, torch_side: float, mat: Material, rng: RandomNumberGenerator,
		center := Vector3.ZERO, collide := true, parent: Node = self) -> void:
	var body: StaticBody3D = null
	if collide:
		body = StaticBody3D.new()
		body.name = "Arcade"
		body.position = center
		parent.add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var chord := 2.0 * ring * sin(PI / count)
	var spring := pillar_h + 0.25 # top of the impost block
	var r_in := (chord - pillar_w) * 0.5
	var arch_meshes: Array[ArrayMesh] = [] # a few variants, taken in turn
	for v in 3:
		arch_meshes.append(_arch_mesh(r_in, depth, 0.8, stones, rng, fill - spring))
	for i in count:
		# a pillar between two arches: plinth, drums, impost
		var a := TAU * (i + 0.5) / count
		var dir := _dir(a)
		var along := Vector3(cos(a), 0.0, sin(a))
		var foot := dir * ring + Vector3.UP * y0
		_stone(st, foot + Vector3.UP * 0.175, along, Vector3(pillar_w + 0.3, 0.35, 1.05), rng)
		var y := 0.35
		var n := int(round((pillar_h - 0.35) / 0.72))
		var bh := (pillar_h - 0.35) / n
		for k in n:
			var j := Vector3(rng.randf_range(-0.03, 0.03), 0.0, rng.randf_range(-0.03, 0.03))
			_stone(st, foot + j + Vector3.UP * (y + bh * 0.5), along.rotated(Vector3.UP, rng.randf_range(-0.03, 0.03)),
				Vector3(pillar_w * rng.randf_range(0.97, 1.03), bh - 0.015, 0.8 * rng.randf_range(0.97, 1.03)), rng)
			y += bh
		_stone(st, foot + Vector3.UP * (pillar_h + 0.125), along, Vector3(pillar_w + 0.25, 0.25, 1.0), rng)
		if body:
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(pillar_w + 0.3, spring, 1.05)
			cs.shape = box
			cs.position = foot + Vector3.UP * spring * 0.5
			cs.rotation.y = -a
			body.add_child(cs)
		if torch_every > 0 and i % torch_every == 0:
			_sconce(center + dir * (ring + 0.62 * torch_side) + Vector3.UP * (y0 + torch_h), dir * torch_side, 0.9)
		# the arch over the gap to the next pillar
		var m := TAU * (i + 1) / count
		st.append_from(arch_meshes[i % 3], 0, Transform3D(Basis(Vector3.UP, -m),
			_dir(m) * ring * cos(PI / count) + Vector3.UP * (y0 + spring)))
	_mesh(st.commit(), mat, center, parent)


## On the ground floor's arches (already walled up flat): two courses of cut
## stone and a row of coping stones jutting out, then the glass roof.
func _crown(mat: Material, rng: RandomNumberGenerator) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := PI / 12.0
	var course := (ROOF_BASE - 0.3 - ROOF_WALL) * 0.5
	for i in 12:
		var m := TAU * i / 12.0
		var c0 := _dir(m - half) * ARCH_RING
		var c1 := _dir(m + half) * ARCH_RING
		_ashlar(st, c0, c1, ROOF_WALL, course, 0.8, Vector2(0.5, 1.0), rng)
		_ashlar(st, c0, c1, ROOF_WALL + course, course, 0.8, Vector2(0.5, 1.0), rng)
		_ashlar(st, c0, c1, ROOF_BASE - 0.3, 0.3, 1.15, Vector2(0.7, 1.1), rng)
	_mesh(st.commit(), mat, Vector3.ZERO)
	_glass_roof()


## One course of cut stones along a straight wall from a to b (plan), at height y.
func _ashlar(st: SurfaceTool, a: Vector3, b: Vector3, y: float, h: float, depth: float,
		len_range: Vector2, rng: RandomNumberGenerator) -> void:
	var along := (b - a).normalized()
	var ext := depth * 0.5 * tan(PI / 12.0) + 0.04 # close the corners over the pillars
	var start := a - along * ext
	var total := a.distance_to(b) + 2.0 * ext
	var x := 0.0
	var l := rng.randf_range(0.3, len_range.y) # the first one staggers the joints
	while x < total - 0.01:
		if x + l > total - len_range.x * 0.5:
			l = total - x
		var c := start + along * (x + l * 0.5) + Vector3.UP * (y + h * 0.5)
		_stone(st, c, along, Vector3(l - 0.025, h - 0.02, depth + rng.randf_range(-0.03, 0.03)), rng)
		x += l
		l = rng.randf_range(len_range.x, len_range.y)


## A box of stone (its own vertex colour), long side along `along`.
func _stone(st: SurfaceTool, c: Vector3, along: Vector3, size: Vector3, rng: RandomNumberGenerator) -> void:
	var ax := along * size.x * 0.5
	var ay := Vector3.UP * size.y * 0.5
	var az := along.cross(Vector3.UP) * size.z * 0.5
	st.set_color(Color(rng.randf(), 0.0, 0.0))
	for f in [[ax, ay, az], [-ax, ay, az], [ay, ax, az], [-ay, ax, az], [az, ax, ay], [-az, ax, ay]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		_quad(st, c + n - u - v, c + n + u - v, c + n + u + v, c + n - u + v, n.normalized())


## The roof's height over a point of the floor plan: a twelve-sided vault,
## flat at the coping, rising to the crown.
static func _roof_y(p: Vector3) -> float:
	var a := atan2(p.x, -p.z)
	var k := roundf(a / (TAU / 12.0))
	var s := minf(Vector2(p.x, p.z).dot(Vector2(sin(k * TAU / 12.0), -cos(k * TAU / 12.0)))
		/ (ARCH_RING * cos(PI / 12.0)), 1.0)
	return ROOF_BASE + ROOF_RISE * (1.0 - s * s)


static func _roof_at(p: Vector3) -> Vector3:
	return Vector3(p.x, _roof_y(p), p.z)


static func _roof_n(p: Vector3) -> Vector3:
	var e := 0.05
	var dx := _roof_y(p + Vector3(e, 0, 0)) - _roof_y(p - Vector3(e, 0, 0))
	var dz := _roof_y(p + Vector3(0, 0, e)) - _roof_y(p - Vector3(0, 0, e))
	return Vector3(-dx / (2.0 * e), 1.0, -dz / (2.0 * e)).normalized()


## The leaded glass roof: clear panes (tower_roof_glass.gdshader) held by
## lead cames in a flower (tower_roof_lead.gdshader, which casts the moon's
## shadows), on iron ribs over the pillars and two iron rings.
func _glass_roof() -> void:
	var apothem := ARCH_RING * cos(PI / 12.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ns := 32
	var nu := 12
	for i in 12:
		var m := TAU * i / 12.0
		var c0 := _dir(m - PI / 12.0) * ARCH_RING
		var c1 := _dir(m + PI / 12.0) * ARCH_RING
		for j in ns:
			for l in nu:
				var s0 := float(j) / ns
				var s1 := float(j + 1) / ns
				var u0 := float(l) / nu
				var u1 := float(l + 1) / nu
				var p00 := _roof_at(c0.lerp(c1, u0) * s0)
				var p10 := _roof_at(c0.lerp(c1, u0) * s1)
				var p11 := _roof_at(c0.lerp(c1, u1) * s1)
				var p01 := _roof_at(c0.lerp(c1, u1) * s0)
				_quad(st, p00, p10, p11, p01, _roof_n(c0.lerp(c1, (u0 + u1) * 0.5) * (s0 + s1) * 0.5))
	var mesh := st.commit()
	var lead := ShaderMaterial.new()
	lead.shader = LEAD_SHADER
	lead.set_shader_parameter("apothem", apothem)
	_mesh(mesh, lead, Vector3.ZERO)
	var glass := ShaderMaterial.new()
	glass.shader = GLASS_SHADER
	glass.set_shader_parameter("apothem", apothem)
	var gi := _mesh(mesh, glass, Vector3.ZERO)
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# iron: a rib up each crease, a ring round the crown and one round the middle
	var bars := SurfaceTool.new()
	bars.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 12:
		var corner := _dir(TAU * i / 12.0 + PI / 12.0) * ARCH_RING
		var pts: Array[Vector3] = []
		for j in range(2, 33):
			pts.append(_roof_at(corner * (j / 32.0)))
		_bar(bars, pts, 0.22, 0.2)
	for r in [1.1, 10.6]:
		var pts: Array[Vector3] = []
		for j in 97:
			pts.append(_roof_at(_dir(TAU * j / 96.0) * r))
		_bar(bars, pts, 0.16, 0.14)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.11, 0.11, 0.12)
	iron.metallic = 0.6
	iron.roughness = 0.45
	_mesh(bars.commit(), iron, Vector3.ZERO)
	# the boss at the crown
	var boss := SphereMesh.new()
	boss.radius = 0.5
	boss.height = 0.5
	_mesh(boss, iron, Vector3(0.0, ROOF_BASE + ROOF_RISE, 0.0))


## A flat iron bar lying on the roof along the points.
func _bar(st: SurfaceTool, pts: Array[Vector3], w: float, h: float) -> void:
	for i in pts.size() - 1:
		var t := (pts[i + 1] - pts[i]).normalized()
		var p0 := pts[i] - t * 0.03
		var p1 := pts[i + 1] + t * 0.03
		var n := _roof_n((p0 + p1) * 0.5)
		var side := t.cross(n).normalized() * w * 0.5
		var up := n * h
		var lift := n * 0.02
		var a0 := p0 - side + lift
		var b0 := p0 + side + lift
		var a1 := p1 - side + lift
		var b1 := p1 + side + lift
		_quad(st, a0 + up, b0 + up, b1 + up, a1 + up, n)
		_quad(st, a0, a1, a1 + up, a0 + up, -side)
		_quad(st, b0, b1, b1 + up, b0 + up, side)
		_quad(st, a0, b0, b1, a1, -n)


## A few stones that fell long ago, between radii r0 and r1 at height y.
func _rubble(y: float, r0: float, r1: float, count: int, mat: Material, rng: RandomNumberGenerator) -> void:
	for k in count:
		var a := rng.randf() * TAU
		var r := rng.randf_range(r0, r1)
		var s := rng.randf_range(0.18, 0.4)
		if way and y == 0.0 and absf(angle_difference(a, PI - deg_to_rad(WAY_SLOT_LOBBY) * 0.5)) \
				< deg_to_rad(WAY_SLOT_LOBBY) * 0.5 + 0.15:
			continue # not where the ramp comes up
		var b := _block(self, Vector3(s * 1.4, s, s), _dir(a) * r + Vector3.UP * (y + s * 0.35), mat, rng, 0.0)
		b.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))


## One cut block, a little crooked.
func _block(parent: Node, size: Vector3, pos: Vector3, mat: Material, rng: RandomNumberGenerator, jitter: float) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size * Vector3(rng.randf_range(0.97, 1.03), 1.0, rng.randf_range(0.97, 1.03))
	var off := Vector3(rng.randf_range(-jitter, jitter), 0.0, rng.randf_range(-jitter, jitter))
	var mi := _mesh(box, mat, pos + off, parent)
	mi.rotation.y = rng.randf_range(-jitter, jitter)
	return mi


## A semicircular arch of wedge stones (voussoirs) in the local XY plane,
## springing at y = 0 from x = ±r_in, with a raised keystone in the middle.
## Each stone gets its own vertex colour (the shader tints by it).
## fill > 0: walls up the spandrels above the stones to that height.
func _arch_mesh(r_in: float, depth: float, thick: float, count: int, rng: RandomNumberGenerator, fill := 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if fill > 0.0:
		var ro := r_in + depth - 0.03
		var zs := thick * 0.5 - 0.03
		for i in count:
			var a0 := PI * i / count
			var a1 := PI * (i + 1) / count
			var p0 := Vector2(cos(a0), sin(a0)) * ro
			var p1 := Vector2(cos(a1), sin(a1)) * ro
			st.set_color(Color(rng.randf(), 0.0, 0.0))
			for z in [zs, -zs]:
				_quad(st, Vector3(p0.x, p0.y, z), Vector3(p1.x, p1.y, z), Vector3(p1.x, fill, z), Vector3(p0.x, fill, z),
					Vector3.BACK if z > 0.0 else Vector3.FORWARD)
	var gap := 0.008 / r_in
	for i in count:
		var key := i == int(count / 2.0)
		var a0 := PI * i / count + gap
		var a1 := PI * (i + 1) / count - gap
		var ro := r_in + depth + (0.16 if key else rng.randf_range(-0.04, 0.04))
		var z := thick * 0.5 + (0.06 if key else rng.randf_range(-0.025, 0.025))
		var ri := r_in + (-0.03 if key else rng.randf_range(-0.01, 0.01))
		var p: Array[Vector2] = [Vector2(cos(a0), sin(a0)) * ri, Vector2(cos(a1), sin(a1)) * ri,
			Vector2(cos(a1), sin(a1)) * ro, Vector2(cos(a0), sin(a0)) * ro]
		var f: Array[Vector3] = []
		var b: Array[Vector3] = []
		for q in p:
			f.append(Vector3(q.x, q.y, z))
			b.append(Vector3(q.x, q.y, -z))
		st.set_color(Color(rng.randf(), 0.0, 0.0))
		_quad(st, f[0], f[1], f[2], f[3], Vector3.BACK)
		_quad(st, b[0], b[1], b[2], b[3], Vector3.FORWARD)
		var c := (f[0] + f[1] + f[2] + f[3]) * 0.25
		for e in 4:
			var e2 := (e + 1) % 4
			var out := ((f[e] + f[e2]) * 0.5 - c) * Vector3(1, 1, 0)
			_quad(st, f[e], b[e], b[e2], f[e2], out.normalized())
	return st.commit()


## A flat-shaded quad, wound so that its front faces along n.
func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	for t in [[a, b, c], [a, c, d]]:
		if (t[1] - t[0]).cross(t[2] - t[0]).dot(n) > 0.0:
			t = [t[0], t[2], t[1]] # Godot: front faces wind clockwise
		for v in t:
			st.set_normal(n)
			st.add_vertex(v)


## A torch on an iron arm, fixed to the inner face of a pillar (out = away from the pillar).
func _sconce(at: Vector3, out: Vector3, energy: float) -> void:
	at = build_xf * at
	out = build_xf.basis * out
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.1, 0.09, 0.09)
	iron.metallic = 0.6
	iron.roughness = 0.6
	var plate := BoxMesh.new()
	plate.size = Vector3(0.22, 0.45, 0.04)
	var pl := _mesh(plate, iron, at - out * 0.2 + Vector3.DOWN * 0.25)
	pl.basis = Basis.looking_at(out)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.05, 0.05, 0.32)
	var am := _mesh(arm, iron, at - out * 0.07 + Vector3.DOWN * 0.17)
	am.basis = Basis.looking_at(out + Vector3.UP * 0.6)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.2
	cup.bottom_radius = 0.1
	cup.height = 0.18
	_mesh(cup, iron, at)
	_flame(at + Vector3.UP * 0.07, 0.5)
	var light := OmniLight3D.new()
	light.light_color = FIRE
	light.light_energy = energy
	light.set_meta("base", energy)
	light.omni_range = 9.0
	light.shadow_enabled = false
	_fade(light)
	light.position = at + Vector3.UP * 0.36 + out * 0.15
	add_child(light)
	_torches.append(light)


## Flickering flames: additive, camera-facing particles rising and fading.
func _flame(at: Vector3, size: float) -> void:
	at = build_xf * at
	var p := GPUParticles3D.new()
	p.amount = int(28 * size)
	p.lifetime = 0.7
	p.position = at
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08 * size
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.4 * size
	pm.initial_velocity_max = 0.9 * size
	pm.gravity = Vector3(0.0, 1.2, 0.0)
	pm.scale_min = 0.7
	pm.scale_max = 1.2
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.6))
	c.add_point(Vector2(0.25, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	curve.curve = c
	pm.scale_curve = curve
	var ramp := GradientTexture1D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	g.set_color(1, Color(0.8, 0.15, 0.02, 0.0))
	g.add_point(0.4, Color(1.0, 0.45, 0.1, 0.9))
	ramp.gradient = g
	pm.color_ramp = ramp
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.22 * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(2.0, 2.0, 2.0) # over-bright: it glows
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if fade_distance > 0.0:
		p.visibility_range_end = fade_distance * 1.5
	add_child(p)


static var _dot: GradientTexture2D
static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		_dot = GradientTexture2D.new()
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot.gradient = g
	return _dot


## A light that goes out with distance (fade_distance), if the world wants it.
func _fade(light: Light3D) -> void:
	if fade_distance > 0.0:
		light.distance_fade_enabled = true
		light.distance_fade_begin = fade_distance
		light.distance_fade_length = fade_distance * 0.3


# --- the plinth ------------------------------------------------------------------

const PLINTH_TOP := FACADE_WALL + 1.2 ## the first storey: almost flush with the tower


## The plinth's storeys, top down: each {s: scale (1 = a storey like the
## tower's), wall: radius of its wall, top: y of its terrace, bottom: y of its
## foot}. Each one is plinth_growth times as big as the one above. The walls
## widen with depth along an exponential (plinth_curve), slowly at the top
## and ever faster below, out to plinth_upper_radius; the lowest storey
## stands out to plinth_radius.
func plinth_storeys_layout() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if plinth_storeys <= 0:
		return out
	# how deep below the plinth's top the second-lowest storey begins
	var last := 0.0
	for k in range(0, plinth_storeys - 2):
		last += STOREY * pow(plinth_growth, k)
	var span := maxf(exp(last / plinth_curve) - 1.0, 0.0001)
	var y := -BASEMENTS * STOREY - SLAB
	var y_top := y
	for k in plinth_storeys:
		var s := pow(plinth_growth, k)
		var wall := PLINTH_TOP + (plinth_upper_radius - PLINTH_TOP) * (exp((y_top - y) / plinth_curve) - 1.0) / span
		if k == plinth_storeys - 1 and k > 0:
			wall = plinth_radius # the lowest: wide, with a castle wall round its top
		out.append({"s": s, "wall": wall, "top": y, "bottom": y - STOREY * s})
		y -= STOREY * s
	return out


## How far the plinth reaches below the tower's foot (0 = no plinth).
func plinth_depth() -> float:
	var l := plinth_storeys_layout()
	return 0.0 if l.is_empty() else l[0].top - l[l.size() - 1].bottom


## The plinth's (terrace's) height at horizontal distance r from the axis,
## tower space; the foot of the tower where it is narrower than that.
func plinth_y(r: float) -> float:
	var l := plinth_storeys_layout()
	if l.is_empty():
		return -BASEMENTS * STOREY - SLAB
	for st in l:
		if r <= st.wall + st.s:
			return st.top
	return l[l.size() - 1].bottom


## The plinth: storeys like the tower's facade (a blind arcade, a cornice,
## torches here and there), each bigger than the one above and standing out
## a terrace further; the bottom one on the ground.
func _plinth(rng: RandomNumberGenerator) -> void:
	var mat := outer_rock(0.9, 0.9)
	var ledge := outer_rock(0.85, 1.3)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "Plinth"
	add_child(body)
	var inner := FACADE_WALL - 0.5 # the first terrace runs in under the tower's wall
	for st in plinth_storeys_layout():
		var s: float = st.s
		var wall: float = st.wall
		var y0: float = st.bottom
		# the wall behind the arches, the terrace on top with its cornice
		_tube(walls, wall, y0, st.top, 1.0)
		_mesh(_ring_slab(inner, wall + 1.0 * s, st.top, 0.32 * s), ledge, Vector3.ZERO)
		inner = wall - 0.5
		# the arcade, built at tower size and scaled up: arches about 4.9 m
		# apart at that size, like the facade above
		var storey := Node3D.new()
		storey.position = Vector3.UP * y0
		storey.scale = Vector3.ONE * s
		add_child(storey)
		var ring := wall / s + 0.15
		var count := maxi(12, int(round(TAU * ring / 4.9 / 2.0)) * 2)
		_arcade(ring, 0.0, count, 2.9, 0.9, 0.6, 13, STOREY, 0, 2.2, 1.0, mat, rng, Vector3.ZERO, false, storey)
		# torches on every eighth pillar, staggered from storey to storey
		var off := int(s * 7.0) % 4
		for i in range(off, count, 8):
			var a := TAU * (i + 0.5) / count
			_sconce(_dir(a) * (ring + 0.62) * s + Vector3.UP * (y0 + 2.2 * s), _dir(a), 0.9 + 0.3 * s)
		if way and st.bottom == plinth_storeys_layout().back().bottom:
			continue # the hall: hollow, built below
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = wall + 0.6 * s
		cyl.height = st.top - y0
		cs.shape = cyl
		cs.position = Vector3.UP * (st.top + y0) * 0.5
		body.add_child(cs)
	_mesh(walls.commit(), outer_rock(0.75, 0.8), Vector3.ZERO)
	var l := plinth_storeys_layout()
	if l.size() > 1:
		_battlement(l[l.size() - 1], mat, rng)
		if way:
			_hall(rng)


## Round the lowest storey's level top, at its edge, a crenellated wall in
## courses of stone, broken by round towers that rise from the ground with
## merlons of their own; a torch on the inside of each tower.
func _battlement(st: Dictionary, mat: Material, rng: RandomNumberGenerator) -> void:
	var y: float = st.top
	var r: float = st.wall + 0.8 * st.s # out on the cornice
	var thick := 1.6
	var parapet := 2.2
	var merlon := Vector3(2.2, 1.6, thick)
	var towers := 8
	var tower_r := 5.0
	var stones := SurfaceTool.new()
	stones.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "Battlement"
	add_child(body)
	var segs := int(round(TAU * r / 4.0))
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var am := (a0 + a1) * 0.5
		# leave the wall out where a tower stands
		var t := fposmod(am / TAU * towers - 0.5, 1.0) # 0 at a tower (towers at 22.5° + 45°k)
		if minf(t, 1.0 - t) * TAU * r / towers < tower_r - 0.5:
			continue
		var a := _dir(a0) * r
		var b := _dir(a1) * r
		_ashlar(stones, a, b, y, parapet * 0.5, thick, Vector2(0.8, 1.6), rng)
		_ashlar(stones, a, b, y + parapet * 0.5, parapet * 0.5, thick, Vector2(0.8, 1.6), rng)
		if i % 2 == 0: # a merlon, then a crenel
			_stone(stones, _dir(am) * r * cos(PI / segs) + Vector3.UP * (y + parapet + merlon.y * 0.5),
				(b - a).normalized(), merlon, rng)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(a.distance_to(b) + 0.1, parapet + merlon.y, thick)
		cs.shape = box
		cs.position = _dir(am) * r * cos(PI / segs) + Vector3.UP * (y + (parapet + merlon.y) * 0.5)
		cs.rotation.y = -am
		body.add_child(cs)
	# the round towers, from the foot of the storey to above the wall
	var y_foot: float = st.bottom
	var y_top := y + parapet + 4.0
	for k in towers:
		var a := TAU * (k + 0.5) / towers
		var c := _dir(a) * (r + 1.0)
		var shaft := CylinderMesh.new()
		shaft.top_radius = tower_r
		shaft.bottom_radius = tower_r + 0.6 # a little batter at the foot
		shaft.height = y_top - y_foot
		shaft.radial_segments = 32
		shaft.rings = 1
		_mesh(shaft, outer_rock(0.8, 0.9), c + Vector3.UP * (y_top + y_foot) * 0.5)
		# a ring of corbelled stone, then merlons round the top
		var ring := CylinderMesh.new()
		ring.top_radius = tower_r + 0.5
		ring.bottom_radius = tower_r
		ring.height = 0.8
		ring.radial_segments = 32
		ring.rings = 1
		_mesh(ring, outer_rock(0.85, 1.3), c + Vector3.UP * (y_top + 0.4))
		var n := 12
		for j in n:
			if j % 2 == 1:
				continue
			var b := TAU * (j + 0.5) / n
			_stone(stones, c + _dir(b) * (tower_r + 0.05) + Vector3.UP * (y_top + 0.8 + 0.7),
				Vector3(cos(b), 0.0, sin(b)), Vector3(2.0 * PI * tower_r / n, 1.4, 0.9), rng)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = tower_r + 0.3
		cyl.height = y_top + 0.8 - y_foot
		cs.shape = cyl
		cs.position = c + Vector3.UP * (y_top + 0.8 + y_foot) * 0.5
		body.add_child(cs)
		_sconce(c - _dir(a) * (tower_r + 0.15) + Vector3.UP * (y + 2.6), -_dir(a), 1.2)
	_mesh(stones.commit(), mat, Vector3.ZERO)


# --- the way up ------------------------------------------------------------------

const WAY_TWIN_R := 11.0 ## the second tower's radius (tower_ornament TWIN_R)
const WAY_WALK_TWIN := 6.0 ## where you walk on the second tower's stair
const WAY_WALK_MAIN := 15.0 ## and on the main tower's ramp

var _lobby_floor_cache: Array = []


## The second tower's frame (it stands at twin_dist along its own +Z).
func twin_xf() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(twin_angle)), Vector3.ZERO)


## The angle (tower's, 0 = -Z) toward the second tower and its bridges.
func way_bridge_angle() -> float:
	return PI - deg_to_rad(twin_angle)


## The hall in the lowest plinth storey: floor (its top), ceiling (its
## underside), top (the courtyard), wall (radius).
func hall() -> Dictionary:
	var st: Dictionary = plinth_storeys_layout().back()
	return {"floor": st.bottom + 2.0, "ceiling": st.top - 3.0, "top": st.top, "wall": st.wall, "bottom": st.bottom}


## Where the tunnel comes up into the hall: round the axis at way_tunnel_r,
## turning +a, it reaches the floor at `end` (angle a) through a slot
## `length` long behind that point.
func hall_slot() -> Dictionary:
	var a := way_bridge_angle() - deg_to_rad(30.0)
	var r := way_tunnel_r
	return {"a": a, "r": r, "end": _dir(a) * r + Vector3.UP * hall().floor, "length": 12.0, "width": 6.4}


## The spiral ramp in the main tower's wall, from the top bridge's door up
## to the lobby floor behind the start (angle 180°).
func main_ramp() -> Dictionary:
	var a0 := way_bridge_angle()
	var a1 := PI
	while a1 - a0 < 7.3: # about 0.37 m up per metre at r 15
		a1 += TAU
	return {"r0": WAY_RAMP.x, "r1": WAY_RAMP.y, "a0": a0, "y0": -STOREY * WAY_BRIDGE_STOREY, "a1": a1, "y1": 0.0}


## The spiral stair in the second tower, in its own frame (centre c): from
## the hall floor by its door up through its roof, about 13 m a turn,
## coming out at WAY_TWIN_EXIT.
func twin_stair() -> Dictionary:
	var c := Vector3(0.0, 0.0, twin_dist)
	var e: Vector3 = twin_xf().affine_inverse() * (hall_slot().end as Vector3)
	var door := WAY.angle_of(e - c)
	var a0 := door + 0.15
	var y0: float = hall().floor
	var y1 := -STOREY * WAY_BRIDGE_STOREY + 0.3
	var a1 := deg_to_rad(WAY_TWIN_EXIT)
	while a1 < a0:
		a1 += TAU
	while (a1 - a0) / TAU < (y1 - y0) / 13.0 - 0.5:
		a1 += TAU
	return {"c": c, "door": door, "r0": WAY_TWIN_STAIR.x, "r1": WAY_TWIN_STAIR.y,
		"a0": a0, "y0": y0, "a1": a1, "y1": y1}


## The height of a spiral (main_ramp, twin_stair) at angle b.
static func way_y(s: Dictionary, b: float) -> float:
	return lerpf(s.y0, s.y1, clampf((b - s.a0) / (s.a1 - s.a0), 0.0, 1.0))


## The lobby floor with the opening where the ramp comes up: [mesh, shape].
func _lobby_floor() -> Array:
	if _lobby_floor_cache.is_empty():
		var m := main_ramp()
		var parts := [WAY.cyl(RADIUS, -SLAB, 0.0, Vector3.ZERO, 160),
			WAY.cyl(HOLE, -SLAB - 1.0, 1.0, Vector3.ZERO, 96, true)]
		parts.append_array(WAY.sector_hole(Vector3.ZERO, m.r0, m.r1, m.a1 - deg_to_rad(WAY_SLOT_LOBBY), m.a1,
			-SLAB - 1.0, 1.0))
		_lobby_floor_cache = WAY.bake(parts)
	return _lobby_floor_cache


func _way_shape(body: StaticBody3D, shape: Shape3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)


func _way_faces(body: StaticBody3D, faces: PackedVector3Array) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_way_shape(body, shape)


## CSG parts baked: shown in mat, solid.
func _way_bake(body: StaticBody3D, parts: Array, mat: Material, parent: Node = self) -> MeshInstance3D:
	var res := WAY.bake(parts)
	_way_shape(body, res[1])
	return _mesh(res[0], mat, Vector3.ZERO, parent)


## A low wall of stones along the arc round c from a0 to a1 at radius r
## (or straight from p to q when given), height h, solid.
func _way_rail(st: SurfaceTool, body: StaticBody3D, pts: Array, y: float, rng: RandomNumberGenerator,
		h := 1.0, thick := 0.4) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		_ashlar(st, a, b, y, h, thick, Vector2(0.5, 1.0), rng)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(a.distance_to(b) + 0.05, h, thick)
		cs.shape = box
		cs.transform = Transform3D(Basis.looking_at((b - a).cross(Vector3.UP)), (a + b) * 0.5 + Vector3.UP * (y + h * 0.5))
		body.add_child(cs)


static func _arc(c: Vector3, r: float, a0: float, a1: float, step := 0.12) -> Array:
	var pts := []
	var n := maxi(1, int(ceil(absf(a1 - a0) / step)))
	for i in n + 1:
		pts.append(c + _dir(lerpf(a0, a1, float(i) / n)) * r)
	return pts


## Inside the main tower: the ramp from the top bridge's door up to the
## lobby, in the solid wall between the galleries and the facade.
func _way_main(rng: RandomNumberGenerator) -> void:
	var m := main_ramp()
	var inside := _rock(0.7, 0.5)
	var body := StaticBody3D.new()
	body.name = "WayMain"
	add_child(body)
	var steps := SurfaceTool.new()
	steps.begin(Mesh.PRIMITIVE_TRIANGLES)
	_way_faces(body, WAY.spiral(self, steps, Vector3.ZERO, m.r0, m.r1, m.a0, m.y0, m.a1, m.y1, rng))
	_mesh(steps.commit(), _rock(0.8, 0.6), Vector3.ZERO)
	var a: float = m.a0
	var yd: float = m.y0
	var out := _dir(a)
	# the walls either side, the floor under the start, the door to the bridge
	var outer := [WAY.cyl(m.r1 + 0.5, yd - 1.0, -SLAB + 0.01), WAY.cyl(m.r1, yd - 2.0, 1.0, Vector3.ZERO, 96, true)]
	outer.append_array(WAY.arch_hole(2.4, 2.4, 3.0, out * (m.r1 + 0.25) + Vector3.UP * yd, out))
	_way_bake(body, outer, inside)
	_way_bake(body, [WAY.cyl(m.r0, yd - 1.0, -SLAB + 0.01), WAY.cyl(m.r0 - 0.5, yd - 2.0, 1.0, Vector3.ZERO, 96, true)], inside)
	_way_bake(body, [WAY.cyl(m.r1, yd - 1.0, yd), WAY.cyl(m.r0, yd - 2.0, yd + 1.0, Vector3.ZERO, 96, true)], inside)
	# the passage out through the facade, framed in stone
	var depth: float = FACADE_WALL + 0.6 - (m.r1 + 0.4)
	var mid: Vector3 = out * (m.r1 + 0.4 + depth * 0.5)
	var frame := [WAY.box(Vector3(4.4, 4.6, depth), mid + Vector3.UP * (yd + 1.8), out, false)]
	frame.append_array(WAY.arch_hole(2.4, 2.4, depth + 1.0, mid + Vector3.UP * yd, out))
	_way_bake(body, frame, outer_rock(0.8, 0.9))
	# torches along the outer wall
	var b: float = m.a0 + 0.6
	while b < m.a1 - 0.3:
		_sconce(_dir(b) * (m.r1 - 0.05) + Vector3.UP * (way_y(m, b) + 2.3), -_dir(b), 0.9)
		b += PI / 4.0
	# a low wall round the opening in the lobby floor, open where you step out
	var rail := SurfaceTool.new()
	rail.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s0: float = m.a1 - deg_to_rad(WAY_SLOT_LOBBY)
	_way_rail(rail, body, _arc(Vector3.ZERO, m.r0 - 0.2, s0, m.a1), 0.0, rng)
	_way_rail(rail, body, _arc(Vector3.ZERO, m.r1 + 0.2, s0, m.a1), 0.0, rng)
	_way_rail(rail, body, [_dir(s0 - 0.03) * (m.r0 - 0.2), _dir(s0 - 0.03) * (m.r1 + 0.2)], 0.0, rng)
	_mesh(rail.commit(), _rock(0.85, 1.2), Vector3.ZERO)


## The hall in the lowest plinth storey: a floor with the tunnel's slot,
## the courtyard above as its ceiling (open where the second tower goes
## through), rings of pillars, torches.
func _hall(rng: RandomNumberGenerator) -> void:
	var h := hall()
	var body := StaticBody3D.new()
	body.name = "Hall"
	add_child(body)
	var stone := _rock(0.62, 0.5)
	var wall: float = h.wall
	var fl: float = h.floor
	var tc: Vector3 = twin_xf() * Vector3(0.0, 0.0, twin_dist)
	var slot := hall_slot()
	var sa: float = slot.a - slot.length * 0.5 / slot.r
	var sc: Vector3 = _dir(sa) * slot.r
	var tang := _dir(sa + PI / 2.0)
	var fparts := [WAY.cyl(wall - 0.5, fl - 1.0, fl, Vector3.ZERO, 160),
		WAY.box(Vector3(slot.width, 4.0, slot.length), sc + Vector3.UP * fl, tang)]
	_way_bake(body, fparts, _rock(0.55, 1.2, 0.6))
	_way_bake(body, [WAY.cyl(wall, h.ceiling, h.top - 0.02, Vector3.ZERO, 160),
		WAY.cyl(WAY_TWIN_R, h.ceiling - 1.0, h.top + 1.0, tc, 64, true)], stone)
	_way_bake(body, [WAY.cyl(wall - 0.05, fl - 1.0, h.ceiling + 0.5, Vector3.ZERO, 160),
		WAY.cyl(wall - 1.5, fl - 2.0, h.ceiling + 1.0, Vector3.ZERO, 160, true)], stone)
	# a low wall round the slot, open toward the second tower
	var rail := SurfaceTool.new()
	rail.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := _dir(sa)
	var half_w: float = slot.width * 0.5 + 0.2
	var half_l: float = slot.length * 0.5
	var back: Vector3 = sc - tang * half_l
	_way_rail(rail, body, [sc + tang * half_l + n * half_w, back + n * half_w, back - n * half_w,
		sc + tang * half_l - n * half_w], fl, rng)
	_mesh(rail.commit(), _rock(0.8, 1.0), Vector3.ZERO)
	# pillars in three rings, not in the way from the slot to the tower's door
	var door := tc + (Vector3(slot.end.x, 0.0, slot.end.z) - tc).normalized() * (WAY_TWIN_R + 2.0)
	var e := Vector3(slot.end.x, 0.0, slot.end.z)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 1.7
	shaft.bottom_radius = 1.7
	shaft.height = h.ceiling - fl - 2.2
	shaft.radial_segments = 20
	var foot := CylinderMesh.new()
	foot.top_radius = 2.0
	foot.bottom_radius = 2.4
	foot.height = 1.2
	foot.radial_segments = 20
	var cap := CylinderMesh.new()
	cap.top_radius = 2.6
	cap.bottom_radius = 1.8
	cap.height = 1.0
	cap.radial_segments = 20
	var pmat := _rock(0.7, 0.6)
	for ring in [[30.0, 12], [62.0, 24], [88.0, 32]]:
		var r: float = ring[0]
		var count: int = ring[1]
		for i in count:
			var a := TAU * (i + 0.5) / count
			var p := _dir(a) * r
			if p.distance_to(tc) < WAY_TWIN_R + 5.0 or _seg_dist(p, e, door) < 5.0 \
					or p.distance_to(sc) < half_l + 5.0:
				continue
			_mesh(foot, pmat, p + Vector3.UP * (fl + 0.6))
			_mesh(shaft, pmat, p + Vector3.UP * (fl + 1.2 + shaft.height * 0.5))
			_mesh(cap, pmat, p + Vector3.UP * (h.ceiling - 0.5))
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 1.9
			cyl.height = h.ceiling - fl
			cs.shape = cyl
			cs.position = p + Vector3.UP * (fl + h.ceiling) * 0.5
			body.add_child(cs)
			_sconce(p + _dir(a) * 1.72 + Vector3.UP * (fl + 3.2), _dir(a), 3.5)
			_torches.back().omni_range = 24.0
	for i in 36:
		var a := TAU * (i + 0.25) / 36.0
		_sconce(_dir(a) * (wall - 1.52) + Vector3.UP * (fl + 3.4), -_dir(a), 3.5)
		_torches.back().omni_range = 24.0
	# and a warm glow over it all, as from the many fires, so the hall reads
	var glow_at: Array[Vector3] = [Vector3.ZERO]
	for ring in [[42.0, 6], [76.0, 10]]:
		for i in ring[1]:
			glow_at.append(_dir(TAU * i / ring[1]) * ring[0])
	for q in glow_at:
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.72, 0.45)
		glow.light_energy = 2.2
		glow.omni_range = 56.0
		glow.omni_attenuation = 0.7
		glow.shadow_enabled = false
		glow.position = q + Vector3.UP * (fl + h.ceiling) * 0.5
		_fade(glow)
		add_child(glow)


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## The way from the hall up to the lobby as points to walk along (world).
func way_points() -> PackedVector3Array:
	var pts: Array[Vector3] = []
	var tx := twin_xf()
	var ts := twin_stair()
	var c: Vector3 = ts.c
	var fl: float = hall().floor
	var e: Vector3 = hall_slot().end
	var dd := WAY.dir(ts.door)
	var door_out: Vector3 = tx * (c + dd * (WAY_TWIN_R + 2.5) + Vector3.UP * fl)
	_way_line(pts, e, door_out)
	_way_line(pts, door_out, tx * (c + dd * WAY_WALK_TWIN + Vector3.UP * fl))
	var b: float = ts.door
	while b < ts.a1:
		pts.append(tx * (c + WAY.dir(b) * WAY_WALK_TWIN + Vector3.UP * way_y(ts, b)))
		b += 0.06
	var y_roof: float = ts.y1
	var bridge_a: float = ceil(ts.a1 / TAU) * TAU # round to the bridge, at 0
	while b < bridge_a:
		pts.append(tx * (c + WAY.dir(b) * WAY_WALK_TWIN + Vector3.UP * y_roof))
		b += 0.06
	var m := main_ramp()
	var yb: float = m.y0
	var on_bridge: Vector3 = tx * Vector3(0.0, yb, c.z - WAY_TWIN_R - 1.0)
	_way_line(pts, tx * (c + WAY.dir(0.0) * WAY_WALK_TWIN + Vector3.UP * y_roof), on_bridge)
	var at_door: Vector3 = tx * Vector3(0.0, yb, FACADE_WALL + 1.0)
	_way_line(pts, on_bridge, at_door)
	_way_line(pts, at_door, _dir(m.a0) * WAY_WALK_MAIN + Vector3.UP * yb)
	b = m.a0
	while b < m.a1 + 0.35:
		pts.append(_dir(b) * WAY_WALK_MAIN + Vector3.UP * way_y(m, b))
		b += 0.05
	var out := PackedVector3Array()
	for p in pts:
		out.append(to_global(p))
	return out


static func _way_line(pts: Array[Vector3], a: Vector3, b: Vector3) -> void:
	var n := maxi(1, int(ceil(a.distance_to(b) / 1.5)))
	for i in n + 1:
		pts.append(a.lerp(b, float(i) / n))
