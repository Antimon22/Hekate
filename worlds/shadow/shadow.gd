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


func _ready() -> void:
	player.global_position = _hill_start()
	_place_moon()
	FX.moon_light = moon
	_setup_night_look()
	var horizon := Horizon.new()
	horizon.name = "Horizon"
	# Mountain range behind-left of the first view (the camera faces -Z at yaw 0).
	horizon.mountain_azimuth = _start_yaw() + deg_to_rad(mountain_bearing_deg)
	add_child(horizon)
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
# Key 1 belongs to the player (CrowForm); these hooks tell its crows about
# Shadow: the terrain and the lake, the rocks to perch on, the 1.6 m grass.

## The crow form's flock is made: Shadow's own crows live in it too (F4,
## and nine on the rock outcrops).
func crow_flock_ready(flock: CrowFlock) -> void:
	_crows = flock
	flock.count = 9


func crow_ground(x: float, z: float) -> float:
	var y := terrain.get_height(x, z)
	return maxf(y, terrain.water_level) if terrain.lake_enabled else y


func crow_area() -> Dictionary:
	return {"center": Vector3.ZERO, "radius": terrain.size_m * 0.5 - 20.0}


## Only on the rocks, and only above the grass (down in it they would vanish).
func crow_can_perch(hit: Dictionary) -> bool:
	if not (hit.collider is Node and (hit.collider as Node).get_parent() == _rocks):
		return false
	var p: Vector3 = hit.position
	return (hit.normal as Vector3).y >= 0.45 and p.y - terrain.get_height(p.x, p.z) >= 0.6


## The rocks within `radius` of `at`, nearest first: where to look for spots.
func crow_perch_areas(at: Vector3, radius: float) -> Array:
	var near: Array = []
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


## Joined on top of another player (everyone starts on the same hill, facing
## the same way): step 4 m out in front of them and turn round, so each
## sees the other straight away.
func make_room(other: Vector3) -> void:
	var fwd := Vector3(-sin(player.rig.yaw), 0.0, -cos(player.rig.yaw))
	var at := other + fwd * 4.0
	at.y = terrain.get_height(at.x, at.z) + 0.05
	player.global_position = at
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.rig.yaw = wrapf(player.rig.yaw + PI, -PI, PI)
	player.body.rotation.y = player.rig.yaw


## The door back to the lobby, standing in the grass just behind the start:
## you step out of it onto the hill with the view ahead of you.
func _lobby_door() -> void:
	var yaw := _start_yaw()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var at := player.global_position - fwd * 2.2
	var door := Portal.new()
	door.name = "LobbyDoor"
	door.target = "lobby"
	door.glow = Color(1.0, 0.62, 0.3) # the lobby's torchlight
	door.position = Vector3(at.x, terrain.get_height(at.x, at.z) - 0.04, at.z)
	door.rotation.y = yaw + PI # its front (+Z) looks the way you do
	add_child(door)
	door.vanish_after(3.0) # once you have stepped out, it sinks away
	# K: a key and a door home, wherever you are.
	var key := HomeKey.new()
	key.name = "HomeKey"
	add_child(key)
