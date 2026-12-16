class_name SpiderFeet
extends SkeletonModifier3D
## Puts her eight feet on the real ground, after the animation. The clips walk on
## a flat floor; they still decide when a foot lifts and where it wants to go.
##
##  - A standing foot holds on to its spot in the world (or on the boat) until the
##    clip lifts it, or until the body has moved too far from it: then it steps by itself.
##  - If the ground out there is missing, or too far down for a comfortable leg,
##    the foot comes down closer to the body; over an edge it holds on to the face of it.
##  - A wall stops a foot; the body sinks a little when the feet stand lower.

enum Mode { SWING, HOLD, STEP, HANG }

const SIDES := ["L", "R"]
const PARTS := ["femur", "tibia", "meta", "tarsus"]
const ON_GROUND := 0.03 ## a foot lower than this in the clip is standing (m, model)
const COMFORT := 0.86 ## a leg is never planned longer than this part of its full length
const STRETCH := 0.9 ## a standing foot lets go when the leg gets this long
const INWARD := [1.0, 0.88, 0.76, 0.64, 0.52, 0.4, 0.28] ## places tried, 1 = where the clip wants it
const STEP_TIME := 0.17
const STEP_LIFT := 0.13


class Leg:
	var bones: PackedInt32Array
	var rest: PackedVector3Array ## hip, knee, two joints, tip; in the skeleton at rest
	var seg: PackedFloat32Array
	var full := 0.0
	var mode := Mode.HANG
	var at := Vector3.ZERO ## the foot in the world
	var off := Vector3.ZERO ## from the clip's place on the flat floor to the real one, smoothed
	var left := Vector3.ZERO ## what is left of a jump between two modes, fades out
	var on: Node3D ## stands on this ...
	var spot := Vector3.ZERO ## ... here, in its own space
	var t := 0.0
	var from := Vector3.ZERO
	var fresh := true
	var drawn_length := 0.0 ## hip to foot against the full length (tests)
	var tip := Vector3.ZERO ## where the foot is drawn, in the world (tests)
	var near: Array[int] = [] ## legs that must stand while this one steps by itself
	var ground := 0.0 ## height of the ground under it against the flat floor


var form: SpiderForm
var weight := 0.0 ## 0 = the clip alone (in the air, on a thread)
var want := 1.0
var legs: Array[Leg] = []
var sink := 0.0
var _body := -1
var _last := Vector3.INF
var _scale := 1.0


func _setup(s: Skeleton3D) -> void:
	_body = s.find_bone("body")
	for k in range(1, 5):
		for side: String in SIDES:
			var l := Leg.new()
			for p: String in PARTS:
				var b := s.find_bone("leg%d_%s.%s" % [k, p, side])
				l.bones.append(b)
				l.rest.append(s.get_bone_global_rest(b).origin)
			var dir := s.get_bone_global_rest(l.bones[3]).basis.y.normalized()
			l.rest.append(l.rest[3] + dir * (l.rest[3].y / maxf(-dir.y, 0.1)))
			for i in 4:
				l.seg.append(l.rest[i].distance_to(l.rest[i + 1]))
				l.full += l.seg[i]
			var n := legs.size()
			l.near.append(n ^ 1)
			if k > 1:
				l.near.append(n - 2)
			if k < 4:
				l.near.append(n + 2)
			legs.append(l)


func reset() -> void:
	for l in legs:
		l.fresh = true
		l.mode = Mode.HANG # forget where it stood
	sink = 0.0


func _process_modification_with_delta(delta: float) -> void:
	var s := get_skeleton()
	if s == null or form == null:
		return
	if legs.is_empty():
		_setup(s)
	# Drawn between two physics steps: work where she is drawn, or the feet shake.
	var world := s.get_global_transform_interpolated()
	if world.origin.distance_to(_last) > 2.5:
		reset()
	_last = world.origin
	weight = move_toward(weight, want, delta * (9.0 if want > weight else 14.0))
	if weight <= 0.0:
		reset()
		return
	_scale = world.basis.get_scale().y
	var inv := world.affine_inverse()
	var body := s.get_bone_global_pose(_body)
	var rest_inv := s.get_bone_global_rest(_body).affine_inverse()
	var speed := Vector2(form.player.velocity.x, form.player.velocity.z).length()

	# Where the clip has the feet, before anything moves.
	var clip := PackedVector3Array()
	for l in legs:
		clip.append(s.get_bone_global_pose(l.bones[3]) * Vector3(0, l.seg[3], 0))

	var low := 0.0
	for i in legs.size():
		var l := legs[i]
		var hip := world * (body * (rest_inv * l.rest[0]))
		_move(l, world, hip, clip[i], speed, delta)
		low += clampf(l.ground, -0.7, 0.4) / legs.size()
	# The body follows the mean height of the feet a little; not into the ground when low.
	var room := clampf((body.origin.y - 0.45) / 0.6, 0.0, 1.0)
	sink = lerpf(sink, clampf(low * 0.6, -0.32 * room, 0.12), 1.0 - exp(-7.0 * delta))
	body.origin += inv.basis * Vector3.UP * sink * weight
	s.set_bone_global_pose(_body, body)

	var now := body * rest_inv
	for i in legs.size():
		_solve(s, legs[i], now, clip[i].lerp(inv * legs[i].at, weight))
		legs[i].drawn_length = (now * legs[i].rest[0]).distance_to(inv * legs[i].at) / legs[i].full
		# Read it here: after drawing the skeleton goes back to the clip's pose.
		legs[i].tip = world * (s.get_bone_global_pose(legs[i].bones[3]) * Vector3(0, legs[i].seg[3], 0))


# ----------------------------------------------------------- where it goes ----

func _move(l: Leg, world: Transform3D, hip: Vector3, clip: Vector3, speed: float, delta: float) -> void:
	var floor_at := world * Vector3(clip.x, 0.0, clip.z)
	var lift := maxf(clip.y, 0.0) * _scale
	var standing := clip.y < ON_GROUND
	var held := l.mode == Mode.HOLD and is_instance_valid(l.on)
	if held:
		l.at = l.on.get_global_transform_interpolated() * l.spot
	if not l.fresh and l.at.distance_to(hip) > l.full * _scale * 1.1: # she was put somewhere else
		l.fresh = true
		l.mode = Mode.HANG
		held = false
	var old := l.at
	var mode := l.mode
	l.t += delta

	if held:
		var slack := 0.14 + 0.025 * speed
		var far := Vector2(l.at.x - floor_at.x - l.off.x, l.at.z - floor_at.z - l.off.z).length()
		if not standing:
			mode = Mode.SWING
		elif l.at.distance_to(hip) > l.full * _scale * STRETCH or far > slack + 0.2:
			mode = Mode.STEP
		elif far > slack and not _neighbour_steps(l):
			mode = Mode.STEP
		if mode == Mode.HOLD:
			l.left *= exp(-22.0 * delta)
			l.at += l.left
			return

	var place := _plan(l, hip, floor_at) # {} = nothing to stand on
	var to: Vector3 = place.at if place else _dangle(hip, floor_at, l)
	l.ground = to.y - floor_at.y
	var off := to - floor_at
	if l.fresh:
		l.off = off
	else:
		var k := 1.0 - exp(-24.0 * delta)
		l.off.x = lerpf(l.off.x, off.x, k)
		l.off.z = lerpf(l.off.z, off.z, k)
		# Quickly up, so a foot clears the edge of a step; slower down.
		l.off.y = lerpf(l.off.y, off.y, 1.0 - exp((-45.0 if off.y > l.off.y else -16.0) * delta))

	if mode == Mode.STEP:
		if l.mode != Mode.STEP:
			l.t = 0.0
			l.from = old
		var u := clampf(l.t / STEP_TIME * (1.0 + 0.1 * speed), 0.0, 1.0) # quicker when she runs
		l.at = l.from.lerp(to, smoothstep(0.0, 1.0, u)) + Vector3.UP * STEP_LIFT * sin(PI * u)
		l.mode = Mode.STEP
		if not standing:
			l.left = l.at - (floor_at + l.off + Vector3.UP * lift)
			l.mode = Mode.SWING
		elif u >= 1.0:
			_hold(l, place, l.at)
		return

	if standing and place and not l.fresh:
		_hold(l, place, old)
		return
	var goal := floor_at + l.off + Vector3.UP * lift
	if l.mode != Mode.SWING and l.mode != Mode.HANG and not l.fresh:
		l.left = old - goal
	l.mode = Mode.SWING if place else Mode.HANG
	l.left = Vector3.ZERO if l.fresh else l.left * exp(-20.0 * delta)
	l.at = goal + l.left
	if l.fresh and standing and place:
		_hold(l, place, to)
	l.fresh = false


func _hold(l: Leg, place: Dictionary, was: Vector3) -> void:
	if place.is_empty():
		l.mode = Mode.HANG
		return
	l.mode = Mode.HOLD
	l.on = place.on
	l.spot = l.on.global_transform.affine_inverse() * place.at
	l.left = was - place.at
	l.at = was


func _neighbour_steps(l: Leg) -> bool:
	for n in l.near:
		if legs[n].mode == Mode.STEP:
			return true
	return false


## The place for a foot that wants to stand at floor_at: there, or closer to the
## body, where there is ground the leg reaches without being pulled straight.
func _plan(l: Leg, hip: Vector3, floor_at: Vector3) -> Dictionary:
	var out := Vector3(floor_at.x - hip.x, 0.0, floor_at.z - hip.z)
	var reach := l.full * _scale * COMFORT
	var wall := form.ray(hip, hip + out)
	if wall and wall.normal.y < 0.5:
		out = out.limit_length(maxf(Vector2(wall.position.x - hip.x, wall.position.z - hip.z).length() - 0.08, 0.1))
	var before := -1.0
	for q: float in INWARD:
		var g := _ground(hip, out * q, reach)
		if g.is_empty():
			before = q
			continue
		if before > 0.0: # between the two: as far out as it holds
			for i in 3:
				var m := (before + q) * 0.5
				var h := _ground(hip, out * m, reach)
				if h.is_empty():
					before = m
				else:
					q = m
					g = h
			# Not on the very edge.
			var safe := _ground(hip, out * maxf(q - 0.06, 0.1), reach)
			if safe:
				g = safe
		return g
	# Nothing to stand on: the face below the edge, seen from outside.
	for down: float in [0.25, 0.5, 0.8]:
		var a := Vector3(hip.x + out.x, floor_at.y - down, hip.z + out.z)
		var b := Vector3(form.player.global_position.x, a.y, form.player.global_position.z)
		var h := form.ray(a, b)
		if h and hip.distance_to(h.position) < reach:
			return {at = h.position, on = h.collider}
	return {}


func _ground(hip: Vector3, out: Vector3, reach: float) -> Dictionary:
	var a := hip + out + Vector3.UP * 0.1
	var h := form.ray(a, a + Vector3.DOWN * (reach + 0.1))
	if h.is_empty() or h.normal.y < 0.4 or hip.distance_to(h.position) > reach:
		return {}
	return {at = h.position, on = h.collider}


## Nothing anywhere: the leg hangs, drawn in.
func _dangle(hip: Vector3, floor_at: Vector3, l: Leg) -> Vector3:
	var out := Vector3(floor_at.x - hip.x, 0.0, floor_at.z - hip.z) * 0.6
	return hip + out + Vector3.DOWN * l.full * _scale * 0.66


# ---------------------------------------------------------------- the leg ----

## Four segments to the target (skeleton space), the way the clips were made: the two
## lower ones stay steep, thigh and shin do the rest, knee up; out of reach, the
## lower ones turn toward the hip until it fits.
func _solve(s: Skeleton3D, l: Leg, now: Transform3D, target: Vector3) -> void:
	var p := PackedVector3Array()
	for r in l.rest:
		p.append(now * r)
	var hip := p[0]
	var low1 := (p[3] - p[4]).normalized()
	var low2 := (p[2] - p[3]).normalized()
	var away := (target - p[4]) * Vector3(1, 0, 1)
	var n := away.length()
	if n > 0.001:
		var q := Quaternion(Vector3.UP.cross(away / n), -deg_to_rad(minf(58.0, 46.0 * n)))
		low1 = q * low1
		low2 = q * low2
	var l1 := l.seg[0]
	var l2 := l.seg[1]
	var most := (l1 + l2) * 0.985
	var home := (hip - target).normalized()
	var b := 0.0
	var j3 := target + low1 * l.seg[3]
	var j2 := j3 + low2 * l.seg[2]
	if j2.distance_to(hip) > most:
		var c := 1.0
		for i in 10:
			var m := (b + c) * 0.5
			j3 = target + low1.slerp(home, m) * l.seg[3]
			j2 = j3 + low2.slerp(home, m) * l.seg[2]
			if j2.distance_to(hip) > most:
				b = m
			else:
				c = m
		j3 = target + low1.slerp(home, c) * l.seg[3]
		j2 = j3 + low2.slerp(home, c) * l.seg[2]
	var d := j2 - hip
	var u := d.normalized()
	var long := clampf(d.length(), absf(l1 - l2) + 0.02, most)
	var pole := Vector3.UP + (p[1] - p[0]) * Vector3(1, 0, 1) * 0.55
	pole = (pole - u * pole.dot(u)).normalized()
	var cosine := clampf((l1 * l1 + long * long - l2 * l2) / (2.0 * l1 * long), -1.0, 1.0)
	var knee := hip + u * (l1 * cosine) + pole * (l1 * sqrt(maxf(0.0, 1.0 - cosine * cosine)))
	var joints := [hip, knee, j2, j3, target]
	for i in 4:
		var was := (p[i + 1] - p[i]).normalized()
		var turn := Quaternion(was, ((joints[i + 1] as Vector3) - joints[i]).normalized())
		var pose := Transform3D(Basis(turn) * now.basis * s.get_bone_global_rest(l.bones[i]).basis, joints[i])
		s.set_bone_global_pose(l.bones[i], pose)
