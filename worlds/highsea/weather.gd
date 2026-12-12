extends Node3D
## Highsea's weather: wind, clouds, and the storm (F1 calls it up and sends
## it away again). `storm` runs smoothly from 0 (fresh breeze, sun) to 1
## (gale: overcast, rain, lightning, high sea) over about 15 seconds; the
## world reads it for the waves and the boat. Everything else follows here:
## sky, sun, fog, rain, lightning and thunder, the sound.

const Waves := preload("res://worlds/highsea/waves.gd")
const RAMP := 15.0 ## seconds from calm to full storm

var env: Environment
var sun: DirectionalLight3D
var storm := 0.0 ## 0..1, eased
var wind_speed := 7.0 ## m/s, with gusts
var audio: AudioStreamPlayer
var _target := 0.0
var _lin := 0.0
var _sky: ShaderMaterial
var _rain: GPUParticles3D
var _flash_light: DirectionalLight3D
var _flash := 0.0
var _flashes: Array[float] = [] # times of the flickers still to come
var _next_bolt := 6.0
var _t := 0.0
var _gust := 0.0
var _label: Label
var _sun_energy := 1.4


func _ready() -> void:
	_sun_energy = sun.light_energy
	_sky = ShaderMaterial.new()
	_sky.shader = preload("res://worlds/highsea/sky.gdshader")
	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 5
	n.fractal_gain = 0.55
	var nt := NoiseTexture2D.new()
	nt.width = 512
	nt.height = 512
	nt.seamless = true
	nt.noise = n
	_sky.set_shader_parameter("cloud_noise", nt)
	var w := Waves.wind_dir()
	_sky.set_shader_parameter("wind", Vector2(w.x, w.z))
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky

	_flash_light = DirectionalLight3D.new()
	_flash_light.name = "Lightning"
	_flash_light.light_color = Color(0.8, 0.85, 1.0)
	_flash_light.light_energy = 0.0
	_flash_light.rotation = Vector3(-1.1, 0.8, 0.0)
	add_child(_flash_light)

	_make_rain()
	audio = preload("res://worlds/highsea/sea_audio.gd").new()
	audio.name = "Audio"
	add_child(audio)

	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.position.y = 60.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_label.add_theme_constant_override("outline_size", 8)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_label.modulate.a = 0.0
	layer.add_child(_label)


func storm_coming() -> bool:
	return _target > 0.5


## Co-op: where the storm stands (where it is heading, how far it has come).
func state() -> Array:
	return [_target, _lin]


## Take over another player's storm. A real change is announced as by F1;
## small differences are evened out quietly.
func apply_state(st: Array) -> void:
	if st.size() < 2:
		return
	var target := float(st[0])
	if absf(target - _target) > 0.5:
		set_storm(target > 0.5)
	_target = target
	if absf(float(st[1]) - _lin) > 0.02:
		_lin = move_toward(_lin, float(st[1]), 0.1) # glide over, no jump


## Call up the storm (true) or send it away (false).
func set_storm(on: bool) -> void:
	if on == storm_coming():
		return
	_target = 1.0 if on else 0.0
	_label.text = "Ein Sturm zieht auf …" if on else "Der Sturm legt sich …"
	var tw := create_tween()
	tw.tween_property(_label, "modulate:a", 1.0, 0.6)
	tw.tween_interval(2.5)
	tw.tween_property(_label, "modulate:a", 0.0, 1.5)
	if on:
		_next_bolt = 7.0


func _process(delta: float) -> void:
	_t += delta
	_lin = move_toward(_lin, _target, delta / RAMP)
	storm = smoothstep(0.0, 1.0, _lin)
	var s := storm
	# Wind with gusts.
	_gust = lerpf(_gust, sin(_t * 0.7) * 0.5 + sin(_t * 1.9 + 1.0) * 0.3 + sin(_t * 0.23) * 0.4, 1.0 - exp(-delta * 2.0))
	wind_speed = lerpf(7.0, 26.0, s) * (1.0 + _gust * lerpf(0.15, 0.25, s))

	# Light and air.
	sun.light_energy = lerpf(_sun_energy, 0.08, s)
	env.ambient_light_energy = lerpf(1.0, 0.55, s)
	env.fog_density = lerpf(0.0007, 0.011, s * s)
	env.fog_light_color = Color(0.62, 0.71, 0.79).lerp(Color(0.1, 0.11, 0.12), s)
	env.fog_sun_scatter = lerpf(0.15, 0.0, s)
	env.fog_sky_affect = lerpf(0.0, 0.75, s) # the horizon drowns in rain and spray
	_sky.set_shader_parameter("storm", s)
	_sky.set_shader_parameter("cloud_time", _t)

	# Rain follows the camera, upwind of it so the drops land around you.
	var rain := smoothstep(0.35, 0.8, s)
	_rain.amount_ratio = rain
	_rain.emitting = rain > 0.01
	var cam := get_viewport().get_camera_3d()
	if cam:
		_rain.global_position = cam.global_position + Vector3.UP * 14.0 - Waves.wind_dir() * 6.0
	var pm := _rain.process_material as ParticleProcessMaterial
	var drift := Waves.wind_dir() * (0.25 + wind_speed / 40.0)
	pm.direction = Vector3(drift.x, -1.0, drift.z).normalized()

	_lightning(delta, s)
	audio.wind = clampf(wind_speed / 28.0, 0.0, 1.0)
	audio.sea = s
	audio.rain = rain


func _lightning(delta: float, s: float) -> void:
	if s > 0.55:
		_next_bolt -= delta
		if _next_bolt <= 0.0:
			_next_bolt = randf_range(5.0, 14.0) / s
			var n := randi_range(2, 4)
			var at := 0.0
			_flashes.clear()
			for i in n:
				_flashes.append(_t + at)
				at += randf_range(0.06, 0.18)
			var near := randf()
			audio.thunder(lerpf(0.4, 4.5, 1.0 - near), lerpf(0.45, 1.0, near))
			_flash_light.rotation = Vector3(-randf_range(0.5, 1.2), randf() * TAU, 0.0)
	var target := 0.0
	for f in _flashes:
		if _t >= f and _t < f + 0.09:
			target = randf_range(0.7, 1.0)
	_flash = maxf(target, _flash - delta * 9.0)
	_flash_light.light_energy = _flash * 2.5
	_sky.set_shader_parameter("flash", _flash)


func _make_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 9000
	_rain.lifetime = 1.4
	_rain.local_coords = false
	_rain.emitting = false
	_rain.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 60, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(24.0, 2.0, 24.0)
	pm.direction = Vector3(0.3, -1.0, 0.0)
	pm.spread = 3.0
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3(0.0, -6.0, 0.0)
	pm.particle_flag_align_y = true
	_rain.process_material = pm
	# A drop: two crossed thin quads, long along Y (aligned with its velocity).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := 0.008
	var hh := 0.32
	for axis in [Vector3.RIGHT, Vector3.BACK]:
		var a: Vector3 = -axis * hw + Vector3.DOWN * hh
		var b: Vector3 = axis * hw + Vector3.DOWN * hh
		var c: Vector3 = axis * hw + Vector3.UP * hh
		var d: Vector3 = -axis * hw + Vector3.UP * hh
		for v in [a, b, c, a, c, d]:
			st.set_uv(Vector2(0.5, (v.y / hh) * 0.5 + 0.5))
			st.add_vertex(v)
	var mesh := st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.72, 0.78, 0.85, 0.28)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 1))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.5, 1.0)
	gt.fill_to = Vector2(0.5, 0.0)
	m.albedo_texture = gt
	mesh.surface_set_material(0, m)
	_rain.draw_pass_1 = mesh
	add_child(_rain)
