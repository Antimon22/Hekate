class_name SkyFlock
extends MultiMeshInstance3D
## The mass of the flock as a bird (key 1): thousands of simple crows drawn
## in one go. All their placing and wing beats happen in sky_bird.gdshader;
## here the path of each CrowFlock group is recorded into a small texture
## (`HIST` samples per group, `RATE` per second), and each bird flies along
## its group's path some time behind the head. The real crows (Crow) fly at
## the heads of the groups, these trail behind as long streams.

const HIST := 72
const RATE := 20.0
const MAX_DELAY := 3.0 ## seconds: the longest stream

var _img: Image
var _tex: ImageTexture
var _mat: ShaderMaterial
var _head := 0
var _acc := 0.0
var _bloom := 10.0


## `count` birds over the groups, shared by `weights` (cumulative, 0-1).
func setup(count: int, group_count: int, weights: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _bird_mesh()
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		var u := rng.randf()
		var k := 0
		while k < group_count - 1 and u > weights[k]:
			k += 1
		# Thick in the middle of the stream, thinning out toward the tail.
		var delay := pow(rng.randf(), 1.4) * MAX_DELAY
		mm.set_instance_custom_data(i, Color(k, rng.randfn(0.0, 2.4), rng.randfn(0.0, 1.0), delay))
	multimesh = mm
	custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5)) # placed in the shader: never cull
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_img = Image.create(HIST, maxi(group_count, 1), false, Image.FORMAT_RGBAF)
	_tex = ImageTexture.create_from_image(_img)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://worlds/shadow/creatures/sky_bird.gdshader")
	_mat.set_shader_parameter("hist", _tex)
	_mat.set_shader_parameter("hist_len", HIST)
	_mat.set_shader_parameter("rate", RATE)
	material_override = _mat
	_prewarm()


## Fresh history: every group's whole path is where it is now. `origin`:
## the birds burst out of the body there.
func start(groups: Array[Dictionary], origin: Vector3) -> void:
	for k in groups.size():
		var g := groups[k]
		for c in HIST:
			_img.set_pixel(c, k, Color(g.pos.x, g.pos.y, g.pos.z, g.spread))
	_tex.update(_img)
	_head = 0
	_acc = 0.0
	_bloom = 0.0
	_mat.set_shader_parameter("burst_origin", origin)
	_mat.set_shader_parameter("size", 1.0)
	visible = true


func record(groups: Array[Dictionary], delta: float) -> void:
	if not visible:
		return
	_bloom += delta
	_acc += delta
	var dirty := false
	while _acc >= 1.0 / RATE:
		_acc -= 1.0 / RATE
		_head = (_head + 1) % HIST
		for k in groups.size():
			var g := groups[k]
			_img.set_pixel(_head, k, Color(g.pos.x, g.pos.y, g.pos.z, g.spread))
		dirty = true
	if dirty:
		_tex.update(_img)
	# One sample behind the newest, so there is always one to blend toward.
	_mat.set_shader_parameter("head", float(_head) - 1.0 + _acc * RATE)
	_mat.set_shader_parameter("bloom_t", _bloom)


## A crow seen from afar: body, fanned tail, two two-part wings (1 m span),
## facing +Z. COLOR.r marks the wings, COLOR.g how far out (tips bend more).
static func _bird_mesh() -> ArrayMesh:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var body := Color(0, 0, 0)
	var tris := [
		[Vector3(0, 0, 0.26), Vector3(0.055, 0, 0.04), Vector3(0, 0, -0.16)],
		[Vector3(0, 0, 0.26), Vector3(0, 0, -0.16), Vector3(-0.055, 0, 0.04)],
		[Vector3(0, 0, -0.1), Vector3(0.09, 0, -0.3), Vector3(-0.09, 0, -0.3)],
		[Vector3(0, 0.0, 0.22), Vector3(0, -0.05, 0.02), Vector3(0, 0, -0.14)], # keel: a body from the side
	]
	for t in tris:
		for p in t:
			v.append(p)
			c.append(body)
	for s in [1.0, -1.0]:
		var root_f := Vector3(0.04 * s, 0, 0.09)
		var root_b := Vector3(0.04 * s, 0, -0.07)
		var mid_f := Vector3(0.26 * s, 0, 0.07)
		var mid_b := Vector3(0.26 * s, 0, -0.11)
		var tip_f := Vector3(0.5 * s, 0, -0.02)
		var tip_b := Vector3(0.44 * s, 0, -0.15)
		var cr := Color(1, 0, 0)
		var cm := Color(1, 0.4, 0)
		var ct := Color(1, 1, 0)
		for q in [[root_f, mid_f, mid_b, cr, cm, cm], [root_f, mid_b, root_b, cr, cm, cr],
				[mid_f, tip_f, tip_b, cm, ct, ct], [mid_f, tip_b, mid_b, cm, ct, cm]]:
			for j in 3:
				v.append(q[j])
				c.append(q[j + 3])
	var n := PackedVector3Array()
	n.resize(v.size())
	n.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## Where group `k` was `delay` seconds ago (on the path its stream follows).
func path_at(k: int, delay: float) -> Vector3:
	var s := float(_head) - 1.0 + _acc * RATE - delay * RATE
	var s0 := floorf(s)
	var f := s - s0
	var a := _img.get_pixel(posmod(int(s0), HIST), k)
	var b := _img.get_pixel(posmod(int(s0) + 1, HIST), k)
	return Vector3(lerpf(a.r, b.r, f), lerpf(a.g, b.g, f), lerpf(a.b, b.b, f))


## Draws them once, at size 0, so the shader is compiled while loading and
## not with a stutter on the first transformation.
func _prewarm() -> void:
	_mat.set_shader_parameter("size", 0.0)
	visible = true
	for i in 3:
		await get_tree().process_frame
	if _mat.get_shader_parameter("size") == 0.0:
		visible = false
