class_name Crow
extends Node3D
## One crow ("Crow" by alexanders823, CC BY 4.0, see art/crow/CREDITS.md).
## It sits on a rock top above the tall grass, idles, pecks, looks around and
## hops or walks between spots on the rock. When the player comes close it
## takes off, flies to another rock (flapping, with glides) and lands there.
## The flock (CrowFlock) hands out perches and tells neighbours to flee too.
##
## The model faces +Z (Blender -Y forward), its clips are all in place:
## idle, walk, hop, peck, look_around, takeoff, fly, glide, land.

const SCENE := preload("res://art/crow/crow.glb")
const WALK_STRIDE := 0.15 ## metres covered by one walk cycle (14 frames)
const WALK_CYCLE := 14.0 / 24.0
const LOOPS := ["idle", "walk", "fly", "glide"]
const AIM_CLEAR := 2.5 ## escort: height kept over ground, rocks and water (grass is 1.6 m)
const MIN_CLEAR := 1.7 ## escort: never lower than this

enum State { PERCHED, WALK, HOP, TAKEOFF, FLY, LAND, ESCORT }

@export var fly_speed := 9.0 ## m/s, cruising
@export var walk_speed := 0.22 ## m/s on the rock top
@export var flee_distance := 9.0 ## player walking or jogging
@export var flee_distance_sprint := 15.0
@export var flee_distance_crouch := 4.5

var flock: CrowFlock
var perch := -1 ## index into flock.perches
var state := State.PERCHED

static var _material: Material

var _ap: AnimationPlayer
var _rng := RandomNumberGenerator.new()
var _t := 0.0 ## time in the current state
var _action_left := 0.0 ## perched: until the next idle action
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _vel := Vector3.ZERO
var _yaw := 0.0
var _roll := 0.0
var _cruise := 18.0 ## flight height above the ground
var _glide_left := 0.0
var _flap_left := 0.0
var _calm := 0.0 ## seconds after landing before it can be scared again
var _pitch := 0.0 ## nose up (+) in flight
var _leave := false ## flying off to be removed, not to a perch
var escort: Node3D ## circling this (BirdCam), state ESCORT
var _orbit_r := 6.0
var _orbit_w := 1.2
var _orbit_phase := 0.0
var _orbit_h := 0.0
var _orbit_bob := 0.0
var group := -1 ## escort sub-flock (CrowFlock.groups), -1: own orbit
var _offset := Vector3.ZERO ## place in the group: x side, y up, z along the flight (scaled by its spread)
var _burst := 0.0 ## seconds left of flying out of the player's body


func _ready() -> void:
	_rng.randomize()
	var model: Node3D = SCENE.instantiate()
	add_child(model)
	_ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	for n in LOOPS:
		if _ap.has_animation(n):
			_ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	_ap.animation_finished.connect(_on_clip_done)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = _feather_material(mi.get_active_material(0))
	_play("idle", 0.0)
	_ap.seek(_rng.randf() * _ap.current_animation_length, true)
	_action_left = _rng.randf_range(1.0, 5.0)
	_yaw = _rng.randf() * TAU
	_apply_turn(0.0)


## A spare crow waiting in the flock's pool: hidden, still, not animated.
func park() -> void:
	escort = null
	_leave = false
	_burst = 0.0
	perch = -1
	state = State.PERCHED
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


## Out of the pool again, ready to be placed.
func unpark() -> void:
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	speed_scale_reset()


func speed_scale_reset() -> void:
	if _ap:
		_ap.speed_scale = 1.0


## The feathers come from the texture's alpha: cut out (no sorting problems
## among thousands of grass blades), smoothed by alpha-to-coverage under MSAA.
static func _feather_material(src: Material) -> Material:
	if _material == null and src is StandardMaterial3D:
		var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.45
		m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Matte feathers: the model's metal/roughness map makes them shine white
		# in the moonlight when seen from above.
		m.metallic = 0.0
		m.metallic_texture = null
		m.roughness_texture = null
		m.roughness = 0.78
		m.metallic_specular = 0.25
		m.albedo_color = Color(0.55, 0.55, 0.58) # crows are near black, even in moonlight
		_material = m
	return _material if _material else src


func _play(clip: String, blend := 0.2, speed := 1.0) -> void:
	_ap.play(clip, blend, speed)


func _process(delta: float) -> void:
	_t += delta
	_calm = maxf(0.0, _calm - delta)
	match state:
		State.PERCHED:
			_perched(delta)
		State.WALK:
			_walk(delta)
		State.HOP:
			_hop()
		State.TAKEOFF:
			_takeoff(delta)
		State.FLY:
			_fly(delta)
		State.ESCORT:
			_escort(delta)
		State.LAND:
			_land()


# ------------------------------------------------------------ on the rock ----

func _perched(delta: float) -> void:
	if _scared():
		flee()
		return
	_action_left -= delta
	if _action_left > 0.0 or _ap.current_animation not in ["idle", ""]:
		return
	var r := _rng.randf()
	if r < 0.3:
		_play("peck")
	elif r < 0.5:
		_play("look_around")
	elif r < 0.9 and perch < 0:
		_action_left = _rng.randf_range(1.0, 4.0) # sitting beside the bird: stays put
	elif r < 0.75:
		_start_move(false)
	elif r < 0.9:
		_start_move(true)
	else:
		_action_left = _rng.randf_range(2.0, 6.0) # just sit


func _on_clip_done(clip: StringName) -> void:
	match clip:
		&"peck", &"look_around":
			_play("idle")
			_action_left = _rng.randf_range(1.5, 6.0)
		&"takeoff":
			if state == State.TAKEOFF:
				_enter_fly()
		&"land":
			if state == State.LAND:
				_settle()


## Walk or hop to another spot on the same rock top.
func _start_move(hop: bool) -> void:
	var spot := flock.spot_on(perch, _rng)
	if spot.distance_to(global_position) < 0.15:
		_action_left = 2.0
		return
	_from = global_position
	_to = spot
	var d := _to - _from
	_yaw = atan2(d.x, d.z)
	_t = 0.0
	if hop:
		state = State.HOP
		_play("hop", 0.1)
	else:
		state = State.WALK
		_play("walk", 0.25, walk_speed * WALK_CYCLE / WALK_STRIDE)


func _walk(delta: float) -> void:
	_apply_turn(delta * 6.0)
	var d := _to - global_position
	var step := walk_speed * delta
	if Vector2(d.x, d.z).length() <= step:
		global_position = _to
		_back_to_idle()
		return
	var flat := Vector3(d.x, 0.0, d.z).normalized() * step
	global_position += flat
	global_position.y = flock.top_height(global_position, _to.y)
	if _scared():
		flee()


func _hop() -> void:
	_apply_turn(1.0)
	# The clip: crouch 0-4, airborne 4-11, landing 11-16 (frames at 24 fps).
	var u := clampf((_t * 24.0 - 4.0) / 7.0, 0.0, 1.0)
	var flat := _from.lerp(_to, u * u * (3.0 - 2.0 * u))
	flat.y = lerpf(_from.y, _to.y, u)
	global_position = flat
	if _t > 16.0 / 24.0:
		global_position = _to
		_back_to_idle()


func _back_to_idle() -> void:
	state = State.PERCHED
	_play("idle", 0.25)
	_action_left = _rng.randf_range(1.5, 5.0)


func _scared() -> bool:
	if escort != null:
		return false # with the bird (key 1): not afraid
	if _calm > 0.0 or FX.player == null:
		return false
	var p := FX.player as Player
	var reach := flee_distance
	if p.is_sprinting:
		reach = flee_distance_sprint
	elif p.is_crouching:
		reach = flee_distance_crouch
	return global_position.distance_squared_to(p.global_position) < reach * reach


# ----------------------------------------------------------------- flight ----

## A freshly spawned crow: stands looking toward `look_at_pos` for `delay`
## seconds, then takes off away from the player (F4).
func launch(look_at_pos: Vector3, delay: float) -> void:
	var d := look_at_pos - global_position
	_yaw = atan2(d.x, d.z)
	_apply_turn(1.0)
	_calm = delay + 0.1 # not scared off before its moment
	_action_left = 999.0
	flee(delay)
	if delay <= 0.0 and state == State.TAKEOFF:
		# Already in the air: skip the crouch at the start of the take-off.
		_t = 0.35
		_ap.seek(0.35, true)
		_vel = Vector3.UP * 1.5


## Take off and fly to another rock. Neighbours on the same rock follow.
func flee(delay := 0.0) -> void:
	if escort != null:
		return
	if state in [State.TAKEOFF, State.FLY, State.LAND, State.ESCORT]:
		return
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(flee)
		return
	var away := Vector3.ZERO
	if FX.player:
		away = global_position - FX.player.global_position
	relocate(away)
	flock.alarm(self)


## Fly to another perch, away from `away` if given (otherwise anywhere).
func relocate(away := Vector3.ZERO) -> void:
	if escort != null:
		return # sitting with the bird: it stays
	if state in [State.TAKEOFF, State.FLY, State.LAND, State.ESCORT]:
		return
	var next := flock.claim_perch(self, away, _rng)
	if next < 0:
		return
	perch = next
	_from = global_position
	_to = flock.spot_on(perch, _rng)
	var d := _to - _from
	if away.length() > 0.1:
		d = away # first away from the danger, then it turns toward the target
	_yaw = atan2(d.x, d.z)
	_apply_turn(1.0)
	_cruise = _rng.randf_range(12.0, 24.0)
	_vel = Vector3.ZERO
	state = State.TAKEOFF
	_t = 0.0
	_play("takeoff", 0.1)


func _takeoff(delta: float) -> void:
	# Push off after the crouch, climbing steeply while the wings get going.
	if _t > 0.35:
		var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw))
		_vel = _vel.move_toward(fwd * 4.0 + Vector3.UP * 3.0, 9.0 * delta)
		global_position += _vel * delta
	if _t > 1.6:
		_enter_fly()


func _enter_fly() -> void:
	state = State.FLY
	_t = 0.0
	_flap_left = _rng.randf_range(2.0, 4.0)
	_glide_left = 0.0
	_play("fly", 0.25, _rng.randf_range(0.9, 1.1))


func _fly(delta: float) -> void:
	if _leave:
		var cam := get_viewport().get_camera_3d()
		if cam and global_position.distance_to(cam.global_position) > 110.0:
			flock.remove(self)
			return
		if Vector2(_to.x - global_position.x, _to.z - global_position.z).length() < 30.0:
			_to += Vector3(_vel.x, 0.0, _vel.z).normalized() * 150.0 # keep going
	var to_target := _to - global_position
	var flat := Vector2(to_target.x, to_target.z)
	var dist := flat.length()
	var ground := flock.terrain.get_height(global_position.x, global_position.z)
	# Height: cruise, then come down along a glide slope on the approach.
	var want_y := maxf(ground + _cruise, _to.y + 2.0)
	if dist < 45.0:
		want_y = lerpf(_to.y + 0.6, want_y, clampf((dist - 3.0) / 42.0, 0.0, 1.0))
	var speed := lerpf(3.0, fly_speed, clampf(dist / 20.0, 0.0, 1.0))
	var want := Vector3(flat.x, 0.0, flat.y).normalized() * speed
	want.y = clampf((want_y - global_position.y) * 1.2, -3.5, 3.0)
	# Crows landing with the bird come in fast from the swirl: steer harder.
	_vel = _vel.move_toward(want, (16.0 if escort != null else 6.0) * delta)
	global_position += _vel * delta
	var old_yaw := _yaw
	if Vector2(_vel.x, _vel.z).length() > 0.3:
		_yaw = lerp_angle(_yaw, atan2(_vel.x, _vel.z), clampf(delta * 3.0, 0.0, 1.0))
	var turn := angle_difference(old_yaw, _yaw) / maxf(delta, 1e-4)
	_roll = lerpf(_roll, clampf(-turn * 0.35, -0.7, 0.7), clampf(delta * 4.0, 0.0, 1.0))
	_pitch = lerpf(_pitch, 0.0, clampf(delta * 2.0, 0.0, 1.0))
	_apply_turn(1.0)
	# Flap in bouts, glide between them and on the way down.
	var descending := _vel.y < -0.8
	if _ap.current_animation == "fly":
		_flap_left -= delta
		if _flap_left <= 0.0 or (descending and dist > 6.0):
			_play("glide", 0.35)
			_glide_left = _rng.randf_range(1.2, 3.0)
	else:
		_glide_left -= delta
		if _glide_left <= 0.0 and (not descending or _vel.y > -0.3):
			_play("fly", 0.3)
			_flap_left = _rng.randf_range(1.5, 4.0)
	if dist < (3.0 if escort != null else 2.2) and absf(to_target.y) < 1.5:
		state = State.LAND
		_t = 0.0
		_from = global_position
		_play("land", 0.15)


func _land() -> void:
	var u := clampf(_t / 0.55, 0.0, 1.0)
	global_position = _from.lerp(_to, u * u * (3.0 - 2.0 * u))
	_roll = lerpf(_roll, 0.0, 0.2)
	_apply_turn(1.0)
	if _t > 26.0 / 24.0:
		_settle()


func _settle() -> void:
	global_position = _to
	_roll = 0.0
	_pitch = 0.0
	_apply_turn(1.0)
	state = State.PERCHED
	_calm = 4.0
	_play("idle", 0.3)
	_action_left = _rng.randf_range(1.0, 4.0)


# ---------------------------------------------------------------- escort ----

## Circle `target` (the bird camera, which has a `velocity`) as one of
## `slots` crows: own radius, height and phase, all turning the same way so
## the flock wheels around you like one swirl.
func join_escort(target: Node3D, slot: int, slots: int) -> void:
	escort = target
	_orbit_r = _rng.randf_range(2.0, 22.0)
	# 7-10 m/s around you; the close ones slower, so they do not spin in place
	_orbit_w = _rng.randf_range(7.0, 10.0) / maxf(_orbit_r, 5.0)
	_orbit_phase = TAU * slot / slots + _rng.randf_range(-0.2, 0.2)
	_orbit_h = _rng.randf_range(-6.0, 6.0)
	_orbit_bob = _rng.randf() * TAU
	flock.assign_group(self, slot)
	_leave = false
	_vel = (target.get("velocity") as Vector3) if target.get("velocity") is Vector3 else Vector3.ZERO
	state = State.ESCORT
	_t = 0.0
	_flap_left = _rng.randf_range(0.5, 2.5)
	_play("fly", 0.0, _rng.randf_range(0.9, 1.15))
	_ap.seek(_rng.randf() * _ap.current_animation_length, true)


func _escort(delta: float) -> void:
	if not is_instance_valid(escort):
		release(true)
		return
	var tp := escort.global_position
	var tv: Vector3 = escort.get("velocity") if escort.get("velocity") is Vector3 else Vector3.ZERO
	var spot: Vector3
	var goal_vel: Vector3
	if group >= 0:
		# Part of a sub-flock (CrowFlock groups): its own place in the group,
		# which drifts a little so the group breathes.
		var g: Dictionary = flock.groups[group]
		var b: Basis = g.basis
		var o := _offset * float(g.spread)
		o += Vector3(sin(_t * 0.7 + _orbit_bob), sin(_t * 0.9 + _orbit_bob * 2.0) * 0.5, cos(_t * 0.6 + _orbit_bob)) * 0.6
		spot = g.pos + b * o
		goal_vel = g.vel
	else:
		_orbit_phase += _orbit_w * delta
		var dir := Vector3(cos(_orbit_phase), 0.0, sin(_orbit_phase))
		spot = tp + dir * _orbit_r + tv * 0.35 # a little ahead, so they stay in view
		spot.y += _orbit_h + sin(_t * 0.8 + _orbit_bob) * 1.2
		goal_vel = tv + Vector3(-dir.z, 0.0, dir.x) * _orbit_r * _orbit_w
	spot.y = maxf(spot.y, _floor_at(spot, Vector3.ZERO) + AIM_CLEAR)
	var want := goal_vel + (spot - global_position) * 1.8
	# Keep clear of the ground and the rocks, looking ahead along the flight.
	var floor_ahead := _floor_at(global_position, _vel)
	if global_position.y < floor_ahead + AIM_CLEAR:
		want.y = maxf(want.y, (floor_ahead + AIM_CLEAR - global_position.y) * 5.0 + 1.0)
	# Never through the camera: push out of a 1.5 m bubble around it.
	var off := global_position - tp
	if off.length() < 1.5:
		want += off.normalized() * (1.5 - off.length()) * 10.0
	want = want.limit_length(tv.length() + 16.0)
	# Bursting out of the body: keep the outward throw a moment, then swing in.
	_burst = maxf(0.0, _burst - delta)
	_vel = _vel.move_toward(want, (6.0 if _burst > 0.0 else 28.0) * delta)
	global_position += _vel * delta
	# Hard floor: never into the grass, the ground, a rock or the lake.
	var low := _floor_at(global_position, Vector3.ZERO) + (0.3 if _burst > 0.0 else MIN_CLEAR)
	if global_position.y < low:
		global_position.y = low
		_vel.y = maxf(_vel.y, 0.0)
	# Heading along the flight path, banked into the circle, nose with the climb.
	var old_yaw := _yaw
	var hv := Vector2(_vel.x, _vel.z)
	if hv.length() > 0.3:
		_yaw = lerp_angle(_yaw, atan2(_vel.x, _vel.z), clampf(delta * 6.0, 0.0, 1.0))
	var turn := angle_difference(old_yaw, _yaw) / maxf(delta, 1e-4)
	_roll = lerpf(_roll, clampf(-turn * 0.35, -0.8, 0.8), clampf(delta * 4.0, 0.0, 1.0))
	_pitch = lerpf(_pitch, clampf(atan2(_vel.y, maxf(hv.length(), 0.1)) * 0.6, -0.5, 0.5), clampf(delta * 3.0, 0.0, 1.0))
	_apply_turn(1.0)
	# Flap when climbing or catching up, glide in between; beats faster at speed.
	var speed := _vel.length()
	var hard := _vel.y > 1.0 or (spot - global_position).length() > 6.0
	if _ap.current_animation == "fly":
		_flap_left -= delta
		if _flap_left <= 0.0 and not hard:
			_play("glide", 0.35)
			_glide_left = _rng.randf_range(0.8, 2.2)
	else:
		_glide_left -= delta
		if _glide_left <= 0.0 or hard:
			_play("fly", 0.3)
			_flap_left = _rng.randf_range(1.2, 3.0)
	_ap.speed_scale = clampf(speed / 10.0, 0.9, 1.6)


## Height of what is below `p` (ground, rock top or lake surface); with a
## velocity, also what lies 0.6 s ahead, so a crow rises before a slope or
## an outcrop instead of hitting it.
func _floor_at(p: Vector3, v: Vector3) -> float:
	var t := flock.terrain
	var y := t.get_height(p.x, p.z)
	var a := p + Vector3(v.x, 0.0, v.z) * 0.6
	y = maxf(y, t.get_height(a.x, a.z))
	if t.lake_enabled:
		y = maxf(y, t.water_level)
	for q in [p, a]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(q.x, p.y + 4.0, q.z), Vector3(q.x, y - 0.5, q.z))
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			y = maxf(y, hit.position.y)
	return y


## Out of the bird's way: one hop to `spot` on the rock.
func hop_to(spot: Vector3) -> void:
	if state != State.PERCHED:
		return
	_from = global_position
	_to = spot
	var d := _to - _from
	_yaw = atan2(d.x, d.z)
	_t = 0.0
	state = State.HOP
	_play("hop", 0.1)


## Thrown out of the player's body at `v` (key 1): flaps hard, then joins the swirl.
func burst(v: Vector3) -> void:
	_vel = v
	_burst = _rng.randf_range(0.9, 1.7) # long enough to fill the sky before they gather
	_yaw = atan2(v.x, v.z)
	_apply_turn(1.0)
	_flap_left = _rng.randf_range(1.5, 3.0)
	_play("fly", 0.0)


## The bird has landed: come down onto `spot` beside it (still its escort,
## so it takes off again with it).
func land_with(spot: Vector3) -> void:
	_ap.speed_scale = 1.0
	perch = -1
	_leave = false
	_to = spot
	_cruise = 2.5
	state = State.FLY
	_t = 0.0
	_flap_left = _rng.randf_range(0.5, 1.5)
	if _ap.current_animation != "fly":
		_play("fly", 0.3)


## Stop circling: fly to a rock of the flock, or (leave) off out of sight
## and be removed.
func release(leave: bool) -> void:
	escort = null
	group = -1
	_ap.speed_scale = 1.0
	var next := -1 if leave else flock.claim_perch(self, Vector3.ZERO, _rng)
	_leave = next < 0
	if _leave:
		var away := Vector3(_vel.x, 0.0, _vel.z)
		if away.length() < 0.5:
			away = Vector3(sin(_yaw), 0.0, cos(_yaw))
		_to = global_position + away.normalized() * 200.0
	else:
		perch = next
		_to = flock.spot_on(perch, _rng)
	_cruise = _rng.randf_range(12.0, 24.0)
	state = State.FLY
	_t = 0.0
	_flap_left = _rng.randf_range(1.5, 3.0)
	_play("fly", 0.3)


## Heading (+ bank in flight) to the node's basis; weight 1 = snap.
func _apply_turn(weight: float) -> void:
	var target := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, -_pitch) * Basis(Vector3.BACK, _roll)
	if weight >= 1.0:
		basis = target
	else:
		basis = basis.slerp(target, clampf(weight, 0.0, 1.0)).orthonormalized()
