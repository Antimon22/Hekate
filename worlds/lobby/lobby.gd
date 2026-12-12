extends Node3D
## The lobby: a round island of old flagstones floating under the stars, ringed
## by eight mossy stone arches, lit by torches on the pillars and a fire bowl
## in the middle. In front of the arches stand the doors to the worlds.
## Everything but the environment, the moon and the player is built here.

const RADIUS := 12.0
const DOOR_RING := 9.0
## The arcade's pillars stand on the wall, between the arches.
const ARCH_RING := 11.45
const ARCHES := 8
const PILLAR_H := 3.2
const PILLAR_W := 0.9
const FLOOR_SHADER := preload("res://worlds/lobby/lobby_floor.gdshader")
const ROCK_SHADER := preload("res://worlds/lobby/lobby_rock.gdshader")
## Doors around the ring: angle (degrees, 0 = straight ahead from the start), world, glow, sealed.
const DOORS := [
	[0.0, "shadow", Color(0.45, 0.62, 1.0), false],
	[-95.0, "highsea", Color(0.3, 0.75, 0.85), false],
	[95.0, "monster", Color(0.62, 0.35, 1.0), false], # password door (HouseDoor)
]
const FIRE := Color(1.0, 0.55, 0.22)

@onready var player: Player = $Player
@onready var moon: DirectionalLight3D = $MoonLight
var _torches: Array[OmniLight3D] = []
var _door: HouseDoor ## the locked door to City of Life
## The password was entered once: the door stays open for this run.
static var _door_open := false
var _t := 0.0


func _ready() -> void:
	FX.moon_light = moon
	_build_island()
	_build_parapet()
	_build_arcade()
	_fire_bowl()
	for d in DOORS:
		var a := deg_to_rad(d[0])
		if d[1] == "monster":
			_password_door(Vector3(sin(a), 0.0, -cos(a)) * DOOR_RING, -a)
			continue
		var door := Portal.new()
		door.target = d[1]
		door.glow = d[2]
		door.sealed = d[3]
		if d[3]:
			door.title = "?"
		door.position = Vector3(sin(a), 0.0, -cos(a)) * DOOR_RING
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


## Fresh start: by the fire, looking at the Shadow door. Back from a world:
## just in front of that world's door, stepping away from it.
func _place_player() -> void:
	var from := Worlds.arrived_from()
	var at := Vector3(0.0, 0.05, 4.0)
	var yaw := 0.0
	for d in DOORS:
		if d[1] == from and not from.is_empty():
			var a := deg_to_rad(d[0])
			at = Vector3(sin(a), 0.0, -cos(a)) * (DOOR_RING - 2.2) + Vector3.UP * 0.05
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
	# Safety: whoever falls off the island comes back by the fire.
	if player.global_position.y < -30.0:
		player.global_position = Vector3(0.0, 0.5, 4.0)
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()


## Joined on top of another player (both start by the fire): step aside.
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


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_island() -> void:
	var top := CylinderMesh.new()
	top.top_radius = RADIUS
	top.bottom_radius = RADIUS
	top.height = 0.6
	top.radial_segments = 96
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = FLOOR_SHADER
	floor_mat.set_shader_parameter("outer_radius", RADIUS - 0.45)
	_mesh(top, floor_mat, Vector3(0.0, -0.3, 0.0))
	# The rock it was cut from, tapering into the dark below.
	var under := CylinderMesh.new()
	under.top_radius = RADIUS - 0.2
	under.bottom_radius = 2.5
	under.height = 9.0
	under.radial_segments = 48
	under.rings = 6
	_mesh(under, _rock(0.6, 0.5, 0.35), Vector3(0.0, -0.6 - 4.5, 0.0))
	var body := StaticBody3D.new()
	add_child(body)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = RADIUS
	shape.height = 0.6
	cs.shape = shape
	cs.position = Vector3(0.0, -0.3, 0.0)
	body.add_child(cs)
	# Inlaid rings, faintly glowing: the circle of the doors and the inner circle.
	var inlay := StandardMaterial3D.new()
	inlay.albedo_color = Color(0.1, 0.12, 0.16)
	inlay.emission_enabled = true
	inlay.emission = Color(0.35, 0.5, 0.9)
	inlay.emission_energy_multiplier = 0.6
	for r in [DOOR_RING, 4.0]:
		var ring := TorusMesh.new()
		ring.inner_radius = r - 0.06
		ring.outer_radius = r + 0.06
		ring.rings = 128
		var mi := _mesh(ring, inlay, Vector3(0.0, -0.02, 0.0))
		mi.scale = Vector3(1.0, 0.25, 1.0)


## A low wall round the edge, solid, so nobody walks off into the void.
func _build_parapet() -> void:
	var wall := TorusMesh.new()
	wall.inner_radius = RADIUS - 0.45
	wall.outer_radius = RADIUS
	wall.rings = 96
	var mi := _mesh(wall, _rock(0.85, 1.2), Vector3(0.0, 0.2, 0.0))
	mi.scale = Vector3(1.0, 2.2, 1.0)
	var body := StaticBody3D.new()
	add_child(body)
	var n := 48
	for i in n:
		var a := TAU * i / n
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(TAU * RADIUS / n + 0.1, 1.4, 0.5)
		cs.shape = box
		cs.position = Vector3(sin(a), 0.0, -cos(a)) * (RADIUS - 0.22) + Vector3.UP * 0.7
		cs.rotation.y = -a
		body.add_child(cs)


## Eight round stone arches on pillars around the edge, each framing a
## view out into the night (and the door standing in front of it).
func _build_arcade() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var mat := _rock()
	var body := StaticBody3D.new()
	body.name = "Arcade"
	add_child(body)
	var chord := 2.0 * ARCH_RING * sin(PI / ARCHES)
	var spring := PILLAR_H + 0.25 # top of the impost block
	var r_in := (chord - PILLAR_W) * 0.5
	for i in ARCHES:
		# a pillar between two arches: plinth, four drums, impost
		var a := TAU * (i + 0.5) / ARCHES
		var dir := Vector3(sin(a), 0.0, -cos(a))
		var pillar := Node3D.new()
		pillar.position = dir * ARCH_RING
		pillar.rotation.y = -a
		add_child(pillar)
		_block(pillar, Vector3(1.2, 0.35, 1.05), Vector3(0, 0.175, 0), mat, rng, 0.0)
		var y := 0.35
		var n := 4
		var bh := (PILLAR_H - 0.35) / n
		for k in n:
			_block(pillar, Vector3(PILLAR_W, bh - 0.015, 0.8), Vector3(0, y + bh * 0.5, 0), mat, rng, 0.03)
			y += bh
		_block(pillar, Vector3(1.15, 0.25, 1.0), Vector3(0, PILLAR_H + 0.125, 0), mat, rng, 0.0)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.2, spring, 1.05)
		cs.shape = box
		cs.position = pillar.position + Vector3.UP * spring * 0.5
		cs.rotation.y = -a
		body.add_child(cs)
		_sconce(dir * (ARCH_RING - 0.62) + Vector3.UP * 2.35, -dir, 0.9)
		# the arch over the gap to the next pillar
		var m := TAU * (i + 1) / ARCHES
		var arch := MeshInstance3D.new()
		arch.mesh = _arch_mesh(r_in, 0.72, 0.8, 15, rng)
		arch.material_override = mat
		arch.position = Vector3(sin(m), 0.0, -cos(m)) * ARCH_RING * cos(PI / ARCHES) + Vector3.UP * spring
		arch.rotation.y = -m
		add_child(arch)
	# a few stones that fell long ago, by the wall
	for k in 7:
		var a := rng.randf() * TAU
		var r := rng.randf_range(RADIUS - 1.6, RADIUS - 0.8)
		var s := rng.randf_range(0.18, 0.4)
		var b := _block(self, Vector3(s * 1.4, s, s), Vector3(sin(a), 0.0, -cos(a)) * r + Vector3.UP * s * 0.35, mat, rng, 0.0)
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
func _arch_mesh(r_in: float, depth: float, thick: float, count: int, rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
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


## The fire in the middle: a wide stone bowl on a plinth.
func _fire_bowl() -> void:
	var plinth := CylinderMesh.new()
	plinth.top_radius = 0.55
	plinth.bottom_radius = 0.75
	plinth.height = 0.7
	_mesh(plinth, _rock(0.9, 0.5), Vector3(0.0, 0.35, 0.0))
	var bowl := CylinderMesh.new()
	bowl.top_radius = 0.9
	bowl.bottom_radius = 0.45
	bowl.height = 0.35
	_mesh(bowl, _rock(0.7, 0.0), Vector3(0.0, 0.87, 0.0))
	var body := StaticBody3D.new()
	add_child(body)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.85
	shape.height = 1.05
	cs.shape = shape
	cs.position = Vector3(0.0, 0.52, 0.0)
	body.add_child(cs)
	_flame(Vector3(0.0, 1.0, 0.0), 1.6)
	var light := OmniLight3D.new()
	light.light_color = FIRE
	light.light_energy = 2.4
	light.set_meta("base", 2.4)
	light.omni_range = 14.0
	light.shadow_enabled = true
	light.position = Vector3(0.0, 1.8, 0.0)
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
