extends Node3D
## The lobby: the top of the stone tower on the mountain in Shadow. Shadow
## puts it on its StoneTower (a child of it, so everything here is in the
## tower's own space: floor at y 0, the Shadow door toward -Z, which Shadow
## turns toward the field). The doors to the worlds stand round the ring of
## arches, the password door to City of Life among them, and a stained glass
## orb with a wild fire floats over the hole. Worlds.travel("lobby") brings
## you up here (Shadow's arrive()), in front of the door you came through.

## Doors around the ring: angle (degrees, 0 = straight ahead from the start), world, glow, sealed.
const DOORS := [
	[0.0, "shadow", Color(0.45, 0.62, 1.0), false], # down to the field
	[-95.0, "highsea", Color(0.3, 0.75, 0.85), false],
	[95.0, "monster", Color(0.62, 0.35, 1.0), false], # password door (HouseDoor)
]
const DOOR_RING := StoneTower.DOOR_RING
const FIRE := StoneTower.FIRE
## The stained glass orb floating over the hole, a wild fire inside.
const ORB_AT := Vector3(0.0, 6.2, 0.0)
const ORB_R := 1.5
const ORB_BACK := preload("res://worlds/shadow/lobby/lobby_orb_back.gdshader")
const ORB_FRONT := preload("res://worlds/shadow/lobby/lobby_orb_front.gdshader")
const ORB_FLAME := preload("res://worlds/shadow/lobby/lobby_orb_flame.gdshader")
## Fresh start: between the hole and the wall, looking across the hole.
const START := Vector3(0.0, 0.05, 11.8) # in front of where the ramp comes up behind you

var tower: StoneTower
var _door: HouseDoor ## the locked door to City of Life
## The password was entered once: the door stays open for this run.
static var _door_open := false
var _t := 0.0
var _orb: Node3D ## floats over the hole
var _orb_glass: Node3D ## turns slowly
var _orb_light: OmniLight3D
var _orb_mats: Array[ShaderMaterial] = []


func _ready() -> void:
	tower = get_parent() as StoneTower
	_fire_orb()
	for d in DOORS:
		var a := deg_to_rad(d[0])
		if d[1] == "monster":
			_password_door(_dir(a) * DOOR_RING, -a)
			continue
		var door := Portal.new()
		door.name = "Door_" + d[1]
		door.target = d[1]
		door.glow = d[2]
		door.sealed = d[3]
		if d[3]:
			door.title = "?"
		door.position = _dir(a) * DOOR_RING
		door.rotation.y = -a # its front (+Z) faces the middle
		add_child(door)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--doorshots=") and not get_tree().root.has_node("DoorTests"):
			var t := preload("res://worlds/shadow/lobby/door_tests.gd").new()
			t.name = "DoorTests"
			t.dir = a.trim_prefix("--doorshots=")
			get_tree().root.add_child.call_deferred(t) # outlives the world
		if a.begins_with("--lobbyshots=") and not get_tree().root.has_node("LobbyShots"):
			var s := preload("res://worlds/shadow/lobby/lobby_shots.gd").new()
			s.name = "LobbyShots"
			s.dir = a.trim_prefix("--lobbyshots=")
			s.lobby = self
			add_child.call_deferred(s)


## Horizontal direction for an angle around the tower (0 = -Z, like the doors).
static func _dir(a: float) -> Vector3:
	return Vector3(sin(a), 0.0, -cos(a))


## Where to put the player arriving here from world `from` ("" = fresh
## start): [global position, yaw]. In front of that world's door, stepping
## away from it; else at START, looking across the hole.
func arrival(from: String) -> Array:
	var at := START
	var yaw := 0.0
	for d in DOORS:
		if d[1] == from and not from.is_empty():
			var a := deg_to_rad(d[0])
			at = _dir(a) * (DOOR_RING - 1.8) + Vector3.UP * 0.05
			yaw = -a + PI
	for c in get_children(): # no travel the moment you step out (as when a world loads)
		if c is Portal or c is HouseDoor:
			c._ready_at = Time.get_ticks_msec() + 1500
	return [to_global(at), yaw + global_rotation.y]


## The fresh start spot in the world (for the safety net).
func start_global() -> Vector3:
	return to_global(START)


## Is this point up here, on the tower's top (or fallen into it)?
func holds(p: Vector3) -> bool:
	var l := to_local(p)
	return Vector2(l.x, l.z).length() < StoneTower.RADIUS + 2.0 and l.y > -StoneTower.BASEMENTS * StoneTower.STOREY - 10.0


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


## Another player entered the password (Shadow passes it on).
func net_event(event: String, _from_id: int, _args: Array) -> void:
	if event == "monster_door":
		_door_open = true
		_door.unlock()


func _process(delta: float) -> void:
	_t += delta
	# the orb: hovers, turns slowly, its fire flickers wildly
	_orb.position = ORB_AT + Vector3(0.12 * sin(_t * 0.37), 0.18 * sin(_t * 0.61), 0.12 * cos(_t * 0.29))
	_orb_glass.rotation = Vector3(0.18 * sin(_t * 0.13), _t * 0.12, 0.0)
	var fl := 0.8 + 0.12 * sin(_t * 7.3) + 0.1 * sin(_t * 17.9 + 1.3) + 0.08 * sin(_t * 31.0 + 0.4)
	_orb_light.light_energy = 6.0 * fl
	_orb_light.light_color = FIRE.lerp(Color(1.0, 0.32, 0.12), 0.5 + 0.5 * sin(_t * 3.1))
	for m in _orb_mats:
		m.set_shader_parameter("fire", fl)


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node = self) -> MeshInstance3D:
	return tower._mesh(mesh, mat, pos, parent)


## The stained glass orb: two shells of the same sphere, the far side drawn
## first, then the fire, then the near side (render_priority), so the flames
## show through the coloured panes. A flickering light inside.
func _fire_orb() -> void:
	_orb = Node3D.new()
	_orb.name = "FireOrb"
	_orb.position = ORB_AT
	add_child(_orb)
	_orb_glass = Node3D.new()
	_orb.add_child(_orb_glass)
	var sphere := SphereMesh.new()
	sphere.radius = ORB_R
	sphere.height = ORB_R * 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	for i in 2:
		var m := ShaderMaterial.new()
		m.shader = ORB_BACK if i == 0 else ORB_FRONT
		m.render_priority = -1 if i == 0 else 1
		_orb_mats.append(m)
		var mi := _mesh(sphere, m, Vector3.ZERO, _orb_glass)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# iron caps at the poles, where it was blown and closed
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.1, 0.09, 0.09)
	iron.metallic = 0.6
	iron.roughness = 0.5
	for y in [-1.0, 1.0]:
		var cap := CylinderMesh.new()
		cap.top_radius = 0.3 if y > 0 else 0.36
		cap.bottom_radius = 0.36 if y > 0 else 0.3
		cap.height = 0.14
		var ci := _mesh(cap, iron, Vector3.UP * y * (ORB_R - 0.05), _orb_glass)
		ci.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wild_fire(_orb)
	_orb_light = OmniLight3D.new()
	_orb_light.light_color = FIRE
	_orb_light.light_energy = 3.2
	_orb_light.omni_range = 24.0
	_orb_light.omni_attenuation = 1.3
	_orb_light.shadow_enabled = true
	tower._fade(_orb_light)
	_orb.add_child(_orb_light)


## The fire in the orb: a tall flame (lobby_orb_flame.gdshader, a wide
## orange one and a hot core before it, each flickering on its own), small
## flames dancing at its foot, embers whirling.
func _wild_fire(parent: Node3D) -> void:
	for i in 2:
		var quad := QuadMesh.new()
		quad.size = Vector2(1.5, 2.3) if i == 0 else Vector2(0.95, 1.6)
		var m := ShaderMaterial.new()
		m.shader = ORB_FLAME
		m.set_shader_parameter("seed", 0.0 if i == 0 else 3.7)
		m.set_shader_parameter("strength", 2.4 if i == 0 else 3.6)
		_orb_mats.append(m)
		var q := _mesh(quad, m, Vector3(0.0, -0.95 + quad.size.y * 0.5, 0.0), parent)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.sorting_offset = 0.01 * i # the core in front of the wide flame
	for kind in 2: # 0: little flames at the foot, 1: embers
		var flames := kind == 0
		var p := GPUParticles3D.new()
		p.amount = 36 if flames else 60
		p.lifetime = 0.4 if flames else 1.3
		p.local_coords = true
		p.position = Vector3.DOWN * (0.85 if flames else 0.3)
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.3 if flames else 0.6
		pm.direction = Vector3.UP
		pm.spread = 25.0 if flames else 180.0
		pm.initial_velocity_min = 0.4 if flames else 0.2
		pm.initial_velocity_max = 1.0 if flames else 0.7
		pm.gravity = Vector3(0.0, 1.5 if flames else 0.0, 0.0)
		pm.damping_min = 0.0 if flames else 0.3
		pm.damping_max = 0.0 if flames else 0.6
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 2.0
		pm.turbulence_noise_scale = 1.2
		pm.turbulence_noise_speed = Vector3(0.0, 1.5, 0.0)
		pm.turbulence_influence_min = 0.15 if flames else 0.4
		pm.turbulence_influence_max = 0.35 if flames else 0.8
		pm.scale_min = 0.6 if flames else 0.5
		pm.scale_max = 1.4 if flames else 1.0
		var curve := CurveTexture.new()
		var c := Curve.new()
		if flames:
			c.add_point(Vector2(0.0, 0.5))
			c.add_point(Vector2(0.2, 1.0))
			c.add_point(Vector2(1.0, 0.0))
		else:
			c.add_point(Vector2(0.0, 1.0))
			c.add_point(Vector2(1.0, 0.2))
		curve.curve = c
		pm.scale_curve = curve
		var ramp := GradientTexture1D.new()
		var g := Gradient.new()
		if flames:
			g.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
			g.set_color(1, Color(0.3, 0.04, 0.01, 0.0))
			g.add_point(0.25, Color(1.0, 0.6, 0.15, 0.95))
			g.add_point(0.6, Color(0.9, 0.22, 0.04, 0.7))
		else:
			g.set_color(0, Color(1.0, 0.8, 0.4, 1.0))
			g.set_color(1, Color(1.0, 0.25, 0.05, 0.0))
		ramp.gradient = g
		pm.color_ramp = ramp
		p.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (0.3 if flames else 0.05)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = StoneTower._soft_dot()
		mat.albedo_color = Color(0.9, 0.9, 0.9) if flames else Color(3.0, 3.0, 3.0)
		quad.material = mat
		p.draw_pass_1 = quad
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
		parent.add_child(p)

