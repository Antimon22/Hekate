extends Node
## --stairtest (with --world=monster): walk up the first stairs from several
## directions and side positions, print how high each try got, then quit.

func _ready() -> void:
	await _wait(3.0)
	var p := FX.player as Player
	var ok := 0
	var all := 0
	for sprint in [false, true]:
		for side in [-0.8, -0.4, 0.0, 0.4, 0.8]:
			for deg in [-20.0, -8.0, 0.0, 8.0, 20.0]:
				p.global_position = Vector3(-55.5, 0.5, -9.0 + side) # over the earth
				p.velocity = Vector3.ZERO
				p.reset_physics_interpolation()
				p.rig.yaw = -PI * 0.5 + deg_to_rad(deg)
				await _wait(0.3)
				var top := p.global_position.y
				Input.action_press("move_forward")
				if sprint:
					Input.action_press("sprint")
				var t := 0.0
				while t < 1.6:
					await get_tree().physics_frame
					t += 1.0 / Engine.physics_ticks_per_second
					top = maxf(top, p.global_position.y)
				Input.action_release("move_forward")
				Input.action_release("sprint")
				all += 1
				if top > 2.9:
					ok += 1
				else:
					print("[stairs] stuck: sprint %s side %.1f angle %.0f reached y %.2f at %s" % [sprint, side, deg, top, p.global_position])
	print("[stairs] %d of %d climbed" % [ok, all])
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
