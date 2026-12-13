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

const THREAD_SHADER := preload("res://shared/portal/key_thread.gdshader")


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


## An ornate old key in glowing gold, about 30 cm long: a bow of rings and
## curling scrolls, a twisted shaft with collars, a fretted bit. Glowing
## threads of white-orange light curl around it. Root "Key" turns to face
## the door; "Spin" rolls the key around its shaft (to turn it).
func _make_key() -> Node3D:
	var root := Node3D.new()
	root.name = "Key"
	var spin := Node3D.new()
	spin.name = "Spin"
	root.add_child(spin)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.74, 0.42)
	mat.metallic = 0.85
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = glow.lerp(Color.WHITE, 0.2)
	mat.emission_energy_multiplier = 1.1

	# Shaft along -Z (into the lock), bow at +Z (toward you). The bow and
	# the bit lie in the vertical plane through the shaft (x = 0); points
	# there are given as Vector2(z, y).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var beads: Array = [] # [position, radius]
	var c := Vector2(0.11, 0.0) # middle of the bow
	_tube(st, _circle(c, 0.03), 0.0055, true)
	# Three lobes round the bow (back, top, bottom), each tipped with a bead.
	for a in [0.0, PI * 0.5, -PI * 0.5]:
		var d := Vector2(cos(a), sin(a))
		_tube(st, _circle(c + d * 0.046, 0.016), 0.0042, true)
		beads.append([_yz(c + d * 0.067), 0.0058])
	# Scrolls in the four gaps between the lobes, curling outward, mirrored
	# top and bottom.
	for a in [PI * 0.25, -PI * 0.25, PI * 0.75, -PI * 0.75]:
		var d := Vector2(cos(a), sin(a))
		var sc := c + d * 0.052
		var turn := signf(sin(a)) * (1.0 if cos(a) > 0.0 else -1.0)
		var pts := _spiral(sc, a + PI, 0.017, 0.004, turn * TAU * 1.3)
		_tube(st, pts, 0.0032, false)
		beads.append([pts[-1], 0.0045])
	# Inside the bow: a little four-spoked star with a bead in the middle.
	for a in [PI * 0.25, PI * 0.75, -PI * 0.25, -PI * 0.75]:
		var d := Vector2(cos(a), sin(a))
		_tube(st, [_yz(c + d * 0.006), _yz(c + d * 0.026)], 0.0022, false)
	beads.append([_yz(c), 0.0075])
	# Shaft, a thin wire wound round it, collars, a knob at the tip.
	_tube(st, [Vector3(0, 0, 0.08), Vector3(0, 0, -0.1)], 0.0072, false)
	var helix: Array = []
	for i in 61:
		var t := i / 60.0
		var ang := t * TAU * 4.0
		helix.append(Vector3(cos(ang) * 0.0085, sin(ang) * 0.0085, lerpf(0.045, -0.025, t)))
	_tube(st, helix, 0.0021, false)
	for z in [0.07, 0.058, 0.05, -0.03, -0.045]:
		var ring: Array = []
		for i in 25:
			var ang := i / 24.0 * TAU
			ring.append(Vector3(cos(ang) * 0.0095, sin(ang) * 0.0095, z))
		_tube(st, ring, 0.0026 if z != 0.058 else 0.0038, true)
	beads.append([Vector3(0, 0, -0.106), 0.0095])
	beads.append([Vector3(0, 0, 0.064), 0.0105])
	# The bit hangs down near the tip: fretted teeth and a small curl.
	var bits := [ # [z0, z1, y0, y1]
		[-0.098, -0.058, -0.017, -0.005],
		[-0.098, -0.089, -0.036, -0.017],
		[-0.083, -0.075, -0.026, -0.017],
		[-0.069, -0.06, -0.033, -0.017]]
	for b in bits:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.006, b[3] - b[2], b[1] - b[0])
		box.mesh = bm
		box.position = Vector3(0.0, (b[2] + b[3]) * 0.5, (b[0] + b[1]) * 0.5)
		spin.add_child(box)
	var curl := _spiral(Vector2(-0.072, -0.043), PI, 0.0105, 0.003, -TAU * 1.1)
	_tube(st, curl, 0.0022, false)
	beads.append([Vector3(0, -0.033, -0.0645), 0.0042])

	var body := MeshInstance3D.new()
	body.mesh = st.commit()
	spin.add_child(body)
	for b in beads:
		var bead := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = b[1]
		sm.height = b[1] * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		bead.mesh = sm
		bead.position = b[0]
		spin.add_child(bead)
	for mi in spin.get_children():
		(mi as MeshInstance3D).material_override = mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = glow.lerp(Color.WHITE, 0.3)
	light.light_energy = 0.0
	light.omni_range = 2.5
	light.shadow_enabled = false
	root.add_child(light)
	root.add_child(_threads())
	return root

## Glowing threads: thin wires that coil round the key, each with a pulse
## of light running along it, white at its head and fading to orange.
## The shader turns them slowly round the shaft.
func _threads() -> Node3D:
	var holder := Node3D.new()
	holder.name = "Threads"
	var rng := RandomNumberGenerator.new()
	for k in 7:
		var pts: Array = []
		var a0 := rng.randf() * TAU
		var turns := rng.randf_range(1.2, 2.4) * (1.0 if k % 2 == 0 else -1.0)
		var r0 := rng.randf_range(0.03, 0.06)
		var wob := rng.randf_range(0.015, 0.035)
		var z0 := rng.randf_range(0.17, 0.22)
		var z1 := rng.randf_range(-0.16, -0.11)
		for i in 97:
			var t := i / 96.0
			var a := a0 + turns * TAU * t
			var r := r0 + wob * sin(t * PI * 3.0 + k)
			pts.append(Vector3(cos(a) * r, sin(a) * r, lerpf(z0, z1, t)))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tube(st, pts, 0.0014, false)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = THREAD_SHADER
		m.set_shader_parameter("warm", glow)
		m.set_shader_parameter("speed", rng.randf_range(0.5, 0.9) * (1.0 if rng.randf() < 0.5 else -1.0))
		m.set_shader_parameter("offset", rng.randf())
		m.set_shader_parameter("spin", rng.randf_range(0.6, 1.2) * (1.0 if k % 2 == 0 else -1.0))
		mi.material_override = m
		holder.add_child(mi)
	return holder
## A point of the key's vertical plane (z, y) in the key's space.
static func _yz(p: Vector2) -> Vector3:
	return Vector3(0.0, p.y, p.x)


static func _circle(centre: Vector2, r: float) -> Array:
	var pts: Array = []
	for i in 33:
		var a := i / 32.0 * TAU
		pts.append(_yz(centre + Vector2(cos(a), sin(a)) * r))
	return pts


## A spiral round `centre`, from angle a0 and radius r0 turning by `turn`
## radians while the radius shrinks to r1.
static func _spiral(centre: Vector2, a0: float, r0: float, r1: float, turn: float) -> Array:
	var pts: Array = []
	var n := int(absf(turn) / TAU * 32.0) + 2
	for i in n + 1:
		var t := float(i) / n
		var a := a0 + turn * t
		pts.append(_yz(centre + Vector2(cos(a), sin(a)) * lerpf(r0, r1, t)))
	return pts


## A round tube of radius r along the points, appended to `st`.
static func _tube(st: SurfaceTool, pts: Array, r: float, closed: bool) -> void:
	const SIDES := 8
	var n := pts.size()
	var rings: Array = []
	var norm := Vector3.ZERO
	for i in n:
		var p: Vector3 = pts[i]
		var t: Vector3 = ((pts[mini(i + 1, n - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		if closed and (i == 0 or i == n - 1):
			t = ((pts[1] as Vector3) - (pts[n - 2] as Vector3)).normalized()
		if i == 0:
			norm = Vector3.RIGHT if absf(t.x) < 0.9 else Vector3.UP
		norm = (norm - t * t.dot(norm)).normalized() # carried along the curve
		var bi := t.cross(norm)
		var ring: Array = []
		for s in SIDES:
			var a := s / float(SIDES) * TAU
			ring.append(norm * cos(a) + bi * sin(a))
		rings.append([p, ring])
	for i in n - 1:
		var pa: Vector3 = rings[i][0]
		var pb: Vector3 = rings[i + 1][0]
		for s in SIDES:
			var s2 := (s + 1) % SIDES
			var na: Vector3 = rings[i][1][s]
			var na2: Vector3 = rings[i][1][s2]
			var nb: Vector3 = rings[i + 1][1][s]
			var nb2: Vector3 = rings[i + 1][1][s2]
			for v in [[pa, na], [pb, nb], [pb, nb2], [pa, na], [pb, nb2], [pa, na2]]:
				st.set_uv(Vector2(float(i if v[0] == pa else i + 1) / (n - 1), 0.0))
				st.set_normal(v[1])
				st.add_vertex(v[0] + v[1] * r)
