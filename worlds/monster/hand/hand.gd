extends Node3D
## His shackled hand closes to a fist now and then: slowly, the little finger
## first, the thumb last; a moment's strain, then it snaps shut with a dull bang
## and a light shock wave, and opens again. The skin bends in the shaders, the
## collision rides along (hand_rig.gd), so one can stand on the moving fingers.
## Whoever is in the palm when it shuts slips out toward the wrist.

const OPEN := 8.0 ## seconds
const CLOSE := 6.5
const HOLD := 4.0
const REOPEN := 6.5
const ROUND := OPEN + CLOSE + HOLD + REOPEN
const STRAIN := 0.82 ## of CLOSE: until here it only draws together
const FIST := Vector3(-147, 41, -5)
const REACH := 48.0 ## metres of the shock wave

var giant: GefesselterGott
var materials: Array[ShaderMaterial] = []
var grip := 0.0
var held := -1.0 ## --hand=0.6: stays like this (for pictures)

var _rig := GiantHand.new()
var _shown := GiantHand.new()
var _bodies: Array[AnimatableBody3D] = []
var _which: Array[Vector2i] = []
var _t := 0.0
var _grip_before := 0.0
var _t_before := 0.0
var _move := AudioStreamPlayer3D.new()
var _bang := AudioStreamPlayer3D.new()
var _wave := MeshInstance3D.new()
var _wave_mat := ShaderMaterial.new()
var _wave_age := 9.0
var _dust: GPUParticles3D
var _slipping := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hand="):
			held = a.trim_prefix("--hand=").to_float()
	if Net.is_online(): # everybody sees the same hand
		_t = fmod(Time.get_unix_time_from_system(), ROUND)
	for b: AnimatableBody3D in giant.find_children("Hand_*", "AnimatableBody3D", true, false):
		var n := b.name.split("_")
		_bodies.append(b)
		_which.append(Vector2i(int(n[1]), int(n[2])))
	for mi: MeshInstance3D in giant.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh and (mi.global_transform * mi.get_aabb()).position.x < GiantHand.EDGE:
			mi.extra_cull_margin = maxf(mi.extra_cull_margin, 45.0)
	for m in materials:
		m.set_shader_parameter("hand_alive", 1.0)
	for p: AudioStreamPlayer3D in [_move, _bang]:
		p.position = FIST
		p.max_distance = 260.0
		p.attenuation_filter_cutoff_hz = 6000.0
		add_child(p)
	_move.unit_size = 22.0
	_move.volume_db = -9.0
	_bang.unit_size = 30.0
	_bang.stream = preload("res://worlds/monster/hand/fist_bang.wav")
	_build_wave()
	_build_dust()


## 0 open .. 1 shut at second `t` of the round.
static func grip_at(t: float) -> float:
	t -= OPEN
	if t < 0.0:
		return 0.0
	if t < CLOSE:
		var x := t / CLOSE
		if x < STRAIN:
			return 0.8 * smoothstep(0.0, 1.0, x / STRAIN)
		var y := (x - STRAIN) / (1.0 - STRAIN)
		return 0.8 + 0.03 * smoothstep(0.0, 0.6, y) + 0.17 * pow(y, 4.0)
	t -= CLOSE + HOLD
	return 1.0 - smoothstep(0.0, REOPEN, t)


func _physics_process(delta: float) -> void:
	_t_before = _t
	_grip_before = grip
	_t += delta
	var c := fmod(_t, ROUND)
	var b := fmod(_t_before, ROUND)
	grip = grip_at(c) if held < 0.0 else held
	_rig.pose(grip, _t * 0.8, 1.0 if held < 0.0 else 0.0)
	for i in _bodies.size():
		_bodies[i].global_transform = _rig.slice(_which[i].x, _which[i].y)
	if held < 0.0:
		if b < OPEN and c >= OPEN:
			_play_move(preload("res://worlds/monster/hand/hand_close.wav"))
		elif b < OPEN + CLOSE + HOLD and c >= OPEN + CLOSE + HOLD:
			_play_move(preload("res://worlds/monster/hand/hand_open.wav"))
		if b < OPEN + CLOSE and c >= OPEN + CLOSE:
			_shut()
	_spare_player(delta)


func _process(delta: float) -> void:
	# Between two physics steps, as everything that moves with them.
	var k := Engine.get_physics_interpolation_fraction()
	_shown.pose(lerpf(_grip_before, grip, k), lerpf(_t_before, _t, k) * 0.8, 1.0 if held < 0.0 else 0.0)
	for m in materials:
		m.set_shader_parameter("hand_turns", _shown.turns)
		m.set_shader_parameter("hand_places", _shown.places)
	if _wave_age < 1.3:
		_wave_age += delta
		var x := clampf(_wave_age / 1.3, 0.0, 1.0)
		_wave.scale = Vector3.ONE * lerpf(12.0, REACH, 1.0 - pow(1.0 - x, 2.2))
		_wave_mat.set_shader_parameter("strength", 1.0 - x)
		_wave.visible = _wave_age < 1.3


func _play_move(stream: AudioStream) -> void:
	_move.stream = stream
	_move.pitch_scale = randf_range(0.94, 1.05)
	_move.play()


func _shut() -> void:
	_bang.pitch_scale = randf_range(0.94, 1.04)
	_bang.play()
	_wave_age = 0.0
	_dust.restart()
	_dust.emitting = true
	giant.strands.push(FIST, 60.0, 0.5)
	var p := _player()
	if p == null:
		return
	var off := p.global_position + Vector3.UP - FIST
	var near := 1.0 - clampf(off.length() / REACH, 0.0, 1.0)
	if near > 0.0:
		FX.shake.emit(0.25 + 0.45 * near)
		if p.visible and p.is_physics_processing():
			var away := Vector3(off.x, 0.0, off.z).normalized()
			p.velocity += (away * 6.0 + Vector3.UP * 2.5) * near


func _player() -> Player:
	return get_parent().get_node_or_null("Player") as Player


## Nobody is crushed: while the last gap closes the palm lets you slip out.
func _spare_player(delta: float) -> void:
	var p := _player()
	if p == null:
		return
	if _slipping > 0.0:
		_slipping -= delta
		if _slipping <= 0.0:
			for b in _bodies:
				p.remove_collision_exception_with(b)
		return
	var at := p.global_position + Vector3.UP
	var c := fmod(_t, ROUND)
	if c > OPEN + CLOSE * 0.55 and c < OPEN + CLOSE + HOLD and AABB(Vector3(-153, 27, -30), Vector3(24, 17, 46)).has_point(at):
		# Only where the fingers come down, not on top of them.
		var up := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.UP * 9.0, _bodies[0].collision_layer, [p.get_rid()]))
		if up.is_empty() or not up.collider in _bodies:
			return
		for b in _bodies:
			p.add_collision_exception_with(b)
		_slipping = 1.1
		p.velocity = Vector3(17.0, 6.5, 0.0)


func _build_wave() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 48
	ball.rings = 24
	_wave.mesh = ball
	_wave_mat.shader = preload("res://worlds/monster/hand/wave.gdshader")
	_wave.material_override = _wave_mat
	_wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wave.position = FIST
	_wave.visible = false
	add_child(_wave)


## Dust and grit jump out of the folds.
func _build_dust() -> void:
	_dust = GPUParticles3D.new()
	_dust.position = FIST
	_dust.amount = 130
	_dust.lifetime = 3.2
	_dust.one_shot = true
	_dust.explosiveness = 0.95
	_dust.emitting = false
	_dust.visibility_aabb = AABB(Vector3(-45, -30, -45), Vector3(90, 60, 90))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	m.emission_ring_axis = Vector3.UP
	m.emission_ring_radius = 15.0
	m.emission_ring_inner_radius = 9.0
	m.emission_ring_height = 9.0
	m.direction = Vector3.UP
	m.spread = 70.0
	m.initial_velocity_min = 0.5
	m.initial_velocity_max = 2.5
	m.radial_velocity_min = 7.0
	m.radial_velocity_max = 15.0
	var ease := CurveTexture.new()
	ease.curve = Curve.new()
	ease.curve.add_point(Vector2(0, 1))
	ease.curve.add_point(Vector2(0.35, 0.12))
	ease.curve.add_point(Vector2(1, 0.02))
	m.radial_velocity_curve = ease
	m.gravity = Vector3(0, -0.7, 0)
	m.scale_min = 2.5
	m.scale_max = 6.0
	var grow := CurveTexture.new()
	grow.curve = Curve.new()
	grow.curve.add_point(Vector2(0, 0.25))
	grow.curve.add_point(Vector2(1, 1))
	m.scale_curve = grow
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0.0, 0.08, 1.0])
	fade.gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.34), Color(1, 1, 1, 0)])
	m.color_ramp = fade
	m.angle_max = 360.0
	_dust.process_material = m
	var puff := QuadMesh.new()
	var look := StandardMaterial3D.new()
	var round_ := GradientTexture2D.new()
	round_.gradient = Gradient.new()
	round_.gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	round_.fill = GradientTexture2D.FILL_RADIAL
	round_.fill_from = Vector2(0.5, 0.5)
	round_.fill_to = Vector2(0.5, 0.0)
	look.albedo_texture = round_
	look.albedo_color = Color(0.5, 0.44, 0.36)
	look.vertex_color_use_as_albedo = true
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.billboard_keep_scale = true
	look.roughness = 1.0
	look.proximity_fade_enabled = true
	look.proximity_fade_distance = 2.0
	puff.material = look
	_dust.draw_pass_1 = puff
	add_child(_dust)
