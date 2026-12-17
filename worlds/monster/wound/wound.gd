@tool
extends Node3D
## The torn flesh between the bound god's skin and his guts: no gap is left
## through which one could look into him. The shape comes from
## tools/make_wound.py, which also says where nothing may grow (bare()).

const TEX := "res://worlds/monster/giant/tex/"

var drips: Array = [] ## [place, outward]: from here blood.gd lets it run


func _ready() -> void:
	if Engine.is_editor_hint(): # @tool is for Bare, which the import uses
		return
	var model: Node3D = (load("res://worlds/monster/wound/wound.glb") as PackedScene).instantiate()
	add_child(model)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/monster/wound/wound.gdshader")
	mat.set_shader_parameter("relief_n", load(TEX + "detail_n.png"))
	mat.set_shader_parameter("noise_tex", load(TEX + "rauschen.png"))
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = mat
		_find_drips(mi)


## Overhangs and the upper rim, some metres apart.
func _find_drips(mi: MeshInstance3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for i in 6000:
		var k := rng.randi() % v.size()
		var p := v[k]
		if p.y < 9.5 or n[k].y > -0.1 or n[k].y < -0.95 or drips.size() >= 40:
			continue
		if drips.any(func(d: Array) -> bool: return (d[0] as Vector3).distance_to(p) < 5.0):
			continue
		drips.append([p, n[k]])


## One bit of the world: true where the flesh lies bare.
class Bare:
	var _low: Vector3
	var _cell := 1.0
	var _size: Vector3i
	var _data: PackedByteArray

	func _init() -> void:
		var f := FileAccess.open("res://worlds/monster/wound/wound.bin", FileAccess.READ)
		if f == null:
			return
		_low = Vector3(f.get_float(), f.get_float(), f.get_float())
		_cell = f.get_float()
		_size = Vector3i(f.get_32(), f.get_32(), f.get_32())
		_data = f.get_buffer(_size.x * _size.y * _size.z)

	func at(p: Vector3) -> bool:
		var c := Vector3i(((p - _low) / _cell).floor())
		if c.x < 0 or c.y < 0 or c.z < 0 or c.x >= _size.x or c.y >= _size.y or c.z >= _size.z:
			return false
		return _data[(c.x * _size.y + c.y) * _size.z + c.z] > 0
