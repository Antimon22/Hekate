extends Node3D
## The leviathan: a horned sea serpent, 48 m long (Tobias' model, uncoiled
## and rigged by E:/MonsterFabrik/hekate_leviathan/ausrollen.py).
##
## Each visit is a path the head swims (_path); the body is a chain of bones
## that follows exactly the way the head went, with a swimming wave running
## down to the tail fin, so it can bend round the boat. Everything is worked
## out from `progress`, so all players see the same.
##
## UNDER:  glides by deep under the boat, a dark veiled shape.
## BESIDE: rises next to the boat until its back spines cut the surface.
## CIRCLE: swims round the boat, spines just showing, then dives away.
## HUMPS:  swims past in arches, its back rising out of the water.
## RISE:   its head comes up out of the water beside the boat, looks down at
##         you, roars (shock wave, spray) and sinks back.
## CHASE:  follows the boat, comes up right behind it, snaps and dives under.
## LEAP:   jumps out of the sea and over the boat from side to side.
## RAM:    charges the boat's side, gives it a shove and dives away.
## TAIL:   passes by, lifts its tail fin high and slaps the water.
## LURK:   glides slowly round with only its eyes out, watching you.
##
## The last five follow WAYS: points in time. happened() tells the world what
## it does to the boat (roar, hit, splash).

signal happened(what: String, at: Vector3, strength: float)

enum { UNDER, BESIDE, CIRCLE, HUMPS, RISE, CHASE, LEAP, RAM, TAIL, LURK }

## The nose's way: seconds, metres to the side, height, metres ahead (the
## boat is at 0, 0, 0). `_offset`'s sign picks the side.
const WAYS := {
	CHASE: [[0.0, 6.0, -15.0, -95.0], [5.0, 5.0, -9.0, -60.0], [8.5, -4.0, -1.6, -38.0], [12.0, 2.5, -0.9, -25.0],
		[16.0, -1.5, 0.1, -15.5], [19.5, 0.8, 0.9, -9.5], [21.2, 0.2, 1.2, -6.6], [22.4, 0.0, -3.2, -4.0],
		[24.0, 0.0, -9.0, 3.0], [29.0, 0.0, -13.0, 38.0], [35.0, 0.0, -17.0, 90.0]],
	LEAP: [[0.0, 0.0, -16.0, -120.0], [6.0, 0.0, -19.0, -62.0], [8.2, 0.0, -17.0, -38.0], [9.3, 0.0, -6.0, -25.0],
		[10.0, 0.0, 1.5, -17.5], [11.6, 0.0, 10.2, 0.0], [13.2, 0.0, 1.5, 17.5], [14.0, 0.0, -6.0, 25.0],
		[15.4, 0.0, -16.0, 38.0], [19.5, 0.0, -20.0, 85.0], [23.0, 0.0, -20.0, 125.0]],
	RAM: [[0.0, 0.0, -15.0, -110.0], [7.0, 0.0, -4.0, -65.0], [10.0, 0.0, -1.3, -42.0], [13.0, 0.0, -1.2, -20.0],
		[14.5, 0.0, -0.8, -6.5], [15.2, 0.0, -0.9, -2.1], [16.1, 0.0, -4.6, -2.3], [17.6, 0.0, -10.0, 3.0],
		[23.0, 0.0, -14.0, 48.0], [28.0, 0.0, -17.0, 95.0]],
	TAIL: [[0.0, 9.0, -14.0, -90.0], [8.0, 9.0, -3.5, -35.0], [12.0, 9.0, -2.6, -8.0], [17.0, 9.0, -2.6, 16.0],
		[20.5, 9.0, -3.0, 32.0], [23.5, 9.0, -6.0, 46.0], [30.0, 9.0, -14.0, 92.0]],
	LURK: [[0.0, 18.0, -13.0, -60.0], [6.0, 14.0, -6.0, -30.0], [9.0, 11.0, -0.9, -16.0], [12.0, 9.0, -0.1, -9.0],
		[17.0, 7.5, 0.1, 0.0], [22.0, 9.0, 0.0, 9.0], [25.0, 11.0, -1.5, 14.0], [28.0, 14.0, -7.0, 24.0], [35.0, 20.0, -15.0, 74.0]],
}
const ROAR_AT := 0.5 ## RISE: part of the visit at which it roars
const SLAP_AT := 23.3 ## TAIL: seconds
const HIT_AT := 15.2 ## RAM: seconds

const Waves := preload("res://worlds/highsea/waves.gd")
const MODEL := preload("res://worlds/highsea/assets/leviathan/leviathan.glb")
const TEX := "res://worlds/highsea/assets/leviathan/"
const LENGTH := 48.0
const RADIUS := 2.0
const DEPTH := 15.0 ## centre of the body below the calm surface, for UNDER
const RANGE := 110.0 ## starts and ends this far from the boat
const CREST := 2.3 ## the back spines stand this high over the body's centre
const CIRCLE_R := 17.0
const LAPS := 2.0
## Swimming speed of the head (m/s) in each way.
const SPEED := [7.0, 6.0, 6.5, 7.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
const RISE_TIME := 27.0 ## seconds
const JAW_SHUT := 0.84 ## radians from wide open (as modelled) to shut
const JAW_SLIDE := 0.42 ## metres the jaw slides back as it shuts

var active := false
var progress := 0.0 ## 0..1 along the visit
var mode := UNDER
var boat: Node3D ## BESIDE, CIRCLE and HUMPS stay with the drifting boat
var wave_time := 0.0
var storm := 0.0
var _center := Vector3.ZERO
var _dir := Vector3.FORWARD
var _side := Vector3.RIGHT
var _offset := 0.0
var _t := 0.0
var _mats: Array[ShaderMaterial] = []
var _skel: Skeleton3D
var _spine: Array[Array] = [] ## [bone, distance behind the nose, rest]
var _fins: Array[Array] = [] ## [bone, rest rotation, side, phase]
var _jaw := -1
var _jaw_rest := Transform3D.IDENTITY
var _jaw_axis := Vector3.RIGHT
var _jaw_back := Vector3.ZERO
var _rise := Curve3D.new() ## RISE: (away from the boat, height, along it)
var _curves := {} ## way -> [Curve3D, seconds, metres along it at each point]
var _bursts: Array[GPUParticles3D] = []
var _next_burst := 0
var _ring: GPUParticles3D
var _breath: GPUParticles3D
var _wave: ColorRect ## the roar's shock wave, over the whole picture
var _mouth := Vector3.ZERO
var _wave_t := 9.0
var _voice: AudioStreamPlayer3D
var _thud: AudioStreamPlayer3D
var _done := {} ## what already happened in this visit
var _spray_mats: Array[StandardMaterial3D] = []
var _was := {} ## body point -> was it over the water
var _meshes: Array[MeshInstance3D] = []
var _foam: Array[GPUParticles3D] = []
const FOAM_AT := [7.0, 13.0, 19.0, 25.0, 31.0, 37.0]


func _ready() -> void:
	var model := MODEL.instantiate()
	model.name = "Model"
	add_child(model)
	_skel = model.find_children("*", "Skeleton3D", true, false)[0]
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var part := mi.mesh.surface_get_material(s).resource_name # kopf, vorne, hinten
			var m := ShaderMaterial.new()
			m.shader = preload("res://worlds/highsea/leviathan.gdshader")
			m.set_shader_parameter("albedo_tex", load(TEX + "leviathan_%s_farbe.jpg" % part))
			m.set_shader_parameter("normal_tex", load(TEX + "leviathan_%s_normal.jpg" % part))
			m.set_shader_parameter("scales_tex", preload(TEX + "schuppen.png"))
			mi.set_surface_override_material(s, m)
			_mats.append(m)
		mi.custom_aabb = AABB(Vector3(-60, -30, -60), Vector3(120, 50, 120))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_meshes.append(mi)
	for b in _skel.get_bone_count():
		var n := _skel.get_bone_name(b)
		if n.begins_with("s"):
			var rest := _skel.get_bone_global_rest(b)
			_spine.append([b, -rest.origin.z, rest])
		elif n == "jaw":
			_jaw = b
			_jaw_rest = _skel.get_bone_rest(b)
			_jaw_axis = _skel.get_bone_global_rest(b).basis.inverse() * Vector3.RIGHT
			_jaw_back = _skel.get_bone_global_rest(_skel.get_bone_parent(b)).basis.inverse() * Vector3(0, 0, -JAW_SLIDE)
		elif n.begins_with("fin"):
			_fins.append([b, _skel.get_bone_rest(b).basis.get_rotation_quaternion(), 1.0 if n.ends_with("R") else -1.0, _fins.size() * 0.8])
	var way := [Vector3(140, -19, 0), Vector3(80, -18, 0), Vector3(36, -16.5, 0), Vector3(21, -11, 0),
		Vector3(15, -3, 0), Vector3(13.6, 2.8, 0), Vector3(11.4, 6.2, 0), Vector3(7.8, 6.8, 0), Vector3(4.7, 5.2, 0)]
	for i in way.size():
		var tan: Vector3 = (way[mini(i + 1, way.size() - 1)] - way[maxi(i - 1, 0)]) / 6.0
		_rise.add_point(way[i], -tan, tan)
	for how: int in WAYS:
		var c := Curve3D.new()
		var pts: Array = WAYS[how]
		for i in pts.size():
			var a: Array = pts[maxi(i - 1, 0)]
			var b: Array = pts[mini(i + 1, pts.size() - 1)]
			var here := Vector3(pts[i][1], pts[i][2], pts[i][3])
			var dir := (Vector3(b[1], b[2], b[3]) - Vector3(a[1], a[2], a[3])).normalized()
			var before := here.distance_to(Vector3(a[1], a[2], a[3])) / 3.0
			var after := here.distance_to(Vector3(b[1], b[2], b[3])) / 3.0
			c.add_point(here, -dir * before, dir * after)
		var at := PackedFloat32Array()
		var times := PackedFloat32Array()
		for p: Array in pts:
			times.append(p[0])
			at.append(c.get_closest_offset(Vector3(p[1], p[2], p[3])))
		_curves[how] = [c, times, at]
	_make_foam()
	_make_bursts()
	visible = false


## Start a pass under `center`, heading `angle` (radians around +Y), sideways by `offset` metres.
func pass_under(center: Vector3, angle: float, offset: float) -> void:
	visit(center, angle, offset, UNDER)


func visit(center: Vector3, angle: float, offset: float, how: int) -> void:
	mode = clampi(how, 0, 9)
	_dir = Vector3(sin(angle), 0.0, cos(angle))
	_side = Vector3(_dir.z, 0.0, -_dir.x)
	_center = Vector3(center.x, 0.0, center.z)
	_offset = offset
	progress = 0.0
	_done.clear()
	_was.clear()
	for m in _meshes: # its shadow sweeps over the boat as it leaps
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mode == LEAP or mode == RISE else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	active = true
	visible = true


## Metres the nose swims in a visit (the whole body comes and goes with it).
func _total() -> float:
	if mode == RISE:
		return RISE_TIME
	if _curves.has(mode):
		var times: PackedFloat32Array = _curves[mode][1]
		return times[times.size() - 1]
	if mode == CIRCLE:
		return RANGE * 2.0 + TAU * CIRCLE_R * LAPS
	return RANGE * 2.0 + LENGTH * 0.5


## Where the nose is after `u` metres, in the flat frame (forward, right), y = height.
func _path(u: float) -> Vector3:
	if mode == RISE:
		# u is the way back from the nose's highest point here (see _body).
		var r := _rise.sample_baked(clampf(_rise.get_baked_length() + u, 0.0, _rise.get_baked_length()), true)
		return Vector3(r.x * signf(_offset + 0.001), r.y, r.z)
	if _curves.has(mode):
		var c: Curve3D = _curves[mode][0]
		var full := c.get_baked_length()
		var r := c.sample_baked(clampf(u, 0.0, full), true)
		if u < 0.0: # the body still lies straight behind the start
			r += (c.sample_baked(0.0) - c.sample_baked(1.0)) * -u
		elif u > full:
			r += (c.sample_baked(full) - c.sample_baked(full - 1.0)) * (u - full)
		return Vector3(r.x * signf(_offset + 0.001), r.y, r.z)
	if mode == CIRCLE:
		# In along a straight line, round the boat, and out along the line again.
		var lap := TAU * CIRCLE_R * LAPS
		var p := Vector2(CIRCLE_R, u - RANGE)
		if u > RANGE:
			var a := minf(u - RANGE, lap) / CIRCLE_R
			p = Vector2(cos(a), sin(a)) * CIRCLE_R
			if u > RANGE + lap:
				p.y += u - RANGE - lap
		var up := smoothstep(RANGE - 62.0, RANGE - 4.0, u) * (1.0 - smoothstep(RANGE + lap - 6.0, RANGE + lap + 45.0, u))
		# Its back sinks under now and then on the way round.
		return Vector3(p.x, lerpf(-DEPTH, -CREST + 0.45 + sin(u * 0.085) * 0.75, up), p.y)
	var f := u - RANGE
	if mode == BESIDE:
		var up := smoothstep(-72.0, -16.0, f) * (1.0 - smoothstep(34.0, 88.0, f))
		return Vector3(_offset, lerpf(-DEPTH, -CREST + 0.95, up), f)
	if mode == HUMPS:
		var up := smoothstep(-80.0, -35.0, f) * (1.0 - smoothstep(45.0, 95.0, f))
		return Vector3(_offset, lerpf(-DEPTH, -3.6 + 3.3 * sin(f * TAU / 31.0), up), f)
	var w := clampf(u / _total(), 0.0, 1.0)
	return Vector3(_offset + sin(f * 0.045) * 2.5, -DEPTH + sin(w * PI) * 3.0, f)


## The point `d` metres behind the nose, in the world, with the swimming wave.
func _body(d: float) -> Vector3:
	var u := _nose()
	var p := _path(u - d)
	var q := _path(u - d + 0.5)
	if mode == RISE:
		q = p
		p = _path(u - d - 0.5)
	var along := Vector2(q.x - p.x, q.z - p.z).normalized()
	if mode == RISE: # it stands nearly still: sways like a snake instead
		var high := smoothstep(-6.0, 7.0, p.y)
		p.z += sin(_t * 0.7) * 1.3 * high + sin(d * 0.2 - _t * 0.9) * 0.5
		p.y += sin(_t * 0.5 + 1.0) * 0.35 * high
		along = Vector2.ZERO
	var amp := lerpf(0.12, 1.5, pow(clampf(d / LENGTH, 0.0, 1.0), 1.4))
	if mode == LEAP:
		amp *= 1.0 - 0.8 * smoothstep(-2.0, 3.0, p.y)
	elif mode == TAIL: # the tail fin goes up, hangs there and comes down hard
		var now := progress * _total()
		var lift := smoothstep(SLAP_AT - 3.6, SLAP_AT - 0.9, now) * (1.0 - smoothstep(SLAP_AT - 0.32, SLAP_AT, now))
		p.y += lift * 10.0 * pow(clampf((d - 27.0) / 21.0, 0.0, 1.0), 1.6)
		amp *= 1.0 - 0.8 * lift
	elif mode == RAM: # thrown back by the blow, so its neck spines clear the boat as it dives
		p.z -= 6.5 * smoothstep(HIT_AT, HIT_AT + 1.0, progress * _total())
	elif mode == LURK: # only the head is up, the rest hangs down into the deep
		p.y -= 7.0 * smoothstep(3.0, 26.0, d)
	var s := sin(d * TAU / 27.0 - _t * 1.9) * amp
	p.x += along.y * s
	p.z -= along.x * s
	var c := _center
	var w := c + _side * p.x + _dir * p.z
	w.y = p.y
	if p.y > -8.0: # near the surface it rides the swell
		w.y += Waves.height(w.x, w.z, wave_time, storm) * smoothstep(-8.0, -3.5, p.y)
	return w


## Metres along the way the nose has come.
func _nose() -> float:
	if mode == RISE:
		return -_sunk()
	if not _curves.has(mode):
		return progress * _total()
	# Between the points in time, smoothly (monotone cubic: never backwards).
	var times: PackedFloat32Array = _curves[mode][1]
	var at: PackedFloat32Array = _curves[mode][2]
	var now := progress * _total()
	var i := clampi(times.bsearch(now) - 1, 0, times.size() - 2)
	var h := times[i + 1] - times[i]
	var x := clampf((now - times[i]) / h, 0.0, 1.0)
	var v := (at[i + 1] - at[i]) / h
	var v0 := v if i == 0 else 2.0 * v * ((at[i] - at[i - 1]) / (times[i] - times[i - 1])) / maxf(v + (at[i] - at[i - 1]) / (times[i] - times[i - 1]), 0.001)
	var v1 := v
	if i < times.size() - 2:
		var w := (at[i + 2] - at[i + 1]) / (times[i + 2] - times[i + 1])
		v1 = 2.0 * v * w / maxf(v + w, 0.001)
	var x2 := x * x
	var x3 := x2 * x
	return at[i] * (2.0 * x3 - 3.0 * x2 + 1.0) + at[i + 1] * (3.0 * x2 - 2.0 * x3) + h * (v0 * (x3 - 2.0 * x2 + x) + v1 * (x3 - x2))


## RISE: how many metres the nose is still short of its highest point.
func _sunk() -> float:
	return 46.0 * (1.0 - smoothstep(0.02, 0.36, progress) * (1.0 - smoothstep(0.78, 1.0, progress)))


## How far the mouth is open, 0 shut .. 1 wide.
func _gape() -> float:
	var now := progress * _total()
	if mode == CHASE: # opens wide right behind the boat, snaps shut as it dives
		return 0.05 + 0.85 * smoothstep(17.5, 19.8, now) * (1.0 - smoothstep(21.35, 21.6, now))
	if mode == LEAP:
		return 0.05 + 0.5 * smoothstep(9.4, 10.4, now) * (1.0 - smoothstep(12.6, 13.2, now))
	if mode == RAM:
		return 0.05 + 0.3 * smoothstep(12.0, 14.0, now) * (1.0 - smoothstep(14.8, 15.1, now))
	if mode != RISE:
		return 0.03 + 0.03 * sin(_t * 0.6)
	var roar := smoothstep(0.47, 0.54, progress) * (1.0 - smoothstep(0.67, 0.74, progress))
	return clampf(0.1 + 0.05 * sin(_t * 1.1) + roar * (0.86 + 0.06 * sin(_t * 9.0)), 0.0, 1.0)


func _process(delta: float) -> void:
	_wave_t += delta
	_wave.visible = _wave_t < 1.5
	if _wave.visible:
		_show_wave()
	if not active:
		return
	_t += delta
	for m in _spray_mats: # grey spray under a storm sky
		m.albedo_color = Color(0.86, 0.92, 0.97).lerp(Color(0.3, 0.33, 0.37), storm)
	progress += delta * SPEED[mode] / _total()
	if progress >= 1.0:
		active = false
		visible = false
		for f in _foam:
			f.emitting = false
		return
	if mode != UNDER and is_instance_valid(boat):
		_center = Vector3(boat.global_position.x, 0.0, boat.global_position.z)
	for m in _mats:
		m.set_shader_parameter("presence", presence())
	global_transform = Transform3D(Basis.IDENTITY, _body(LENGTH * 0.45))
	_pose()
	_spume()
	_events(delta)


## The shell of air as the camera sees it: 34 m/s, so it takes a moment to
## reach you, then goes through you.
func _show_wave() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var size := get_viewport().get_visible_rect().size
	var m := _wave.material as ShaderMaterial
	var far := maxf(cam.global_position.distance_to(_mouth), 1.0)
	var out := _wave_t * 34.0
	var ahead := not cam.is_position_behind(_mouth)
	m.set_shader_parameter("center", cam.unproject_position(_mouth) / size if ahead else Vector2(0.5, 0.5))
	m.set_shader_parameter("aspect", size.x / size.y)
	# How wide a ball of that size looks from here; past you it fills everything.
	var seen := tan(asin(clampf(out / far, 0.0, 0.985))) / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	m.set_shader_parameter("radius", seen)
	m.set_shader_parameter("strength", (1.0 if ahead else 0.4) * (1.0 - smoothstep(0.5, 1.5, _wave_t)))
	m.set_shader_parameter("smear", smoothstep(far * 0.75, far, out) * exp(-maxf(out - far, 0.0) / 9.0))


func _pose() -> void:
	var n := _spine.size()
	var pts := PackedVector3Array()
	for s in _spine:
		pts.append(_body(s[1]) - global_position)
	pts.append(_body(LENGTH) - global_position)
	var to_skel := (_skel.global_transform.affine_inverse() * global_transform)
	for i in n:
		var fwd := (pts[i] - pts[i + 1]).normalized()
		# The neck and the head look where they swim, not along the last bend.
		if i > 0:
			fwd = (pts[i - 1] - pts[i + 1]).normalized()
		var right := Vector3.UP.cross(fwd).normalized()
		var bas := Basis(right, fwd.cross(right), fwd)
		# Lean into the turn.
		if i > 0:
			var turn := (pts[i - 1] - pts[i]).normalized().cross((pts[i] - pts[i + 1]).normalized()).y
			bas = Basis(fwd, clampf(turn * 1.2, -0.3, 0.3)) * bas
		elif mode == LURK or mode == CHASE: # it keeps its eyes on you
			var to := _center - global_position - pts[0]
			var yaw := Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z))
			bas = Basis(Vector3.UP, -clampf(yaw, -0.55, 0.55) * smoothstep(40.0, 14.0, to.length())) * bas
		var pose := Transform3D(bas, pts[i]) * Transform3D(Basis.IDENTITY, Vector3(0, 0, _spine[i][1])) * (_spine[i][2] as Transform3D)
		_set_global(_spine[i][0], to_skel * pose)
	if _jaw >= 0:
		var shut := 1.0 - _gape()
		_skel.set_bone_pose_rotation(_jaw, _jaw_rest.basis.get_rotation_quaternion() * Quaternion(_jaw_axis.normalized(), -JAW_SHUT * shut))
		_skel.set_bone_pose_position(_jaw, _jaw_rest.origin + _jaw_back * shut)
	for f in _fins:
		var beat := sin(_t * 1.5 - f[3]) * 0.28
		# Stroke up and down: turn about the body's long axis (the spine bones' y).
		_skel.set_bone_pose_rotation(f[0], Quaternion(Vector3.UP, beat * f[2]) * (f[1] as Quaternion))


func _set_global(b: int, t: Transform3D) -> void:
	# The spine bones have no parent: global pose = pose.
	_skel.set_bone_pose_position(b, t.origin)
	_skel.set_bone_pose_rotation(b, t.basis.get_rotation_quaternion())


## Once: spray wherever the head or the tail breaks through the surface fast,
## and what each way does at its moment.
func _events(delta: float) -> void:
	for d: float in [1.5, 45.0]:
		var p := _body(d)
		var over := p.y > Waves.height(p.x, p.z, wave_time, storm)
		if _was.has(d) and _was[d][0] != over and delta > 0.0:
			var fast: float = absf(p.y - _was[d][1]) / delta
			if fast > 1.6 and mode != TAIL:
				burst(p, clampf(fast / 11.0, 0.35, 1.0))
		_was[d] = [over, p.y]
	var now := progress * _total()
	if mode == RISE and progress > ROAR_AT:
		_once("roar", _roar)
	elif mode == RAM and now > HIT_AT:
		_once("hit", func() -> void:
			var p := _body(0.5)
			burst(p, 0.6)
			_thud.global_position = p
			_thud.play()
			happened.emit("hit", p, 1.0))
	elif mode == TAIL and now > SLAP_AT:
		_once("slap", func() -> void:
			for d: float in [38.0, 46.0]:
				burst(_body(d), 1.0))
	elif mode == CHASE and now > 18.2:
		_once("growl", func() -> void: _say("knurren", _body(3.0)))
	elif mode == LEAP and now > 9.6:
		_once("cry", func() -> void: _say("knurren", _body(3.0)))


func _once(what: String, do: Callable) -> void:
	if not _done.has(what):
		_done[what] = true
		do.call()


func _say(what: String, at: Vector3) -> void:
	_voice.stream = load(TEX + what + ".wav")
	_voice.global_position = at
	_voice.play()


## The roar: sound, a shell of pressed air, spray blown out of the mouth and
## a ring of it driven over the water.
func _roar() -> void:
	var mouth := _body(1.5)
	_say("bruellen", mouth)
	_mouth = mouth
	_wave_t = 0.0
	var fwd := (_body(0.0) - _body(4.0)).normalized()
	_breath.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), mouth)
	_breath.restart()
	var h := Waves.height(mouth.x, mouth.z, wave_time, storm)
	_ring.global_position = Vector3(mouth.x, h + 0.2, mouth.z)
	_ring.restart()
	happened.emit("roar", mouth, 1.0)


## A fountain where something big breaks the surface.
func burst(at: Vector3, size: float) -> void:
	var p := _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % _bursts.size()
	p.global_position = Vector3(at.x, Waves.height(at.x, at.z, wave_time, storm), at.z)
	var pm := p.process_material as ParticleProcessMaterial
	pm.initial_velocity_min = 3.0 * size
	pm.initial_velocity_max = 15.0 * size
	p.amount_ratio = clampf(size, 0.3, 1.0)
	p.restart()
	var s := p.get_child(0) as AudioStreamPlayer3D
	s.volume_db = linear_to_db(0.4 + size) + 2.0
	s.pitch_scale = 1.25 - 0.4 * size
	s.play()
	happened.emit("splash", p.global_position, size)


func _particles(n: int, life: float, speed: Vector2, spread: float, size: Vector2, fall: float) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.spread = spread
	pm.initial_velocity_min = speed.x
	pm.initial_velocity_max = speed.y
	pm.gravity = Vector3(0, -fall, 0)
	pm.damping_min = 0.3
	pm.damping_max = 1.6
	pm.scale_min = 0.25
	pm.scale_max = 1.0
	var foam := _foam[0].process_material as ParticleProcessMaterial
	pm.scale_curve = foam.scale_curve
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.85))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	var quad := QuadMesh.new()
	quad.size = size
	# Veils of drops (2 x 2 pictures), bright against the light as spray is.
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.particles_anim_h_frames = 2
	m.particles_anim_v_frames = 2
	m.vertex_color_use_as_albedo = true
	m.render_priority = 1
	m.albedo_color = Color(0.86, 0.92, 0.97).lerp(Color(0.3, 0.33, 0.37), storm)
	m.albedo_texture = preload(TEX + "gischt.png")
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.6
	_spray_mats.append(m)
	quad.material = m
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.anim_offset_max = 1.0
	var p := GPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = false
	p.emitting = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.visibility_aabb = AABB(Vector3(-60, -15, -60), Vector3(120, 50, 120))
	p.top_level = true
	add_child(p)
	return p


func _make_bursts() -> void:
	for i in 4:
		var p := _particles(900, 2.6, Vector2(3, 15), 24.0, Vector2(1.9, 1.9), 9.8)
		var pm := p.process_material as ParticleProcessMaterial
		pm.direction = Vector3.UP
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 2.1
		var s := AudioStreamPlayer3D.new()
		s.stream = load(TEX + "platsch.wav")
		s.unit_size = 22.0
		s.max_distance = 400.0
		p.add_child(s)
		_bursts.append(p)
	_breath = _particles(700, 1.5, Vector2(9, 30), 24.0, Vector2(1.0, 1.0), 5.0)
	(_breath.process_material as ParticleProcessMaterial).direction = Vector3(0, 0, -1)
	_breath.explosiveness = 0.25
	_ring = _particles(1100, 1.6, Vector2(15, 27), 180.0, Vector2(1.7, 1.3), 7.0)
	var rm := _ring.process_material as ParticleProcessMaterial
	rm.direction = Vector3(1, 0.12, 0)
	rm.flatness = 0.93
	rm.damping_min = 5.0
	rm.damping_max = 9.0
	rm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	rm.emission_ring_axis = Vector3.UP
	rm.emission_ring_radius = 2.4
	rm.emission_ring_inner_radius = 1.8
	rm.emission_ring_height = 0.2
	var over := CanvasLayer.new()
	over.layer = -5 # over the 3D picture, under every text and menu
	add_child(over)
	_wave = ColorRect.new()
	_wave.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wm := ShaderMaterial.new()
	wm.shader = preload("res://worlds/highsea/shockwave.gdshader")
	_wave.material = wm
	_wave.visible = false
	over.add_child(_wave)
	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 30.0
	_voice.max_distance = 600.0
	_voice.volume_db = 5.0
	_voice.max_db = 8.0
	_voice.top_level = true
	add_child(_voice)
	_thud = AudioStreamPlayer3D.new()
	_thud.stream = load(TEX + "ramme.wav")
	_thud.unit_size = 25.0
	_thud.volume_db = 4.0
	_thud.top_level = true
	add_child(_thud)


## Foam where the spines cut the surface.
func _spume() -> void:
	if mode == RISE: # a ring of foam where the neck stands in the water
		var at := Vector3.INF
		for d in range(2, 40):
			var b := _body(d)
			if b.y < Waves.height(b.x, b.z, wave_time, storm):
				at = b
				break
		for i in _foam.size():
			_foam[i].emitting = at != Vector3.INF and _sunk() < 38.0 and i < 4
			_foam[i].amount_ratio = 1.0
			if _foam[i].emitting:
				_foam[i].global_position = Vector3(at.x, Waves.height(at.x, at.z, wave_time, storm), at.z) + Vector3(1.4, 0, 0).rotated(Vector3.UP, i * PI * 0.5)
		return
	for i in _foam.size():
		var p := _body(FOAM_AT[i])
		var h := Waves.height(p.x, p.z, wave_time, storm)
		var over := p.y + CREST - h
		_foam[i].emitting = over > 0.15 and p.y - h < 1.6
		_foam[i].amount_ratio = clampf(0.25 + over * 0.4, 0.2, 1.0)
		_foam[i].global_position = Vector3(p.x, h + 0.05, p.z)


func _make_foam() -> void:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 0.5))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	var gt := CurveTexture.new()
	gt.curve = grow
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.7, 0.1, 1.7)
	pm.direction = Vector3.UP
	pm.spread = 70.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0, -1.4, 0)
	pm.scale_min = 0.4
	pm.scale_max = 1.3
	pm.scale_curve = gt
	pm.color_ramp = ft
	var dot := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = g
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.render_priority = 1 # drawn after the (see-through) sea, or it would hide the foam
	m.albedo_color = Color(0.88, 0.94, 0.98)
	m.albedo_texture = dot
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.4)
	quad.material = m
	for i in FOAM_AT.size():
		var p := GPUParticles3D.new()
		p.name = "Foam%d" % i
		p.amount = 90
		p.lifetime = 1.5
		p.local_coords = false
		p.emitting = false
		p.process_material = pm
		p.draw_pass_1 = quad
		p.visibility_aabb = AABB(Vector3(-15, -4, -15), Vector3(30, 10, 30))
		add_child(p)
		_foam.append(p)


## How strongly it is there: fades in and out at the ends of the visit.
func presence() -> float:
	if not active:
		return 0.0
	if mode == RISE:
		return 1.0 - smoothstep(38.0, 46.0, _sunk())
	if _curves.has(mode):
		var now := progress * _total()
		return smoothstep(0.0, 4.0, now) * (1.0 - smoothstep(_total() - 4.0, _total(), now))
	var u := progress * _total()
	return smoothstep(0.0, 45.0, u) * (1.0 - smoothstep(_total() - 45.0, _total(), u))


## For the sea shader: (centre x, centre z, dir x, dir z), (length, width, depth, strength).
## Only the deep pass darkens the water; higher up you see the body itself.
func shade() -> Array:
	if not active or mode != UNDER:
		return [Vector4.ZERO, Vector4(1.0, 1.0, DEPTH, 0.0)]
	var p := global_position
	return [Vector4(p.x, p.z, _dir.x, _dir.z), Vector4(LENGTH, RADIUS * 3.4, -p.y - RADIUS, presence() * 0.85)]
