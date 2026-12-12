class_name BladeMesh
## Builds a single grass blade strip. x in [-0.5, 0.5] across the width,
## UV.y = 0 at the root .. 1 at the tip. The shader does all shaping/bending.

static func build(segments: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in segments:
		var t := float(i) / segments
		for x in [-0.5, 0.5]:
			verts.append(Vector3(x, t, 0.0))
			uvs.append(Vector2(x + 0.5, t))
			normals.append(Vector3(0, 0, 1))
	verts.append(Vector3(0.0, 1.0, 0.0)) # tip
	uvs.append(Vector2(0.5, 1.0))
	normals.append(Vector3(0, 0, 1))
	for i in segments - 1:
		var a := i * 2
		idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
	var last := (segments - 1) * 2
	idx.append_array([last, segments * 2, last + 1])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
