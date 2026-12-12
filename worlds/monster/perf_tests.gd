extends Node
## --perf (with --world=monster): frame time, GPU time, triangles and draw
## calls at fixed viewpoints. --perfshots=<dir> also saves a picture of each.
## --perfoff=<feature,..> switches things off to see what they cost.

const VIEWS := {
	"start": [Vector3(-58.5, 1.4, -9.0), Vector3(-40.0, 6.0, -9.0)],
	"street": [Vector3(-55.5, 43.6, -108.5), Vector3(0.0, 46.0, -100.0)],
	"top": [Vector3(16.0, 56.0, -105.0), Vector3(-30.0, 30.0, 0.0)],
	"guts": [Vector3(-95.0, 25.0, 175.0), Vector3(-30.0, 10.0, 60.0)],
	"whole": [Vector3(0.0, 170.0, 380.0), Vector3(0.0, 20.0, 0.0)],
	"sun": [Vector3(-112.0, 48.0, -135.0), Vector3(-40.0, 62.0, -72.0)],
	"ivy": [Vector3(-60.0, 26.0, -135.0), Vector3(-50.0, 22.0, -105.0)],
}

var dir := ""


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DebugOverlay.visible = false
	var vp := get_viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	await _wait(5.0)
	var world := get_parent()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perfoff="):
			_switch_off(world, a.trim_prefix("--perfoff=").split(","))
	var cam := Camera3D.new()
	cam.far = 8000.0
	cam.fov = 70.0
	world.add_child(cam)
	cam.make_current()
	print("[perf] window %s" % vp.get_visible_rect().size)
	var views := VIEWS.duplicate()
	# Close in front of one leaf card of the ivy and one of the bushes.
	for kind: String in ["Ranken", "Pflanzen"]:
		for mi: MeshInstance3D in world.get_node("Giant").find_children(kind + "*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			var arr := mi.mesh.surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var at := mi.global_transform * ((v[0] + v[3]) * 0.5)
			var n: Vector3 = mi.global_basis * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array)[0]
			views["leaf_" + kind] = [at + n * 2.6 + Vector3.UP * 0.5, at]
			break
	for k in views:
		cam.global_position = views[k][0]
		cam.look_at(views[k][1])
		await _wait(2.0)
		var frames := 0
		var gpu := 0.0
		var t := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t < 2000000:
			await get_tree().process_frame
			frames += 1
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
		print("[perf] %-7s fps %3.0f  gpu %5.1f ms  tris %5.1f M  draws %d" % [k,
			frames / ((Time.get_ticks_usec() - t) / 1e6), gpu / frames,
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		if not dir.is_empty():
			await RenderingServer.frame_post_draw
			vp.get_texture().get_image().save_png("%s/%s.png" % [dir, k])
	get_tree().quit()


func _switch_off(world: Node, what: PackedStringArray) -> void:
	var env: Environment = world.get_node("WorldEnvironment").environment
	for w in what:
		match w:
			"shadows": world.get_node("Sun").shadow_enabled = false
			"ssao": env.ssao_enabled = false
			"blood": world.get_node("Blood").visible = false
			"giant": world.get_node("Giant").visible = false
			"taa":
				get_viewport().use_taa = false
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			"lights":
				for l in world.find_children("*", "OmniLight3D", true, false):
					l.visible = false


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
