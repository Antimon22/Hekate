class_name Meteor
extends Node3D
## A bright red meteor (F1): appears far off and high to one side, sweeps
## across the sky in front of the viewer on a long falling curve (~16 s) and
## dives into a low part of the field ahead. While it
## burns it outshines everything (moon, stars and haze fade, the land turns
## red); it lands with a flash, a fireball, a glowing shock ring and a
## shockwave through the grass, rolling dust, dark smoke, and a glowing,
## scorched crater that slowly cools.
##
## Effect-bus hooks: fx_meteor (sky glow + red ambient), FX.pulse (shockwave
## in grass/plants), FX.shake (camera).

signal impacted(at: Vector3)

@export var flight_time := 16.0
@export var color := Color(1.0, 0.1, 0.04)
## Head light, scaled so the red light reaching the field stays strong all the
## way (energy x distance^0.45 cancels the light's fall-off): start .. impact.
@export var head_light_level := Vector2(2.6, 6.0)
@export var flash_energy := 380.0
@export var ember_energy := 16.0
@export var moon_dim := 0.9 ## how much of the moonlight it drowns out
@export var burn_radius := 12.5 ## grass burnt away around the impact (charred band beyond)
## Even pace along the curve (the lake glide) instead of speeding up as it falls.
var steady := false
var _trail_acc := 0.0 ## fractional trail fragments carried between frames

var from := Vector3.ZERO
var p1 := Vector3.ZERO ## path control points (cubic Bezier from -> p1 -> p2 -> to)
var p2 := Vector3.ZERO
var to := Vector3.ZERO

var _t := 0.0
var _impact_t := -1.0
var _head: Node3D
var _halo: MeshInstance3D
var _head_light: OmniLight3D
var _trail: GPUParticles3D
var _flame: GPUParticles3D
var _dust_train: GPUParticles3D
var _trail_low: GPUParticles3D
var _flash: OmniLight3D
var _ember: OmniLight3D
var _fireball: MeshInstance3D
var _decal: Decal
var _roar: AudioStreamPlayer
var _boom: AudioStreamPlayer
var _boom_delay := 0.0
var _quake: AudioStreamPlayer
var _underglow: OmniLight3D
var _quake_delay := -1.0
var _chunks: Array[Dictionary] = []
var _sparks: GPUParticles3D
var _shock: Decal
var _wave_dust: GPUParticles3D
var _spray: GPUParticles3D ## the pressure wave tearing spray off the lake
var _fires: Array[Dictionary] = [] ## burning patches: {light, energy, until}
var _boulder_smoke: GPUParticles3D ## smoke trailing behind the big boulders
## The lake sloshing after the blast (same wave as surge() in lake.gdshader).
const SLOSH_SPEED := 12.0
var _slosh_prev := -1.0 ## surge wave position along the lake axis last frame
var terrain: Terrain ## for the dust the pressure wave kicks up
## Speed of the pressure wave across the field (fx_shockwave in fx_common must match).
const WAVE_SPEED := 70.0
var _moon: DirectionalLight3D
var _moon_energy := 0.0
var _core_mat: StandardMaterial3D
var _halo_mat: StandardMaterial3D


## Pick a path the camera can watch: it appears ~4-5 km away, high up and off
## to one side, and sweeps across the sky in front of the viewer on a long,
## steadily falling curve (a cubic Bezier that only ever goes down and onward,
## never back), then dives into the lowest ground it can find 150-280 m ahead.
## Seen from the ground the far part moves slowly and draws a big arc; the
## last part comes in fast.
static func aimed_from(cam: Camera3D, terrain: Terrain) -> Meteor:
	var m := Meteor.new()
	m.terrain = terrain
	var eye := cam.global_position
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	m.to = _low_spot(eye, fwd, terrain)
	# It travels toward +side (from the left or from the right).
	var side := fwd.cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	var up := Vector3.UP
	# Start: ~50 deg to the side, ~24 deg up, ~5 km away.
	m.from = eye + fwd * randf_range(3000.0, 3400.0) - side * randf_range(4000.0, 4400.0) + up * randf_range(2300.0, 2500.0)
	# p1 a little beyond the landing spot, well off to the side: the last stretch
	# crosses the view broadside at a shallow ~25 deg instead of coming at you
	# (which on screen looks like a sudden plunge).
	var dto := Vector2(m.to.x - eye.x, m.to.z - eye.z).length()
	m.p1 = eye + fwd * (dto + 1000.0) - side * 1300.0 + up * 900.0
	# p2 on the line p1 -> to: the bend is all high up, it comes in straight at ~30 deg.
	m.p2 = m.to + (m.p1 - m.to) * 0.4
	return m


## Over the lake: it comes in from the right, glides down along one straight
## ground track (no turns: every control point lies in the same vertical
## plane), skims low across the whole lake and lands in the grass on the
## viewer's left. Low, because the lake only mirrors it from the spawn hill
## while it is within a few tens of metres of the water. Falls back to
## aimed_from() when there is no lake or no dry landing spot.
static func over_lake(cam: Camera3D, terrain: Terrain) -> Meteor:
	if not terrain.lake_enabled or terrain.water_level == -INF:
		return aimed_from(cam, terrain)
	var eye := cam.global_position
	var e2 := Vector2(eye.x, eye.z)
	var fwd := (terrain.lake_center - e2).normalized() # the viewer looking at the lake
	var right := Vector2(-fwd.y, fwd.x)
	var lim := terrain.size_m * 0.5 - 40.0
	# Landing: front-left of the viewer, on dry, fairly flat grass.
	var land := Vector2.INF
	for i in 60:
		var q := e2 + fwd.rotated(-deg_to_rad(randf_range(62.0, 78.0))) * randf_range(190.0, 260.0)
		if absf(q.x) > lim or absf(q.y) > lim:
			continue
		if terrain.lake_dn(q.x, q.y) < 1.2 or terrain.get_normal(q.x, q.y).y < 0.9:
			continue
		land = q
		break
	if land == Vector2.INF:
		return aimed_from(cam, terrain)
	# Ground track: from the landing spot back through the far half of the
	# lake and on out to the right.
	var through := terrain.lake_center + fwd * terrain.lake_radius * 0.5 # (far half: the entry stays in view)
	var back := (through - land).normalized()
	if back.dot(right) <= 0.0:
		return aimed_from(cam, terrain)
	var m := Meteor.new()
	m.terrain = terrain
	m.steady = true
	var w := terrain.water_level
	m.to = Vector3(land.x, terrain.get_height(land.x, land.y), land.y)
	var p := func(d: float, h: float) -> Vector3:
		var g := land + back * d
		return Vector3(g.x, w + h, g.y)
	# Enters at 20 deg, levels out to 7 deg at impact (the control points sit
	# on those two tangent lines; the far one is long, so it is fast up high
	# and slows into a low glide over the lake).
	var h_to := m.to.y - w
	var d0 := randf_range(6000.0, 6500.0)
	var h0 := randf_range(1700.0, 1900.0)
	var in_a := deg_to_rad(20.0)
	var out_a := deg_to_rad(7.0)
	var l1 := d0 * 0.42
	var l2 := 450.0
	m.from = p.call(d0, h0)
	m.p1 = p.call(d0 - l1 * cos(in_a), h0 - l1 * sin(in_a))
	m.p2 = p.call(l2 * cos(out_a), h_to + l2 * sin(out_a))
	return m


## Lowest of many random points ahead of the viewer (a hollow, not a crest),
## kept well inside the field.
static func _low_spot(eye: Vector3, fwd: Vector3, terrain: Terrain) -> Vector3:
	var lim := terrain.size_m * 0.5 - 40.0
	var best := Vector3.ZERO
	var best_h := INF
	for i in 80:
		var d := fwd.rotated(Vector3.UP, randf_range(-0.45, 0.45))
		var p := eye + d * randf_range(260.0, 340.0)
		p.x = clampf(p.x, -lim, lim)
		p.z = clampf(p.z, -lim, lim)
		var h := terrain.get_height(p.x, p.z)
		if h < best_h:
			best_h = h
			best = Vector3(p.x, h, p.z)
	return best


func _ready() -> void:
	top_level = true
	global_position = Vector3.ZERO
	_moon = FX.moon_light
	if p1 == Vector3.ZERO: # no curve given: a straight line
		p1 = from.lerp(to, 1.0 / 3.0)
		p2 = from.lerp(to, 2.0 / 3.0)
	if is_instance_valid(_moon):
		_moon_energy = _moon.light_energy
	_build_head()
	_roar = _player("meteor_roar", -40.0) # faded in by _fly()
	# Loop it for the whole flight (the WAV loop marker is not picked up on
	# import; night_audio.gd loops its sounds the same way).
	var rs := (_roar.stream as AudioStreamWAV).duplicate() as AudioStreamWAV
	rs.loop_mode = AudioStreamWAV.LOOP_FORWARD
	rs.loop_begin = 0
	rs.loop_end = int(rs.get_length() * rs.mix_rate)
	_roar.stream = rs
	_roar.play()


func _exit_tree() -> void:
	_set_dim(0.0)
	RenderingServer.global_shader_parameter_set("fx_meteor", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("fx_meteor_tail", Vector4.ZERO)


## 0 = normal night, 1 = the meteor outshines the moon.
func _set_dim(k: float) -> void:
	if is_instance_valid(_moon):
		_moon.light_energy = _moon_energy * (1.0 - moon_dim * clampf(k, 0.0, 1.0))



func _process(delta: float) -> void:
	_t += delta
	if _impact_t < 0.0:
		_fly()
	else:
		_after_impact(delta)
	_update_fragments()
	if not _fires.is_empty():
		_update_fires(_t - _impact_t)


# --- flight ---------------------------------------------------------------

func _path(s: float) -> Vector3:
	var k := 1.0 - s
	return from * (k * k * k) + p1 * (3.0 * k * k * s) + p2 * (3.0 * k * s * s) + to * (s * s * s)


func _fly() -> void:
	var u := clampf(_t / flight_time, 0.0, 1.0)
	# Speeds up as it falls: looks slow far up, comes in fast at the end.
	var s := u if steady else 0.55 * u + 0.45 * u * u
	var prev := _head.global_position
	var pos := _path(s)
	_head.global_position = pos
	# Ignition: it enters the air as a faint spark and brightens over ~5 s
	# (squared, so it stays faint for a while), then burns harder as it falls.
	var ign := smoothstep(0.0, 0.3, u)
	ign *= ign
	_emit_trail(prev, pos, ign)
	_maybe_break(u, s)
	_shed_small(u, s)
	var rise := ign
	_core_mat.emission_energy_multiplier = 22.0 * ign
	_halo_mat.albedo_color.a = ign
	var glow := rise * lerpf(0.8, 1.0, u * u)
	var level := lerpf(head_light_level.x, head_light_level.y, u * u)
	_head_light.light_energy = rise * level * pow(maxf(pos.distance_to(to), 30.0), 0.45)
	# Keep the halo about the same size on screen however far away it is.
	var cam := get_viewport().get_camera_3d()
	var dist := cam.global_position.distance_to(pos) if cam else 1000.0
	_halo.scale = Vector3.ONE * clampf(dist / 1500.0, 0.12, 4.5) * lerpf(0.2, 1.0, ign)
	# The core never shrinks below a few pixels (a sub-pixel sphere shimmers).
	_head.get_child(0).scale = Vector3.ONE * maxf(dist / 700.0, 1.0)
	# Roar: grows steadily as it comes closer (inverse distance), up to impact.
	_roar.volume_db = clampf(-16.0 + 20.0 * log(1200.0 / dist) / log(10.0), -34.0, 2.0) + linear_to_db(maxf(ign, 0.001))
	_set_dim(rise)
	RenderingServer.global_shader_parameter_set("fx_meteor", Vector4(pos.x, pos.y, pos.z, glow * 1.6))
	var tail := _path(maxf(s - 0.14, 0.0))
	RenderingServer.global_shader_parameter_set("fx_meteor_tail", Vector4(tail.x, tail.y, tail.z, 1.0))
	if u >= 1.0:
		_impact()


## Fill the stretch flown this frame with trail particles (it moves 10+ m per
## frame, so emitting only at the head would leave a dotted line).
func _emit_trail(a: Vector3, b: Vector3, bright: float) -> void:
	# While it ignites, leave out most fragments (the trail is additive, so a
	# thinner trail is a dimmer one; per-particle colour would be overridden by
	# the colour ramp).
	# (An even share of fragments, the fraction carried over to the next frame:
	# skipping them at random made the faint early trail flicker.)
	var want := clampf(a.distance_to(b) / 2.5, 1.0, 80.0) * bright + _trail_acc
	var n := int(want)
	_trail_acc = want - n
	for i in n:
		var p := a.lerp(b, (i + randf()) / n)
		# The train and its dust form up high; in the last ~45 m only the flame
		# (the crater smoke takes over from there).
		# Low down (close to the viewer) the train is made of much smaller puffs,
		# or its big soft dots would show as round blobs.
		var alt := p.y - to.y
		# (The low lake glide keeps its train almost down to the water.)
		var low_cut := 45.0
		if steady:
			alt = p.y - minf(to.y, terrain.water_level)
			low_cut = 3.0 if Vector2(p.x - to.x, p.z - to.z).length() > 25.0 else INF
		if alt > low_cut:
			var tr := _trail if alt > 250.0 else _trail_low
			tr.emit_particle(Transform3D(Basis(), p), Vector3.ZERO, Color.WHITE, Color.WHITE,
					GPUParticles3D.EMIT_FLAG_POSITION)
			if alt > 250.0 and i % 2 == 0:
				_dust_train.emit_particle(Transform3D(Basis(), p), Vector3.ZERO, Color.WHITE, Color.WHITE,
						GPUParticles3D.EMIT_FLAG_POSITION)
		_flame.emit_particle(Transform3D(Basis(), p), Vector3.ZERO, Color.WHITE, Color.WHITE,
				GPUParticles3D.EMIT_FLAG_POSITION)


func _build_head() -> void:
	_head = Node3D.new()
	add_child(_head)
	_head.global_position = from
	# Core: a small, white-hot centre.
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.5
	sm.height = 5.0
	core.mesh = sm
	_core_mat = _glow_mat(Color(1.0, 0.18, 0.07), 0.0)
	core.material_override = _core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head.add_child(core)
	# Halo: a big soft red glow card, always facing the camera.
	_halo = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(70.0, 70.0)
	_halo.mesh = q
	var hm := _sprite_mat(Color(2.0, 0.18, 0.07), false)
	hm.albedo_texture = _glow_tex()
	_halo.material_override = hm
	_halo_mat = hm
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head.add_child(_halo)
	# Light: red, reaching far, falling off slowly so the whole land turns red.
	_head_light = OmniLight3D.new()
	_head_light.light_color = color
	_head_light.omni_range = 9000.0 # it starts ~7 km out
	_head_light.omni_attenuation = 0.45
	_head_light.light_volumetric_fog_energy = 2.0
	_head.add_child(_head_light)
	# Trail: burning fragments left behind, fading from yellow-white to deep red.
	_trail = _particles(4000, 14.0, false) # glowing train: fades over ~14 s
	_trail.emitting = false # every particle is placed by _emit_trail()
	var pm := _trail.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 2.0
	pm.spread = 180.0
	pm.initial_velocity_min = 0.3 # barely drifts: the puffs stay together as one band
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0, -0.15, 0)
	pm.damping_min = 1.0
	pm.damping_max = 3.0
	pm.scale_min = 24.0
	pm.scale_max = 44.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	# (no scale_curve: a CurveTexture here made the particles vanish)
	pm.color_ramp = _ramp([
		[0.0, Color(2.0, 0.35, 0.12, 0.9)],
		[0.06, Color(1.2, 0.18, 0.06, 0.6)],
		[0.2, Color(0.35, 0.08, 0.025, 0.3)], # afterglow: dim sodium orange
		[0.6, Color(0.1, 0.025, 0.008, 0.15)],
		[1.0, Color(0.1, 0.02, 0.01, 0.0)]])
	var tm := _sprite_mat(Color(3.0, 3.0, 3.0), true)
	_trail.draw_pass_1.material = tm
	_head.add_child(_trail)
	_trail_low = _trail.duplicate()
	_trail_low.amount = 3000
	var lp := _trail.process_material.duplicate() as ParticleProcessMaterial
	lp.scale_min = 6.0
	lp.scale_max = 12.0
	lp.emission_sphere_radius = 1.0
	_trail_low.process_material = lp
	_head.add_child(_trail_low)
	# Flame tail: the burning head itself streams a short, white-hot plume that
	# cools to orange and red within a second (the long train above is what is
	# left glowing after it).
	_flame = _particles(3000, 0.9, false)
	_flame.emitting = false # placed by _emit_trail() too
	var fp := _flame.process_material as ParticleProcessMaterial
	fp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	fp.emission_sphere_radius = 1.5
	fp.spread = 180.0
	fp.initial_velocity_min = 0.5
	fp.initial_velocity_max = 4.0
	fp.scale_min = 22.0
	fp.scale_max = 40.0
	fp.color_ramp = _ramp([
		[0.0, Color(6.0, 4.5, 2.6, 1.0)],
		[0.2, Color(5.0, 1.8, 0.5, 0.9)],
		[0.55, Color(3.0, 0.5, 0.12, 0.6)],
		[1.0, Color(1.2, 0.1, 0.03, 0.0)]])
	_flame.draw_pass_1.material = _sprite_mat(Color(1.0, 1.0, 1.0), true)
	_head.add_child(_flame)
	# Dust train: the smoke it leaves high up. Grey, lit by the moon, it hangs
	# in the sky for minutes, spreading and drifting, twisted by the winds aloft.
	_dust_train = _particles(2500, 70.0, false)
	_dust_train.emitting = false # placed by _emit_trail()
	var dp := _dust_train.process_material as ParticleProcessMaterial
	dp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	dp.emission_sphere_radius = 4.0
	dp.direction = Vector3(1.0, 0.05, 0.35) # high-altitude wind
	dp.spread = 25.0
	dp.initial_velocity_min = 2.0
	dp.initial_velocity_max = 7.0
	dp.gravity = Vector3.ZERO
	dp.turbulence_enabled = true # slowly curls the trail into twists
	dp.turbulence_noise_scale = 6.0
	dp.turbulence_noise_strength = 1.0
	dp.turbulence_noise_speed_random = 0.1
	dp.turbulence_influence_min = 0.02
	dp.turbulence_influence_max = 0.06
	dp.scale_min = 30.0
	dp.scale_max = 55.0
	dp.angle_min = 0.0
	dp.angle_max = 360.0
	dp.color_ramp = _ramp([
		[0.0, Color(0.075, 0.08, 0.1, 0.0)],
		[0.03, Color(0.075, 0.08, 0.1, 0.55)],
		[0.4, Color(0.07, 0.075, 0.09, 0.4)],
		[1.0, Color(0.06, 0.065, 0.08, 0.0)]])
	# Unshaded: seen from below at night it is a faint, pale, moonlit haze (lit
	# shading turns a camera-facing card into a black silhouette against the sky).
	var dm := _smoke_mat()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.disable_fog = true # kilometres away: fog would swallow it
	_dust_train.draw_pass_1.material = dm
	_head.add_child(_dust_train)


# --- impact ---------------------------------------------------------------

func _impact() -> void:
	_impact_t = _t
	RenderingServer.global_shader_parameter_set("fx_meteor_tail", Vector4.ZERO) # train no longer mirrored
	var at := to
	_head.global_position = at
	_halo.visible = false
	_head.get_child(0).visible = false # core
	_flame.speed_scale = 4.0 # the head's flame goes out with it; the train stays and fades slowly
	_head_light.light_energy = 0.0
	FX.pulse(at)
	impacted.emit(at)

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.3, 0.12)
	_flash.omni_range = 2500.0
	_flash.omni_attenuation = 0.6
	_flash.light_volumetric_fog_energy = 2.0
	add_child(_flash)
	_flash.global_position = at + Vector3(0, 6, 0)

	_ember = OmniLight3D.new()
	_ember.light_color = Color(1.0, 0.22, 0.06)
	_ember.omni_range = 60.0
	_ember.omni_attenuation = 1.0
	_ember.shadow_enabled = false
	add_child(_ember)
	_ember.global_position = at + Vector3(0, 1.2, 0)
	# Underglow: the glowing crater lights the smoke column red from below.
	_underglow = OmniLight3D.new()
	_underglow.light_color = Color(1.0, 0.2, 0.05)
	_underglow.omni_range = 70.0
	_underglow.omni_attenuation = 0.8
	_underglow.shadow_enabled = false
	add_child(_underglow)
	_underglow.global_position = at + Vector3(0, 5, 0)

	_fireball = MeshInstance3D.new()
	# A soft billboard glow, not a sphere (a sphere reads as a hard dome).
	var fq := QuadMesh.new()
	fq.size = Vector2(1.0, 1.0)
	_fireball.mesh = fq
	var fm := _sprite_mat(Color(5.0, 0.8, 0.22), false)
	fm.albedo_texture = _glow_tex()
	fm.proximity_fade_enabled = true # no hard line where it cuts into the ground
	fm.proximity_fade_distance = 25.0
	_fireball.material_override = fm
	_fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fireball)
	_fireball.global_position = at + Vector3(0, 4, 0)
	_fire_burst(at)

	_shock_ring(at)
	_wave_dust_setup()
	if _spray == null: # (a piece may already have splashed into the lake)
		_spray_setup()
	_dust(at)
	_smoke(at)
	_crater(at)

	_roar.stop()
	_boom = _player("meteor_boom", 9.0) # very loud: the master limiter keeps it clean
	var cam := get_viewport().get_camera_3d()
	# Same speed as the grass pressure wave (fx_shockwave): the boom and the
	# hard shake arrive together with the gust.
	_boom_delay = cam.global_position.distance_to(at) / WAVE_SPEED if cam else 0.0
	# The ground carries the impact far faster than the air (~1.5 km/s): a jolt
	# and a deep rumble almost at once, then an uneasy pause until the blast.
	_quake = _player("meteor_quake", 6.0)
	_quake_delay = cam.global_position.distance_to(at) / 1500.0 if cam else 0.0
	_ejecta(at)
	_more_fire(at)


func _after_impact(delta: float) -> void:
	var a := _t - _impact_t
	# The grass burns away from the centre out within the first second (fx_burn
	# stays set: the burnt patch remains until the next meteor lands).
	if a < 1.5:
		RenderingServer.global_shader_parameter_set("fx_burn",
				Vector4(to.x, to.y, to.z, burn_radius * smoothstep(0.0, 0.8, a)))
	# Flash: instant, holds at full for ~0.7 s (with a slight flicker), then
	# dies away over ~2 s.
	var f := (1.0 - 0.08 * sin(a * 47.0)) if a < 0.7 else exp(-(a - 0.7) * 1.8)
	_flash.light_energy = flash_energy * f
	RenderingServer.global_shader_parameter_set("fx_meteor", Vector4(to.x, to.y + 20.0, to.z, 5.0 * f))
	_set_dim(minf(5.0 * f, 1.0)) # the moon comes back as the flash dies away
	# Shock ring: a glowing ring racing out over the ground with the grass wave.
	if is_instance_valid(_shock):
		var r := 6.0 + WAVE_SPEED * a
		_shock.size = Vector3(r * 2.0, 8.0, r * 2.0)
		_shock.emission_energy = 6.0 * exp(-a * 1.6)
		if a > 3.0:
			_shock.queue_free()
	# The pressure wave raises a low ring of dust where it runs over the field.
	var wr := WAVE_SPEED * a
	if is_instance_valid(_wave_dust) and wr > 12.0 and wr < 520.0:
		var n := clampi(int(wr * 0.35), 10, 110)
		for i in n:
			var ang := randf() * TAU
			var p := to + Vector3(cos(ang), 0.0, sin(ang)) * (wr + randf_range(-6.0, 2.0))
			p.y = (terrain.get_height(p.x, p.z) if terrain else to.y) + 1.0
			var out := Vector3(cos(ang), 0.0, sin(ang))
			if _over_water(p):
				# Over the lake the front tears up a curtain of spray instead of dust.
				for k in 6:
					var s := p + out * randf_range(-3.0, 1.0)
					s.y = terrain.water_level + randf_range(0.2, 1.5)
					_spray.emit_particle(Transform3D(Basis(), s), out * randf_range(6.0, 16.0) + Vector3(0, randf_range(7.0, 20.0), 0),
							Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
				continue
			_wave_dust.emit_particle(Transform3D(Basis(), p), out * randf_range(6.0, 14.0) + Vector3(0, randf_range(2.5, 7.0), 0),
					Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	# Fireball: swells fast, hangs there glowing, then fades (~2 s).
	if is_instance_valid(_fireball):
		var g := clampf(a / 2.0, 0.0, 1.0)
		_fireball.scale = Vector3.ONE * lerpf(10.0, 85.0, sqrt(minf(a / 0.6, 1.0))) * lerpf(1.0, 1.15, g)
		(_fireball.material_override as StandardMaterial3D).albedo_color.a = 1.0 - smoothstep(0.35, 1.0, g)
		if g >= 1.0:
			_fireball.queue_free()
	# Crater embers: bright, flickering, cooling over about a minute.
	var cool := exp(-a / 40.0) # the crater stays hot while the smoke rises
	var flick := 0.85 + 0.15 * sin(a * 13.0) * sin(a * 7.3 + 1.0)
	_ember.light_energy = ember_energy * (0.15 + 0.85 * cool) * flick
	_underglow.light_energy = 26.0 * (0.2 + 0.8 * cool) * flick * smoothstep(0.5, 2.0, a)
	_decal.emission_energy = 5.0 * (0.15 + 0.85 * cool) * flick
	if _quake_delay >= 0.0 and a >= _quake_delay:
		_quake.play()
		FX.shake.emit(1.0) # a hard, short jolt underfoot
		_quake_delay = -1.0
	_update_ejecta(a, delta)
	pass # (fires: see _process)
	_update_slosh(a)
	if _boom_delay >= 0.0 and a >= _boom_delay:
		_boom.play()
		FX.wind_boost = 1.8 # the blast wind: grass thrashes, the wind roars, then it dies down
		FX.shake.emit(1.6) # ...and shakes hard when the blast arrives
		_boom_delay = -1.0
	if a > 3.0 and f < 0.001:
		_flash.visible = false
		RenderingServer.global_shader_parameter_set("fx_meteor", Vector4.ZERO)


## A ring of light that races out over the ground (a Decal, so it follows the
## terrain); _after_impact() grows and fades it.
func _shock_ring(at: Vector3) -> void:
	_shock = Decal.new()
	var ring := GradientTexture2D.new()
	ring.fill = GradientTexture2D.FILL_RADIAL
	ring.fill_from = Vector2(0.5, 0.5)
	ring.fill_to = Vector2(1.0, 0.5)
	ring.width = 256
	ring.height = 256
	ring.gradient = _gradient([
		[0.0, Color(0, 0, 0, 0)],
		[0.7, Color(0, 0, 0, 0)],
		[0.88, Color(1.0, 0.25, 0.06, 1)],
		[0.94, Color(1.0, 0.45, 0.15, 1)],
		[1.0, Color(0, 0, 0, 0)]])
	_shock.texture_emission = ring
	_shock.texture_albedo = ring # needed for the decal's alpha; colour comes from emission
	_shock.albedo_mix = 0.0
	_shock.normal_fade = 0.5
	_shock.size = Vector3(12.0, 8.0, 12.0)
	add_child(_shock)
	_shock.global_position = at


## Dark dust and earth thrown out low around the crater, billowing outward and
## settling; lit by the flash and the embers, so it glows red from inside.
func _dust(at: Vector3) -> void:
	var p := _particles(90, 6.0, true)
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 3.0
	pm.direction = Vector3.UP
	pm.spread = 88.0 # mostly sideways: a low, rolling ring of dust
	pm.flatness = 0.7
	pm.initial_velocity_min = 8.0
	pm.initial_velocity_max = 24.0
	pm.gravity = Vector3(0, -2.0, 0)
	pm.damping_min = 5.0
	pm.damping_max = 9.0
	pm.scale_min = 7.0
	pm.scale_max = 15.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _ramp([
		[0.0, Color(0.05, 0.035, 0.03, 0.0)],
		[0.04, Color(0.05, 0.035, 0.03, 0.9)],
		[0.5, Color(0.04, 0.03, 0.025, 0.5)],
		[1.0, Color(0.03, 0.025, 0.02, 0.0)]])
	p.draw_pass_1.material = _smoke_mat()
	add_child(p)
	p.global_position = at + Vector3(0, 1.5, 0)
	p.emitting = true


## Lit, dark, soft puffs (smoke and dust).
func _smoke_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true # otherwise the particle size is dropped
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _puff_tex()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _smoke(at: Vector3) -> void:
	var p := _particles(450, 22.0, false) # a thick, billowing column
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 6.0
	pm.direction = Vector3.UP
	pm.spread = 20.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 9.0
	pm.gravity = Vector3(FX.wind_dir.x * 0.25, 0.35, FX.wind_dir.y * 0.25) # rises and leans with the wind
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 14.0
	pm.scale_max = 30.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	# (no scale_curve: a CurveTexture here made the particles vanish)
	pm.color_ramp = _ramp([
		[0.0, Color(0.035, 0.03, 0.027, 0.0)],
		[0.08, Color(0.035, 0.03, 0.027, 0.9)],
		[1.0, Color(0.025, 0.025, 0.025, 0.0)]])
	var sm := _smoke_mat()
	sm.disable_fog = true # fog would paint it pale blue: it is dark soot, lit red from below
	p.draw_pass_1.material = sm
	add_child(p)
	p.global_position = at + Vector3(0, 2, 0)
	p.emitting = true
	# Smoke keeps rising for a while, then stops.
	create_tween().tween_callback(func() -> void: p.emitting = false).set_delay(60.0) # dies with the world


func _crater(at: Vector3) -> void:
	_decal = Decal.new()
	_decal.size = Vector3(26.0, 3.5, 26.0) # flat: only the bare ground, not the grass around it
	_decal.normal_fade = 0.8 # only ground-facing surfaces: no glowing stripes up the grass blades
	var burn := GradientTexture2D.new()
	burn.fill = GradientTexture2D.FILL_RADIAL
	burn.fill_from = Vector2(0.5, 0.5)
	burn.fill_to = Vector2(1.0, 0.5)
	burn.width = 256
	burn.height = 256
	burn.gradient = _gradient([
		[0.0, Color(0.01, 0.008, 0.006, 1.0)],
		[0.45, Color(0.02, 0.015, 0.01, 0.95)],
		[0.8, Color(0.03, 0.025, 0.02, 0.4)],
		[1.0, Color(0.03, 0.025, 0.02, 0.0)]])
	_decal.texture_albedo = burn
	var glow := NoiseTexture2D.new()
	glow.width = 256
	glow.height = 256
	var nz := FastNoiseLite.new()
	nz.frequency = 0.03
	nz.fractal_octaves = 3
	glow.noise = nz
	glow.color_ramp = _gradient([
		[0.0, Color(0, 0, 0)],
		[0.55, Color(0, 0, 0)],
		[0.7, Color(1.0, 0.18, 0.04)],
		[1.0, Color(1.0, 0.55, 0.2)]])
	_decal.texture_emission = glow
	_decal.emission_energy = 3.0
	_decal.modulate = Color.WHITE
	_decal.albedo_mix = 0.92
	add_child(_decal)
	_decal.global_position = at


# --- helpers --------------------------------------------------------------

func _particles(amount: int, lifetime: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = 1.0 if one_shot else 0.0
	p.local_coords = false
	p.emitting = not one_shot
	p.visibility_aabb = AABB(Vector3(-4000, -500, -4000), Vector3(8000, 2500, 8000))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.process_material = ParticleProcessMaterial.new()
	p.draw_pass_1 = QuadMesh.new() # its material is set by the caller (QuadMesh.material)
	return p


## Unshaded, additive glow sprite; colours above 1 bloom.
func _sprite_mat(tint: Color, use_vertex_color: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES if use_vertex_color else BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true # otherwise the particle size is dropped
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = use_vertex_color
	m.albedo_color = tint
	m.albedo_texture = _soft_dot(0.0)
	m.disable_fog = true # seen from kilometres away: fog would swallow it
	m.no_depth_test = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _glow_mat(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0, 0, 0)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.disable_fog = true
	return m


func _soft_dot(hard: float) -> GradientTexture2D:
	var t := GradientTexture2D.new()
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	if hard > 0.0:
		t.gradient = _gradient([[0.0, Color(1, 1, 1, 1)], [hard, Color(1, 1, 1, 0.9)], [1.0, Color(1, 1, 1, 0)]])
	else:
		t.gradient = _gradient([[0.0, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	return t


func _gradient(stops: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(stops.map(func(s): return s[0]))
	g.colors = PackedColorArray(stops.map(func(s): return s[1]))
	return g


func _ramp(stops: Array) -> GradientTexture1D:
	var t := GradientTexture1D.new()
	t.gradient = _gradient(stops)
	t.use_hdr = true
	return t


func _curve_tex(points: Array) -> CurveTexture:
	var c := Curve.new()
	for p in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t


func _player(sound: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = load("res://worlds/shadow/audio/gen/%s.wav" % sound)
	p.volume_db = db
	add_child(p)
	return p


## Bright centre with a long, soft fall-off (no flat plateau when it blooms).
static var _glow: ImageTexture
## Smooth radial glow (half-float, so it never bands, and exactly zero at the
## edge, so it never shows a rim): a gaussian with a small bright core.
static func _glow_tex() -> ImageTexture:
	if _glow:
		return _glow
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBAH)
	var edge := exp(-9.0)
	for y in size:
		for x in size:
			var u := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			var r2 := minf(u.length_squared(), 1.0)
			var g := maxf(exp(-r2 * 9.0) - edge, 0.0) / (1.0 - edge)
			var a := clampf(g * 0.75 + 0.25 * exp(-r2 * 70.0), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	_glow = ImageTexture.create_from_image(img)
	return _glow


## Dust the pressure wave kicks up as it sweeps over the field (placed by
## _after_impact() along the expanding front).
func _wave_dust_setup() -> void:
	_wave_dust = _particles(9000, 3.5, false)
	_wave_dust.emitting = false
	_wave_dust.visibility_aabb = AABB(Vector3(-600, -50, -600), Vector3(1200, 150, 1200))
	var pm := _wave_dust.process_material as ParticleProcessMaterial
	pm.gravity = Vector3(0, -1.0, 0)
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	pm.scale_min = 8.0
	pm.scale_max = 16.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _ramp([
		[0.0, Color(0.38, 0.38, 0.4, 0.0)],
		[0.08, Color(0.38, 0.38, 0.4, 0.7)],
		[0.5, Color(0.26, 0.26, 0.28, 0.35)],
		[1.0, Color(0.2, 0.2, 0.22, 0.0)]])
	var m := _smoke_mat()
	_wave_dust.draw_pass_1.material = m
	add_child(_wave_dust)
	_wave_dust.global_position = Vector3.ZERO


func _over_water(p: Vector3) -> bool:
	return terrain != null and terrain.lake_enabled \
		and terrain.get_height(p.x, p.z) < terrain.water_level - 0.3


## Spray torn off the lake by the pressure wave: pale, moonlit droplet mist
## flung up and out, falling back within ~2 s.
func _spray_setup() -> void:
	_spray = _particles(18000, 3.6, false)
	_spray.emitting = false
	var pm := _spray.process_material as ParticleProcessMaterial
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.8
	pm.scale_min = 2.5
	pm.scale_max = 7.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _ramp([
		[0.0, Color(0.9, 0.95, 1.0, 0.0)],
		[0.06, Color(0.95, 1.0, 1.05, 0.9)],
		[0.5, Color(0.7, 0.75, 0.85, 0.45)],
		[1.0, Color(0.6, 0.65, 0.75, 0.0)]])
	_spray.draw_pass_1.material = _smoke_mat()
	add_child(_spray)
	_spray.global_position = Vector3.ZERO


static var _puff: ImageTexture
## A soft, ragged smoke puff (noise faded out toward the edge), so overlapping
## puffs read as billowing smoke instead of round blobs. Built once.
static func _puff_tex() -> ImageTexture:
	if _puff:
		return _puff
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.09
	n.fractal_octaves = 4
	n.seed = 7
	var size := 64 # small: built at F1 press, must not hitch
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			var r := u.length()
			var v := n.get_noise_2d(x, y) * 0.5 + 0.5 # 0..1
			# Wispy, uneven edge: noise eats into the falloff.
			var a := clampf((1.0 - r) * 1.6 - (1.0 - v) * 0.9, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a) * lerpf(0.55, 1.0, v)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	_puff = ImageTexture.create_from_image(img)
	return _puff


## Glowing debris thrown out of the crater: chunks fly in high arcs trailing
## sparks, land around the field and glow on there, cooling over a minute.
func _ejecta(at: Vector3) -> void:
	_sparks = _particles(5000, 1.4, false)
	_sparks.emitting = false # placed by _update_ejecta()
	var pm := _sparks.process_material as ParticleProcessMaterial
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0, -2.5, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.6
	pm.color_ramp = _ramp([
		[0.0, Color(3.5, 1.1, 0.3, 1.0)],
		[0.25, Color(2.2, 0.4, 0.08, 0.8)],
		[1.0, Color(0.6, 0.08, 0.02, 0.0)]])
	_sparks.draw_pass_1.material = _sprite_mat(Color(1, 1, 1), true)
	add_child(_sparks)
	var cam := get_viewport().get_camera_3d()
	var to_cam := (cam.global_position - at) if cam else Vector3(100, 0, 0)
	to_cam.y = 0.0
	for i in 28:
		var az := randf() * TAU
		var el := deg_to_rad(randf_range(30.0, 65.0))
		var speed := randf_range(28.0, 58.0) # lands ~70-300 m out
		if i < 3 and to_cam.length() > 60.0:
			# A few come down near the viewer (55-85 % of the way): range = v^2 sin(2el) / g.
			az = atan2(to_cam.z, to_cam.x) + randf_range(-0.25, 0.25)
			var rng_m := to_cam.length() * randf_range(0.55, 0.85)
			speed = sqrt(rng_m * 9.8 / sin(2.0 * el)) * 1.03 # a touch more for the drag
		var vel := Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el)) * speed
		var r := randf_range(0.35, 0.9)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 1.6 # a little squashed: a rock, not a ball
		sm.radial_segments = 8
		sm.rings = 4
		mi.mesh = sm
		var mat := _glow_mat(Color(1.0, 0.4, 0.1), 14.0)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = at + Vector3(0, 3, 0) + vel.normalized() * 2.0
		mi.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
		var light: OmniLight3D = null
		if i < 5: # only the biggest few light the grass around them
			light = OmniLight3D.new()
			light.light_color = Color(1.0, 0.35, 0.1)
			light.omni_range = 14.0
			light.omni_attenuation = 1.4
			light.light_energy = 3.0
			light.shadow_enabled = false
			mi.add_child(light)
		_chunks.append({"node": mi, "mat": mat, "vel": vel, "spin": Vector3(randf(), randf(), randf()) * 6.0,
				"light": light, "landed": -1.0, "seed": randf() * 10.0, "r": r, "big": false,
				"glow": 14.0, "light_e": 3.0})
	_boulders(at)


func _update_ejecta(a: float, delta: float) -> void:
	for c in _chunks:
		if not is_instance_valid(c.node):
			continue
		var mi := c.node as MeshInstance3D
		var p := mi.global_position
		var r: float = c.r
		if c.landed < 0.0:
			var v: Vector3 = c.vel
			v.y -= 9.8 * delta
			v *= 1.0 - 0.05 * delta # a little air drag
			c.vel = v
			var q := p + v * delta
			mi.rotation += (c.spin as Vector3) * delta
			# Sparks along the stretch flown this frame: a short burning trail
			# (the big boulders also trail a plume of smoke).
			for k in (10 if c.big else 4):
				var s := p.lerp(q, randf())
				_sparks.emit_particle(Transform3D(Basis(), s + Vector3(randf_range(-r, r), randf_range(-r, r), randf_range(-r, r)) * 0.6),
						Vector3.ZERO, Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION)
			if c.big:
				_boulder_smoke.emit_particle(Transform3D(Basis(), p.lerp(q, randf())), Vector3.ZERO, Color.WHITE, Color.WHITE,
						GPUParticles3D.EMIT_FLAG_POSITION)
			var ground := terrain.get_height(q.x, q.z) if terrain else to.y
			if _over_water(q) and q.y <= terrain.water_level:
				# Into the lake: a column of water, and it is gone.
				_splash(Vector3(q.x, terrain.water_level, q.z), r)
				mi.queue_free()
				continue
			if q.y <= ground + r * 0.5:
				q.y = ground + r * 0.5
				if c.big and not c.get("bounced", false) and v.length() > 12.0:
					# A big one hits, kicks up the turf and bounces on.
					c.bounced = true
					c.vel = Vector3(v.x * 0.45, absf(v.y) * 0.3, v.z * 0.45)
					c.spin = (c.spin as Vector3) * 0.5
					_chunk_impact(q, r)
					_flames(q, 1.0 + r * 0.4, randf_range(10.0, 18.0), false)
				else:
					c.landed = a
					_chunk_impact(q, r)
					if c.big:
						_flames(q, 1.2 + r * 0.5, randf_range(18.0, 30.0), true)
					for k in (60 if c.big else 25): # a burst of sparks where it lands
						var dir := Vector3(randf_range(-1, 1), randf_range(0.4, 1.2), randf_range(-1, 1))
						_sparks.emit_particle(Transform3D(Basis(), q), dir * randf_range(2.0, 6.0) * (2.0 if c.big else 1.0),
								Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
			mi.global_position = q
		else:
			# Glows on a moment where it lies, then cools to a dark lump (the
			# big boulders keep their glowing cracks for a long while and stay).
			var since: float = a - c.landed
			var cool := exp(-since / (20.0 if c.big else 2.5))
			var fl := 0.8 + 0.2 * sin(a * 11.0 + c.seed) * sin(a * 6.1 + c.seed * 2.0)
			(c.mat as StandardMaterial3D).emission_energy_multiplier = (c.glow as float) * cool * fl
			if c.light:
				(c.light as OmniLight3D).light_energy = (c.light_e as float) * cool * fl
			if not c.big and since > 15.0 and not mi.is_queued_for_deletion():
				mi.queue_free()


## The explosion itself: a burst of billowing, ragged fire puffs that roll
## up and out, cool from white-orange to dull red and go out within ~3 s.
func _fire_burst(at: Vector3) -> void:
	var p := _particles(70, 2.8, true)
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 6.0
	pm.direction = Vector3.UP
	pm.spread = 75.0
	pm.initial_velocity_min = 8.0
	pm.initial_velocity_max = 30.0
	pm.damping_min = 6.0
	pm.damping_max = 11.0
	pm.gravity = Vector3(0, 2.5, 0) # hot: it rises
	pm.scale_min = 16.0
	pm.scale_max = 38.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	pm.color_ramp = _ramp([
		[0.0, Color(6.0, 2.6, 0.8, 0.95)],
		[0.2, Color(3.5, 0.8, 0.15, 0.75)],
		[0.55, Color(1.0, 0.12, 0.03, 0.4)],
		[1.0, Color(0.15, 0.02, 0.01, 0.0)]])
	var m := _sprite_mat(Color(1, 1, 1), true)
	m.albedo_texture = _puff_tex()
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 6.0
	p.draw_pass_1.material = m
	add_child(p)
	p.global_position = at + Vector3(0, 3, 0)
	p.emitting = true


## A chunk hitting the ground: a dull thud (positional), a spray of dirt, a
## small scorched glowing spot, and a jolt if it lands near the viewer.
func _chunk_impact(at: Vector3, r: float) -> void:
	var s := AudioStreamPlayer3D.new()
	s.stream = load("res://worlds/shadow/audio/gen/meteor_quake.wav")
	s.pitch_scale = randf_range(1.7, 2.3) # smaller: a shorter, higher thud
	s.volume_db = 4.0 + r * 8.0
	s.unit_size = 18.0
	s.max_distance = 500.0
	s.attenuation_filter_cutoff_hz = 3000.0
	add_child(s)
	s.global_position = at
	s.play()
	s.finished.connect(s.queue_free)
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(at)
		if d < 120.0:
			FX.shake.emit(0.9 * pow(1.0 - d / 120.0, 1.5))
	# Dirt and smoke thrown up.
	var p := _particles(30, 3.0, true)
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.8
	pm.direction = Vector3.UP
	pm.spread = 40.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 10.0
	pm.gravity = Vector3(0, -6.0, 0)
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	pm.scale_min = 1.5
	pm.scale_max = 4.5
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _ramp([
		[0.0, Color(0.06, 0.045, 0.035, 0.0)],
		[0.05, Color(0.06, 0.045, 0.035, 0.95)],
		[1.0, Color(0.04, 0.035, 0.03, 0.0)]])
	p.draw_pass_1.material = _smoke_mat()
	add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(4.0).timeout.connect(p.queue_free)
	# A small scorched spot that glows a moment, then stays dark.
	var dc := Decal.new()
	var sz := 3.0 + r * 4.0
	dc.size = Vector3(sz, 2.0, sz)
	dc.normal_fade = 0.8
	var t := GradientTexture2D.new()
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.gradient = _gradient([[0.0, Color(0.02, 0.015, 0.01, 1.0)], [0.6, Color(0.03, 0.02, 0.015, 0.8)], [1.0, Color(0.05, 0.04, 0.03, 0.0)]])
	dc.texture_albedo = t
	var e := GradientTexture2D.new()
	e.fill = GradientTexture2D.FILL_RADIAL
	e.fill_from = Vector2(0.5, 0.5)
	e.fill_to = Vector2(1.0, 0.5)
	e.gradient = _gradient([[0.0, Color(1.0, 0.3, 0.06, 1.0)], [0.5, Color(0.6, 0.08, 0.02, 0.6)], [1.0, Color(0, 0, 0, 0)]])
	dc.texture_emission = e
	dc.emission_energy = 4.0
	add_child(dc)
	dc.global_position = at
	var tw := create_tween()
	tw.tween_property(dc, "emission_energy", 0.0, 4.0).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)


# --- boulders, fire, the lake's answer --------------------------------------

## Big boulders torn out of the crater: dark, ragged rock with glowing cracks,
## trailing smoke and sparks. A few are aimed into the lake (a column of
## water), the rest crash down in the field, bounce once and lie there
## burning (see _update_ejecta).
func _boulders(at: Vector3) -> void:
	_boulder_smoke = _particles(3000, 5.0, false)
	_boulder_smoke.emitting = false
	var sp := _boulder_smoke.process_material as ParticleProcessMaterial
	sp.gravity = Vector3(FX.wind_dir.x * 0.3, 0.5, FX.wind_dir.y * 0.3)
	sp.damping_min = 0.5
	sp.damping_max = 1.0
	sp.scale_min = 2.5
	sp.scale_max = 6.5
	sp.angle_min = 0.0
	sp.angle_max = 360.0
	sp.color_ramp = _ramp([
		[0.0, Color(0.05, 0.035, 0.03, 0.0)],
		[0.05, Color(0.06, 0.04, 0.03, 0.85)],
		[1.0, Color(0.03, 0.03, 0.03, 0.0)]])
	_boulder_smoke.draw_pass_1.material = _smoke_mat()
	add_child(_boulder_smoke)
	# Spots in the lake within throwing range.
	var wet: Array[Vector3] = []
	if terrain and terrain.lake_enabled and terrain.water_level > -INF:
		for tries in 300:
			if wet.size() >= 4:
				break
			var q := terrain.lake_center + Vector2.from_angle(randf() * TAU) * terrain.lake_radius * randf_range(0.0, 0.8)
			var d := Vector2(q.x - at.x, q.y - at.z).length()
			if d < 60.0 or d > 290.0 or terrain.lake_dn(q.x, q.y) > 0.8:
				continue
			wet.append(Vector3(q.x, terrain.water_level, q.y))
	for i in 11:
		var r := randf_range(1.1, 2.6)
		var el := deg_to_rad(randf_range(38.0, 62.0))
		var vel: Vector3
		if i < wet.size():
			var d3 := wet[i] - at
			d3.y = 0.0
			var speed := sqrt(d3.length() * 9.8 / sin(2.0 * el)) * 1.03
			var dir := d3.normalized()
			vel = Vector3(dir.x * cos(el), sin(el), dir.z * cos(el)) * speed
		else:
			var az := randf() * TAU
			vel = Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el)) * randf_range(20.0, 40.0)
		var mi := MeshInstance3D.new()
		mi.mesh = _boulder_mesh(r)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.05, 0.043, 0.036)
		mat.roughness = 0.95
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.3, 0.06)
		mat.emission_texture = _crack_tex()
		mat.emission_energy_multiplier = 9.0
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = at + Vector3(0, 4, 0) + vel.normalized() * 3.0
		mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.32, 0.08)
		light.omni_range = 10.0 + r * 6.0
		light.omni_attenuation = 1.3
		light.light_energy = 5.0
		light.shadow_enabled = false
		mi.add_child(light)
		_chunks.append({"node": mi, "mat": mat, "vel": vel, "spin": Vector3(randf(), randf(), randf()) * 2.5,
				"light": light, "landed": -1.0, "seed": randf() * 10.0, "r": r, "big": true,
				"glow": 9.0, "light_e": 5.0})


## A ragged rock: a squashed sphere pushed in and out by noise, flat-shaded.
static func _boulder_mesh(r: float) -> Mesh:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 12
	sm.rings = 7
	var arr := sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nz := FastNoiseLite.new()
	nz.seed = randi()
	nz.frequency = 1.3
	var sq := Vector3(randf_range(0.85, 1.2), randf_range(0.6, 0.85), randf_range(0.85, 1.2))
	for i in v.size():
		var d := v[i].normalized()
		v[i] = d * (1.0 + 0.32 * nz.get_noise_3dv(d)) * sq * r
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var st := SurfaceTool.new()
	st.create_from(am, 0)
	st.deindex()
	st.generate_normals()
	return st.commit()


static var _cracks: NoiseTexture2D
## Glowing cracks: thin bright lines along the cell borders of cellular noise.
static func _crack_tex() -> NoiseTexture2D:
	if _cracks:
		return _cracks
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n.frequency = 0.035
	_cracks = NoiseTexture2D.new()
	_cracks.width = 256
	_cracks.height = 256
	_cracks.seamless = true
	_cracks.noise = n
	_cracks.color_ramp = _gradient_s([
		[0.0, Color(1.0, 0.75, 0.4)],
		[0.07, Color(0.8, 0.2, 0.04)],
		[0.16, Color(0.0, 0.0, 0.0)],
		[1.0, Color(0.0, 0.0, 0.0)]])
	return _cracks


static func _gradient_s(stops: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(stops.map(func(s): return s[0]))
	g.colors = PackedColorArray(stops.map(func(s): return s[1]))
	return g


## More fire: a column of flame punching up out of the crater, a shower of
## burning embers, and patches of grass left burning around it.
func _more_fire(at: Vector3) -> void:
	var col := _particles(260, 3.2, false)
	var pm := col.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 7.0
	pm.direction = Vector3.UP
	pm.spread = 14.0
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 34.0
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	pm.gravity = Vector3(0, 4.0, 0)
	pm.scale_min = 18.0
	pm.scale_max = 44.0
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -20.0
	pm.angular_velocity_max = 20.0
	pm.color_ramp = _ramp([
		[0.0, Color(7.0, 3.0, 0.9, 0.0)],
		[0.06, Color(6.0, 2.4, 0.7, 0.9)],
		[0.35, Color(2.8, 0.6, 0.12, 0.6)],
		[0.7, Color(0.9, 0.1, 0.03, 0.3)],
		[1.0, Color(0.1, 0.01, 0.0, 0.0)]])
	var m := _sprite_mat(Color(1, 1, 1), true)
	m.albedo_texture = _puff_tex()
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 6.0
	col.draw_pass_1.material = m
	add_child(col)
	col.global_position = at + Vector3(0, 3, 0)
	create_tween().tween_callback(func() -> void: col.emitting = false).set_delay(4.5) # dies with the world
	get_tree().create_timer(10.0).timeout.connect(col.queue_free)
	_flames(at, 5.0, 45.0, true) # the crater itself keeps burning
	# Embers raining down all around.
	var em := _particles(1100, 4.5, true)
	var ep := em.process_material as ParticleProcessMaterial
	ep.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	ep.emission_sphere_radius = 5.0
	ep.direction = Vector3.UP
	ep.spread = 70.0
	ep.initial_velocity_min = 14.0
	ep.initial_velocity_max = 48.0
	ep.gravity = Vector3(0, -9.8, 0)
	ep.damping_min = 0.2
	ep.damping_max = 0.8
	ep.scale_min = 0.35
	ep.scale_max = 0.9
	ep.color_ramp = _ramp([
		[0.0, Color(5.0, 2.0, 0.5, 1.0)],
		[0.4, Color(3.0, 0.7, 0.12, 0.9)],
		[1.0, Color(0.8, 0.1, 0.02, 0.0)]])
	em.draw_pass_1.material = _sprite_mat(Color(1, 1, 1), true)
	add_child(em)
	em.global_position = at + Vector3(0, 3, 0)
	em.emitting = true
	get_tree().create_timer(8.0).timeout.connect(em.queue_free)
	# The grass around the crater catches fire.
	for i in 28:
		var ang := randf() * TAU
		var d := randf_range(burn_radius * 0.6, burn_radius * 2.8)
		var q := at + Vector3(cos(ang) * d, 0.0, sin(ang) * d)
		if terrain:
			if _over_water(q):
				continue
			q.y = terrain.get_height(q.x, q.z)
		_flames(q, randf_range(1.4, 3.4), randf_range(20.0, 50.0), i < 8)


## A patch of flames that burns for `life` seconds and then dies down.
func _flames(at: Vector3, size: float, life: float, lit: bool) -> void:
	var p := _particles(int(18.0 * size) + 12, 1.3, false)
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.9 * size
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 1.5 * sqrt(size)
	pm.initial_velocity_max = 3.5 * sqrt(size)
	pm.gravity = Vector3(FX.wind_dir.x * 0.6, 2.5, FX.wind_dir.y * 0.6)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 1.1 * size
	pm.scale_max = 2.6 * size
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -50.0
	pm.angular_velocity_max = 50.0
	pm.color_ramp = _ramp([
		[0.0, Color(5.0, 2.2, 0.6, 0.0)],
		[0.12, Color(4.5, 1.5, 0.35, 0.85)],
		[0.5, Color(2.2, 0.35, 0.07, 0.5)],
		[1.0, Color(0.3, 0.03, 0.01, 0.0)]])
	var m := _sprite_mat(Color(1, 1, 1), true)
	m.albedo_texture = _puff_tex()
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 1.5
	p.draw_pass_1.material = m
	add_child(p)
	p.global_position = at + Vector3(0, 0.3 * size, 0)
	var light: OmniLight3D = null
	if lit:
		light = OmniLight3D.new()
		light.light_color = Color(1.0, 0.38, 0.12)
		light.omni_range = 9.0 * size
		light.omni_attenuation = 1.3
		light.shadow_enabled = false
		add_child(light)
		light.global_position = at + Vector3(0, 1.5 * size, 0)
	_fires.append({"p": p, "light": light, "energy": 2.2 * size, "until": _t + life,
			"seed": randf() * 10.0, "out": false})


func _update_fires(a: float) -> void:
	for f in _fires:
		if f.out:
			continue
		var left: float = f.until - _t
		var k := clampf(left / 6.0, 0.0, 1.0) # dies down over its last few seconds
		var p := f.p as GPUParticles3D
		p.amount_ratio = maxf(k, 0.05)
		if f.light:
			var s: float = f.seed
			(f.light as OmniLight3D).light_energy = (f.energy as float) * k \
					* (0.7 + 0.3 * sin(a * 17.0 + s) * sin(a * 9.3 + s * 1.7))
		if left <= 0.0:
			f.out = true
			p.emitting = false
			if f.light:
				(f.light as OmniLight3D).queue_free()
			get_tree().create_timer(2.0).timeout.connect(p.queue_free)


## A boulder plunging into the lake: a tall column of water and a ring of
## spray thrown out low around it.
func _splash(at: Vector3, r: float) -> void:
	var n := int(220.0 + r * 140.0)
	for i in n:
		var vel: Vector3
		if i < n * 0.6:
			vel = Vector3(randf_range(-2.0, 2.0), randf_range(10.0, 24.0) * (0.7 + 0.25 * r), randf_range(-2.0, 2.0))
		else:
			var ang := randf() * TAU
			vel = Vector3(cos(ang), 0.0, sin(ang)) * randf_range(4.0, 11.0) + Vector3(0, randf_range(2.0, 7.0), 0)
		var pos := at + Vector3(randf_range(-1.0, 1.0) * r, randf_range(0.0, 1.0), randf_range(-1.0, 1.0) * r)
		_spray.emit_particle(Transform3D(Basis(), pos), vel, Color.WHITE, Color.WHITE,
				GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	var s := AudioStreamPlayer3D.new()
	s.stream = load("res://worlds/shadow/audio/gen/meteor_quake.wav")
	s.pitch_scale = randf_range(1.2, 1.5)
	s.volume_db = 6.0 + r * 4.0
	s.unit_size = 25.0
	s.max_distance = 600.0
	s.attenuation_filter_cutoff_hz = 2500.0
	add_child(s)
	s.global_position = at
	s.play()
	s.finished.connect(s.queue_free)


var _shore: PackedVector3Array ## points along the lake's shoreline (lazy)

## Spray off the sloshing lake (the same wave as surge() in lake.gdshader):
## a white crest running across the water, and a burst along the bank each
## time it slams into a shore and rebounds.
func _update_slosh(a: float) -> void:
	if terrain == null or not terrain.lake_enabled or terrain.water_level == -INF or _spray == null:
		return
	var c2 := terrain.lake_center
	var R := terrain.lake_radius
	var to_l := c2 - Vector2(to.x, to.z)
	var dl := maxf(to_l.length(), 1.0)
	var u := to_l / dl
	var w := Vector2(-u.y, u.x)
	var run := maxf(a - (dl - R) / WAVE_SPEED, 0.0) * SLOSH_SPEED
	var span := 2.0 * R
	var fade := exp(-run / (span * 0.7)) * smoothstep(0.0, 20.0, run)
	if run <= 0.0 or fade < 0.25 or run > span: # (it crosses once and dies out on the far shore)
		return
	var m := fmod(run, 2.0 * span)
	var xc := (m if m < span else 2.0 * span - m) / R - 1.0
	var heading := Vector3(u.x, 0.0, u.y) * (1.0 if m < span else -1.0)
	for k in int(6.0 * fade):
		var g := c2 + u * xc * R + w * randf_range(-1.2, 1.2) * R
		var pos := Vector3(g.x, terrain.water_level + 0.3, g.y)
		if not _over_water(pos):
			continue
		_spray.emit_particle(Transform3D(Basis(), pos), heading * randf_range(1.0, 3.0) + Vector3(0, randf_range(1.5, 4.0) * fade, 0),
				Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	if _slosh_prev >= 0.0:
		var side := 0.0
		if _slosh_prev < span and m >= span:
			side = 1.0 # slammed into the far shore
		elif m < _slosh_prev:
			side = -1.0 # back at the near shore
		if side != 0.0:
			_shore_burst(u * side, fade)
	_slosh_prev = m


func _shore_burst(dir: Vector2, fade: float) -> void:
	if _shore.is_empty():
		var c2 := terrain.lake_center
		for i in 96:
			var d := Vector2.from_angle(TAU * i / 96.0)
			var rr := terrain.lake_radius * 0.5
			while rr < terrain.lake_radius * 1.8 and terrain.lake_dn(c2.x + d.x * rr, c2.y + d.y * rr) < 0.97:
				rr += 2.0
			var q := c2 + d * rr
			_shore.append(Vector3(q.x, terrain.water_level, q.y))
	var cnt := 0
	for i in _shore.size():
		var q := _shore[i]
		var out := Vector2(q.x, q.z) - terrain.lake_center
		var along := out.normalized().dot(dir)
		if along < 0.55:
			continue
		for k in int(6.0 * fade * along):
			var o3 := Vector3(out.x, 0.0, out.y).normalized()
			var pos := q + Vector3(randf_range(-2.5, 2.5), randf_range(0.0, 1.0), randf_range(-2.5, 2.5)) - o3 * randf_range(0.0, 4.0)
			_spray.emit_particle(Transform3D(Basis(), pos),
					o3 * randf_range(2.0, 8.0) + Vector3(0, randf_range(2.0, 6.0) * fade * along, 0),
					Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
			cnt += 1


# --- break-up in flight -----------------------------------------------------

var _breaks: Array = [] ## flight fractions where pieces break off (picked at launch)
var _frags: Array[Dictionary] = []
var _frag_trail: GPUParticles3D
var _wet_done := false ## one small piece always comes down in the lake

## The heat tears pieces off on the way down: most flare up and burn out in
## the sky, a few come down far off in the field (glowing, with a thud).
func _maybe_break(u: float, s: float) -> void:
	if _breaks.is_empty() and _frag_trail == null:
		var n := randi_range(8, 11)
		for i in n:
			_breaks.append(randf_range(0.15, 0.85))
		_breaks.sort()
		_frag_trail = _particles(8000, 2.2, false)
		_frag_trail.emitting = false
		var pm := _frag_trail.process_material as ParticleProcessMaterial
		pm.gravity = Vector3(0, -1.5, 0)
		pm.damping_min = 0.5
		pm.damping_max = 1.5
		pm.scale_min = 2.5
		pm.scale_max = 6.0
		pm.color_ramp = _ramp([
			[0.0, Color(4.0, 1.6, 0.45, 1.0)],
			[0.3, Color(2.4, 0.5, 0.1, 0.7)],
			[1.0, Color(0.5, 0.06, 0.02, 0.0)]])
		_frag_trail.draw_pass_1.material = _sprite_mat(Color(1, 1, 1), true)
		add_child(_frag_trail)
		_frag_trail.global_position = Vector3.ZERO
	if _breaks.is_empty() or u < _breaks[0]:
		return
	_breaks.pop_front()
	var pos := _path(s)
	var vel := (_path(minf(s + 0.002, 1.0)) - pos) / (0.002 * flight_time)
	var fwd := vel.normalized()
	var side := fwd.cross(Vector3.UP).normalized()
	# The break itself: a flare of sparks thrown off the head.
	for k in 60:
		var d := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		_frag_trail.emit_particle(Transform3D(Basis(), pos), vel * 0.85 + d * randf_range(8.0, 30.0), Color.WHITE, Color.WHITE,
				GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	_head_light.light_energy *= 1.8
	for i in randi_range(1, 3):
		var lands := _frags.filter(func(f): return f.lands).size() < 4 and randf() < 0.4
		var target := Vector3.INF
		var wet := not _wet_done and i == 0 and terrain != null and terrain.lake_enabled
		if wet:
			if _spray == null:
				_spray_setup()
			target = _track_spot(pos, true)
			_wet_done = target != Vector3.INF
		elif lands:
			target = _track_spot(pos, false)
		var fr := {"t0": _t, "a": pos, "lands": target != Vector3.INF, "prev": pos, "seed": randf() * 10.0,
				"wet": wet and target != Vector3.INF}
		# Pieces keep the asteroid's heading: only a slight drift off its line.
		var kick := side * randf_range(-8.0, 8.0) + Vector3.UP * randf_range(-4.0, 3.0)
		if fr.lands:
			# Smaller, so it slows sooner and comes down short of the main
			# impact, on the same track: leaves along the asteroid's heading
			# (tangent at the start) and curves down onto its spot.
			var span: float = pos.distance_to(target)
			fr.dur = clampf(span / (vel.length() * 0.75), 2.0, 9.0)
			fr.b = pos + fwd * span * 0.5
			fr.c = target
		else:
			# Burning up: lags a little behind the head and sinks a bit.
			fr.dur = randf_range(1.6, 3.8)
			fr.b = pos + (vel * 0.85 + kick) * fr.dur * 0.45
			fr.c = pos + (vel * 0.75 + kick) * fr.dur + Vector3.DOWN * randf_range(10.0, 40.0)
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mi.mesh = q
		var m := _sprite_mat(Color(4.0, 1.5, 0.45), false)
		m.albedo_texture = _glow_tex()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = pos
		fr.node = mi
		fr.mat = m
		_frags.append(fr)


## A dry spot well out in the field, far from the viewer and the crater.
func _far_spot() -> Vector3:
	if terrain == null:
		return Vector3.INF
	var lim := terrain.size_m * 0.5 - 40.0
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else Vector3.ZERO
	for i in 80:
		var q := Vector3(randf_range(-lim, lim), 0.0, randf_range(-lim, lim))
		if Vector2(q.x - eye.x, q.z - eye.z).length() < 180.0 or Vector2(q.x - to.x, q.z - to.z).length() < 120.0:
			continue
		if terrain.lake_enabled and terrain.lake_dn(q.x, q.z) < 1.15:
			continue
		q.y = terrain.get_height(q.x, q.z)
		return q
	return Vector3.INF


func _update_fragments() -> void:
	var cam := get_viewport().get_camera_3d()
	for fr in _frags:
		if not is_instance_valid(fr.node):
			continue
		var mi := fr.node as MeshInstance3D
		var k := clampf((_t - fr.t0) / (fr.dur as float), 0.0, 1.0)
		# Landing pieces pick up speed as they fall; the others slow in the air.
		var s := k * k * 0.4 + k * 0.6 if fr.lands else 1.0 - (1.0 - k) * (1.0 - k) * 0.6 - (1.0 - k) * 0.4
		var j := 1.0 - s
		var pos: Vector3 = (fr.a as Vector3) * (j * j) + (fr.b as Vector3) * (2.0 * j * s) + (fr.c as Vector3) * (s * s)
		var prev: Vector3 = fr.prev
		fr.prev = pos
		mi.global_position = pos
		# Burning up: it flares, then dwindles to nothing.
		var bright := 1.0 if fr.lands else (1.0 + 1.5 * smoothstep(0.5, 0.8, k)) * (1.0 - smoothstep(0.75, 1.0, k))
		bright *= 0.85 + 0.15 * sin(_t * 31.0 + fr.seed)
		var dist := cam.global_position.distance_to(pos) if cam else 500.0
		mi.scale = Vector3.ONE * clampf(dist * 0.01, 1.0, 14.0) * maxf(bright, 0.01) * (0.45 if fr.get("small", false) else 1.0)
		var n := clampi(int(prev.distance_to(pos) / 3.0), 1, 30)
		for i in n:
			if randf() > bright:
				continue
			_frag_trail.emit_particle(Transform3D(Basis(), prev.lerp(pos, randf())), Vector3.ZERO, Color.WHITE, Color.WHITE,
					GPUParticles3D.EMIT_FLAG_POSITION)
		if k >= 1.0:
			if fr.lands:
				if fr.get("small", false):
					_small_splash(pos)
				elif fr.wet:
					_splash(pos, 2.2) # small piece, but it hits fast: a tall column
				else:
					_frag_impact(pos)
			mi.queue_free()


func _frag_impact(at: Vector3) -> void:
	_chunk_impact(at, 1.4)
	var fl := OmniLight3D.new()
	fl.light_color = Color(1.0, 0.35, 0.1)
	fl.omni_range = 90.0
	fl.omni_attenuation = 1.1
	fl.light_energy = 40.0
	fl.shadow_enabled = false
	add_child(fl)
	fl.global_position = at + Vector3(0, 4, 0)
	var tw := create_tween()
	tw.tween_property(fl, "light_energy", 0.0, 1.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_callback(fl.queue_free)
	for k in 80:
		var d := Vector3(randf_range(-1, 1), randf_range(0.3, 1.4), randf_range(-1, 1))
		_frag_trail.emit_particle(Transform3D(Basis(), at), d * randf_range(4.0, 14.0), Color.WHITE, Color.WHITE,
				GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	_flames(at, 1.6, randf_range(15.0, 30.0), true)


## A spot well out on the lake, for the piece that splashes into it.
func _lake_spot() -> Vector3:
	if _spray == null:
		_spray_setup()
	for i in 60:
		var q := terrain.lake_center + Vector2.from_angle(randf() * TAU) * terrain.lake_radius * randf_range(0.1, 0.6)
		if terrain.lake_dn(q.x, q.y) < 0.7:
			return Vector3(q.x, terrain.water_level, q.y)
	return Vector3.INF


## Where a piece breaking off at `from_p` comes down: on the asteroid's own
## ground track, short of the main impact (dry grass, or the lake if `wet`).
func _track_spot(from_p: Vector3, wet: bool) -> Vector3:
	if terrain == null:
		return Vector3.INF
	var a := Vector2(from_p.x, from_p.z)
	var b := Vector2(to.x, to.z)
	var dir := (b - a).normalized()
	var side := Vector2(-dir.y, dir.x)
	var lim := terrain.size_m * 0.5 - 40.0
	for i in 60:
		var q := a.lerp(b, randf_range(0.55, 0.97)) + side * randf_range(-20.0, 20.0)
		if absf(q.x) > lim or absf(q.y) > lim:
			continue
		var dn := terrain.lake_dn(q.x, q.y) if terrain.lake_enabled else 9.0
		if wet:
			if dn < 0.75:
				return Vector3(q.x, terrain.water_level, q.y)
		elif dn > 1.15 and q.distance_to(b) > 40.0:
			return Vector3(q.x, terrain.get_height(q.x, q.y), q.y)
	return Vector3.INF


var _shed_next := 0.0 ## when the next small piece comes off (flight clock)

## Low over the lake the asteroid sheds a steady rain of small pieces: they
## keep its heading, fall short along its track and pock the water with
## little splashes.
func _shed_small(u: float, s: float) -> void:
	if u < 0.5 or u > 0.98 or _t < _shed_next or _frag_trail == null:
		return
	if terrain == null or not terrain.lake_enabled:
		return
	_shed_next = _t + randf_range(0.08, 0.25)
	if _spray == null:
		_spray_setup()
	var pos := _path(s)
	var vel := (_path(minf(s + 0.002, 1.0)) - pos) / (0.002 * flight_time)
	var fwd := vel.normalized()
	var side := fwd.cross(Vector3.UP).normalized()
	for i in randi_range(1, 2):
		var target := _track_spot(pos, true)
		if target == Vector3.INF:
			return # the lake is behind it now
		target += side * randf_range(-12.0, 12.0)
		if not _over_water(target):
			continue
		target.y = terrain.water_level
		var span: float = pos.distance_to(target)
		var fr := {"t0": _t, "a": pos, "lands": true, "wet": true, "small": true, "prev": pos,
				"seed": randf() * 10.0, "dur": clampf(span / (vel.length() * randf_range(0.6, 0.8)), 0.6, 6.0),
				"b": pos + fwd * span * 0.5, "c": target}
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mi.mesh = q
		var m := _sprite_mat(Color(4.0, 1.5, 0.45), false)
		m.albedo_texture = _glow_tex()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = pos
		fr.node = mi
		fr.mat = m
		_frags.append(fr)


## A small piece hitting the water: a short white spout, a low ring of
## droplets and a hiss of steam.
func _small_splash(at: Vector3) -> void:
	at.y = terrain.water_level
	for i in 70:
		var vel: Vector3
		if i < 40:
			vel = Vector3(randf_range(-1.2, 1.2), randf_range(5.0, 13.0), randf_range(-1.2, 1.2))
		else:
			var ang := randf() * TAU
			vel = Vector3(cos(ang), 0.0, sin(ang)) * randf_range(2.0, 6.0) + Vector3(0, randf_range(1.5, 4.0), 0)
		_spray.emit_particle(Transform3D(Basis(), at + Vector3(randf_range(-0.6, 0.6), 0.1, randf_range(-0.6, 0.6))), vel,
				Color.WHITE, Color.WHITE, GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)
	if randf() < 0.5: # (not every one: a crackle of plops, not a wall of noise)
		var snd := AudioStreamPlayer3D.new()
		snd.stream = load("res://worlds/shadow/audio/gen/meteor_quake.wav")
		snd.pitch_scale = randf_range(2.6, 3.4)
		snd.volume_db = -2.0
		snd.unit_size = 15.0
		snd.max_distance = 400.0
		add_child(snd)
		snd.global_position = at
		snd.play()
		snd.finished.connect(snd.queue_free)
