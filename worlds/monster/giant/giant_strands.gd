class_name GiantStrands
extends Node
## Gravity simulation (verlet ropes) for the guts, the stump vessels and the pillar chains.
## It only moves vertices in the shaders, so it costs very little. Collision stays at the rest pose.

const POINTS := 32
const STEP := 1.0 / 30.0

var strands: Array = []
var texture: ImageTexture
var _image: Image
var _acc := 0.0
var _origin: Node3D
## Set by giant_life.gd: the chains on his body rise and fall with it.
var breath := 0.0
var _t := 0.0
## Nodes that push the strands aside (the player). Filled from the group "player" when empty.
var pushers: Array[Node3D] = []


func setup(origin: Node3D, data: Array) -> void:
	_origin = origin
	for s in data:
		var rest := PackedVector3Array()
		for p in s["pts"]:
			rest.append(Vector3(p[0], p[1], p[2]))
		var seg := PackedFloat32Array()
		var box := AABB(rest[0], Vector3.ZERO)
		for i in range(1, rest.size()):
			seg.append(rest[i - 1].distance_to(rest[i]))
			box = box.expand(rest[i])
		strands.append({"kind": s["kind"], "r": float(s["r"]), "rest": rest, "cur": rest.duplicate(), "prev": rest.duplicate(),
			"seg": seg, "box": box.grow(float(s["r"]) + 3.0), "awake": 1.0})
	_image = Image.create_empty(POINTS, maxi(strands.size(), 1), false, Image.FORMAT_RGBF)
	texture = ImageTexture.create_from_image(_image)


## Kick everything near a world position, e.g. a shock wave or an explosion.
func push(world_pos: Vector3, radius: float, strength: float) -> void:
	var at := _origin.to_local(world_pos)
	for s in strands:
		var cur: PackedVector3Array = s["cur"]
		for i in cur.size():
			var d := cur[i] - at
			var l := d.length()
			if l < radius and l > 0.01:
				cur[i] += d / l * strength * smoothstep(0.0, 1.0, 1.0 - l / radius)
				s["awake"] = 1.0
		s["cur"] = cur


func _physics_process(dt: float) -> void:
	_acc = minf(_acc + dt, 0.1)
	var dirty := false
	while _acc >= STEP:
		_acc -= STEP
		dirty = _step() or dirty
	if dirty:
		texture.update(_image)


func _step() -> bool:
	var g_dir: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	var g := g_dir * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var bodies: Array = pushers if not pushers.is_empty() else get_tree().get_nodes_in_group("player")
	var balls: Array[Vector3] = []
	for b in bodies:
		if b is Node3D:
			balls.append(_origin.to_local((b as Node3D).global_position + Vector3.UP * 0.9))
	_t += STEP
	var dirty := false
	for k in strands.size():
		var s: Dictionary = strands[k]
		if s["kind"] == "chain":
			s["awake"] = 1.0 # they never quite come to rest
		var box: AABB = s["box"]
		for ball in balls:
			if box.has_point(ball):
				s["awake"] = 1.0
		if s["awake"] <= 0.0:
			continue
		var kind: String = s["kind"]
		var cur: PackedVector3Array = s["cur"]
		var prev: PackedVector3Array = s["prev"]
		var rest: PackedVector3Array = s["rest"]
		var seg: PackedFloat32Array = s["seg"]
		var n := cur.size()
		var pin_end := kind == "chain"
		var thick: float = s["r"]
		# A chain hangs between the creature and a pillar: the end on him (the
		# one nearer the middle) follows his breathing, the links swing a little.
		var near_end := 0
		var lift := 0.0
		var sway := Vector3.ZERO
		if kind == "chain":
			if Vector2(rest[n - 1].x, rest[n - 1].z).length() < Vector2(rest[0].x, rest[0].z).length():
				near_end = n - 1
			lift = breath * 1.1
			var across := (rest[n - 1] - rest[0]).cross(Vector3.UP).normalized()
			sway = across * sin(_t * 0.55 + k * 1.9) * 1.6 + Vector3.UP * sin(_t * 0.9 + k) * 0.5
			cur[near_end] = rest[near_end] + Vector3.UP * lift
			prev[near_end] = cur[near_end]
		for i in range(1, n):
			if pin_end and i == n - 1:
				continue
			var v := (cur[i] - prev[i]) * 0.97
			# parts resting on the ground do not slide forever
			if kind == "gut" and cur[i].y <= rest[i].y + 0.05:
				v *= 0.6
			prev[i] = cur[i]
			cur[i] += v + g * STEP * STEP
			for ball in balls:
				var d := cur[i] - ball
				var reach := thick * 0.6 + 0.5
				if d.length_squared() < reach * reach:
					var flat := Vector3(d.x, 0.0, d.z)
					if flat.length_squared() < 0.0001:
						flat = Vector3.RIGHT
					cur[i] += flat.normalized() * (reach - d.length()) * 0.5
		for it in 8:
			for i in n - 1:
				var d := cur[i + 1] - cur[i]
				var l := d.length()
				if l < 0.0001:
					continue
				var fix := d * ((l - seg[i]) / l)
				var wa := 0.0 if i == 0 else 1.0
				var wb := 0.0 if (pin_end and i + 1 == n - 1) else 1.0
				if wa + wb > 0.0:
					cur[i] += fix * (wa / (wa + wb))
					cur[i + 1] -= fix * (wb / (wa + wb))
		var moved := 0.0
		for i in range(1, n):
			match kind:
				"gut":   # lies on the ground or on the loops below: never sinks, slowly finds back
					cur[i].y = maxf(cur[i].y, rest[i].y)
					cur[i] = cur[i].lerp(rest[i], 0.004)
				"chain":
					var along := float(i) / (n - 1)
					var toward := along if near_end == n - 1 else 1.0 - along
					cur[i] = cur[i].lerp(rest[i] + Vector3.UP * lift * toward + sway * sin(PI * along), 0.04)
					cur[i].y = maxf(cur[i].y, minf(rest[i].y, 1.0))
				_:
					cur[i].y = maxf(cur[i].y, minf(rest[i].y, 0.4))
					cur[i] = cur[i].lerp(rest[i], 0.01)   # stiffness of the tissue
			moved = maxf(moved, cur[i].distance_squared_to(prev[i]))
			_image.set_pixel(i, k, Color(cur[i].x - rest[i].x, cur[i].y - rest[i].y, cur[i].z - rest[i].z))
		s["cur"] = cur
		s["prev"] = prev
		s["awake"] = 1.0 if moved > 0.00002 else float(s["awake"]) - STEP
		dirty = true
	return dirty
