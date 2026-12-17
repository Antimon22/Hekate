class_name GefesselterGott
extends Node3D
## The bound god as one self-contained scene. Everything it needs lies in this folder.
## Drop the folder into a project (e.g. res://worlds/monster/giant/) and instance gefesselter_gott.tscn.

const DETAIL_MATS := {"Koerper": [4.0, 0.7], "Arm": [4.0, 0.7], "stein1": [2.0, 0.4], "stein2": [2.0, 0.4], "stein3": [2.0, 0.4],
	"pflaster": [2.0, 0.4], "putz": [2.5, 0.5], "Stumpf": [3.0, 0.6], "Kopf": [3.0, 0.6], "Innereien": [1.5, 0.3]}
const COLOR_STRENGTH := {"Koerper": 0.3, "Arm": 0.2, "Kopf": 0.25, "Stumpf": 0.35, "Innereien": 0.15}
const MOSS := {"Kopf": 0.15, "Koerper": 0.5, "Arm": 0.6}
const SHADE := {"Kopf": Vector3(0.52, 0.47, 0.39)}
const VC_DETAIL := ["Schuppe", "Sehne"]
## Old iron outside the city (rust.gdshader), metres per texture; wet flesh (flesh.gdshader).
const RUST := {"eisen": 2.6, "Eisen": 3.5, "Kette_Eisen": 1.6}
const FLESH := {"Innereien": 0.0, "Stumpf": 1.0}
const VC_MATS := ["Moosblatt", "Laub", "Ranke", "Ader", "Kopfmoos", "Haar", "Flamme", "Holz_dunkel"]
## The city's materials as scans (tex/stadt/, Poly Haven, CC0), city.gdshader:
## material -> [texture, what differs from CITY_BASE]
const CITY_MATS := {
	"stein1": ["rock_boulder_dry", {"tile": 2.6, "tint": Color(0.5, 0.485, 0.46), "grey": 0.65, "edge": 0.045}],
	"stein2": ["worn_rock_natural_01", {"tile": 2.2, "tint": Color(0.52, 0.5, 0.47), "grey": 0.75, "edge": 0.045}],
	"stein3": ["mossy_rock", {"tile": 2.8, "tint": Color(0.85, 0.82, 0.78), "grey": 0.3, "edge": 0.045}],
	"pflaster": ["worn_rock_natural_01", {"tile": 2.0, "tint": Color(0.56, 0.525, 0.48), "grey": 0.65, "moss_amount": 0.55, "relief": 0.025, "edge": 0.035}],
	"moos": ["mossy_rock", {"tile": 1.5, "tint": Color(0.5, 0.5, 0.42), "moss_amount": 2.4, "edge": 0.2, "relief": 0.0}],
	"putz": ["damaged_plaster", {"tile": 3.0, "tint": Color(0.8, 0.74, 0.64), "turn": false, "variation": 0.12, "moss_amount": 0.3, "relief": 0.02, "edge": 0.03}],
	"lehm": ["brown_mud_dry", {"tile": 2.4, "tint": Color(0.78, 0.7, 0.6), "grey": 0.5, "turn": false, "variation": 0.0, "moss_amount": 0.45, "relief": 0.0, "damp": 0.3, "bump": 0.8}],
	"holz": ["weathered_brown_planks", {"tile": 2.6, "grey": 0.35, "tint": Color(0.8, 0.74, 0.67), "turn": false, "moss_amount": 0.45, "relief": 0.018, "edge": 0.035}],
	"dunkel": ["weathered_brown_planks", {"tile": 2.2, "tint": Color(0.4, 0.34, 0.3), "turn": false, "moss_amount": 0.3, "relief": 0.018, "edge": 0.035}],
	"dach": ["worn_rock_natural_01", {"tile": 1.9, "tint": Color(0.5, 0.275, 0.18), "grey": 0.6, "variation": 0.35, "moss_amount": 0.5, "relief": 0.012, "edge": 0.045, "damp": 0.7}],
	"dach2": ["rock_surface", {"tile": 1.6, "tint": Color(0.5, 0.53, 0.57), "grey": 0.8, "variation": 0.3, "moss_amount": 0.5, "relief": 0.012, "edge": 0.04, "damp": 0.9}],
	"eisen": ["rust_coarse_01", {"tile": 1.5, "variation": 0.15, "moss_amount": 0.0, "metal": 1.0, "relief": 0.0, "edge": 0.03}],
	"rinne": ["rock_boulder_dry", {"tile": 2.4, "tint": Color(0.5, 0.47, 0.45), "grey": 0.5, "moss_amount": 0.3, "damp": 1.0}],
}
const CITY_BASE := {"variation": 0.18, "moss_amount": 0.7, "metal": 0.0, "relief": 0.035, "edge": 0.07, "damp": 0.5}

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
				if CITY_MATS.has(key) and _in_city(mi):
					mi.set_surface_override_material(i, _city_material(key))
				elif RUST.has(key) and not _in_city(mi):
					mi.set_surface_override_material(i, _rust_material(key))
					if chain:
						mi.extra_cull_margin = 10.0
				elif FLESH.has(key):
					mi.set_surface_override_material(i, _flesh_material(m as StandardMaterial3D))
					mi.extra_cull_margin = 10.0
				elif DETAIL_MATS.has(key) and m is StandardMaterial3D and (m as StandardMaterial3D).albedo_texture != null:
					mi.set_surface_override_material(i, _detail_material(m as StandardMaterial3D))
				elif VC_DETAIL.has(key):
					mi.set_surface_override_material(i, _vc_material("scale", 0.72, 0.55))
				elif key == "Ader" and str(mi.name).begins_with("Adern_Mauern"):
					mi.set_surface_override_material(i, _vein_material())
				elif VC_MATS.has(key) and m is BaseMaterial3D:
					var bm := m as BaseMaterial3D
					bm.vertex_color_use_as_albedo = true
					if key == "Haar":
						bm.albedo_color = Color(0.62, 0.58, 0.52)
					if key == "Ader":
						bm.albedo_color = Color(0.42, 0.3, 0.28) # veins, not neon
						bm.roughness = 0.6
						bm.metallic = 0.0
						bm.metallic_specular = 0.25
					if key != "Flamme": # these move with him
						mi.set_surface_override_material(i, _moving(bm))
	for c in n.get_children():
		_prepare(c)


## Is this mesh part of the city (stadt.glb)?
func _in_city(mi: MeshInstance3D) -> bool:
	var p := mi.get_parent()
	while p != null and p != self:
		if str(p.name) == "stadt":
			return true
		p = p.get_parent()
	return false


func _city_material(key: String) -> ShaderMaterial:
	if _cache.has("city_" + key):
		return _cache["city_" + key]
	var c: Array = CITY_MATS[key]
	var t := _dir + "/tex/stadt/"
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/city.gdshader")
	sm.set_shader_parameter("albedo_tex", load(t + str(c[0]) + "_diff_2k.jpg"))
	sm.set_shader_parameter("normal_tex", load(t + str(c[0]) + "_nor_gl_2k.jpg"))
	sm.set_shader_parameter("arh_tex", load(t + str(c[0]) + "_arh_2k.jpg"))
	sm.set_shader_parameter("moss_tex", load(t + "aerial_grass_rock_diff_2k.jpg"))
	sm.set_shader_parameter("moss_n", load(t + "aerial_grass_rock_nor_gl_2k.jpg"))
	sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
	var v: Dictionary = CITY_BASE.merged(c[1], true)
	for k: String in v:
		sm.set_shader_parameter(k, v[k])
	_cache["city_" + key] = sm
	return sm


func _vein_material() -> ShaderMaterial:
	if not _cache.has("vein"):
		var sm := ShaderMaterial.new()
		sm.shader = load("res://worlds/monster/veins/vein.gdshader")
		sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
		_cache["vein"] = sm
	return _cache["vein"]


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
	sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
	sm.set_shader_parameter("moss_amount", MOSS.get(key, 0.5))
	if SHADE.has(key):
		sm.set_shader_parameter("shade", SHADE[key])
	_cache[key] = _with_strands(sm)
	return sm


func _rust_material(key: String) -> ShaderMaterial:
	if _cache.has("rust_" + key):
		return _cache["rust_" + key]
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/rust.gdshader")
	var t := _dir + "/tex/stadt/rust_coarse_01"
	sm.set_shader_parameter("albedo_tex", load(t + "_diff_2k.jpg"))
	sm.set_shader_parameter("normal_tex", load(t + "_nor_gl_2k.jpg"))
	sm.set_shader_parameter("arh_tex", load(t + "_arh_2k.jpg"))
	sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
	sm.set_shader_parameter("moss_tex", load(_dir + "/tex/stadt/aerial_grass_rock_diff_2k.jpg"))
	sm.set_shader_parameter("moss_n", load(_dir + "/tex/stadt/aerial_grass_rock_nor_gl_2k.jpg"))
	sm.set_shader_parameter("tile", RUST[key])
	_cache["rust_" + key] = _with_strands(sm)
	return sm


func _flesh_material(m: StandardMaterial3D) -> ShaderMaterial:
	var key := "flesh_" + m.resource_name
	if _cache.has(key):
		return _cache[key]
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/flesh.gdshader")
	sm.set_shader_parameter("albedo_tex", m.albedo_texture)
	sm.set_shader_parameter("normal_tex", m.normal_texture)
	sm.set_shader_parameter("orm_tex", m.ao_texture if m.ao_texture != null else m.roughness_texture)
	sm.set_shader_parameter("relief_n", load(_dir + "/tex/detail_n.png"))
	sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
	sm.set_shader_parameter("pale", FLESH[m.resource_name])
	_cache[key] = _with_strands(sm)
	return sm


func _vc_material(key: String, rough: float, darken: float) -> ShaderMaterial:
	if _cache.has("vc_" + key):
		return _cache["vc_" + key]
	var sm := ShaderMaterial.new()
	sm.shader = load(_dir + "/detail_vc.gdshader")
	sm.set_shader_parameter("detail_n", load(_dir + "/tex/detail_n.png"))
	sm.set_shader_parameter("detail_a", load(_dir + "/tex/detail_a.png"))
	sm.set_shader_parameter("noise_tex", load(_dir + "/tex/rauschen.png"))
	sm.set_shader_parameter("rough", rough)
	sm.set_shader_parameter("darken", darken)
	_cache["vc_" + key] = _with_strands(sm)
	return sm
