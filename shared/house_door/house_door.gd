class_name HouseDoor
extends Node3D
## A door like the ones of the houses in the city on the bound god: a piece of
## old ashlar wall with stone posts, lintel, step and a plank door.
##
## With a password it is locked: stand in front, press E, type the password.
## Then the leaf swings open and the doorway fills with a portal; walking
## through travels to `target` (Worlds.travel). With an empty password it opens
## by itself as you come near.
##
## The door faces +Z: you walk up to it from +Z and through it toward -Z.
## Shared building block: knows no world, only the target id.

signal unlocked

@export var target := ""
@export var password := ""
@export var glow := Color(0.62, 0.35, 1.0)
@export var title := "" ## shown above the wall

const WIDTH := 1.25 ## doorway
const HEIGHT := 2.3
const WALL_HALF := 2.3
const WALL_TOP := 3.5
const THICK := 0.46
const TEX := "res://shared/house_door/tex/"

var is_locked := false
var _hinge: Node3D
var _glow_mat: ShaderMaterial
var _light: OmniLight3D
var _leaf_body: StaticBody3D
var _open := 0.0
var _ready_at := 0
var _hint: Label
var _panel: Control
var _edit: LineEdit
var _wrong: Label
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ready_at = Time.get_ticks_msec() + 1500
	is_locked = not password.is_empty()
	_rng.seed = 555
	if not InputMap.has_action("interact"):
		InputMap.add_action("interact")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_E
		InputMap.action_add_event("interact", ev)
	_build_wall()
	_build_leaf()
	_build_portal()
	_build_ui()
	if not title.is_empty():
		var label := Label3D.new()
		label.text = title
		label.font_size = 72
		label.pixel_size = 0.004
		label.outline_size = 12
		label.modulate = glow.lightened(0.5)
		label.position = Vector3(0.0, WALL_TOP + 0.45, 0.05)
		add_child(label)
	if not is_locked:
		unlock() # no password: nothing solid in the doorway


# ------------------------------------------------------------------ model ----

func _mat(tex: String, tint: Color, tile: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + tex + "_albedo.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(TEX + tex + "_normal.jpg")
	m.roughness = 0.92
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / tile
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _solid(size: Vector3, pos: Vector3, body: StaticBody3D) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)


func _build_wall() -> void:
	var stones := [_mat("stein1", Color.WHITE, 2.2), _mat("stein1", Color(0.85, 0.83, 0.8), 2.2), _mat("stein3", Color(0.9, 0.9, 0.9), 2.2)]
	var frame := _mat("stein3", Color(1.15, 1.12, 1.05), 2.2)
	var post := 0.22
	# Ashlar rows, cut at the doorway, broken off ragged at the top.
	var row := 0
	var y := 0.0
	while y < WALL_TOP:
		var x := -WALL_HALF - (0.3 if row % 2 == 1 else 0.0)
		while x < WALL_HALF:
			var w := _rng.randf_range(0.5, 0.92)
			var a := maxf(x, -WALL_HALF)
			var b := minf(x + w, WALL_HALF)
			x += w
			var parts := [[a, b]]
			if y < HEIGHT + 0.2:
				parts = [[a, minf(b, -WIDTH * 0.5 - post)], [maxf(a, WIDTH * 0.5 + post), b]]
			for p in parts:
				var len: float = p[1] - p[0]
				if len < 0.12:
					continue
				var mid: float = (p[0] + p[1]) * 0.5
				var limit := WALL_TOP - maxf(0.0, absf(mid) - 0.9) * 0.75 - _rng.randf() * 0.35
				if y + 0.3 > limit:
					continue
				var s := _box(Vector3(len - 0.03, 0.39, THICK * _rng.randf_range(0.9, 1.08)),
					Vector3(mid, y + 0.21, 0.0), stones[_rng.randi() % 3])
				s.rotation.y = _rng.randf_range(-0.012, 0.012)
		y += 0.42
		row += 1
	# Stone frame, as round the house doors: posts, lintel, step.
	for side in [-1.0, 1.0]:
		_box(Vector3(post, HEIGHT + 0.05, THICK + 0.14), Vector3(side * (WIDTH + post) * 0.5, HEIGHT * 0.5, 0.0), frame)
	_box(Vector3(WIDTH + post * 2.0 + 0.3, 0.24, THICK + 0.18), Vector3(0.0, HEIGHT + 0.12, 0.0), frame)
	_box(Vector3(1.5, 0.12, 0.6), Vector3(0.0, 0.0, 0.5), frame)
	# Foundation, so it stands firm on uneven ground.
	_box(Vector3(WALL_HALF * 2.0 + 0.25, 1.6, THICK + 0.2), Vector3(0.0, -0.82, 0.0), stones[1])
	# Fallen blocks.
	for i in 9:
		var side := -1.0 if i % 2 == 0 else 1.0
		var r := _box(Vector3(_rng.randf_range(0.25, 0.55), _rng.randf_range(0.18, 0.34), _rng.randf_range(0.25, 0.45)),
			Vector3(side * _rng.randf_range(1.3, 2.7), 0.08, _rng.randf_range(0.35, 1.1) * (1.0 if i % 3 else -1.0)), stones[i % 3])
		r.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))
	var body := StaticBody3D.new()
	add_child(body)
	var side_w := WALL_HALF - WIDTH * 0.5
	for side in [-1.0, 1.0]:
		_solid(Vector3(side_w, 3.0, THICK), Vector3(side * (WIDTH + side_w) * 0.5, 1.5, 0.0), body)
	_solid(Vector3(WIDTH, 0.8, THICK), Vector3(0.0, HEIGHT + 0.4, 0.0), body)


func _build_leaf() -> void:
	_hinge = Node3D.new()
	_hinge.position = Vector3(-WIDTH * 0.5, 0.06, 0.02)
	add_child(_hinge)
	var wood := _mat("holz", Color(0.95, 0.85, 0.75), 1.6)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.1, 0.1, 0.11)
	iron.metallic = 0.8
	iron.roughness = 0.45
	var n := 5
	var pw := (WIDTH - 0.02) / n
	for i in n:
		_box(Vector3(pw - 0.012, HEIGHT - 0.08, 0.08), Vector3(pw * (i + 0.5), (HEIGHT - 0.08) * 0.5, 0.0), wood, _hinge)
	for y in [0.4, HEIGHT - 0.5]:
		_box(Vector3(WIDTH - 0.1, 0.09, 0.11), Vector3(WIDTH * 0.5 - 0.04, y, 0.0), iron, _hinge)
	for z in [-0.075, 0.075]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.055
		tm.outer_radius = 0.08
		ring.mesh = tm
		ring.material_override = iron
		ring.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		ring.position = Vector3(WIDTH - 0.18, 1.05, z)
		_hinge.add_child(ring)
	_box(Vector3(0.14, 0.24, 0.12), Vector3(WIDTH - 0.18, 1.3, 0.0), iron, _hinge)
	_leaf_body = StaticBody3D.new()
	add_child(_leaf_body)
	_solid(Vector3(WIDTH, HEIGHT, 0.12), Vector3(0.0, HEIGHT * 0.5, 0.02), _leaf_body)


func _build_portal() -> void:
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = preload("res://shared/portal/portal_glow.gdshader")
	_glow_mat.set_shader_parameter("tint", glow)
	_glow_mat.set_shader_parameter("energy", 1.4)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(WIDTH, HEIGHT)
	quad.mesh = qm
	quad.material_override = _glow_mat
	quad.position = Vector3(0.0, HEIGHT * 0.5, -0.1)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(quad)

	_light = OmniLight3D.new()
	_light.light_color = glow
	_light.light_energy = 0.0
	_light.omni_range = 8.0
	_light.position = Vector3(0.0, 1.4, 0.6)
	add_child(_light)

	# A lantern beside the door: easy to make out from far off at night.
	var warm := Color(1.0, 0.6, 0.25)
	var flame := StandardMaterial3D.new()
	flame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame.albedo_color = warm * 5.0
	for n in 4: # two each side of the wall, so it shows from the hill too
		var side := -1.0 if n % 2 == 0 else 1.0
		var face := 1.0 if n < 2 else -1.0
		var at := Vector3(side * 1.15, 1.95, face * (THICK * 0.5 + 0.14))
		_box(Vector3(0.1, 0.16, 0.1), at, flame).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.08, 0.08, 0.09)
		_box(Vector3(0.18, 0.04, 0.18), at + Vector3.UP * 0.11, iron)
		_box(Vector3(0.16, 0.03, 0.16), at - Vector3.UP * 0.1, iron)
		var l := OmniLight3D.new()
		l.light_color = warm
		l.light_energy = 0.8
		l.omni_range = 6.0
		l.position = at + Vector3(0.0, 0.0, 0.25 * face)
		add_child(l)

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 2 # the local player
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(WIDTH - 0.1, HEIGHT, 0.4)
	cs.shape = shape
	cs.position = Vector3(0.0, HEIGHT * 0.5, -0.12)
	area.add_child(cs)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


# --------------------------------------------------------------- password ----

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_hint = Label.new()
	_hint.text = "E  –  Verschlossene Tür öffnen"
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -140.0
	_hint.add_theme_font_size_override("font_size", 34)
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.visible = false
	layer.add_child(_hint)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.visible = false
	layer.add_child(center)
	_panel = center
	var box := PanelContainer.new()
	center.add_child(box)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	box.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	margin.add_child(v)
	var title := Label.new()
	title.text = "Die Tür ist verschlossen.\nPasswort eingeben:"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	v.add_child(title)
	_edit = LineEdit.new()
	_edit.secret = true
	_edit.keep_editing_on_text_submit = true # a second try after a wrong one
	_edit.max_length = 20
	_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edit.custom_minimum_size = Vector2(420, 0)
	_edit.add_theme_font_size_override("font_size", 36)
	_edit.text_submitted.connect(submit)
	_edit.text_changed.connect(func(t: String) -> void:
		if not t.is_empty():
			_wrong.text = " ")
	v.add_child(_edit)
	_wrong = Label.new()
	_wrong.text = " "
	_wrong.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wrong.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	v.add_child(_wrong)
	var help := Label.new()
	help.text = "Enter = bestätigen      Esc = abbrechen"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.modulate.a = 0.6
	v.add_child(help)


func _player_in_front() -> bool:
	var p := FX.player as Node3D
	if not is_instance_valid(p) or not p.is_inside_tree() or not p.is_visible_in_tree():
		return false
	var at := to_local(p.global_position)
	return absf(at.x) < 1.6 and at.z > 0.0 and at.z < 2.8 and absf(at.y) < 2.0


func ask_password() -> void:
	_panel.visible = true
	_edit.text = ""
	_wrong.text = " "
	_edit.grab_focus()
	Net.typing = true # the player stands still while typing
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_password() -> void:
	_panel.visible = false
	_edit.release_focus()
	Net.typing = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func submit(text: String) -> void:
	if text.strip_edges() == password:
		close_password()
		unlock()
		unlocked.emit()
	else:
		_wrong.text = "Falsches Passwort"
		_edit.text = ""
		_edit.grab_focus.call_deferred()


func unlock() -> void:
	is_locked = false
	_leaf_body.process_mode = Node.PROCESS_MODE_DISABLED


func _input(event: InputEvent) -> void:
	if _panel.visible and event.is_action_pressed("ui_cancel"):
		close_password()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if is_locked and not _panel.visible and not Net.typing and event.is_action_pressed("interact") and _player_in_front():
		get_viewport().set_input_as_handled()
		ask_password()


func _exit_tree() -> void:
	if _panel and _panel.visible:
		Net.typing = false


func _process(delta: float) -> void:
	_hint.visible = is_locked and not _panel.visible and not Worlds.traveling and _player_in_front()
	var near := false
	if not is_locked:
		var who: Array = []
		who.append_array(Net.puppets())
		if is_instance_valid(FX.player):
			who.append(FX.player)
		for p in who:
			var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z)
			# A door opened by password stays open.
			if (not password.is_empty() or d.length() < 6.0) and (p as Node3D).is_visible_in_tree():
				near = true
	_open = move_toward(_open, 1.0 if near else 0.0, delta / 1.1)
	var k := smoothstep(0.0, 1.0, _open)
	_hinge.rotation.y = deg_to_rad(108.0) * k # swings inward, away from you
	_glow_mat.set_shader_parameter("open", k)
	_light.light_energy = 2.6 * k


func _on_body_entered(body: Node3D) -> void:
	if is_locked or Worlds.traveling or target.is_empty() or Time.get_ticks_msec() < _ready_at:
		return
	if body is Player and not (body as Player).is_remote and _open > 0.5:
		Worlds.travel(target)
