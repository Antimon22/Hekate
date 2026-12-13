extends Node
## --doorshots=<dir> (with --world=lobby): the locked door in the lobby, the password, the trip to
## City of Life and back, with screenshots.

var dir := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(5.0)
	var door := get_tree().current_scene.find_child("PasswordDoor", true, false) as HouseDoor
	var front := door.global_basis.z
	var p := FX.player as Player
	print("[door] at %s" % door.global_position)
	p.rig.yaw -= PI * 0.3 # a look to the right from the start
	await _wait(1.0)
	await _shot("1_from_start")
	p.global_position = door.global_position + front * 2.3 + Vector3.UP * 0.1
	p.reset_physics_interpolation()
	p.rig.yaw = atan2(front.x, front.z)
	await _wait(1.5)
	await _shot("3_locked")
	_key(KEY_E)
	await _wait(0.5)
	_key(KEY_4, "4")
	_key(KEY_ENTER)
	await _wait(0.5)
	for i in 3:
		_key(KEY_5, "5")
	await _wait(0.3)
	await _shot("5_password")
	_key(KEY_ENTER)
	await _wait(2.0)
	print("[door] locked after password: %s" % door.is_locked)
	await _shot("6_open")
	await _walk_until("monster", 6.0)
	await _wait(4.0)
	print("[door] now in %s" % Worlds.title_of(Worlds.current_id()))
	await _shot("7_city")
	p = FX.player as Player
	p.rig.yaw += PI
	await _wait(1.5)
	await _walk_until("shadow", 6.0) # the lobby is on the tower in Shadow
	await _wait(3.0)
	print("[door] back in %s at %s" % [Worlds.current_id(), FX.player.global_position])
	await _shot("9_back")
	get_tree().quit()


func _key(code: Key, text := "") -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.unicode = text.unicode_at(0) if down and not text.is_empty() else 0
		ev.pressed = down
		Input.parse_input_event(ev)


func _walk_until(world: String, limit: float) -> void:
	Input.action_press("move_forward")
	var t := 0.0
	while Worlds.current_id() != world and t < limit:
		await _wait(0.1)
		t += 0.1
	Input.action_release("move_forward")
	while Worlds.traveling:
		await _wait(0.1)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])
