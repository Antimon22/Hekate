extends Node
## --bridgetest (with --world=monster): walk over every bridge from the stairs'
## landings to the houses and back, then up two stairs while measuring how evenly
## the camera rises. --rough switches the smoothing off for comparison.

func _ready() -> void:
	await _wait(3.0)
	var p := FX.player as Player
	if "--rough" in OS.get_cmdline_user_args():
		p.smooth_steps = false
		p.body.position.y = 0.0
	var ok := 0
	var all := 0
	for b: Array in load("res://worlds/monster/chunk_import.gd").BRIDGES:
		for back in [false, true]:
			var a := Vector3(b[0].x, b[2] + 0.2, b[0].y)
			var c := Vector3(b[1].x, b[2] + 0.6, b[1].y)
			if back:
				var t := a
				a = c
				c = t
			var left := await _walk(p, a, c, 2.5)
			all += 1
			if left < 0.8:
				ok += 1
			else:
				print("[bridge] stuck %s -> %s, %.1f m left at %s" % [a, c, left, p.global_position])
	print("[bridge] %d of %d walked" % [ok, all])
	for s: Array in [[Vector3(-47.2, 7.9, -9.6), Vector3(-41.0, 12.0, -10.6)], [Vector3(-31.0, 22.6, -9.4), Vector3(-24.5, 32.0, -8.3)], [Vector3(-24.0, 32.1, -8.4), Vector3(-31.0, 22.6, -9.4)]]:
		_heights.clear()
		_measure = true
		var left := await _walk(p, s[0], s[1], 2.6)
		_measure = false
		var worst := 0.0
		var sum := 0.0
		var n := 0
		for i in range(12, _heights.size()):
			var v: float = _heights[i]
			worst = maxf(worst, absf(v))
			sum += absf(v - _heights[i - 1])
			n += 1
		print("[bridge] stairs %s: %.1f m left, fastest rise %.1f m/s, mean change of it per frame %.2f m/s" % [s[0], left, worst, sum / maxi(n, 1)])
	get_tree().quit()


var _heights: Array[float] = []
var _measure := false
var _last := 0.0


func _process(delta: float) -> void:
	var y := (FX.player as Player).rig.global_position.y
	if _measure:
		_heights.append((y - _last) / delta)
	_last = y


func _walk(p: Player, from: Vector3, to: Vector3, time: float) -> float:
	p.global_position = from
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	p.rig.yaw = atan2(-(to - from).x, -(to - from).z)
	await _wait(0.4)
	Input.action_press("move_forward")
	var best := 1e9
	var t := 0.0
	while t < time and best > 0.5:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if _measure and "--trace" in OS.get_cmdline_user_args():
			print("[trace] %.2f y %.2f lift %.2f floor %s cam %.2f" % [t, p.global_position.y, p._lift, p.is_on_floor(), p.rig.global_position.y])
		best = minf(best, Vector2(p.global_position.x - to.x, p.global_position.z - to.z).length())
	Input.action_release("move_forward")
	return best


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
