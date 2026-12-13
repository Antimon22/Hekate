class_name CrowFlock
extends Node3D
## The crows of the crow form (CrowForm, key 1) in whatever world the player
## is in: the escort that bursts out of the player and circles the bird, the
## murmuration around it (SkyFlock), landing with the bird, their calls.
## A world can also give it resident crows: `count` crows on `perches` (rock
## tops etc., from the world's crow_perches() hook). A scared crow alarms the
## others close by, who leave a moment later; now and then a resting crow
## moves to another perch on its own.
##
## The flock knows nothing of the world's terrain. It asks the world (its
## parent) through optional hooks, each with a plain default:
##   crow_ground(x, z) -> float        height of the ground (or water) below;
##                                     default: a ray down onto any collision
##   crow_area() -> Dictionary         {center, radius} to stay inside;
##                                     default: 300 m round where you turned
##   crow_can_perch(hit) -> bool       may a crow / the bird stand on this ray
##                                     hit? default: any fairly level surface
##   crow_perch_areas(at, r) -> Array  [{pos, radius}] places to look for
##                                     standing spots near `at`; default: all
##   crow_perches() -> Array           perches for resident crows; default none
##   crow_grass_height() -> float      what to keep above (default 0)
##   crow_blocks(hit) -> bool          does this stop the bird (a wall, a roof)?
##                                     default yes; no for e.g. invisible walls
##                                     that only keep people from falling

@export var count := 0 ## resident crows (on perches); a world sets it
## Resident crows on the first perch (the world puts the one by the start first).
@export var near_start := 3
@export var alarm_radius := 18.0
@export var wander_interval := Vector2(35.0, 110.0) ## seconds between unprompted moves

## Each perch: {"center": Vector3, "spots": PackedVector3Array, "radius": float}
var perches: Array[Dictionary] = []
var crows: Array[Crow] = []
## Height the escort keeps over the ground, and never goes below (set from
## the world's grass height: in Shadow 2.5 and 1.7 m over the 1.6 m grass).
var aim_clear := 0.9
var min_clear := 0.4
## Where the last transformation began: centre of the default area.
var home := Vector3.ZERO

var _rng := RandomNumberGenerator.new()
var _wander_left := 0.0


func _ready() -> void:
	_rng.seed = 7717
	_wander_left = _rng.randf_range(wander_interval.x, wander_interval.y)
	_setup.call_deferred() # the world's collision must be in the physics space first


func _setup() -> void:
	await get_tree().physics_frame
	aim_clear = grass_height() + 0.9
	min_clear = maxf(grass_height() + 0.1, 0.4)
	var t0 := Time.get_ticks_msec()
	var w := get_parent()
	if w and w.has_method("crow_perches"):
		perches.assign(w.crow_perches())
	if not perches.is_empty():
		for i in count:
			var c := Crow.new()
			c.name = "Crow%d" % i
			c.flock = self
			c.perch = 0 if i < near_start else 1 + _rng.randi() % maxi(perches.size() - 1, 1)
			c.perch = mini(c.perch, perches.size() - 1)
			add_child(c)
			var spots: PackedVector3Array = perches[c.perch].spots
			c.global_position = spots[(i * 3 + 1) % spots.size()] # spread out, not on top of each other
			crows.append(c)
		print("Crows: %d on %d perches (%d ms)" % [crows.size(), perches.size(), Time.get_ticks_msec() - t0])
	_setup_voices()
	_fill_pool.call_deferred()
	_make_sky()


# ------------------------------------------------------------ the world ----

## Height of the ground (or water) below x/z, seen from height `from_y`.
## Without the world's crow_ground: a ray up first, in case the point is
## already inside a slope (it hits the surface from below, facing up; a
## roof above faces down and is ignored), then a ray down.
func ground(x: float, z: float, from_y: float) -> float:
	# Hundreds of crows ask every frame, many of them close together: keep
	# each answer for the rest of the frame, on a 1 m grid (2 m in height).
	var frame := Engine.get_process_frames()
	if frame != _ground_frame:
		_ground_frame = frame
		_ground_cache.clear()
	var key := Vector3i(floori(x), 0 if has_ground() else floori(from_y * 0.5), floori(z))
	if _ground_cache.has(key):
		return _ground_cache[key]
	var y := _ground(x, z, from_y)
	_ground_cache[key] = y
	return y


var _ground_cache := {}
var _ground_frame := -1


func _ground(x: float, z: float, from_y: float) -> float:
	var w := get_parent()
	if w and w.has_method("crow_ground"):
		return w.crow_ground(x, z)
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	if FX.player:
		ex.append((FX.player as CollisionObject3D).get_rid())
	var up := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, from_y + 12.0, z))
	up.hit_back_faces = true
	up.exclude = ex
	var over := space.intersect_ray(up)
	if not over.is_empty() and (over.normal as Vector3).y > 0.2:
		return (over.position as Vector3).y
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y + 0.3, z), Vector3(x, from_y - 300.0, z))
	q.exclude = ex
	var hit := space.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else minf(home.y - 30.0, from_y - 30.0)


## True when the world gives its own ground height (no need to cast for it).
func has_ground() -> bool:
	return get_parent() != null and get_parent().has_method("crow_ground")


## {center, radius}: the bird and the flock stay inside.
func area() -> Dictionary:
	var w := get_parent()
	if w and w.has_method("crow_area"):
		return w.crow_area()
	return {"center": home, "radius": 300.0}


## May a crow (or the bird) stand where this ray hit landed?
func can_perch(hit: Dictionary) -> bool:
	if hit.is_empty() or hit.collider == FX.player:
		return false
	var w := get_parent()
	if w and w.has_method("crow_can_perch"):
		return w.crow_can_perch(hit)
	return (hit.normal as Vector3).y >= 0.45 and not hit.collider is CharacterBody3D


## Places to look for standing spots near `at`: [{pos, radius}], nearest first.
func perch_areas(at: Vector3, radius: float) -> Array:
	var w := get_parent()
	if w and w.has_method("crow_perch_areas"):
		return w.crow_perch_areas(at, radius)
	return [{"pos": at, "radius": radius}]


## How high the grass (or whatever hides a crow) stands over the ground.
func grass_height() -> float:
	var w := get_parent()
	if w and w.has_method("crow_grass_height"):
		return w.crow_grass_height()
	return 0.0


## F4: a new crow at `at` that takes off (after `delay` s) and flies off to
## a rock away from the player and joins the flock there.
func spawn(at: Vector3, delay := 0.0) -> Crow:
	if perches.is_empty():
		return null
	var c := Crow.new()
	c.name = "Crow%d" % crows.size()
	c.flock = self
	c.perch = -1
	add_child(c, true)
	c.global_position = at
	crows.append(c)
	var look := FX.player.global_position if FX.player else at + Vector3.FORWARD
	c.launch(look, delay)
	return c


## A random standing spot on a perch.
func spot_on(perch: int, rng: RandomNumberGenerator) -> Vector3:
	var spots: PackedVector3Array = perches[perch].spots
	return spots[rng.randi() % spots.size()]


## Height of the rock surface between spots (they are fairly level): blend
## toward the target so walking crows follow the stone without raycasts.
func top_height(_at: Vector3, target_y: float) -> float:
	return target_y


## Picks a new perch for a crow: 30-160 m off, preferring the side away from
## the danger, and not one already crowded.
func claim_perch(c: Crow, away: Vector3, rng: RandomNumberGenerator) -> int:
	var best := -1
	var best_score := -INF
	for i in perches.size():
		if i == c.perch:
			continue
		var d: Vector3 = perches[i].center - c.global_position
		var dist := Vector2(d.x, d.z).length()
		if dist < 30.0 or dist > 160.0:
			continue
		var score := rng.randf() * 2.0
		if away.length() > 0.1:
			score += Vector2(d.x, d.z).normalized().dot(Vector2(away.x, away.z).normalized()) * 2.0
		score -= _crowding(i) * 1.5
		if score > best_score:
			best_score = score
			best = i
	return best


func _crowding(perch: int) -> int:
	var n := 0
	for c in crows:
		if c.perch == perch:
			n += 1
	return n


## One crow was scared: the others close by leave too, a little staggered.
func alarm(from: Crow) -> void:
	caw(from)
	for c in crows:
		if c != from and c.state == Crow.State.PERCHED \
				and c.global_position.distance_to(from.global_position) < alarm_radius:
			c.flee(_rng.randf_range(0.15, 0.9))


func _process(delta: float) -> void:
	_escort_tick(delta)
	_voices_tick(delta)
	_groups_tick(delta)
	if crows.is_empty():
		return
	_wander_left -= delta
	if _wander_left <= 0.0:
		_wander_left = _rng.randf_range(wander_interval.x, wander_interval.y)
		var c := crows[_rng.randi() % crows.size()]
		if c.state == Crow.State.PERCHED:
			c.relocate()


## Crows circling the bird camera (key 1).
@export var escort_count := 200 ## crows around you as a bird (key 1)
@export var pool_size := 200 ## spare crows built ahead of time for key 1 (= escort_count)
var _pool: Array[Crow] = []
var escort: Array[Crow] = []


## Key 1: `n` crows join `target` (BirdCam) and circle it as it flies. With
## `origin` (the player's feet) they burst out of the body there, every way
## and upward, as if the player came apart into crows.
func spawn_escort(target: Node3D, n := -1, origin: Variant = null) -> void:
	if n < 0:
		n = escort_count
	release_escort()
	_make_groups(target)
	var vel: Vector3 = target.get("velocity") if target.get("velocity") is Vector3 else Vector3.ZERO
	for i in n:
		var c := _take()
		c.name = "Escort%d" % i
		c.perch = -1
		var p: Vector3
		if origin is Vector3:
			# Out of the body: anywhere from the hips to the head, a little inside it.
			p = (origin as Vector3) + Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf_range(0.8, 1.7), _rng.randf_range(-0.2, 0.2))
		else:
			# Start below and behind, off the edges of the view: they catch up.
			var a := TAU * i / n
			p = target.global_position - vel.normalized() * 6.0 + Vector3(cos(a), 0.0, sin(a)) * 8.0
			p.y = maxf(p.y - 4.0, ground(p.x, p.z, p.y) + 1.5)
		c.global_position = p
		crows.append(c)
		escort.append(c)
		c.join_escort(target, i, n)
		if origin is Vector3:
			var out := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
			c.burst((out + Vector3.UP * _rng.randf_range(0.6, 2.2)).normalized() * _rng.randf_range(6.0, 15.0))
	if _sky:
		_sky.start(groups, (origin as Vector3) if origin is Vector3 else target.global_position)
	chorus(burst_calls, 1.8, 0.1)


## Back on foot: the escort scatters. Some settle on the rocks (the flock
## keeps at most count + 6 crows), the rest fly off out of sight.
func release_escort() -> void:
	_down = false
	if not escort.is_empty():
		chorus(burst_calls / 2, 1.5)
	for c in escort:
		if is_instance_valid(c):
			c.release(crows.size() - _leaving() > count + 6)
	escort.clear()
	_sky_leave = 12.0 # the sky birds keep the groups a while, flying off


func _leaving() -> int:
	var n := 0
	for c in crows:
		if c.get("_leave"):
			n += 1
	return n


## Takes a crow out for good (one that flew off out of sight).
## A spare crow for the escort: from the pool if one is ready, else a new one.
func _take() -> Crow:
	var c: Crow
	if not _pool.is_empty():
		c = _pool.pop_back()
		c.unpark()
	else:
		c = Crow.new()
		c.flock = self
		add_child(c, true)
	return c


## Builds the spare crows for key 1 ahead of time, a few per frame, so the
## transformation does not stall on loading hundreds of models at once.
func _fill_pool() -> void:
	var t0 := Time.get_ticks_msec()
	while _pool.size() < pool_size:
		for k in 6:
			var c := Crow.new()
			c.name = "Spare%d" % _pool.size()
			c.flock = self
			add_child(c, true)
			c.park()
			_pool.append(c)
		await get_tree().process_frame
	print("Crows: %d spares ready (%d ms, spread over frames)" % [_pool.size(), Time.get_ticks_msec() - t0])


## Takes a crow out (one that flew off out of sight): back into the pool.
func remove(c: Crow) -> void:
	crows.erase(c)
	escort.erase(c)
	c.perch = -1
	if _pool.size() < pool_size:
		c.park()
		_pool.append(c)
	else:
		c.queue_free()
## While the bird sits on a rock: where it landed, and when the next crow
## comes down. A third land at once, then more and more, one by one, until
## only `keep_circling` are left in the air.
@export var first_share := 0.35
@export var keep_circling := 6
@export var trickle_interval := Vector2(0.4, 1.6) ## seconds between crows coming down
var _bird: Node3D
var _down := false
var _down_at := Vector3.ZERO
var _trickle_left := 0.0
var _shuffle_left := 0.0


## The bird landed on a rock at `at`: a third of its escort come down onto
## that rock and the rocks close by at once; the rest follow over time.
func land_escort(at: Vector3, bird: Node3D) -> void:
	_bird = bird
	_down = true
	_down_at = at
	_trickle_left = 2.0
	var fliers := _circling()
	fliers.shuffle()
	_land_some(fliers.slice(0, int(round(fliers.size() * first_share))))
	chorus(burst_calls - 4, 1.5)


## The bird took off again: every escort crow on the rocks rises and joins
## the swirl, staggered over half a second like a startled flock.
func lift_escort(target: Node3D) -> void:
	_down = false
	chorus(burst_calls, 1.4)
	var n := escort.size()
	for i in n:
		var c := escort[i]
		if not is_instance_valid(c) or c.state == Crow.State.ESCORT:
			continue
		var slot := i
		var tw := create_tween() # dies with the world, unlike a SceneTree timer
		tw.tween_interval(_rng.randf_range(0.0, 0.5))
		tw.tween_callback(func() -> void:
			if is_instance_valid(c) and is_instance_valid(target) and c in escort:
				c.join_escort(target, slot, n))


func _circling() -> Array[Crow]:
	var out: Array[Crow] = []
	for c in escort:
		if is_instance_valid(c) and c.state == Crow.State.ESCORT:
			out.append(c)
	return out


## Sends these crows down to free spots, nearest crow to nearest spot.
func _land_some(group: Array) -> int:
	if group.is_empty():
		return 0
	var spots := _landing_spots(_down_at, group.size())
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(_down_at) < b.distance_squared_to(_down_at))
	var landing := group.slice(0, spots.size())
	landing.sort_custom(func(a: Crow, b: Crow) -> bool: return a.global_position.distance_squared_to(_down_at) < b.global_position.distance_squared_to(_down_at))
	for i in landing.size():
		(landing[i] as Crow).land_with(spots[i])
	return landing.size()


## Where escort crows already sit or are about to land.
func _taken() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for c in escort:
		if not is_instance_valid(c) or c.state == Crow.State.ESCORT:
			continue
		out.append(c.get("_to") if c.state in [Crow.State.FLY, Crow.State.LAND, Crow.State.HOP] else c.global_position)
	return out


## While the bird sits: one more crow now and then, and crows in its way hop aside.
func _escort_tick(delta: float) -> void:
	if not _down or not is_instance_valid(_bird):
		return
	_trickle_left -= delta
	if _trickle_left <= 0.0:
		_trickle_left = _rng.randf_range(trickle_interval.x, trickle_interval.y)
		var fliers := _circling()
		if fliers.size() > keep_circling:
			_land_some([fliers[_rng.randi() % fliers.size()]])
	_shuffle_left -= delta
	if _shuffle_left > 0.0:
		return
	_shuffle_left = 0.15
	var feet: Vector3 = _bird.global_position - Vector3.UP * float(_bird.get("eye_height"))
	for c in escort:
		if is_instance_valid(c) and c.state == Crow.State.PERCHED \
				and c.global_position.distance_to(feet) < 0.45:
			var spot := _landing_spots(feet, 1, 0.7)
			if not spot.is_empty():
				c.hop_to(spot[0])


## Standing spots around `at` (CrowFlock.perch_areas: in Shadow the rock you
## landed on first, then the others within 20 m). Only where the world lets a
## crow stand (can_perch), checked by casting down; never where a crow already
## sits or is landing, nor within 0.9 m of the bird. `reach` limits the search
## to that radius around `at` (for a crow stepping aside).
func _landing_spots(at: Vector3, n: int, reach := 0.0) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if n <= 0:
		return out
	var avoid := _taken()
	var bird_at := at
	if is_instance_valid(_bird):
		bird_at = _bird.global_position
	var space := get_world_3d().direct_space_state
	var near_rocks: Array = perch_areas(at, (reach + 2.0) if reach > 0.0 else 20.0)
	# Under open sky cast from well above; elsewhere (a roof?) from just above you.
	var above := 12.0 if has_ground() else 2.5
	for r in near_rocks:
		var c: Vector3 = r.pos
		var radius: float = r.radius
		var tries := int(clampf(radius * radius * 60.0, 40.0, 900.0))
		for k in tries:
			if out.size() >= n:
				return out
			var x: float
			var z: float
			if reach > 0.0: # a step aside: around `at`, not around the rock
				var a2 := _rng.randf() * TAU
				var d2 := _rng.randf_range(0.5, reach)
				x = at.x + cos(a2) * d2
				z = at.z + sin(a2) * d2
			else:
				var a := _rng.randf() * TAU
				var d := sqrt(_rng.randf()) * radius * 1.1
				x = c.x + cos(a) * d
				z = c.z + sin(a) * d
			var from := Vector3(x, maxf(at.y, c.y) + above, z)
			var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (above + 30.0))
			var hit := space.intersect_ray(q)
			if not can_perch(hit): # the world's say: in Shadow rock tops above the grass
				continue
			var s: Vector3 = hit.position
			if Vector2(s.x - bird_at.x, s.z - bird_at.z).length() < 0.9:
				continue # not where you sit
			var free := true
			for o in out + avoid:
				if o.distance_squared_to(s) < 0.3 * 0.3:
					free = false
					break
			if free:
				out.append(s)
		if reach > 0.0 and not out.is_empty():
			return out
	return out


## Crow calls (recordings in art/crow/audio, see CREDITS.md there; bus "Crows",
## made here if the world has not made it, e.g. Shadow's NightAudio).
## A small pool of 3D players; each follows the crow that calls. As a bird
## (key 1) the escort calls now and then: more often in the air than sitting
## on a rock. Taking off, landing and the transformation set many off at once.
@export var voice_count := 22
@export var burst_calls := 20 ## calls in a takeoff / landing / transformation burst
@export var chatter_air := Vector2(1.2, 4.5) ## seconds between calls while flying
@export var chatter_sitting := Vector2(3.0, 9.0) ## and while the bird sits on a rock
var _caws: Array[AudioStream] = []
var _voices: Array[AudioStreamPlayer3D] = []
var _voice_crow: Array[Crow] = []
var _chatter_left := 3.0


func _setup_voices() -> void:
	if AudioServer.get_bus_index("Crows") < 0: # a world without its own crow bus
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Crows")
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	var n := 0
	while ResourceLoader.exists("res://art/crow/audio/crow_call_%d.wav" % n): # real recordings, cut by tools/cut_crow_calls.py
		_caws.append(load("res://art/crow/audio/crow_call_%d.wav" % n))
		n += 1
	for i in voice_count:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Crows"
		p.unit_size = 5.0
		p.max_distance = 260.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.attenuation_filter_cutoff_hz = 5000.0 # far crows lose their edge
		p.attenuation_filter_db = -10.0
		p.top_level = true
		add_child(p)
		_voices.append(p)
		_voice_crow.append(null)


## One call from crow `c`, after `delay` seconds. Skipped if every voice is busy.
func caw(c: Crow, delay := 0.0) -> void:
	if _caws.is_empty() or not is_instance_valid(c):
		return
	if delay > 0.0:
		var tw := create_tween() # dies with the world, unlike a SceneTree timer
		tw.tween_interval(delay)
		tw.tween_callback(func() -> void:
			if is_instance_valid(c):
				caw(c))
		return
	for i in _voices.size():
		var p := _voices[i]
		if p.playing:
			continue
		p.stream = _caws[_rng.randi() % _caws.size()]
		p.pitch_scale = _rng.randf_range(0.9, 1.1)
		p.volume_db = _rng.randf_range(-4.0, 0.0)
		p.global_position = c.global_position
		_voice_crow[i] = c
		p.play()
		return


## `n` different escort crows call, spread over `spread` seconds.
func chorus(n: int, spread: float, first_delay := 0.0) -> void:
	var pick := escort.filter(func(c: Crow) -> bool: return is_instance_valid(c))
	pick.shuffle()
	for k in mini(n, pick.size()):
		# Front-loaded: most call right away, a few stragglers follow.
		caw(pick[k], first_delay + spread * pow(_rng.randf(), 1.8))


func _voices_tick(delta: float) -> void:
	for i in _voices.size():
		var c := _voice_crow[i]
		if _voices[i].playing and is_instance_valid(c) and c.visible:
			_voices[i].global_position = c.global_position
	if escort.is_empty():
		return
	_chatter_left -= delta
	if _chatter_left > 0.0:
		return
	var r := chatter_sitting if _down else chatter_air
	_chatter_left = _rng.randf_range(r.x, r.y)
	var c := escort[_rng.randi() % escort.size()]
	caw(c)
	if _rng.randf() < 0.35: # another one answers
		caw(escort[_rng.randi() % escort.size()], _rng.randf_range(0.3, 0.9))


## Sub-flocks for the escort (key 1): a murmuration anchored to you. Its
## centre keeps just ahead of you and goes where you go (flock_anchor), with
## a little roaming of its own. Groups of very different size wheel around it, each as one
## body, and every few seconds pick a new radius, height and tightness, now
## and then reversing, so the streams swing, bunch up and stretch out. The
## real crows (Crow) fly at the heads of the groups; SkyFlock draws the
## thousands more that trail behind them as long streams. You (BirdCam) ride
## in one of the streams, carried by it (flow_for). Now and then another
## group rushes at you and streams past, and a big one sweeps across the moon.
@export var group_count := 12
@export var sky_birds := 800 ## drawn by SkyFlock, on top of escort_count real crows
@export var flock_speed := 11.0 ## m/s the centre drifts at; you cruise at the flock's pace
@export_range(0.0, 1.0) var flock_anchor := 0.8 ## how closely the flock follows you (0: it roams on its own)
@export var pass_interval := Vector2(5.0, 10.0) ## seconds between close passes
@export var moon_interval := Vector2(10.0, 18.0) ## seconds between moon crossings
var groups: Array[Dictionary] = []
var _group_weights: PackedFloat32Array = []
var _escort_target: Node3D
var _pass_left := 4.0
var _moon_left := 8.0
var _sky: SkyFlock
var _center := Vector3.ZERO
var _center_vel := Vector3.ZERO
var _heading := 0.0
var _heading_to := 0.0
var _center_h := 18.0 ## height over the ground the centre aims for
var _center_change := 0.0
var _player_group := -1
var _sky_leave := 0.0 ## after going back on foot: seconds the sky birds keep flying off


func _make_groups(target: Node3D) -> void:
	_escort_target = target
	groups.clear()
	_sky_leave = 0.0
	_player_group = -1
	_make_sky()
	var tv: Vector3 = target.get("velocity") if target.get("velocity") is Vector3 else Vector3.ZERO
	var fwd := -target.global_basis.z
	_heading = atan2(fwd.x, fwd.z)
	_heading_to = _heading
	_center = target.global_position + Vector3(fwd.x, 0.0, fwd.z).normalized() * 12.0 + Vector3.UP * 4.0
	_center_vel = tv
	_center_change = 2.0
	for k in group_count:
		var a := TAU * k / group_count
		groups.append({
			"pos": target.global_position + Vector3(cos(a), 0.5, sin(a)) * 4.0,
			"vel": Vector3.ZERO, "basis": Basis.IDENTITY,
			"phase": a, "dir": -1.0 if _rng.randf() < 0.2 else 1.0,
			"r": _rng.randf_range(6.0, 18.0), "h": _rng.randf_range(-2.0, 6.0),
			"spread": 3.5, # starts wide (the burst), then draws together
			"mode": "wheel", "mode_t": 0.0, "side": 1.0, "change": 0.0,
			"r_to": 10.0, "h_to": 2.0, "spread_to": 1.5, "speed": 10.0,
		})
	_pass_left = _rng.randf_range(3.0, 6.0)
	_moon_left = _rng.randf_range(6.0, 10.0)


## Puts crow `c` (escort slot `slot`) into a group, at its own place in it.
func assign_group(c: Crow, slot: int) -> void:
	if groups.is_empty():
		c.group = -1
		return
	var u := fposmod(slot * 0.618034, 1.0) # spread slots over the groups by weight
	var k := 0
	while k < groups.size() - 1 and u > _group_weights[k]:
		k += 1
	c.group = k
	c._offset = Vector3(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 0.45), _rng.randfn(0.0, 2.0))


func _groups_tick(delta: float) -> void:
	if groups.is_empty() or not is_instance_valid(_escort_target):
		return
	if escort.is_empty():
		_sky_leave -= delta
		if _sky_leave <= 0.0: # flown off: gone
			groups.clear()
			if _sky:
				_sky.visible = false
			return
	var t := _escort_target
	var tp := t.global_position
	var tv: Vector3 = t.get("velocity") if t.get("velocity") is Vector3 else Vector3.ZERO
	var fwd := -t.global_basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.05 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP)
	_center_tick(delta, tp, tv)
	var cp := _center
	var cv := _center_vel
	if not _down and not escort.is_empty():
		_pass_left -= delta
		if _pass_left <= 0.0:
			_pass_left = _rng.randf_range(pass_interval.x, pass_interval.y)
			_start_mode(_pick_group(false), "pass")
		_moon_left -= delta
		if _moon_left <= 0.0:
			_moon_left = _rng.randf_range(moon_interval.x, moon_interval.y)
			_start_mode(_pick_group(true), "moon")
	var k_smooth := 1.0 - exp(-delta * 0.5)
	for g in groups:
		g.mode_t += delta
		var goal: Vector3
		var goal_vel: Vector3
		match g.mode:
			"pass":
				# Gather ahead to one side, then rush past you, close.
				var side := right * float(g.side)
				if g.mode_t < 1.6:
					goal = tp + tv * 0.5 + fwd * 24.0 + side * 2.5 + Vector3.UP * 0.6
					goal_vel = tv
				else:
					var u: float = (g.mode_t - 1.6) / 2.4
					goal = tp + fwd * lerpf(24.0, -18.0, u) + side * 2.3 + Vector3.UP * 0.4
					goal_vel = tv - fwd * (42.0 / 2.4)
					if u >= 1.0:
						g.mode = "wheel"
						g.change = 0.0
			"moon":
				# A dark band sliding across the moon, ~35 m out.
				var md := FX.moon_dir()
				var across := md.cross(Vector3.UP).normalized() * float(g.side)
				var u: float = g.mode_t / 5.0
				goal = tp + md * 35.0 + across * lerpf(-18.0, 18.0, u)
				goal_vel = tv + across * (36.0 / 5.0)
				if u >= 1.0:
					g.mode = "wheel"
					g.change = 0.0
			_:
				g.change -= delta
				if g.change <= 0.0:
					g.change = _rng.randf_range(3.0, 8.0)
					g.r_to = _rng.randf_range(4.0, 20.0) # close around you
					g.h_to = _rng.randf_range(-4.0, 7.0)
					g.spread_to = _rng.randf_range(0.7, 2.2)
					g.speed = _rng.randf_range(8.0, 12.0)
					if _rng.randf() < 0.2:
						g.dir = -float(g.dir) # the group turns round
				g.r = lerpf(g.r, g.r_to, k_smooth)
				g.h = lerpf(g.h, g.h_to, k_smooth)
				g.phase += float(g.dir) * float(g.speed) / maxf(g.r, 4.0) * delta
				var d := Vector3(cos(g.phase), 0.0, sin(g.phase))
				goal = cp + cv * 0.35 + d * float(g.r) + Vector3.UP * float(g.h)
				goal_vel = cv + Vector3(-d.z, 0.0, d.x) * float(g.dir) * float(g.speed)
		g.spread = lerpf(g.spread, g.spread_to, 1.0 - exp(-delta * 0.4))
		# The group's centre steers like a bird: swoops, does not jump.
		var want: Vector3 = goal_vel + (goal - g.pos) * 1.6
		g.vel = (g.vel as Vector3).move_toward(want.limit_length(maxf(tv.length(), cv.length()) + 20.0), 30.0 * delta)
		# A murmuration keeps a steady pace: 9-16 m/s over the ground, never
		# hovering; faster only to keep up with you.
		var top := maxf(16.0, Vector2(tv.x, tv.z).length() + 4.0)
		var hs := Vector2(g.vel.x, g.vel.z)
		if hs.length() < 9.0 or hs.length() > top:
			var hd := hs.normalized() if hs.length() > 0.3 else Vector2(sin(_heading), cos(_heading))
			var sp := clampf(hs.length(), 9.0, top)
			g.vel = Vector3(hd.x * sp, g.vel.y, hd.y * sp)
		g.pos += g.vel * delta
		var gp: Vector3 = g.pos
		var fl := _floor_y(gp.x, gp.z, gp.y) + 4.0 # the trailing sky birds do not dodge the ground
		if gp.y < fl:
			g.pos = Vector3(gp.x, fl, gp.z)
			g.vel = Vector3(g.vel.x, maxf(g.vel.y, 0.0), g.vel.z)
		var v: Vector3 = g.vel
		if v.length() > 0.5:
			var b := Basis.looking_at(-v.normalized(), Vector3.UP) # +Z along the flight
			g.basis = (g.basis as Basis).slerp(b, clampf(delta * 3.0, 0.0, 1.0)).orthonormalized()
	if _sky:
		_sky.record(groups, delta)


func _start_mode(k: int, mode: String) -> void:
	if k < 0:
		return
	var g := groups[k]
	g.mode = mode
	g.mode_t = 0.0
	g.side = -1.0 if _rng.randf() < 0.5 else 1.0
	g.spread_to = 0.6 if mode == "pass" else 1.6


## A group to send: a small one for a pass, the biggest for the moon; never
## one already busy.
func _pick_group(big: bool) -> int:
	var best := -1
	var best_n := -1 if big else 1 << 30
	var counts := PackedInt32Array(); counts.resize(groups.size())
	for c in escort:
		if is_instance_valid(c) and c.group >= 0 and c.state == Crow.State.ESCORT:
			counts[c.group] += 1
	for k in groups.size():
		if groups[k].mode != "wheel" or counts[k] < 6 or k == _player_group:
			continue
		if (big and counts[k] > best_n) or (not big and counts[k] < best_n):
			best_n = counts[k]
			best = k
	return best


## The murmuration's centre: drifts over the land at flock_speed on a slowly
## wandering heading, 10-30 m up. If you break away it turns after you; it
## stays on the map; with the bird sitting on a rock it hangs over it; after
## you go back on foot it flies off, away from you.
func _center_tick(delta: float, tp: Vector3, tv := Vector3.ZERO) -> void:
	if _down:
		var to := tp + Vector3.UP * 10.0
		_center_vel = _center_vel.lerp((to - _center) * 0.8, 1.0 - exp(-delta * 2.0))
		_center += _center_vel * delta
		return
	_center_change -= delta
	if _center_change <= 0.0:
		_center_change = _rng.randf_range(4.0, 9.0)
		_heading_to = _heading + _rng.randf_range(-1.3, 1.3)
		_center_h = _rng.randf_range(10.0, 30.0)
	var away := Vector2(_center.x - tp.x, _center.z - tp.z)
	if escort.is_empty(): # leaving: straight away from you
		_heading_to = atan2(away.x, away.y)
	elif away.length() > 45.0: # you broke away: come after you
		_heading_to = lerp_angle(_heading_to, atan2(-away.x, -away.y), clampf((away.length() - 45.0) / 30.0, 0.0, 1.0))
	var ar := area()
	var lim: float = ar.radius * 0.64
	var ac: Vector3 = ar.center
	if Vector2(_center.x - ac.x, _center.z - ac.z).length() > lim:
		_heading_to = atan2(ac.x - _center.x, ac.z - _center.z)
	_heading = lerp_angle(_heading, _heading_to, clampf(delta * 0.35, 0.0, 1.0))
	var want := Vector3(sin(_heading), 0.0, cos(_heading)) * flock_speed
	want.y = clampf((_floor_y(_center.x, _center.z, _center.y) + _center_h - _center.y) * 0.4, -3.0, 3.0)
	if not escort.is_empty():
		# Anchored to you: the centre keeps just ahead of you and goes where you
		# go, at your speed (flock_anchor 1: fully; 0: the flock roams on its own).
		var to := tp + Vector3(tv.x, 0.0, tv.z) * 0.6 + Vector3.UP * 3.0
		var follow := tv + ((to - _center) * 0.9).limit_length(18.0)
		want = want.lerp(follow, flock_anchor)
	_center_vel = _center_vel.move_toward(want, 14.0 * delta)
	_center += _center_vel * delta


func _floor_y(x: float, z: float, from_y: float) -> float:
	return ground(x, z, from_y)


## BirdCam asks where the flock carries it: the group it rides with, a point
## inside that group's stream (on its path ~1 s behind the head, with birds
## ahead of you and behind) and how the stream moves there. You keep your
## stream unless another one's is less than half as far, so you are not
## thrown from one to the next.
func flow_for(pos: Vector3) -> Dictionary:
	if groups.is_empty() or escort.is_empty():
		return {}
	var sky := _sky != null and _sky.visible
	var best := -1
	var best_d := INF
	for k in groups.size():
		if groups[k].mode != "wheel" and k != _player_group:
			continue
		var p: Vector3 = _sky.path_at(k, 1.0) if sky else groups[k].pos
		var d := pos.distance_to(p)
		if k == _player_group:
			d *= 0.5
		if d < best_d:
			best_d = d
			best = k
	if best < 0:
		return {}
	_player_group = best
	var g := groups[best]
	var v: Vector3 = g.vel
	var at: Vector3 = g.pos - v.normalized() * minf(v.length() * 0.5, 6.0)
	if sky:
		at = _sky.path_at(best, 1.0)
		v = (_sky.path_at(best, 0.9) - _sky.path_at(best, 1.1)) / 0.2 # the stream's motion where you are
	return {"vel": v, "point": at, "group": best}


## The group shares and the sky birds: made once, at load (SkyFlock compiles
## its shader then), and kept; each transformation reuses them.
func _make_sky() -> void:
	if _group_weights.size() != group_count:
		_group_weights.clear()
		var total := 0.0
		for k in group_count:
			total += _rng.randf_range(0.4, 2.2)
			_group_weights.append(total)
		for k in group_count:
			_group_weights[k] /= total
	if _sky == null and sky_birds > 0:
		_sky = SkyFlock.new()
		_sky.name = "SkyFlock"
		add_child(_sky)
		_sky.setup(sky_birds, group_count, _group_weights, _rng)


## The world names special perches (Shadow: rocks above the grass): fly low
## over one and the bird lands. Elsewhere any floor would do, so the bird
## lands only when you brake or sink onto it.
func lands_easily() -> bool:
	return get_parent() != null and get_parent().has_method("crow_can_perch")


## Does what this ray hit stop the bird? (A world can let it through
## invisible walls that are only there for people on foot.)
func blocks(hit: Dictionary) -> bool:
	var w := get_parent()
	if w and w.has_method("crow_blocks"):
		return w.crow_blocks(hit)
	return true
