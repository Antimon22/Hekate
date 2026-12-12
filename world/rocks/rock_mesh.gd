class_name RockMesh
## Procedural boulder shapes. A subdivided icosahedron is pushed out by smooth
## noise (the overall lump), flattened by a few random planes (the broken,
## faceted faces real boulders have), squashed, then roughened by fine noise.
## The same shape can be built at several detail levels: every level samples the
## same function on the sphere, so the LODs match.
## Vertex colour R holds cavity (0.5 flat, higher in hollows and cracks) for the
## shader: crevices go dark and hold moss.


## Shape parameters for one rock variant.
static func shape(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var lump := FastNoiseLite.new()
	lump.seed = seed
	lump.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	lump.frequency = rng.randf_range(0.55, 0.9)
	lump.fractal_octaves = 3
	var detail := FastNoiseLite.new()
	detail.seed = seed + 7
	detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail.frequency = 2.6
	detail.fractal_octaves = 3
	var planes: Array[Vector4] = []
	for i in rng.randi_range(9, 14):
		var n := Vector3(rng.randfn(), rng.randfn() * 0.7 + 0.25, rng.randfn()).normalized()
		planes.append(Vector4(n.x, n.y, n.z, rng.randf_range(0.42, 0.8)))
	planes.append(Vector4(0, -1, 0, 0.5)) # flat base (it is buried)
	return {
		"lump": lump, "detail": detail, "planes": planes,
		"lump_amp": rng.randf_range(0.18, 0.32),
		"cut": rng.randf_range(0.88, 1.0),
		"scale": Vector3(1.0, rng.randf_range(0.62, 1.0), rng.randf_range(0.7, 1.0)),
	}


static func build(s: Dictionary, level: int) -> ArrayMesh:
	var ico := _icosphere(level)
	var dirs: PackedVector3Array = ico[0]
	var tris: PackedInt32Array = ico[1]
	var n := dirs.size()
	var lump: FastNoiseLite = s.lump
	var detail: FastNoiseLite = s.detail
	var sc: Vector3 = s.scale

	var pos := PackedVector3Array()
	pos.resize(n)
	for i in n:
		var u := dirs[i]
		var p: Vector3 = u * (1.0 + s.lump_amp * lump.get_noise_3dv(u))
		for pl: Vector4 in s.planes:
			var pn := Vector3(pl.x, pl.y, pl.z)
			var e: float = p.dot(pn) - pl.w
			# Soft clamp: the facet meets the rest in a rounded, weathered edge.
			p -= pn * (0.5 * (e + sqrt(e * e + 0.016))) * s.cut
		p = p * sc
		p += u * (0.045 * detail.get_noise_3dv(u) + 0.012 * detail.get_noise_3dv(u * 3.7 + Vector3.ONE * 9.0))
		pos[i] = p

	# Smooth normals (triangles are stored counter-clockwise seen from outside).
	var nrm := PackedVector3Array()
	nrm.resize(n)
	for t in range(0, tris.size(), 3):
		var a := tris[t]
		var b := tris[t + 1]
		var c := tris[t + 2]
		var fn := (pos[b] - pos[a]).cross(pos[c] - pos[a])
		nrm[a] += fn
		nrm[b] += fn
		nrm[c] += fn
	for i in n:
		nrm[i] = nrm[i].normalized()

	# Cavity: how far the neighbours stand out above this vertex, per edge length.
	var nsum := PackedVector3Array()
	nsum.resize(n)
	var ncount := PackedInt32Array()
	ncount.resize(n)
	for t in range(0, tris.size(), 3):
		for k in 3:
			var a := tris[t + k]
			var b := tris[t + (k + 1) % 3]
			nsum[a] += pos[b]
			ncount[a] += 1
			nsum[b] += pos[a]
			ncount[b] += 1
	var cav := PackedFloat32Array()
	cav.resize(n)
	var spread := 3.3 / sqrt(float(n)) # about the mean edge length on this level
	for i in n:
		var avg := nsum[i] / float(ncount[i])
		cav[i] = (avg - pos[i]).dot(nrm[i]) / spread
	# One blur pass so cavity reads as soft hollows rather than per-vertex noise.
	var cav2 := PackedFloat32Array()
	cav2.resize(n)
	var csum := PackedFloat32Array()
	csum.resize(n)
	for t in range(0, tris.size(), 3):
		for k in 3:
			var a := tris[t + k]
			var b := tris[t + (k + 1) % 3]
			csum[a] += cav[b]
			csum[b] += cav[a]
	var cols := PackedColorArray()
	cols.resize(n)
	for i in n:
		cav2[i] = 0.5 * cav[i] + 0.5 * csum[i] / float(ncount[i])
		cols[i] = Color(clampf(0.5 + cav2[i] * 2.5, 0.0, 1.0), 0.0, 0.0)

	# Godot draws clockwise triangles as front faces.
	var idx := PackedInt32Array()
	idx.resize(tris.size())
	for t in range(0, tris.size(), 3):
		idx[t] = tris[t]
		idx[t + 1] = tris[t + 2]
		idx[t + 2] = tris[t + 1]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Unit icosphere: [directions, triangle indices counter-clockwise from outside].
static func _icosphere(level: int) -> Array:
	var t := (1.0 + sqrt(5.0)) * 0.5
	var v := PackedVector3Array([
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
	for i in v.size():
		v[i] = v[i].normalized()
	var f := PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
		1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
		4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
	for l in level:
		var mids := {}
		var nf := PackedInt32Array()
		for k in range(0, f.size(), 3):
			var a := f[k]
			var b := f[k + 1]
			var c := f[k + 2]
			var ab := _mid(v, mids, a, b)
			var bc := _mid(v, mids, b, c)
			var ca := _mid(v, mids, c, a)
			nf.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		f = nf
	# Make every triangle counter-clockwise seen from outside.
	for k in range(0, f.size(), 3):
		var a := v[f[k]]
		var b := v[f[k + 1]]
		var c := v[f[k + 2]]
		if (b - a).cross(c - a).dot(a + b + c) < 0.0:
			var tmp := f[k + 1]
			f[k + 1] = f[k + 2]
			f[k + 2] = tmp
	return [v, f]


static func _mid(v: PackedVector3Array, mids: Dictionary, a: int, b: int) -> int:
	var key := mini(a, b) * 1000003 + maxi(a, b)
	if mids.has(key):
		return mids[key]
	v.append(((v[a] + v[b]) * 0.5).normalized())
	mids[key] = v.size() - 1
	return v.size() - 1
