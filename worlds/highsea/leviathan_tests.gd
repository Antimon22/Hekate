extends Node
## --levshots=<dir> (with --world=highsea): the leviathan's four ways of
## coming, pictures from the boat and from above; then quit.
## With --levfilm as well: plays beside, circle and humps in full, the camera
## turning after it from the boat (for --write-movie).

var dir := ""
var _cam: Camera3D


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _run() -> void:
	DebugOverlay.visible = false
	var world := get_parent()
	var lev: Node3D = world.leviathan
	await get_tree().create_timer(7.0).timeout
	_cam = Camera3D.new()
	_cam.fov = 65.0
	_cam.far = 4000.0
	world.add_child(_cam)
	if "--levnew" in OS.get_cmdline_user_args():
		await _new_ways(world, lev)
		get_tree().quit()
		return
	if "--levrise" in OS.get_cmdline_user_args():
		_cam.make_current()
		_cam.fov = 75.0
		world._next_visit = 4
		world.send_leviathan()
		lev.progress = 0.12
		var from := 0
		while lev.active and lev.progress < 0.97:
			await get_tree().process_frame
			_cam.global_position = world.boat.point(Vector3(-0.4, 1.75, 0.6))
			var head: Vector3 = lev._body(2.5)
			_cam.look_at(Vector3(head.x, clampf(head.y, 1.0, 7.0), head.z) + (world.boat.global_position - head) * 0.1)
			if "--levstills" in OS.get_cmdline_user_args() and lev.progress > [0.25, 0.4, 0.57, 0.62, 0.72, 0.9, 9.0][from]:
				if from == 3: # from outside
					_cam.global_position = world.boat.global_position + Vector3(0, 4, 0) + lev._side * 8.0 * signf(lev._offset) + lev._dir * 19.0
					_cam.look_at(world.boat.global_position + lev._side * 8.0 * signf(lev._offset) + Vector3(0, 2.5, 0))
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s/rise_%d.jpg" % [dir, from], 0.95)
				from += 1
		get_tree().quit()
		return
	if "--levskin" in OS.get_cmdline_user_args():
		await _skin(world, lev)
		get_tree().quit()
		return
	if "--levfilm" in OS.get_cmdline_user_args():
		await _film(world, lev)
		get_tree().quit()
		return
	var names := ["under", "beside", "circle", "humps"]
	for how in 4:
		lev.active = false
		var side := 9.5 if how == 1 else (14.0 if how == 3 else 0.0)
		world._leviathan_pass(world.boat.global_rotation.y, side, how)
		for k in 4:
			var total: float = lev._total()
			var u: float = 110.0 + [0.0, 14.0, 28.0, 42.0][k]
			if how == 2:
				u = 110.0 + [30.0, 75.0, 130.0, 190.0][k]
			lev.progress = u / total
			await get_tree().create_timer(0.7).timeout
			var b: Vector3 = world.boat.global_position
			var s: Vector3 = lev._side
			if k % 2 == 0: # standing in the boat
				_cam.global_position = b + Vector3(0, 2.2, 0) - s * 0.3
				_cam.look_at(lev._body(13.0) + Vector3(0, 0.5, 0))
			else: # from the air
				_cam.global_position = b - s * 20.0 - lev._dir * 12.0 + Vector3(0, 22, 0)
				_cam.look_at(b + s * 4.0)
			_cam.make_current()
			await get_tree().create_timer(0.3).timeout
			var p: Vector3 = lev._body(16.0)
			print("[leviathan] %s %d nose-u %.0f back %.2f m over the water, %.1f m from the boat" % [names[how], k, lev.progress * total,
				p.y + lev.CREST - lev.Waves.height(p.x, p.z, lev.wave_time, lev.storm), Vector2(p.x - b.x, p.z - b.z).length()])
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s/%s_%d.jpg" % [dir, names[how], k])
	get_tree().quit()


func _film(world: Node, lev: Node3D) -> void:
	_cam.fov = 70.0
	_cam.make_current()
	for cut: Array in [[1, 9.5, 72.0, 172.0, false], [2, 0.0, 85.0, 205.0, true], [2, 0.0, 205.0, 265.0, false], [3, 14.0, 80.0, 175.0, false]]:
		lev.active = false
		world._leviathan_pass(world.boat.global_rotation.y, cut[1], cut[0])
		var total: float = lev._total()
		lev.progress = cut[2] / total
		var look := Vector3.ZERO
		while lev.progress * total < cut[3]:
			await get_tree().process_frame
			var b: Vector3 = world.boat.global_position
			var want: Vector3 = lev._body(14.0)
			look = want if look == Vector3.ZERO else look.lerp(want, 0.06)
			if cut[4]: # from the air
				_cam.global_position = b + Vector3(0, 30, 0) - lev._side * 14.0
				_cam.look_at(b)
			else:
				_cam.global_position = world.boat.point(Vector3(0.0, 1.75, 0.4))
				_cam.look_at(Vector3(look.x, maxf(look.y, -1.5) + 0.6, look.z))


## --levskin: the skin from close by, lifted out of the water.
func _skin(world: Node, lev: Node3D) -> void:
	_cam.make_current()
	world._leviathan_pass(world.boat.global_rotation.y, 9.5, 1)
	lev.process_mode = Node.PROCESS_MODE_DISABLED
	lev.progress = 135.0 / lev._total()
	lev._process(0.001)
	lev.global_position.y += 6.0
	for shot: Array in [["kopf", 4.0, 7.5, 1.5], ["flanke", 18.0, 7.0, 2.0], ["nah", 17.0, 3.4, 1.2], ["ganz", 24.0, 27.0, 6.0]]:
		var p: Vector3 = lev._body(shot[1]) + Vector3(0, 6.0, 0)
		for sgn in [1.0]:
			_cam.global_position = p - lev._side * shot[2] * sgn + Vector3(0, shot[3], 0) + lev._dir * shot[2] * 0.35
			_cam.look_at(p + Vector3(0, 0.3, 0))
			await get_tree().create_timer(0.4).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/skin_%s.jpg" % [dir, shot[0]], 0.95)


## --levnew: the ways that follow WAYS and the roar, at their best moments.
## Stills at the given seconds; with --levfilm2 the whole thing runs through.
func _new_ways(world: Node, lev: Node3D) -> void:
	_cam.make_current()
	_cam.fov = 75.0
	var film := "--levfilm2" in OS.get_cmdline_user_args()
	# way, start, end, [second, seen from outside?]
	for c: Array in [[4, 5.0, 22.0, [13.8, true], [14.3, false], [15.2, true]], [5, 10.0, 25.0, [14.5, false], [20.6, false], [20.9, true]],
			[6, 8.2, 20.0, [10.2, true], [11.5, false], [12.6, true]], [7, 11.0, 19.0, [14.2, false], [15.35, true], [15.8, false]],
			[8, 16.0, 26.5, [22.4, false], [23.15, true], [23.6, false]], [9, 9.0, 25.0, [13.0, false], [17.0, false], [19.0, true]]]:
		lev.active = false
		world._next_visit = c[0]
		world.send_leviathan()
		var total: float = lev._total()
		lev.progress = c[1] / total
		lev._was.clear()
		var k := 3
		var max_roll := 0.0
		var nearest := 99.0
		while lev.progress * total < c[2]:
			await get_tree().process_frame
			var b: Vector3 = world.boat.global_position
			max_roll = maxf(max_roll, absf(world.boat.rotation.z))
			for d in range(0, 48, 2): # how close the body's middle comes to the hull
				var q: Vector3 = world.boat.to_local(lev._body(d))
				var gap := Vector3(maxf(absf(q.x) - 1.05, 0.0), maxf(absf(q.y - 0.3) - 0.6, 0.0), maxf(absf(q.z) - 3.2, 0.0)).length()
				nearest = minf(nearest, gap)
			var now: float = lev.progress * total
			var still: bool = not film and k < c.size() and now > c[k][0]
			var outside: bool = (still and c[k][1]) or (film and (c[0] == 6 and now > 9.0 and now < 13.4 or c[0] == 7 and now > 14.0 and now < 16.6))
			if outside:
				var along: Vector3 = world.boat.global_basis.z
				var w: Vector3 = lev._dir if c[0] in [6, 7] else lev._side * signf(lev._offset)
				_cam.global_position = b + along * 21.0 - w * (7.0 if c[0] == 7 else 3.0) + Vector3(0, 5.5, 0)
				_cam.look_at(b + (lev._body(6.0) - b) * 0.4 + Vector3(0, 1.5, 0))
			else:
				_cam.global_position = world.boat.point(Vector3(0.0, 1.8, 0.8))
				var d := 40.0 if c[0] == 8 and now > 19.0 else (14.0 if c[0] == 6 and now > 11.6 else 3.0)
				var to: Vector3 = lev._body(d)
				to.y = maxf(to.y, -0.5)
				_cam.look_at(to)
				_cam.global_position += Vector3(sin(now * 31.0), sin(now * 23.7), 0) * world.player.rig._shake * 0.05
			if still:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s/neu_%d_%d.jpg" % [dir, c[0], k - 3], 0.93)
				k += 1
		print("[leviathan] way %d: boat rolled %.1f deg, body's middle %.2f m from the hull, did %s" % [c[0], rad_to_deg(max_roll), nearest, lev._done.keys()])
	# By chance: every way once before any comes again, never twice running.
	var order: Array[int] = []
	for i in 30:
		lev.active = false
		world.send_leviathan()
		order.append(lev.mode)
	lev.active = false
	print("[leviathan] thirty times by chance: ", order)
	if "--levstorm" in OS.get_cmdline_user_args():
		world.toggle_storm()
		await get_tree().create_timer(22.0).timeout
		for c: Array in [[4, 14.1], [6, 12.0], [5, 20.6]]:
			lev.active = false
			world._next_visit = c[0]
			world.send_leviathan()
			lev.progress = (c[1] - 1.0) / lev._total()
			while lev.progress * lev._total() < c[1]:
				await get_tree().process_frame
				_cam.global_position = world.boat.point(Vector3(0.0, 1.8, 0.8))
				_cam.look_at(lev._body(5.0))
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/sturm_%d.jpg" % [dir, c[0]], 0.93)
