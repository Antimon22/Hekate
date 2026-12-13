extends Node
## --lobbyshots=<dir> (with --world=lobby): screenshots of the lobby on the
## tower in Shadow from a few fixed cameras (in the tower's own space),
## then the player walks from the start straight at the shaft (through the
## middle of an arch) and must be stopped at the rim (printed), quit.

var dir := ""
var lobby: Node3D ## the tower_lobby node: its space is the tower's
const VIEWS := [
	["1_start", Vector3(0.0, 1.7, 14.5), Vector3(0.0, 0.0, -13.0)],
	["2_into_hole", Vector3(0.0, 2.2, 11.0), Vector3(0.0, -10.0, 2.0)],
	["3_across", Vector3(-11.0, 1.7, 3.0), Vector3(6.0, -5.0, -2.0)],
	["4_overview", Vector3(0.0, 14.0, 52.0), Vector3(0.0, -16.0, 0.0)],
	["5_above", Vector3(0.0, 20.0, 0.5), Vector3(0.0, -40.0, 0.0)],
	["6_doors", Vector3(4.0, 1.7, 11.0), Vector3(-14.0, 1.5, -3.0)],
	["7_facade", Vector3(20.0, -8.0, -34.0), Vector3(0.0, -24.0, 0.0)],
	["8_roof_up", Vector3(0.0, 1.7, 13.0), Vector3(0.0, 14.0, -2.0)],
	["9_roof_top", Vector3(0.0, 34.0, 26.0), Vector3(0.0, 8.0, 0.0)],
	["10_orb", Vector3(0.0, 4.5, 9.0), Vector3(0.0, 6.2, 0.0)],
	["11_orb_far", Vector3(-6.0, 1.7, 13.5), Vector3(0.0, 6.2, 0.0)],
	["12_turrets", Vector3(45.0, 22.0, -40.0), Vector3(0.0, 0.0, 0.0)],
	["13_twin", Vector3(-55.0, -20.0, 30.0), Vector3(0.0, -55.0, 40.0)],
	["14_whole", Vector3(150.0, -40.0, 120.0), Vector3(0.0, -62.0, 25.0)],
	["15_from_rim", Vector3(0.0, 1.7, 15.5), Vector3(0.0, -40.0, 50.0)],
	["16_gargoyle", Vector3(30.0, -18.0, -6.0), Vector3(17.0, -24.0, -7.0)],
]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	var p := FX.player as Player
	var cam := Camera3D.new()
	cam.fov = 70.0
	get_tree().current_scene.add_child(cam)
	cam.make_current()
	p.process_mode = Node.PROCESS_MODE_DISABLED
	await _wait(3.0)
	for v in VIEWS:
		cam.look_at_from_position(lobby.to_global(v[1]), lobby.to_global(v[2]))
		cam.make_current()
		await _wait(1.0)
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, v[0]])
		print("[lobbyshots] %s" % v[0])
	cam.queue_free()
	p.process_mode = Node.PROCESS_MODE_INHERIT
	# Run at the shaft: the rim must hold.
	p.global_position = lobby.to_global(Vector3(0.0, 0.05, 14.5))
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	p.rig.yaw = lobby.global_rotation.y
	await _wait(0.5)
	Input.action_press("move_forward")
	await _wait(4.0)
	Input.action_release("move_forward")
	await _wait(0.5)
	var pos := lobby.to_local(p.global_position)
	print("[rim] after running at the shaft: r %.2f  y %.2f  (%s)" % [Vector2(pos.x, pos.z).length(), pos.y,
		"held" if pos.y > -0.5 else "FELL"])
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
