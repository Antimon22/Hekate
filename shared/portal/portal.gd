class_name Portal
extends Node3D
## A door between worlds. It stands on its own (nothing behind it but the
## world it is in); as a player comes near it swings open and the doorway
## fills with the glow of the world beyond. Walking through travels there
## (Worlds.travel). A sealed door stays shut: a world still to come.
##
## The door faces +Z: you walk up to it from +Z and through it toward -Z.
## Built in code: stone frame, wooden leaf on a hinge, glow, light, name.
##
## A door can also come and go: rise() lifts it out of the ground, sink()
## lowers it away and frees it, vanish_after(s) sinks it once nobody has used
## it for s seconds. A locked door stays shut until unlock() (HomeKey).

@export var target := "shadow"
@export var glow := Color(0.45, 0.62, 1.0)
@export var sealed := false
@export var title := "" ## shown above the door; default: the target world's name
@export var open_distance := 6.0
@export var locked := false ## shut until unlock() (the key turns)

const WIDTH := 1.3 ## doorway
const HEIGHT := 2.5
const POST := 0.22
const DEPTH := 0.34
const KEYHOLE_Y := 1.32 ## on the leaf, above the ring handle

var _hinge: Node3D
var _glow_mat: ShaderMaterial
var _light: OmniLight3D
var _open := 0.0
var _ready_at := 0
var _linger := -1.0 ## seconds left before it sinks away by itself; < 0: stays
var _gone := false ## sinking: no more travel
var _base_y := 0.0


func _ready() -> void:
	_ready_at = Time.get_ticks_msec() + 1500 # no travel the moment you step out of a door
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.24, 0.24, 0.27)
	stone.roughness = 0.92
	var noise := NoiseTexture2D.new()
	noise.noise = FastNoiseLite.new()
	noise.noise.frequency = 0.08
	noise.seamless = true
	stone.albedo_texture = noise
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3(0.6, 0.6, 0.6)

	var body := StaticBody3D.new() # the posts are solid; the leaf is not
	add_child(body)
	for side in [-1.0, 1.0]:
		var x: float = side * (WIDTH + POST) * 0.5
		_box(Vector3(POST, HEIGHT + 0.25, DEPTH), Vector3(x, (HEIGHT + 0.25) * 0.5, 0.0), stone)
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(POST, HEIGHT + 0.25, DEPTH)
		cs.shape = shape
		cs.position = Vector3(x, (HEIGHT + 0.25) * 0.5, 0.0)
		body.add_child(cs)
	_box(Vector3(WIDTH + POST * 2.0 + 0.16, 0.3, DEPTH + 0.06), Vector3(0.0, HEIGHT + 0.25 + 0.15, 0.0), stone)
	_box(Vector3(WIDTH + POST * 2.0, 0.08, DEPTH + 0.2), Vector3(0.0, 0.04, 0.0), stone) # threshold

	# The glow of the other world, filling the doorway behind the leaf.
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = preload("res://shared/portal/portal_glow.gdshader")
	_glow_mat.set_shader_parameter("tint", glow)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(WIDTH, HEIGHT)
	quad.mesh = qm
	quad.material_override = _glow_mat
	quad.position = Vector3(0.0, HEIGHT * 0.5 + 0.08, -0.05)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(quad)

	# The leaf: dark planks with two iron bands and a ring handle, hinged on the left.
	_hinge = Node3D.new()
	_hinge.position = Vector3(-WIDTH * 0.5, 0.08, 0.0)
	add_child(_hinge)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.17, 0.11, 0.07)
	wood.roughness = 0.8
	var grain := NoiseTexture2D.new()
	grain.noise = FastNoiseLite.new()
	grain.noise.frequency = 0.02
	grain.seamless = true
	wood.albedo_texture = grain
	wood.uv1_scale = Vector3(0.15, 3.0, 1.0)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.12, 0.12, 0.13)
	iron.metallic = 0.7
	iron.roughness = 0.5
	_box(Vector3(WIDTH - 0.02, HEIGHT - 0.1, 0.07), Vector3(WIDTH * 0.5, (HEIGHT - 0.1) * 0.5, 0.0), wood, _hinge)
	for y in [0.45, HEIGHT - 0.55]:
		_box(Vector3(WIDTH - 0.08, 0.07, 0.09), Vector3(WIDTH * 0.5 - 0.03, y, 0.0), iron, _hinge)
	for z in [-0.06, 0.06]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.045
		tm.outer_radius = 0.065
		ring.mesh = tm
		ring.material_override = iron
		ring.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		ring.position = Vector3(WIDTH - 0.16, 1.05, z)
		_hinge.add_child(ring)
	var plate := _box(Vector3(0.12, 0.2, 0.1), Vector3(WIDTH - 0.16, KEYHOLE_Y, 0.0), iron, _hinge)
	plate.name = "Keyhole"

	_light = OmniLight3D.new()
	_light.light_color = glow
	_light.light_energy = 0.0
	_light.omni_range = 7.0
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, 1.4, 0.5)
	add_child(_light)

	var label := Label3D.new()
	label.text = title if not title.is_empty() else Worlds.title_of(target)
	label.font_size = 72
	label.pixel_size = 0.004
	label.outline_size = 12
	label.modulate = glow.lightened(0.5) if not sealed else Color(0.45, 0.45, 0.5)
	label.position = Vector3(0.0, HEIGHT + 0.25 + 0.55, 0.05)
	add_child(label)

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 2 # the local player (puppets have no collision layer)
	var shape := BoxShape3D.new()
	shape.size = Vector3(WIDTH - 0.1, HEIGHT, 0.4)
	var cs2 := CollisionShape3D.new()
	cs2.shape = shape
	cs2.position = Vector3(0.0, HEIGHT * 0.5, -0.15)
	area.add_child(cs2)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _process(delta: float) -> void:
	# Opens for anyone near it, you or the other players (a locked door waits for its key).
	var near := false
	var me_near := false
	if not sealed and not locked and not _gone:
		var who: Array = []
		who.append_array(Net.puppets())
		if is_instance_valid(FX.player):
			who.append(FX.player)
		for p in who:
			var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z)
			if d.length() < open_distance and (p as Node3D).is_visible_in_tree():
				near = true
	if is_instance_valid(FX.player) and FX.player.is_inside_tree():
		var d := Vector2(FX.player.global_position.x - global_position.x, FX.player.global_position.z - global_position.z)
		me_near = d.length() < 1.8
	_open = move_toward(_open, 1.0 if near else 0.0, delta / (0.9 if near else 1.4))
	var k := smoothstep(0.0, 1.0, _open)
	_hinge.rotation.y = deg_to_rad(105.0) * k # swings inward, away from you
	_glow_mat.set_shader_parameter("open", k)
	_light.light_energy = 2.2 * k
	if _linger >= 0.0 and not _gone and not Worlds.traveling:
		if not me_near:
			_linger -= minf(delta, 0.1) # a long hitch (shaders compiling) must not use it up
		if _linger < 0.0:
			sink()


## Point the key goes into (world space).
func keyhole() -> Vector3:
	return _hinge.to_global(Vector3(WIDTH - 0.16, KEYHOLE_Y, 0.06))


func unlock() -> void:
	locked = false


## Sink away by itself after `seconds` in which you have not stood in it.
func vanish_after(seconds: float) -> void:
	_linger = seconds


## Rise out of the ground (call right after adding it).
func rise(time := 1.6) -> void:
	_base_y = position.y
	position.y = _base_y - (HEIGHT + 0.9)
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "position:y", _base_y, time)
	_ready_at = Time.get_ticks_msec() + int(time * 1000.0)


## Shut, sink into the ground and disappear.
func sink(time := 2.2) -> void:
	if _gone:
		return
	_gone = true
	_linger = -1.0
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.9) # the leaf swings shut first
	tw.tween_property(self, "position:y", position.y - (HEIGHT + 0.9), time)
	tw.tween_callback(queue_free)


func is_gone() -> bool:
	return _gone


func _on_body_entered(body: Node3D) -> void:
	if sealed or locked or _gone or Worlds.traveling or Time.get_ticks_msec() < _ready_at:
		return
	if body is Player and not (body as Player).is_remote and _open > 0.5:
		Worlds.travel(target)
