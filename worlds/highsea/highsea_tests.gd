extends Node
## --highseashots=<dir> (with --world=highsea): screenshots in calm weather
## (arrival, the boat from outside), then F1: the storm building and at its
## height, first person and from outside; then quit.

var dir := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _shot(label: String) -> void:
	var world := get_parent()
	var p := FX.player as Player
	print("[highsea] %s player %s floor %s storm %.2f boat %s" % [label, p.global_position, p.is_on_floor(),
		world.weather.storm, world.boat.global_rotation_degrees])
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run() -> void:
	DebugOverlay.visible = false
	var world := get_parent()
	var p := FX.player as Player
	var rig := p.rig
	await _wait(3.0)
	await _shot("c1_arrive")
	rig.yaw += PI
	await _wait(0.4)
	await _shot("c2_door")
	await _wait(5.5)
	rig.set_view(rig.Mode.THIRD, world.boat.global_rotation.y + PI * 0.8, -0.45)
	await _wait(1.0)
	await _shot("c3_boat")
	rig.set_view(rig.Mode.THIRD, world.boat.global_rotation.y - PI * 0.5, -0.1)
	await _wait(1.0)
	await _shot("c4_side")
	rig.set_view(rig.Mode.FIRST, world.boat.global_rotation.y + 1.2, -0.05)
	await _wait(0.6)
	await _shot("c5_sea")
	# Into the water: over the side, and from above the boat.
	p.global_position = world.boat.point(Vector3(0.75, 0.15, 0.6))
	p.reset_physics_interpolation()
	rig.set_view(rig.Mode.FIRST, world.boat.global_rotation.y - PI * 0.5, -0.9)
	await _wait(1.2)
	await _shot("c6_down_side")
	rig.set_view(rig.Mode.FIRST, world.boat.global_rotation.y - PI * 0.5 + 0.4, -0.45)
	await _wait(0.6)
	await _shot("c7_down_far")
	rig.set_view(rig.Mode.THIRD, world.boat.global_rotation.y - PI * 0.3, -1.0)
	await _wait(1.2)
	await _shot("c8_down_third")
	# Something huge passes below.
	world._leviathan_pass(world._beam_on() + 0.3, 0.0)
	world.leviathan.progress = 0.36
	await _wait(1.5)
	await _shot("l1_coming")
	world.leviathan.progress = 0.47
	rig.set_view(rig.Mode.FIRST, world.boat.global_rotation.y - PI * 0.5, -0.9)
	await _wait(0.8)
	await _shot("l2_under_side")
	rig.set_view(rig.Mode.THIRD, world.boat.global_rotation.y - PI * 0.3, -1.0)
	await _wait(1.0)
	await _shot("l3_under_third")
	print("[highsea] leviathan groan ", world.weather.audio.groan, " fright ", world.life.fright)
	world.leviathan.progress = 0.995
	await _wait(0.5)
	world.toggle_storm()
	await _wait(8.0)
	await _shot("s1_building")
	await _wait(10.0)
	await _shot("s2_storm_first")
	rig.set_view(rig.Mode.THIRD, world.boat.global_rotation.y + PI * 0.7, -0.3)
	await _wait(2.0)
	await _shot("s3_storm_boat")
	await _wait(1.5)
	await _shot("s4_storm_boat_b")
	rig.set_view(rig.Mode.FIRST, world.boat.global_rotation.y - PI * 0.5, 0.05)
	await _wait(2.0)
	await _shot("s5_storm_waves")
	await _wait(3.0)
	await _shot("s6_storm_later")
	get_tree().quit()
