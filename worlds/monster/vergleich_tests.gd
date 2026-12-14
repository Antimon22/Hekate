extends Node
## --vergleich=<dir> (with --world=monster): pictures from the ten cameras of the
## target images (Plan_City_of_Life_AAA.md), each beside its target, plus FPS
## and GPU time per view; then quit. The targets are read straight out of the
## zip (--ziel=<zip>, default E:/Downloads/Downloads.zip); without it only the
## game's pictures are saved. --nur=01,09 takes only those views.
## --kamera=x,y,z,lx,ly,lz,fov adds a view of your own (to find a camera).
## <dir>/spiel/<name>.png, <dir>/paar/<name>.jpg, <dir>/vergleich.jpg (all rows).

const ZIP := "E:/Downloads/Downloads.zip"
const W := 960 # width of one half of a pair
const H := 540

## name: [camera position, look at, fov]
const VIEWS := {
	"01_city": [Vector3(-130.0, 110.0, -160.0), Vector3(-60.0, 45.0, -85.0), 60.0],
	"02_sun": [Vector3(-112.0, 48.0, -135.0), Vector3(-40.0, 62.0, -72.0), 70.0],
	"03_front": [Vector3(-170.0, 55.0, -60.0), Vector3(-50.0, 50.0, -100.0), 65.0], # rough
	"04_side": [Vector3(-20.0, 40.0, -190.0), Vector3(-60.0, 45.0, -80.0), 65.0],
	"05_head": [Vector3(140.0, 50.0, -80.0), Vector3(-60.0, 55.0, -90.0), 65.0], # rough
	"06_whole": [Vector3(0.0, 170.0, 380.0), Vector3(0.0, 20.0, 0.0), 60.0],
	"07_stump": [Vector3(40.0, 60.0, 140.0), Vector3(110.0, 35.0, 20.0), 65.0], # rough
	"08_guts": [Vector3(-95.0, 25.0, 175.0), Vector3(-30.0, 10.0, 60.0), 70.0],
	"09_ivy": [Vector3(-60.0, 26.0, -135.0), Vector3(-50.0, 22.0, -105.0), 70.0],
	"10_start": [Vector3(-58.5, 1.4, -9.0), Vector3(-40.0, 6.0, -9.0), 70.0],
}

var dir := ""
var zip_path := ZIP
var only: PackedStringArray = []
var extra := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ziel="):
			zip_path = a.trim_prefix("--ziel=")
		if a.begins_with("--nur="):
			only = a.trim_prefix("--nur=").split(",")
		if a.begins_with("--kamera="): # extra view: x,y,z,look_x,look_y,look_z,fov
			var n := a.trim_prefix("--kamera=").split_floats(",")
			extra["xx_%d" % extra.size()] = [Vector3(n[0], n[1], n[2]), Vector3(n[3], n[4], n[5]), n[6]]
			only.append("xx")
	DirAccess.make_dir_recursive_absolute(dir + "/spiel")
	DirAccess.make_dir_recursive_absolute(dir + "/paar")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080)) # 1080p, as in the plan
	DebugOverlay.visible = false
	var vp := get_viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var targets := _read_targets()
	await _wait(5.0)
	# Again: the project opens maximized, sometimes after the first call.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await _wait(0.5)
	var world := get_parent()
	var cam := Camera3D.new()
	cam.far = 8000.0
	world.add_child(cam)
	cam.make_current()
	print("[vergleich] window %s, %d targets" % [vp.get_visible_rect().size, targets.size()])
	var rows: Array[Image] = []
	var views := VIEWS.merged(extra)
	for k: String in views:
		if not only.is_empty() and not only.has(k.left(2)):
			continue
		var v: Array = views[k]
		cam.global_position = v[0]
		cam.look_at(v[1])
		cam.fov = v[2]
		await _wait(2.5)
		var frames := 0
		var gpu := 0.0
		var t := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t < 1500000:
			await get_tree().process_frame
			frames += 1
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
		print("[vergleich] %-9s fps %3.0f  gpu %5.1f ms" % [k, frames / ((Time.get_ticks_usec() - t) / 1e6), gpu / frames])
		await RenderingServer.frame_post_draw
		var shot := vp.get_texture().get_image()
		shot.save_png("%s/spiel/%s.png" % [dir, k])
		var pair := Image.create(W * 2, H, false, Image.FORMAT_RGB8)
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(W, H, Image.INTERPOLATE_BILINEAR)
		pair.blit_rect(shot, Rect2i(0, 0, W, H), Vector2i.ZERO)
		if targets.has(k):
			var tg: Image = targets[k]
			pair.blit_rect(tg, Rect2i(0, 0, W, H), Vector2i(W, 0))
		pair.save_jpg("%s/paar/%s.jpg" % [dir, k], 0.85)
		rows.append(pair)
	if not rows.is_empty():
		var sheet := Image.create(W * 2, H * rows.size(), false, Image.FORMAT_RGB8)
		for i in rows.size():
			sheet.blit_rect(rows[i], Rect2i(0, 0, W * 2, H), Vector2i(0, H * i))
		sheet.resize(W, H * rows.size() / 2, Image.INTERPOLATE_BILINEAR)
		sheet.save_jpg(dir + "/vergleich.jpg", 0.85)
	print("[vergleich] done: %s" % dir)
	get_tree().quit()


## The target pictures by view name, scaled to one half of a pair.
func _read_targets() -> Dictionary:
	var out := {}
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		print("[vergleich] no zip at %s, pictures without targets" % zip_path)
		return out
	for f in zip.get_files():
		var name := f.get_file().get_basename()
		if not VIEWS.has(name):
			continue
		var img := Image.new()
		if img.load_jpg_from_buffer(zip.read_file(f)) != OK:
			continue
		img.convert(Image.FORMAT_RGB8)
		# Cut the target to 16:9 (they are a little taller), then scale.
		var h := int(img.get_width() * 9.0 / 16.0)
		if h < img.get_height():
			img = img.get_region(Rect2i(0, (img.get_height() - h) / 2, img.get_width(), h))
		img.resize(W, H, Image.INTERPOLATE_BILINEAR)
		out[name] = img
	zip.close()
	return out


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
