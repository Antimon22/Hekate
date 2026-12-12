extends Node3D
## The lobby: a round stone island floating under the stars, lit by torches
## and a fire bowl in the middle. Around its edge stand the doors to the
## worlds (Portal): Shadow, and sealed ones for worlds still to come.
## Everything but the environment, the moon and the player is built here.

const RADIUS := 12.0
const DOOR_RING := 9.0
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
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		_torch(Vector3(sin(a), 0.0, -cos(a)) * (RADIUS - 0.7), 2.1, 0.9)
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


func _stone(color: Color, scale := 0.25) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	var tex := NoiseTexture2D.new()
	var n := FastNoiseLite.new()
	n.frequency = 0.05
	n.fractal_octaves = 4
	tex.noise = n
	tex.seamless = true
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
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
	_mesh(top, _stone(Color(0.33, 0.32, 0.34), 0.35), Vector3(0.0, -0.3, 0.0))
	# The rock it was cut from, tapering into the dark below.
	var under := CylinderMesh.new()
	under.top_radius = RADIUS - 0.2
	under.bottom_radius = 2.5
	under.height = 9.0
	under.radial_segments = 48
	under.rings = 6
	_mesh(under, _stone(Color(0.2, 0.19, 0.2), 0.12), Vector3(0.0, -0.6 - 4.5, 0.0))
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
	var mi := _mesh(wall, _stone(Color(0.28, 0.27, 0.29), 0.5), Vector3(0.0, 0.2, 0.0))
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


func _torch(at: Vector3, height: float, energy: float) -> void:
	var post := CylinderMesh.new()
	post.top_radius = 0.09
	post.bottom_radius = 0.13
	post.height = height
	_mesh(post, _stone(Color(0.22, 0.2, 0.2), 0.6), at + Vector3.UP * height * 0.5)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.2
	cup.bottom_radius = 0.1
	cup.height = 0.18
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.1, 0.09, 0.09)
	iron.metallic = 0.6
	iron.roughness = 0.6
	_mesh(cup, iron, at + Vector3.UP * (height + 0.09))
	_flame(at + Vector3.UP * (height + 0.16), 0.5)
	var light := OmniLight3D.new()
	light.light_color = FIRE
	light.light_energy = energy
	light.set_meta("base", energy)
	light.omni_range = 9.0
	light.shadow_enabled = false
	light.position = at + Vector3.UP * (height + 0.45)
	add_child(light)
	_torches.append(light)


## The fire in the middle: a wide stone bowl on a plinth.
func _fire_bowl() -> void:
	var plinth := CylinderMesh.new()
	plinth.top_radius = 0.55
	plinth.bottom_radius = 0.75
	plinth.height = 0.7
	_mesh(plinth, _stone(Color(0.3, 0.29, 0.31), 0.6), Vector3(0.0, 0.35, 0.0))
	var bowl := CylinderMesh.new()
	bowl.top_radius = 0.9
	bowl.bottom_radius = 0.45
	bowl.height = 0.35
	_mesh(bowl, _stone(Color(0.24, 0.23, 0.25), 0.6), Vector3(0.0, 0.87, 0.0))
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
