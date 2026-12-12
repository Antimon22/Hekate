class_name GefesselterGott
extends Node3D
## The bound god as one self-contained scene. Everything it needs lies in this folder.
## Drop the folder into a project (e.g. res://worlds/monster/giant/) and instance gefesselter_gott.tscn.

const DETAIL_MATS := {"Koerper": [4.0, 0.7], "Arm": [4.0, 0.7], "stein1": [2.0, 0.4], "stein2": [2.0, 0.4], "stein3": [2.0, 0.4],
	"pflaster": [2.0, 0.4], "putz": [2.5, 0.5], "Stumpf": [3.0, 0.6], "Kopf": [3.0, 0.6], "Innereien": [1.5, 0.3]}
const COLOR_STRENGTH := {"Koerper": 0.3, "Arm": 0.2, "Kopf": 0.25, "Stumpf": 0.35, "Innereien": 0.15}
const VC_DETAIL := ["Schuppe", "Sehne"]
const VC_MATS := ["Moosblatt", "Laub", "Ranke", "Ader", "Kopfmoos", "Haar", "Kette_Eisen", "Flamme", "Holz_dunkel"]

var strands: GiantStrands
var _cache := {}
var _dir := ""


func _ready() -> void:
	_dir = (get_script() as Script).resource_path.get_base_dir()
	strands = GiantStrands.new()
	strands.name = "Strands"
	add_child(strands)
	var data = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/model/strands.json"))
	strands.setup(self, data if data != null else [])
	var files := DirAccess.get_files_at(_dir + "/model")
	for f in files:
		var name_ := f.trim_suffix(".import").trim_suffix(".remap")
		if name_.ends_with(".glb") and not has_node(name_.get_basename()):
			var part := (load(_dir + "/model/" + name_) as PackedScene).instantiate()
			part.name = name_.get_basename()
			add_child(part)
			_prepare(part)


func _prepare(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh:
			var chain := str(mi.name).begins_with("Deko_Kette_gross")
			for i in mi.mesh.get_surface_count():
				var m := mi.mesh.surface_get_material(i)
				if m == null:
					continue
				var key := m.resource_name
				if chain and m is StandardMaterial3D and (m as StandardMaterial3D).albedo_texture != null:
					mi.set_surface_override_material(i, _detail_material(m as StandardMaterial3D))
					mi.extra_cull_margin = 10.0
				elif DETAIL_MATS.has(key) and m is StandardMaterial3D and (m as StandardMaterial3D).albedo_texture != null:
					mi.set_surface_override_material(i, _detail_material(m as StandardMaterial3D))
					if key == "Innereien" or key == "Stumpf":
						mi.extra_cull_margin = 10.0
				elif VC_DETAIL.has(key):
					mi.set_surface_override_material(i, _vc_material("scale", 0.72, 0.8))
				elif VC_MATS.has(key) and m is BaseMaterial3D:
					var bm := m as BaseMaterial3D
					bm.vertex_color_use_as_albedo = true
					if key == "Haar":
						bm.albedo_color = Color(0.62, 0.58, 0.52)
					if key != "Flamme": # these move with him
						mi.set_surface_override_material(i, _moving(bm))
	for c in n.get_children():
		_prepare(c)


func _with_strands(sm: ShaderMaterial) -> ShaderMaterial:
	sm.set_shader_parameter("strand_tex", strands.texture)
	sm.set_shader_parameter("strand_count", float(strands.strands.size()))
	return sm


func _moving(m: BaseMaterial3D) -> ShaderMaterial:
	var key := "move_" + m.resource_name
	if not _cache.has(key):
		var sm := ShaderMaterial.new()
		sm.shader = load(_dir + "/vc_motion.gdshader")
		sm.set_shader_parameter("albedo", m.albedo_color)
		sm.set_shader_parameter("rough", m.roughness)
		_cache[key] = sm
	return _cache[key]


func _detail_material(m: StandardMaterial3D) -> ShaderMaterial:
	var key := m.resource_name
	if _cache.has(key):
		return _cache[key]
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/detail.gdshader")
	sm.set_shader_parameter("albedo_tex", m.albedo_texture)
	sm.set_shader_parameter("normal_tex", m.normal_texture)
	sm.set_shader_parameter("orm_tex", m.ao_texture if m.ao_texture != null else m.roughness_texture)
	sm.set_shader_parameter("detail_n", load(_dir + "/tex/detail_n.png"))
	sm.set_shader_parameter("detail_a", load(_dir + "/tex/detail_a.png"))
	var tiles: Array = DETAIL_MATS.get(key, [2.0, 0.4])
	sm.set_shader_parameter("tile_big", tiles[0])
	sm.set_shader_parameter("tile_small", tiles[1])
	if not DETAIL_MATS.has(key):
		sm.set_shader_parameter("color_strength", 0.2)
	sm.set_shader_parameter("desat", 0.0)
	if COLOR_STRENGTH.has(key):
		sm.set_shader_parameter("color_strength", COLOR_STRENGTH[key])
	if key == "Innereien":
		sm.set_shader_parameter("rough_min", 0.5)
		sm.set_shader_parameter("detail_strength", 0.4)
	_cache[key] = _with_strands(sm)
	return sm


func _vc_material(key: String, rough: float, darken: float) -> ShaderMaterial:
	if _cache.has("vc_" + key):
		return _cache["vc_" + key]
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/detail_vc.gdshader")
	sm.set_shader_parameter("detail_n", load(_dir + "/tex/detail_n.png"))
	sm.set_shader_parameter("detail_a", load(_dir + "/tex/detail_a.png"))
	sm.set_shader_parameter("rough", rough)
	sm.set_shader_parameter("darken", darken)
	_cache["vc_" + key] = _with_strands(sm)
	return sm
