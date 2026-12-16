extends Node3D
## Highsea: open water to every horizon and a small clinker rowboat adrift
## on it, lying across the wind and the waves as a drifting boat does. You
## arrive through a door on the boat, which sinks away a few seconds later.
## The wind blows all the time; F1 calls up a storm (and sends it away),
## F2 calls the leviathan: each press another way (ten of them,
## in random order: leviathan.gd).

const Waves := preload("res://worlds/highsea/waves.gd")
const Boat := preload("res://worlds/highsea/boat.gd")
const DOOR_T := 0.76 ## where along the boat the arrival door stands (0 bow, 1 stern)
const SPAWN_AHEAD := 1.4 ## you step out this far in front of it

@onready var player: Player = $Player
@onready var sun: DirectionalLight3D = $Sun
@onready var env: Environment = $WorldEnvironment.environment
var sea: Node3D
var boat: Boat
var weather: Node3D
var life: Node3D
var leviathan: Node3D
var _spray: GPUParticles3D
## Wave clock, the same on every computer (from the system clock), so all
## players see the same waves.
var _time := 0.0
var _boat_at := Vector3.ZERO
var _yaw := 0.0
var _bow_prev := Vector3.ZERO
var _spray_cool := 0.0
var _next_visit := -1 ## tests: the leviathan's next way (leviathan.gd); -1 = by chance
var _ways_left: Array[int] = [] ## every way comes once, shuffled, before any comes again
var _last_way := -1
var _shove := Vector3.ZERO ## the boat pushed over the water, dying down
var _share_t := 0.0
var _known_players := 0
const SHARE_EVERY := 2.0 ## seconds between telling the others how the sea stands


func _ready() -> void:
	FX.moon_light = sun
	player.floor_snap_length = 0.5 # stay on the deck as it drops away
	_time = fmod(Time.get_unix_time_from_system(), 3600.0)
	sea = preload("res://worlds/highsea/sea.gd").new()
	sea.name = "Sea"
	add_child(sea)
	weather = preload("res://worlds/highsea/weather.gd").new()
	weather.name = "Weather"
	weather.env = env
	weather.sun = sun
	add_child(weather)
	boat = Boat.new()
	boat.name = "Boat"
	add_child(boat)
	life = preload("res://worlds/highsea/sea_life.gd").new()
	life.name = "SeaLife"
	life.boat = boat
	add_child(life)
	life.setup(sea.caustic_tex, Waves.wind_dir())
	leviathan = preload("res://worlds/highsea/leviathan.gd").new()
	leviathan.name = "Leviathan"
	leviathan.boat = boat
	leviathan.happened.connect(_leviathan_does)
	add_child(leviathan)
	_yaw = _beam_on()
	_float(0.0)
	_bow_prev = boat.point(Vector3(0.0, Boat.sheer(0.0), Boat.z_at(0.0)))
	_lobby_door()
	_place_player()
	_make_spray()
	var key := HomeKey.new()
	key.name = "HomeKey"
	key.distance = 1.6 # stays on the boat
	boat.add_child(key) # the door it calls up stands on the boat and rides along
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--highseanet="):
			add_child(preload("res://worlds/highsea/highsea_nettest.gd").new())
		if a.begins_with("--levshots="):
			var l := preload("res://worlds/highsea/leviathan_tests.gd").new()
			l.dir = a.trim_prefix("--levshots=")
			add_child(l)
		if a.begins_with("--highseashots="):
			var t := preload("res://worlds/highsea/highsea_tests.gd").new()
			t.dir = a.trim_prefix("--highseashots=")
			add_child(t)


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and not Net.typing:
		if k.keycode == KEY_F1:
			toggle_storm()
		elif k.keycode == KEY_F2:
			send_leviathan()


## The leviathan comes, every time another way.
func send_leviathan() -> void:
	if leviathan.active:
		return
	var how := _next_visit
	if how < 0:
		if _ways_left.is_empty():
			_ways_left.assign(range(10))
			_ways_left.shuffle()
			if _ways_left.back() == _last_way: # never the same twice running
				_ways_left.push_front(_ways_left.pop_back())
		how = _ways_left.pop_back()
	_next_visit = -1
	_last_way = how
	var yaw := boat.global_rotation.y
	var any := 1.0 if randf() < 0.5 else -1.0
	# The side away from the sun: the light falls on whatever comes up there.
	var lit := -1.0 if boat.global_basis.x.dot(sun.global_basis.z) > 0.0 else 1.0
	var angle := randf() * TAU
	var offset := randf_range(-4.0, 4.0)
	match how:
		leviathan.BESIDE, leviathan.HUMPS, leviathan.TAIL:
			# Along the boat's side, so you see its whole length go by.
			angle = yaw + (PI if randf() < 0.5 else 0.0) + randf_range(-0.12, 0.12)
			offset = (14.0 if how == leviathan.HUMPS else 9.5) * any
		leviathan.RISE:
			angle = yaw
			offset = lit
		leviathan.CHASE:
			angle = yaw + PI # from astern toward the bow
			offset = any
		leviathan.LEAP, leviathan.RAM:
			# Square to the boat, coming from the lit side.
			angle = yaw - lit * PI * 0.5
			offset = 1.0
		leviathan.LURK:
			angle = yaw + (PI if randf() < 0.5 else 0.0)
			offset = any
	_leviathan_pass(angle, offset, how)
	Net.send_event("leviathan", [angle, offset, how])


func _leviathan_pass(angle: float, offset: float, how := 0) -> void:
	leviathan.visit(boat.global_position, angle, offset, how)


## What the leviathan does to the boat and to whoever stands in it.
func _leviathan_does(what: String, at: Vector3, strength: float) -> void:
	var away := boat.global_position - at
	away.y = 0.0
	var dist := away.length()
	away = away.normalized()
	# The same push in the boat's own frame: to the side it rolls, lengthwise it pitches.
	var own := boat.global_basis.inverse() * away
	match what:
		"roar":
			FX.shake.emit(1.5)
			boat.kick(-own.x * 0.75, own.z * 0.3, -0.5)
			_shove += away * 2.2
		"hit":
			FX.shake.emit(1.2)
			boat.kick(-own.x * 1.0, own.z * 0.35, 1.3)
			_shove += away * 3.2
		"splash":
			var near := strength * (1.0 - smoothstep(8.0, 45.0, dist))
			FX.shake.emit(near * 0.8)
			boat.kick(-own.x * 0.5 * near, own.z * 0.2 * near, 0.6 * near)


func toggle_storm() -> void:
	var on: bool = not weather.storm_coming()
	weather.set_storm(on)
	Net.send_event("storm", [on])


## From the other players: the storm, the giant, and the shared sea.
func net_event(event: String, from_id: int, args: Array) -> void:
	if event == "storm" and not args.is_empty():
		weather.set_storm(bool(args[0]))
	elif event == "leviathan" and args.size() >= 2:
		_leviathan_pass(float(args[0]), float(args[1]), int(args[2]) if args.size() > 2 else 0)
	elif event == "sea" and args.size() >= 5:
		# Everyone shares one sea, one boat and one sky: the player with the
		# lowest id (the host, if here) keeps them, the others follow.
		if from_id < multiplayer.get_unique_id():
			_follow_sea(float(args[0]), Vector3(float(args[1]), 0.0, float(args[2])), [args[3], args[4]])


## Every couple of seconds, and at once when someone new shows up here:
## tell the others how the sea stands here.
func _share_sea(delta: float) -> void:
	if not Net.is_online():
		return
	_share_t -= delta
	var n := Net.puppets().size()
	if n > _known_players:
		_share_t = 0.0
	_known_players = n
	if _share_t > 0.0:
		return
	_share_t = SHARE_EVERY
	var st: Array = weather.state()
	Net.send_event("sea", [_time, _boat_at.x, _boat_at.z, st[0], st[1]])


func _follow_sea(time: float, at: Vector3, storm_state: Array) -> void:
	# The wave clock (computer clocks differ a little): jump if far off,
	# otherwise ease over so the waves don't hitch.
	var dt := time - _time
	if absf(dt) > 1.0:
		_time = time
	else:
		_time += dt * 0.3
	# The boat: if it is far off, move it there at once and take along
	# whoever stands in it; small differences are evened out slowly.
	var off := at - _boat_at
	if off.length() > 2.0:
		var on_board := Vector2(player.global_position.x - boat.global_position.x,
			player.global_position.z - boat.global_position.z).length() < Boat.LENGTH * 0.7
		_boat_at = at
		_float(0.0)
		if on_board:
			player.global_position += off
			player.reset_physics_interpolation()
	else:
		_boat_at += off * 0.5
	weather.apply_state(storm_state)


func _physics_process(delta: float) -> void:
	_time += delta
	var s: float = weather.storm
	# Drift downwind, slowly turning to lie across the wind, swaying.
	_boat_at += (Waves.wind_dir() * lerpf(0.25, 1.4, s) + _shove) * delta
	_shove *= exp(-delta * 1.1)
	var sway := sin(_time * 0.11) * lerpf(0.12, 0.3, s) + sin(_time * 0.037) * 0.08
	_yaw = lerp_angle(_yaw, _beam_on() + sway, 1.0 - exp(-delta * 0.3))
	_float(delta)
	_spray_check(delta, s)
	_share_sea(delta)
	# Overboard: back on the boat.
	var p := player.global_position
	if p.y < Waves.height(p.x, p.z, _time, s) - 2.5:
		_place_player(false)


func _process(delta: float) -> void:
	var s: float = weather.storm
	var sky_light := Color(0.42, 0.52, 0.66).lerp(Color(0.07, 0.075, 0.08), s)
	sea.update(_time, s, sun, sky_light)
	life.storm = s
	leviathan.wave_time = _time
	leviathan.storm = s
	life.update(delta, _time, sun.global_basis.z)
	sea.material.set_shader_parameter("boat_inv", Projection(boat.global_transform.affine_inverse()))
	var sh: Array = leviathan.shade()
	sea.material.set_shader_parameter("shade_a", sh[0])
	sea.material.set_shader_parameter("shade_b", sh[1])
	# The groan swells as it comes close under the boat.
	var near := 0.0
	if leviathan.active:
		var d := Vector2(leviathan.global_position.x - boat.global_position.x,
			leviathan.global_position.z - boat.global_position.z).length()
		near = (1.0 - smoothstep(10.0, 90.0, d)) * leviathan.presence()
	weather.audio.groan = near
	# The school flees deep while it passes.
	life.fright = near
	# Pennant: streams downwind (in the boat's own frame), flaps harder in a gale.
	var w := boat.global_basis.inverse() * Waves.wind_dir()
	boat.pennant.rotation.y = atan2(-w.z, w.x)
	boat.pennant_mat.set_shader_parameter("strength", clampf(weather.wind_speed / 24.0, 0.15, 1.0))
	boat.lantern_light.light_energy = lerpf(0.5, 1.6, weather.storm) * (0.92 + 0.08 * sin(_time * 13.0))


## The yaw at which the boat lies across the wind (its side to the waves).
func _beam_on() -> float:
	var w := Waves.wind_dir()
	return atan2(-w.x, -w.z) + PI * 0.5


func _float(delta: float) -> void:
	var s: float = weather.storm
	var t := _time
	var w := Basis(Vector3.UP, _yaw).inverse() * Waves.wind_dir()
	var heel := -w.x * lerpf(0.02, 0.09, s) * clampf(weather.wind_speed / 20.0, 0.3, 1.3)
	boat.ride(func(x: float, z: float) -> float: return Waves.height(x, z, t, s),
		_boat_at, _yaw, heel, delta)


## Spray when the bow drives down into the water.
func _spray_check(delta: float, s: float) -> void:
	_spray_cool -= delta
	var bow := boat.point(Vector3(0.0, Boat.sheer(0.0), Boat.z_at(0.03)))
	var vy := (bow.y - _bow_prev.y) / maxf(delta, 0.001)
	_bow_prev = bow
	var water := Waves.height(bow.x, bow.z, _time, s)
	if _spray_cool <= 0.0 and vy < -1.3 and bow.y - water < 0.55:
		_spray_cool = 0.8
		_spray.global_position = bow + Vector3.DOWN * 0.4
		var pm := _spray.process_material as ParticleProcessMaterial
		var wd := Waves.wind_dir()
		pm.gravity = Vector3(wd.x * weather.wind_speed * 0.35, -9.8, wd.z * weather.wind_speed * 0.35)
		pm.initial_velocity_max = 3.0 + absf(vy) * 1.6
		_spray.amount_ratio = clampf(0.3 + absf(vy) * 0.2, 0.3, 1.0)
		_spray.restart()


func _make_spray() -> void:
	_spray = GPUParticles3D.new()
	_spray.name = "Spray"
	_spray.amount = 220
	_spray.lifetime = 1.3
	_spray.one_shot = true
	_spray.explosiveness = 0.85
	_spray.local_coords = false
	_spray.emitting = false
	_spray.visibility_aabb = AABB(Vector3(-12, -6, -12), Vector3(24, 14, 24))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 55.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 5.0
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.6
	pm.scale_max = 1.8
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.75))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	_spray.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.2, 0.2)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.9, 0.95, 1.0)
	m.roughness = 0.4
	var dot := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = g
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	m.albedo_texture = dot
	q.material = m
	_spray.draw_pass_1 = q
	add_child(_spray)


## The door back to the lobby, standing on the boat, its front toward the bow.
func _lobby_door() -> void:
	var door := Portal.new()
	door.name = "LobbyDoor"
	door.target = "lobby"
	door.glow = Color(1.0, 0.62, 0.3) # the lobby's torchlight
	door.position = Vector3(0.0, Boat.FLOOR_Y - 0.02, Boat.z_at(DOOR_T))
	door.rotation.y = PI
	boat.add_child(door)
	# On the boat you never get far from it, so it is sent away by time.
	var tw := create_tween() # dies with the world, unlike a SceneTree timer
	tw.tween_interval(5.0)
	tw.tween_callback(func() -> void:
		if is_instance_valid(door):
			door.sink())


## On the boat in front of the door, looking toward the bow.
func _place_player(fresh := true) -> void:
	var local := Vector3(0.0, Boat.FLOOR_Y + 0.1, Boat.z_at(DOOR_T) - SPAWN_AHEAD)
	player.global_position = boat.point(local)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	if fresh:
		player.rig.reset_view()
	player.rig.yaw = _yaw
	player.body.rotation.y = _yaw


## Joined on top of another player: step a little toward the bow, on our own
## boat. (Their position is from their boat, which may not yet be where ours
## is; the shared sea brings both boats together, and us along.)
func make_room(_other: Vector3) -> void:
	var local := Vector3(0.0, Boat.FLOOR_Y + 0.1, Boat.z_at(DOOR_T) - SPAWN_AHEAD - 1.0)
	player.global_position = boat.point(local)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	_share_t = 0.0 # and say at once how the sea stands here


## The crow form (key 1, CrowForm): the crows and the bird keep above the
## waves, not the sea floor. The boat they find themselves (it has collision).
func crow_ground(x: float, z: float) -> float:
	# One pass (the water point resting here, not the one pushed here): close
	# enough to keep clear of the crests, at a quarter of the cost.
	return Waves.displace(x, z, _time, weather.storm if weather else 0.0).y
