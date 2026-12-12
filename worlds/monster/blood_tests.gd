extends Node
## --bloodshots=<dir> (with --world=monster): pictures of the blood and the
## ladders from a free camera, then quit.

var dir := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(6.0)
	var cam := Camera3D.new()
	cam.far = 8000.0
	get_parent().add_child(cam)
	cam.make_current()
	var blood := get_parent().get_node("Blood")
	var views := {
		"1_city": [Vector3(-90, 75, -150), Vector3(-30, 30, -70)],
		"2_side": [Vector3(-40, 30, -170), Vector3(-30, 20, -80)],
		"3_front": [Vector3(-60, 45, 60), Vector3(-40, 25, -40)],
		"4_guts": [Vector3(-140, 60, 180), Vector3(-60, 5, 100)],
		"5_stump": [Vector3(220, 60, 120), Vector3(125, 25, 55)],
		"6_top": [Vector3(-20, 190, -75), Vector3(-20, 30, -60)],
		"7_ladder": [Vector3(-33, 54, -38), Vector3(-28, 55, -45)],
	}
	for k in views:
		cam.global_position = views[k][0]
		cam.look_at(views[k][1])
		await _wait(1.2)
		await _shot(k)
	var i := 0
	for w: Array in blood.wounds:
		var at: Vector3 = w[0]
		if i < 4:
			cam.global_position = at + (w[1] as Vector3) * 24.0 + Vector3.UP * 4.0
			cam.look_at(at + Vector3.DOWN * 5.0)
			await _wait(1.0)
			await _shot("8_vein_%d" % i)
		i += 1
	cam.global_position = Vector3(-95, 45, 175)
	cam.look_at(Vector3(-70, 0, 100))
	await _wait(1.0)
	await _shot("9_guts_low")
	cam.global_position = Vector3(-60, 150, 190)
	cam.look_at(Vector3(-60, 0, 100))
	await _wait(1.0)
	await _shot("9_guts_top")
	# Wading through a lake, as the player sees it (the simulated waves).
	var p := FX.player as Player
	var pool := Vector3.ZERO
	var best := 1e9
	for at: Vector3 in blood._impacts:
		if at.y < 1.0 and at.distance_to(Vector3(-55, 0, 0)) < best:
			best = at.distance_to(Vector3(-55, 0, 0))
			pool = at
	p.global_position = pool + Vector3(-3.5, 0.3, 0.6)
	p.reset_physics_interpolation()
	p.rig.cam.make_current()
	p.rig.yaw = -PI * 0.5 - 0.17
	p.rig.pitch = -0.62
	await _wait(1.5)
	await _shot("10_pool_still")
	Input.action_press("move_forward")
	await _wait(0.6)
	Input.action_release("move_forward")
	await _wait(0.15)
	await _shot("11_pool_waded")
	await _wait(0.5)
	await _shot("12_pool_after")
	print("[blood] player %s pool %s" % [p.global_position, pool])
	# A channel, close up.
	var w: Vector3 = blood._wells[3]
	p.global_position = w + Vector3(1.6, 0.6, 1.6)
	p.reset_physics_interpolation()
	p.rig.yaw = atan2(1.6, 1.6)
	p.rig.pitch = -0.75
	await _wait(1.5)
	await _shot("13_channel_close")
	print("[blood] fps %d" % Engine.get_frames_per_second())
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])
