extends Node3D
## City of Life: the bound god on a crumbled mountain above a sea of cloud. You arrive at the
## foot of the stairs that lead up to the city on his arm. K calls the door back to
## the lobby (HomeKey).

## Where you arrive and which way you look (0 = toward -Z).
const SPAWN := Vector3(-58.5, 3.0, -9.0)
const SPAWN_YAW := -PI * 0.5 # toward the stairs
const STEP_HEIGHT := 0.95 ## the stairs' steps are 0.6 m, the first one 0.85 m
const FALL_LIMIT := -45.0

@onready var player: Player = $Player
@onready var sun: DirectionalLight3D = $Sun
@onready var giant: GefesselterGott = $Giant
var _spawn := SPAWN
var ladders: Node3D
var _grounded := 0.0 ## > 0 while (or just after) standing on something


func _ready() -> void:
	process_physics_priority = -10 # steps are climbed before the player moves
	FX.moon_light = sun
	var look := preload("res://worlds/monster/look.gd").new()
	look.name = "Look"
	add_child(look)
	player.smooth_steps = true
	player.floor_snap_length = 0.75 # stay on the steps on the way down
	var mountain := preload("res://worlds/monster/mountain/mountain.gd").new()
	mountain.name = "Mountain"
	add_child(mountain)
	giant.strands.pushers = [player] as Array[Node3D]
	var life := preload("res://worlds/monster/giant_life.gd").new()
	life.name = "Life"
	life.giant = giant
	add_child.call_deferred(life) # after the models have their materials
	var torches := preload("res://worlds/monster/fire/torches.gd").new()
	torches.name = "Torches"
	torches.giant = giant
	add_child(torches)
	var caves := preload("res://worlds/monster/caves/caves.gd").new()
	caves.name = "Caves"
	add_child(caves)
	var doves := preload("res://worlds/monster/doves/doves.gd").new()
	doves.name = "Doves"
	add_child(doves)
	ladders = preload("res://worlds/monster/ladders.gd").new()
	ladders.name = "Ladders"
	ladders.player = player
	add_child(ladders)
	var furniture := preload("res://worlds/monster/houses/furniture.gd").new()
	furniture.name = "Furniture"
	add_child(furniture)
	var wound := preload("res://worlds/monster/wound/wound.gd").new()
	wound.name = "Wound"
	add_child(wound)
	var blood := preload("res://worlds/monster/blood/blood.gd").new()
	blood.name = "Blood"
	add_child(blood)
	var key := HomeKey.new()
	key.name = "HomeKey"
	add_child(key)
	_place.call_deferred()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bloodshots="):
			var t := preload("res://worlds/monster/blood_tests.gd").new()
			t.dir = a.trim_prefix("--bloodshots=")
			add_child(t)
	if "--perf" in OS.get_cmdline_user_args():
		var perf := preload("res://worlds/monster/perf_tests.gd").new()
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--perfshots="):
				perf.dir = a.trim_prefix("--perfshots=")
		add_child(perf)
	if "--laddertest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/ladder_tests.gd").new())
	if "--handtest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/hand/hand_tests.gd").new())
	if "--dovetest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/doves/dove_tests.gd").new())
	if "--bridgetest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/bridge_tests.gd").new())
	if "--housetest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/houses/house_tests.gd").new())
	if "--stairtest" in OS.get_cmdline_user_args():
		add_child(preload("res://worlds/monster/stair_tests.gd").new())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--explore="):
			var e := preload("res://worlds/monster/explore_tests.gd").new()
			e.dir = a.trim_prefix("--explore=")
			add_child(e)
		if a.begins_with("--vergleich="):
			var vg := preload("res://worlds/monster/vergleich_tests.gd").new()
			vg.dir = a.trim_prefix("--vergleich=")
			add_child(vg)
		if a.begins_with("--monstershots="):
			var t := preload("res://worlds/monster/monster_tests.gd").new()
			t.dir = a.trim_prefix("--monstershots=")
			add_child(t)


## The player on whatever is under SPAWN. No door stands here: K calls one (HomeKey).
func _place() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var q := PhysicsRayQueryParameters3D.create(SPAWN + Vector3.UP * 4.0, SPAWN + Vector3.DOWN * 20.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	_spawn = (hit.position if not hit.is_empty() else SPAWN) + Vector3.UP * 0.05
	_to_spawn()


func _to_spawn() -> void:
	player.global_position = _spawn
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.rig.reset_view()
	player.rig.yaw = SPAWN_YAW
	player.body.rotation.y = SPAWN_YAW


func _physics_process(delta: float) -> void:
	if player.global_position.y < FALL_LIMIT:
		ladders.let_go()
		_to_spawn()
		return
	if ladders.climbing() or (player.form and player.form.clinging()):
		return
	_climb_step(delta)


## The player's controller cannot climb steps: feel for the ground just ahead
## (three rays, side by side) and, if it is a step higher, lift the player onto
## it. Rays do not care at which angle or how fast you run into the edge.
func _climb_step(delta: float) -> void:
	_grounded = 0.25 if player.is_on_floor() else _grounded - delta
	if Net.typing or _grounded <= 0.0:
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input.length() < 0.1:
		return
	var dir := Basis(Vector3.UP, player.rig.walk_yaw(input)) * Vector3(input.x, 0.0, input.y).normalized()
	var side := dir.cross(Vector3.UP)
	var feet := player.global_position.y
	var space := get_world_3d().direct_space_state
	var rise := 0.0
	for ahead: float in [0.36, 0.55]:
		for off: float in [0.0, -0.22, 0.22]:
			var at := player.global_position + dir * ahead + side * off
			var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * (STEP_HEIGHT + 0.05), at + Vector3.DOWN * 0.1, 1)
			q.exclude = [player.get_rid()]
			var hit := space.intersect_ray(q)
			if hit.is_empty() or hit.normal.y < 0.7:
				continue
			var h: float = hit.position.y - feet
			if h > 0.12 and h <= STEP_HEIGHT:
				rise = maxf(rise, h)
		if rise > 0.0:
			break
	if rise == 0.0:
		return
	var up := Vector3.UP * (rise + 0.04)
	var from := player.global_transform
	if player.test_move(from, up) or player.test_move(from.translated(up), dir * 0.12):
		return # no headroom, or a wall above the edge
	player.global_position += up + dir * 0.12
	player.velocity.y = 0.0
	player.stepped()


## Joined on top of another player (both arrive at the door): step aside.
func make_room(other: Vector3) -> void:
	player.global_position = other + Vector3(1.6, 0.3, -0.8)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
