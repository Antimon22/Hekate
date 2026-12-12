class_name Lake
extends MeshInstance3D
## Surface of the lake carved by the Terrain (see Terrain.lake_dn). A flat grid
## at the water level covering just the basin: its edge cells reach a little
## past the shoreline and end under the rising bank, so no seam shows.
## One draw call; ripples, wind and depth colour live in lake.gdshader.

@export var terrain: Terrain
@export var cell := 4.0 ## grid spacing (m)
@export var shader: Shader = preload("res://worlds/shadow/water/lake.gdshader")


func _ready() -> void:
	if terrain == null or not terrain.lake_enabled or terrain.water_level == -INF:
		return
	var c := terrain.lake_center
	var reach := terrain.lake_radius * 1.4
	var n := int(ceil(reach * 2.0 / cell))
	var o := c - Vector2(reach, reach)
	# Which grid corners are water (or right at the shore).
	var wet := PackedByteArray()
	wet.resize((n + 1) * (n + 1))
	for z in n + 1:
		for x in n + 1:
			var p := o + Vector2(x, z) * cell
			wet[z * (n + 1) + x] = 1 if terrain.lake_dn(p.x, p.y) < 1.3 else 0 # (to 1.3: room for the slosh to run up the bank)
	var y := terrain.water_level
	var verts := PackedVector3Array()
	var index := {} # grid corner -> vertex
	var indices := PackedInt32Array()
	for z in n:
		for x in n:
			var a := z * (n + 1) + x
			if wet[a] + wet[a + 1] + wet[a + n + 1] + wet[a + n + 2] == 0:
				continue
			var q := [a, a + 1, a + n + 1, a + n + 2]
			var v := []
			for k in q:
				if not index.has(k):
					index[k] = verts.size()
					var p := o + Vector2(k % (n + 1), k / (n + 1)) * cell
					verts.append(Vector3(p.x, y, p.y))
				v.append(index[k])
			indices.append_array([v[0], v[1], v[3], v[0], v[3], v[2]])
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("lake_center", c)
	mat.set_shader_parameter("lake_radius", terrain.lake_radius)
	# Ripple normals from the wind noise, computed before 8-bit storage.
	var rn := NoiseTexture2D.new()
	rn.width = 256
	rn.height = 256
	rn.seamless = true
	rn.as_normal_map = true
	rn.bump_strength = 8.0
	rn.generate_mipmaps = true
	rn.noise = FX._wind_noise.noise # same noise as fx_wind_noise
	mat.set_shader_parameter("ripple_normals", rn)
	m.surface_set_material(0, mat)
	mesh = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	print("Lake: %d triangles at y=%.2f" % [indices.size() / 3, y])
