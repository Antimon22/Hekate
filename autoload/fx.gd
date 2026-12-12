extends Node
## The "effect bus": owns every global shader uniform (declared in project.godot
## under [shader_globals]) and updates them once per frame. Any shader can read
## them via `#include "res://shaders/include/fx_common.gdshaderinc"`.

## Set by the player when it enters the tree.
var player: CharacterBody3D
var trail: TrailMap ## trampled-grass memory (fx_interact_map)
## Set by the world. The moon in the sky and its light always share this direction.
var moon_light: DirectionalLight3D

## Camera shake request (0..1+); the camera rig listens.
signal shake(amount: float)

@export_group("Wind")
@export var wind_dir := Vector2(1.0, 0.35) ## base direction the wind blows toward
@export var wind_dynamic := true ## let strength and direction drift on their own
@export_range(0.0, 2.0) var wind_calm := 0.12 ## strength in the calmest moments
@export_range(0.0, 3.0) var wind_storm := 1.6 ## strength at the peak of a strong spell
@export var wind_change_seconds := 45.0 ## roughly how long one calm/strong cycle takes
@export_range(0.0, 60.0) var wind_veer_deg := 18.0 ## how far the direction wanders
@export var wave_speed_calm := 3.0 ## m/s the wind waves travel in calm wind
@export var wave_speed_storm := 9.0 ## m/s in the strongest wind

## Current values (read-only when wind_dynamic is on). Strength is 0..~2.
var wind_strength := 0.6
## Extra wind on top (a blast gust): set it, it dies away by itself.
var wind_boost := 0.0
var _base_wind := 0.6
var wind_dir_now := Vector2(1.0, 0.35)

var _time := 0.0
var _wind_noise: NoiseTexture2D
var _wind_curve := FastNoiseLite.new()
var _wind_scroll := Vector2.ZERO
var _wind_phase := 0.0
var _wind_img: Image
var _wind_wave := Vector2.ZERO # travelling wave offsets, in noise-texture units


func _ready() -> void:
	trail = TrailMap.new()
	trail.name = "TrailMap"
	add_child(trail)
	process_priority = 100 # run after gameplay nodes have moved this frame
	_wind_noise = NoiseTexture2D.new()
	_wind_noise.width = 256
	_wind_noise.height = 256
	_wind_noise.seamless = true
	_wind_noise.generate_mipmaps = true
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.012
	n.fractal_octaves = 3
	_wind_noise.noise = n
	_gp("fx_wind_noise", _wind_noise)
	# CPU copy of the noise so gameplay and audio can feel the same gusts/waves.
	_wind_noise.changed.connect(func() -> void: _wind_img = _wind_noise.get_image())

	_wind_curve.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_wind_curve.seed = randi()
	_wind_curve.fractal_type = FastNoiseLite.FRACTAL_NONE
	_wind_curve.frequency = 0.35


## Strength and direction drift slowly; scroll and flutter phase are
## integrated so changing strength never makes the grass jump.
func _update_wind(delta: float) -> void:
	var dir := wind_dir.normalized()
	if wind_dynamic:
		var t := _time / maxf(wind_change_seconds, 1.0)
		# 0..1, eased so there are real lulls and real strong spells.
		var s := clampf(_wind_curve.get_noise_1d(t) * 0.65 + 0.5, 0.0, 1.0)
		s = smoothstep(0.0, 1.0, s)
		_base_wind = lerpf(wind_calm, wind_storm, s)
		var veer := deg_to_rad(wind_veer_deg) * _wind_curve.get_noise_1d(t * 0.6 + 137.0)
		dir = dir.rotated(veer)
	wind_boost = maxf(wind_boost - delta * 0.18, 0.0) # a blast gust blows on ~10 s
	if wind_dynamic:
		wind_strength = _base_wind + wind_boost
	wind_dir_now = dir
	_wind_scroll += dir * (0.025 + 0.05 * wind_strength) * delta
	_wind_scroll = _wind_scroll.posmod(1.0) # the noise texture tiles
	_wind_phase = fmod(_wind_phase + delta * (0.6 + 0.9 * wind_strength), 6283.1853) # multiple of 2*PI
	_gp("fx_wind_dir", dir)
	_gp("fx_wind_strength", wind_strength)
	_gp("fx_wind_scroll", _wind_scroll)
	_gp("fx_wind_phase", _wind_phase)
	# Wind waves: gust fronts roll over the field at roughly wind speed.
	# Two noise scales (see fx_wind_wave in fx_common) so the bands do not repeat.
	var wave_speed := wave_speed_calm + (wave_speed_storm - wave_speed_calm) * clampf(wind_strength / wind_storm, 0.0, 1.0)
	_wind_wave = (_wind_wave + Vector2(0.035, 0.021) * wave_speed * delta).posmod(1.0)
	_gp("fx_wind_wave_offset", _wind_wave)


func _process(delta: float) -> void:
	_time = fmod(_time + delta, 3600.0) # keep float precision in shaders
	_gp("fx_time", _time)
	_update_wind(delta)

	var cam := get_viewport().get_camera_3d()
	if cam:
		_gp("fx_camera_pos", cam.global_position)

	if is_instance_valid(player) and player.is_inside_tree():
		_gp("fx_player_pos", player.get_global_transform_interpolated().origin)
		_gp("fx_player_vel", player.velocity)

	if is_instance_valid(moon_light) and moon_light.is_inside_tree():
		# +Z of the light's basis points back toward the light source (the moon).
		_gp("fx_moon_dir", moon_light.global_basis.z.normalized())
		_gp("fx_moon_color", moon_light.light_color * moon_light.light_energy)


## Co-op: everything the wind follows, so a joining game can blow the same
## gusts as the host (Net sends it on connect).
func wind_state() -> Array:
	return [_wind_curve.seed, _time, _wind_scroll, _wind_phase, _wind_wave, wind_boost]


func set_wind_state(s: Array) -> void:
	_wind_curve.seed = int(s[0])
	_time = float(s[1])
	_wind_scroll = s[2]
	_wind_phase = float(s[3])
	_wind_wave = s[4]
	wind_boost = float(s[5])


## Direction from the world toward the moon.
func moon_dir() -> Vector3:
	if is_instance_valid(moon_light) and moon_light.is_inside_tree():
		return moon_light.global_basis.z.normalized()
	return Vector3(0, 0.4, 1).normalized()


## Spare channel for one-shot world events (shockwaves, reveals, ...).
## xyz = world position, w = start time (compare against fx_time in shaders).
func pulse(world_pos: Vector3) -> void:
	_gp("fx_pulse", Vector4(world_pos.x, world_pos.y, world_pos.z, _time))


func _gp(param: StringName, value: Variant) -> void:
	RenderingServer.global_shader_parameter_set(param, value)


## Gust strength at a world position, same as fx_wind_gust() in shaders (0..1).
func wind_gust_at(xz: Vector2) -> float:
	return _noise_at(xz * 0.012 - _wind_scroll)


## Wind-wave crest at a world position, same as fx_wind_wave() in shaders (0..1).
func wind_wave_at(xz: Vector2) -> float:
	var d := wind_dir_now
	var along := xz.dot(d)
	var across := xz.dot(Vector2(-d.y, d.x))
	var a := _noise_at(Vector2(along * 0.035 - _wind_wave.x, across * 0.009))
	var b := _noise_at(Vector2(along * 0.021 - _wind_wave.y + 0.37, across * 0.006 + 0.61))
	var w := a * 0.6 + b * 0.4
	return smoothstep(0.5, 0.78, w) * smoothstep(0.08, 0.7, wind_strength)


## Bilinear, repeating sample of the wind noise (uv in texture units).
func _noise_at(uv: Vector2) -> float:
	if _wind_img == null:
		return 0.5
	var s := _wind_img.get_width()
	var p := Vector2(fposmod(uv.x, 1.0), fposmod(uv.y, 1.0)) * s - Vector2(0.5, 0.5)
	var x0 := int(floor(p.x)); var y0 := int(floor(p.y))
	var fx := p.x - x0; var fy := p.y - y0
	var c00 := _wind_img.get_pixel(posmod(x0, s), posmod(y0, s)).r
	var c10 := _wind_img.get_pixel(posmod(x0 + 1, s), posmod(y0, s)).r
	var c01 := _wind_img.get_pixel(posmod(x0, s), posmod(y0 + 1, s)).r
	var c11 := _wind_img.get_pixel(posmod(x0 + 1, s), posmod(y0 + 1, s)).r
	return lerpf(lerpf(c00, c10, fx), lerpf(c01, c11, fx), fy)