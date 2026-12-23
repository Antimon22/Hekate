extends Node3D
## Main scene: places the moon, hands it to the effect bus, spawns the player.

@export_range(2.0, 80.0) var moon_elevation_deg := 20.0
@export_range(-180.0, 180.0) var moon_azimuth_deg := 150.0
## Place the moon instead so that, seen from the spawn hill, its mirror image
## lies on the lake (overrides elevation/azimuth above when there is a lake).
@export var moon_over_lake := true
## Where its reflection falls, from the near shore (0) to the far shore (1).
@export_range(0.0, 1.0) var moon_reflection_at := 0.08
## The first view looks this far left of the moon, so moon and lake sit on the right.
@export var start_view_offset_deg := 28.0
## Mountain range: this far round from the first view (+ = left, 180 = straight behind).
@export var mountain_bearing_deg := 140.0

@export_group("Night look")
@export var night_grade: Shader = preload("res://worlds/shadow/post/night_grade.gdshader")
## Eye adaptation: exposure follows scene brightness slowly, like eyes getting
## used to the dark. Scale sets the target brightness; sensitivity limits
## how far it can brighten (ISO, 100 = neutral) or darken.
@export var auto_exposure := true
@export var exposure_scale := 0.13 # (was 0.16: the night a little darker)
@export var exposure_speed := 0.35
@export var exposure_min_iso := 55.0
@export var exposure_max_iso := 125.0
@export_group("")

@onready var moon: DirectionalLight3D = $MoonLight
@onready var terrain: Terrain = $Terrain
@onready var player: Player = $Player
var _swarm: BeetleSwarm
var _crows: CrowFlock
var fireflies: FireflySwarm
var _rocks: RockField
var _horizon: Horizon
## The stone tower on the nearest summit of the mountain chain; its top is
## the lobby (lobby/tower_lobby.gd): travelling to "lobby" brings you up;
## you can fly there too (crow form, key 1). From its top you see the field.
var _tower: StoneTower
var _tunnel: TowerTunnel
const TOWER_SINK := 1.5 ## its plinth this far down into the summit's level top
## The tower stands on a plinth taller than itself: storeys with arches like
## its own, each bigger than the one above and a terrace wider, down to
## almost the whole level top; dark stone outside, the lobby on top as it is.
const TOWER_PLINTH_STOREYS := 16
const TOWER_PLINTH_GROWTH := 1.15
const TOWER_PLINTH_UPPER_RADIUS := 60.0 ## the plinth's storeys widen out to this
const TOWER_PLINTH_CURVE := 90.0 ## slowly at the top, ever faster below (m of depth per e-fold)
const TOWER_PLINTH_RADIUS := 104.0 ## but the lowest reaches out here, a castle wall round its top
const TOWER_TWIN_ANGLE := 90.0 ## the second tower beside the main one, seen from the field
const TOWER_OUTER_TINT := 0.35
const TOWER_TWIN_DIST := 80.0 ## clear of the plinth's storeys, so its stair runs free
## A way up: a gate at the mountain's foot facing the field, a tunnel up into
## the hall in the plinth, a stair up the second tower, over the top bridge,
## a ramp up inside the main tower to the lobby (--way= tests it).
const TOWER_WAY := true
var _lobby: Node3D ## the lobby on top of it (tower_lobby.gd)
var _start: Vector3 ## the spawn on the hill in the field


const CLIMB_ANGLE := 1.0 ## the steepest ground you can walk up on the mountains (57 degrees)
var _floor_angle := 0.8 ## and in the field (the player's own)


func _ready() -> void:
	_floor_angle = player.floor_max_angle
	_start = _hill_start()
	player.global_position = _start
	_place_moon()
	FX.moon_light = moon
	_setup_night_look()
	var horizon := Horizon.new()
	horizon.name = "Horizon"
	# Mountain range behind-left of the first view (the camera faces -Z at yaw 0).
	horizon.mountain_azimuth = _start_yaw() + deg_to_rad(mountain_bearing_deg)
	horizon.plateau_radius = 110.0 # room for the tower's plinth
	add_child(horizon)
	_horizon = horizon
	_place_tower()
	# Boulders and erratics out on the hills and the mountain's flanks.
	var hill_rocks := HorizonRocks.new()
	hill_rocks.name = "HorizonRocks"
	hill_rocks.horizon = horizon
	hill_rocks.field_half = terrain.size_m * 0.5
	if horizon.plateau != Vector3.INF: # not on the tower's level top
		hill_rocks.keep_clear = Vector3(horizon.plateau.x, horizon.plateau.z, horizon.plateau_radius * 1.9)
	add_child(hill_rocks)
	# Mist in the valleys and round the mountains.
	var mist := MistBanks.new()
	mist.name = "MistBanks"
	mist.horizon = horizon
	add_child(mist)
	var path := FootPath.new()
	path.name = "FootPath"
	path.terrain = terrain
	path.start = player.global_position
	path.start_yaw = _start_yaw()
	add_child(path)
	# Old signposts at the edge of the path, far apart.
	var signs := SignPosts.new()
	signs.name = "SignPosts"
	signs.terrain = terrain
	signs.path = path
	signs.start = player.global_position
	add_child(signs)
	# A weeping willow on the start hill, on the left of the first view.
	var willow := Willow.new()
	willow.name = "Willow"
	add_child(willow)
	willow.global_position = Willow.spot(terrain, player.global_position, _start_yaw(), path) - Vector3(0.0, 0.1, 0.0)
	willow.rotation.y = 1.3
	# Groups of broad island trees in the east, beyond the lake.
	var trees := IslandTrees.new()
	trees.name = "IslandTrees"
	trees.terrain = terrain
	trees.path = path
	trees.start = player.global_position
	add_child(trees)
	var lake := Lake.new()
	lake.name = "Lake"
	lake.terrain = terrain
	add_child(lake)
	var audio := NightAudio.new()
	audio.name = "NightAudio"
	add_child(audio)
	var rocks := RockField.new()
	rocks.name = "Rocks"
	rocks.terrain = terrain
	rocks.start = player.global_position
	rocks.path = path
	var m := FX.moon_dir()
	rocks.look_dir = Vector3(m.x, 0.0, m.z).normalized()
	add_child(rocks)
	_rocks = rocks
	_make_swarm()
	# Groups of fireflies drift over the field now and then (needs the beetle poses).
	fireflies = FireflySwarm.new()
	fireflies.name = "Fireflies"
	fireflies.terrain = terrain
	add_child(fireflies)
	fireflies.populate.call_deferred() # groups all over the map from the start
	player.reset_physics_interpolation()
	player.rig.reset_view()
	player.rig.yaw = _start_yaw()
	player.body.rotation.y = player.rig.yaw
	_home_key()
	if Worlds.arrived_at() == "lobby":
		_to_tower(Worlds.arrived_from())
	else:
		_lobby_door()
	var tests := preload("res://worlds/shadow/shadow_tests.gd").new()
	tests.name = "ShadowTests"
	add_child(tests)



func _setup_night_look() -> void:
	if night_grade:
		var quad := MeshInstance3D.new()
		quad.name = "NightGrade"
		var qm := QuadMesh.new()
		qm.size = Vector2(2, 2)
		var mat := ShaderMaterial.new()
		mat.shader = night_grade
		# First in the transparent pass: it redraws the screen from the opaque-pass
		# copy, so anything transparent drawn before it (glows, smoke, sparks)
		# would be painted over.
		mat.render_priority = -128
		qm.material = mat
		quad.mesh = qm
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		quad.extra_cull_margin = 16384.0 # never culled: it is drawn in screen space
		add_child(quad)
	if auto_exposure:
		var attr := CameraAttributesPractical.new()
		attr.auto_exposure_enabled = true
		attr.auto_exposure_scale = exposure_scale
		attr.auto_exposure_speed = exposure_speed
		attr.auto_exposure_min_sensitivity = exposure_min_iso
		attr.auto_exposure_max_sensitivity = exposure_max_iso
		($WorldEnvironment as WorldEnvironment).camera_attributes = attr

## High up (on the tower, flying) the fog thins out, so you see the whole
## field below; down in the grass it is as thick as ever. The environment is
## this scene's own copy, so its fog can change.
const HIGH_FOG := Vector2(40.0, 350.0) ## from this height up it thins, fully at the second
const HIGH_FOG_LEFT := 0.12 ## what is left of it, fully high
var _env: Environment
var _fog := Vector3.ZERO ## the environment's fog, its height fog and volumetric fog density
var _haze_k := 1.0 ## the horizon's haze, scaled like the fog


func _process(_delta: float) -> void:
	if _env == null:
		var we := $WorldEnvironment as WorldEnvironment
		_env = we.environment.duplicate()
		we.environment = _env
		_fog = Vector3(_env.fog_density, _env.fog_height_density, _env.volumetric_fog_density)
		_horizon.match_fog(_fog.x, _fog.z if _env.volumetric_fog_enabled else 0.0, _env.volumetric_fog_length)
		_haze_k = 1.0
	# Safety: whoever gets below the lobby's floor somehow comes back to its
	# start (not on the way up, which runs inside the wall round the hole).
	if _lobby and _lobby.holds(player.global_position) and _lobby.to_local(player.global_position).y < -3.0 \
			and not (_tower.way and Vector2(_lobby.to_local(player.global_position).x, _lobby.to_local(player.global_position).z).length() > StoneTower.WAY_RAMP.x - 0.6):
		_put_player(_lobby.start_global(), _tower.global_rotation.y)
	# Out on the hills and the mountains he climbs steeper ground than elsewhere.
	var q := player.global_position
	player.floor_max_angle = CLIMB_ANGLE if maxf(absf(q.x), absf(q.z)) > terrain.size_m * 0.5 else _floor_angle
	# Walked off the far edge of the hills (or fell through): back to the start.
	if player.global_position.y < -200.0:
		_put_player(_start, _start_yaw())
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var h := cam.global_position.y - terrain.get_height(cam.global_position.x, cam.global_position.z)
	var k := lerpf(1.0, HIGH_FOG_LEFT, smoothstep(HIGH_FOG.x, HIGH_FOG.y, h))
	_env.fog_density = _fog.x * k
	_env.fog_height_density = _fog.y * k
	_env.volumetric_fog_density = _fog.z * k
	if absf(k - _haze_k) > 0.005:
		_haze_k = k
		_horizon.set_haze(k)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("meteor"):
		launch_meteor()
	elif event.is_action_pressed("beetles"):
		spawn_beetles()
	elif event.is_action_pressed("crow"):
		spawn_crow()


## F1: a red meteor glides in low over the lake (mirrored in it) and crashes
## into the grass on the far shore (in front of the camera if there is no lake).
func launch_meteor() -> Meteor:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var m := Meteor.over_lake(cam, terrain)
	m.name = "Meteor"
	add_child(m, true)
	Net.send_event("meteor", [m.from, m.p1, m.p2, m.to, m.steady])
	return m


## F2: pours a swarm of beetles onto the ground a few metres in front of the
## player (see BeetleSwarm). Pressing again adds more to the same swarm.
func spawn_beetles() -> BeetleSwarm:
	if not is_instance_valid(_swarm):
		_make_swarm()
	var fwd := Vector3(sin(player.rig.yaw), 0.0, cos(player.rig.yaw)) * -1.0
	var at := player.global_position + fwd * _swarm.spawn_distance
	at.y = terrain.get_height(at.x, at.z)
	var s := randi()
	_pour_beetles(at, s)
	Net.send_event("beetles", [at, s])
	return _swarm


## The same seed drops the same beetles in the same places in every game.
func _pour_beetles(at: Vector3, s: int) -> void:
	if not is_instance_valid(_swarm):
		_make_swarm()
	seed(s)
	_swarm.pour(at)
	randomize()


# ------------------------------------------------------------ crow form ----
## Grass and earth underfoot (the spider's feet sound softer), or stone?
func ground_is_soft(collider: Object) -> bool:
	var up := (collider as Node).get_parent()
	return up is Terrain or up is Horizon


# Key 1 belongs to the player (CrowForm); these hooks tell its crows about
# Shadow: the terrain and the lake, the rocks to perch on, the 1.6 m grass.

## The crow form's flock is made: Shadow's own crows live in it too (F4,
## and nine on the rock outcrops).
func crow_flock_ready(flock: CrowFlock) -> void:
	_crows = flock
	flock.count = 9


func crow_ground(x: float, z: float) -> float:
	var half := terrain.size_m * 0.5
	if absf(x) > half or absf(z) > half: # out over the hills and the mountains
		var g := _horizon.ground_height(x, z)
		if _tower: # and the tower's plinth
			var l := _tower.to_local(Vector3(x, 0.0, z))
			var r := Vector2(l.x, l.z).length()
			if r < _tower.plinth_radius:
				g = maxf(g, _tower.position.y + _tower.plinth_y(r))
		return g
	var y := terrain.get_height(x, z)
	if x * x + z * z > _horizon.layers[0].r0 * _horizon.layers[0].r0: # the hills come up out of the field's corners
		y = maxf(y, _horizon.ground_height(x, z))
	return maxf(y, terrain.water_level) if terrain.lake_enabled else y


## The field, and out as far as the tower on the mountain.
func crow_area() -> Dictionary:
	var r := terrain.size_m * 0.5 - 20.0
	if _tower:
		r = maxf(r, Vector2(_tower.position.x, _tower.position.z).length() + 150.0)
	return {"center": Vector3.ZERO, "radius": r}


## On the rocks, only above the grass (down in it they would vanish); and
## anywhere level on the tower (not on its invisible wall round the hole).
func crow_can_perch(hit: Dictionary) -> bool:
	if not hit.collider is Node or (hit.normal as Vector3).y < 0.45:
		return false
	var c := hit.collider as Node
	if _tower and _tower.is_ancestor_of(c):
		return c.name != "HoleWall"
	if c.get_parent() != _rocks:
		return false
	var p: Vector3 = hit.position
	return p.y - terrain.get_height(p.x, p.z) >= 0.6


## The rocks within `radius` of `at`, nearest first: where to look for spots
## (the tower's top too, when it is that near).
func crow_perch_areas(at: Vector3, radius: float) -> Array:
	var near: Array = []
	if _tower and Vector2(_tower.position.x - at.x, _tower.position.z - at.z).length() < radius + StoneTower.RADIUS:
		near.append({"pos": _tower.position, "radius": StoneTower.RADIUS})
	for r in _rocks.rocks:
		var p: Vector3 = r.pos
		if Vector2(p.x - at.x, p.z - at.z).length() < radius + float(r.radius):
			near.append(r)
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.pos as Vector3).distance_squared_to(at) < (b.pos as Vector3).distance_squared_to(at))
	return near


func crow_perches() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7717
	return CrowPerches.find(get_world_3d().direct_space_state, _rocks, terrain, rng)


func crow_grass_height() -> float:
	return 1.6


func crow_form_changed(flying: bool) -> void:
	_grass_shadows(not flying)


## Grass and flower shadows near the camera: off while flying (from above
## they show as a dark disc that follows you), on again on foot.
func _grass_shadows(on: bool) -> void:
	for n in find_children("*", "Node3D", true, false):
		if n is GrassField:
			(n as GrassField).set_shadows(on)


## F4: a crow bursts up out of the grass a few metres in front of the player
## and flies off, away from them, to a rock (see CrowFlock.spawn).
func spawn_crow() -> Crow:
	var fwd := Vector3(sin(player.rig.yaw), 0.0, cos(player.rig.yaw)) * -1.0
	var at := player.global_position + fwd * 2.5
	at.y = terrain.get_height(at.x, at.z) + 1.7 # just above the grass tops, where you can see it
	Net.send_event("crow", [at])
	return _crows.spawn(at)


## Built at load so the beetle pose meshes are baked before the first F2.
func _make_swarm() -> void:
	_swarm = BeetleSwarm.new()
	_swarm.name = "Beetles"
	_swarm.terrain = terrain
	add_child(_swarm)


## Start on top of the spawn hill (Terrain.spawn_center), back from the lake,
## for a view over the field and the water: its highest point within ~12 m.
func _hill_start() -> Vector3:
	var c := terrain.spawn_center
	var best := Vector3(c.x, terrain.get_height(c.x, c.y), c.y)
	for x in range(-12, 13, 2):
		for z in range(-12, 13, 2):
			var h := terrain.get_height(c.x + x, c.y + z)
			if h > best.y:
				best = Vector3(c.x + x, h, c.y + z)
	return best + Vector3(0.0, 0.05, 0.0)


## The moon, either from the exported angles or (moon_over_lake) worked out
## from the lake: azimuth straight across the water from the spawn, elevation
## so the mirror angle lands its reflection moon_reflection_at of the way
## across: tan(elevation) = eye height over the water / distance.
func _place_moon() -> void:
	var elev := moon_elevation_deg
	var azim := moon_azimuth_deg
	if moon_over_lake and terrain.lake_enabled:
		var eye := player.global_position + Vector3.UP * 2.0
		var c := terrain.lake_center
		var dir := (c - Vector2(eye.x, eye.z)).normalized()
		var d_in := -1.0
		var d_out := -1.0
		var d := 0.0
		while d < terrain.size_m:
			var q := Vector2(eye.x, eye.z) + dir * d
			var wet := terrain.lake_dn(q.x, q.y) < 1.0
			if wet and d_in < 0.0:
				d_in = d
			elif not wet and d_in >= 0.0:
				d_out = d
				break
			d += 1.0
		if d_in >= 0.0 and d_out > d_in:
			var at := lerpf(d_in + 10.0, d_out - 10.0, moon_reflection_at)
			elev = rad_to_deg(atan((eye.y - terrain.water_level) / at))
			azim = rad_to_deg(atan2(dir.x, dir.y))
			print("Moon over the lake: elevation %.1f deg, azimuth %.1f deg (reflection %.0f m out, lake %.0f-%.0f m)" % [elev, azim, at, d_in, d_out])
	moon.rotation = Vector3(deg_to_rad(-elev), deg_to_rad(azim), 0.0)


## Yaw of the first view: facing the moon, turned left when the moon is over the lake.
func _start_yaw() -> float:
	var m := FX.moon_dir()
	var yaw := atan2(-m.x, -m.z)
	if moon_over_lake and terrain.lake_enabled:
		yaw += deg_to_rad(start_view_offset_deg)
	return yaw


# ------------------------------------------------------------------ co-op ----

## Another game did something everyone should see (Net.send_event).
func net_event(event: String, from_id: int, args: Array) -> void:
	match event:
		"meteor":
			var m := Meteor.new()
			m.terrain = terrain
			m.from = args[0]
			m.p1 = args[1]
			m.p2 = args[2]
			m.to = args[3]
			m.steady = args[4]
			m.name = "Meteor"
			add_child(m, true)
		"beetles":
			_pour_beetles(args[0], args[1])
		"crow":
			_crows.spawn(args[0])
		"monster_door": # the password, entered up in the lobby
			if _lobby:
				_lobby.net_event(event, from_id, args)


## Joined on top of another player (everyone starts at the same spot): on
## the field step 4 m out in front of them and turn round, so each sees the
## other straight away; up in the lobby just step aside.
func make_room(other: Vector3) -> void:
	if _lobby and _lobby.holds(other):
		player.global_position = other + _tower.global_basis.x * 2.5
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()
		return
	var fwd := Vector3(-sin(player.rig.yaw), 0.0, -cos(player.rig.yaw))
	var at := other + fwd * 4.0
	at.y = terrain.get_height(at.x, at.z) + 0.05
	player.global_position = at
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.rig.yaw = wrapf(player.rig.yaw + PI, -PI, PI)
	player.body.rotation.y = player.rig.yaw


## The stone tower on the level top the Horizon cut into the nearest summit
## of the mountain chain, its foot sunk into the rock, turned so its Shadow
## door (and the view from the lobby's start) faces the field; its second
## tower and bridges stand behind, away from the field. On top the lobby.
## Torches go out with distance (it is far off).
func _place_tower() -> void:
	if _horizon.plateau == Vector3.INF:
		return
	_tower = StoneTower.new()
	_tower.name = "Tower"
	_tower.fade_distance = 250.0
	var foot := StoneTower.BASEMENTS * StoneTower.STOREY + StoneTower.SLAB # floor to foot
	_tower.plinth_storeys = TOWER_PLINTH_STOREYS
	_tower.plinth_growth = TOWER_PLINTH_GROWTH
	_tower.plinth_upper_radius = TOWER_PLINTH_UPPER_RADIUS
	_tower.plinth_curve = TOWER_PLINTH_CURVE
	_tower.plinth_radius = TOWER_PLINTH_RADIUS
	_tower.twin_angle = TOWER_TWIN_ANGLE
	_tower.outer_tint = TOWER_OUTER_TINT
	_tower.twin_dist = TOWER_TWIN_DIST
	_tower.way = TOWER_WAY
	_tower.position = _horizon.plateau + Vector3.UP * (foot + _tower.plinth_depth() - TOWER_SINK)
	_tower.rotation.y = atan2(_tower.position.x, _tower.position.z) # its -Z toward the middle of the field
	add_child(_tower)
	if TOWER_WAY: # the gate at the mountain's foot, the tunnel up into the tower
		_tunnel = TowerTunnel.new()
		_tunnel.name = "Tunnel"
		_tunnel.tower = _tower
		_tunnel.horizon = _horizon
		_tower.add_child(_tunnel)
	_lobby = preload("res://worlds/shadow/lobby/tower_lobby.gd").new()
	_lobby.name = "Lobby"
	_tower.add_child(_lobby)


## Travelled here while already in Shadow (Worlds.travel, no loading): up to
## the lobby on the tower, or down to the start on the hill.
func arrive(place: String, from: String) -> void:
	if place == "lobby":
		_to_tower(from)
	else:
		_to_field()


## Up in the lobby, in front of the door of the world you came from.
func _to_tower(from: String) -> void:
	if _lobby == null:
		return
	var a: Array = _lobby.arrival(from)
	_put_player(a[0], a[1])


## Down on the hill where Shadow starts, with a door behind you that sinks away.
func _to_field() -> void:
	_put_player(_start, _start_yaw())
	_lobby_door()


func _put_player(at: Vector3, yaw: float) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.rig.reset_view()
	player.rig.yaw = yaw
	player.body.rotation.y = yaw


## The door back to the lobby, standing in the grass just behind the start:
## you step out of it onto the hill with the view ahead of you.
func _lobby_door() -> void:
	var yaw := _start_yaw()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var at := _start - fwd * 2.2
	var door := Portal.new()
	door.target = "lobby"
	door.glow = Color(1.0, 0.62, 0.3) # the lobby's torchlight
	door.position = Vector3(at.x, terrain.get_height(at.x, at.z) - 0.04, at.z)
	door.rotation.y = yaw + PI # its front (+Z) looks the way you do
	add_child(door)
	door.name = "LobbyDoor" # (a former one may still be sinking: then it gets a number)
	door.vanish_after(3.0) # once you have stepped out, it sinks away


## K: a key and a door home (to the lobby), wherever you are.
func _home_key() -> void:
	var key := HomeKey.new()
	key.name = "HomeKey"
	add_child(key)


## The way from in front of the gate up to the lobby, as points to walk
## along (world); empty without it.
func way_points() -> PackedVector3Array:
	if _tunnel == null:
		return PackedVector3Array()
	var pts := _tunnel.way_points()
	pts.append_array(_tower.way_points())
	return pts
