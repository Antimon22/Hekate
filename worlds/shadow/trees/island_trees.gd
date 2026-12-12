class_name IslandTrees
extends Node3D
## A few broad island trees (Poly Haven "Island Tree 01/02", CC0, art/island_trees)
## in small groups in the east of the map (+X), beyond the lake. Every
## material is swapped for island_tree.gdshader so they bend and flutter in the
## FX wind and the meteor's pressure wave. Placement comes from a fixed seed, so
## every player in a co-op game sees the same trees.

const MODELS := [
	preload("res://worlds/shadow/art/island_trees/island_tree_01.glb"),
	preload("res://worlds/shadow/art/island_trees/island_tree_02.glb"),
]
const DIR := "res://worlds/shadow/art/island_trees/"
const SHADER := preload("res://worlds/shadow/trees/island_tree.gdshader")

@export var terrain: Terrain
@export var path: FootPath
@export var start := Vector3.ZERO ## the player's start: keep trees off the line to the moon
@export var groups := 5
@export var per_group := Vector2i(2, 4)
@export var height_range := Vector2(8.0, 12.5) ## m; the models are 5.0 and 3.4 m
@export var area_x := Vector2(290.0, 800.0) ## east of the lake
@export var area_z := Vector2(-380.0, 380.0)
@export var spacing := 13.0
@export var seed_value := 4711

var trees: Array[Node3D] = []
var _mats := {} # "<model>:<material name>" -> ShaderMaterial (shared by all trees of one model)


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var placed: Array[Vector2] = []
	var tries := 0
	var g := 0
	while g < groups and tries < 400:
		tries += 1
		var c := Vector2(rng.randf_range(area_x.x, area_x.y), rng.randf_range(area_z.x, area_z.y))
		if not _ok(c, placed):
			continue
		g += 1
		var n := rng.randi_range(per_group.x, per_group.y)
		var made := 0
		for i in 30:
			if made >= n:
				break
			var at := c if made == 0 else c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(spacing, spacing * 2.2)
			if not _ok(at, placed):
				continue
			placed.append(at)
			_tree(at, rng)
			made += 1
	print("Island trees: %d in %d groups" % [trees.size(), g])


## Room for a tree here: dry, not steep, off the footpath, apart from the
## others and not standing in front of the moon as seen from the start.
func _ok(at: Vector2, placed: Array[Vector2]) -> bool:
	var half := terrain.size_m * 0.5 - 40.0
	if absf(at.x) > half or absf(at.y) > half:
		return false
	if terrain.get_height(at.x, at.y) < terrain.water_level + 0.8:
		return false
	if terrain.lake_enabled and terrain.lake_dn(at.x, at.y) < 1.15:
		return false # keep off the shore itself
	if terrain.get_normal(at.x, at.y).y < 0.93:
		return false
	if path and path.distance(at.x, at.y) < 8.0:
		return false
	for p in placed:
		if p.distance_to(at) < spacing:
			return false
	var m := FX.moon_dir()
	var to := Vector2(at.x - start.x, at.y - start.z)
	if absf(angle_difference(atan2(to.y, to.x), atan2(m.z, m.x))) < deg_to_rad(6.0):
		return false
	return true


func _tree(at: Vector2, rng: RandomNumberGenerator) -> void:
	var k := rng.randi_range(0, MODELS.size() - 1)
	var model := (MODELS[k] as PackedScene).instantiate() as Node3D
	var root := Node3D.new()
	root.name = "IslandTree%d" % trees.size()
	add_child(root)
	root.add_child(model)
	root.global_position = Vector3(at.x, terrain.get_height(at.x, at.y) - 0.15, at.y)
	root.rotation.y = rng.randf() * TAU
	var meshes: Array[MeshInstance3D] = []
	_collect(model, meshes)
	var aabb := AABB()
	var to_model := model.global_transform.affine_inverse()
	for mi in meshes:
		var box := (to_model * mi.global_transform) * mi.get_aabb()
		aabb = box if aabb.size == Vector3.ZERO else aabb.merge(box)
	var height := rng.randf_range(height_range.x, height_range.y)
	var s := height / maxf(aabb.end.y, 0.1)
	model.scale = Vector3.ONE * s
	var crown := maxf(aabb.size.x, aabb.size.z) * 0.5 * s
	for mi in meshes:
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var mname := src.resource_name if src else ""
			var key := "%d:%s" % [k, mname]
			if not _mats.has(key):
				_mats[key] = _material(k, mname)
			# Per-tree height/crown: instance uniforms would need the shader to
			# declare them; a duplicate per tree is cheap for a dozen trees.
			var m := (_mats[key] as ShaderMaterial).duplicate() as ShaderMaterial
			m.set_shader_parameter("tree_height", height)
			m.set_shader_parameter("crown_radius", crown)
			mi.set_surface_override_material(i, m)
		mi.extra_cull_margin = 3.0
		mi.visibility_range_end = 1600.0
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3 * s
	cyl.height = 3.0
	col.shape = cyl
	col.position.y = 1.5
	body.add_child(col)
	root.add_child(body)
	trees.append(root)


func _material(k: int, mname: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var bark := "island_tree_%02d_bark_" % (k + 1)
	if mname.ends_with("_leaves"):
		m.set_shader_parameter("part", 2)
		m.set_shader_parameter("albedo_tex", load(DIR + "leaves_diff.png"))
		m.set_shader_parameter("normal_tex", load(DIR + "leaves_nor.jpg"))
		m.set_shader_parameter("rough_tex", load(DIR + "leaves_rough.jpg"))
	elif mname.ends_with("_branches"):
		m.set_shader_parameter("part", 1)
		m.set_shader_parameter("albedo_tex", load(DIR + "branches_diff.jpg"))
		m.set_shader_parameter("normal_tex", load(DIR + "branches_nor.jpg"))
		m.set_shader_parameter("rough_tex", load(DIR + "branches_rough.jpg"))
	else:
		m.set_shader_parameter("part", 0)
		m.set_shader_parameter("albedo_tex", load(DIR + bark + "diff.jpg"))
		m.set_shader_parameter("normal_tex", load(DIR + bark + "nor.jpg"))
		m.set_shader_parameter("rough_tex", load(DIR + bark + "rough.jpg"))
	return m


func _collect(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)
