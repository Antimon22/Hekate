extends Node3D
## What is left of the households in the ruined houses: tables, stools, shelves,
## chests, barrels and crockery, standing, leaning or knocked over. refit.gd
## noted at import where the old cubes stood (meta "places", "room").
## Models: Poly Haven, CC0 (models/LICENSES.md).

const GROUND := 0.24
const FAR_BIG := 55.0 ## not drawn beyond this
const FAR_SMALL := 26.0
const DIR := "res://worlds/monster/houses/models/"
## Model -> [colour, how grey, how dusty]
const LOOK := {
	"wooden_table_02": [Color(0.36, 0.35, 0.34), 0.7, 0.8],
	"wooden_stool_01": [Color(0.62, 0.55, 0.48), 0.2, 0.7],
	"wooden_stool_02": [Color(0.55, 0.5, 0.46), 0.45, 0.7],
	"wooden_bookshelf_worn": [Color(0.5, 0.44, 0.38), 0.2, 0.9],
	"wine_barrel_01": [Color(0.55, 0.53, 0.5), 0.5, 0.8],
	"wooden_crate_01": [Color(0.5, 0.48, 0.46), 0.6, 0.8],
	"planter_pot_clay": [Color(0.7, 0.62, 0.56), 0.25, 0.7],
	"wooden_bucket_01": [Color(0.5, 0.47, 0.44), 0.5, 0.6],
	"wooden_bucket_02": [Color(0.5, 0.47, 0.44), 0.5, 0.6],
	"hessian_230": [Color(0.5, 0.44, 0.36), 0.3, 0.75],
}

var stats := {"houses": 0, "things": 0}
var _rng := RandomNumberGenerator.new()
var _parts := {} ## model -> [[mesh, transform], ...]
var _box := {} ## model -> AABB
var _mats := {}
var _noise: Texture2D
var _house: Node3D
var _body: StaticBody3D


func _ready() -> void:
	_noise = load("res://worlds/monster/giant/tex/rauschen.png")
	_read("wooden_table_02")
	for m: String in ["wooden_stool_01", "wooden_stool_02", "wooden_bookshelf_worn", "wine_barrel_01", "wooden_bucket_01", "wooden_bucket_02",
			"wooden_crate_01", "planter_pot_clay", "wooden_bowl_01", "wooden_lantern_01", "wooden_candlestick", "ceramic_pot"]:
		_read(m)
	_break_table()
	_open_chest()
	_parts["sack"] = [[_sack(), Transform3D.IDENTITY]]
	_box["sack"] = (_parts["sack"][0][0] as Mesh).get_aabb()
	var city := get_parent().get_node("Giant/stadt")
	for mi: MeshInstance3D in city.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("places"):
			_furnish(mi)
	print("[furniture] %s" % stats)


# --------------------------------------------------------------- models ----

func _read(model: String) -> void:
	var scene := (load(DIR + "%s/%s.gltf" % [model, model]) as PackedScene).instantiate() as Node3D
	var out: Array = []
	var box := AABB()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var at := Transform3D.IDENTITY
		var n: Node3D = mi
		while n != scene:
			at = n.transform * at
			n = n.get_parent()
		out.append([mi.mesh, at, str(mi.name)])
		for s in mi.mesh.get_surface_count():
			mi.mesh.surface_set_material(s, _dusty(model, mi.mesh.surface_get_material(s)))
		var b := at * mi.mesh.get_aabb()
		box = b if out.size() == 1 else box.merge(b)
	scene.free()
	_parts[model] = out
	_box[model] = box


func _dusty(model: String, from: Material) -> Material:
	var m := from as StandardMaterial3D
	if m == null or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return from
	if _mats.has(m):
		return _mats[m]
	return _shade(m, model, m.albedo_texture, m.normal_texture, m.roughness_texture, m.metallic_texture == null)


func _shade(key: Variant, model: String, colour: Texture2D, normal: Texture2D, arm: Texture2D, only_rough: bool) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://worlds/monster/houses/dusty.gdshader")
	sm.set_shader_parameter("albedo_tex", colour)
	sm.set_shader_parameter("normal_tex", normal)
	sm.set_shader_parameter("arm_tex", arm)
	sm.set_shader_parameter("only_rough", only_rough)
	sm.set_shader_parameter("noise_tex", _noise)
	var look: Array = LOOK.get(model, [Color(0.6, 0.55, 0.5), 0.35, 0.6])
	sm.set_shader_parameter("tint", Vector3(look[0].r, look[0].g, look[0].b))
	sm.set_shader_parameter("grey", look[1])
	sm.set_shader_parameter("dust", look[2])
	_mats[key] = sm
	return sm


## The table without one leg, and the leg.
func _break_table() -> void:
	var mesh: Mesh = _parts["wooden_table_02"][0][0]
	var leg := AABB(Vector3(0.38, -0.1, 0.15), Vector3(0.2, 0.9, 0.2))
	for part: Array in [["table_broken", false], ["table_leg", true]]:
		var out := ArrayMesh.new()
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var left := PackedInt32Array()
			for t in range(0, idx.size(), 3):
				var of_leg := leg.has_point(v[idx[t]]) and leg.has_point(v[idx[t + 1]]) and leg.has_point(v[idx[t + 2]])
				if of_leg == part[1]:
					left.append_array([idx[t], idx[t + 1], idx[t + 2]])
			arr[Mesh.ARRAY_INDEX] = left
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_material(s, mesh.surface_get_material(s))
		_parts[part[0]] = [[out, Transform3D.IDENTITY, ""]]
		_box[part[0]] = _box["wooden_table_02"] if not part[1] else leg


## The chest without its lid, and the lid (hinge = its back edge at the origin).
func _open_chest() -> void:
	var chest: Array = []
	var lid: Array = []
	for p: Array in _parts["wooden_crate_01"]:
		if "lid" in p[2] or "latch" in p[2]:
			lid.append([p[0], Transform3D(Basis.IDENTITY, Vector3(0, -0.3, 0.2)) * p[1], p[2]])
		else:
			chest.append(p)
	_parts["chest_open"] = chest
	_box["chest_open"] = _box["wooden_crate_01"]
	_parts["chest_lid"] = lid
	_box["chest_lid"] = AABB(Vector3(-0.35, 0, 0), Vector3(0.7, 0.04, 0.4))


## A sack of straw to sleep on, lain flat, 2.45 x 1.2 m.
func _sack() -> ArrayMesh:
	const NX := 30
	const NZ := 16
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 1.3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for up: float in [1.0, -1.0]:
		var base := 0 if up > 0.0 else (NX + 1) * (NZ + 1)
		for j in NZ + 1:
			for i in NX + 1:
				var u := float(i) / NX * 2.0 - 1.0
				var w := float(j) / NZ * 2.0 - 1.0
				var rim := pow(maxf(0.0, 1.0 - pow(absf(u), 5.0)), 0.5) * pow(maxf(0.0, 1.0 - pow(absf(w), 4.0)), 0.5)
				var p := Vector3(u * 1.22, 0.0, w * 0.58)
				p.x += noise.get_noise_2d(w * 1.5, u + 9.0) * 0.07
				p.z += noise.get_noise_2d(u * 2.0, w + 4.0) * 0.08
				var lump := noise.get_noise_2d(u * 2.4, w * 1.3) * 0.11 + noise.get_noise_2d(u * 7.0, w * 4.0) * 0.035
				p.y = 0.1 + up * rim * (0.085 + (lump if up > 0.0 else 0.0))
				if up > 0.0: # where one lay it is pressed flat
					p.y -= 0.05 * exp(-(w * w * 4.0 + (u + 0.1) * (u + 0.1) * 1.5))
				st.set_uv(Vector2(p.x, p.z) * 1.1)
				st.add_vertex(p)
		for j in NZ:
			for i in NX:
				var a := base + j * (NX + 1) + i
				var q := [a, a + 1, a + NX + 1, a + 1, a + NX + 2, a + NX + 1]
				if up < 0.0:
					q.reverse()
				for k: int in q:
					st.add_index(k)
	st.generate_normals()
	st.generate_tangents()
	var t := DIR + "hessian_230/hessian_230_"
	st.set_material(_shade("sack", "hessian_230", load(t + "diff_1k.jpg"), load(t + "nor_gl_1k.jpg"), load(t + "arm_1k.jpg"), false))
	return st.commit()


# -------------------------------------------------------------- placing ----

## Puts a thing into the house. solid: one bumps into it.
func _put(model: String, at: Transform3D, solid := false, small := false) -> void:
	stats.things += 1
	for p: Array in _parts[model]:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.transform = at * (p[1] as Transform3D)
		mi.visibility_range_end = FAR_SMALL if small else FAR_BIG
		mi.visibility_range_end_margin = 4.0
		if small:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_house.add_child(mi)
	if solid:
		var box: AABB = _box[model]
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		var size := at.basis.get_scale()
		shape.size = box.size * size * 0.94
		cs.shape = shape
		cs.transform = Transform3D(at.basis.orthonormalized(), at * box.get_center())
		_body.add_child(cs)


## Standing at p, turned by yaw (degrees), so many times as large.
func _stand(p: Vector3, yaw: float, size: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)) * Basis.from_scale(size), p)


## Lying: `lie` turns the model over; it is set down so that its lowest corner
## touches the floor at p.
func _lie(model: String, p: Vector3, yaw: float, lie: Basis, size: Vector3) -> Transform3D:
	var b := Basis(Vector3.UP, deg_to_rad(yaw)) * lie * Basis.from_scale(size)
	var box := Transform3D(b, Vector3.ZERO) * (_box[model] as AABB)
	var c := b * (_box[model] as AABB).get_center()
	return Transform3D(b, Vector3(p.x - c.x, p.y - box.position.y, p.z - c.z))


func _some(x: float) -> float:
	return _rng.randf_range(-x, x)


func _furnish(mi: MeshInstance3D) -> void:
	stats.houses += 1
	_rng.seed = hash(str(mi.name)) + 77
	_house = mi
	_body = StaticBody3D.new()
	_body.add_to_group("furniture")
	mi.add_child(_body)
	var table := Vector3.INF
	for p: Array in mi.get_meta("places"):
		match p[0]:
			"table":
				table = p[1]
				_table(p[1])
			"stool":
				_stool(p[1], table)
			"shelf":
				_shelf(p[1])
			"chest":
				_chest(p[1])
			"mattress":
				if _rng.randf() < 0.85:
					_put("sack", p[1])
	_corners(mi.get_meta("room"))


func _table(p: Vector3) -> void:
	var size := Vector3(1.55, 1.12, 1.45)
	var luck := _rng.randf()
	if luck < 0.4: # still stands
		var at := _stand(p, _some(9.0), size)
		_put("wooden_table_02", at, true)
		var top := 0.8 * size.y + 0.002
		var flat := at.basis.orthonormalized()
		for thing: Array in [["wooden_candlestick", 0.7, Vector3(-0.45, top, 0.1), 1.2], ["wooden_bowl_01", 0.75, Vector3(0.1, top, -0.15), 1.1], ["ceramic_pot", 0.45, Vector3(0.5, top, 0.12), 0.75]]:
			if _rng.randf() < thing[1]:
				var spot: Vector3 = thing[2] + Vector3(_some(0.08), 0, _some(0.08))
				if thing[0] == "wooden_candlestick" and _rng.randf() < 0.5:
					_put(thing[0], _lie(thing[0], p + flat * spot, _some(180), Basis(Vector3.BACK, PI * 0.5), Vector3.ONE * thing[3]), false, true)
				else:
					_put(thing[0], _stand(p + flat * spot, _some(180), Vector3.ONE * thing[3]), false, true)
	elif luck < 0.75: # one leg is off: it leans on that corner
		var drop := 0.73 * size.y
		var corner := Vector2(0.57 * size.x, 0.35 * size.z)
		var far := Vector2(0.45 * size.x, 0.25 * size.z)
		# It tips over the two legs next to the missing one.
		var axis := Vector3(-(corner.x + far.x), 0, corner.y + far.y).normalized()
		var reach := absf(Vector2(corner.x, corner.y).dot(Vector2(axis.z, -axis.x)))
		var angle := asin(clampf(drop / (reach + drop), 0.0, 0.9)) * 0.62
		var tilt := Basis(axis, angle)
		if (tilt * Vector3(corner.x, 0, corner.y)).y > 0.0:
			tilt = Basis(axis, -angle)
		_put("table_broken", _lie("wooden_table_02", p, _some(20), tilt, size), true)
		_put("table_leg", _lie("table_leg", p + Vector3(0.9, 0.0, 0.75), _some(180), Basis(Vector3.BACK, PI * 0.5), size), false, true)
		_put("wooden_bowl_01", _lie("wooden_bowl_01", p + Vector3(1.0, 0, -0.1), _some(180), Basis(Vector3.RIGHT, PI * 0.93), Vector3.ONE * 1.1), false, true)
	else: # knocked over
		_put("wooden_table_02", _lie("wooden_table_02", p, _some(25), Basis(Vector3.RIGHT, PI * 0.5 + 0.03), size), true)
		_put("ceramic_pot", _lie("ceramic_pot", p + Vector3(_some(0.5), 0, 0.85), _some(180), Basis(Vector3.BACK, 1.35), Vector3.ONE * 0.75), false, true)


func _stool(p: Vector3, table: Vector3) -> void:
	var luck := _rng.randf()
	if luck < 0.12:
		return
	if table != Vector3.INF: # out from under the table
		p += ((p - table) * Vector3(1, 0, 1)).normalized() * 0.15
	if luck < 0.35: # a bench
		var size := Vector3(4.4, 2.9, 2.9)
		if _rng.randf() < 0.6:
			_put("wooden_stool_02", _stand(p, _some(20), size), true)
		else:
			_put("wooden_stool_02", _lie("wooden_stool_02", p, _some(60), Basis(Vector3.RIGHT, 1.75), size), true)
	elif luck < 0.68:
		_put("wooden_stool_01", _stand(p, _some(180), Vector3.ONE * 1.25), true)
	else:
		_put("wooden_stool_01", _lie("wooden_stool_01", p, _some(180), Basis(Vector3.BACK, 1.83), Vector3.ONE * 1.25), true)


func _shelf(p: Vector3) -> void:
	var wall := signf(p.x) # it stands at that wall, its open side to the room
	var size := Vector3(1.15, 1.12, 0.95)
	var at := Vector3(p.x + wall * 0.0, p.y, p.z)
	if _rng.randf() < 0.28: # fell on its face, the far end on a crate
		_put("wooden_bookshelf_worn", _lie("wooden_bookshelf_worn", at - Vector3(wall * 0.75, 0, 0), -90.0 * wall + _some(8), Basis(Vector3.RIGHT, PI * 0.5 - 0.06), size), true)
		return
	var stand := _stand(at, -90.0 * wall + _some(2.0), size)
	stand.basis = Basis(Vector3.RIGHT, deg_to_rad(_some(2.2))) * stand.basis # leans along the wall
	_put("wooden_bookshelf_worn", stand, true)
	for board: float in [0.115, 0.395, 0.675, 0.965, 1.285, 1.665]:
		for k in 3:
			if _rng.randf() > 0.42:
				continue
			var spot := stand * Vector3(-0.45 + k * 0.45 + _some(0.07), board, 0.02 + _some(0.05))
			var thing: String = ["wooden_bowl_01", "planter_pot_clay", "ceramic_pot", "wooden_candlestick"][_rng.randi() % 4]
			var big: float = {"wooden_bowl_01": 0.95, "planter_pot_clay": 0.95, "ceramic_pot": 0.6, "wooden_candlestick": 1.05}[thing]
			if thing == "planter_pot_clay" and _rng.randf() < 0.4:
				_put(thing, _lie(thing, spot, _some(180), Basis(Vector3.BACK, PI * 0.5), Vector3.ONE * big), false, true)
			else:
				_put(thing, _stand(spot, _some(180), Vector3.ONE * big), false, true)


func _chest(p: Vector3) -> void:
	var size := Vector3.ONE * 1.45
	var yaw := (180.0 if p.z > 0.0 else 0.0) + _some(8)
	var at := _stand(p, yaw, size)
	if _rng.randf() < 0.35:
		_put("wooden_crate_01", at, true)
		return
	_put("chest_open", at, true)
	if _rng.randf() < 0.6: # the lid hangs open
		_put("chest_lid", at * Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(_rng.randf_range(75, 108))), Vector3(0, 0.3, -0.2)))
	else: # or leans against its front
		_put("chest_lid", at * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-68.0)) * Basis(Vector3.UP, _some(0.06)), Vector3(_some(0.1), 0.02, 0.42)))


## Barrels, buckets and pots in the corners that are free.
func _corners(room: Array) -> void:
	var half: Vector2 = room[0]
	var door: float = room[1]
	var spots: Array[Vector3] = []
	for side: float in [1.0, -1.0]:
		var x := side * (half.x - 0.62)
		if door == INF or absf(x - door) > 2.0:
			spots.append(Vector3(x, GROUND, half.y - 0.62))
	if room[2]: # under the high end of the stair
		spots.append(Vector3(half.x - 0.7, GROUND, -half.y + 0.65))
	for at in spots:
		var inward := Vector3(-signf(at.x), 0, -signf(at.z))
		var luck := _rng.randf()
		if luck < 0.5:
			_put("wine_barrel_01", _stand(at, _some(180), Vector3.ONE * 1.3), true)
			if _rng.randf() < 0.45:
				_put("wooden_lantern_01", _stand(at + Vector3(0, 0.87 * 1.3 - 0.03, 0), _some(180), Vector3.ONE * 1.1), false, true)
		elif luck < 0.8:
			_put("wine_barrel_01", _lie("wine_barrel_01", at + inward * 0.12, 90.0 + _some(25), Basis(Vector3.RIGHT, PI * 0.5), Vector3.ONE * 1.3), true)
		else:
			_put("wooden_crate_01", _stand(at + inward * Vector3(0.1, 0, 0), _some(12), Vector3.ONE * 1.3), true)
		var next := at + Vector3(inward.x * (0.95 + _rng.randf() * 0.2), 0, inward.z * _rng.randf_range(-0.1, 0.15))
		match _rng.randi() % 5:
			0:
				_put("wooden_bucket_01", _stand(next, _some(180), Vector3.ONE * 1.25), false, true)
			1:
				_put("wooden_bucket_02", _stand(next, _some(180), Vector3.ONE * 1.1), false, true)
			2:
				_put("wooden_bucket_02", _lie("wooden_bucket_02", next, _some(180), Basis(Vector3.BACK, 1.9), Vector3.ONE * 1.1), false, true)
			3:
				_put("planter_pot_clay", _lie("planter_pot_clay", next, _some(180), Basis(Vector3.BACK, 1.45), Vector3.ONE * 1.6), false, true)
				_put("planter_pot_clay", _stand(next + Vector3(0, 0, inward.z * 0.5), _some(180), Vector3.ONE * 1.9), false, true)
