extends Node
## Picture and speed settings of City of Life: cheaper contact shading, shorter
## shadows, coarser meshes far away, light fog and the grade over the picture.
## Settings that belong to the whole game are put back when you leave.

## Toward the morning sun: low, ahead and to the right of where you arrive.
const SUN_DIR := Vector3(0.72, 0.24, 0.63)

var _lod := 1.0
var _grade: ShaderMaterial
var _sun_seen := 0.0


func _ready() -> void:
	var vp := get_viewport()
	_lod = vp.mesh_lod_threshold
	vp.mesh_lod_threshold = 2.5 # pixels of error allowed before a finer mesh is used
	# The contact shading was the biggest single cost (about 7 of 15 ms).
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, true, 0.5, 1, 40.0, 140.0)

	var world := get_parent()
	var sun: DirectionalLight3D = world.get_node("Sun")
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_split_1 = 0.22
	sun.directional_shadow_blend_splits = true
	sun.light_volumetric_fog_energy = 1.0
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized())
	sun.light_color = Color(1.0, 0.77, 0.52) # low and warm, late in the day
	sun.light_energy = 2.7
	sun.light_angular_distance = 0.6

	# Light thrown back by ground and mist: warm, from the other side, so the
	# shaded walls do not go grey. Cheap (no shadows), not part of the sky.
	var bounce := DirectionalLight3D.new()
	bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	bounce.light_color = Color(1.0, 0.82, 0.68)
	bounce.light_energy = 0.32
	bounce.light_specular = 0.0
	bounce.light_volumetric_fog_energy = 0.0
	bounce.shadow_enabled = false
	add_child(bounce)
	bounce.look_at_from_position(Vector3.ZERO, Vector3(0.8, -0.35, -0.4).normalized())

	var env: Environment = (world.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://worlds/monster/sky/morning.gdshader")
	sky_mat.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	# The shadows are lit by the sky itself, brighter from above and from the sun's
	# side: an even colour from everywhere would show no relief in them.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.55, 0.62, 0.8)
	env.ambient_light_sky_contribution = 0.8
	env.ambient_light_energy = 1.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.tonemap_white = 6.0
	env.ssao_radius = 1.6
	env.ssao_intensity = 3.0
	# Clear air up in the town, mist low down in the gorges and over the clouds,
	# lit warm toward the sun.
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.68, 0.68)
	env.fog_sun_scatter = 0.2
	env.fog_density = 0.00006
	env.fog_aerial_perspective = 0.1
	env.fog_sky_affect = 0.0
	env.fog_height = -40.0
	env.fog_height_density = 0.012
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0007
	env.volumetric_fog_albedo = Color(0.86, 0.84, 0.82)
	env.volumetric_fog_anisotropy = 0.5 # bright toward the sun: light shafts in the backlight
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_ambient_inject = 0.08
	env.volumetric_fog_sky_affect = 0.0
	# Light thrown from sunlit walls and ground into the shade, and the sky's
	# light kept out of archways and rooms.
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_energy = 3.1
	env.sdfgi_bounce_feedback = 0.4
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 0.95
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.06

	var layer := CanvasLayer.new()
	layer.layer = 1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/monster/post/grade.gdshader")
	rect.material = mat
	_grade = mat
	layer.add_child(rect)
	add_child(layer)


## The lens flare: where the sun stands in the picture, and whether anything
## (the creature, a house) is in front of it.
func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _grade == null:
		return
	var dir := SUN_DIR.normalized()
	var far := cam.global_position + dir * 1000.0
	var size := get_viewport().get_visible_rect().size
	var uv := Vector2(-2.0, -2.0)
	var seen := 0.0
	if not cam.is_position_behind(far):
		uv = cam.unproject_position(far) / size
		var off := (uv - Vector2(0.5, 0.5)).abs()
		if off.x < 0.65 and off.y < 0.65:
			var q := PhysicsRayQueryParameters3D.create(cam.global_position + dir * 1.0, cam.global_position + dir * 900.0, 1)
			if cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				seen = 1.0 - smoothstep(0.45, 0.65, maxf(off.x, off.y))
	_sun_seen = move_toward(_sun_seen, seen, delta * 5.0)
	_grade.set_shader_parameter("sun_uv", uv)
	_grade.set_shader_parameter("sun_amount", _sun_seen)


func _exit_tree() -> void:
	get_viewport().mesh_lod_threshold = _lod
	RenderingServer.environment_set_ssao_quality(
		ProjectSettings.get_setting("rendering/environment/ssao/quality"),
		ProjectSettings.get_setting("rendering/environment/ssao/half_size"),
		ProjectSettings.get_setting("rendering/environment/ssao/adaptive_target"),
		ProjectSettings.get_setting("rendering/environment/ssao/blur_passes"),
		ProjectSettings.get_setting("rendering/environment/ssao/fadeout_from"),
		ProjectSettings.get_setting("rendering/environment/ssao/fadeout_to"))
