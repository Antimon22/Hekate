extends Node
## Headless check of the shared sea and the way-home door (-- --highseanet=N):
## prints the boat, wave clock and storm every 2 s for N seconds. With
## "storm" in --highseanetdo it calls up the storm after 2 s; with "key" it
## presses K after 3 s and reports where the door stands on the boat.

var world: Node3D
var _t := 0.0
var _next := 0.0
var _until := 20.0
var _do := ""
var _stormed := false
var _keyed := false


func _ready() -> void:
	world = get_parent()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--highseanet="):
			_until = float(a.trim_prefix("--highseanet="))
		if a.begins_with("--highseanetdo="):
			_do = a.trim_prefix("--highseanetdo=")


func _process(delta: float) -> void:
	_t += delta
	if "storm" in _do and not _stormed and _t > 2.0:
		_stormed = true
		world.toggle_storm()
		print("[highseanet] storm called")
	if "key" in _do and not _keyed and _t > 3.0:
		_keyed = true
		world.boat.get_node("HomeKey").summon()
		print("[highseanet] K pressed")
	if _t >= _next:
		_next += 2.0
		var b: Vector3 = world.boat.global_position
		var line := "[highseanet] t=%.0f id=%d peers=%d time=%.2f boat=(%.2f, %.2f) storm=%.2f coming=%s player_on_boat=%.2f" % [
			_t, multiplayer.get_unique_id() if Net.is_online() else 0, Net.puppets().size(),
			world._time, b.x, b.z, world.weather.storm, world.weather.storm_coming(),
			Vector2(world.player.global_position.x - b.x, world.player.global_position.z - b.z).length()]
		for c in world.boat.get_children():
			if c is Portal and c.name != "LobbyDoor":
				var l: Vector3 = world.boat.to_local(c.global_position)
				line += " door_local=(%.2f, %.2f, %.2f) locked=%s" % [l.x, l.y, l.z, c.locked]
		print(line)
	if _t > _until:
		get_tree().quit()
