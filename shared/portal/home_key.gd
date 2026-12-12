class_name HomeKey
extends Node3D
## The way home from anywhere in a world: press K and a glowing key appears
## in front of you, a locked door rises out of the ground a few steps ahead,
## the key flies into its lock and turns, and the door swings open onto the
## lobby. Walk through to go back. Unused, the door sinks away again.
##
## A world adds one (HomeKey.new(), add_child) to offer this; nothing else
## is needed. Shared building block: knows no world, only the target id.

@export var target := "lobby"
@export var glow := Color(1.0, 0.62, 0.3) ## the lobby's torchlight
@export var distance := 3.6 ## where the door rises, ahead of you
@export var linger := 14.0 ## seconds an unused door waits before sinking

var _door: Portal
var _busy := false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("home_key") and not event.is_echo() and not Net.typing:
		summon()


## Key + door, in front of the local player. Ignored while one is on its way.
func summon() -> void:
	var p := FX.player as Player
	if _busy or Worlds.traveling or not is_instance_valid(p) or not p.is_visible_in_tree():
		return
	if is_instance_valid(_door) and not _door.is_gone():
		_door.sink() # a new key, a new door: the old one goes
	_busy = true
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z if cam else -p.body.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var at := _ground(p.global_position + fwd * distance, p)
	# Where there is little room (a boat), the parent may choose the spot.
	if get_parent().has_method("home_door_spot"):
		at = get_parent().home_door_spot(at, p.global_position)
		fwd = at - p.global_position
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD

	_door = Portal.new()
	_door.target = target
	_door.glow = glow
	_door.locked = true
	# Door and key join the HomeKey's parent: put the HomeKey on something
	# that moves (a boat) and the door rides along with it.
	get_parent().add_child(_door)
	_door.global_transform = Transform3D(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), # its front (+Z) faces you
		at - Vector3.UP * 0.08)
	_door.rise(1.6)
	_door.vanish_after(linger)

	# The key: appears just in front of the eyes, then flies to the lock.
	var key := _make_key()
	get_parent().add_child(key)
	var eye := cam.global_position if cam else p.global_position + Vector3.UP * 1.6
	var right := fwd.cross(Vector3.UP)
	key.global_position = eye + fwd * 0.7 + right * 0.18 - Vector3.UP * 0.12
	key.global_rotation = Vector3(0.0, atan2(-fwd.x, -fwd.z), 0.0) # bit points away from you
	key.scale = Vector3.ONE * 0.01
	var light: OmniLight3D = key.get_node("Light")
	var tw := key.create_tween()
	tw.tween_property(key, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(light, "light_energy", 1.2, 0.45)
	tw.tween_interval(0.9) # hangs there, turning, while the door rises
	tw.parallel().tween_method(func(a: float) -> void: key.get_node("Spin").rotation.z = a, 0.0, TAU, 1.3)
	await tw.finished
	if not is_instance_valid(_door) or not is_instance_valid(key):
		_busy = false
		return
	# Into the lock: a little arc, the shaft pointing at the door.
	var from := key.global_position
	var hole := _door.keyhole() + _door.global_basis.z * 0.16 # the bow stays outside
	var t := 0.0
	while t < 1.0 and is_instance_valid(_door):
		t = minf(t + get_process_delta_time() / 0.8, 1.0)
		var s := smoothstep(0.0, 1.0, t)
		hole = _door.keyhole() + _door.global_basis.z * 0.16
		key.global_position = from.lerp(hole, s) + Vector3.UP * sin(s * PI) * 0.35
		key.global_rotation = Vector3(0.0, lerp_angle(key.global_rotation.y, _door.global_rotation.y, s), 0.0) # shaft into the door
		await get_tree().process_frame
	# Turn it, click, the door is open.
	tw = key.create_tween()
	tw.tween_method(func(a: float) -> void: key.get_node("Spin").rotation.z = a, 0.0, -PI * 0.5, 0.35)
	tw.tween_property(light, "light_energy", 4.0, 0.08)
	await tw.finished
	if is_instance_valid(_door):
		_door.unlock()
	tw = key.create_tween()
	tw.tween_property(key, "scale", Vector3.ONE * 0.01, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(light, "light_energy", 0.0, 0.5)
	tw.tween_callback(key.queue_free)
	_busy = false


## Ground below `at` (anything solid but players), else the player's height.
func _ground(at: Vector3, p: Player) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 25.0, at - Vector3.UP * 40.0, 1)
	q.exclude = [p.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else Vector3(at.x, p.global_position.y, at.z)


## An old iron key in warm glowing gold, about 25 cm long. Root "Key" turns
## to face the door; "Spin" rolls the key around its shaft (to turn it).
func _make_key() -> Node3D:
	var root := Node3D.new()
	root.name = "Key"
	var spin := Node3D.new()
	spin.name = "Spin"
	root.add_child(spin)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.62, 0.3)
	mat.metallic = 0.9
	mat.roughness = 0.3
	mat.emission_enabled = true
	mat.emission = glow
	mat.emission_energy_multiplier = 1.6
	# Shaft along -Z (into the lock), bow at +Z (toward you).
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.011
	cm.bottom_radius = 0.011
	cm.height = 0.17
	shaft.mesh = cm
	shaft.rotation.x = PI * 0.5
	shaft.position.z = -0.02
	spin.add_child(shaft)
	var bow := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.026
	tm.outer_radius = 0.044
	bow.mesh = tm
	bow.position.z = 0.1
	spin.add_child(bow)
	# The bow stands in the vertical plane through the shaft (torus axis = X).
	bow.rotation = Vector3(0.0, 0.0, PI * 0.5)
	for b in [[-0.09, 0.035], [-0.06, 0.025]]: # the bit's two teeth
		var tooth := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.008, b[1], 0.018)
		tooth.mesh = bm
		tooth.position = Vector3(0.0, -b[1] * 0.5 - 0.008, b[0])
		spin.add_child(tooth)
	for mi in spin.get_children():
		(mi as MeshInstance3D).material_override = mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = glow
	light.light_energy = 0.0
	light.omni_range = 2.5
	light.shadow_enabled = false
	root.add_child(light)
	# Sparkles trailing it.
	var sp := GPUParticles3D.new()
	sp.amount = 24
	sp.lifetime = 0.8
	sp.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.06
	pm.gravity = Vector3(0.0, 0.25, 0.0)
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.12
	pm.spread = 180.0
	pm.scale_min = 0.4
	pm.scale_max = 1.0
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	curve.curve = c
	pm.scale_curve = curve
	sp.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.025
	var qmat := StandardMaterial3D.new()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qmat.albedo_color = glow * 3.0
	quad.material = qmat
	sp.draw_pass_1 = quad
	root.add_child(sp)
	return root
