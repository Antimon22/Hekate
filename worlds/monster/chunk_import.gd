@tool
extends EditorScenePostImport
## Runs when the creature's models are imported: cuts the huge meshes into
## blocks of CELL metres, each with its own levels of detail. So what is near is
## drawn finely and what is far (or behind you) coarsely or not at all. The
## result lives in .godot/ only; the .glb files stay as they are.

const CELL := 40.0
const MIN_SIZE := 48.0 ## smaller meshes stay whole
## Small dressing: casts no shadow and is left out beyond this distance.
const DRESSING := {"Deko_Moosblatt": 170.0, "Pflanzen": 170.0, "Kleinzeug": 140.0, "Haengeranken": 220.0,
	"Ranken": 260.0, "Adern_Mauern": 220.0, "Fackelhalter": 160.0, "Moos_Kopf": 260.0}
## Left as they are: the blood reads the channels from these.
const KEEP := ["Kanaele", "Stege_Kanaele"]
## Leaf materials of the model (flat squares) become photographed sprigs:
## material -> [picture, size against the old square].
const LEAVES := {"Laub": ["leaf_ivy", 2.1], "Moosblatt": ["leaf_moss", 1.9]}

var _leaf_mats := {}


func _post_import(scene: Node) -> Object:
	_leaf_mats.clear()
	var list := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		list.append(scene)
	for mi: MeshInstance3D in list:
		_leafify(mi)
		_chunk(mi, scene)
	return scene


## Every square of a leaf material (two triangles, four corners) is rebuilt as a
## bigger card with a leaf picture on it, turned a little differently each.
func _leafify(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var has := false
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		has = has or (m != null and LEAVES.has(m.resource_name))
	if not has:
		return
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		if mat != null and LEAVES.has(mat.resource_name):
			var kind: Array = LEAVES[mat.resource_name]
			var pic: String = kind[0]
			# The bushes and small trees get broad leaves, what hangs and climbs ivy.
			if mat.resource_name == "Laub" and str(mi.name).begins_with("Pflanzen"):
				pic = "leaf_broad"
			arr = _cards(arr, kind[1])
			mat = _leaf_material(pic)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, mat)
		out.surface_set_name(out.get_surface_count() - 1, mesh.surface_get_name(s))
	mi.mesh = out


func _leaf_material(pic: String) -> ShaderMaterial:
	if not _leaf_mats.has(pic):
		var m := ShaderMaterial.new()
		m.resource_name = "Blattbild"
		m.shader = load("res://worlds/monster/plants/leaf.gdshader")
		m.set_shader_parameter("leaf", load("res://worlds/monster/plants/%s.png" % pic))
		_leaf_mats[pic] = m
	return _leaf_mats[pic]


func _cards(arr: Array, scale: float) -> Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var col: Variant = arr[Mesh.ARRAY_COLOR]
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nc := PackedColorArray()
	var nu := PackedVector2Array()
	var ni := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var t := 0
	while t < idx.size():
		var tone: Color = col[idx[t]] if col != null else Color(0.1, 0.18, 0.05)
		var unique := {}
		if t + 6 <= idx.size():
			for k in 6:
				unique[idx[t + k]] = true
		var normal := (v[idx[t + 2]] - v[idx[t]]).cross(v[idx[t + 1]] - v[idx[t]]).normalized()
		var first := nv.size()
		if unique.size() == 4:
			var mid := Vector3.ZERO
			var half := 0.0
			for i: int in unique:
				mid += v[i] * 0.25
			for i: int in unique:
				half = maxf(half, v[i].distance_to(mid))
			half *= scale * 0.71
			var x := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			x = x.rotated(normal, rng.randf() * TAU)
			var y := normal.cross(x)
			# Cupped a little, so it does not vanish when seen edge on.
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				var lift := normal * half * 0.22 * (c.x * c.y)
				nv.append(mid + (x * c.x + y * c.y) * half + lift)
				nn.append(normal)
				nc.append(tone)
				nu.append(c * 0.5 + Vector2(0.5, 0.5))
			for k: int in [0, 1, 2, 2, 1, 3]:
				ni.append(first + k)
			t += 6
		else:
			for k in 3:
				nv.append(v[idx[t + k]])
				nn.append(normal)
				nc.append(tone)
				nu.append(Vector2(-1.0, -1.0))
				ni.append(first + k)
			t += 3
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_COLOR] = nc
	out[Mesh.ARRAY_TEX_UV] = nu
	out[Mesh.ARRAY_INDEX] = ni
	return out


func _chunk(mi: MeshInstance3D, scene: Node) -> void:
	var name_ := str(mi.name)
	if mi.mesh == null or KEEP.any(func(k: String) -> bool: return name_.begins_with(k)):
		return
	var far := 0.0
	for k: String in DRESSING:
		if name_.begins_with(k):
			far = DRESSING[k]
	var box := mi.mesh.get_aabb()
	if maxf(box.size.x, box.size.z) < MIN_SIZE:
		if far > 0.0:
			_range(mi, far)
		return
	var mesh := mi.mesh as ArrayMesh
	var cells := {} # Vector2i -> ImporterMesh
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var tris := {} # Vector2i -> indices of this block
		for t in range(0, idx.size(), 3):
			var c := (v[idx[t]] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0
			var key := Vector2i(floori(c.x / CELL), floori(c.z / CELL))
			if not tris.has(key):
				tris[key] = PackedInt32Array()
			tris[key].append(t)
		var remap := PackedInt32Array()
		remap.resize(v.size())
		for key: Vector2i in tris:
			remap.fill(-1)
			var used := PackedInt32Array()
			var out := PackedInt32Array()
			for t: int in tris[key]:
				for e in 3:
					var i := idx[t + e]
					if remap[i] < 0:
						remap[i] = used.size()
						used.append(i)
					out.append(remap[i])
			var part := []
			part.resize(Mesh.ARRAY_MAX)
			part[Mesh.ARRAY_INDEX] = out
			part[Mesh.ARRAY_VERTEX] = _pick(v, used)
			for a: int in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR]:
				if arr[a] != null:
					part[a] = _pick(arr[a], used)
			if arr[Mesh.ARRAY_TANGENT] != null:
				var from: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
				var tan := PackedFloat32Array()
				tan.resize(used.size() * 4)
				for n in used.size():
					for k in 4:
						tan[n * 4 + k] = from[used[n] * 4 + k]
				part[Mesh.ARRAY_TANGENT] = tan
			if not cells.has(key):
				cells[key] = ImporterMesh.new()
			(cells[key] as ImporterMesh).add_surface(Mesh.PRIMITIVE_TRIANGLES, part, [], {},
				mesh.surface_get_material(s), mesh.surface_get_name(s))
	for key: Vector2i in cells:
		var im: ImporterMesh = cells[key]
		im.generate_lods(60.0, 25.0, [])
		var child := MeshInstance3D.new()
		child.name = "%s_%d_%d" % [name_, key.x, key.y]
		child.mesh = im.get_mesh()
		child.cast_shadow = mi.cast_shadow
		if far > 0.0:
			_range(child, far)
		mi.add_child(child)
		child.owner = scene
	mi.mesh = null


func _pick(from: Variant, used: PackedInt32Array) -> Variant:
	var out: Variant = from.duplicate()
	out.resize(used.size())
	for n in used.size():
		out[n] = from[used[n]]
	return out


func _range(mi: MeshInstance3D, far: float) -> void:
	mi.visibility_range_end = far
	mi.visibility_range_end_margin = 12.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
