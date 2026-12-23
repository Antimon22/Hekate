class_name MistBanks
extends Node3D
## Banks of mist round the mountains: they lie in the hollows between the
## peaks, along the foot of the range, round the tower's mountain and below
## the snow of the high peak, and drift slowly. One batch of soft cards
## (mist_bank.gdshader); the mist on the ground itself is in mist.gdshaderinc.

@export var valleys := 85 ## banks in the hollows of the chain
@export var foot := 34 ## along the edge toward the field
@export var tower := 16 ## round the tower's mountain
@export var peak := 26 ## round the high peak
@export var density := 0.5

var horizon: Horizon


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8128 # the same banks in every game
	var pa := horizon.mountain_azimuth + horizon.peak_offset * horizon.mountain_span * 0.5
	var fwd := Vector2(-sin(pa), -cos(pa))
	var side := Vector2(-fwd.y, fwd.x)
	var wide := horizon.chain_width * 0.5
	var near := horizon.chain_rows[0].x
	var far := horizon.chain_rows[horizon.chain_rows.size() - 1].x
	var banks: Array = [] # [position, size, strength]
	var tries := 0
	while banks.size() < valleys and tries < valleys * 5:
		tries += 1
		var p := fwd * rng.randf_range(near - 100.0, far + 700.0) + side * rng.randf_range(-wide, wide)
		var h := horizon.ground_height(p.x, p.y)
		var round_it := 0.0
		for i in 4:
			var o := p + Vector2.from_angle(TAU * i / 4.0) * 260.0
			round_it += horizon.ground_height(o.x, o.y) * 0.25
		if h < round_it - 8.0: # a hollow
			_bank(banks, rng, p, h + 45.0, Vector2(620.0, 190.0), 1.0)
	for i in foot:
		var p := fwd * (near - rng.randf_range(450.0, 850.0)) + side * lerpf(-wide, wide, (i + rng.randf()) / foot) * 1.15
		_bank(banks, rng, p, horizon.ground_height(p.x, p.y) + 50.0, Vector2(760.0, 170.0), 0.85)
	if horizon.plateau != Vector3.INF:
		var c := Vector2(horizon.plateau.x, horizon.plateau.z)
		for i in tower:
			var p := c + Vector2.from_angle(TAU * (i + rng.randf()) / tower) * rng.randf_range(330.0, 520.0)
			_bank(banks, rng, p, horizon.ground_height(p.x, p.y) + 40.0, Vector2(430.0, 130.0), 0.9)
	var top := fwd * horizon.peak_distance
	for i in peak:
		var p := top + Vector2.from_angle(TAU * (i + rng.randf()) / peak) * rng.randf_range(900.0, 1500.0)
		_bank(banks, rng, p, horizon.ground_height(p.x, p.y) + 70.0, Vector2(900.0, 230.0), 0.8)

	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = noise
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/shadow/terrain/mist_bank.gdshader")
	mat.set_shader_parameter("wisps", tex)
	mat.set_shader_parameter("density", density)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = banks.size()
	for i in banks.size():
		var s: Vector2 = banks[i][1]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s.x, s.y, 1.0)), banks[i][0]))
		mm.set_instance_custom_data(i, Color(rng.randf(), banks[i][2], 0.0, 0.0))
	var mi := MultiMeshInstance3D.new()
	mi.name = "Banks"
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1000.0 # the cards turn and drift
	add_child(mi)
	print("MistBanks: %d" % banks.size())


func _bank(banks: Array, rng: RandomNumberGenerator, p: Vector2, y: float, size: Vector2, strength: float) -> void:
	if y < 20.0: # nothing stands there
		return
	banks.append([Vector3(p.x, y, p.y), size * rng.randf_range(0.7, 1.4), strength * rng.randf_range(0.6, 1.0)])
