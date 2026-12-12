extends Node3D
## Wooden ladders where the ways of the city have gaps. Walk against one to
## climb (forward = up, back = down), at the top walk back over the edge to
## climb down, jump to let go. Positions from explore_tests.gd --ladders.

## [standing place below, standing place above]
const LADDERS := [
	[Vector3(-29.0, 48.6556, -44.0), Vector3(-28.0, 60.00951, -44.5)],
	[Vector3(49.0, 72.05064, -28.5), Vector3(48.5, 73.78306, -29.0)],
	[Vector3(-66.5, 40.43742, -54.0), Vector3(-67.0, 42.20545, -53.5)],
	[Vector3(47.0, 81.7459, -41.0), Vector3(46.5, 84.02017, -40.5)],
	[Vector3(-50.5, 48.18852, -79.0), Vector3(-51.0, 50.28498, -79.5)],
	[Vector3(-110.5, 53.5404, -32.0), Vector3(-110.0, 59.79824, -31.5)],
	[Vector3(6.0, 76.62672, -36.5), Vector3(5.5, 78.4353, -37.0)],
	[Vector3(-19.5, 65.27858, -39.5), Vector3(-20.0, 66.73, -37.5)],
	[Vector3(14.0, 81.09472, -56.0), Vector3(14.5, 83.45761, -55.5)],
	[Vector3(46.0, 84.80832, -44.5), Vector3(46.5, 94.98, -45.0)],
	[Vector3(-22.0, 66.06308, -32.0), Vector3(-21.5, 70.7, -31.5)],
	[Vector3(-17.0, 61.24, -55.5), Vector3(-17.5, 65.27686, -56.0)],
	[Vector3(-21.0, 66.0941, -54.5), Vector3(-21.5, 71.17628, -55.0)],
	[Vector3(25.0, 74.68896, -51.5), Vector3(25.0, 76.98724, -50.5)],
	[Vector3(9.5, 67.12, -29.0), Vector3(9.0, 77.80875, -28.5)],
	[Vector3(-1.0, 69.85695, -83.0), Vector3(-1.0, 71.16, -82.0)],
	[Vector3(-110.5, -0.25, -33.0), Vector3(-110.0, 7.043789, -32.5)],
	[Vector3(-104.0, 13.79538, -13.0), Vector3(-104.5, 35.23397, -12.5)],
	[Vector3(67.0, 71.55179, -39.5), Vector3(66.5, 73.28555, -39.0)],
	[Vector3(-95.0, 44.7767, -16.0), Vector3(-94.0, 48.60001, -15.5)],
	[Vector3(-51.5, 48.52, -36.0), Vector3(-50.5, 52.98, -37.0)],
	[Vector3(6.5, 70.6396, -39.0), Vector3(7.5, 72.05195, -39.5)],
	[Vector3(6.5, 75.83946, -37.0), Vector3(6.5, 77.16, -36.0)],
	[Vector3(13.5, 78.73, -56.5), Vector3(14.0, 81.09472, -56.0)],
	[Vector3(13.0, 77.80683, -62.0), Vector3(14.0, 79.5764, -62.0)],
	[Vector3(-2.0, 66.68, -83.5), Vector3(-1.5, 69.85927, -83.0)],
	[Vector3(65.5, 70.23797, -39.5), Vector3(66.5, 71.41193, -39.5)],
]
const SPEED := 4.5

var player: Player
var _list: Array[Dictionary] = []
var _on := {} ## the ladder being climbed
var _wait := 0.0


func _ready() -> void:
	process_physics_priority = -20
	var wood := StandardMaterial3D.new()
	wood.albedo_texture = load("res://worlds/monster/giant/model/stadt_tile_holz_albedo.jpg")
	wood.albedo_color = Color(1.5, 1.25, 1.0)
	wood.uv1_triplanar = true
	wood.uv1_world_triplanar = true
	wood.roughness = 0.85
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	for l: Array in LADDERS:
		var a: Vector3 = l[0]
		var b: Vector3 = l[1]
		var d := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		# Lean it close to the wall, not inside.
		var dist := 0.55
		var q := PhysicsRayQueryParameters3D.create(a + Vector3.UP * 0.9, a + Vector3.UP * 0.9 + d * 1.0, 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			dist = clampf(a.distance_to(Vector3(hit.position.x, a.y, hit.position.z)) - 0.1, 0.15, 0.55)
		var at := a + d * dist
		_list.append({"low": a.y, "high": b.y, "at": at, "dir": d, "top": b})
		_build(at, d, b.y - a.y + 1.0, wood)


func count() -> int:
	return _list.size()


func get_ladder(i: int) -> Dictionary:
	return _list[i]


func _build(at: Vector3, d: Vector3, height: float, wood: Material) -> void:
	var root := Node3D.new()
	root.position = at
	root.rotation.y = atan2(-d.x, -d.z)
	add_child(root)
	var parts: Array = []
	for x: float in [-0.33, 0.33]:
		parts.append([Vector3(0.08, height, 0.08), Vector3(x, height * 0.5, 0.0)])
	var y := 0.3
	while y < height - 0.1:
		parts.append([Vector3(0.66, 0.06, 0.06), Vector3(0.0, y, 0.0)])
		y += 0.34
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		mi.mesh = bm
		mi.material_override = wood
		mi.position = p[1]
		mi.visibility_range_end = 250.0
		root.add_child(mi)
	# A small lantern at the top, so you find it in the dusk.
	var lamp := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.09, 0.13, 0.09)
	lamp.mesh = lm
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.65, 0.3) * 4.0
	lamp.material_override = glow
	lamp.position = Vector3(0.42, height, 0.0)
	root.add_child(lamp)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.35)
	light.light_energy = 0.9
	light.omni_range = 5.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 60.0
	light.position = Vector3(0.42, height, 0.2)
	root.add_child(light)


func climbing() -> bool:
	return not _on.is_empty()


func let_go() -> void:
	if climbing():
		_on = {}
		_wait = 0.5
		player.set_physics_process(true)
		player.velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	_wait -= delta
	var input := Vector2.ZERO if Net.typing else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if climbing():
		var at: Vector3 = _on.at - _on.dir * 0.34
		var y := player.global_position.y - input.y * SPEED * delta
		if Input.is_action_just_pressed("jump"):
			let_go()
		elif y >= _on.high + 0.15 and input.y < 0.0:
			var top: Vector3 = _on.top
			let_go()
			player.global_position = top + Vector3.UP * 0.15
		elif y <= _on.low and input.y > 0.0:
			player.global_position = Vector3(at.x, _on.low + 0.05, at.z)
			let_go()
		else:
			player.global_position = Vector3(at.x, clampf(y, _on.low, _on.high + 0.2), at.z)
		return
	if _wait > 0.0 or input.length() < 0.3 or not player.is_physics_processing():
		return
	var move := Basis(Vector3.UP, player.rig.yaw) * Vector3(input.x, 0.0, input.y).normalized()
	var p := player.global_position
	for l in _list:
		var off := Vector2(p.x - l.at.x, p.z - l.at.z).length()
		var into := move.dot(l.dir)
		if into > 0.4 and off < 0.75 and p.y > l.low - 0.4 and p.y < l.high - 0.5:
			_grab(l, p.y)
		elif into < -0.4 and off < 1.1 and absf(p.y - l.high) < 0.7:
			_grab(l, l.high)


func _grab(l: Dictionary, y: float) -> void:
	_on = l
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	var at: Vector3 = l.at - l.dir * 0.34
	player.global_position = Vector3(at.x, y, at.z)
	player.reset_physics_interpolation()
