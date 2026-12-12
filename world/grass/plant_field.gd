class_name PlantField
extends GrassField
## A sparser layer of larger plants (rush clumps, wildflowers) on the same
## camera-snapped tile system as the grass. Every LOD uses the SAME grid, so
## a plant keeps its place and the LODs swap per plant (dithered) instead of
## fading. Placement, species and patches are decided in plants.gdshader.

enum Kind { RUSHES, DAISY, YARROW, HAREBELL, BUTTERCUP, PANICLE_GRASS, TIMOTHY, GROUND_COVER }

@export var kind := Kind.RUSHES
@export var plant_height := 2.0
@export var plant_spacing := 1.45 ## metres between candidate slots
@export_range(0.0, 1.0) var fill := 0.6 ## chance a slot holds a plant at the heart of a drift
@export var near_end := Vector2(30, 40) ## detailed mesh hands over to the simple one here
@export var far_end := Vector2(130, 160)
@export var far_lod := true ## false: only the detailed mesh, out to near_end


func _lod_defs() -> Array:
	var lods := [{"tile": 16.0, "detail": 1, "range": Vector4(-2, -1, near_end.x, near_end.y), "shadows": kind != Kind.GROUND_COVER}]
	if far_lod:
		lods.append({"tile": 32.0, "detail": 0, "range": Vector4(near_end.x, near_end.y, far_end.x, far_end.y), "shadows": false})
	return lods


func _spacing(_def: Dictionary) -> float:
	return 16.0 / round(16.0 / plant_spacing) # identical for all tile sizes (multiples of 16)


func _build_mesh(def: Dictionary) -> Mesh:
	match kind:
		Kind.DAISY: return PlantMesh.daisy(def.detail)
		Kind.YARROW: return PlantMesh.yarrow(def.detail)
		Kind.HAREBELL: return PlantMesh.harebell(def.detail)
		Kind.BUTTERCUP: return PlantMesh.buttercup(def.detail)
		Kind.PANICLE_GRASS: return PlantMesh.panicle_grass(def.detail)
		Kind.TIMOTHY: return PlantMesh.timothy(def.detail)
		Kind.GROUND_COVER: return PlantMesh.ground_cover(def.detail)
	return PlantMesh.rushes(def.detail)


func _setup_material(mat: ShaderMaterial, _def: Dictionary) -> void:
	mat.set_shader_parameter("kind", int(kind))
	mat.set_shader_parameter("plant_height", plant_height)
	mat.set_shader_parameter("density", fill)


func _max_height() -> float:
	return plant_height * 1.3 + 2.6 # + tall_lift (plants.gdshader)
