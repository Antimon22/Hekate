extends Node
## --lobbyshots=<dir>: screenshots of the lobby from a few fixed cameras
## (floor close-up, arches, overview), then quit.

var dir := ""
const VIEWS := [
	["1_start", Vector3(0.0, 1.7, 4.0), Vector3(0.0, 1.6, -9.0)],
	["2_floor", Vector3(2.0, 1.2, 6.5), Vector3(4.0, 0.0, 9.5)],
	["3_arches", Vector3(-3.0, 1.7, 2.0), Vector3(-10.0, 3.5, -5.0)],
	["4_overview", Vector3(0.0, 13.0, 15.0), Vector3(0.0, 0.0, 0.0)],
	["5_wall", Vector3(6.0, 1.6, -3.0), Vector3(10.5, 1.0, -6.5)],
]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	var cam := Camera3D.new()
	cam.fov = 70.0
	get_tree().current_scene.add_child(cam)
	cam.make_current()
	FX.player.process_mode = Node.PROCESS_MODE_DISABLED
	await _wait(3.0)
	for v in VIEWS:
		cam.look_at_from_position(v[1], v[2])
		cam.make_current()
		await _wait(1.0)
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, v[0]])
		print("[lobbyshots] %s" % v[0])
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
