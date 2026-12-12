class_name FireflySwarm
extends Node3D
## Fireflies: now and then a group of them appears somewhere around the
## player, drifts over the grass for a while, blinking, and goes dark again.
##
## Each firefly is the beetle model (BeetleSwarm's baked fly-pose meshes,
## scaled down to ~2 cm) plus an additive glow dot. Fireflies in a group
## start blinking out of step and slowly fall into sync, like real ones.
## Each group also carries one small, shadowless OmniLight that follows its
## flashes, so the grass around it lights up faintly.

@export var enabled := true
@export var map_groups := 22 ## kept alive all over the map, spread apart
@export var min_spacing := 110.0 ## metres between groups out on the map
@export var map_margin := 60.0 ## keep this far inside the map edge
@export var near_groups := 2 ## extra groups close to the player, at most
@export var near_chance := 0.35 ## share of new groups placed near the player
@export var spawn_interval := Vector2(3.0, 9.0) ## seconds between new groups
@export var first_spawn_delay := 2.0
## Groups farther than this from the camera are simulated at a quarter rate.
@export var far_update_distance := 70.0
@export var group_size := Vector2i(8, 28)
@export var spawn_distance := Vector2(7.0, 38.0) ## from the player
@export var group_lifetime := Vector2(45.0, 140.0)
@export var group_radius := Vector2(1.5, 4.0)
@export var height := Vector2(0.35, 2.4) ## above the ground (or the water)
@export var body_scale := 0.24 ## of the 8 cm beetle
@export var glow_radius := 0.025 ## metres
@export var glow_color := Color(0.78, 1.0, 0.32)
@export var glow_strength := 12.0
@export var light_energy := 0.9 ## per group, at a full flash of all members
@export var light_range := 4.5
@export var group_lights := true ## one faint OmniLight per group
@export var body_distance := 14.0 ## beyond this only the glow is drawn
@export var lod_distance := 3.0

const FLY0 := BeetleSwarm.POSE_FLY
const FLY_FRAMES := BeetleSwarm.FLY_FRAMES
const FLAP_HZ := 30.0

var terrain: Terrain
var sim_ms := 0.0

var _groups: Array[Group] = []
var _bodies: Array[MultiMeshInstance3D] = [] ## near fly frames, then far fly frames
var _glow: MultiMeshInstance3D
var _next_spawn := 0.0


class Fly:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var phase := 0.0 ## flash cycle, 0..1
	var rate := 1.0 ## own flash tempo factor
	var seed := 0.0
	var off := Vector3.ZERO ## preferred spot within the group
	var wing := 0.0


class Group:
	var center := Vector3.ZERO
	var drift := Vector3.ZERO
	var radius := 2.0
	var period := 2.5 ## seconds per flash cycle
	var flash := 0.25 ## share of the cycle that is lit
	var sync := 0.0 ## how strongly members pull into step
	var age := 0.0
	var life := 40.0
	var flies: Array[Fly] = []
	var light: OmniLight3D
	var lag := 0.0 ## time not yet simulated (far groups)
	var slot := 0


func _ready() -> void:
	var poses := BeetleSwarm.pose_meshes()
	var half := poses.size() / 2
	for far in 2:
		for k in FLY_FRAMES:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = poses[FLY0 + k + (half if far else 0)]
			_bodies.append(_add_mmi(mm, "Body%d" % _bodies.size()))
	var gm := MultiMesh.new()
	gm.transform_format = MultiMesh.TRANSFORM_3D
	gm.use_colors = true
	gm.use_custom_data = true
	var quad := QuadMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/shadow/fx/firefly_glow.gdshader")
	quad.material = mat
	gm.mesh = quad
	_glow = _add_mmi(gm, "Glow")
	_next_spawn = first_spawn_delay


func _add_mmi(mm: MultiMesh, n: String) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = n
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mm.custom_aabb = AABB(Vector3(-2000, -500, -2000), Vector3(4000, 1500, 4000))
	add_child(mmi)
	return mmi


func alive() -> int:
	var n := 0
	for g in _groups:
		n += g.flies.size()
	return n


func group_count() -> int:
	return _groups.size()


## Starts a group of fireflies around `at` (a point on the ground).
func spawn_group(at: Vector3) -> void:
	var g := Group.new()
	g.center = Vector3(at.x, _floor(at.x, at.z) + randf_range(height.x, height.y) * 0.6, at.z)
	g.radius = randf_range(group_radius.x, group_radius.y)
	g.period = randf_range(1.6, 3.6)
	g.flash = randf_range(0.14, 0.3)
	g.sync = randf_range(0.25, 0.7)
	g.life = randf_range(group_lifetime.x, group_lifetime.y)
	var a := randf() * TAU
	g.drift = Vector3(cos(a), 0.0, sin(a)) * randf_range(0.1, 0.4)
	for i in randi_range(group_size.x, group_size.y):
		var f := Fly.new()
		var r := g.radius * pow(randf(), 0.6)
		var b := randf() * TAU
		f.off = Vector3(cos(b) * r, randf_range(-0.5, 0.5) * g.radius * 0.4, sin(b) * r)
		f.pos = g.center + f.off
		f.phase = randf()
		f.rate = randf_range(0.92, 1.08)
		f.seed = randf() * 100.0
		f.wing = randf()
		g.flies.append(f)
	g.light = OmniLight3D.new()
	g.light.light_color = glow_color
	g.light.omni_range = light_range
	g.light.omni_attenuation = 1.6
	g.light.shadow_enabled = false
	g.light.light_energy = 0.0
	g.light.light_specular = 0.2
	g.light.position = g.center
	g.light.distance_fade_enabled = true
	g.light.distance_fade_begin = 60.0
	g.light.distance_fade_length = 30.0
	g.light.visible = group_lights
	g.slot = randi() % 4
	add_child(g.light)
	_groups.append(g)


## Ground or water surface height, whichever is higher.
func _floor(x: float, z: float) -> float:
	if terrain == null:
		return 0.0
	return maxf(terrain.get_height(x, z), terrain.water_level)


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var dt := minf(delta, 0.05)
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam else Vector3.ZERO
	if enabled and is_instance_valid(FX.player):
		_next_spawn -= dt
		if _next_spawn <= 0.0:
			_next_spawn = randf_range(spawn_interval.x, spawn_interval.y)
			_spawn_somewhere()
	var i := 0
	while i < _groups.size():
		var g := _groups[i]
		g.lag += dt
		var far := g.center.distance_squared_to(cam_pos) > far_update_distance * far_update_distance
		var alive_now := true
		if not far or (Engine.get_process_frames() + g.slot) % 4 == 0:
			alive_now = _step_group(g, minf(g.lag, 0.25))
			g.lag = 0.0
		if alive_now:
			i += 1
		else:
			_groups[i].light.queue_free()
			_groups.remove_at(i)
	_render(cam_pos)
	sim_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Returns false when the group has gone.
func _step_group(g: Group, dt: float) -> bool:
	g.age += dt
	if g.age > g.life:
		return false
	# The whole cloud wanders slowly and keeps to its height band.
	var t := g.age
	g.drift = g.drift.rotated(Vector3.UP, sin(t * 0.13 + g.period) * 0.25 * dt)
	g.center += g.drift * dt
	var gy := _floor(g.center.x, g.center.z)
	g.center.y = lerpf(g.center.y, gy + lerpf(height.x, height.y, 0.35 + 0.25 * sin(t * 0.2 + g.radius)), 1.0 - exp(-0.5 * dt))
	# Fade in at the start, out at the end; the cloud loosens as it ends.
	var fade := smoothstep(0.0, 4.0, g.age) * (1.0 - smoothstep(g.life - 6.0, g.life, g.age))
	var spread := 1.0 + smoothstep(g.life - 8.0, g.life, g.age) * 1.5
	# Mean phase of the group (for syncing), as a unit vector.
	var mean := Vector2.ZERO
	for f in g.flies:
		mean += Vector2(cos(f.phase * TAU), sin(f.phase * TAU))
	var mean_phase := atan2(mean.y, mean.x) / TAU
	var lit_sum := 0.0
	for f in g.flies:
		# Flash timing: own tempo, nudged toward the group (Kuramoto style).
		var diff := wrapf(mean_phase - f.phase, -0.5, 0.5)
		f.phase = fposmod(f.phase + dt / g.period * f.rate + diff * g.sync * dt * 0.6, 1.0)
		# Flight: loose lazy loops around a spot in the cloud.
		var s := f.seed
		var wander := Vector3(sin(t * 0.7 + s) + sin(t * 1.9 + s * 1.7) * 0.5,
			sin(t * 0.9 + s * 2.3) * 0.6,
			cos(t * 0.8 + s * 0.7) + cos(t * 2.1 + s * 1.3) * 0.5) * 0.5
		var target := g.center + f.off * spread
		var want := (target - f.pos) * 0.35 + wander
		f.vel = f.vel.lerp(want, 1.0 - exp(-1.5 * dt))
		f.pos += f.vel * dt
		var fy := _floor(f.pos.x, f.pos.z)
		f.pos.y = clampf(f.pos.y, fy + 0.15, fy + height.y * 1.4)
		f.wing = fposmod(f.wing + dt * FLAP_HZ, 1.0)
		lit_sum += _brightness(g, f) * fade
	g.light.position = g.center
	g.light.light_energy = light_energy * lit_sum / maxf(g.flies.size(), 1.0) * 2.5
	g.light.visible = group_lights and g.light.light_energy > 0.01
	g.set_meta("fade", fade)
	return true


## 0..1: a quick rise, a slower fall, and a faint ember between flashes.
func _brightness(g: Group, f: Fly) -> float:
	var x := f.phase / g.flash
	var pulse := 0.0
	if x < 1.0:
		pulse = smoothstep(0.0, 0.25, x) * (1.0 - smoothstep(0.35, 1.0, x))
	return 0.04 + pulse * 0.96


func _render(cam_pos: Vector3) -> void:
	var total := alive()
	var gmm := _glow.multimesh
	if gmm.instance_count < total:
		gmm.instance_count = (total / 64 + 1) * 64
	var lists: Array[Array] = []
	for k in _bodies.size():
		lists.append([])
	var near2 := lod_distance * lod_distance
	var body2 := body_distance * body_distance
	var n := 0
	for g in _groups:
		var fade: float = g.get_meta("fade", 0.0)
		for f in g.flies:
			var lit := _brightness(g, f) * fade
			gmm.set_instance_transform(n, Transform3D(Basis.IDENTITY, _tail(f)))
			gmm.set_instance_color(n, Color(glow_color.r, glow_color.g, glow_color.b, lit * glow_strength))
			gmm.set_instance_custom_data(n, Color(glow_radius * (0.6 + 0.4 * lit), 0, 0, 0))
			n += 1
			var d2 := f.pos.distance_squared_to(cam_pos)
			if d2 < body2:
				lists[int(f.wing * FLY_FRAMES) + (0 if d2 < near2 else FLY_FRAMES)].append(f)
	gmm.visible_instance_count = n
	for k in _bodies.size():
		var mm := _bodies[k].multimesh
		var list: Array = lists[k]
		if mm.instance_count < list.size():
			mm.instance_count = (list.size() / 64 + 1) * 64
		for j in list.size():
			mm.set_instance_transform(j, _body_xform(list[j]))
		mm.visible_instance_count = list.size()


func _body_basis(f: Fly) -> Basis:
	var h := Vector2(f.vel.x, f.vel.z)
	var yaw := atan2(f.vel.x, f.vel.z) if h.length_squared() > 1e-4 else 0.0
	var pitch := -atan2(f.vel.y, maxf(h.length(), 0.05)) * 0.5
	# Fireflies hover tail-down a little, lantern hanging.
	return Basis.from_euler(Vector3(pitch - 0.35, yaw, 0.0)).scaled(Vector3.ONE * body_scale)


func _body_xform(f: Fly) -> Transform3D:
	return Transform3D(_body_basis(f), f.pos)


## The glowing abdomen tip: the model faces +Z and is ~8 cm long.
func _tail(f: Fly) -> Vector3:
	return f.pos + _body_basis(f) * Vector3(0.0, 0.004, -0.03)


## Keeps the map populated: most new groups go to the emptiest of a few random
## spots on the map (far from every other group), some near the player.
func _spawn_somewhere() -> void:
	var p: Vector3 = FX.player.global_position
	var near := 0
	var map := 0
	for g in _groups:
		if Vector2(g.center.x - p.x, g.center.z - p.z).length() < spawn_distance.y + 20.0:
			near += 1
		else:
			map += 1
	if near < near_groups and (randf() < near_chance or map >= map_groups):
		for attempt in 6:
			var a := randf() * TAU
			var at := p + Vector3(cos(a), 0.0, sin(a)) * randf_range(spawn_distance.x, spawn_distance.y)
			if _spacing(at) > 25.0:
				spawn_group(at)
				return
		return
	if map < map_groups:
		var at := _empty_spot(p)
		if _spacing(at) > min_spacing * 0.5:
			spawn_group(at)


## The best of several random map points: farthest from every group and from
## the player (best-candidate sampling, so groups end up evenly spread).
func _empty_spot(player_pos: Vector3) -> Vector3:
	var half := (terrain.size_m * 0.5 if terrain else 400.0) - map_margin
	var best := Vector3.ZERO
	var best_d := -1.0
	for k in 16:
		var c := Vector3(randf_range(-half, half), 0.0, randf_range(-half, half))
		var d := minf(_spacing(c), Vector2(c.x - player_pos.x, c.z - player_pos.z).length() * 2.0)
		if d > best_d:
			best_d = d
			best = c
	return best


## Horizontal distance from `at` to the nearest group.
func _spacing(at: Vector3) -> float:
	var d := INF
	for g in _groups:
		d = minf(d, Vector2(g.center.x - at.x, g.center.z - at.z).length())
	return d


## Fills the map at once on load, each group at a random point in its life,
## so they don't all fade in and out together.
func populate() -> void:
	if not is_instance_valid(FX.player):
		return
	for k in map_groups:
		var before := _groups.size()
		var at := _empty_spot(FX.player.global_position)
		if _spacing(at) > min_spacing * 0.5:
			spawn_group(at)
		if _groups.size() > before:
			var g := _groups[-1]
			g.age = randf_range(0.0, g.life * 0.8)
