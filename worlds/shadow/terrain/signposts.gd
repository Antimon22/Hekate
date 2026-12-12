class_name SignPosts
extends Node3D
## Moss-grown stone trolls (art/signposts, two models) as waymarks at the edge of the
## FootPath, far apart, facing the path. The first sits where the path passes closest to the
## start, the rest follow every `spacing` metres in both directions, on
## alternating sides. Placement comes from a fixed seed, so every
## player in a co-op game sees the same ones.

const MODELS := [
	preload("res://worlds/shadow/art/signposts/signpost_1.glb"),
	preload("res://worlds/shadow/art/signposts/signpost_2.glb"),
]

@export var terrain: Terrain
@export var path: FootPath
@export var start := Vector3.ZERO ## the player's start
@export var spacing := Vector2(150.0, 210.0) ## metres along the path between two posts
@export var side_offset := 1.75 ## metres from the path centreline: right at the edge of the tread (~1.4 m), where the grass is trampled short
@export var height := 1.7 ## metres; the models are ~1.2 m tall
@export var seed_value := 2207

var posts: Array[Node3D] = []


func _ready() -> void:
	var pts := path.points
	if pts.size() < 3:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# The path point closest to the start.
	var s := Vector2(start.x, start.z)
	var first := 0
	for i in pts.size():
		if pts[i].distance_squared_to(s) < pts[first].distance_squared_to(s):
			first = i
	_post(first, 1.0, rng)
	for dir in [1, -1]:
		var i := first
		var side := -1.0 if dir == 1 else 1.0
		while true:
			i += dir * int(rng.randf_range(spacing.x, spacing.y))
			if i < 2 or i > pts.size() - 3:
				break
			# Wet or steep there: try a little further on.
			var tries := 0
			while not _post(i, side, rng) and tries < 12 and i > 12 and i < pts.size() - 13:
				i += dir * 10
				tries += 1
			side = -side
	print("SignPosts: %d along %d m of path" % [posts.size(), pts.size()])


## A post beside path point `i`, on the left (side 1) or right (-1) of the
## walking direction, its face turned to the path. False where it is too
## wet (shore) or too steep.
func _post(i: int, side: float, rng: RandomNumberGenerator) -> bool:
	var pts := path.points
	var dir := (pts[mini(i + 3, pts.size() - 1)] - pts[maxi(i - 3, 0)]).normalized()
	var left := Vector2(dir.y, -dir.x)
	var at := pts[i] + left * side * (side_offset + rng.randf_range(-0.05, 0.2))
	var y := terrain.get_height(at.x, at.y)
	var slope := absf(terrain.get_height(at.x + 1.0, at.y) - terrain.get_height(at.x - 1.0, at.y)) + absf(terrain.get_height(at.x, at.y + 1.0) - terrain.get_height(at.x, at.y - 1.0))
	if y < terrain.water_level + 0.2 or terrain.lake_dn(at.x, at.y) < 1.15 or slope > 1.2:
		return false
	var post: Node3D = MODELS[posts.size() % MODELS.size()].instantiate()
	add_child(post)
	var k := height * rng.randf_range(0.92, 1.08) / 1.2
	post.scale = Vector3(k, k, k)
	# Face (+Z) toward the path, a little askew like an old stone.
	var to_path := pts[i] - at
	post.rotation = Vector3(rng.randf_range(-0.04, 0.04), atan2(to_path.x, to_path.y) + rng.randf_range(-0.25, 0.25), rng.randf_range(-0.04, 0.04))
	# Sunk a little, so it sits in the ground on a slope too.
	post.global_position = Vector3(at.x, y - 0.1, at.y)
	posts.append(post)
	return true
