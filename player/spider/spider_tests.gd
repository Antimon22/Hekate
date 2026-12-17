extends Node
## --spidertest[=<dir>] with --profile=spider: walks, runs, jumps, crouches,
## shoots a thread at something near, climbs onto it, walks to its end and off,
## lets her face blink and lick; then changes the profile and back.
## Prints what it measured; with a dir it saves pictures too.
## --feettest=<dir> (City of Life has the light for it): a small course of steps, a
## ramp, rubble and an edge; measures how far standing feet are from the ground,
## with and without SpiderFeet.
## --walltest=<dir> (City of Life): up slopes of 45 to 90 degrees, over the top,
## along a wall, down again, off with a jump; then at walls of the city itself.
## --spiderwatch=<dir> in a second game that joined: follows the other player's
## spider with a camera, and prints and pictures what arrives here.

var form: SpiderForm: ## always the current one: a new world brings a new player
	get: return FX.player.form as SpiderForm
var dir := ""
var watched: SpiderForm
var _errors := 0


func _ready() -> void:
	if "--walltest" in " ".join(OS.get_cmdline_user_args()):
		_walls.call_deferred()
	elif "--feettest" in " ".join(OS.get_cmdline_user_args()):
		_feet.call_deferred()
	elif watched:
		_watch.call_deferred()
	else:
		_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, true).timeout


func _check(what: String, ok: bool, info: Variant = "") -> void:
	if not ok:
		_errors += 1
	print("[spider] %s %s  %s" % ["ok  " if ok else "FEHL", what, info])


func _shot(n: String) -> void:
	if dir == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(n + ".png"))


func _key(action: String, on: bool) -> void:
	if on:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _tap(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(0.05)
	var r := InputEventAction.new()
	r.action = action
	Input.parse_input_event(r)


## Distance covered per second while the action keys are held.
func _speed(keys: Array, time: float) -> float:
	for k: String in keys:
		_key(k, true)
	await _wait(0.8)
	var a: Vector3 = FX.player.global_position
	await _wait(time)
	var b: Vector3 = FX.player.global_position
	for k: String in keys:
		_key(k, false)
	await _wait(0.5)
	return Vector2(b.x - a.x, b.z - a.z).length() / time


## Look where there is the most level room to run.
func _free_way() -> void:
	var p := FX.player as Player
	var best := -1.0
	for i in 24:
		var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
		var far := 0.0
		while far < 16.0:
			far += 1.0
			var g := p.global_position + d * far
			var side := d.cross(Vector3.UP) * 0.9
			if form.ray(p.global_position + Vector3.UP, g + Vector3.UP) or form.ray(p.global_position + Vector3.UP + side, g + Vector3.UP + side) \
					or form.ray(p.global_position + Vector3.UP - side, g + Vector3.UP - side) or not form.ray(g + Vector3.UP, g + Vector3.DOWN):
				break
		if far > best:
			best = far
			p.rig.yaw = TAU * i / 24.0
	print("[spider] freie Strecke %.0f m" % best)


## Her face from close by, through a camera of its own.
func _face_shots() -> void:
	var cam := Camera3D.new()
	cam.fov = 24.0
	get_tree().current_scene.add_child(cam)
	var sk := form.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var lamp := OmniLight3D.new()
	lamp.light_energy = 1.2
	lamp.omni_range = 4.0
	cam.add_child(lamp)
	lamp.position = Vector3(0.5, 0.4, 0.3)
	form.player.rig.mode = CameraRig.Mode.FIRST # she then looks where she stands
	await _wait(1.2)
	form.player.rig.mode = CameraRig.Mode.THIRD
	var old := get_viewport().get_camera_3d()
	cam.make_current()
	for e: Array in [["f1_ruhe", 0.0, ""], ["f2_lid", 0.09, "blink"], ["f3_lecken", 0.75, "lick"], ["f4_lecken", 0.32, ""], ["f5_lecken", 0.32, ""]]:
		if e[2] != "":
			form.face.call(e[2])
		await _wait(e[1])
		var h := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))
		var at := h.origin + Vector3.UP * 0.08
		cam.global_position = at + form.forward() * 1.25 + Vector3.UP * 0.02
		cam.look_at(at)
		await _shot(e[0])
		if e[2] == "blink":
			await _wait(0.6)
	old.make_current()
	cam.queue_free()


## A place a thread can hold: above, 8 to 35 m away, preferably with a top to stand on.
func _find_target() -> Dictionary:
	var eye := form.player.global_position + Vector3.UP * 2.0
	var best := {}
	var score := -INF
	for i in 72:
		for j in 14:
			var d := Vector3(0, 0, -1).rotated(Vector3.RIGHT, deg_to_rad(j * 4.0)).rotated(Vector3.UP, TAU * i / 72.0)
			var h := form.ray(eye, eye + d * 40.0)
			if not form.can_hold(h) or h.position.y < eye.y + 1.0 or eye.distance_to(h.position) < 8.0:
				continue
			var top := form.ray(h.position + d * Vector3(1, 0, 1) + Vector3.UP * 3.0, h.position + d * Vector3(1, 0, 1) + Vector3.DOWN * 1.5)
			var sc: float = -eye.distance_to(h.position) + (30.0 if top and top.normal.y > 0.7 else 0.0)
			if sc > score:
				score = sc
				best = h
	return best


func _run() -> void:
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var want := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--world="):
			want = a.trim_prefix("--world=")
	if want == "lobby":
		want = "shadow"
	while want != "" and Worlds.current_id() != want:
		await get_tree().process_frame
	await _wait(3.5)
	var p := FX.player as Player
	DebugOverlay.visible = false
	p.rig.mode = CameraRig.Mode.THIRD
	p.rig.reapply_mode()
	await _wait(0.5)
	_check("am Boden", p.is_on_floor() and form.state == SpiderForm.State.GROUND, p.global_position)
	await _shot("01_stehen")
	p.rig.yaw += PI * 0.85 # her face
	await _wait(1.0)
	await _shot("02_vorn")
	p.rig.yaw -= PI * 0.85
	await _wait(0.5)
	await _face_shots()
	_free_way()
	var start := p.global_position
	var v := await _speed(["move_forward"], 1.2)
	_check("gehen", absf(v - 5.0) < 0.8, "%.2f m/s" % v)
	p.global_position = start
	await _wait(0.6)
	_free_way()
	_key("move_forward", true)
	_key("sprint", true)
	await _wait(1.3)
	await _shot("03_rennen")
	var v2 := Vector2(p.velocity.x, p.velocity.z).length()
	_check("rennen", absf(v2 - 7.8) < 1.0, "%.2f m/s" % v2)
	await _tap("jump")
	await _wait(0.45)
	await _shot("04_sprung")
	_check("in der Luft", form.state == SpiderForm.State.AIR, form.state)
	_key("move_forward", false) # further on she would run up a wall
	_key("sprint", false)
	await _wait(2.0)
	_check("gelandet", form.state == SpiderForm.State.GROUND, form.state)
	_key("crouch", true)
	await _wait(0.8)
	await _shot("05_ducken")
	_check("geduckt", p.is_crouching and is_equal_approx((p.get_node("Collision").shape as CapsuleShape3D).height, SpiderForm.CROUCHED))
	_key("crouch", false)
	await _wait(0.8)
	_check("aufgestanden", not p.is_crouching)
	p.global_position = start
	p.velocity = Vector3.ZERO
	await _wait(1.0)
	await get_tree().physics_frame
	var h := _find_target()
	_check("Ziel gefunden", not h.is_empty(), h.get("position", ""))
	if not h.is_empty():
		var d: Vector3 = h.position - p.global_position
		p.rig.yaw = atan2(-d.x, -d.z) + 0.6
		_check("Schuss", form.shoot(h))
		await _wait(1.8)
		await _shot("06_schuss")
		var t := 0.0
		while form.state != SpiderForm.State.GROUND and t < 8.0:
			await _wait(0.1)
			t += 0.1
		var f: SpiderThread = form.threads.back() if not form.threads.is_empty() else null
		_check("Faden klebt", f != null and f.fixed, f.length() if f else 0.0)
		await _shot("07_faden")
		await _tap("web_climb")
		await _wait(1.6)
		_check("auf dem Faden", form.state == SpiderForm.State.THREAD, form.state)
		await _shot("08_auf_dem_faden")
		if form.state == SpiderForm.State.THREAD:
			p.rig.yaw = atan2(-d.x, -d.z)
			_key("move_forward", true)
			t = 0.0
			var shot := false
			while form.state == SpiderForm.State.THREAD and t < 14.0:
				await _wait(0.1)
				t += 0.1
				if not shot and form.s > f.length() * 0.5:
					shot = true
					await _shot("09_faden_mitte")
			_key("move_forward", false)
			if form.state == SpiderForm.State.THREAD:
				print("[spider] Ende ohne Absatz, springt ab")
				await _tap("jump")
			print("[spider] Absprung von %s (Faden %.1f von %.1f), Ziel %s, Landeplatz %s" % [p.global_position, form.s, f.length(), f.target, form.landing_spot])
			await _wait(2.5)
			_check("wieder unten oder oben", form.state == SpiderForm.State.GROUND and p.is_on_floor(), "Höhe %.1f, Ziel %.1f" % [p.global_position.y, h.position.y])
			await _shot("10_ende")
	_check("geblinzelt und geleckt", form.face.blinks > 1 and form.face.licks > 0, [form.face.blinks, form.face.licks])
	print("[spider] Klänge ", form.sound.count)
	var main_shape: float = 1.8
	p.apply_profile(0)
	await _wait(0.5)
	_check("Profil Main: alte Form", p.form == null and is_equal_approx((p.get_node("Collision").shape as CapsuleShape3D).height, main_shape))
	v = await _speed(["move_forward"], 0.6)
	_check("Main läuft", v > 1.0, "%.2f m/s" % v)
	p.apply_profile(1)
	await _wait(0.5)
	await _shot("11_ork")
	print("[spider] ENDE, Fehler: ", _errors)
	get_tree().quit()


func _watch() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	var cam := Camera3D.new()
	cam.top_level = true
	add_child(cam)
	var lamp := OmniLight3D.new()
	lamp.omni_range = 12.0
	cam.add_child(lamp)
	var was := -1
	var t := 0.0
	var n := 0
	var seen := {}
	while t < 60.0 and is_inside_tree():
		cam.make_current()
		var at := watched.player.global_position + Vector3.UP * 1.2
		cam.global_position = at + watched.forward().rotated(Vector3.UP, 0.9) * 4.5 + Vector3.UP * 0.8
		cam.look_at(at)
		if watched.state != was:
			was = watched.state
			seen[was] = true
			print("[watch] %.1f %s  %s  Fäden %d, klebt %s" % [t, SpiderForm.State.keys()[was], watched.anim.current_animation, watched.threads.size(),
				watched.threads.back().fixed if watched.threads else false])
			if was in [2, 6, 7, 9, 10]:
				await _wait(0.25)
				t += 0.25
				n += 1
				await _shot("w%02d_%s" % [n, SpiderForm.State.keys()[was]])
		await get_tree().process_frame
		t += get_process_delta_time()


# ------------------------------------------------------------------- feet ----

var _gaps := {}
var _part := ""
var _slip := {}
var _tips := []
var _long := {}


func _box(size: Vector3, at: Vector3, tilt := Vector3.ZERO) -> void:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	c.shape = bs
	b.add_child(c)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.47, 0.42)
	mi.material_override = mat
	b.add_child(mi)
	get_tree().current_scene.add_child(b)
	b.global_position = at
	b.rotation = tilt


## Every drawn frame: the feet that should stand, against the ground under them.
func _measure() -> void:
	if _part == "" or form == null or form.feet.legs.is_empty() or form.state != SpiderForm.State.GROUND:
		return
	for i in 8:
		var l := form.feet.legs[i]
		var at := l.tip
		var stands: bool = l.mode == SpiderFeet.Mode.HOLD and l.left.length() < 0.03
		if not form.feet.active: # the clip alone: a foot low on its flat floor should stand
			var sk := form.feet.get_skeleton()
			var foot := sk.get_bone_global_pose(l.bones[3]) * Vector3(0, l.seg[3], 0)
			stands = foot.y < 0.03
			at = sk.get_global_transform_interpolated() * foot
		if form.feet.active: # also while it steps
			(_long.get_or_add(_part, []) as Array).append(l.drawn_length)
		if not stands:
			_tips[i] = Vector3.INF
			continue
		var h := form.ray(at + Vector3.UP * 0.5, at + Vector3.DOWN * 3.0)
		(_gaps.get_or_add(_part, []) as Array).append(absf(at.y - h.position.y) if h else 3.0)
		if _tips[i] != Vector3.INF:
			(_slip.get_or_add(_part, []) as Array).append(at.distance_to(_tips[i]))
		_tips[i] = at


func _walls() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--walltest="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	while Worlds.current_id() != "monster":
		await get_tree().process_frame
	await _wait(3.0)
	DebugOverlay.visible = false
	var p := FX.player as Player
	p.rig.mode = CameraRig.Mode.THIRD
	p.rig.reapply_mode()
	var cam := Camera3D.new()
	cam.fov = 55.0
	get_tree().current_scene.add_child(cam)
	var o := p.global_position + Vector3(-260, 40, 0)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.9, 0)
	get_tree().current_scene.add_child(sun)
	var degs := [50.0, 60.0, 70.0, 80.0, 90.0]
	for i in degs.size():
		var at := o + Vector3(i * 20.0, 0, 0)
		_box(Vector3(14, 1, 16), at + Vector3(0, -0.5, 4))
		var a := deg_to_rad(degs[i])
		# a thick slab whose front face starts at z = -4 and leans back
		var len := 8.0 / sin(a)
		var mid := at + Vector3(0, 4, -4 - 4.0 / tan(a))
		_box(Vector3(10, 2, len), mid - Vector3(0, cos(a), sin(a)), Vector3(a, 0, 0))
		_box(Vector3(10, 1, 8), at + Vector3(0, 7.5, -4 - 8.0 / tan(a) - 4.0))
		p.global_position = at + Vector3(0, 0.1, 0)
		p.velocity = Vector3.ZERO
		p.rig.yaw = 0.0
		p.rig.pitch = 0.1
		await _wait(0.8)
		_key("move_forward", true)
		var t := 0.0
		var shot := false
		var stood := 0.0
		while t < 9.0 and p.global_position.y < at.y + 7.9:
			await get_tree().process_frame
			t += get_process_delta_time()
			if not shot and p.global_position.y > at.y + 3.5:
				shot = true
				cam.global_position = p.global_position + Vector3(4.6, 0.8, 3.0)
				cam.look_at(p.global_position + form.surface_up() * 0.7)
				cam.make_current()
				await _shot("wand_%d" % degs[i])
				stood = form.surface_up().y
				var foot := []
				for l in form.feet.legs:
					foot.append("%s" % SpiderFeet.Mode.keys()[l.mode])
				print("[wall] %d Grad: Füße %s" % [degs[i], foot])
				p.rig.cam.make_current()
				await _wait(0.1)
				await _shot("wand_%d_spiel" % degs[i])
		await _wait(0.5)
		_key("move_forward", false)
		await _wait(0.4)
		_check("%d Grad hinauf" % degs[i], p.global_position.y > at.y + 7.5 and form.state == SpiderForm.State.GROUND, "%.1f s, Höhe %.1f, %s, oben am Hang %.2f" % [t, p.global_position.y - at.y, SpiderForm.State.keys()[form.state], stood])
	# Along the upright wall, down it, and off with a jump.
	var w := o + Vector3(80.0, 0, 0)
	p.global_position = w + Vector3(0, 0.1, -2.5)
	p.velocity = Vector3.ZERO
	await _wait(0.5)
	_key("move_forward", true)
	await _wait(1.3)
	_key("move_forward", false)
	await _wait(0.4)
	var h0 := p.global_position
	await _wait(1.0)
	_check("hält still an der Wand", form.state == SpiderForm.State.CLING and p.global_position.distance_to(h0) < 0.02, p.global_position - h0)
	_key("move_right", true)
	await _wait(1.0)
	_key("move_right", false)
	await _wait(0.3)
	_check("seitwärts", p.global_position.x - h0.x > 1.5 and absf(p.global_position.y - h0.y) < 0.3, p.global_position - h0)
	cam.global_position = p.global_position + Vector3(-3.5, 1.5, 4.0)
	cam.look_at(p.global_position + form.surface_up() * 0.7)
	cam.make_current()
	await _shot("wand_seitwaerts")
	p.rig.cam.make_current()
	_key("move_back", true)
	await _wait(2.5)
	_key("move_back", false)
	await _wait(0.4)
	_check("hinunter auf den Boden", form.state == SpiderForm.State.GROUND and p.global_position.y < w.y + 0.2, p.global_position - w)
	p.global_position = w + Vector3(0, 0.1, -2.5)
	_key("move_forward", true)
	await _wait(1.5)
	_key("move_forward", false)
	await _tap("jump")
	await _wait(0.3)
	_check("abspringen", form.state == SpiderForm.State.AIR, SpiderForm.State.keys()[form.state])
	await _wait(1.5)
	# In the city: from everywhere round the spawn against whatever is there.
	for e: Array in [[Vector3(-78.1, 43.2, -26.5), Vector3(0, 0, -1), "arm"], [Vector3(-78.1, 43.2, -26.5), Vector3(-1, 0, 0), "arm2"], [Vector3(-46.0, 12.5, -10.0), Vector3(0, 0, -1), "stuetzmauer"],
			[Vector3(-50.0, 0.5, -20.0), Vector3(0.2, 0, -1), "fels"], [Vector3(-40.0, 12.6, -18.3), Vector3(0.9, 0, -0.1), "haus"], [Vector3(-62.0, 1.0, -30.0), Vector3(1, 0, 0), "berg"]]:
		p.global_position = e[0]
		p.velocity = Vector3.ZERO
		p.rig.yaw = atan2(-e[1].x, -e[1].z)
		p.rig.pitch = 0.1
		await _wait(0.8)
		var from := p.global_position
		_key("move_forward", true)
		var seen := {}
		var top := from.y
		for i in 80:
			await _wait(0.1)
			seen[SpiderForm.State.keys()[form.state]] = seen.get(SpiderForm.State.keys()[form.state], 0) + 1
			top = maxf(top, p.global_position.y)
			if i == 25 or i == 55:
				await _shot("stadt_%s_%d" % [e[2], i])
		_key("move_forward", false)
		print("[wall] Stadt %s: von %s nach %s, höchstens %.1f m höher, %s" % [e[2], from, p.global_position, top - from.y, seen])
	print("[wall] %d Fehler" % _errors)
	get_tree().quit()


func _feet() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--feettest="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	while Worlds.current_id() != "monster":
		await get_tree().process_frame
	await _wait(3.0)
	DebugOverlay.visible = false
	var p := FX.player as Player
	var o := p.global_position + Vector3(-260, 40, 0)
	_box(Vector3(14, 1, 16), o + Vector3(0, -0.5, 4))
	for i in 8: # steps up, toward -Z
		_box(Vector3(6, 0.3 * (i + 1), 0.55), o + Vector3(0, 0.15 * (i + 1), -4.3 - 0.55 * i))
	_box(Vector3(6, 2.4, 5), o + Vector3(0, 1.2, -11.1))
	_box(Vector3(6, 0.6, 7), o + Vector3(0, 0.62, -16.6), Vector3(-0.42, 0, 0)) # ramp down
	_box(Vector3(14, 1, 12), o + Vector3(0, -1.25, -25))
	var r := RandomNumberGenerator.new()
	r.seed = 4
	for i in 46:
		_box(Vector3(r.randf_range(0.4, 1.1), r.randf_range(0.2, 0.7), r.randf_range(0.4, 1.1)),
			o + Vector3(r.randf_range(-3, 3), -0.75, r.randf_range(-30, -21.5)), Vector3(r.randf_range(-0.2, 0.2), r.randf() * 3.0, r.randf_range(-0.2, 0.2)))
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.9, 0)
	sun.shadow_enabled = true
	get_tree().current_scene.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 50.0
	get_tree().current_scene.add_child(cam)
	p.rig.mode = CameraRig.Mode.THIRD
	p.rig.reapply_mode()
	cam.make_current()
	for i in 8:
		_tips.append(Vector3.INF)
	var busy := [true]
	var follow := func() -> void:
		while busy[0]:
			var at := p.get_global_transform_interpolated().origin
			cam.global_position = at + Vector3(4.4, 1.9, -1.2)
			cam.look_at(at + Vector3.UP * 0.75)
			_measure()
			await get_tree().process_frame
	follow.call()
	for on: bool in [false, true]:
		form.feet.active = on
		form.feet.weight = 1.0 if on else 0.0
		var n := "mit " if on else "ohne "
		p.rig.yaw = 0.0
		p.global_position = o + Vector3(0, 0.1, 5)
		p.velocity = Vector3.ZERO
		await _wait(1.2)
		_part = n + "eben stehen"
		await _wait(1.5)
		_part = n + "eben gehen"
		_key("move_forward", true)
		while p.global_position.z > o.z - 2.5:
			await get_tree().process_frame
		_part = n + "Treppe"
		while p.global_position.z > o.z - 5.6:
			await get_tree().process_frame
		_key("move_forward", false)
		await _wait(1.2)
		await _shot(n.strip_edges() + "_1_treppe")
		_key("move_forward", true)
		while p.global_position.z > o.z - 13.0:
			await get_tree().process_frame
		_key("move_forward", false)
		await _wait(1.2)
		await _shot(n.strip_edges() + "_2_rampenkante")
		_part = n + "Rampe"
		_key("move_forward", true)
		while p.global_position.z > o.z - 16.5:
			await get_tree().process_frame
		_key("move_forward", false)
		await _wait(1.0)
		await _shot(n.strip_edges() + "_3_rampe")
		_key("move_forward", true)
		while p.global_position.z > o.z - 21.0:
			await get_tree().process_frame
		_part = n + "Brocken"
		var t := 0.0
		while p.global_position.z > o.z - 26.0 and t < 4.0:
			await get_tree().process_frame
			t += get_process_delta_time()
		_key("move_forward", false)
		await _wait(1.2)
		await _shot(n.strip_edges() + "_4_brocken")
		_part = n + "Kante"
		p.global_position = o + Vector3(2.6, 2.45, -11) # legs of one side over the edge
		p.velocity = Vector3.ZERO
		await _wait(1.8)
		await _shot(n.strip_edges() + "_5_kante")
		var modes := []
		for l in form.feet.legs:
			modes.append(SpiderFeet.Mode.keys()[l.mode])
		print("[feet] Kante ", modes, " sinkt %.2f" % form.feet.sink)
		p.global_position = o + Vector3(2.05, 2.45, -11) # ground, but not out where the feet want it
		p.velocity = Vector3.ZERO
		await _wait(1.8)
		await _shot(n.strip_edges() + "_6_kante_innen")
		for i in 8:
			print("[feet] Fuß %d %s  quer %.2f m (Kante 3.00)  Höhe %.2f" % [i, SpiderFeet.Mode.keys()[form.feet.legs[i].mode], form.feet.legs[i].tip.x - o.x, form.feet.legs[i].tip.y - o.y])
		p.global_position = o + Vector3(0, 2.45, -11)
		p.rig.yaw = PI * 0.5
		await _wait(1.0)
		_part = n + "drehen und rennen"
		_key("move_forward", true)
		_key("sprint", true)
		await _wait(0.25)
		p.rig.yaw = -PI * 0.5
		await _wait(0.5)
		_key("sprint", false)
		_key("move_forward", false)
		await _wait(0.6)
		_part = ""
	busy[0] = false
	for k: String in _gaps:
		var g: Array = _gaps[k]
		g.sort()
		var sl: Array = _slip.get(k, [0.0])
		sl.sort()
		print("[feet] %-24s Abstand zum Boden: Mitte %5.1f cm, 95%% unter %5.1f cm   Rutschen pro Bild 95%% unter %.1f cm  (%d)" % [k, g[g.size() / 2] * 100, g[int(g.size() * 0.95)] * 100, sl[int(sl.size() * 0.95)] * 100, g.size()])
	for k: String in _long:
		print("[feet] %-24s längstes Bein %.0f %%" % [k, _long[k].max() * 100])
	get_tree().quit()
