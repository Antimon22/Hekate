extends Node3D
## The torches of the city: where the model has its paper flames
## ("Fackelflammen"), a burning one each (flame.gdshader) and a light that
## flickers on the walls. Far away only the flame is left.

const REACH := 70.0 ## metres up to which a torch lights its surroundings

var giant: Node3D
var _lights: Array[OmniLight3D] = []
var _t := 0.0


func _ready() -> void:
	var spots: Array = [] # [foot, height]
	for mi: MeshInstance3D in giant.find_children("Fackelflammen*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		mi.visible = false
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for first in range(0, idx.size() - 35, 36): # a paper flame: 12 triangles
				var box := AABB(v[idx[first]], Vector3.ZERO)
				for i in range(first, first + 36):
					box = box.expand(v[idx[i]])
				var foot := mi.global_transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)
				if box.size.length() < 2.5 and not spots.any(func(q: Array) -> bool: return foot.distance_to(q[0]) < 0.3):
					spots.append([foot, box.size.y])
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/monster/fire/flame.gdshader")
	mat.set_shader_parameter("noise_tex", load("res://worlds/monster/giant/tex/rauschen.png"))
	var quad := QuadMesh.new()
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = spots.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in spots.size():
		var h: float = maxf(spots[i][1], 0.6) * 1.9
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(h * 0.62, h, h)), spots[i][0] - Vector3.UP * 0.12))
		mm.set_instance_custom_data(i, Color(rng.randf(), 0, 0))
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.56, 0.25)
		light.omni_range = 10.0
		light.omni_attenuation = 1.2
		light.light_specular = 0.6
		light.light_volumetric_fog_energy = 2.0
		light.distance_fade_enabled = true
		light.distance_fade_begin = REACH * 0.7
		light.distance_fade_length = REACH * 0.3
		light.position = spots[i][0] + Vector3.UP * h * 0.45
		add_child(light)
		_lights.append(light)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.extra_cull_margin = 4.0
	add_child(mmi)


func _process(delta: float) -> void:
	_t += delta
	for i in _lights.size():
		var a := _t * 9.0 + i * 7.3
		_lights[i].light_energy = 5.0 + sin(a) * 0.9 + sin(a * 2.3 + 1.0) * 0.3 + sin(a * 0.37) * 0.3
