extends Node3D
## The crow man's body (profile "crowman"): art/crowman/crowman.glb, which the
## Retarget moves like any other body, plus his loose feathers. Cloak and wing
## sleeves hang on chains of bones of their own (FED_*); a SpringBoneSimulator3D
## swings them after the body has been posed: they lag behind, fall with gravity,
## stir in the wind and slide off the body instead of through it.
## He also has eyelids (CrowmanFace), sounds (CrowmanSound), and wild crows that
## come to see him now and then (CrowVisitor).
## Tests: `-- --world=monster --profile=crowman --crowmantest=<dir>` (movement),
## `--crowmanlife=<dir>` (steps and sounds, blinking, a visit of two crows).

const MODEL := preload("res://art/crowman/crowman.glb")
const FEATHERS := preload("res://art/crowman/federn.tres")
const HEAD := preload("res://art/crowman/kopf.gdshader")
const LID := preload("res://art/crowman/lid.png")
const FeatherLimit := preload("res://player/crowman/feather_limit.gd")
const CLOAK := 9 ## chains in the cloak
const CLOAK_JOINTS := 6
const SLEEVE := 6 ## chains in each sleeve
const SLEEVE_JOINTS := 3

## What the feathers slide off: bone, radius, how far it sticks out at both ends.
const SOLID := [
	["DEF-spine", 0.195, 0.02], ["DEF-spine.001", 0.19, 0.0], ["DEF-spine.002", 0.215, 0.0], ["DEF-spine.003", 0.215, 0.0],
	["DEF-thigh.L", 0.15, 0.0], ["DEF-thigh.L.001", 0.115, 0.0], ["DEF-shin.L", 0.095, 0.0], ["DEF-shin.L.001", 0.075, 0.0],
	["DEF-thigh.R", 0.15, 0.0], ["DEF-thigh.R.001", 0.115, 0.0], ["DEF-shin.R", 0.095, 0.0], ["DEF-shin.R.001", 0.075, 0.0],
]
## Gravity on the two kinds of feathers, and how much of the air they catch.
const CLOAK_GRAVITY := 1.4
const CLOAK_AIR := 0.2
const SLEEVE_GRAVITY := 0.7
const SLEEVE_AIR := 0.07

## Seconds until crows come by: the first time, and after the last ones left.
const FIRST_VISIT := Vector2(8.0, 16.0)
const NEXT_VISIT := Vector2(18.0, 50.0)

var player: Player
var face := CrowmanFace.new()
var sound: CrowmanSound
var visitors: Array = [] ## CrowVisitors that are here (untyped: some may be gone)
var _visit_in := randf_range(FIRST_VISIT.x, FIRST_VISIT.y)
var skeleton: Skeleton3D
var feathers: SpringBoneSimulator3D
## Goes along with him without turning: the feathers swing relative to this, so a
## sudden stop or a step up does not whip them over. The air of the way he
## goes is a force of its own (_process).
var _still := Node3D.new()
var _t := randf() * 100.0
var _last := Vector3.INF
var _vel := Vector3.ZERO


func _init() -> void:
	# Here already: the Player looks for the skeleton right after instantiate().
	var model := MODEL.instantiate()
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.extra_cull_margin = 0.8 # swinging feathers reach out of the rest box
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m and m.resource_name == "M_Federn":
				mi.set_surface_override_material(s, FEATHERS)
			elif m is StandardMaterial3D: # a raven is black: less grey shine from the sky
				if m.resource_name == "M_Kopf":
					mi.set_surface_override_material(s, _head(m))
					continue
				var dark := m.duplicate() as StandardMaterial3D
				dark.albedo_color = Color(0.85, 0.85, 0.87)
				dark.metallic_specular = 0.25
				mi.set_surface_override_material(s, dark)
	_build_feathers()


## The head's own material, with eyelids; one for each crow man.
func _head(m: StandardMaterial3D) -> ShaderMaterial:
	var h := ShaderMaterial.new()
	h.shader = HEAD
	h.set_shader_parameter("farbe", m.albedo_texture)
	h.set_shader_parameter("normale", m.normal_texture)
	h.set_shader_parameter("orm", m.roughness_texture)
	h.set_shader_parameter("lid", LID)
	face.head = h
	return h


func _ready() -> void:
	var up := get_parent()
	while up and not up is Player:
		up = up.get_parent()
	player = up as Player
	add_child(face)
	if player:
		sound = CrowmanSound.new()
		sound.player = player
		sound.skeleton = skeleton
		add_child(sound)
	_still.global_position = global_position
	visibility_changed.connect(_settle)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crowmantest=") or a.begins_with("--crowmanlife="):
			var t: Node = load("res://player/crowman/crowman_tests.gd").new()
			t.set("body", self)
			t.set("life", a.begins_with("--crowmanlife="))
			t.set("dir", a.get_slice("=", 1))
			add_child(t)


func _exit_tree() -> void: # changed into someone else, or the world is left
	for v in visitors:
		if is_instance_valid(v) and v.is_inside_tree():
			v.leave.call_deferred()
	visitors.clear()


## Key B: a wink, with the eye that you see.
func _unhandled_key_input(event: InputEvent) -> void:
	if player == null or player.is_remote or Net.typing or not player.visible or not event.is_action_pressed("wink"):
		return
	var left := face.eye_to_camera(self)
	wink(left)
	Net.send_event("wink", [left])
	get_viewport().set_input_as_handled()


func wink(left: bool) -> void:
	face.wink(left)
	if sound and is_visible_in_tree():
		sound.play("knock", -5.0)


## Now and then one or two crows come from far away to see him.
func _visits(delta: float) -> void:
	visitors = visitors.filter(func(v: Variant) -> bool: return is_instance_valid(v))
	if not visitors.is_empty() or not player.visible or not player.grounded():
		return
	_visit_in -= delta
	if _visit_in <= 0.0:
		_visit_in = randf_range(NEXT_VISIT.x, NEXT_VISIT.y)
		visit(2 if randf() < 0.45 else 1)


func visit(n: int) -> void:
	for i in n:
		if i > 0: # not side by side
			await get_tree().create_timer(randf_range(0.8, 3.0)).timeout
			if not is_inside_tree() or not player.visible:
				return
		var v := CrowVisitor.new()
		v.name = "CrowVisitor"
		v.player = player
		v.will_land = randf() < 0.75
		v.add_to_group("crow_visitors")
		visitors.append(v)
		get_tree().current_scene.add_child(v, true)


## Back from the crow form: the feathers start from their places, they do not
## swing over from where he vanished.
func _settle() -> void:
	for i in 3: # the body takes a moment to its pose
		if not is_inside_tree() or not is_visible_in_tree():
			return
		_vel = Vector3.ZERO
		_last = global_position
		_still.global_position = global_position
		feathers.reset()
		await get_tree().process_frame


func _build_feathers() -> void:
	feathers = SpringBoneSimulator3D.new()
	feathers.name = "Feathers"
	for d: Array in SOLID:
		var b := skeleton.find_bone(d[0])
		if b < 0:
			continue
		var c := SpringBoneCollisionCapsule3D.new()
		var length := _length(b)
		feathers.add_child(c)
		c.bone_name = d[0]
		c.radius = d[1]
		c.height = length + 2.0 * d[1] + d[2]
		c.position_offset = Vector3(0.0, length * 0.5, 0.0)
	var chains := []
	for i in CLOAK:
		chains.append(["FED_M%d" % i, CLOAK_JOINTS, true])
	for side in ["L", "R"]:
		for i in SLEEVE:
			chains.append(["FED_%s%d" % [side, i], SLEEVE_JOINTS, false])
	feathers.setting_count = chains.size()
	for i in chains.size():
		var c: Array = chains[i]
		feathers.set_root_bone_name(i, c[0] + "_0")
		feathers.set_end_bone_name(i, "%s_%d" % [c[0], c[1] - 1])
		feathers.set_extend_end_bone(i, true)
		feathers.set_end_bone_length(i, 0.14)
		feathers.set_enable_all_child_collisions(i, true)
		var curve := Curve.new() # stiff at the root, loose at the tip
		curve.add_point(Vector2(0.0, 1.0))
		curve.add_point(Vector2(1.0, 0.25))
		feathers.set_stiffness_damping_curve(i, curve)
		if c[2]:
			feathers.set_radius(i, 0.03)
			feathers.set_stiffness(i, 0.9)
			feathers.set_drag(i, 0.42)
			feathers.set_gravity(i, CLOAK_GRAVITY)
		else:
			feathers.set_radius(i, 0.02)
			feathers.set_stiffness(i, 2.2)
			feathers.set_drag(i, 0.5)
			feathers.set_gravity(i, SLEEVE_GRAVITY)
		feathers.set_gravity_direction(i, Vector3.DOWN)
	_still.name = "Still"
	_still.top_level = true
	add_child(_still)
	skeleton.add_child(feathers)
	for i in chains.size():
		feathers.set_center_from(i, SpringBoneSimulator3D.CENTER_FROM_NODE)
		feathers.set_center_node(i, feathers.get_path_to(_still))
	var limit := FeatherLimit.new()
	limit.name = "FeatherLimit"
	limit.setup(skeleton)
	skeleton.add_child(limit)


func _length(b: int) -> float:
	var o := skeleton.get_bone_global_rest(b).origin
	for c in skeleton.get_bone_children(b):
		if not skeleton.get_bone_name(c).begins_with("FED_"):
			return clampf(o.distance_to(skeleton.get_bone_global_rest(c).origin), 0.05, 0.3)
	return 0.2


## A light wind, and the air that a running or falling body pushes against.
func _process(delta: float) -> void:
	if player:
		_visits(delta)
		if face.wants_to_wink(delta, player.velocity.length() < 0.3 and player.visible):
			face.wink(face.eye_to_camera(self))
	_t += delta
	var at := global_position
	_still.global_position = at
	if _last.distance_to(at) > 3.0: # spawned or teleported
		_last = at
		_vel = Vector3.ZERO
		feathers.reset()
	var v := (at - _last) / maxf(delta, 0.001)
	v.y = clampf(v.y, -7.0, 3.0) # steps lift him in jerks
	_vel = _vel.lerp(v, 1.0 - exp(-5.0 * delta))
	_last = at
	var wind := Vector3(sin(_t * 0.9) + 0.5 * sin(_t * 2.3 + 1.0), 0.15 * sin(_t * 1.7), cos(_t * 0.7 + 0.4)) * 0.7
	var speed := minf(_vel.length(), 10.0)
	wind += Vector3(sin(_t * 9.0), sin(_t * 11.0 + 2.0), cos(_t * 8.0)) * speed * 0.14 # flutter
	_air(0, CLOAK, CLOAK_GRAVITY, (wind - _vel * Vector3(1.0, 0.6, 1.0)) * CLOAK_AIR)
	_air(CLOAK, feathers.setting_count, SLEEVE_GRAVITY, (wind - _vel * Vector3(1.0, 0.4, 1.0)) * SLEEVE_AIR)


## Gravity and air as one pull on these chains.
func _air(from: int, to: int, gravity: float, air: Vector3) -> void:
	var pull := Vector3.DOWN * gravity + air
	for i in range(from, to):
		feathers.set_gravity(i, pull.length())
		feathers.set_gravity_direction(i, pull.normalized())
