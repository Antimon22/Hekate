extends Node
## Slow life in the bound god: breathing and the hand that closes now and then.
## The same two values go to every material of his (motion.gdshaderinc) and to
## his chains (GiantStrands).

const BREATH_SECONDS := 7.0
const GRIP_SECONDS := 16.0 ## open .. closes .. holds .. opens again

var giant: GefesselterGott
var breath := 0.0
var grip := 0.0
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


func _process(delta: float) -> void:
	_t += delta
	breath = 0.5 - 0.5 * cos(_t * TAU / BREATH_SECONDS)
	var c := fmod(_t, GRIP_SECONDS)
	grip = smoothstep(7.0, 10.0, c) * (1.0 - smoothstep(12.0, 15.0, c))
	for m in _materials:
		m.set_shader_parameter("breath", breath)
		m.set_shader_parameter("grip", grip)
	giant.strands.breath = breath
