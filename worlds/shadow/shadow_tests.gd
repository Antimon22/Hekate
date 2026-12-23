extends Node
## Shadow's test automation (added by shadow.gd), driven by command-line user
## args (after `--`); start straight in Shadow with --world=shadow:
##   --shots=<dir>   render fixed camera views to PNGs, then quit
##   --selftest      simulate movement + jump and print measurements, then quit
##   --meteor=<dir>  launch the F1 meteor and screenshot its fall and impact
##   --beetles=<dir> pour the F2 beetle swarm and screenshot the drop, scatter and fly-off
##   --hands=<dir>   press F3 (look at hands) and screenshot the lift and the turn
##   --lake=<dir>    stand on the lake shore and screenshot the mirrored moon and stars
##   --crows=<dir>   screenshot the crows on their rock, scare them and follow one to its new perch
##   --crowspawn=<dir> press F4 and screenshot the new crow taking off from in front of the player
##   --bird=<dir>    press 1 (fly as a bird), fly with the circling crows, screenshot, land again
##   --birdland=<dir> as a bird, sink onto the first outcrop, look at the crows landing, take off again
##   --transform=<dir> press 1 and film the player bursting into crows from a camera beside them
##   --mountains=<dir> screenshot the first view and the mountain range behind-left of it
##   --fireflies=<dir> spawn firefly groups in front of the player and screenshot their blinking
##   --willow=<dir>  look at the willow on the start hill and screenshot its strands in the wind, a gust and a meteor blast
##   --trees=<dir>   look at the island trees in the east from the start and up close, in wind and a meteor blast
##   --signposts=<dir> walk up to the first signposts at the footpath and screenshot them
##   --haze=<dir>    the far hills and mountains against the field: from the grass round the compass, from the tower and flying
##   --walk=<dir>    walk out of the field onto the hills and round the tower on the mountain; the ground must hold
##   --tower=<dir>   the stone tower on the mountain: from the start, from its top over the field; a bird lands on it
##   --climb=<dir>   climb a mountain on foot, up its open slope: --climbto=tower (default, the tower's level top), chain (the highest of the chain), peak (the high peak), rim (no hill edge over the field; seconds); peak is long, so --climbpart=1/3, 2/3, 3/3 side by side). Headless with --fixed-fps 60 it must pass; with a window it takes pictures of the slopes
##   --way=<dir>     walk the way up: from the gate at the mountain's foot through the tunnel, the hall, the second tower's stair, the bridge and the ramp to the lobby; every step must hold (headless: add --fixed-fps 60, and --waypart=1/6 .. 6/6 side by side to be done in a minute; with a window it takes pictures)
## Without these args this node does nothing.

var _args := {}
static var _ran := false # tests run on the first visit only


func _ready() -> void:
	if _ran:
		return
	_ran = true
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if _args.has("shots") or _args.has("listen") or _args.has("meteor") or _args.has("stars") or _args.has("beetles") or _args.has("hands") or _args.has("lake") or _args.has("crows") or _args.has("mountains") or _args.has("fireflies") or _args.has("willow") or _args.has("trees") or _args.has("signposts") or _args.has("tower") or _args.has("haze") or _args.has("walk") or _args.has("way") or _args.has("climb"):
		# Automated runs must not disturb whoever is at the desk: no focus
		# stealing, window parked off-screen (start with --position too, so
		# it never flashes up), and screenshots stay silent.
		var w := get_window()
		w.mode = Window.MODE_WINDOWED # the game starts maximized; tests stay 1920x1080
		w.size = Vector2i(1920, 1080)
		w.unfocusable = true
		w.position = Vector2i(30000, 30000)
		if _args.has("shots") or _args.has("lake") or _args.has("mountains") or _args.has("willow") or _args.has("trees") or _args.has("signposts") or _args.has("tower") or _args.has("haze") or _args.has("walk") or _args.has("way") or _args.has("climb"):
			AudioServer.set_bus_mute(0, true)
	if _args.has("shots"):
		_run_shots.call_deferred(_args["shots"])
	elif _args.has("selftest"):
		_run_selftest.call_deferred()
	elif _args.has("meteor"):
		_run_meteor.call_deferred(_args["meteor"])
	elif _args.has("beetles"):
		_run_beetles.call_deferred(_args["beetles"])
	elif _args.has("lake"):
		_run_lake.call_deferred(_args["lake"])
	elif _args.has("hands"):
		_run_hands.call_deferred(_args["hands"])
	elif _args.has("stars"):
		_run_stars.call_deferred(_args["stars"])
	elif _args.has("rocks"):
		_run_rocks.call_deferred(_args["rocks"])
	elif _args.has("listen"):
		_run_listen.call_deferred(_args["listen"])
	elif _args.has("fireflies"):
		_run_fireflies.call_deferred(_args["fireflies"])
	elif _args.has("signposts"):
		_run_signposts.call_deferred(_args["signposts"])
	elif _args.has("trees"):
		_run_trees.call_deferred(_args["trees"])
	elif _args.has("willow"):
		_run_willow.call_deferred(_args["willow"])
	elif _args.has("mountains"):
		_run_mountains.call_deferred(_args["mountains"])
	elif _args.has("transform"):
		_run_transform.call_deferred(_args["transform"])
	elif _args.has("climb"):
		_run_climb.call_deferred(_args["climb"], _args.get("climbto", "tower"))
	elif _args.has("walk"):
		_run_walk.call_deferred(_args["walk"])
	elif _args.has("haze"):
		_run_haze.call_deferred(_args["haze"])
	elif _args.has("tower"):
		_run_tower.call_deferred(_args["tower"])
	elif _args.has("way"):
		_run_way.call_deferred(_args["way"])
	elif _args.has("birdland"):
		_run_birdland.call_deferred(_args["birdland"])
	elif _args.has("bird"):
		_run_bird.call_deferred(_args["bird"])
	elif _args.has("pathmap"):
		_run_pathmap.call_deferred(_args["pathmap"])
	elif _args.has("crowspawn"):
		_run_crowspawn.call_deferred(_args["crowspawn"])
	elif _args.has("crows"):
		_run_crows.call_deferred(_args["crows"])


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _physics_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


# CPU copies of noise.gdshaderinc (fx_hash12 / fx_vnoise2 / fx_fbm2, 3 octaves).
func _hash12(p: Vector2) -> float:
	var p3 := Vector3(p.x, p.y, p.x) * 0.1031
	p3 = Vector3(fposmod(p3.x, 1.0), fposmod(p3.y, 1.0), fposmod(p3.z, 1.0))
	var d := p3.dot(Vector3(p3.y, p3.z, p3.x) + Vector3.ONE * 33.33)
	p3 += Vector3.ONE * d
	return fposmod((p3.x + p3.y) * p3.z, 1.0)


func _vnoise2(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	var u := f * f * (Vector2.ONE * 3.0 - 2.0 * f)
	return lerpf(lerpf(_hash12(i), _hash12(i + Vector2(1, 0)), u.x),
		lerpf(_hash12(i + Vector2(0, 1)), _hash12(i + Vector2(1, 1)), u.x), u.y)


func _fbm2(p: Vector2) -> float:
	var s := 0.0
	var a := 0.5
	for i in 3:
		s += a * _vnoise2(p)
		p = p * 2.03 + Vector2(17.1, 9.7)
		a *= 0.5
	return s


## Close-up of one plant of each flower species, side by side, with its own camera.
func _macro(dir: String, spot: Vector2, terrain: Terrain) -> void:
	var scene := get_tree().current_scene
	var cam := Camera3D.new()
	cam.fov = 50.0
	scene.add_child(cam)
	var nodes := []
	var names := ["Daisies", "Yarrow", "Harebells", "Buttercups"]
	for k in names.size():
		var layer := scene.get_node(names[k]) as PlantField
		var mat := ((layer.get_child(0) as GeometryInstance3D).material_override as ShaderMaterial).duplicate() as ShaderMaterial
		mat.set_shader_parameter("force_show", true)
		var mi := MeshInstance3D.new()
		mi.mesh = layer._build_mesh({"detail": 1})
		mi.material_override = mat
		mi.extra_cull_margin = 200.0 # the shader moves it onto the terrain
		var sp: float = mat.get_shader_parameter("spacing")
		# Put the grid slot so the jittered plant lands roughly on a row in front of the camera.
		var p := spot + Vector2(-0.9 + k * 0.6, 0.0)
		mi.position = Vector3((floor(p.x / sp) + 0.5) * sp, 0.0, (floor(p.y / sp) + 0.5) * sp)
		scene.add_child(mi)
		nodes.append(mi)
	var gy := terrain.get_height(spot.x, spot.y)
	for view in [["17_macro", Vector3(0.0, 1.05, 1.5), Vector3(0.0, 0.75, 0.0)],
			["17_macro_top", Vector3(0.3, 1.5, 0.9), Vector3(0.0, 0.8, 0.0)]]:
		var eye: Vector3 = view[1]
		var at: Vector3 = view[2]
		cam.global_position = Vector3(spot.x + eye.x, gy + eye.y, spot.y + eye.z)
		cam.look_at(Vector3(spot.x + at.x, gy + at.y, spot.y + at.z))
		cam.make_current()
		await _frames(30)
		_shot(dir, view[0])
	# Harebell close-ups (force_show puts the plant exactly on its slot, at full height).
	var hb := (nodes[2] as Node3D).position
	var hgy := terrain.get_height(hb.x, hb.z)
	for view in [["18_harebell", Vector3(0.42, 0.8, 0.3), Vector3(0.03, 0.74, 0.0)],
			["18_harebell_low", Vector3(0.36, 0.58, -0.26), Vector3(0.03, 0.76, 0.0)]]:
		var eye: Vector3 = view[1]
		var at: Vector3 = view[2]
		cam.global_position = Vector3(hb.x + eye.x, hgy + eye.y, hb.z + eye.z)
		cam.look_at(Vector3(hb.x + at.x, hgy + at.y, hb.z + at.z))
		await _frames(20)
		_shot(dir, view[0])
	# Ground layer: low, looking down into the grass base (real field, not forced).
	for n in nodes:
		n.visible = false
	var gp := Vector3(spot.x + 6.0, 0.0, spot.y + 4.0)
	var g_h := terrain.get_height(gp.x, gp.z)
	cam.global_position = Vector3(gp.x, g_h + 0.55, gp.z)
	cam.look_at(Vector3(gp.x + 0.9, g_h, gp.z + 0.3))
	await _frames(20)
	_shot(dir, "19_ground")
	for n in nodes:
		n.queue_free()
	cam.queue_free()
	_rig().get_node("Pitch/SpringArm/Camera").make_current()


func _rig() -> Node:
	return FX.player.get_node("CameraRig") if is_instance_valid(FX.player) else null


func _run_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	await _frames(120) # let shaders compile, noise textures generate, fog settle
	var rig := _rig()
	# GPU cost while looking across the field toward the moon.
	var gpu_ms := 0.0
	var cpu_ms := 0.0
	for i in 60:
		await get_tree().process_frame
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
	print("PERF gpu=%.2f ms  render_cpu=%.2f ms  draw_calls=%d  primitives=%d" % [gpu_ms / 60.0, cpu_ms / 60.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	var md := FX.moon_dir()
	var moon_yaw := atan2(-md.x, -md.z) # (the first view may look off to one side of it)
	var views := [
		["01_third_moon", 0, moon_yaw, -0.12],
		["02_third_moon_up", 0, moon_yaw, 0.30],
		["03_first_moon", 1, moon_yaw, 0.05],
		["04_third_away", 0, moon_yaw + PI, -0.2],
		["05_third_side", 0, moon_yaw + PI * 0.5, -0.1],
		["05b_first_lake", 1, moon_yaw - PI * 0.42, -0.04],
		["05c_third_lake", 0, moon_yaw - PI * 0.42, -0.12],
	]
	for v in views:
		rig.set_view(v[1], v[2], v[3])
		await _frames(30)
		_shot(dir, v[0])
	await _path_shots(dir, rig)

	# Action shots: run sideways across the camera, sprint, jump.
	rig.set_view(0, moon_yaw + PI * 0.5, -0.15)
	Input.action_press("move_right")
	await _frames(50)
	_shot(dir, "06_run")
	Input.action_press("sprint")
	await _frames(50)
	_shot(dir, "07_sprint")
	Input.action_press("jump")
	await _frames(14)
	_shot(dir, "08_jump")
	Input.action_release("jump")
	await _frames(22)
	_shot(dir, "09_fall")
	for a in ["move_right", "sprint"]:
		Input.action_release(a)
	await _frames(70)
	_shot(dir, "10_idle_after")
	# Trail left by the run: look back along it from above (one of these faces it).
	for t in [["21_trail_a", moon_yaw], ["21_trail_b", moon_yaw + PI]]:
		rig.set_view(0, t[1], -0.75)
		await _frames(20)
		_shot(dir, t[0])
	FX.trail.debug_save(dir.path_join("21_trail_map.png"))
	Input.action_press("crouch")
	await _frames(40)
	_shot(dir, "11_crouch_idle")
	Input.action_press("move_right")
	await _frames(60)
	_shot(dir, "12_crouch_sneak")
	Input.action_release("move_right")
	Input.action_release("crouch")
	# Wind: same view, calm vs strong (dynamic drift paused for the comparison).
	await _frames(30)
	rig.set_view(rig.Mode.THIRD, rig.yaw + PI * 0.5, deg_to_rad(-8.0))
	FX.wind_dynamic = false
	for w in [["13_wind_calm", FX.wind_calm], ["14_wind_strong", FX.wind_storm]]:
		FX.wind_strength = w[1]
		await _frames(45)
		_shot(dir, w[0])
	# Wind waves in motion: same strong-wind view, ~0.4 s apart.
	for k in 3:
		await _frames(24)
		_shot(dir, "20_wave_" + "abc"[k])
	FX.wind_dynamic = true
	# Plants: stand in the strongest flower drift and rush drift near spawn.
	var p: Player = FX.player
	var terrain: Terrain = get_tree().current_scene.get_node("Terrain")
	for spec in [["15_flowers", 17.31], ["16_rushes", 0.0]]:
		var best := Vector2.ZERO
		var best_v := -1.0
		for i in 400:
			var c := Vector2(randf_range(-90, 90), randf_range(-90, 90))
			var v := _fbm2(c * 0.03 + Vector2.ONE * spec[1])
			if v > best_v and terrain.get_normal(c.x, c.y).y > 0.9:
				best_v = v
				best = c
		p.global_position = Vector3(best.x, terrain.get_height(best.x, best.y) + 0.1, best.y)
		p.velocity = Vector3.ZERO
		rig.set_view(rig.Mode.THIRD, rig.yaw, deg_to_rad(-6.0))
		await _frames(40)
		_shot(dir, spec[0])
		rig.set_view(rig.Mode.FIRST, rig.yaw + PI, deg_to_rad(-12.0))
		await _frames(20)
		_shot(dir, spec[0] + "_fp")
		if spec[0] == "15_flowers":
			await _macro(dir, best, terrain)
	# Sample the strength curve over 10 simulated minutes.
	var samples := PackedStringArray()
	var saved_time: float = FX._time
	for i in 40:
		FX._time = i * 15.0
		FX._update_wind(0.0)
		samples.append("%.2f" % FX.wind_strength)
	FX._time = saved_time
	print("WIND every 15s: ", " ".join(samples))
	get_tree().quit()


## The footpath: stand on it some way ahead of the start and look along it
## (north, back south, first person, and from above), then return.
func _path_shots(dir: String, rig) -> void:
	var scene := get_tree().current_scene
	var fp := scene.get_node_or_null("FootPath") as FootPath
	var tr := scene.get_node_or_null("Terrain") as Terrain
	if fp == null or tr == null or fp.points.size() < 200:
		return
	var p := FX.player
	var home: Vector3 = p.global_position
	var pts := fp.points
	var i0 := 0
	for i in pts.size():
		if pts[i].distance_to(Vector2(home.x, home.z)) < pts[i0].distance_to(Vector2(home.x, home.z)):
			i0 = i
	var k := clampi(i0 + 60, 10, pts.size() - 11)
	var along := (pts[k + 10] - pts[k - 10]).normalized()
	var yaw := atan2(-along.x, -along.y)
	p.global_position = Vector3(pts[k].x, tr.get_height(pts[k].x, pts[k].y) + 0.1, pts[k].y)
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	for v in [["22_path_north", 0, yaw, -0.2], ["22_path_south", 0, yaw + PI, -0.2],
			["22_path_first", 1, yaw, -0.05], ["22_path_above", 0, yaw, -0.9]]:
		rig.set_view(v[1], v[2], v[3])
		await _frames(30)
		_shot(dir, v[0])
	p.global_position = home
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	await _frames(20)


## Top-down map of the footpath over the terrain (2 m per pixel): height as
## colour (dark green low, pale high), lake blue, path red, rocks black, start yellow.
## Works headless. Usage: godot --headless --path . -- --world=shadow --pathmap=<file.png>
func _run_pathmap(file: String) -> void:
	await get_tree().process_frame
	var scene := get_tree().current_scene
	var fp := scene.get_node_or_null("FootPath") as FootPath
	var tr := scene.get_node_or_null("Terrain") as Terrain
	var res := 2
	var n := tr.size_m / res
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for iz in n:
		for ix in n:
			var x := ix * res - tr.size_m * 0.5
			var z := iz * res - tr.size_m * 0.5
			var h := tr.get_height(x, z)
			var g := clampf((h + 6.0) / 26.0, 0.0, 1.0)
			var c := Color(0.15, 0.3, 0.1).lerp(Color(0.95, 0.9, 0.7), g)
			if tr.lake_dn(x, z) < 1.0:
				c = Color(0.1, 0.2, 0.45)
			img.set_pixel(ix, iz, c)
	var climb := 0.0
	for i in fp.points.size():
		var q := fp.points[i]
		if i > 0:
			climb += absf(tr.get_height(q.x, q.y) - tr.get_height(fp.points[i - 1].x, fp.points[i - 1].y))
		var px := int((q.x + tr.size_m * 0.5) / res)
		var pz := int((q.y + tr.size_m * 0.5) / res)
		if px >= 0 and pz >= 0 and px < n and pz < n:
			img.set_pixel(px, pz, Color(0.9, 0.1, 0.1))
	var field := scene.get_node_or_null("Rocks") as RockField
	if field:
		for r: Dictionary in field.rocks:
			var rp: Vector3 = r.pos
			var w := maxi(int(r.radius * 2.0 / res), 1)
			img.fill_rect(Rect2i(int((rp.x + tr.size_m * 0.5) / res) - w / 2, int((rp.z + tr.size_m * 0.5) / res) - w / 2, w, w), Color(0.05, 0.05, 0.05))
	var s := FX.player.global_position
	img.fill_rect(Rect2i(int((s.x + tr.size_m * 0.5) / res) - 2, int((s.z + tr.size_m * 0.5) / res) - 2, 5, 5), Color(1, 0.9, 0.1))
	img.save_png(file)
	print("pathmap: ", file, "  length %d m, total climb %.1f m" % [fp.points.size(), climb])
	get_tree().quit()


func _shot(dir: String, label: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := dir.path_join(label + ".png")
	img.save_png(path)
	print("shot: ", path, "  (frame ", Engine.get_frames_drawn(), ")")


func _run_selftest() -> void:
	var p := FX.player
	await _physics_frames(90) # settle on ground
	var report := {}
	report["on_floor_after_spawn"] = p.is_on_floor()
	var y0: float = p.global_position.y

	# Full jump (hold button).
	Input.action_press("jump")
	var max_y := y0
	for i in 90:
		await get_tree().physics_frame
		max_y = maxf(max_y, p.global_position.y)
	Input.action_release("jump")
	report["jump_height_held"] = snappedf(max_y - y0, 0.01)
	await _physics_frames(30)

	# Short hop (tap button).
	y0 = p.global_position.y
	max_y = y0
	Input.action_press("jump")
	await _physics_frames(3)
	Input.action_release("jump")
	for i in 60:
		await get_tree().physics_frame
		max_y = maxf(max_y, p.global_position.y)
	report["jump_height_tap"] = snappedf(max_y - y0, 0.01)
	await _physics_frames(30)

	# Walk and sprint.
	Input.action_press("move_forward")
	await _physics_frames(60)
	report["walk_speed"] = snappedf(Vector2(p.velocity.x, p.velocity.z).length(), 0.01)
	Input.action_press("sprint")
	await _physics_frames(60)
	report["sprint_speed"] = snappedf(Vector2(p.velocity.x, p.velocity.z).length(), 0.01)
	Input.action_release("sprint")
	Input.action_press("crouch")
	await _physics_frames(60)
	report["crouch_speed"] = snappedf(Vector2(p.velocity.x, p.velocity.z).length(), 0.01)
	report["crouch_capsule"] = snappedf((p.get_node("Collision").shape as CapsuleShape3D).height, 0.01)
	Input.action_press("sprint")
	await _physics_frames(20)
	report["crouch_sprint_blocked"] = Vector2(p.velocity.x, p.velocity.z).length() < 2.0
	Input.action_release("sprint")
	Input.action_release("crouch")
	await _physics_frames(10)
	report["stand_capsule"] = snappedf((p.get_node("Collision").shape as CapsuleShape3D).height, 0.01)
	Input.action_release("move_forward")
	await _physics_frames(30)
	report["stopped_speed"] = snappedf(Vector2(p.velocity.x, p.velocity.z).length(), 0.01)
	report["on_floor_end"] = p.is_on_floor()
	report["position_end"] = p.global_position.snappedf(0.01)

	print("SELFTEST ", JSON.stringify(report))
	get_tree().quit()


## Audio check: records the game's own output through a scripted 32 s scene
## (calm, walking, strong wind, sprinting) and prints loudness per second in
## a low band (wind body) and a high band (grass, insects, steps).
## Usage: godot --path . -- --listen=<file.wav>
func _run_listen(path: String) -> void:
	await _frames(90)
	var rec := AudioEffectRecord.new()
	AudioServer.add_bus_effect(0, rec)
	FX.wind_dynamic = false
	FX.wind_strength = FX.wind_calm
	rec.set_recording_active(true)
	var plan := [
		[0.0, "calm, standing"], [6.0, "calm, walking"], [12.0, "wind rising"],
		[18.0, "strong wind, standing"], [24.0, "strong wind, sprinting"], [30.0, "end"]]
	var t := 0.0
	var step := 0
	while t < 32.0:
		if step < plan.size() and t >= plan[step][0]:
			print("LISTEN %4.1fs  %s" % [t, plan[step][1]])
			step += 1
		Input.action_release("move_forward"); Input.action_release("sprint")
		if t >= 6.0 and t < 12.0:
			Input.action_press("move_forward")
		if t >= 24.0 and t < 30.0:
			Input.action_press("move_forward"); Input.action_press("sprint")
		if t >= 12.0 and t < 18.0:
			FX.wind_strength = lerpf(FX.wind_calm, FX.wind_storm, (t - 12.0) / 6.0)
		await get_tree().process_frame
		t += get_process_delta_time()
	Input.action_release("move_forward"); Input.action_release("sprint")
	rec.set_recording_active(false)
	var wav := rec.get_recording()
	wav.save_to_wav(path)
	# Loudness per second: low band (< ~300 Hz) and high band (> ~2 kHz).
	var data := wav.data
	var sr := wav.mix_rate
	var frames := data.size() / 4 if wav.stereo else data.size() / 2
	var ch := 2 if wav.stereo else 1
	var lp := 0.0; var hp_lp := 0.0; var vh_lp := 0.0; var acc_vh := 0.0
	var k_vh := 1.0 - exp(-TAU * 4000.0 / sr)
	var k_lo := 1.0 - exp(-TAU * 300.0 / sr)
	var k_hi := 1.0 - exp(-TAU * 2000.0 / sr)
	var acc_lo := 0.0; var acc_hi := 0.0; var acc := 0.0; var n := 0; var sec := 0
	for i in frames:
		var v := data.decode_s16(i * 2 * ch) / 32768.0
		lp += (v - lp) * k_lo
		hp_lp += (v - hp_lp) * k_hi
		var hi := v - hp_lp
		vh_lp += (v - vh_lp) * k_vh
		var vh := v - vh_lp
		acc += v * v; acc_lo += lp * lp; acc_hi += hi * hi; acc_vh += vh * vh
		n += 1
		if n >= sr:
			print("AUDIO %2ds  total %6.1f  <300Hz %6.1f  >2k %6.1f  >4k %6.1f dB" % [sec,
				linear_to_db(sqrt(acc / n)), linear_to_db(sqrt(acc_lo / n)), linear_to_db(sqrt(acc_hi / n)), linear_to_db(sqrt(acc_vh / n))])
			acc = 0.0; acc_lo = 0.0; acc_hi = 0.0; acc_vh = 0.0; n = 0; sec += 1
	get_tree().quit()

## Usage: godot --path . --windowed --position 30000,30000 -- --meteor=<dir>
func _run_meteor(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	await _frames(120)
	var rig := _rig()
	# Face the lake (the meteor comes in over it and lands beyond it).
	var t_ := get_tree().current_scene.get_node("Terrain") as Terrain
	var pp: Vector3 = FX.player.global_position
	var to_l := t_.lake_center - Vector2(pp.x, pp.z)
	var yaw: float = atan2(-to_l.x, -to_l.y) if t_.lake_enabled else rig.yaw + 0.8
	rig.set_view(1, yaw, 0.02 if t_.lake_enabled else 0.12)
	await _frames(20)
	var m: Meteor = get_tree().current_scene.launch_meteor()
	# Times on the meteor's own clock: fractions of its flight, then seconds after impact.
	var ft: float = m.flight_time
	var marks := [[ft * 0.12, "22_meteor_a_rise"], [ft * 0.4, "22_meteor_b_arc"], [ft * 0.7, "22_meteor_c_down"],
		[ft * 0.82, "22_meteor_c2_shower"], [ft * 0.95, "22_meteor_d_near"], [ft + 0.05, "22_meteor_e_flash"], [ft + 0.7, "22_meteor_f_burst"], [ft + 2.0, "22_meteor_f2_gust"], [ft + 4.0, "22_meteor_f3_gust"], [ft + 5.0, "22_meteor_f4_gust"],
		[ft + 3.0, "22_meteor_g_fire", 1.2], [ft + 9.0, "22_meteor_h_smoke", 0.0],
		[ft + 12.0, "22_meteor_s1_slosh"], [ft + 15.0, "22_meteor_s2_slosh"], [ft + 18.0, "22_meteor_s3_slosh"],
		[ft + 22.0, "22_meteor_s4_slosh"], [ft + 40.0, "22_meteor_k_train"]]
	var gpu_peak := 0.0
	for mk in marks:
		var seg_peak := 0.0
		if mk.size() > 2: # turn to look (radians to the left of the lake)
			rig.set_view(1, yaw + mk[2], 0.04)
		while float(m.get("_t")) < mk[0]:
			await get_tree().process_frame
			seg_peak = maxf(seg_peak, RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
		gpu_peak = maxf(gpu_peak, seg_peak)
		_shot(dir, mk[1])
		var roar: AudioStreamPlayer = m.get("_roar")
		print("  %s  meteor t=%.2f  impacted=%s  roar playing=%s %.1f dB  gpu peak before it %.2f ms" % [mk[1], m.get("_t"), m.get("_impact_t") >= 0.0, roar.playing, roar.volume_db, seg_peak])
	# Walk-up view of the crater, third person, a little later.
	rig.set_view(0, yaw, -0.25)
	await _frames(30)
	_shot(dir, "22_meteor_i_crater")
	# Close-up: stand 18 m from the crater, looking at the burnt patch.
	var terrain: Terrain = get_tree().current_scene.get_node("Terrain")
	var p: Player = FX.player
	var back := Vector2(p.global_position.x - m.to.x, p.global_position.z - m.to.z).normalized() * 18.0
	var stand := Vector2(m.to.x, m.to.z) + back
	p.global_position = Vector3(stand.x, terrain.get_height(stand.x, stand.y) + 0.1, stand.y)
	p.velocity = Vector3.ZERO
	rig.set_view(0, atan2(back.x, back.y), -0.45)
	await _frames(40)
	_shot(dir, "22_meteor_j_burnt")
	print("METEOR impact at %s  gpu peak %.2f ms" % [m.to, gpu_peak])
	get_tree().quit()


## --stars=<dir>: forces a shooting star into view every time slot and takes a
## burst of screenshots, to check how they look.
func _run_stars(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	await _frames(90)
	var rig := _rig()
	rig.set_view(1, rig.yaw + 0.8, 0.35)
	await _frames(20)
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z
	var sky_mat := cam.get_world_3d().environment.sky.sky_material as ShaderMaterial
	sky_mat.set_shader_parameter("shooting_star_focus", Vector4(fwd.x, fwd.y + 0.15, fwd.z, 1.0))
	var t0 := Time.get_ticks_msec()
	var i := 0
	while Time.get_ticks_msec() - t0 < 12000:
		await get_tree().create_timer(0.2).timeout
		_shot(dir, "23_star_%02d" % i)
		i += 1
	get_tree().quit()


## --rocks=<dir>: looks at the boulders from a few distances and sides.
func _run_rocks(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	await _frames(120)
	var rig := _rig()
	var p: Player = FX.player
	var field: RockField = get_tree().current_scene.get_node("Rocks")
	var terrain: Terrain = get_tree().current_scene.get_node("Terrain")
	var gpu := 0.0
	for i in 60:
		await get_tree().process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	print("PERF gpu=%.2f ms  primitives=%d" % [gpu / 60.0, Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	for vis in [false, true, false, true]:
		field.visible = vis
		await _frames(20)
		var g2 := 0.0
		for i in 60:
			await get_tree().process_frame
			g2 += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		print("PERF rocks=%s gpu=%.2f ms" % [vis, g2 / 60.0])
	var md := FX.moon_dir()
	var moon_yaw := atan2(-md.x, -md.z) # (the first view may look off to one side of it)
	_shot(dir, "30_start")
	rig.set_view(0, moon_yaw + PI * 0.6, -0.1)
	await _frames(20)
	_shot(dir, "31_start_side")
	rig.set_view(0, moon_yaw + PI, -0.1)
	await _frames(20)
	_shot(dir, "32_start_away")
	# Walk up to the two showcase outcrops and the biggest erratic: from the moon side, and from behind.
	for k in 3:
		var r: Dictionary = field.rocks[[0, _first_big(field, 1), _biggest(field)][k]]
		var c: Vector3 = r.pos
		var rad: float = r.radius
		for side in [["lit", 0.0], ["shade", PI], ["side", PI * 0.5]]:
			var yaw: float = moon_yaw + side[1]
			# Stand on the far side of the rock from where the camera looks.
			var back := Vector3(sin(yaw), 0, cos(yaw)) # camera looks along -back
			var at := c + back * (rad * 2.2 + 3.0)
			p.global_position = Vector3(at.x, terrain.get_height(at.x, at.z) + 0.1, at.z)
			p.velocity = Vector3.ZERO
			p.reset_physics_interpolation()
			rig.set_view(0, yaw, -0.18)
			await _frames(40)
			_shot(dir, "%d_rock%d_%s" % [33 + k, k, side[0]])
		# Close look in first person.
		var yaw2: float = moon_yaw + PI * 0.75
		var back2 := Vector3(sin(yaw2), 0, cos(yaw2))
		var at2 := c + back2 * (rad * 1.3 + 1.0)
		p.global_position = Vector3(at2.x, terrain.get_height(at2.x, at2.z) + 0.1, at2.z)
		p.reset_physics_interpolation()
		rig.set_view(1, yaw2, -0.35)
		await _frames(40)
		_shot(dir, "%d_rock%d_close" % [33 + k, k])
		var at3 := c + back2 * (rad * 0.9 + 1.2)
		p.global_position = Vector3(at3.x, terrain.get_height(at3.x, at3.z) + 0.1, at3.z)
		p.reset_physics_interpolation()
		rig.set_view(1, yaw2, -0.2)
		await _frames(40)
		_shot(dir, "%d_rock%d_macro" % [33 + k, k])
	get_tree().quit()


func _first_big(field: RockField, from: int) -> int:
	for i in range(from, field.rocks.size()):
		if field.rocks[i].radius > 2.0:
			return i
	return from


## Usage: godot --path . --windowed --position 30000,30000 -- --beetles=<dir>
## Pours the F2 swarm, screenshots it from third person and from a low close
## camera, and prints the live count and simulation/GPU cost.
func _run_beetles(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	await _frames(120)
	var rig := _rig()
	rig.set_view(0, rig.yaw, -0.18)
	await _frames(60)
	var base := 0.0
	for k in 120:
		await get_tree().process_frame
		base += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	print("  baseline (no beetles) gpu avg %.2f ms" % (base / 120.0))
	var t0 := Time.get_ticks_msec()
	var swarm: BeetleSwarm = get_tree().current_scene.spawn_beetles()
	var at: Vector3 = FX.player.global_position + Vector3(sin(rig.yaw), 0.0, cos(rig.yaw)) * -swarm.spawn_distance
	var marks := [[0.35, "40_beetles_a_pour"], [0.9, "40_beetles_b_rain"], [1.6, "40_beetles_c_land"],
		[3.0, "40_beetles_d_scatter"], [6.0, "40_beetles_e_flyoff"], [12.0, "40_beetles_f_later"]]
	var close := Camera3D.new()
	close.fov = 50.0
	get_tree().current_scene.add_child(close)
	for mk in marks:
		var gpu_peak := 0.0
		var sim_peak := 0.0
		var sim_sum := 0.0
		var gpu_sum := 0.0
		var nf := 0
		while (Time.get_ticks_msec() - t0) / 1000.0 < mk[0]:
			await get_tree().process_frame
			gpu_peak = maxf(gpu_peak, RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
			sim_peak = maxf(sim_peak, swarm.sim_ms)
			sim_sum += swarm.sim_ms
			gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
			nf += 1
		_shot(dir, mk[1])
		print("  %s  alive=%d  sim avg %.2f peak %.2f ms  gpu avg %.2f peak %.2f ms  frames=%d  draws=%d" % [mk[1], swarm.alive(), sim_sum / maxi(nf, 1), sim_peak, gpu_sum / maxi(nf, 1), gpu_peak, nf,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		if mk[0] == 1.6 or mk[0] == 3.0:
			# Low close-up beside the landing spot.
			var terrain: Terrain = get_tree().current_scene.get_node("Terrain")
			var side := Vector3(cos(rig.yaw), 0.0, -sin(rig.yaw)) * 1.3
			var p := at + side
			close.global_position = Vector3(p.x, terrain.get_height(p.x, p.z) + 0.55, p.z)
			close.look_at(Vector3(at.x, terrain.get_height(at.x, at.z) + 0.1, at.z))
			close.make_current()
			await _frames(2)
			_shot(dir, mk[1] + "_close")
			rig.cam.make_current()
	get_tree().quit()


## --fireflies=<dir>: puts three firefly groups in front of the first-person
## view (near, mid, far), screenshots them over ~12 s as they sync up, and a
## close look at one firefly. Prints count and CPU/GPU cost.
func _run_fireflies(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var scene := get_tree().current_scene
	var ff: FireflySwarm = scene.fireflies
	ff.enabled = false # only our groups
	ff.group_lights = not _args.has("nolights")
	await _frames(120)
	var rig := _rig()
	rig.set_view(1, rig.yaw, -0.08)
	await _frames(60)
	var base := 0.0
	for k in 180:
		await get_tree().process_frame
		base += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	print("  baseline (map groups only, none in view nearby) gpu avg %.2f ms" % (base / 180.0))
	var fwd := Vector3(sin(rig.yaw), 0.0, cos(rig.yaw)) * -1.0
	var side := Vector3(cos(rig.yaw), 0.0, -sin(rig.yaw))
	var p: Vector3 = FX.player.global_position
	for spot in [[4.0, -1.0], [10.0, 3.0], [22.0, -6.0]]:
		ff.spawn_group(p + fwd * spot[0] + side * spot[1])
	print("  fireflies alive=%d in %d groups" % [ff.alive(), ff.group_count()])
	var t0 := Time.get_ticks_msec()
	for mk in [[3.0, "45_fireflies_a"], [5.2, "45_fireflies_b"], [8.0, "45_fireflies_c"], [12.0, "45_fireflies_d"]]:
		var gpu := 0.0
		var sim := 0.0
		var nf := 0
		while (Time.get_ticks_msec() - t0) / 1000.0 < mk[0]:
			await get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
			sim += ff.sim_ms
			nf += 1
		_shot(dir, mk[1])
		print("  %s  sim avg %.3f ms  gpu avg %.2f ms" % [mk[1], sim / maxi(nf, 1), gpu / maxi(nf, 1)])
	# How the groups are spread over the map.
	var mind := INF
	var far_n := 0
	for a in ff._groups:
		if a.center.distance_to(p) > 60.0:
			far_n += 1
		for b in ff._groups:
			if a != b:
				mind = minf(mind, Vector2(a.center.x - b.center.x, a.center.z - b.center.z).length())
	print("  groups=%d (%d farther than 60 m)  closest pair %.0f m  flies=%d" % [ff.group_count(), far_n, mind, ff.alive()])
	# Close-up: a camera 25 cm from one firefly of the near group.
	var g = ff._groups[0]
	var f = g.flies[0]
	var close := Camera3D.new()
	close.fov = 40.0
	close.near = 0.01
	scene.add_child(close)
	close.make_current()
	for k in 3:
		for i in 25:
			close.global_position = f.pos + side * 0.22 + Vector3.UP * 0.05
			close.look_at(f.pos)
			await get_tree().process_frame
		_shot(dir, "45_fireflies_close_%d" % k)
	for v in 2:
		var yaw: float = rig.yaw + PI * v
		close.fov = 60.0
		close.global_position = p + Vector3.UP * 25.0
		close.rotation = Vector3(-0.2, yaw, 0.0)
		await _frames(20)
		_shot(dir, "45_fireflies_overview_%d" % v)
	get_tree().quit()


## --hands=<dir>: first person, presses F3 and screenshots the hands rising
## (backs toward you), turning inward and showing the palms; once facing the
## moon and once with the moon behind you.
func _run_hands(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	await _frames(90)
	var rig := _rig()
	var hands: FirstPersonHands = rig.get_node("Pitch/SpringArm/Camera/Hands")
	var m := FX.moon_dir()
	var moon_yaw := atan2(-m.x, -m.z)
	for view in [["moonward", moon_yaw], ["moon_behind", moon_yaw + PI]]:
		rig.set_view(1, view[1], -0.05)
		await _frames(10)
		hands.inspecting = true
		hands.set("_since_toggle", 0.0)
		var t0 := Time.get_ticks_msec()
		for mark in [[0.45, "a_lifting"], [1.4, "b_backs"], [2.6, "c_turning"], [3.3, "d_inward"], [5.5, "e_palms"]]:
			while Time.get_ticks_msec() - t0 < mark[0] * 1000.0:
				await get_tree().process_frame
			_shot(dir, "24_hands_%s_%s" % [view[0], mark[1]])
		hands.inspecting = false
		hands.set("_since_toggle", 0.0)
		await get_tree().create_timer(1.2).timeout
		_shot(dir, "24_hands_%s_f_lowered" % view[0])
	get_tree().quit()


## Lake reflections: from the shore across the water toward the moon (its
## glitter path), away from it (mirrored stars), then from the spawn hill.
func _run_lake(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(120)
	var rig := _rig()
	var p: Player = FX.player
	var terrain: Terrain = get_tree().current_scene.get_node("Terrain")
	var m := FX.moon_dir()
	var to_moon := Vector2(m.x, m.z).normalized()
	var moon_yaw := atan2(-m.x, -m.z)
	# Shore points: walk out from the lake centre until the ground is dry.
	for spec in [["lake_01_moonward", -to_moon, moon_yaw], ["lake_02_stars", to_moon, moon_yaw + PI]]:
		var d: Vector2 = spec[1]
		var at := terrain.lake_center
		while terrain.lake_dn(at.x, at.y) < 1.04:
			at += d
		p.global_position = Vector3(at.x, terrain.get_height(at.x, at.y) + 0.1, at.y)
		p.velocity = Vector3.ZERO
		for v in [["_third", rig.Mode.THIRD, -0.08], ["_first", rig.Mode.FIRST, -0.12], ["_down", rig.Mode.THIRD, -0.4]]:
			rig.set_view(v[1], spec[2], v[2])
			await _frames(40)
			_shot(dir, spec[0] + v[0])
	get_tree().quit()


## Usage: godot --path . --windowed --position 30000,30000 -- --crows=<dir>
## Close camera on the crows of the first outcrop (perched), then the player
## jogs up to them; shots of the take-off, the flight and, following one crow,
## its landing on another rock. Prints each crow's state along the way.
func _run_crows(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	AudioServer.set_bus_mute(0, true)
	await _frames(150)
	var flock: CrowFlock = get_tree().current_scene.get_node("Crows")
	if flock.crows.is_empty():
		print("  no crows")
		get_tree().quit()
		return
	var perch: Dictionary = flock.perches[0]
	var top: Vector3 = perch.center
	var cam := Camera3D.new()
	cam.fov = 40.0
	get_tree().current_scene.add_child(cam)
	var p: Player = FX.player
	var side := (top - p.global_position)
	side.y = 0.0
	side = side.normalized()
	# Close view from the player's side of the rock, a little above the top.
	cam.global_position = top - side * 3.2 + Vector3(0.0, 0.9, 0.0) + side.cross(Vector3.UP) * 1.2
	cam.look_at(top + Vector3.UP * 0.15)
	cam.make_current()
	for k in 3:
		await get_tree().create_timer(1.3).timeout
		_shot(dir, "45_crows_a_perched_%d" % k)
	print("  states: ", flock.crows.map(func(c: Crow) -> String: return Crow.State.keys()[c.state]))
	# The player steps up to the rock: the crows there take off.
	p.global_position = top - side * 6.0
	p.global_position.y = flock.ground(p.global_position.x, p.global_position.z, p.global_position.y) + 0.1
	p.reset_physics_interpolation()
	var t0 := Time.get_ticks_msec()
	for mk in [[0.4, "b_takeoff"], [0.9, "c_takeoff"], [1.6, "d_climb"]]:
		while Time.get_ticks_msec() - t0 < mk[0] * 1000.0:
			await get_tree().process_frame
		_shot(dir, "45_crows_" + mk[1])
	# Follow one leaver until it has landed somewhere else.
	var leaver: Crow = null
	for c in flock.crows:
		if c.state != Crow.State.PERCHED:
			leaver = c
			break
	print("  states: ", flock.crows.map(func(c: Crow) -> String: return Crow.State.keys()[c.state]))
	if leaver == null:
		print("  nobody left the rock")
		get_tree().quit()
		return
	var shots := 0
	var next_shot := 2.5
	while (Time.get_ticks_msec() - t0) / 1000.0 < 40.0:
		await get_tree().process_frame
		var cp := leaver.global_position
		var fwd := leaver.global_basis.z
		var desired := cp - Vector3(fwd.x, 0.0, fwd.z).normalized() * 2.6 + Vector3(0.0, 0.7, 0.0) + leaver.global_basis.x * 1.4
		cam.global_position = cam.global_position.lerp(desired, 0.12)
		cam.look_at(cp + Vector3.UP * 0.1)
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		if t > next_shot and leaver.state == Crow.State.FLY and shots < 4:
			_shot(dir, "45_crows_e_fly_%d" % shots)
			shots += 1
			next_shot = t + 2.0
		if leaver.state == Crow.State.LAND:
			await _track(cam, leaver, 0.35)
			_shot(dir, "45_crows_f_landing")
			await _track(cam, leaver, 1.5)
			_shot(dir, "45_crows_g_landed")
			print("  landed after %.1f s at %s" % [t, leaver.global_position])
			break
	print("  states: ", flock.crows.map(func(c: Crow) -> String: return Crow.State.keys()[c.state]))
	get_tree().quit()


## Keeps a camera on a crow (behind and beside it) for `secs` seconds.
func _track(cam: Camera3D, c: Crow, secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < secs * 1000.0:
		await get_tree().process_frame
		var cp := c.global_position
		var fwd := c.global_basis.z
		var desired := cp - Vector3(fwd.x, 0.0, fwd.z).normalized() * 2.0 + Vector3(0.0, 0.6, 0.0) + c.global_basis.x * 1.0
		cam.global_position = cam.global_position.lerp(desired, 0.15)
		cam.look_at(cp + Vector3.UP * 0.12)


## --mountains=<dir>: the first view, then turned toward the mountain range
## (World.mountain_bearing_deg), first and third person.
func _run_mountains(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(120)
	var rig := _rig()
	var start: float = rig.yaw
	var bearing := deg_to_rad(float(get_tree().current_scene.get("mountain_bearing_deg")))
	_shot(dir, "26_mtn_a_start")
	for v in [["26_mtn_b_first", 1, start + bearing, 0.08], ["26_mtn_c_third", 0, start + bearing, -0.05],
			["26_mtn_d_wide_left", 1, start + bearing + 0.6, 0.08], ["26_mtn_e_wide_right", 1, start + bearing - 0.6, 0.08]]:
		rig.set_view(v[1], v[2], v[3])
		await _frames(40)
		_shot(dir, v[0])
	get_tree().quit()


## --crowspawn=<dir>: presses F4 (spawn_crow) and screenshots from the
## third-person camera as the crow appears, takes off and flies away.
func _run_crowspawn(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var rig := _rig()
	rig.set_view(0, rig.yaw, -0.12)
	await _frames(30)
	var c: Crow = get_tree().current_scene.spawn_crow()
	if c == null:
		print("  no crow spawned")
		get_tree().quit()
		return
	var t0 := Time.get_ticks_msec()
	for mk in [[0.3, "a_spawned"], [0.8, "b_looking"], [1.4, "c_takeoff"], [2.0, "d_rising"], [3.0, "e_away"], [5.0, "f_far"]]:
		while Time.get_ticks_msec() - t0 < mk[0] * 1000.0:
			await get_tree().process_frame
		_shot(dir, "46_crowspawn_" + mk[1])
		print("  %s  state=%s  pos=%s  dist=%.1f" % [mk[1], Crow.State.keys()[c.state], c.global_position, c.global_position.distance_to(FX.player.global_position)])
	get_tree().quit()


## --bird=<dir>: presses 1, flies forward, turns, speeds up and hovers with
## the ten circling crows (first-person shots plus one from outside), then
## presses 1 again. Prints how far the crows keep from the camera.
func _run_bird(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	await _frames(150)
	var world := get_tree().current_scene
	var flock: CrowFlock = world.get_node("Crows")
	var bird: BirdCam = world.get_node("BirdCam")
	FX.player.crow_form.toggle()
	var steps := [
		[2.0, "a_takeoff", "", Vector2.ZERO],
		[3.0, "b_forward", "move_forward", Vector2.ZERO],
		[3.0, "c_turn", "", Vector2(0.5, 0.0)],
		[2.5, "d_fast", "move_forward", Vector2(-0.3, 0.12)],
		[2.5, "e_hover", "move_back", Vector2(0.2, -0.1)],
		[7.0, "e2_ride", "", Vector2.ZERO], # hands off: the flock carries you
	]
	for st in steps:
		if st[2] != "":
			Input.action_press(st[2])
		bird.steer = st[3]
		var t0 := Time.get_ticks_msec()
		var dmin := INF
		var dmax := 0.0
		var low := INF
		while Time.get_ticks_msec() - t0 < st[0] * 1000.0:
			await get_tree().process_frame
			for c in flock.escort:
				var d := c.global_position.distance_to(bird.global_position)
				dmin = minf(dmin, d)
				dmax = maxf(dmax, d)
				var g := flock.ground(c.global_position.x, c.global_position.z, c.global_position.y)
				low = minf(low, c.global_position.y - g)
		_shot(dir, "47_bird_" + st[1])
		var fl: Dictionary = flock.flow_for(bird.global_position)
		print("  %s  flock %.1f m/s  speed %.1f m/s  height %.1f m  crows %.1f-%.1f m away  lowest %.1f m over ground  %d fps  cpu %.1f ms" % [st[1], (fl.vel as Vector3).length() if not fl.is_empty() else 0.0, bird.velocity.length(),
			bird.global_position.y - flock.ground(bird.global_position.x, bird.global_position.z, bird.global_position.y), dmin, dmax, low, Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
		if st[2] != "":
			Input.action_release(st[2])
	bird.steer = Vector2.ZERO
	# From outside: behind, above and to the side of the bird.
	var out := Camera3D.new()
	out.fov = 60.0
	world.add_child(out)
	var b := bird.global_basis
	out.global_position = bird.global_position + b.z * 14.0 + Vector3.UP * 7.0 + b.x * 6.0
	out.look_at(bird.global_position)
	out.attributes = bird.cam.attributes
	out.make_current()
	await _frames(3)
	_shot(dir, "47_bird_f_outside")
	# Close from above one crow: is its back dark as it should be?
	var near: Crow = flock.escort[0]
	for k in 3:
		var cb := near.global_basis
		out.global_position = near.global_position - cb.z * 1.6 + Vector3.UP * (1.8 if k == 0 else -1.2)
		out.look_at(near.global_position)
		await _frames(1)
		_shot(dir, "47_bird_f_close_%s" % ("above" if k == 0 else "below"))
	out.queue_free()
	bird.cam.make_current()
	FX.player.crow_form.toggle()
	await get_tree().create_timer(5.0).timeout
	_shot(dir, "47_bird_g_back")
	var states := {}
	for c in flock.crows:
		var k: String = Crow.State.keys()[c.state]
		states[k] = states.get(k, 0) + 1
	print("  back on foot: %d crows %s, escort %d" % [flock.crows.size(), states, flock.escort.size()])
	get_tree().quit()


func _biggest(field: RockField) -> int:
	var best := 0
	for i in field.rocks.size():
		if field.rocks[i].radius > field.rocks[best].radius:
			best = i
	return best


func _print_escort(flock: CrowFlock) -> void:
	var states := {}
	for c in flock.escort:
		var k: String = Crow.State.keys()[c.state]
		states[k] = states.get(k, 0) + 1
	print("  escort: %s" % [states])


## --birdland=<dir>: key 1, then sinks slowly onto the first crow outcrop and
## lands; checks W does not take off but walks, counts the crows coming down
## over 30 s, screenshots from the rock and outside, then takes off (Space).
func _run_birdland(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var world := get_tree().current_scene
	var flock: CrowFlock = world.get_node("Crows")
	var bird: BirdCam = world.get_node("BirdCam")
	FX.player.crow_form.toggle()
	await get_tree().create_timer(2.0).timeout
	# The biggest outcrop near the start, for a view over the grass.
	var top: Vector3 = flock.perches[0].center
	for p in flock.perches:
		if (p.center as Vector3).distance_to(FX.player.global_position) < 120.0 and p.radius > 3.0:
			top = p.center
			break
	bird.global_position = top + Vector3(0.0, 4.5, 0.0)
	bird.velocity = Vector3.ZERO
	bird.set("_speed", 0.0)
	bird.set("_no_land", 0.0)
	Input.action_press("move_back")
	Input.action_press("crouch")
	var t0 := Time.get_ticks_msec()
	while bird.phase == BirdCam.Phase.FLYING and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	Input.action_release("move_back")
	Input.action_release("crouch")
	print("  bird %s after %.1f s (rock top %s)" % [BirdCam.Phase.keys()[bird.phase], (Time.get_ticks_msec() - t0) / 1000.0, top])
	await get_tree().create_timer(1.0).timeout
	_print_escort(flock)
	# W walks, it does not take off.
	var p0 := bird.global_position
	Input.action_press("move_forward")
	await get_tree().create_timer(2.0).timeout
	Input.action_release("move_forward")
	print("  after 2 s of W: %s, walked %.2f m (height change %.2f m)" % [BirdCam.Phase.keys()[bird.phase],
		Vector2(bird.global_position.x - p0.x, bird.global_position.z - p0.z).length(), bird.global_position.y - p0.y])
	for t in [8.0, 18.0, 30.0]:
		while Time.get_ticks_msec() - t0 < t * 1000.0:
			await get_tree().process_frame
		print("  %.0f s on the rock:" % t)
		_print_escort(flock)
	bird.set("_pitch", -0.28)
	for k in 4:
		bird.set("_yaw", k * TAU / 4.0)
		await _frames(3)
		_shot(dir, "48_birdland_a_onrock_%d" % k)
	var out := Camera3D.new()
	out.fov = 55.0
	world.add_child(out)
	out.attributes = bird.cam.attributes
	out.global_position = top + Vector3(7.0, 4.0, 7.0)
	out.look_at(top)
	out.make_current()
	await _frames(3)
	_shot(dir, "48_birdland_b_outside")
	bird.cam.make_current()
	bird.set("_pitch", 0.0)
	Input.action_press("jump")
	await get_tree().create_timer(0.4).timeout
	Input.action_release("jump")
	await get_tree().create_timer(2.0).timeout
	_shot(dir, "48_birdland_c_takeoff")
	print("  bird %s at %.1f m over the rock" % [BirdCam.Phase.keys()[bird.phase], bird.global_position.y - top.y])
	_print_escort(flock)
	get_tree().quit()




## --transform=<dir>: a fixed camera 6 m beside the player; presses 1 and
## screenshots the body bursting into crows, then where the crows are.
func _run_transform(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var world := get_tree().current_scene
	var flock: CrowFlock = world.get_node("Crows")
	var p: Player = FX.player
	var rig := _rig()
	rig.set_view(0, rig.yaw, -0.1)
	await _frames(20)
	var side := Vector3(cos(rig.yaw), 0.0, -sin(rig.yaw))
	var cam := Camera3D.new()
	cam.fov = 60.0
	world.add_child(cam)
	cam.attributes = rig.cam.attributes
	cam.global_position = p.global_position + side * 6.0 + Vector3.UP * 1.6
	cam.look_at(p.global_position + Vector3.UP * 1.6)
	cam.make_current()
	await _frames(3)
	_shot(dir, "49_transform_0_before")
	FX.player.crow_form.toggle()
	cam.make_current() # keep watching from the side
	var t0 := Time.get_ticks_msec()
	for mk in [[0.12, "1"], [0.35, "2"], [0.7, "3"], [1.3, "4"], [2.5, "5"]]:
		while Time.get_ticks_msec() - t0 < mk[0] * 1000.0:
			await get_tree().process_frame
		_shot(dir, "49_transform_" + mk[1])
		var d := 0.0
		for c in flock.escort:
			d += c.global_position.distance_to(p.global_position + Vector3.UP * 1.2)
		print("  %.2f s: %d crows, avg %.1f m from the body, player visible %s (process frame %d, fps %d)" % [mk[0], flock.escort.size(), d / maxi(flock.escort.size(), 1), p.is_visible_in_tree(), Engine.get_process_frames(), Engine.get_frames_per_second()])
	get_tree().quit()


## --willow=<dir>: turns toward the willow on the start hill and screenshots it
## from first and third person, a burst over 2 s to see the strands swing, and
## one in a strong gust.
func _run_willow(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(120)
	var w := get_tree().current_scene.get_node_or_null("Willow") as Node3D
	if w == null:
		print("  no willow")
		get_tree().quit()
		return
	var rig := _rig()
	var p := FX.player.global_position
	var to := w.global_position - p
	var yaw := atan2(-to.x, -to.z)
	print("  willow at %s, %.1f m from the start, ground %.2f" % [w.global_position, Vector2(to.x, to.z).length(), w.global_position.y])
	_shot(dir, "60_willow_a_start")
	rig.set_view(1, yaw, 0.12)
	await _frames(40)
	for i in 4:
		_shot(dir, "60_willow_b_fp_%d" % i)
		await _frames(30)
	rig.set_view(0, yaw + 0.5, 0.05)
	await _frames(40)
	_shot(dir, "60_willow_c_third")
	FX.wind_boost = 1.5
	await _frames(60)
	rig.set_view(1, yaw, 0.12)
	await _frames(20)
	for i in 3:
		_shot(dir, "60_willow_d_gust_%d" % i)
		await _frames(20)
	# Meteor blast 60 m away on the far side: the pressure wave reaches the tree
	# after ~0.9 s (70 m/s), then it whips back and forth.
	FX.wind_boost = 0.0
	await _frames(90)
	var away := Vector3(-to.x, 0.0, -to.z).normalized() * -60.0
	FX.pulse(w.global_position + away)
	var t0 := Time.get_ticks_msec()
	for mk in [[0.5, "a_before"], [0.95, "b_front"], [1.3, "c_pushed"], [2.2, "d_back"], [3.5, "e_whip"]]:
		while Time.get_ticks_msec() - t0 < mk[0] * 1000.0:
			await get_tree().process_frame
		_shot(dir, "60_willow_e_blast_" + mk[1])
	get_tree().quit()


## --trees=<dir>: the island trees in the east: seen from the start, then the
## player is put 25 m from the first group (third person) for a burst in the
## wind, a strong gust and a meteor blast behind the trees.
func _run_trees(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(120)
	var grove := get_tree().current_scene.get_node_or_null("IslandTrees") as IslandTrees
	if grove == null or grove.trees.is_empty():
		print("  no island trees")
		get_tree().quit()
		return
	for t in grove.trees:
		print("  tree %s at %s" % [t.name, t.global_position])
	var rig := _rig()
	var p := FX.player
	var east := Vector3(1, 0, 0)
	rig.set_view(1, atan2(-east.x, -east.z), 0.02)
	await _frames(40)
	_shot(dir, "62_trees_a_from_start_east")
	var t0 := grove.trees[0].global_position
	var back := Vector3(-1, 0, 0.3).normalized() * 25.0
	var stand := t0 + back
	var terrain := get_tree().current_scene.get_node("Terrain") as Terrain
	stand.y = terrain.get_height(stand.x, stand.z) + 0.1
	p.global_position = stand
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	var to := t0 - stand
	var yaw := atan2(-to.x, -to.z)
	rig.set_view(0, yaw, 0.1)
	await _frames(90)
	print("  stand %s player %s fps %d" % [stand, p.global_position, Engine.get_frames_per_second()])
	for i in 3:
		_shot(dir, "62_trees_b_wind_%d" % i)
		await _frames(25)
	FX.wind_boost = 1.5
	await _frames(70)
	_shot(dir, "62_trees_c_gust")
	FX.wind_boost = 0.0
	await _frames(90)
	FX.pulse(t0 - back * 2.4)
	var tm := Time.get_ticks_msec()
	for mk in [[0.4, "a_before"], [1.0, "b_front"], [1.5, "c_pushed"], [2.4, "d_back"]]:
		while Time.get_ticks_msec() - tm < mk[0] * 1000.0:
			await get_tree().process_frame
		_shot(dir, "62_trees_d_blast_" + mk[1])
	get_tree().quit()


## --signposts=<dir>: stands a few metres from the first signposts along the
## footpath (standing on the path a few steps along), plus one shot from the start.
func _run_signposts(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(120)
	var signs := get_tree().current_scene.get_node_or_null("SignPosts") as SignPosts
	if signs == null or signs.posts.is_empty():
		print("  no signposts")
		get_tree().quit()
		return
	var rig := _rig()
	var p := FX.player
	var terrain := get_tree().current_scene.get_node("Terrain") as Terrain
	var s := signs.posts[0].global_position
	var to0 := s - p.global_position
	for q in signs.posts:
		print("  post at %s" % q.global_position)
	print("  first post %.1f m from the start" % Vector2(to0.x, to0.z).length())
	rig.set_view(1, atan2(-to0.x, -to0.z), -0.05)
	await _frames(40)
	_shot(dir, "63_signposts_a_from_start")
	for i in mini(signs.posts.size(), 3):
		var post := signs.posts[i]
		var at := post.global_position
		var face := post.global_transform.basis.z
		face.y = 0.0
		var stand := at + face.normalized() * 2.0 + face.cross(Vector3.UP).normalized() * 5.0 # on the path, a few steps along
		stand.y = terrain.get_height(stand.x, stand.z) + 0.1
		p.global_position = stand
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		var to := at - stand
		rig.set_view(1, atan2(-to.x, -to.z), -0.15)
		await _frames(60)
		print("  post %d at %s" % [i, at])
		_shot(dir, "63_signposts_b_post_%d" % i)
	get_tree().quit()


## --tower=<dir>: the stone tower on the nearest summit of the mountain
## chain: seen from the start, then a camera on its top looking out over the
## field; then as a bird set down over its floor, sinking: it must land.
func _run_tower(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var world := get_tree().current_scene
	var tower: StoneTower = world.get("_tower")
	if tower == null:
		print("[tower] NO TOWER")
		get_tree().quit()
		return
	var tp := tower.global_position
	print("[tower] at %s, %.0f m from the middle; crow_ground there %.1f; area %s" % [tp,
		Vector2(tp.x, tp.z).length(), world.crow_ground(tp.x + 40.0, tp.z), world.crow_area()])
	var rig := _rig()
	var to := tp - FX.player.global_position
	rig.set_view(1, atan2(-to.x, -to.z), 0.12)
	await _frames(40)
	_shot(dir, "60_tower_a_from_start")
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 8000.0
	world.add_child(cam)
	cam.attributes = rig.cam.attributes if "cam" in rig else null
	var out := Vector3(-tp.x, 0.0, -tp.z).normalized() # toward the field
	cam.global_position = tp + out * 15.0 + Vector3.UP * 1.7
	cam.look_at(Vector3(0.0, 0.0, 0.0))
	cam.make_current()
	await _frames(40)
	_shot(dir, "60_tower_b_top_over_field")
	var env: Environment = (world.get_node("WorldEnvironment") as WorldEnvironment).environment
	print("[tower] fog up top: %.5f height %.4f vol %.5f" % [env.fog_density, env.fog_height_density, env.volumetric_fog_density])
	cam.global_position = tp + out * 120.0 + Vector3(60.0, 40.0, 0.0)
	cam.look_at(tp + Vector3.DOWN * 40.0)
	await _frames(40)
	_shot(dir, "60_tower_c_close")
	cam.global_position = tp + out * 500.0 + Vector3(0.0, 80.0, 200.0)
	cam.look_at(tp + Vector3.DOWN * 80.0)
	await _frames(40)
	_shot(dir, "60_tower_d_mountain")
	if tower.plinth_storeys > 0: # the plinth's storeys, close by from the side
		var depth := tower.plinth_depth()
		cam.global_position = tp + out * 150.0 + Vector3(0.0, -126.0 - depth * 0.45, 0.0) + tower.global_basis.x * 70.0
		cam.look_at(tp + Vector3.DOWN * (126.0 + depth * 0.55))
		await _frames(40)
		_shot(dir, "60_tower_f_plinth")
	cam.queue_free()
	# A bird over the floor, braking and sinking: it lands.
	var bird: BirdCam = world.get_node("BirdCam")
	FX.player.crow_form.toggle()
	await get_tree().create_timer(2.0).timeout
	var spot := tp + out * 13.0
	bird.global_position = spot + Vector3.UP * 4.5
	bird.velocity = Vector3.ZERO
	bird.set("_speed", 0.0)
	bird.set("_no_land", 0.0)
	Input.action_press("move_back")
	Input.action_press("crouch")
	var t0 := Time.get_ticks_msec()
	while bird.phase == BirdCam.Phase.FLYING and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	Input.action_release("move_back")
	Input.action_release("crouch")
	await get_tree().create_timer(1.5).timeout
	print("[tower] bird %s at %s (floor at y %.1f)" % [BirdCam.Phase.keys()[bird.phase], bird.global_position, tp.y])
	bird.set("_yaw", atan2(-out.x, -out.z) + PI)
	bird.set("_pitch", -0.15)
	await _frames(20)
	_shot(dir, "60_tower_e_bird_on_top")
	get_tree().quit()


## --walk=<dir>: walking out of the field onto the hills, and on the mountain
## round the tower (down its slope and up again): the ground must hold the
## player; screenshots of the view and of the ground at the feet.
func _run_walk(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var world := get_tree().current_scene
	var rig := _rig()
	var p: Player = FX.player
	var horizon: Horizon = world.get("_horizon")
	var half: float = world.terrain.size_m * 0.5
	var walks: Array = [ # name, start (x, z), direction (x, z), seconds
		["field_edge", Vector2(0.0, half - 60.0), Vector2(0.0, 1.0), 9.0],
		["field_edge_diag", Vector2(half - 40.0, half - 40.0), Vector2(1.0, 1.0).normalized(), 9.0],
		["hills", Vector2(-200.0, half + 150.0), Vector2(0.0, 1.0), 6.0],
		["hills_back", Vector2(300.0, half + 260.0), Vector2(0.0, -1.0), 2.0],
	]
	if horizon.plateau != Vector3.INF:
		var c := Vector2(horizon.plateau.x, horizon.plateau.z)
		var out := -c.normalized() # toward the field
		walks.append(["tower_down", c + out * 125.0, out, 8.0])
		var side := Vector2(-out.y, out.x)
		walks.append(["tower_side", c + side * 125.0, side, 8.0])
		walks.append(["tower_up", c + out * 260.0, -out, 8.0])
	for w in walks:
		var at: Vector2 = w[1]
		var d: Vector2 = w[2]
		var g: float = world.crow_ground(at.x, at.y)
		p.global_position = Vector3(at.x, g + 1.5, at.y)
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		var yaw := atan2(-d.x, -d.y)
		rig.set_view(1, yaw, 0.0)
		p.body.rotation.y = yaw
		await _physics_frames(40)
		var y0 := p.global_position.y
		print("[walk] %s start %s ground %.1f -> stands at y %.1f (on floor %s)" % [w[0], at, g, y0, p.is_on_floor()])
		Input.action_press("move_forward")
		var t0 := Time.get_ticks_msec()
		var low := INF
		while Time.get_ticks_msec() - t0 < float(w[3]) * 1000.0:
			await get_tree().physics_frame
			var q := p.global_position
			low = minf(low, q.y - world.crow_ground(q.x, q.z))
		Input.action_release("move_forward")
		await _physics_frames(20)
		var q := p.global_position
		var gq: float = world.crow_ground(q.x, q.z)
		print("[walk] %s end %s, %.0f m walked, %.1f above ground (lowest %.1f), on floor %s" % [w[0], q,
			Vector2(q.x - at.x, q.z - at.y).length(), q.y - gq, low, p.is_on_floor()])
		rig.set_view(1, yaw, -0.05)
		await _frames(40)
		_shot(dir, "75_walk_%s" % w[0])
		rig.set_view(1, yaw + 0.6, -0.55)
		await _frames(30)
		_shot(dir, "75_walk_%s_feet" % w[0])
	# Eye-level views out on the hills and the mountain (a free camera).
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 8000.0
	world.add_child(cam)
	var m := FX.moon_dir()
	var moon := Vector2(m.x, m.z).normalized()
	var views: Array = [ # name, eye (x, z), look toward (x, z)
		["hill_out", Vector2(-150.0, half + 120.0), Vector2(-150.0, half + 900.0)],
		["hill_in", Vector2(150.0, half + 220.0), Vector2(0.0, 0.0)],
		["hill_moon", Vector2(half + 160.0, 300.0), Vector2(half + 160.0, 300.0) + moon * 600.0],
	]
	if horizon.plateau != Vector3.INF:
		var c := Vector2(horizon.plateau.x, horizon.plateau.z)
		var out := -c.normalized()
		views.append(["chain_slope", c + out * 420.0 + Vector2(-out.y, out.x) * 150.0, c])
		views.append(["chain_foot", c + out * 650.0, c + Vector2(-out.y, out.x) * 400.0])
	for v in views:
		var e: Vector2 = v[1]
		var t: Vector2 = v[2]
		var eye := Vector3(e.x, world.crow_ground(e.x, e.y) + 1.7, e.y)
		cam.global_position = eye
		cam.look_at(Vector3(t.x, eye.y - 4.0, t.y))
		cam.make_current()
		await _frames(50)
		_shot(dir, "76_view_%s" % v[0])
	get_tree().quit()


## --haze=<dir>: where the field meets the far hills and mountains: from the
## grass in four directions, then from beside the tower and flying, looking
## down over the field (the seam must not show, the hills not glow).
func _run_haze(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(150)
	var world := get_tree().current_scene
	var rig := _rig()
	var start: float = rig.yaw
	for i in 4:
		rig.set_view(1, start + i * PI * 0.5, 0.03)
		await _frames(40)
		_shot(dir, "70_haze_ground_%d" % i)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 8000.0
	world.add_child(cam)
	var tower: StoneTower = world.get("_tower")
	var views: Array = []
	if tower:
		var tp := tower.global_position
		var out := Vector3(-tp.x, 0.0, -tp.z).normalized()
		views.append(["70_haze_tower", tp + out * 30.0 + Vector3.UP * 4.0, Vector3.ZERO])
		views.append(["70_haze_tower_side", tp + out * 30.0 + Vector3.UP * 4.0, out.rotated(Vector3.UP, 0.9) * 1500.0])
	views.append(["70_haze_fly_120", Vector3(-300.0, 120.0, 300.0), Vector3(400.0, 0.0, -400.0)])
	views.append(["70_haze_fly_300", Vector3(0.0, 300.0, 0.0), Vector3(900.0, 0.0, 300.0)])
	for v in views:
		cam.global_position = v[1]
		cam.look_at(v[2])
		cam.make_current()
		await _frames(60)
		_shot(dir, v[0])
	get_tree().quit()


## --climb=<dir>: finds a way on foot from about 900 m out up to a summit (over
## the height of the country, on slopes under 48 degrees) and has the player
## sprint it: the ground must hold him and he must get up there.
func _run_climb(dir: String, goal: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(60)
	var world := get_tree().current_scene
	var horizon: Horizon = world.get("_horizon")
	if goal == "rim": # where the hills come up out of the field: never over your head
		var under := 0
		var rim: float = horizon.layers[0].r0
		for i in 720:
			var d := Vector2.from_angle(TAU * i / 720.0) * (rim + 1.0)
			if horizon.ground_height(d.x, d.y) > world.terrain.get_height(d.x, d.y) - 0.5:
				under += 1
		print("[climb] rim %s: the hills' inner edge stands over the field in %d of 720 directions" % ["PASSED" if under == 0 else "FAILED", under])
		get_tree().quit(0 if under == 0 else 1)
		return
	if DisplayServer.get_name() != "headless":
		await _climb_shots(dir, world, horizon)
		get_tree().quit()
		return
	var top := Vector2(horizon.plateau.x, horizon.plateau.z)
	var near := 115.0 # there when this close (m): the tower's level top
	if goal == "chain":
		near = 20.0
		var best := -INF
		for sm: Array in horizon.get("_summits"):
			var at: Vector2 = sm[0]
			var y := horizon.ground_height(at.x, at.y)
			if y > best and at.length() < horizon.mountain_radius.x:
				best = y
				top = at
	elif goal == "peak":
		near = 20.0
		var pa := horizon.mountain_azimuth + horizon.peak_offset * horizon.mountain_span * 0.5
		top = Vector2(-sin(pa), -cos(pa)) * horizon.peak_distance
	# A net of points 10 m apart round the summit, spread out from it.
	const CELL := 10.0
	const N := 221
	var o := top - Vector2.ONE * CELL * (N / 2)
	var h := PackedFloat32Array()
	h.resize(N * N)
	for i in N * N:
		h[i] = world.crow_ground(o.x + (i % N) * CELL, o.y + (i / N) * CELL)
	var from := PackedInt32Array()
	from.resize(N * N)
	from.fill(-1)
	var c := (N / 2) * N + N / 2
	from[c] = c
	var queue := PackedInt32Array([c])
	var start := -1
	var k := 0
	while k < queue.size() and start < 0:
		var i := queue[k]
		k += 1
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var x := i % N + d.x
			var z := i / N + d.y
			if x < 1 or z < 1 or x >= N - 1 or z >= N - 1:
				continue
			var j := z * N + x
			var off := Vector2(x - N / 2, z - N / 2) * CELL
			if from[j] >= 0:
				continue
			if off.length() > near: # (the level top itself is the tower's)
				var slope := Vector2(h[j + 1] - h[j - 1], h[j + N] - h[j - N]).length() / (CELL * 2.0)
				if maxf(slope, absf(h[j] - h[i]) / (Vector2(d).length() * CELL)) > tan(deg_to_rad(48.0)):
					continue
			from[j] = i
			queue.append(j)
			if off.length() > 900.0 and off.dot(-top) > 0.0: # on the field's side
				start = j
				break
	if start < 0:
		print("[climb] %s FAILED: no way up on foot (%d points reached)" % [goal, queue.size()])
		get_tree().quit(1)
		return
	var pts: Array[Vector2] = []
	var i := start
	while from[i] != i:
		pts.append(o + Vector2(i % N, i / N) * CELL)
		i = from[i]
	var part: PackedStringArray = _args.get("climbpart", "1/1").split("/") # "2/3": only the second third
	var third := pts.size() / float(part[1].to_int())
	pts = pts.slice(int(third * (part[0].to_int() - 1)), int(third * part[0].to_int()) + 1)
	var p: Player = FX.player
	var rig := _rig()
	p.global_position = Vector3(pts[0].x, world.crow_ground(pts[0].x, pts[0].y) + 1.5, pts[0].y)
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	await _physics_frames(60)
	var y0 := p.global_position.y
	print("[climb] %s: %d points, from %.0f m up to %.0f m, stands %s" % [goal, pts.size(), y0, h[c], p.is_on_floor()])
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var idx := 0
	var since := 0
	var frames := 0
	var air := 0
	var stuck := 0
	var low := INF
	var ok := true
	while true:
		var q := Vector2(p.global_position.x, p.global_position.z)
		if q.distance_to(top) < near + 8.0:
			break
		for j in range(idx, mini(idx + 12, pts.size())):
			if q.distance_to(pts[j]) < 9.0:
				idx = j + 1
				since = 0
		if idx >= pts.size():
			break
		var d := pts[idx] - q
		# a boulder in the way: round it, now to one side, now to the other
		var round_it := 0.0
		if since > 200:
			round_it = 1.3 if (since / 100) % 2 == 1 else -1.3
			if since % 100 == 0:
				stuck += 1
		var yaw := atan2(-d.x, -d.y) + round_it
		rig.set_view(1, yaw, 0.0)
		p.body.rotation.y = yaw
		await get_tree().physics_frame
		frames += 1
		since += 1
		air += 0 if p.is_on_floor() else 1
		q = Vector2(p.global_position.x, p.global_position.z)
		low = minf(low, p.global_position.y - world.crow_ground(q.x, q.y))
		if since > 900 or low < -8.0:
			print("[climb]   stuck at %s, point %d/%d" % [p.global_position, idx, pts.size()])
			_way_probe(p, Vector3(pts[idx].x, 0.0, pts[idx].y))
			ok = false
			break
	Input.action_release("move_forward")
	Input.action_release("sprint")
	print("[climb] %s %s: %.0f m up in %.0f s, on the ground %.0f %% of the time, lowest %.1f from the country's height, went round something %d times" % [
		goal, "PASSED" if ok else "FAILED", p.global_position.y - y0, frames / 60.0, 100.0 - 100.0 * air / maxi(frames, 1), low, stuck])
	get_tree().quit(0 if ok else 1)


## Pictures of the slopes at eye level, near and far, and of their ground.
func _climb_shots(dir: String, world: Node, horizon: Horizon) -> void:
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 8000.0
	world.add_child(cam)
	var c := Vector2(horizon.plateau.x, horizon.plateau.z)
	var out := -c.normalized()
	var side := Vector2(-out.y, out.x)
	var pa := horizon.mountain_azimuth + horizon.peak_offset * horizon.mountain_span * 0.5
	var peak := Vector2(-sin(pa), -cos(pa)) * horizon.peak_distance
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for v: Array in [ # name, eye (x, z), looking toward, up or down, height of the eye
			["foot", c + out * 900.0 + side * 100.0, c, 0.12, 1.7],
			["slope_up", c + out * 400.0 + side * 150.0, c, 0.15, 1.7],
			["slope_across", c + side * 350.0, c + side * 350.0 + out * 400.0, -0.1, 1.7],
			["ground", c + side * 350.0, c + side * 350.0 + out * 400.0, -0.75, 1.7],
			["back", c - out * 330.0, c - out * 1500.0, 0.0, 1.7],
			["peak", peak + out * 700.0, peak, 0.2, 1.7],
			["peak_ground", peak + out * 700.0, peak, -0.5, 1.7],
			["air", c + out * 1300.0, c, -0.02, 330.0],
			["repeat", c + side * 420.0, c + side * 420.0 + out * 400.0, -0.45, 45.0],
			["repeat_moon", c - out * 420.0, c - out * 1500.0, -0.35, 60.0],
			["skyline", c + out * 2300.0, c, 0.1, 25.0],
			["valley", c - out * 500.0 + side * 500.0, c - out * 1800.0, 0.0, 40.0],
			["field", Vector2.ZERO, c, 0.08, 2.5]]:
		var e: Vector2 = v[1]
		var d: Vector2 = ((v[2] as Vector2) - e).normalized()
		cam.global_position = Vector3(e.x, world.crow_ground(e.x, e.y) + v[4], e.y)
		cam.rotation = Vector3(v[3], atan2(-d.x, -d.y), 0.0)
		cam.make_current()
		await _frames(45)
		_shot(dir, "77_climb_%s" % v[0])
		print("[climb] view %s: %.1f ms on the graphics card" % [v[0], RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())])


## --way=<dir>: walks the way up from in front of the gate at the mountain's
## foot to the lobby, sprinting, steering along the world's way_points(): it
## must never get stuck (6 s without reaching the next point) nor drop more
## than 3 m below the way. With a window it takes a picture every so often.
func _run_way(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _frames(60)
	var world := get_tree().current_scene
	var pts: PackedVector3Array = world.way_points() if world.has_method("way_points") else PackedVector3Array()
	if pts.size() < 2:
		print("[way] FAIL: no way")
		get_tree().quit(1)
		return
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
	print("[way] %d points, %.0f m, %.0f m up" % [pts.size(), total, pts[pts.size() - 1].y - pts[0].y])
	var shots := DisplayServer.get_name() != "headless"
	if shots: # walked headless already: here pictures of it, place by place
		await _way_shots(dir, pts, world)
		get_tree().quit()
		return
	var part: PackedStringArray = _args.get("waypart", "1/1").split("/") # "2/4": only the second quarter of its length
	var share := total / part[1].to_int()
	var along := 0.0
	var i0 := 0
	var i1 := pts.size() - 1
	for i in range(1, pts.size()):
		along += pts[i].distance_to(pts[i - 1])
		if along <= share * (part[0].to_int() - 1):
			i0 = i
		if along >= share * part[0].to_int() + 5.0: # a little into the next part
			i1 = i
			break
	pts = pts.slice(i0, i1 + 1)
	var rig := _rig()
	var p: Player = FX.player
	p.global_position = pts[0] + Vector3.UP * 0.3
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	await _physics_frames(30)
	var idx := 0
	var since := 0 # physics frames since the last point reached
	var frames := 0
	var walked := 0.0
	var next_shot := 0.0
	var next_report := 0.0
	var worst := 0.0 # lowest below the way
	var last := p.global_position
	var ok := true
	Input.action_press("move_forward")
	Input.action_press("sprint")
	while idx < pts.size() - 1:
		var q := p.global_position
		var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z)
		# how far along: the nearest of the next points
		var best := idx
		for j in range(idx, mini(idx + 40, pts.size())):
			if q.distance_squared_to(pts[j]) < q.distance_squared_to(pts[best]):
				best = j
		if best > idx:
			idx = best
			since = 0
		if idx >= pts.size() - 1 or q.distance_to(pts[pts.size() - 1]) < 1.0:
			break
		# the point ahead to steer for, ~2.5 m on
		var k := idx + 1
		while k < pts.size() - 1 and flat.call(q).distance_to(flat.call(pts[k])) < 2.5:
			k += 1
		var d: Vector2 = flat.call(pts[k]) - flat.call(q)
		var yaw := atan2(-d.x, -d.y)
		rig.set_view(1, yaw, -0.08)
		p.body.rotation.y = yaw
		await get_tree().physics_frame
		frames += 1
		since += 1
		q = p.global_position
		if absf(q.y - last.y) > 3.0:
			print("[way] FAIL: jumped from %s to %s at point %d" % [last, q, idx])
			_way_overlap(p, last)
			ok = false
			break
		walked += Vector2(q.x - last.x, q.z - last.z).length()
		last = q
		var way_y := lerpf(pts[idx].y, pts[mini(idx + 1, pts.size() - 1)].y, 0.5)
		worst = minf(worst, q.y - way_y)
		if q.y < way_y - 3.0:
			print("[way] FAIL: fell at point %d/%d %s (way at %.1f, here %.1f)" % [idx, pts.size(), q, way_y, q.y])
			_way_probe(p, pts[k])
			ok = false
			break
		if since >= 120 and since % 60 == 0:
			print("[way]   slow: at %s, point %d %s, next %s, steering for %d %s, velocity %s" % [q, idx, pts[idx], pts[idx + 1], k, pts[k], p.velocity])
		if since > 360:
			print("[way] FAIL: stuck at point %d/%d %s, heading for %s" % [idx, pts.size(), q, pts[k]])
			_way_probe(p, pts[k])
			ok = false
			break
		if walked >= next_report:
			print("[way] %4.0f m  point %d/%d  at %s  %.1f above the way" % [walked, idx, pts.size(), q, q.y - way_y])
			next_report += 100.0 if walked < 3150.0 else 5.0
		if shots and walked >= next_shot:
			_shot(dir, "80_way_%04d" % int(walked))
			next_shot += 120.0
	Input.action_release("move_forward")
	Input.action_release("sprint")
	await _physics_frames(30)
	var end := p.global_position
	var lobby: Vector3 = world.get("_lobby").start_global() if world.get("_lobby") else end
	print("[way] %s: %.0f m walked in %.0f s, lowest %.1f below the way, ends %s, %.1f m from the lobby start, on floor %s" % [
		"PASSED" if ok else "FAILED", walked, frames / 60.0, -worst, end, end.distance_to(lobby), p.is_on_floor()])
	if shots:
		rig.set_view(1, p.body.rotation.y + PI, -0.1)
		await _frames(40)
		_shot(dir, "81_way_lobby_back")
	get_tree().quit(0 if ok else 1)


## What is round the player: what it stands on, what is ahead toward `to`.
func _way_probe(p: Node3D, to: Vector3) -> void:
	var space := p.get_world_3d().direct_space_state
	var q := p.global_position
	var flat := Vector3(to.x - q.x, 0.0, to.z - q.z).normalized()
	var w := get_tree().current_scene
	if w.has_method("crow_ground"):
		print("[way]   the world says the ground is at %.2f here" % w.crow_ground(q.x, q.z))
	for ray in [["down", q + Vector3.UP * 0.5, q + Vector3.DOWN * 6.0],
			["ahead knee", q + Vector3.UP * 0.4, q + Vector3.UP * 0.4 + flat * 3.0],
			["ahead chest", q + Vector3.UP * 1.3, q + Vector3.UP * 1.3 + flat * 3.0],
			["ahead foot", q + Vector3.UP * 0.1, q + Vector3.UP * 0.1 + flat * 3.0],
			["up", q + Vector3.UP * 1.0, q + Vector3.UP * 8.0]]:
		var params := PhysicsRayQueryParameters3D.create(ray[1], ray[2])
		params.exclude = [p.get_rid()]
		var hit := space.intersect_ray(params)
		if hit.is_empty():
			print("[way]   %s: nothing" % ray[0])
		else:
			var col: Node = hit.collider
			var cs: Node = col.shape_owner_get_owner(col.shape_find_owner(hit.shape)) if col is CollisionObject3D else null
			print("[way]   %s: %s / %s (%s at %s) at %s, normal %s" % [ray[0], col.get_path(), cs.name if cs else "?", (cs as CollisionShape3D).shape.get_class() if cs is CollisionShape3D else "?", (cs as Node3D).position if cs is Node3D else Vector3.ZERO, hit.position, hit.normal])
			if ray[0] == "down" and col is Node3D:
				print("[way]   (that is at %s in its own space)" % (col as Node3D).to_local(hit.position))


## Which shapes a player standing at `at` would be inside.
func _way_overlap(p: CollisionObject3D, at: Vector3) -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = cap
	params.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.92)
	params.exclude = [p.get_rid()]
	for hit in p.get_world_3d().direct_space_state.intersect_shape(params, 16):
		var col: Node = hit.collider
		var cs: Node = col.shape_owner_get_owner(col.shape_find_owner(hit.shape)) if col is CollisionObject3D else null
		var sh: Shape3D = (cs as CollisionShape3D).shape if cs is CollisionShape3D else null
		print("[way]   inside %s / %s: %s %s at %s" % [col.get_path(), cs.name if cs else "?", sh.get_class() if sh else "?",
			(sh as BoxShape3D).size if sh is BoxShape3D else "", (col as Node3D).to_local((cs as Node3D).global_position) if cs is Node3D else Vector3.ZERO])


## Pictures along the way (with a window): the gate from outside, the
## tunnel, the hall, the second tower's stair and roof, the bridge, the
## ramp, coming out in the lobby and the start with the way up behind it.
func _way_shots(dir: String, pts: PackedVector3Array, world: Node) -> void:
	var rig := _rig()
	var p: Player = FX.player
	var tower: StoneTower = world.get("_tower")
	var n_tunnel: int = world.get("_tunnel").way_points().size()
	var n := pts.size()
	var tl := func(i: int) -> Vector3: return tower.to_local(pts[i])
	var twin_c: Vector3 = tower.twin_xf() * Vector3(0.0, 0.0, tower.twin_dist)
	var roof_y: float = -StoneTower.STOREY * StoneTower.WAY_BRIDGE_STOREY + 0.3
	var i_door := n_tunnel
	while i_door < n - 1 and Vector2(tl.call(i_door).x - twin_c.x, tl.call(i_door).z - twin_c.z).length() > 12.0:
		i_door += 1
	var i_roof := i_door
	while i_roof < n - 1 and tl.call(i_roof).y < roof_y - 0.2:
		i_roof += 1
	var i_facade := i_roof
	while i_facade < n - 1 and Vector2(tl.call(i_facade).x, tl.call(i_facade).z).length() > StoneTower.FACADE_WALL + 2.0:
		i_facade += 1
	var stand := func(label: String, i: int, look_ahead := 8, pitch := -0.1, turn := 0.0) -> void:
		var j := mini(i + look_ahead, n - 1)
		var d := pts[j] - pts[i]
		var yaw := atan2(-d.x, -d.z) + turn
		p.global_position = pts[i] + Vector3.UP * 0.1
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		rig.set_view(1, yaw, pitch)
		p.body.rotation.y = yaw
		await _physics_frames(20)
		await _frames(45)
		_shot(dir, "82_way_%s" % label)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 8000.0
	world.add_child(cam)
	var free := func(label: String, eye: Vector3, at: Vector3) -> void:
		cam.global_position = eye
		cam.look_at(at)
		cam.make_current()
		await _frames(60)
		_shot(dir, "82_way_%s" % label)
		cam.clear_current()
	var out := (pts[0] - pts[12]).normalized()
	await free.call("01_gate_far", pts[0] + out * 90.0 + Vector3.UP * 25.0, pts[8] + Vector3.UP * 6.0)
	await free.call("02_gate_near", pts[0] + out * 30.0 + Vector3.UP * 4.0 + out.cross(Vector3.UP) * 10.0, pts[8] + Vector3.UP * 4.0)
	await stand.call("03_gate_in", 4)
	await stand.call("04_gallery", 12 + int((n_tunnel - 12) * 0.12))
	await stand.call("05_tunnel_spiral", 12 + int((n_tunnel - 12) * 0.6))
	await stand.call("06_slot_up", n_tunnel - 10, 6, 0.05)
	var e: Vector3 = pts[n_tunnel - 1]
	await free.call("07_hall", e + Vector3.UP * 5.0 + (e - pts[i_door]).normalized() * 6.0, pts[i_door] + Vector3.UP * 4.0)
	await free.call("08_hall_wide", tower.to_global(Vector3(0.0, tower.hall().floor + 9.0, 0.0)), pts[i_door] + Vector3.UP * 3.0)
	await stand.call("09_twin_door", i_door - 6)
	await stand.call("10_twin_stair", (i_door + i_roof) / 2, 10, 0.15)
	await stand.call("11_twin_stair_up", i_roof - 30, 10, 0.35)
	await stand.call("12_twin_roof", i_roof + 3, 10, -0.05)
	await stand.call("13_bridge", (i_roof + i_facade) / 2 + 6, 10, -0.05)
	await stand.call("14_bridge_door", i_facade - 2, 6)
	await stand.call("15_ramp", i_facade + (n - i_facade) / 3, 10, 0.1)
	await stand.call("16_ramp_top", n - 30, 10, 0.15)
	await stand.call("17_lobby_out", n - 10, 6)
	var lobby = world.get("_lobby")
	if lobby:
		var s: Vector3 = lobby.start_global()
		p.global_position = s
		p.reset_physics_interpolation()
		var yaw: float = tower.global_rotation.y
		for v in [["18_spawn_front", 0.0, -0.1], ["19_spawn_back", PI, -0.2]]:
			rig.set_view(1, yaw + v[1], v[2])
			p.body.rotation.y = yaw + v[1]
			await _physics_frames(10)
			await _frames(45)
			_shot(dir, "82_way_%s" % v[0])
