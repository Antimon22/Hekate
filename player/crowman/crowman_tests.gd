extends Node
## --crowmantest=<dir> with --profile=crowman: stands, walks, runs, jumps, crouches,
## turns on the spot, flies off as crows and comes back; pictures from outside for
## each, and how far the feather tips lag behind where a stiff coat would have them.

var body: Node3D
var dir := ""
var life := false ## --crowmanlife: sounds, eyes, visiting crows
var cam: Camera3D
var lamp: OmniLight3D
var _side := Vector3(1.0, 0.25, 0.0)
var _dist := 3.4
var _aim := 1.0
var _shift := Vector3.ZERO ## looks toward the sitting crows


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _wait(t: float) -> void:
	if is_inside_tree(): # the body is built again when the world changes
		await get_tree().create_timer(t, true, true).timeout


func _process(_d: float) -> void:
	if cam and FX.player and is_instance_valid(FX.player):
		var p: Node3D = FX.player.body
		var at := p.global_position + Vector3.UP * _aim + _shift
		cam.global_position = at + (p.global_basis * _side).normalized() * _dist * (1.9 if OS.has_feature("movie") else 1.0)
		cam.look_at(at)


func _shot(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(dir.path_join(n + ".jpg"), 0.92)


## Mean angle between each feather chain's tip bone now and at rest on its parent.
func _swing() -> String:
	var sk: Skeleton3D = body.skeleton
	var out := []
	for g: Array in [["cloak", "FED_M", 9, 5], ["left", "FED_L", 6, 2], ["right", "FED_R", 6, 2]]:
		var sum := 0.0
		for i in int(g[2]):
			var root := sk.find_bone("%s%d_0" % [g[1], i])
			var tip := sk.find_bone("%s%d_%d" % [g[1], i, g[3]])
			var par := sk.get_bone_parent(root)
			var rest := sk.get_bone_global_rest(par).affine_inverse() * sk.get_bone_global_rest(tip)
			var now := _pose[par].affine_inverse() * _pose[tip] if _pose.size() else rest
			sum += rad_to_deg(rest.basis.y.normalized().angle_to(now.basis.y.normalized()))
		out.append("%s %.0f" % [g[0], sum / g[2]])
	return ", ".join(out)


var _pose: Array[Transform3D] = []

func _remember() -> void:
	var sk: Skeleton3D = body.skeleton
	_pose.resize(sk.get_bone_count())
	for i in sk.get_bone_count():
		_pose[i] = sk.get_bone_global_pose(i)


func _series(n: String, count: int, gap: float) -> void:
	for i in count:
		await _shot("%s_%d" % [n, i])
		print("[crowman] %s %d: feather tips turned (deg) %s; fps %d" % [n, i, _swing(), Engine.get_frames_per_second()])
		await _wait(gap)


func _run() -> void:
	await _wait(3.0)
	if not is_inside_tree() or FX.player == null or FX.player.form == null and not FX.player.body.is_ancestor_of(body):
		return
	DebugOverlay.visible = false
	var p := FX.player
	p.rig.set_view(CameraRig.Mode.THIRD, p.rig.yaw, p.rig.pitch)
	body.skeleton.skeleton_updated.connect(_remember)
	cam = Camera3D.new()
	cam.fov = 45.0
	cam.keep_aspect = Camera3D.KEEP_HEIGHT # also with --write-movie
	get_tree().current_scene.add_child(cam)
	lamp = OmniLight3D.new()
	lamp.omni_range = 12.0
	lamp.light_energy = 1.1
	lamp.position = Vector3(-1.6, 1.2, 0.4)
	cam.add_child(lamp)
	cam.attributes = p.rig.cam.attributes
	cam.make_current()
	await _wait(1.0)
	if life:
		await _life(p)
		get_tree().quit()
		return
	for v: Array in [["front", Vector3(0, 0.1, -1)], ["side", Vector3(1, 0.1, 0)], ["back", Vector3(0, 0.15, 1)], ["quarter", Vector3(0.7, 0.1, -0.8)]]:
		_side = v[1]
		await _wait(0.3)
		await _series("stand_" + v[0], 1, 0.1)
	_dist = 1.1
	_aim = 1.62
	for v: Array in [["front", Vector3(0, 0.05, -1)], ["side", Vector3(1, 0.05, -0.35)]]:
		_side = v[1]
		await _wait(0.3)
		await _shot("face_" + v[0])
	_dist = 3.4
	_aim = 1.0
	_side = Vector3(1, 0.1, -0.15)
	p.rig.set_view(CameraRig.Mode.THIRD, p.rig.yaw + PI, p.rig.pitch) # away from the walls
	Input.action_press("move_forward")
	await _wait(1.0)
	await _series("jog_side", 6, 0.09)
	_side = Vector3(0.25, 0.15, 1)
	await _wait(0.2)
	await _series("jog_back", 4, 0.12)
	_side = Vector3(0.2, 0.1, -1)
	await _wait(0.6)
	await _series("jog_front", 4, 0.12)
	Input.action_press("sprint")
	_side = Vector3(1, 0.1, 0.3)
	await _wait(0.8)
	await _series("sprint", 5, 0.09)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _series("stop", 4, 0.12)
	await _wait(0.6)
	Input.action_press("jump")
	for i in 6:
		await _series("jump_%d" % i, 1, 0.1)
	Input.action_release("jump")
	await _wait(0.8)
	Input.action_press("crouch")
	await _wait(0.8)
	await _series("crouch", 2, 0.2)
	Input.action_release("crouch")
	await _wait(0.8)
	var crow: CrowForm = p.crow_form
	crow.toggle()
	print("[crowman] key 1: flying %s, body visible %s" % [crow.is_flying(), p.visible])
	await _wait(1.5)
	crow.toggle()
	cam.make_current()
	await _wait(0.1)
	await _series("back_from_crows", 6, 0.15)
	print("[crowman] done; flying %s, body visible %s" % [crow.is_flying(), p.visible])
	get_tree().quit()


func _hold(action: String, time: float) -> void:
	var s: CrowmanSound = body.sound
	s.count.clear()
	if action != "":
		Input.action_press(action)
	await _wait(time)
	var ap: AnimationPlayer = FX.player.find_children("*", "AnimationPlayer", true, false)[0]
	print("[crowman] clips: jog %.2f s, sprint %.2f s, sneak %.2f s" % [ap.get_animation("Jog_Fwd").length, ap.get_animation("Sprint").length, ap.get_animation("Crouch_Fwd").length])
	print("[crowman] %.1f s %s at %.1f m/s: %s" % [time, action, Vector2(FX.player.velocity.x, FX.player.velocity.z).length(), s.count])


## Where the camera has the most room: before him (the crows land there), then beside, then behind.
func _free_side(p: Player) -> Vector3:
	var best := Vector3(0.6, 0.28, -1)
	var room := 0.0
	for s: Vector3 in [best, Vector3(-0.6, 0.28, -1), Vector3(1, 0.3, -0.3), Vector3(-1, 0.3, -0.3), Vector3(0.7, 0.3, 1), Vector3(-0.7, 0.3, 1)]:
		var from := p.global_position + Vector3.UP * 1.5
		var to := from + (p.body.global_basis * s).normalized() * 12.0
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [p.get_rid()]
		var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
		var free := 12.0 if hit.is_empty() else from.distance_to(hit.position)
		if free > room + 1.5:
			room = free
			best = s
	return best


func _life(p: Player) -> void:
	p.rig.set_view(CameraRig.Mode.THIRD, p.rig.yaw + PI, p.rig.pitch)
	body._visit_in = INF
	# The eyes, close: open, half, shut; then a wink from in front.
	_dist = 0.55
	_aim = 1.70
	_side = Vector3(0.8, 0.05, -1)
	await _wait(0.4)
	var f: CrowmanFace = body.face
	f.set_process(false)
	for z: float in [0.0, 0.35, 0.7, 1.0]:
		f.head.set_shader_parameter("zu_links", z)
		f.head.set_shader_parameter("zu_rechts", z)
		await _wait(0.15)
		await _shot("eye_%03d" % int(z * 100))
	f.set_process(true)
	_side = Vector3(0, 0.1, -1)
	_dist = 0.8
	await _wait(0.3)
	var key := InputEventKey.new() # the real key
	key.physical_keycode = KEY_B
	key.keycode = KEY_B
	key.pressed = true
	Input.parse_input_event(key)
	await _wait(0.25)
	await _shot("wink")
	var b := f.blinks
	await _wait(6.0)
	print("[crowman] blinks in 6 s: %d, winks %d" % [f.blinks - b, f.winks])
	_dist = 3.4
	_aim = 1.0
	_side = Vector3(1, 0.1, -0.15)
	await _hold("", 2.0)
	await _hold("move_forward", 3.0)
	await _hold("sprint", 3.0)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _wait(0.5)
	await _hold("jump", 1.2)
	Input.action_release("jump")
	await _hold("crouch", 0.6)
	await _hold("move_forward", 4.0)
	Input.action_release("move_forward")
	Input.action_release("crouch")
	await _hold("", 1.0)
	# Two crows.
	_dist = 4.2
	_aim = 1.9
	_side = _free_side(p)
	var wide := _side
	var view := _side
	lamp.light_energy = 3.0
	await body.visit(2)
	for v: CrowVisitor in body.visitors:
		v.will_land = true
		v._sit_time = minf(v._sit_time, 12.0)
	var seen := {}
	var t := 0.0
	var n := 0
	while t < 60.0 and not body.visitors.is_empty():
		var line := []
		var close := false
		var sit := false
		var mid := Vector3.ZERO ## of those that sit
		var down := 0
		for v in body.visitors:
			if is_instance_valid(v):
				var off: Vector3 = v.global_position - p.global_position
				line.append("%s %.1f m, %.1f up" % [CrowVisitor.State.keys()[v.state], off.length(), off.y])
				seen[v.state] = true
				close = close or off.length() < 14.0
				sit = sit or v.state in [CrowVisitor.State.LAND, CrowVisitor.State.SIT]
				if v.state in [CrowVisitor.State.LAND, CrowVisitor.State.SIT]:
					mid += off
					down += 1
		# While they sit: from beyond them, so that they and he are in the picture.
		mid /= maxf(down, 1.0)
		if sit and seen.get("view", 0) != down:
			seen["view"] = down
			for deg: float in [0.0, 25.0, -25.0, 50.0, -50.0, 75.0, -75.0, 100.0, -100.0]: # nothing in the way
				var d := Vector3(mid.x, 0.0, mid.z).normalized().rotated(Vector3.UP, deg_to_rad(deg)) + Vector3.UP * 0.3
				var from := p.global_position + Vector3.UP * 0.8
				var q := PhysicsRayQueryParameters3D.create(from, from + d.normalized() * 8.0)
				q.exclude = [p.get_rid()]
				view = p.body.global_basis.inverse() * d
				if p.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
					break
		var tw := create_tween().set_parallel()
		tw.tween_property(self, "_side", view if sit else wide, 1.2)
		tw.tween_property(self, "_shift", mid * 0.5, 1.2)
		tw.tween_property(cam, "fov", 58.0 if sit else 52.0, 1.2)
		tw.tween_property(self, "_aim", 0.7 if sit else 1.9, 1.2)
		tw.tween_property(self, "_dist", 3.4 if sit else 4.4, 1.2)
		if fmod(t, 1.0) == 0.0:
			print("[crowman] visit %.0f: %s" % [t, line])
		if n < 50 and close:
			await _shot("visit_%02d" % n)
			n += 1
		await _wait(0.5)
		t += 0.5
	print("[crowman] visit over after %.0f s; states seen %s" % [t, seen.keys().filter(func(k): return k is int)])
