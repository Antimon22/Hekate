extends Node
## --housetest (with --world=monster): walk up the stair of every house, then
## land hard at a few slow frame rates and watch that the camera stays with the
## player. Prints what failed, then quits.

func _ready() -> void:
	await _wait(4.0)
	var p := FX.player as Player
	var all := 0
	var ok := 0
	for node: Node in get_parent().find_children("*aus_*", "MeshInstance3D", true, false):
		if not node.has_meta("stair"):
			continue
		var mi := node as MeshInstance3D
		var way: Array = mi.get_meta("stair")
		var top := mi.global_transform * (way[1] as Vector3)
		var high := -INF
		var from := Vector3.ZERO
		for x: float in [1.4, 1.25, 1.55]: # three tries, a little apart
			# The stair begins at the wall: you come onto it from the room, then turn.
			var at := mi.global_transform * ((way[0] as Vector3) + Vector3(x, 0, 0))
			p.global_position = mi.global_transform * ((way[0] as Vector3) + Vector3(x, 0.3, 1.5))
			p.velocity = Vector3.ZERO
			p.reset_physics_interpolation()
			await _wait(0.4)
			from = p.global_position
			high = from.y
			Input.action_press("move_forward")
			var turned := false
			for i in int(6.0 * Engine.physics_ticks_per_second):
				var to := (top if turned else at) - p.global_position
				if not turned and Vector2(to.x, to.z).length() < 0.35:
					turned = true
				p.rig.yaw = atan2(-to.x, -to.z)
				await get_tree().physics_frame
				high = maxf(high, p.global_position.y)
				if high > top.y - 0.5:
					break
			Input.action_release("move_forward")
			if high > top.y - 0.5:
				break
		all += 1
		if high > top.y - 0.5:
			ok += 1
		else:
			var inv := mi.global_transform.affine_inverse()
			print("[house] %s: from %.1v (stair %.1v to %.1v) reached y %.2f, stands at %.2v" % [mi.name, inv * from, way[0], way[1], (inv * Vector3(from.x, high, from.z)).y, inv * p.global_position])
			for k in p.get_slide_collision_count():
				var c := p.get_slide_collision(k)
				print("[house]    against %s at %.2v normal %.2v" % [(c.get_collider() as Node).get_parent().name, inv * c.get_position(), inv.basis.orthonormalized() * c.get_normal()])
	print("[house] %d of %d stairs climbed" % [ok, all])
	for fps: int in [60, 15, 10, 6, 4]:
		Engine.max_fps = fps
		p.global_position = Vector3(-60.1, 12.0, -7.7)
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		var worst := 0.0
		await p.landed # the teleport itself must not count
		var t := 0.0
		while t < 3.0:
			await get_tree().process_frame
			t += get_process_delta_time()
			worst = maxf(worst, absf(p.rig.global_position.y - p.get_global_transform_interpolated().origin.y))
		print("[house] camera at %d FPS: at most %.2f m above the feet" % [fps, worst])
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
