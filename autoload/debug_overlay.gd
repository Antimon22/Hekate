extends CanvasLayer
## F5 toggles a small performance/debug readout.

var _label: Label
var _accum := 0.0

## F7 cycles anti-aliasing modes to compare them in motion. The grass is
## animated in its vertex shader, which temporal methods cannot track, so
## they may smear swaying blades; in practice TAA + MSAA 2x looked best.
const AA_MODES := ["MSAA 4x", "MSAA 4x + SMAA", "TAA + MSAA 2x", "FSR2 (native)", "Off"]
const DEFAULT_AA := 2 ## matches project.godot (TAA + MSAA 2x)
var aa_mode := DEFAULT_AA
## F9: FSR 2 upscaling on/off (the 3D picture is rendered smaller and scaled up:
## faster, a little softer).
const UPSCALE := 0.67
var upscaling := false


func _ready() -> void:
	layer = 100
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.55)
	style.set_content_margin_all(8)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	panel.add_child(_label)
	add_child(panel)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		visible = not visible
	elif event.is_action_pressed("cycle_aa"):
		set_aa_mode((aa_mode + 1) % AA_MODES.size())
		print("AA: ", AA_MODES[aa_mode])
	elif event.is_action_pressed("upscale") and not event.is_echo():
		set_upscaling(not upscaling)
		Profiles.show_toast("FSR 2: %s" % ("an" if upscaling else "aus"))
		print("FSR 2: ", upscaling)
	elif event.is_action_pressed("toggle_fullscreen"):
		var w := get_window()
		w.mode = Window.MODE_MAXIMIZED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN


func set_aa_mode(mode: int) -> void:
	aa_mode = mode
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_4X, Viewport.MSAA_4X, Viewport.MSAA_2X, Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED][mode]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if mode == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = mode == 2
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if mode == 3 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0
	upscaling = false


func set_upscaling(on: bool) -> void:
	set_aa_mode(aa_mode) # back to the chosen anti-aliasing first
	if not on:
		return
	var vp := get_viewport()
	vp.use_taa = false # FSR 2 brings its own
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.scaling_3d_scale = UPSCALE
	upscaling = true


func _process(delta: float) -> void:
	_accum += delta
	if not visible or _accum < 0.25:
		return
	_accum = 0.0
	var lines := PackedStringArray()
	lines.append("FPS %d   (%.2f ms)" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second())])
	lines.append("Draw calls %d   Primitives %s" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		String.num_scientific(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
	lines.append("VRAM %.0f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
	lines.append("Wind %.2f   dir %.0f°" % [FX.wind_strength, rad_to_deg(FX.wind_dir_now.angle())])
	var p := FX.player
	if is_instance_valid(p) and p.is_inside_tree(): # not while the world changes
		var hv := Vector2(p.velocity.x, p.velocity.z).length()
		lines.append("Pos %.1f, %.1f, %.1f   Speed %.1f m/s" % [p.global_position.x, p.global_position.y, p.global_position.z, hv])
	lines.append("AA %s" % AA_MODES[aa_mode])
	lines.append("[1] fly as a bird  [F3] look at hands  [F4] crow  [F5] hide  [V] camera  [F6] free camera  [F7] anti-aliasing  [F9] FSR 2  [K] key home  [N] multiplayer  [P] profile  [LMB/E] spider: thread/climb  [Esc] free mouse")
	_label.text = "\n".join(lines)
