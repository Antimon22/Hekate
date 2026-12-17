extends Node3D
## White doves round his halo (dove.glb, see LICENSES.md). They fly along the
## ring in loose bands, land on its stones, sit, peck and fly on. Comes a crow
## near (the crow form, its flock, other players as crows, the crow man's
## visitors), all of them burst away from it, far out over the clouds, and only
## come back once no crow has been near for a while.
## They are nearly five times life size: the halo is 100 m across, they must
## be seen from the city.

enum State { FLY, LAND, SIT, AWAY }

const SCENE := preload("res://worlds/monster/doves/dove.glb")
# The ring, measured from the model (Stein_Halo).
const MID := Vector3(147.4, 113.5, -36.8)
const AXIS := Vector3(-0.6162, 0.489, 0.6174)
const RADIUS := 41.7
const COUNT := 66
const BANDS := 6
const SIZE := 4.8
const SPEED := 10.5
const FEAR := 48.0 ## metres a crow may come near the ring
const BACK := 80.0 ## none nearer than this ...
const CALM := 7.0 ## ... for so many seconds, then they return


class Dove:
	var node: Node3D
	var ap: AnimationPlayer
	var fly: Node3D
	var sit: Node3D
	var state := State.FLY
	var vel := Vector3.ZERO
	var band := 0
	var place := Vector3.ZERO ## beside its band: along, outward, across
	var perch := -1
	var left := 0.0 ## seconds in this state
	var beat := 0.0 ## until it changes between flapping and sailing
	var sail := false
	var roll := 0.0
	var late := 0.0 ## not all startle at once
	var flee := Vector3.ZERO


var scared := false
var doves: Array[Dove] = []
var _perches: Array[Vector3] = []
var _taken := {}
var _bands: Array[Dictionary] = []
var _x: Vector3
var _y: Vector3
var _quiet := 0.0
var _look := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _threats: Array[Vector3] = []


func _ready() -> void:
	_rng.seed = 27
	_x = AXIS.cross(Vector3.UP).normalized()
	_y = _x.cross(AXIS).normalized()
	for k in BANDS:
		_bands.append({"angle": TAU * k / BANDS, "way": -1.0 if k == 2 else 1.0, "seed": _rng.randf() * 100.0})
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.75
	mat.metallic_specular = 0.3
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.backlight_enabled = true
	mat.backlight = Color(0.5, 0.48, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(0.12, 0.12, 0.125) # white against a bright sky
	for i in COUNT:
		var d := Dove.new()
		d.node = SCENE.instantiate()
		d.node.scale = Vector3.ONE * SIZE * _rng.randf_range(0.88, 1.1)
		add_child(d.node)
		d.ap = d.node.find_children("*", "AnimationPlayer", true, false)[0]
		for n: String in ["fly", "glide", "sit"]:
			d.ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		for mi: MeshInstance3D in d.node.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = mat
			mi.visibility_range_end = 420.0
			if str(mi.name).begins_with("Fly"):
				d.fly = mi
			else:
				d.sit = mi
		d.band = i % BANDS
		d.place = Vector3(_rng.randfn(0.0, 6.0), _rng.randf_range(-2.0, 9.0), _rng.randfn(0.0, 4.0))
		d.left = _rng.randf_range(4.0, 50.0)
		d.node.position = _goal(d)
		_flying(d, true)
		doves.append(d)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_inside_tree():
		_find_perches()


## Point on the ring at `angle`, `out` metres outward, `side` along its axis.
func ring(angle: float, out := 0.0, side := 0.0) -> Vector3:
	return MID + (_x * cos(angle) + _y * sin(angle)) * (RADIUS + out) + AXIS * side


func ring_distance(p: Vector3) -> float:
	var q := p - MID
	var h := q.dot(AXIS)
	return Vector2((q - AXIS * h).length() - RADIUS, h).length()


## Level places on top of the ring's stones.
func _find_perches() -> void:
	var space := get_world_3d().direct_space_state
	for i in 420:
		var p := ring(_rng.randf() * TAU, _rng.randf_range(-7.0, 7.0), _rng.randf_range(-5.0, 5.0))
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 14.0, p + Vector3.DOWN * 6.0, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit.normal.y < 0.8 or ring_distance(hit.position) > 16.0:
			continue
		var at: Vector3 = hit.position
		if not _perches.any(func(o: Vector3) -> bool: return o.distance_to(at) < 1.3):
			_perches.append(at)
	print("[doves] %d places to sit on the halo" % _perches.size())


func _goal(d: Dove) -> Vector3:
	var b := _bands[d.band]
	var s: float = b.seed
	var a: float = b.angle + d.place.x / RADIUS
	var out := 6.0 + sin(_t * 0.21 + s) * 6.0 + d.place.y + sin(_t * 0.9 + d.place.x) * 1.2
	var side := sin(_t * 0.17 + s * 1.7) * 13.0 + d.place.z + sin(_t * 0.7 + d.place.y * 2.0) * 1.5
	return ring(a, out, side)


func _process(delta: float) -> void:
	_t += delta
	for b in _bands:
		b.angle += b.way * delta * SPEED / (RADIUS + 8.0)
	_look -= delta
	if _look <= 0.0:
		_look = 0.25
		_watch()
	for d in doves:
		_move(d, delta)


## Is there a crow about?
func _watch() -> void:
	_threats.clear()
	var near := INF
	for p in _crows():
		var far := ring_distance(p)
		near = minf(near, far)
		if far < BACK:
			_threats.append(p)
	if near < FEAR and not scared:
		scared = true
		for d in doves:
			d.late = _rng.randf_range(0.0, 0.5)
			d.left = 0.0
	if scared:
		_quiet = 0.0 if near < BACK else _quiet + 0.25
		if _quiet > CALM:
			scared = false
			_quiet = 0.0
			for d in doves:
				d.late = _rng.randf_range(0.0, 6.0)


func _crows() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for n: Node3D in get_tree().get_nodes_in_group("crow_visitors"):
		out.append(n.global_position)
	var world := get_parent()
	var flock := world.get_node_or_null("Crows") as CrowFlock
	if flock:
		for c in flock.crows:
			if is_instance_valid(c) and c.visible:
				out.append(c.global_position)
	var bird := world.get_node_or_null("BirdCam") as BirdCam
	if bird and bird.active:
		out.append(bird.global_position)
	var player := world.get_node_or_null("Player") as Player
	if player and player.crow_form:
		for r: Dictionary in player.crow_form.remote_birds().values():
			if is_instance_valid(r.proxy):
				out.append((r.proxy as Node3D).global_position)
	return out


func _move(d: Dove, delta: float) -> void:
	d.late -= delta
	d.left -= delta
	if scared and d.state != State.AWAY and d.late <= 0.0:
		_startle(d)
	match d.state:
		State.FLY:
			_steer(d, _goal(d), SPEED, 1.6, delta)
			if d.left <= 0.0:
				d.left = _rng.randf_range(3.0, 8.0)
				_seek_perch(d)
		State.AWAY:
			var to: Vector3 = d.flee + Vector3(sin(_t * 0.23 + d.place.x), 0.25 * sin(_t * 0.31 + d.place.y), cos(_t * 0.23 + d.place.x)) * 32.0
			for p in _threats:
				var gap := d.node.position - p
				if gap.length() < 45.0:
					to = d.node.position + gap.normalized() * 60.0
			var hurry := 1.9 if d.left > 0.0 else 1.15
			_steer(d, to, SPEED * hurry, 2.6, delta)
			if not scared and d.late <= 0.0:
				d.state = State.FLY
				d.left = _rng.randf_range(16.0, 60.0)
		State.LAND:
			var spot := _perches[d.perch]
			var off := spot - d.node.position
			var far := off.length()
			if far < 0.45 or (far < 2.0 and off.dot(d.vel) < 0.0):
				d.state = State.SIT
				d.left = _rng.randf_range(10.0, 45.0)
				d.beat = _rng.randf_range(1.0, 6.0)
				d.node.position = spot
				_turn(d, Vector3(d.vel.x, 0.0, d.vel.z), 0.0)
				d.vel = Vector3.ZERO
				_flying(d, false)
				return
			# In from above, slower and slower.
			var via := spot + Vector3.UP * clampf(far * 0.3 - 0.4, 0.0, 5.0)
			_steer(d, via, clampf(far * 1.1, 2.2, SPEED), 4.5, delta)
			if d.left < -25.0:
				_leave_perch(d)
		State.SIT:
			d.beat -= delta
			if d.beat <= 0.0:
				d.beat = _rng.randf_range(2.0, 9.0)
				if _rng.randf() < 0.55:
					d.ap.play("peck", 0.2)
					d.ap.queue("sit")
				else:
					d.node.rotation.y += _rng.randf_range(-0.7, 0.7)
			if d.left <= 0.0:
				_leave_perch(d)


func _startle(d: Dove) -> void:
	var from := Vector3.ZERO
	var near := INF
	for p in _threats:
		if p.distance_to(d.node.position) < near:
			near = p.distance_to(d.node.position)
			from = p
	var dir := d.node.position - from if near < INF else d.node.position - MID
	dir = (dir.normalized() + (MID - from).normalized()) * 0.5 if near < INF else dir
	dir.y = 0.0
	if dir.length() < 0.1:
		dir = Vector3(1.0, 0.0, 0.0)
	dir = dir.normalized().rotated(Vector3.UP, _rng.randfn(0.0, 0.3))
	var side := dir.cross(Vector3.UP)
	d.flee = MID + dir * _rng.randf_range(170.0, 230.0) + side * _rng.randfn(0.0, 25.0) + Vector3.UP * _rng.randf_range(15.0, 55.0)
	if d.state == State.SIT or d.state == State.LAND:
		_leave_perch(d)
		d.vel = dir * 4.0 + Vector3.UP * 5.0
	d.state = State.AWAY
	d.left = _rng.randf_range(9.0, 14.0)


func _seek_perch(d: Dove) -> void:
	if scared or _perches.is_empty() or _taken.size() > COUNT * 0.45:
		return
	var best := -1
	var near := 45.0
	for k in 14:
		var i := _rng.randi() % _perches.size()
		var off := _perches[i] - d.node.position
		# Not behind it, and rather a place from where it can glide down.
		if not _taken.has(i) and off.length() < near and off.length() > 8.0 and off.normalized().dot(d.vel.normalized()) > 0.1 and off.y < 4.0:
			near = off.length()
			best = i
	if best >= 0:
		d.perch = best
		_taken[best] = true
		d.state = State.LAND
		d.left = 0.0


func _leave_perch(d: Dove) -> void:
	_taken.erase(d.perch)
	d.perch = -1
	if d.state == State.SIT:
		var out := d.node.position - MID
		out -= AXIS * out.dot(AXIS)
		d.vel = Vector3.UP * 4.5 + out.normalized() * 3.0
		_flying(d, true)
	d.state = State.FLY
	d.left = _rng.randf_range(20.0, 70.0)


func _flying(d: Dove, on: bool) -> void:
	d.fly.visible = on
	d.sit.visible = not on
	d.sail = false
	d.beat = _rng.randf_range(1.0, 4.0)
	d.ap.play("fly" if on else "sit", 0.0)
	d.ap.seek(_rng.randf() * d.ap.current_animation_length, true)
	d.ap.speed_scale = 2.6 if on else 1.0


func _steer(d: Dove, to: Vector3, speed: float, grip: float, delta: float) -> void:
	var off := to - d.node.position
	var far := off.length()
	# Hurries when far behind its place in the band, drifts when it has it.
	var want := off / maxf(far, 0.01) * speed * clampf(0.55 + far * 0.07, 0.55, 1.35)
	if d.state == State.FLY:
		var b := _bands[d.band]
		var a: float = b.angle + d.place.x / RADIUS
		var along: Vector3 = (_y * cos(a) - _x * sin(a)) * b.way
		want = along * SPEED + off.limit_length(12.0) * 0.8
	var before := d.vel
	d.vel = d.vel.lerp(want, 1.0 - exp(-grip * delta))
	d.node.position += d.vel * delta
	var flat := Vector3(d.vel.x, 0.0, d.vel.z)
	var was := Vector3(before.x, 0.0, before.z)
	if flat.length() > 0.3 and was.length() > 0.3:
		var bank := clampf(was.signed_angle_to(flat, Vector3.UP) / maxf(delta, 0.001) * -0.9, -0.9, 0.9)
		d.roll = lerpf(d.roll, bank, 1.0 - exp(-4.0 * delta))
		_turn(d, d.vel, d.roll)
	# Flaps, sails a while, flaps; always flaps when climbing or braking.
	d.beat -= delta
	var work := d.vel.y > 1.2 or d.state == State.LAND and speed < 6.0 or d.state == State.AWAY and d.left > 0.0
	if d.sail and (work or d.beat <= 0.0):
		d.sail = false
		d.beat = _rng.randf_range(1.5, 4.5)
		d.ap.play("fly", 0.25)
	elif not d.sail and not work and d.beat <= 0.0:
		d.sail = true
		d.beat = _rng.randf_range(0.8, 2.6)
		d.ap.play("glide", 0.3)
	d.ap.speed_scale = 1.0 if d.sail else (4.0 if work else 2.8)


## Looks along `dir` (the model faces -Z), nose no steeper than 45 degrees.
func _turn(d: Dove, dir: Vector3, roll: float) -> void:
	var flat := Vector2(dir.x, dir.z).length()
	if flat < 0.01:
		return
	var s := d.node.scale
	d.node.basis = Basis.from_euler(Vector3(clampf(atan2(dir.y, flat), -0.75, 0.75) * 0.7, atan2(-dir.x, -dir.z), roll)).scaled_local(s)
