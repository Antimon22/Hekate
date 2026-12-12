class_name BeetleSwarm
extends Node3D
## F2: pours a swarm of beetles (art/beetle/beetle.glb) onto the ground in
## front of the player. They tumble down over about a second. Most hit the
## ground, bounce, and scurry off into the grass until they disappear. About a
## quarter land on their backs and kick until they flip over. Some open their
## shells while still falling and fly away, and a few walkers take off later too.
##
## Built to stay cheap at thousands of beetles: the skinned, animated beetle is
## baked once into static pose meshes (rest, a walk-cycle flipbook and a wing-
## beat flipbook), and each pose is one MultiMesh that every beetle in that
## pose shares. The simulation is plain GDScript with no physics bodies.
## Pressing F2 again pours more onto the same swarm, up to max_beetles.

const BEETLE_SCENE := "res://worlds/shadow/art/beetle/beetle.glb"
const WALK_FRAMES := 6
const FLY_FRAMES := 4
const POSE_REST := 0
const POSE_WALK := 1 ## first of WALK_FRAMES
const POSE_FLY := POSE_WALK + WALK_FRAMES ## first of FLY_FRAMES
## Ground covered by one walk cycle at size 1 (the clip is in place), in metres:
## sets how fast the legs cycle for a given walking speed.
const STRIDE := 0.045
const FLAP_HZ := 14.0

enum { WAIT, FALL, STRUGGLE, FLIP, WALK, HIDE, FLY, DEAD }

@export var count := 1000 ## beetles per F2
@export_range(0.0, 1.0) var flyer_share := 0.3 ## open their wings while falling
@export_range(0.0, 1.0) var late_flyer_share := 0.2 ## walkers that take off later
@export_range(0.0, 1.0) var upside_down_share := 0.25
@export var spawn_distance := 3.5 ## metres in front of the player
@export var pour_time := 1.0 ## release spread, seconds
@export var drop_height := Vector2(2.0, 6.5) ## above the ground
@export var drop_radius := 1.4
@export var size_scale := 1.0 ## the model is ~8 cm long
@export var walk_speed := Vector2(0.12, 0.34) ## m/s
@export var fly_speed := Vector2(2.2, 4.8)
@export var max_beetles := 3000 ## ~2.5 ms CPU per 1000 alive
@export var cast_shadows := false
## Beyond this distance from the camera beetles use a simplified mesh, and
## ground beetles update less often (they are small and mostly hidden in grass).
@export var lod_distance := 6.0
@export_range(0.02, 1.0) var lod_ratio := 0.15 ## triangle share of the far mesh

var terrain: Terrain
var sim_ms := 0.0 ## CPU cost of the last update, for profiling

static var _poses: Array[Mesh] = [] ## full detail, then the same poses simplified

var _bugs: Array[Bug] = []
var _mmi: Array[MultiMeshInstance3D] = []
var _bufs: Array[PackedFloat32Array] = []
var _cap := 0
var _frame := 0
var _cam_pos := Vector3.ZERO


class Bug:
	var state := WAIT
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var rot := Quaternion.IDENTITY
	var rot_from := Quaternion.IDENTITY
	var spin := Vector3.ZERO
	var home := Vector3.ZERO ## where the swarm landed: they scatter away from it
	var t := 0.0 ## time in the current state
	var dur := 0.0 ## length of the current state
	var age := 0.0
	var yaw := 0.0
	var speed := 0.0
	var phase := 0.0
	var size := 1.0
	var cruise := 0.0 ## flying height above ground
	var open_at := -1.0 ## seconds into the fall to open the wings (flyers)
	var takeoff := false ## walkers: fly away instead of hiding
	var bounced := false
	var pose := POSE_REST
	var slot := 0 ## spreads reduced-rate updates over frames
	var lag := 0.0 ## time not yet simulated (reduced-rate updates)


func _ready() -> void:
	_bake_poses()
	for i in _poses.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _poses[i]
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Pose%d" % i
		mmi.multimesh = mm
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # moved in _process
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Beetles spread over a big area; one generous box keeps them from being culled.
		mm.custom_aabb = AABB(Vector3(-2000, -500, -2000), Vector3(4000, 1500, 4000))
		add_child(mmi)
		_mmi.append(mmi)
		_bufs.append(PackedFloat32Array())


## Bakes the rigged beetle's animation into static meshes, once per run.
func _bake_poses() -> void:
	if not _poses.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var inst: Node3D = (load(BEETLE_SCENE) as PackedScene).instantiate()
	inst.visible = false
	add_child(inst)
	var ap: AnimationPlayer = inst.find_children("*", "AnimationPlayer", true, false)[0]
	var skel: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
	var samples := [["idle", 0.0]]
	for i in WALK_FRAMES:
		samples.append(["walk", ap.get_animation("walk").length * i / WALK_FRAMES])
	for i in FLY_FRAMES:
		samples.append(["fly", ap.get_animation("fly").length * i / FLY_FRAMES])
	for s in samples:
		ap.play(s[0])
		ap.seek(s[1], true)
		ap.advance(0.0)
		skel.force_update_all_bone_transforms()
		var baked := mi.bake_mesh_from_current_skeleton_pose()
		for surf in baked.get_surface_count():
			baked.surface_set_material(surf, mi.get_active_material(surf))
		_poses.append(baked)
	inst.queue_free()
	for k in samples.size():
		_poses.append(_simplified(_poses[k], lod_ratio))
	print("BeetleSwarm: baked %d pose meshes in %.0f ms" % [_poses.size(), (Time.get_ticks_usec() - t0) / 1000.0])



## A low-poly copy of a mesh, from Godot's automatic LOD generator.
static func _simplified(src: ArrayMesh, ratio: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		arrays[Mesh.ARRAY_BONES] = null
		arrays[Mesh.ARRAY_WEIGHTS] = null
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		im.generate_lods(25.0, 60.0, [])
		var full: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		var best: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for l in im.get_surface_lod_count(0):
			var idx := im.get_surface_lod_indices(0, l)
			if idx.size() >= full * ratio and idx.size() < best.size():
				best = idx
		arrays[Mesh.ARRAY_INDEX] = best
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, src.surface_get_material(s))
	return out

## The baked pose meshes (full detail, then simplified), shared with FireflySwarm.
## Empty until a BeetleSwarm has entered the tree.
static func pose_meshes() -> Array[Mesh]:
	return _poses


func alive() -> int:
	return _bugs.size()


## Releases `count` beetles above `center` (a point on the ground).
func pour(center: Vector3) -> void:
	var n := mini(count, max_beetles - _bugs.size())
	for i in n:
		var b := Bug.new()
		var a := randf() * TAU
		var r := drop_radius * sqrt(randf())
		var x := center.x + cos(a) * r
		var z := center.z + sin(a) * r
		b.home = center
		b.pos = Vector3(x, _ground(x, z) + randf_range(drop_height.x, drop_height.y), z)
		b.vel = Vector3(randf_range(-0.4, 0.4), -randf() * 1.2, randf_range(-0.4, 0.4))
		b.rot = Quaternion.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
		b.spin = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 9.0
		b.dur = randf() * pour_time
		b.size = size_scale * randf_range(0.82, 1.15)
		b.phase = randf()
		b.slot = randi() % 4
		if randf() < flyer_share:
			b.open_at = randf_range(0.12, 0.6)
		_bugs.append(b)


func _ground(x: float, z: float) -> float:
	return terrain.get_height(x, z) if terrain else 0.0


func _normal(x: float, z: float) -> Vector3:
	return terrain.get_normal(x, z) if terrain else Vector3.UP


## Rotation standing on a surface with the given up vector, facing `yaw` (model faces +Z).
static func _stand(up: Vector3, yaw: float) -> Quaternion:
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	return Quaternion(Basis(up.cross(fwd), up, fwd).orthonormalized())


func _process(delta: float) -> void:
	if _bugs.is_empty():
		for mmi in _mmi:
			mmi.multimesh.visible_instance_count = 0
		return
	var t0 := Time.get_ticks_usec()
	var dt := minf(delta, 0.05)
	_frame += 1
	var cam := get_viewport().get_camera_3d()
	_cam_pos = cam.global_position if cam else Vector3.ZERO
	var far2 := lod_distance * lod_distance
	var i := 0
	while i < _bugs.size():
		var b := _bugs[i]
		var every := 1
		var d2 := b.pos.distance_squared_to(_cam_pos)
		if b.state == WALK or b.state == HIDE or b.state == STRUGGLE:
			every = 4 if d2 > far2 * 2.0 else 2
		elif b.state == FLY and d2 > far2 * 9.0:
			every = 2
		b.lag += dt
		if (_frame + b.slot) % every == 0:
			_step(b, minf(b.lag, 0.1))
			b.lag = 0.0
		if b.state == DEAD:
			_bugs[i] = _bugs[_bugs.size() - 1]
			_bugs.pop_back()
		else:
			i += 1
	_render()
	sim_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _step(b: Bug, dt: float) -> void:
	b.t += dt
	match b.state:
		WAIT:
			if b.t >= b.dur:
				_enter(b, FALL, 0.0)
			return
		FALL:
			b.vel.y -= 9.8 * dt
			b.vel -= b.vel * (1.3 * dt) # air drag: falls at ~7 m/s at most
			b.pos += b.vel * dt
			if b.spin.length_squared() > 0.0:
				b.rot = (Quaternion(b.spin.normalized(), b.spin.length() * dt) * b.rot).normalized()
			b.pose = POSE_REST
			if b.open_at >= 0.0 and b.t > b.open_at:
				_take_off(b)
				return
			var g := _ground(b.pos.x, b.pos.z)
			if b.pos.y <= g:
				b.pos.y = g
				if not b.bounced and b.vel.y < -2.0:
					b.bounced = true
					b.vel = Vector3(randf_range(-0.6, 0.6), -b.vel.y * 0.2, randf_range(-0.6, 0.6))
					b.spin *= 0.6
				else:
					_land(b)
		STRUGGLE: # on its back: legs flailing, spinning slowly
			var n := _normal(b.pos.x, b.pos.z)
			b.yaw += dt * (1.2 if b.phase > 0.5 else -1.2)
			var wobble := Quaternion(Vector3(sin(b.yaw), 0, cos(b.yaw)), sin(b.age * 9.0) * 0.18)
			b.rot = wobble * _stand(-n, b.yaw)
			b.pos.y = _ground(b.pos.x, b.pos.z)
			b.phase += dt * 4.5
			b.pose = POSE_WALK + int(fposmod(b.phase, 1.0) * WALK_FRAMES)
			if b.t >= b.dur:
				b.rot_from = b.rot
				_enter(b, FLIP, 0.35)
		FLIP:
			var k := smoothstep(0.0, 1.0, b.t / b.dur)
			b.rot = b.rot_from.slerp(_stand(_normal(b.pos.x, b.pos.z), b.yaw), k)
			b.pos.y = _ground(b.pos.x, b.pos.z) + sin(PI * k) * 0.035 * b.size
			if b.t >= b.dur:
				_enter(b, WALK, randf_range(4.0, 14.0))
		WALK, HIDE:
			b.yaw += sin(b.age * 1.7 + b.phase * TAU) * 1.1 * dt
			var dir := Vector3(sin(b.yaw), 0.0, cos(b.yaw))
			var spd := b.speed * (0.4 if b.state == HIDE else 1.0)
			b.pos += dir * spd * dt
			var g := _ground(b.pos.x, b.pos.z)
			var sink := 0.0
			if b.state == HIDE: # slips down into the grass and is gone
				sink = b.t / b.dur * 0.07 * b.size
			b.pos.y = g - sink
			b.rot = b.rot.slerp(_stand(_normal(b.pos.x, b.pos.z), b.yaw), 1.0 - exp(-12.0 * dt))
			b.phase += dt * minf(spd / (STRIDE * b.size), 7.0)
			b.pose = POSE_WALK + int(fposmod(b.phase, 1.0) * WALK_FRAMES)
			if b.t >= b.dur:
				if b.state == HIDE:
					b.state = DEAD
				elif b.takeoff:
					_take_off(b)
				else:
					_enter(b, HIDE, 1.2)
		FLY:
			var alt := b.pos.y - _ground(b.pos.x, b.pos.z)
			b.yaw += sin(b.age * 0.9 + b.phase * TAU) * 0.7 * dt
			var climb := clampf((b.cruise - alt) * 0.7, -0.6, 1.8) + sin(b.age * 2.3 + b.phase * 9.0) * 0.35
			var want := Vector3(sin(b.yaw) * b.speed, climb, cos(b.yaw) * b.speed)
			b.vel = b.vel.lerp(want, 1.0 - exp(-2.2 * dt))
			b.pos += b.vel * dt
			b.pos.y = maxf(b.pos.y, b.pos.y - alt + 0.05)
			var h := Vector2(b.vel.x, b.vel.z)
			var face := Quaternion.from_euler(Vector3(-atan2(b.vel.y, maxf(h.length(), 0.1)) * 0.6,
				atan2(b.vel.x, b.vel.z), sin(b.age * 1.6 + b.phase * 5.0) * 0.25))
			b.rot = b.rot.slerp(face, 1.0 - exp(-7.0 * dt))
			b.pose = POSE_FLY + int(fposmod(b.age * FLAP_HZ + b.phase, 1.0) * FLY_FRAMES)
			if b.t > 30.0 or Vector2(b.pos.x - b.home.x, b.pos.z - b.home.z).length() > 80.0:
				b.state = DEAD
	b.age += dt


func _enter(b: Bug, state: int, dur: float) -> void:
	b.state = state
	b.t = 0.0
	b.dur = dur


func _outward_yaw(b: Bug, spread: float) -> float:
	var away := Vector2(b.pos.x - b.home.x, b.pos.z - b.home.z)
	if away.length_squared() < 1e-6:
		away = Vector2(randf_range(-1, 1), randf_range(-1, 1))
	return atan2(away.x, away.y) + randf_range(-spread, spread)


func _land(b: Bug) -> void:
	b.yaw = _outward_yaw(b, 1.0)
	b.speed = randf_range(walk_speed.x, walk_speed.y) * b.size
	b.takeoff = randf() < late_flyer_share
	b.vel = Vector3.ZERO
	if randf() < upside_down_share:
		_enter(b, STRUGGLE, randf_range(1.2, 4.0))
	else:
		_enter(b, WALK, randf_range(4.0, 14.0))


func _take_off(b: Bug) -> void:
	b.yaw = _outward_yaw(b, 1.3)
	b.speed = randf_range(fly_speed.x, fly_speed.y)
	b.cruise = randf_range(1.5, 9.0)
	b.vel.y = maxf(b.vel.y, 0.6)
	_enter(b, FLY, 0.0)


func _render() -> void:
	var n := _bugs.size()
	if n > _cap:
		_cap = (n / 1024 + 1) * 1024
		for k in _mmi.size():
			_mmi[k].multimesh.instance_count = _cap
			_bufs[k].resize(_cap * 12)
	# Bucket by pose first, then fill each pose's buffer while it is held by a
	# single variable (so writes don't trigger copy-on-write of the whole array).
	var buckets: Array[Array] = []
	buckets.resize(_mmi.size())
	for k in _mmi.size():
		buckets[k] = []
	var far2 := lod_distance * lod_distance
	var half := _mmi.size() / 2
	for b in _bugs:
		if b.state != WAIT:
			buckets[b.pose + (half if b.pos.distance_squared_to(_cam_pos) > far2 else 0)].append(b)
	for k in _mmi.size():
		var mm := _mmi[k].multimesh
		var list: Array = buckets[k]
		if not list.is_empty():
			var buf := _bufs[k]
			_bufs[k] = PackedFloat32Array()
			var o := 0
			for b: Bug in list:
				var basis := Basis(b.rot) * b.size
				buf[o] = basis.x.x; buf[o + 1] = basis.y.x; buf[o + 2] = basis.z.x; buf[o + 3] = b.pos.x
				buf[o + 4] = basis.x.y; buf[o + 5] = basis.y.y; buf[o + 6] = basis.z.y; buf[o + 7] = b.pos.y
				buf[o + 8] = basis.x.z; buf[o + 9] = basis.y.z; buf[o + 10] = basis.z.z; buf[o + 11] = b.pos.z
				o += 12
			mm.buffer = buf
			_bufs[k] = buf
		mm.visible_instance_count = list.size()
