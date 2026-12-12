extends Node
## --lobbyshots=<dir>: screenshots of the lobby from a few fixed cameras,
## then the player walks down the spiral stair and back up (printed), quit.

var dir := ""
const VIEWS := [
	["1_start", Vector3(0.0, 1.7, 8.0), Vector3(0.0, 0.5, -13.0)],
	["2_hole", Vector3(3.0, 3.5, 9.5), Vector3(0.0, -4.0, 0.0)],
	["3_arches", Vector3(-5.0, 1.7, 4.0), Vector3(-16.0, 4.0, -6.0)],
	["4_overview", Vector3(0.0, 22.0, 28.0), Vector3(0.0, -2.0, 0.0)],
	["5_lower_stair", Vector3(9.0, -4.3, 6.0), Vector3(0.0, -3.0, 0.0)],
	["6_lower_arches", Vector3(-4.0, -4.4, -6.0), Vector3(-17.0, -3.5, -2.0)],
	["7_floor", Vector3(2.0, 1.2, 10.5), Vector3(4.0, 0.0, 14.5)],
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
		cam.look_at_from_position(v[1], v[2])
		cam.make_current()
		await _wait(1.0)
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, v[0]])
		print("[lobbyshots] %s" % v[0])
	cam.queue_free()
	p.process_mode = Node.PROCESS_MODE_INHERIT
	# Walk the stair: start on the landing, steer along the spiral.
	var lobby := get_tree().current_scene
	var a0: float = lobby.STAIR_START
	p.global_position = Vector3(sin(a0), 0.0, -cos(a0)) * 3.7 + Vector3.UP * 0.1
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	await _wait(0.5)
	print("[stair] down from %s" % p.global_position)
	await _walk(p, 1.0, 16.0)
	print("[stair] at the bottom: %s" % p.global_position)
	await _walk(p, -1.0, 16.0)
	print("[stair] back up: %s" % p.global_position)
	get_tree().quit()


## Walk along the spiral (way = 1 down, -1 up) at radius ~3.7 for t seconds.
func _walk(p: Player, way: float, t: float) -> void:
	Input.action_press("move_forward")
	var end := Time.get_ticks_msec() + int(t * 1000.0)
	var last := 0
	while Time.get_ticks_msec() < end:
		var pos := p.global_position
		var a := atan2(pos.x, -pos.z)
		var r := Vector2(pos.x, pos.z).length()
		var tangent := Vector3(cos(a), 0.0, sin(a)) * way
		var radial := Vector3(sin(a), 0.0, -cos(a))
		var want := (tangent - radial * (r - 3.7) * 0.8).normalized()
		p.rig.yaw = atan2(-want.x, -want.z)
		if Time.get_ticks_msec() - last > 2000:
			last = Time.get_ticks_msec()
			print("[stair]   y %.2f  r %.2f" % [pos.y, r])
		await get_tree().physics_frame
	Input.action_release("move_forward")
	await _wait(0.5)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
