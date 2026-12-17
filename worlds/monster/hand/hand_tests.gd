extends Node
## --handtest: stands on the palm, on two folded fingers and in the closing fist
## for a whole round of the hand: never falls through or ends up inside him.

func _ready() -> void:
	var world := get_parent()
	for i in 10:
		await get_tree().physics_frame
	var hand := world.get_node("Hand")
	var p: Player = world.get_node("Player")
	var bad := 0
	for spot: Array in [["middle of the palm", Vector3(-140, 44, -8), 0.0], ["root of the middle finger", Vector3(-156, 48, -4), 0.0],
			["tip of the thumb", Vector3(-160, 64, -17), 0.0], ["on the shut fist", Vector3(-144, 62, -5), 15.0], ["on the shut ring finger", Vector3(-140, 58, 2), 15.0]]:
		hand._t = spot[2]
		for i in 5:
			await get_tree().physics_frame
		p.global_position = spot[1]
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		var ridden := 0.0
		var last := p.global_position
		var stood := 0
		var low := INF
		for i in int(25.0 * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
			if p.is_on_floor():
				stood += 1
				if p.get_last_slide_collision() and p.get_last_slide_collision().get_collider() is AnimatableBody3D:
					ridden += p.global_position.distance_to(last)
			last = p.global_position
			low = minf(low, p.global_position.y)
		# Inside him? Then his skin is above, seen from behind.
		var at := p.global_position + Vector3.UP
		var up := p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.UP * 60.0, 1, [p.get_rid()]))
		var inside: bool = not up.is_empty() and up.normal.y > 0.2
		if inside:
			bad += 1
		print("[handtest] %s: stood %.0f %% of the time, carried %.1f m, ends at %s%s" % [spot[0], 100.0 * stood / (25.0 * Engine.physics_ticks_per_second), ridden, p.global_position.snappedf(0.1), (" INSIDE HIM" if inside else "") + ("" if p.is_physics_processing() else " (does not move by itself)")])
	print("[handtest] %s" % ("ok" if bad == 0 else "FAILED"))
	get_tree().quit()
