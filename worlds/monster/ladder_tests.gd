extends Node
## --laddertest (with --world=monster): climb every ladder up and down again.

func _ready() -> void:
	await _wait(3.0)
	var p := FX.player as Player
	var ladders := get_parent().get_node("Ladders")
	var up := 0
	var down := 0
	for i in ladders.count():
		var l: Dictionary = ladders.get_ladder(i)
		var start: Vector3 = l.at - l.dir * 0.4
		p.global_position = start + Vector3.UP * 0.1
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		p.rig.yaw = atan2(-l.dir.x, -l.dir.z)
		await _wait(0.6)
		Input.action_press("move_forward")
		var t := 0.0
		while t < 9.0 and not (p.global_position.y > l.high - 0.4 and not ladders.climbing()):
			await get_tree().physics_frame
			t += 1.0 / 60.0
		Input.action_release("move_forward")
		await _wait(0.8)
		if p.global_position.y > l.high - 0.6:
			up += 1
		else:
			print("[ladders] %d up failed: %.1f of %.1f..%.1f at %s" % [i, p.global_position.y, l.low, l.high, p.global_position])
		p.global_position = l.top + Vector3.UP * 0.1
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		p.rig.yaw = atan2(l.dir.x, l.dir.z) # back over the edge
		await _wait(0.6)
		Input.action_press("move_forward")
		t = 0.0
		var grabbed := false
		while t < 1.5 and not grabbed:
			await get_tree().physics_frame
			t += 1.0 / 60.0
			grabbed = ladders.climbing()
		Input.action_release("move_forward")
		if grabbed:
			Input.action_press("move_back")
			t = 0.0
			while t < 9.0 and ladders.climbing():
				await get_tree().physics_frame
				t += 1.0 / 60.0
			Input.action_release("move_back")
		await _wait(0.8)
		if grabbed and p.global_position.y < l.low + 1.0:
			down += 1
		else:
			print("[ladders] %d down failed: grabbed %s, y %.1f low %.1f" % [i, grabbed, p.global_position.y, l.low])
		ladders.let_go()
	print("[ladders] up %d/%d, down %d/%d" % [up, ladders.count(), down, ladders.count()])
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
