extends Node
## Slow life in the bound god: breathing. The same value goes to every material of
## his (motion.gdshaderinc) and to his chains (GiantStrands). The hand that closes
## to a fist: hand/hand.gd.

const BREATH_SECONDS := 7.0

var giant: GefesselterGott
var breath := 0.0
var _materials: Array[ShaderMaterial] = []
var _t := 0.0


func _ready() -> void:
	var seen := {}
	for mi: MeshInstance3D in giant.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as ShaderMaterial
			if m and not seen.has(m):
				seen[m] = true
				_materials.append(m)
	var hand := preload("res://worlds/monster/hand/hand.gd").new()
	hand.name = "Hand"
	hand.giant = giant
	hand.materials = _materials
	get_parent().add_child.call_deferred(hand)


func _process(delta: float) -> void:
	_t += delta
	breath = 0.5 - 0.5 * cos(_t * TAU / BREATH_SECONDS)
	for m in _materials:
		m.set_shader_parameter("breath", breath)
	giant.strands.breath = breath
