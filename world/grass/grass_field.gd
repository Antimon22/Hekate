class_name GrassField
extends Node3D
## GPU-driven grass. Each LOD ring is a grid of tiles that all share ONE MultiMesh
## (a regular grid of blades). Tiles snap to world-aligned cells around the camera;
## the shader derives each blade's jitter, height, rotation and ground height from
## its world grid cell, so blades are stable while tiles move. No per-blade data
## on the CPU; memory is a few hundred KB regardless of field size.

@export var terrain: Terrain
@export var shader: Shader
@export_range(0.25, 2.0) var density_scale := 1.0 ## quality knob (blades per m² scales with this)
@export var blade_height := 3.1
## UNDERGROWTH: a dense, short sward that fills the base of the tall grass.
@export_enum("Tall", "Undergrowth") var profile := 0

## tile: metres, spacing: metres between blades, range: fade-in start/end, fade-out start/end
const LOD_DEFS := [
	{"tile": 16.0, "spacing": 0.13, "segments": 5, "width": 0.05, "range": Vector4(-2, -1, 22, 30), "shadows": true},
	{"tile": 32.0, "spacing": 0.24, "segments": 3, "width": 0.085, "range": Vector4(22, 30, 70, 90), "shadows": false},
	{"tile": 64.0, "spacing": 0.55, "segments": 1, "width": 0.17, "range": Vector4(70, 90, 190, 230), "shadows": false},
]

const UNDER_DEFS := [
	{"tile": 8.0, "spacing": 0.11, "segments": 2, "width": 0.04, "range": Vector4(-2, -1, 11, 15), "shadows": false},
	{"tile": 16.0, "spacing": 0.22, "segments": 1, "width": 0.075, "range": Vector4(11, 15, 32, 40), "shadows": false},
]

var _lods: Array[Dictionary] = []


func _ready() -> void:
	for def in _lod_defs():
		_lods.append(_make_lod(def))
	var total := 0
	for lod in _lods:
		total += lod.mm.instance_count * lod.tiles.size()
	print("%s: %d LODs, %d tiles, %d slots" % [name, _lods.size(), get_child_count(), total])


# --- Hooks for subclasses (see plant_field.gd) ---

func _lod_defs() -> Array:
	return UNDER_DEFS if profile == 1 else LOD_DEFS


## Grid spacing for a LOD; must divide the tile size exactly.
func _spacing(def: Dictionary) -> float:
	return def.tile / round(def.tile / (def.spacing / sqrt(density_scale)))


func _build_mesh(def: Dictionary) -> Mesh:
	return BladeMesh.build(def.segments)


func _setup_material(mat: ShaderMaterial, def: Dictionary) -> void:
	mat.set_shader_parameter("blade_width", def.width)
	mat.set_shader_parameter("blade_height", blade_height)
	if profile == 1:
		# Short sward: fresher, leafier, few dead blades, no meadow shortening,
		# leaning and curling more; it is not pushed far by the player.
		mat.set_shader_parameter("dead_share", 0.05)
		mat.set_shader_parameter("natural_bend", 0.9)
		mat.set_shader_parameter("meadow_short", 0.0)
		mat.set_shader_parameter("camera_clear", 0.5)
		mat.set_shader_parameter("mid_color", Color(0.11, 0.19, 0.07))
		mat.set_shader_parameter("tip_color", Color(0.3, 0.42, 0.2))


func _max_height() -> float:
	return blade_height * 1.6


func _make_lod(def: Dictionary) -> Dictionary:
	var tile: float = def.tile
	var spacing := _spacing(def) # divides the tile exactly for stable world cells
	var n := int(round(tile / spacing))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _build_mesh(def)
	mm.instance_count = n * n
	var buf := PackedFloat32Array()
	buf.resize(n * n * 12)
	var k := 0
	for z in n:
		for x in n:
			# Row-major 3x4: basis rows + origin column.
			buf[k] = 1.0; buf[k + 1] = 0.0; buf[k + 2] = 0.0; buf[k + 3] = (x + 0.5) * spacing
			buf[k + 4] = 0.0; buf[k + 5] = 1.0; buf[k + 6] = 0.0; buf[k + 7] = 0.0
			buf[k + 8] = 0.0; buf[k + 9] = 0.0; buf[k + 10] = 1.0; buf[k + 11] = (z + 0.5) * spacing
			k += 12
	mm.buffer = buf

	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("spacing", spacing)
	mat.set_shader_parameter("lod_range", def.range)
	_setup_material(mat, def)

	var reach: float = def.range.w
	var r := int(ceil(reach / tile))
	var tiles: Array[MultiMeshInstance3D] = []
	for i in (2 * r + 1) * (2 * r + 1):
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if def.shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		add_child(mi)
		tiles.append(mi)
	return {"tile": tile, "r": r, "range": def.range, "mm": mm, "tiles": tiles, "cell": Vector2i(1 << 30, 0), "shadows": def.shadows}


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := Vector2(cam.global_position.x, cam.global_position.z)
	for lod in _lods:
		var tile: float = lod.tile
		var cell := Vector2i((c / tile).floor())
		var moved: bool = cell != lod.cell
		lod.cell = cell
		var r: int = lod.r
		var rng: Vector4 = lod.range
		var i := 0
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var mi: MultiMeshInstance3D = lod.tiles[i]
				i += 1
				var corner := Vector2(cell.x + dx, cell.y + dz) * tile
				if moved:
					mi.position = Vector3(corner.x, 0.0, corner.y)
					var hr := terrain.height_range(corner, tile)
					var margin := 1.5
					mi.custom_aabb = AABB(
						Vector3(-margin, hr.x - 0.5, -margin),
						Vector3(tile + 2.0 * margin, hr.y - hr.x + _max_height() + 1.0, tile + 2.0 * margin))
				# Only draw tiles that overlap this LOD's distance band.
				var nearest := (c - c.clamp(corner, corner + Vector2(tile, tile))).length()
				var farthest := maxf(
					maxf((c - corner).length(), (c - corner - Vector2(tile, 0)).length()),
					maxf((c - corner - Vector2(0, tile)).length(), (c - corner - Vector2(tile, tile)).length()))
				mi.visible = nearest < rng.w and farthest > rng.x


## Shadows of the near blades on or off. Off while flying as a bird: from
## above, the ring of shadowed grass around the camera (and its edge, where
## the far, shadowless blades begin) reads as a big dark patch under you.
func set_shadows(on: bool) -> void:
	for lod in _lods:
		var cast: bool = on and lod.shadows
		for mi: MultiMeshInstance3D in lod.tiles:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
