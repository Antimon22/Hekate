extends Node
## --monstershots=<dir> (with --world=monster): pictures of the arrival and of
## the whole creature on its mountain, then quit.

var dir := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(5.0)
	var world := get_parent()
	var p := FX.player as Player
	print("[monster] spawn %s" % p.global_position)
	await _shot("1_spawn")
	p.rig.yaw += PI
	await _wait(0.8)
	await _shot("2_door_back")
	p.rig.yaw -= PI
	for i in 4:
		p.rig.yaw += PI * 0.5
		await _wait(0.5)
		await _shot("3_look_%d" % i)
	# Walk forward to see whether the steps are climbed.
	print("[monster] fps %d, video memory %d MB" % [Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	Input.action_press("move_forward")
	await _wait(5.0)
	Input.action_release("move_forward")
	print("[monster] after walking %s" % p.global_position)
	await _shot("4_walked")
	var cam := Camera3D.new()
	cam.far = 8000.0
	world.add_child(cam)
	cam.make_current()
	var views := {
		"5_total": [Vector3(0, 230, 520), Vector3(0, 0, 0)],
		"6_side": [Vector3(-560, 90, 120), Vector3(0, 0, 0)],
		"7_top": [Vector3(0, 700, 60), Vector3(0, 0, 0)],
		"8_stairs": [Vector3(-56, 40, 50), Vector3(-56, 12, -30)],
	}
	for k in views:
		cam.global_position = views[k][0]
		cam.look_at(views[k][1])
		await _wait(1.0)
		await _shot(k)
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])
	print("[monster] shot %s" % label)
