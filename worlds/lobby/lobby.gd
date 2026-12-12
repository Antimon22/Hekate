extends Node3D
## The lobby: a round island of old flagstones floating under the stars, in
## two storeys. Above stand the doors to the worlds, ringed by twelve mossy
## stone arches. In the middle a round hole: a spiral stair winds down to the
## lower hall, whose ceiling rests on a ring of twenty-four smaller arches.
## Everything but the environment, the moon and the player is built here.

const RADIUS := 18.0
const DOOR_RING := 13.0
const INNER_RING := 8.0 ## the inner glowing inlay
const HOLE := 4.5 ## radius of the hole in the middle of the upper floor
const SLAB := 0.6 ## thickness of the upper floor
const LOWER := -6.0 ## height of the lower floor
## Both arcades stand on the outer wall, one above the other.
const ARCH_RING := RADIUS - 0.55
## The spiral stair fills the hole's rim from STAIR_IN to HOLE. It starts at
## STAIR_START (same angles as the doors: 0 = -Z) with a flat landing, then
## winds down STAIR_SPAN to the lower floor.
const STAIR_IN := 2.8
const STAIR_START := PI
const STAIR_LAND := 0.28
const STAIR_SPAN := 4.9
const STAIR_STEPS := 30
const FLOOR_SHADER := preload("res://worlds/lobby/lobby_floor.gdshader")
const ROCK_SHADER := preload("res://worlds/lobby/lobby_rock.gdshader")
## Doors around the ring: angle (degrees, 0 = straight ahead from the start), world, glow, sealed.
const DOORS := [
	[0.0, "shadow", Color(0.45, 0.62, 1.0), false],
	[-95.0, "highsea", Color(0.3, 0.75, 0.85), false],
	[95.0, "monster", Color(0.62, 0.35, 1.0), false], # password door (HouseDoor)
]
const FIRE := Color(1.0, 0.55, 0.22)
const START := Vector3(0.0, 0.05, 8.0) ## fresh start, between the hole and the wall

@onready var player: Player = $Player
@onready var moon: DirectionalLight3D = $MoonLight
var _torches: Array[OmniLight3D] = []
var _door: HouseDoor ## the locked door to City of Life
## The password was entered once: the door stays open for this run.
static var _door_open := false
var _t := 0.0


func _ready() -> void:
	FX.moon_light = moon
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var mat := _rock()
	_build_floors()
	_parapet(0.0)
	_parapet(LOWER)
	# above: tall arches open to the sky, a torch on every pillar
	_arcade(0.0, 12, 3.2, 0.9, 0.72, 15, 0.0, 1, 2.35, mat, rng)
	# below: smaller arches carrying the upper floor, a torch on every pillar
	_arcade(LOWER, 24, 2.4, 0.8, 0.5, 11, -1.0 - LOWER, 1, 1.9, mat, rng)
	_cornice(mat, rng)
	_balustrade(mat, rng)
	_stair(mat, rng)
	# moonlight falling through the hole into the lower hall
	var shaft := OmniLight3D.new()
	shaft.light_color = Color(0.55, 0.65, 1.0)
	shaft.light_energy = 0.8
	shaft.omni_range = 11.0
	shaft.position = Vector3(0.0, LOWER + 3.0, 0.0)
	add_child(shaft)
	_rubble(0.0, 8, mat, rng)
	_rubble(LOWER, 10, mat, rng)
	for d in DOORS:
		var a := deg_to_rad(d[0])
		if d[1] == "monster":
			_password_door(_dir(a) * DOOR_RING, -a)
			continue
		var door := Portal.new()
		door.target = d[1]
		door.glow = d[2]
		door.sealed = d[3]
		if d[3]:
			door.title = "?"
		door.position = _dir(a) * DOOR_RING
		door.rotation.y = -a # its front (+Z) faces the middle
		add_child(door)
	_place_player()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--doorshots=") and not get_tree().root.has_node("DoorTests"):
			var t := preload("res://worlds/lobby/door_tests.gd").new()
			t.name = "DoorTests"
			t.dir = a.trim_prefix("--doorshots=")
			get_tree().root.add_child.call_deferred(t) # outlives the world
		if a.begins_with("--lobbyshots="):
			var s := preload("res://worlds/lobby/lobby_shots.gd").new()
			s.dir = a.trim_prefix("--lobbyshots=")
			add_child.call_deferred(s)


## Horizontal direction for an angle around the island (0 = -Z, like the doors).
static func _dir(a: float) -> Vector3:
	return Vector3(sin(a), 0.0, -cos(a))


## The door to City of Life: locked, the password opens it.
func _password_door(at: Vector3, yaw: float) -> void:
	_door = HouseDoor.new()
	_door.name = "PasswordDoor"
	_door.target = "monster"
	_door.password = "555"
	_door.title = Worlds.title_of("monster")
	_door.position = at
	_door.rotation.y = yaw # its front (+Z) faces the middle
	add_child(_door)
	if _door_open or Worlds.arrived_from() == "monster":
		_door.unlock()
	_door.unlocked.connect(func() -> void:
		_door_open = true
		Net.send_event("monster_door", []))


## Another player entered the password.
func net_event(event: String, _from_id: int, _args: Array) -> void:
	if event == "monster_door":
		_door_open = true
		_door.unlock()


## Fresh start: by the hole, looking across it at the Shadow door. Back from
## a world: just in front of that world's door, stepping away from it.
func _place_player() -> void:
	var from := Worlds.arrived_from()
	var at := START
	var yaw := 0.0
	for d in DOORS:
		if d[1] == from and not from.is_empty():
			var a := deg_to_rad(d[0])
			at = _dir(a) * (DOOR_RING - 2.2) + Vector3.UP * 0.05
			yaw = -a + PI
	player.global_position = at
	player.reset_physics_interpolation()
	player.rig.reset_view()
	player.rig.yaw = yaw
	player.body.rotation.y = yaw


func _process(delta: float) -> void:
	_t += delta
	for i in _torches.size():
		var l := _torches[i]
		var f := 0.82 + 0.1 * sin(_t * 9.0 + i * 1.7) + 0.08 * sin(_t * 23.0 + i * 4.1)
		l.light_energy = l.get_meta("base") * f
	# Safety: whoever falls off the island comes back to the start.
	if player.global_position.y < -30.0:
		player.global_position = START + Vector3.UP * 0.5
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()


## Joined on top of another player (both start at the same spot): step aside.
func make_room(other: Vector3) -> void:
	player.global_position = other + Vector3(2.5, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()


## Weathered stone with moss on what faces up (lobby_rock.gdshader).
func _rock(tint := 1.0, moss := 1.0, grain := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ROCK_SHADER
	m.set_shader_parameter("stone_a", Color(0.40, 0.39, 0.37) * tint)
	m.set_shader_parameter("stone_b", Color(0.27, 0.27, 0.29) * tint)
	m.set_shader_parameter("moss_amount", moss)
	m.set_shader_parameter("grain_scale", grain)
	return m


## Flagstones (lobby_floor.gdshader), laid in rings between these radii.
func _flagstones(hole: float, ring_a: float, ring_b: float, moss := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FLOOR_SHADER
	m.set_shader_parameter("hole_radius", hole)
	m.set_shader_parameter("ring_a", ring_a)
	m.set_shader_parameter("ring_b", ring_b)
	m.set_shader_parameter("outer_radius", RADIUS - 0.45)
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
	var body := StaticBody3D.new()
	body.name = "Floors"
	add_child(body)
	# Upper floor: a ring-shaped slab round the hole.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 160
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var am := (a0 + a1) * 0.5
		var i0 := _dir(a0) * HOLE
		var i1 := _dir(a1) * HOLE
		var o0 := _dir(a0) * RADIUS
		var o1 := _dir(a1) * RADIUS
		var dn := Vector3.DOWN * SLAB
		_quad(st, i0, o0, o1, i1, Vector3.UP)
		_quad(st, i0 + dn, o0 + dn, o1 + dn, i1 + dn, Vector3.DOWN)
		_quad(st, o0, o1, o1 + dn, o0 + dn, _dir(am))
		_quad(st, i0, i1, i1 + dn, i0 + dn, -_dir(am))
	var slab := st.commit()
	_mesh(slab, _flagstones(HOLE, INNER_RING, DOOR_RING), Vector3.ZERO)
	var cs := CollisionShape3D.new()
	cs.shape = slab.create_trimesh_shape()
	body.add_child(cs)
	# Lower floor: a full disc, mossier (damp, less trodden).
	var low := CylinderMesh.new()
	low.top_radius = RADIUS
	low.bottom_radius = RADIUS
	low.height = SLAB
	low.radial_segments = 128
	_mesh(low, _flagstones(1.2, HOLE, 11.0, 1.5), Vector3(0.0, LOWER - SLAB * 0.5, 0.0))
	var lcs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = RADIUS
	shape.height = SLAB
	lcs.shape = shape
	lcs.position = Vector3(0.0, LOWER - SLAB * 0.5, 0.0)
	body.add_child(lcs)
	# The rock it was cut from, tapering into the dark below.
	var under := CylinderMesh.new()
	under.top_radius = RADIUS - 0.2
	under.bottom_radius = 3.5
	under.height = 11.0
	under.radial_segments = 64
	under.rings = 6
	_mesh(under, _rock(0.6, 0.5, 0.35), Vector3(0.0, LOWER - SLAB - 5.5, 0.0))
	# Inlaid rings, faintly glowing: the circle of the doors and the inner circle.
	var inlay := StandardMaterial3D.new()
	inlay.albedo_color = Color(0.1, 0.12, 0.16)
	inlay.emission_enabled = true
	inlay.emission = Color(0.35, 0.5, 0.9)
	inlay.emission_energy_multiplier = 0.6
	for r in [DOOR_RING, INNER_RING]:
		var ring := TorusMesh.new()
		ring.inner_radius = r - 0.06
		ring.outer_radius = r + 0.06
		ring.rings = 192
		var mi := _mesh(ring, inlay, Vector3(0.0, -0.02, 0.0))
		mi.scale = Vector3(1.0, 0.25, 1.0)


## A low wall round the edge at height y, solid, so nobody walks off into the void.
func _parapet(y: float) -> void:
	var wall := TorusMesh.new()
	wall.inner_radius = RADIUS - 0.45
	wall.outer_radius = RADIUS
	wall.rings = 160
	var mi := _mesh(wall, _rock(0.85, 1.2), Vector3(0.0, y + 0.2, 0.0))
	mi.scale = Vector3(1.0, 2.2, 1.0)
	var body := StaticBody3D.new()
	add_child(body)
	var n := 72
	for i in n:
		var a := TAU * i / n
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(TAU * RADIUS / n + 0.1, 1.4, 0.5)
		cs.shape = box
		cs.position = _dir(a) * (RADIUS - 0.22) + Vector3.UP * (y + 0.7)
		cs.rotation.y = -a
		body.add_child(cs)


## A ring of round stone arches on pillars standing on the wall at height y0.
## Pillars sit between the arches; the arches are centred on angles
## 0, 1/count, ... of a turn (so one frames the Shadow door). fill > 0 walls
## up the spandrels to that height above y0 (where a floor rests on them).
func _arcade(y0: float, count: int, pillar_h: float, pillar_w: float, depth: float, stones: int,
		fill: float, torch_every: int, torch_h: float, mat: Material, rng: RandomNumberGenerator) -> void:
	var body := StaticBody3D.new()
	body.name = "Arcade"
	add_child(body)
	var chord := 2.0 * ARCH_RING * sin(PI / count)
	var spring := pillar_h + 0.25 # top of the impost block
	var r_in := (chord - pillar_w) * 0.5
	for i in count:
		# a pillar between two arches: plinth, drums, impost
		var a := TAU * (i + 0.5) / count
		var dir := _dir(a)
		var pillar := Node3D.new()
		pillar.position = dir * ARCH_RING + Vector3.UP * y0
		pillar.rotation.y = -a
		add_child(pillar)
		_block(pillar, Vector3(pillar_w + 0.3, 0.35, 1.05), Vector3(0, 0.175, 0), mat, rng, 0.0)
		var y := 0.35
		var n := int(round((pillar_h - 0.35) / 0.72))
		var bh := (pillar_h - 0.35) / n
		for k in n:
			_block(pillar, Vector3(pillar_w, bh - 0.015, 0.8), Vector3(0, y + bh * 0.5, 0), mat, rng, 0.03)
			y += bh
		_block(pillar, Vector3(pillar_w + 0.25, 0.25, 1.0), Vector3(0, pillar_h + 0.125, 0), mat, rng, 0.0)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(pillar_w + 0.3, spring, 1.05)
		cs.shape = box
		cs.position = pillar.position + Vector3.UP * spring * 0.5
		cs.rotation.y = -a
		body.add_child(cs)
		if i % torch_every == 0:
			_sconce(dir * (ARCH_RING - 0.62) + Vector3.UP * (y0 + torch_h), -dir, 0.9)
		# the arch over the gap to the next pillar
		var m := TAU * (i + 1) / count
		var arch := MeshInstance3D.new()
		arch.mesh = _arch_mesh(r_in, depth, 0.8, stones, rng, fill - spring)
		arch.material_override = mat
		arch.position = _dir(m) * ARCH_RING * cos(PI / count) + Vector3.UP * (y0 + spring)
		arch.rotation.y = -m
		add_child(arch)


## Below: a course of long stones over the small arches, under the upper floor.
func _cornice(mat: Material, rng: RandomNumberGenerator) -> void:
	var count := 24
	var chord := 2.0 * ARCH_RING * sin(PI / count)
	for i in count:
		var m := TAU * (i + 1) / count
		# from y = -1 (where the spandrels end) up to the slab's underside
		var at := _dir(m) * ARCH_RING * cos(PI / count) + Vector3.UP * (-1.0 - SLAB) * 0.5
		var b := _block(self, Vector3(chord + 0.06, 1.0 - SLAB, 1.0), at, mat, rng, 0.0)
		b.rotation.y = -m


## A stone railing round the hole, open where the stair begins.
func _balustrade(mat: Material, rng: RandomNumberGenerator) -> void:
	var body := StaticBody3D.new()
	body.name = "Balustrade"
	add_child(body)
	var r := HOLE + 0.2
	var n := 36
	for i in n:
		var a := TAU * (i + 0.5) / n
		var off := wrapf(a - STAIR_START, -PI, PI)
		if off > -0.12 and off < STAIR_LAND + 0.02:
			continue # the way onto the stair
		var seg_len := TAU * r / n
		var b := _block(self, Vector3(seg_len - 0.04, 0.85, 0.3), _dir(a) * r + Vector3.UP * 0.425, mat, rng, 0.0)
		b.rotation.y = -a
		var cap := _block(self, Vector3(seg_len + 0.02, 0.12, 0.4), _dir(a) * r + Vector3.UP * 0.91, mat, rng, 0.0)
		cap.rotation.y = -a
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(seg_len + 0.05, 1.3, 0.4)
		cs.shape = box
		cs.position = _dir(a) * r + Vector3.UP * 0.65
		cs.rotation.y = -a
		body.add_child(cs)


## Height of the stair's walking surface at angle a (from STAIR_START on).
func _stair_y(a: float) -> float:
	var t := a - STAIR_START
	if t <= STAIR_LAND:
		return 0.0
	return LOWER * clampf((t - STAIR_LAND) / STAIR_SPAN, 0.0, 1.0)


## The spiral stair round the rim of the hole: a landing, then solid stone
## steps winding down to the lower floor, with a low wall on the inner side.
## It is walked on as a smooth ramp (the player does not climb steps).
func _stair(mat: Material, rng: RandomNumberGenerator) -> void:
	var wall_in := STAIR_IN + 0.28
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# the landing, then the steps: each a block of stone down to the floor below
	_sector(st, STAIR_START, STAIR_START + STAIR_LAND, wall_in, HOLE - 0.02, LOWER, 0.0, rng)
	for k in STAIR_STEPS:
		var a0 := STAIR_START + STAIR_LAND + STAIR_SPAN * k / STAIR_STEPS
		var a1 := STAIR_START + STAIR_LAND + STAIR_SPAN * (k + 1) / STAIR_STEPS
		var top := _stair_y((a0 + a1) * 0.5)
		_sector(st, a0, a1 + 0.004, wall_in, HOLE - 0.02, LOWER, top, rng)
		# the low inner wall, stepping down with the stair
		_sector(st, a0, a1 + 0.004, STAIR_IN, wall_in, LOWER, top + 0.8, rng)
	_sector(st, STAIR_START, STAIR_START + STAIR_LAND, STAIR_IN, wall_in, LOWER, 0.8, rng)
	_mesh(st.commit(), mat, Vector3.ZERO)
	# collision: the ramp, the inner wall's face, and the stone's sides below
	var faces := PackedVector3Array()
	var segs := 96
	var total := STAIR_LAND + STAIR_SPAN
	for i in segs:
		var a0 := STAIR_START + total * i / segs
		var a1 := STAIR_START + total * (i + 1) / segs
		var y0 := _stair_y(a0)
		var y1 := _stair_y(a1)
		var ramp := [_dir(a0) * wall_in + Vector3.UP * y0, _dir(a0) * HOLE + Vector3.UP * y0,
			_dir(a1) * HOLE + Vector3.UP * y1, _dir(a1) * wall_in + Vector3.UP * y1]
		_face4(faces, ramp)
		for r in [wall_in, STAIR_IN, HOLE]:
			var top0 := y0 + (1.2 if r == wall_in else 0.0)
			var top1 := y1 + (1.2 if r == wall_in else 0.0)
			_face4(faces, [_dir(a0) * r + Vector3.UP * LOWER, _dir(a1) * r + Vector3.UP * LOWER,
				_dir(a1) * r + Vector3.UP * top1, _dir(a0) * r + Vector3.UP * top0])
	# the end face at the top of the stair, down to the lower floor
	_face4(faces, [_dir(STAIR_START) * STAIR_IN + Vector3.UP * LOWER, _dir(STAIR_START) * HOLE + Vector3.UP * LOWER,
		_dir(STAIR_START) * HOLE, _dir(STAIR_START) * STAIR_IN])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "Stair"
	add_child(body)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)


func _face4(faces: PackedVector3Array, q: Array) -> void:
	faces.append_array(PackedVector3Array([q[0], q[1], q[2], q[0], q[2], q[3]]))


## A block shaped like a slice of a ring: angles a0..a1, radii r0..r1,
## heights y0..y1, flat-shaded, with a vertex colour of its own.
func _sector(st: SurfaceTool, a0: float, a1: float, r0: float, r1: float, y0: float, y1: float, rng: RandomNumberGenerator) -> void:
	st.set_color(Color(rng.randf(), 0.0, 0.0))
	var segs := maxi(1, int(ceil((a1 - a0) / 0.12)))
	for i in segs:
		var b0 := lerpf(a0, a1, float(i) / segs)
		var b1 := lerpf(a0, a1, float(i + 1) / segs)
		var bm := (b0 + b1) * 0.5
		var lo := Vector3.UP * y0
		var hi := Vector3.UP * y1
		_quad(st, _dir(b0) * r0 + hi, _dir(b0) * r1 + hi, _dir(b1) * r1 + hi, _dir(b1) * r0 + hi, Vector3.UP)
		_quad(st, _dir(b0) * r1 + lo, _dir(b1) * r1 + lo, _dir(b1) * r1 + hi, _dir(b0) * r1 + hi, _dir(bm))
		_quad(st, _dir(b0) * r0 + lo, _dir(b1) * r0 + lo, _dir(b1) * r0 + hi, _dir(b0) * r0 + hi, -_dir(bm))
	var t0 := _dir(a0 - PI * 0.5) # -tangent at a0
	var t1 := _dir(a1 + PI * 0.5)
	_quad(st, _dir(a0) * r0 + Vector3.UP * y0, _dir(a0) * r1 + Vector3.UP * y0, _dir(a0) * r1 + Vector3.UP * y1, _dir(a0) * r0 + Vector3.UP * y1, t0)
	_quad(st, _dir(a1) * r0 + Vector3.UP * y0, _dir(a1) * r1 + Vector3.UP * y0, _dir(a1) * r1 + Vector3.UP * y1, _dir(a1) * r0 + Vector3.UP * y1, t1)


## A few stones that fell long ago, by the wall at height y.
func _rubble(y: float, count: int, mat: Material, rng: RandomNumberGenerator) -> void:
	for k in count:
		var a := rng.randf() * TAU
		var r := rng.randf_range(RADIUS - 1.6, RADIUS - 0.8)
		var s := rng.randf_range(0.18, 0.4)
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


## A torch on an iron arm, fixed to the inner face of a pillar (out = into the lobby).
func _sconce(at: Vector3, out: Vector3, energy: float) -> void:
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.1, 0.09, 0.09)
	iron.metallic = 0.6
	iron.roughness = 0.6
	var plate := BoxMesh.new()
	plate.size = Vector3(0.22, 0.45, 0.04)
	var pl := _mesh(plate, iron, at - out * 0.2 + Vector3.DOWN * 0.25)
	pl.look_at_from_position(pl.position, pl.position + out)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.05, 0.05, 0.32)
	var am := _mesh(arm, iron, at - out * 0.07 + Vector3.DOWN * 0.17)
	am.look_at_from_position(am.position, am.position + out + Vector3.UP * 0.6)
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
	light.position = at + Vector3.UP * 0.36 + out * 0.15
	add_child(light)
	_torches.append(light)


## Flickering flames: additive, camera-facing particles rising and fading.
func _flame(at: Vector3, size: float) -> void:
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
