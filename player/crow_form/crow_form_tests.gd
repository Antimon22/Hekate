extends Node
## Test for the crow form in any world: `-- --world=<id> --crowform=<dir>`.
## Presses 1, flies forward a few seconds, prints the bird's height over the
## ground and where the crows are, takes screenshots (from the bird and from
## a camera outside), slows down and sinks to try a landing, then presses 1
## again and checks the player is back. CrowForm adds it when the argument
## is there.

var form: CrowForm


func _ready() -> void:
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crowform="):
			dir = a.split("=", true, 1)[1]
	if dir != "":
		_run.call_deferred(dir)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(dir: String, label: String) -> void:
	await _frames(2)
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(label + ".png"))
	print("  shot ", label)


func _status(label: String) -> void:
	var b := form.bird
	var f := form.flock
	var ground := f.ground(b.global_position.x, b.global_position.z, b.global_position.y)
	var states := {}
	var dmin := INF
	var dmax := 0.0
	var low := INF
	for c in f.escort:
		if not is_instance_valid(c):
			continue
		var k: String = Crow.State.keys()[c.state]
		states[k] = states.get(k, 0) + 1
		var d := c.global_position.distance_to(b.global_position)
		dmin = minf(dmin, d)
		dmax = maxf(dmax, d)
		low = minf(low, c.global_position.y - f.ground(c.global_position.x, c.global_position.z, c.global_position.y))
	print("  %s: bird %s at %s, %.1f m over the ground, %.1f m/s; crows %s, %.1f-%.1f m away, lowest %.1f m over the ground; fps %d" % [
		label, BirdCam.Phase.keys()[b.phase], b.global_position.snapped(Vector3.ONE * 0.1), b.global_position.y - ground,
		b.velocity.length(), states, dmin, dmax, low, Engine.get_frames_per_second()])


func _run(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	form = get_parent() as CrowForm
	if not is_inside_tree():
		return
	await (Engine.get_main_loop() as SceneTree).create_timer(4.0).timeout
	if not is_inside_tree() or not is_instance_valid(form.bird) or not form.bird.is_inside_tree():
		return # this world was only passed through (the start goes on to --world)
	var world := Worlds.current_id()
	print("[crowform] world %s, player at %s" % [world, form.player.global_position.snapped(Vector3.ONE * 0.1)])
	form.toggle()
	print("  flying: %s, player visible: %s" % [form.is_flying(), form.player.visible])
	await get_tree().create_timer(1.0).timeout
	_status("1 s")
	await _shot(dir, "%s_a_burst" % world)
	Input.action_press("move_forward")
	await get_tree().create_timer(3.0).timeout
	Input.action_release("move_forward")
	_status("4 s, after W")
	await _shot(dir, "%s_b_flying" % world)
	var out := Camera3D.new()
	out.fov = 60.0
	form.bird.get_parent().add_child(out)
	out.attributes = form.bird.cam.attributes
	var b := form.bird.global_position
	out.global_position = b + Vector3(12.0, 6.0, 12.0)
	out.look_at(b)
	out.make_current()
	await _shot(dir, "%s_c_outside" % world)
	form.bird.cam.make_current()
	out.queue_free()
	# Slow down and sink: land on whatever is below (if the world lets you).
	Input.action_press("move_back")
	Input.action_press("crouch")
	var t0 := Time.get_ticks_msec()
	while form.bird.phase == BirdCam.Phase.FLYING and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	Input.action_release("move_back")
	Input.action_release("crouch")
	await get_tree().create_timer(4.0).timeout
	if not is_inside_tree() or not is_instance_valid(form.bird) or not form.bird.is_inside_tree():
		return # this world was only passed through (the start goes on to --world)
	_status("after sinking")
	await _shot(dir, "%s_d_down" % world)
	form.toggle()
	await get_tree().create_timer(1.0).timeout
	print("  back on foot: flying %s, player visible %s, camera is the player's: %s" % [form.is_flying(), form.player.visible,
		get_viewport().get_camera_3d() == form.player.rig.cam])
	get_tree().quit()
