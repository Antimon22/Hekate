extends Node
## A real wave simulation of the blood around the player, on the graphics card:
## a SIZE x SIZE metre window that moves with them. Feet, falling streams,
## springs and drips push it; the blood shaders lift their surface by it.

const RES := 384
const SIZE := 24.0
const TEXEL := SIZE / RES
const RATE := 60.0

var materials: Array[ShaderMaterial] = []
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _tex: Array[RID] = []
var _sets: Array[RID] = []
var _stamp_buf: RID
var _out: Texture2DRD
var _step := 0
var _acc := 0.0
var _pending := PackedFloat32Array()
var _origins: Array[Vector2i] = [Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO] ## window corner (texels) of each texture


func _ready() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: # headless
		set_physics_process(false)
		return
	var file: RDShaderFile = load("res://worlds/monster/blood/ripple.glsl")
	_shader = _rd.shader_create_from_spirv(file.get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.width = RES
	fmt.height = RES
	fmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var zero := PackedByteArray()
	zero.resize(RES * RES * 4)
	for i in 3:
		_tex.append(_rd.texture_create(fmt, RDTextureView.new(), [zero]))
	var empty := PackedByteArray()
	empty.resize(64 * 16)
	_stamp_buf = _rd.storage_buffer_create(empty.size(), empty)
	# Set k: now = k, before = k - 1, write into k + 1.
	for k in 3:
		var uniforms: Array[RDUniform] = []
		for b: Array in [[0, _tex[k]], [1, _tex[(k + 2) % 3]], [2, _tex[(k + 1) % 3]]]:
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
			u.binding = b[0]
			u.add_id(b[1])
			uniforms.append(u)
		var su := RDUniform.new()
		su.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		su.binding = 3
		su.add_id(_stamp_buf)
		uniforms.append(su)
		_sets.append(_rd.uniform_set_create(uniforms, _shader, 0))
	_out = Texture2DRD.new()
	_out.texture_rd_rid = _tex[0]


func _corner() -> Vector2i:
	var p := (FX.player as Node3D).global_position
	return Vector2i(floori(p.x / TEXEL) - RES / 2, floori(p.z / TEXEL) - RES / 2)


## A push into the surface at a world position (radius in metres).
func stamp(at: Vector3, radius: float, push: float) -> void:
	if _pending.size() >= 64 * 4 or not is_instance_valid(FX.player):
		return
	var c := _corner()
	var t := Vector2(at.x / TEXEL - c.x, at.z / TEXEL - c.y)
	if t.x < 0 or t.y < 0 or t.x >= RES or t.y >= RES:
		return
	_pending.append_array([t.x, t.y, maxf(radius / TEXEL, 1.5), push])


func _physics_process(delta: float) -> void:
	if not is_instance_valid(FX.player):
		return
	_acc = minf(_acc + delta, 2.5 / RATE)
	while _acc >= 1.0 / RATE:
		_acc -= 1.0 / RATE
		var now := _step % 3
		var before := (_step + 2) % 3
		var next := (_step + 1) % 3
		var corner := _corner()
		var push := PackedByteArray()
		push.resize(32)
		push.encode_s32(0, corner.x - _origins[now].x)
		push.encode_s32(4, corner.y - _origins[now].y)
		push.encode_s32(8, corner.x - _origins[before].x)
		push.encode_s32(12, corner.y - _origins[before].y)
		push.encode_s32(16, _pending.size() / 4)
		push.encode_float(20, 0.987)
		push.encode_float(24, 0.04)
		_origins[next] = corner
		var stamps := _pending.to_byte_array()
		_pending = PackedFloat32Array()
		var set_ := _sets[now]
		RenderingServer.call_on_render_thread(func() -> void:
			if not stamps.is_empty():
				_rd.buffer_update(_stamp_buf, 0, stamps.size(), stamps)
			var list := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(list, _pipeline)
			_rd.compute_list_bind_uniform_set(list, set_, 0)
			_rd.compute_list_set_push_constant(list, push, push.size())
			_rd.compute_list_dispatch(list, RES / 8, RES / 8, 1)
			_rd.compute_list_end())
		_step += 1
		_out.texture_rd_rid = _tex[next]
		var origin := Vector2(corner) * TEXEL
		for m in materials:
			m.set_shader_parameter("ripples", _out)
			m.set_shader_parameter("ripple_origin", origin)
			m.set_shader_parameter("ripple_size", SIZE)


func _exit_tree() -> void:
	if _rd == null:
		return
	_out.texture_rd_rid = RID()
	var rids: Array[RID] = []
	rids.append_array(_sets)
	rids.append_array(_tex)
	rids.append_array([_stamp_buf, _pipeline, _shader])
	var rd := _rd
	RenderingServer.call_on_render_thread(func() -> void:
		for r in rids:
			if r.is_valid() and (not rd.uniform_set_is_valid(r) or true):
				rd.free_rid(r))
