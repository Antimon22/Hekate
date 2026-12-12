extends Node3D
## The endless sea, in three rings that follow the camera (each snapped to
## its own cells so the water does not swim): a fine grid around you that
## carries the ripples, a coarse one out to 800 m, and a flat plane to the
## horizon. Each leaves out the square of the one inside it. All use
## sea.gdshader; the world calls update() every frame.

const Waves := preload("res://worlds/highsea/waves.gd")
const NEAR_SIZE := 192.0
const NEAR_CELLS := 384 ## 0.5 m
const MID_SIZE := 1600.0
const MID_CELLS := 512 ## ~3 m

var material: ShaderMaterial
var caustic_tex: Texture2D ## also lights the fish
var _near: MeshInstance3D
var _mid: MeshInstance3D
var _far: MeshInstance3D
var _storm := -1.0


func _ready() -> void:
	material = ShaderMaterial.new()
	material.shader = preload("res://worlds/highsea/sea.gdshader")
	material.render_priority = -10 # first of the see-through things: rain and spray draw over it
	material.set_shader_parameter("detail_a", _noise(0.9, 11, true))
	material.set_shader_parameter("detail_b", _noise(1.7, 23, true))
	material.set_shader_parameter("foam_tex", _noise(2.5, 5, false))
	caustic_tex = _caustic_texture()
	material.set_shader_parameter("caustic_tex", caustic_tex)
	material.set_shader_parameter("near_half", NEAR_SIZE * 0.5)
	material.set_shader_parameter("mid_half", MID_SIZE * 0.5)
	var w := Waves.wind_dir()
	material.set_shader_parameter("wind_dir", Vector2(w.x, w.z))
	_near = _grid("Near", NEAR_SIZE, NEAR_CELLS, 0.0)
	_mid = _grid("Mid", MID_SIZE, MID_CELLS, 1.0)
	_far = _grid("Far", 60000.0, 1, 2.0)


func _grid(n: String, size: float, cells: int, lod: float) -> MeshInstance3D:
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * size
	pm.subdivide_width = cells - 1
	pm.subdivide_depth = cells - 1
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = pm
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 12.0
	mi.set_instance_shader_parameter("lod", lod)
	add_child(mi)
	return mi


## Every frame: wave clock, storm (0..1), the sun, the sky's light.
func update(time: float, storm: float, sun: DirectionalLight3D, ambient: Color) -> void:
	material.set_shader_parameter("wave_time", time)
	material.set_shader_parameter("sun_dir", sun.global_basis.z)
	var sl := sun.light_color * sun.light_energy
	material.set_shader_parameter("sun_light", Vector3(sl.r, sl.g, sl.b))
	material.set_shader_parameter("ambient", Vector3(ambient.r, ambient.g, ambient.b))
	if absf(storm - _storm) > 0.0005:
		_storm = storm
		var p := Waves.params(storm)
		material.set_shader_parameter("wave_a", p[0])
		material.set_shader_parameter("wave_b", p[1])
		material.set_shader_parameter("storm", storm)
	var cam := get_viewport().get_camera_3d()
	if cam:
		var c := cam.global_position
		var step := NEAR_SIZE / NEAR_CELLS * 2.0
		var n := Vector3(snappedf(c.x, step), 0.0, snappedf(c.z, step))
		_near.global_position = n
		material.set_shader_parameter("near_center", Vector2(n.x, n.z))
		step = MID_SIZE / MID_CELLS
		var m := Vector3(snappedf(c.x, step), 0.0, snappedf(c.z, step))
		_mid.global_position = m
		material.set_shader_parameter("mid_center", Vector2(m.x, m.z))
		_far.global_position = Vector3(c.x, -0.02, c.z)


static func _noise(freq: float, seed_: int, normal: bool) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_PERLIN if normal else FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.02 * freq
	n.fractal_octaves = 4
	n.seed = seed_
	if not normal:
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_DIV
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.as_normal_map = normal
	t.bump_strength = 7.0
	t.noise = n
	return t


## Caustics: the thin bright web where the waves focus sunlight: the edges
## between cells (F2 - F1 small), made sharp by a colour ramp.
static func _caustic_texture() -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_jitter = 1.0
	n.frequency = 0.025
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	n.seed = 7
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.07, 0.25])
	ramp.colors = PackedColorArray([Color.WHITE, Color(0.35, 0.35, 0.35), Color.BLACK])
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.noise = n
	t.color_ramp = ramp
	return t
