extends Node
## Player profiles: who you play as. Each profile has its own body (model),
## eye height, movement and abilities. P switches to the next one (also in
## the N menu); the choice is saved, and the other players in co-op see your
## body change (Player.net_flags carries the profile index).
##
##   Main  the shadow figure; key 1 turns you into a flock of crows
##   Ork   the orc warrior (art/orc/orc.glb), heavier, no transformation yet
##   Spinnenfrau  eight legs, moves by itself (player/spider/): shoots threads, walks on them
##   Krähenmann  Main's abilities (key 1, F3) in a crow's body with a cloak and
##         sleeves of loose feathers (player/crowman/)

signal changed(profile: Profile)

const SETTINGS := "user://profile.cfg"


class Profile extends RefCounted:
	var id := ""
	var title := ""
	## Body model; null = the built-in shadow figure (UAL mannequin).
	var model: PackedScene
	## Model bone -> mannequin bone, so the mannequin's animations drive it (Retarget).
	var bone_map := {}
	## Model hip height / mannequin hip height (0.92 m).
	var scale_ratio := 1.0
	var eye_height := 1.62 ## first-person camera height
	var third_height := 1.9 ## third-person camera height
	var walk_speed := 5.36
	var sprint_speed := 8.25
	var jump_height := 1.5
	var can_bird := false ## key 1: turn into crows
	var shadow_hands := false ## first-person shadow hands (F3)
	## A body that is not a two-legged one: a script (Node3D) that shows and
	## moves it (see SpiderForm: setup, drive, leave, net_bits, apply_bits, net_event).
	var form: GDScript
	var third_distance := 3.8 ## third-person camera distance
	var tag_height := 2.15 ## the name above their head in co-op


var list: Array[Profile] = []
var current := 0
var _toast: Label
var _toast_t := 0.0


func _ready() -> void:
	var main := Profile.new()
	main.id = "main"
	main.title = "Main"
	main.can_bird = true
	main.shadow_hands = true
	list.append(main)

	var orc := Profile.new()
	orc.id = "orc"
	orc.title = "Ork"
	orc.model = load("res://art/orc/orc.glb")
	orc.bone_map = _rigify_to_ual()
	orc.scale_ratio = 0.90 / 0.92
	orc.eye_height = 2.05 # a big fellow: 2.3 m
	orc.third_height = 2.4
	orc.walk_speed = 4.6 # heavier: a little slower, lower jumps
	orc.sprint_speed = 7.4
	orc.jump_height = 1.15
	list.append(orc)

	var spider := Profile.new()
	spider.id = "spider"
	spider.title = "Spinnenfrau"
	spider.form = load("res://player/spider/spider_form.gd")
	spider.eye_height = 2.08 # 2.3 m tall
	spider.third_height = 2.3
	spider.third_distance = 5.4 # her legs reach far
	spider.tag_height = 2.65
	spider.walk_speed = 5.0 # what her clips do (SpiderForm)
	spider.sprint_speed = 7.8
	spider.jump_height = 2.0
	list.append(spider)

	var crowman := Profile.new()
	crowman.id = "crowman"
	crowman.title = "Krähenmann"
	crowman.model = load("res://player/crowman/crowman.tscn")
	crowman.bone_map = _rigify_to_ual()
	crowman.scale_ratio = 0.975 / 0.92
	crowman.eye_height = 1.76 # 1.95 m tall
	crowman.third_height = 2.05
	crowman.tag_height = 2.3
	crowman.can_bird = true # all that Main can do
	crowman.shadow_hands = true
	list.append(crowman)

	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		current = index_of(cfg.get_value("profile", "id", "main"))
	for a in OS.get_cmdline_user_args(): # --profile=<id> for test runs
		if a.begins_with("--profile="):
			current = index_of(a.trim_prefix("--profile="))

	var layer := CanvasLayer.new()
	layer.layer = 51
	add_child(layer)
	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 60)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.add_theme_font_size_override("font_size", 30)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	layer.add_child(_toast)


func profile() -> Profile:
	return list[current]


func get_profile(i: int) -> Profile:
	return list[clampi(i, 0, list.size() - 1)]


func index_of(id: String) -> int:
	for i in list.size():
		if list[i].id == id:
			return i
	return 0


func select(i: int) -> void:
	i = posmod(i, list.size())
	if i == current:
		return
	current = i
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "id", list[i].id)
	cfg.save(SETTINGS)
	show_toast("Profil: %s" % list[i].title)
	changed.emit(list[i])


func cycle() -> void:
	select(current + 1)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("profile") and not Net.typing:
		cycle()
		get_viewport().set_input_as_handled()


func show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_t = 2.0


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t / 0.5, 0.0, 1.0)
		_toast.visible = _toast_t > 0.0


## Rigify deform bones (Blender's Rigify, exported DEF- bones only) to the
## UAL mannequin. Twist segments (.001) follow the same source bone.
static func _rigify_to_ual() -> Dictionary:
	var m := {
		"DEF-spine": "pelvis", "DEF-pelvis.L": "pelvis", "DEF-pelvis.R": "pelvis",
		"DEF-spine.001": "spine_01", "DEF-spine.002": "spine_02", "DEF-spine.003": "spine_03",
		"DEF-spine.004": "neck_01", "DEF-spine.005": "neck_01", "DEF-spine.006": "Head",
	}
	for s in [["L", "l"], ["R", "r"]]:
		var B: String = s[0]
		var b: String = s[1]
		m["DEF-shoulder.%s" % B] = "clavicle_%s" % b
		m["DEF-upper_arm.%s" % B] = "upperarm_%s" % b
		m["DEF-upper_arm.%s.001" % B] = "upperarm_%s" % b
		m["DEF-forearm.%s" % B] = "lowerarm_%s" % b
		m["DEF-forearm.%s.001" % B] = "lowerarm_%s" % b
		m["DEF-hand.%s" % B] = "hand_%s" % b
		m["DEF-thigh.%s" % B] = "thigh_%s" % b
		m["DEF-thigh.%s.001" % B] = "thigh_%s" % b
		m["DEF-shin.%s" % B] = "calf_%s" % b
		m["DEF-shin.%s.001" % B] = "calf_%s" % b
		m["DEF-foot.%s" % B] = "foot_%s" % b
		m["DEF-toe.%s" % B] = "ball_%s" % b
		for k in 4:
			m["DEF-palm.0%d.%s" % [k + 1, B]] = "hand_%s" % b
		for f in [["f_index", "index"], ["f_middle", "middle"], ["f_ring", "ring"], ["f_pinky", "pinky"], ["thumb", "thumb"]]:
			for k in 3:
				m["DEF-%s.0%d.%s" % [f[0], k + 1, B]] = "%s_0%d_%s" % [f[1], k + 1, b]
	return m
