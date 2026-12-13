extends Node
## The worlds of Hekate and travel between them. Worlds are joined by doors
## (Portal): walk through one and the screen fades to black, the next world
## loads, and you step out of its door back to this one.
##
## Each world scene places the player itself; it asks arrived_from() which
## world you came from, to put you in front of the matching door.
##
## A place inside a world ("in": the world's id) is travelled to like a
## world but is not one: the lobby is the top of the tower in Shadow. Going
## there loads Shadow (or, already in Shadow, only moves you: the world's
## arrive(place, from)); arrived_at() tells the world which place you came
## to. current_id() is always the world, so co-op sees everyone in Shadow
## together, on the field or up on the tower.

signal arrived(world_id: String)

const WORLDS := {
	"lobby": {"title": "Lobby", "in": "shadow"}, # the tower on the mountain in Shadow
	"shadow": {"title": "Shadow", "scene": "res://worlds/shadow/shadow.tscn"},
	"monster": {"title": "City of Life", "scene": "res://worlds/monster/monster.tscn"},
	"highsea": {"title": "Highsea", "scene": "res://worlds/highsea/highsea.tscn"},
}
## Order = index sent over the network (Net), so only ever append.
const ORDER := ["lobby", "shadow", "monster", "highsea"]

var traveling := false
var _from := ""
var _at := "lobby" ## where you came to (a world or a place in one); the game starts in the lobby
var _layer: CanvasLayer
var _black: ColorRect
var _title: Label


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.modulate.a = 0.0
	_layer.add_child(_black)
	_title = Label.new()
	_title.set_anchors_preset(Control.PRESET_CENTER)
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.grow_vertical = Control.GROW_DIRECTION_BOTH
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 54)
	_title.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	_black.add_child(_title)
	# --world=<id>: start straight in that world (or place) instead of the lobby (tests, work on one world).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--world="):
			var id := a.trim_prefix("--world=")
			if WORLDS.has(id):
				_at = id
				var scene := scene_of(id)
				if scene != ProjectSettings.get_setting("application/run/main_scene"):
					get_tree().change_scene_to_file.call_deferred(scene)


## The scene of a world, or of the world a place is in.
func scene_of(id: String) -> String:
	var w: Dictionary = WORLDS.get(id, {})
	if w.has("in"):
		w = WORLDS[w.in]
	return w.get("scene", "")


## The world the current scene is ("shadow", "monster", ...; "" if none).
## Never a place in a world (the lobby is in "shadow").
func current_id() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	for id in WORLDS:
		if WORLDS[id].get("scene", "") == scene.scene_file_path:
			return id
	return ""


## Where you came to: a world's id, or a place in it ("lobby" = the tower
## in Shadow). The world reads it while it sets up, and in arrive().
func arrived_at() -> String:
	return _at


func index_of(id: String) -> int:
	return ORDER.find(id)


func title_of(id: String) -> String:
	return WORLDS[id].title if WORLDS.has(id) else id


## Where the player came from (the door to stand in front of); "" on a fresh start.
func arrived_from() -> String:
	return _from


## Walk through a door: fade out, load the world, fade in.
func travel(to: String) -> void:
	if traveling or not WORLDS.has(to):
		return
	traveling = true
	_from = _at # the place you leave (the lobby, not just "shadow")
	_at = to
	_title.text = title_of(to)
	var tw := create_tween()
	tw.tween_property(_black, "modulate:a", 1.0, 0.45)
	await tw.finished
	# Two frames so the black screen and the name are shown before the
	# (blocking) load and the world's own set-up.
	await get_tree().process_frame
	await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene and scene.scene_file_path == scene_of(to) and scene.has_method("arrive"):
		scene.arrive(to, _from) # the same world: only move there, no loading
	else:
		get_tree().change_scene_to_file(scene_of(to))
		await get_tree().scene_changed
	await get_tree().process_frame
	traveling = false
	arrived.emit(to)
	tw = create_tween()
	tw.tween_interval(0.25)
	tw.tween_property(_black, "modulate:a", 0.0, 0.8)


# ---------------------------------------------------------------- testing ----
## --travelshots=<dir>: a round trip with screenshots: the lobby, at the
## Shadow door, through it, Shadow and its door back, through it again.
func _enter_tree() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--travelshots="):
			_travel_test.call_deferred(a.trim_prefix("--travelshots="))
		if a.begins_with("--travelto="): # --travelto=<id>:<seconds>: travel there after a while
			var p := a.trim_prefix("--travelto=").split(":")
			_travel_later.call_deferred(p[0], float(p[1]) if p.size() > 1 else 3.0)
		if a.begins_with("--keyshots="):
			_key_test.call_deferred(a.trim_prefix("--keyshots="))


func _travel_later(id: String, seconds: float) -> void:
	await _wait(seconds)
	print("[worlds] travel to %s" % id)
	await travel(id)
	print("[worlds] arrived in %s" % current_id())


func _shot(dir: String, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("[worlds] (headless) %s in %s" % [label, current_id()])
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, label])
	print("[worlds] shot %s in %s" % [label, current_id()])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _walk_until(world: String, limit: float) -> void:
	Input.action_press("move_forward")
	var t := 0.0
	while _at != world and t < limit:
		await _wait(0.25)
		t += 0.25
	Input.action_release("move_forward")
	while traveling:
		await _wait(0.1)


func _travel_test(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(4.0)
	await _shot(dir, "1_lobby")
	var p := FX.player as Player
	var sd := get_tree().current_scene.find_child("Door_shadow", true, false) as Node3D # on the tower
	p.global_position = sd.global_position + sd.global_basis.z * 4.0 + Vector3.UP * 0.05
	p.reset_physics_interpolation()
	p.rig.yaw = sd.global_rotation.y
	await _wait(1.5)
	await _shot(dir, "2_shadow_door")
	await _walk_until("shadow", 20.0)
	await _wait(3.0)
	await _shot(dir, "3_shadow")
	p = FX.player as Player
	var door := get_tree().current_scene.find_child("LobbyDoor", true, false) as Node3D
	var to_door := door.global_position - p.global_position
	print("[worlds] player %s door %s door front %s" % [p.global_position, door.global_position, door.global_basis.z])
	p.rig.yaw = atan2(-to_door.x, -to_door.z) # look straight at it
	await _wait(1.5)
	await _shot(dir, "4_lobby_door")
	await _walk_until("lobby", 20.0)
	await _wait(3.0)
	await _shot(dir, "5_lobby_back")
	get_tree().quit()


## --keyshots=<dir> (with --world=shadow): the arrival door sinking away,
## then K: the key, the rising door, the key turning, walking through home.
func _key_test(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	DebugOverlay.visible = false
	await _wait(3.0)
	var p := FX.player as Player
	p.rig.yaw += PI # look back at the door you came out of
	await _wait(0.6)
	await _shot(dir, "k1_arrival_door")
	await _wait(5.5)
	await _shot(dir, "k2_door_gone")
	p.rig.yaw += PI * 0.6
	await _wait(0.5)
	var ev := InputEventAction.new()
	ev.action = "home_key"
	ev.pressed = true
	Input.parse_input_event(ev)
	for s in [[0.35, "k3_key"], [0.9, "k4_rising"], [0.9, "k5_flying"], [0.75, "k6_turned"], [1.2, "k7_open"]]:
		await _wait(s[0])
		await _shot(dir, s[1])
	await _walk_until("lobby", 15.0)
	await _wait(2.5)
	await _shot(dir, "k8_lobby")
	get_tree().quit()
