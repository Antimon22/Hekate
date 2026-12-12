extends Node
## Co-op over ENet. One game hosts, the others join by address: a Tailscale
## 100.x IP (or its machine name) works across the internet without any
## router setup. Each game simulates only its own player and sends that
## player's state SEND_HZ times a second; the other games show it as a
## puppet (a Player with is_remote, see Player.apply_remote). The world is
## built from fixed seeds, so terrain, grass, rocks and lake already match.
##
## N opens the menu (NetMenu). For testing from the command line (after `--`):
##   --host[=port]          host right away
##   --join=<addr>[:port]   join right away
##   --netwalk              the local player keeps walking forward (and jumps)
##   --nettest=<seconds>    print the puppets' positions every second, then quit
##   --netshot=<dir>        with --nettest: screenshot every second while a puppet is there
##   --netevents            with --nettest: fire F2, F1, F4 and bird mode once each

signal status_changed(text: String)
## A player left (their puppet is gone): the world drops anything of theirs.
signal peer_left(id: int)

const DEFAULT_PORT := 7777
const MAX_PEERS := 4
const SEND_HZ := 20.0
const PLAYER_SCENE := preload("res://player/player.tscn")
const SETTINGS := "user://net.cfg"

var status := "Offline"
## A text field has keyboard focus: the player ignores its movement keys.
var typing := false
var last_address := ""
## Set by the world while this player flies as a bird (BirdCam): its
## position goes out too, so the others see a flock of crows there.
var local_bird: Node3D

var _peer: ENetMultiplayerPeer
var _puppets := {} # peer id -> Player
var _send_t := 0.0
var _hosting := false
var _args := {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		last_address = cfg.get_value("net", "last_address", "")
	var menu := NetMenu.new()
	menu.name = "Menu"
	add_child(menu)

	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if _args.has("host"):
		host.call_deferred(int(_args["host"]) if _args["host"].is_valid_int() else DEFAULT_PORT)
	elif _args.has("join"):
		join.call_deferred(_args["join"])
	if _args.has("netwalk"):
		Input.action_press("move_forward")
	if _args.has("nettest"):
		_run_test.call_deferred(float(_args["nettest"]))


func is_online() -> bool:
	return _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func player_count() -> int:
	return multiplayer.get_peers().size() + 1 if is_online() else 1


## Start hosting. Returns OK or the error (port in use, ...).
func host(port := DEFAULT_PORT) -> Error:
	leave()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, MAX_PEERS)
	if err != OK:
		_set_status("Could not host on port %d (%s)" % [port, error_string(err)])
		return err
	_peer = p
	_hosting = true
	multiplayer.multiplayer_peer = p
	_update_status()
	return OK


## Join a host: "100.101.102.103", "my-pc" (Tailscale name) or "addr:port".
func join(address: String) -> Error:
	leave()
	address = address.strip_edges()
	var port := DEFAULT_PORT
	if address.count(":") == 1: # not an IPv6 address: host:port
		var parts := address.split(":")
		address = parts[0]
		if parts[1].is_valid_int():
			port = int(parts[1])
	if address.is_empty():
		_set_status("Enter the host's address first")
		return ERR_INVALID_PARAMETER
	_remember(address if port == DEFAULT_PORT else "%s:%d" % [address, port])
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(address, port)
	if err != OK:
		_set_status("Could not connect to %s (%s)" % [address, error_string(err)])
		return err
	_peer = p
	_hosting = false
	multiplayer.multiplayer_peer = p
	_set_status("Connecting to %s ..." % address)
	return OK


## Back to single player.
func leave() -> void:
	if _peer:
		_peer.close()
		_peer = null
	_hosting = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in _puppets.keys():
		_drop_puppet(id)
		peer_left.emit(id)
	_set_status("Offline")


func _physics_process(delta: float) -> void:
	if not is_online():
		return
	_send_t += delta
	if _send_t < 1.0 / SEND_HZ:
		return
	_send_t = 0.0
	var p := FX.player as Player
	if is_instance_valid(p) and not p.is_remote:
		_state.rpc(p.global_position, p.body.rotation.y, p.velocity, p.net_flags())
	if is_instance_valid(local_bird):
		_bird_state.rpc(local_bird.global_position, local_bird.get("velocity"))


## The other players' puppets.
func puppets() -> Array[Player]:
	var out: Array[Player] = []
	for id in _puppets:
		if is_instance_valid(_puppets[id]):
			out.append(_puppets[id])
	return out


func get_puppet(id: int) -> Player:
	var pup: Player = _puppets.get(id)
	return pup if is_instance_valid(pup) else null


## Something happened in this game that the others should see too (a meteor,
## beetles, a crow, turning into a bird). The world calls it after doing the
## thing itself; the other worlds get net_event(name, sender id, args).
func send_event(event: String, args: Array = []) -> void:
	if is_online():
		_event.rpc(event, args)


@rpc("any_peer", "call_remote", "reliable")
func _event(event: String, args: Array) -> void:
	print("[net] event %s from %d" % [event, multiplayer.get_remote_sender_id()])
	var scene := get_tree().current_scene
	if scene and scene.has_method("net_event"):
		scene.net_event(event, multiplayer.get_remote_sender_id(), args)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _bird_state(pos: Vector3, vel: Vector3) -> void:
	var scene := get_tree().current_scene
	if scene and scene.has_method("net_bird"):
		scene.net_bird(multiplayer.get_remote_sender_id(), pos, vel)


## Host -> a new player: the wind as it blows here (FX.wind_state).
@rpc("authority", "call_remote", "reliable")
func _wind(state: Array) -> void:
	FX.set_wind_state(state)


## One player's state; sent unreliably, so a lost packet is simply replaced
## by the next one. Clients' calls reach the other clients through the host.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(pos: Vector3, yaw: float, vel: Vector3, flags: int) -> void:
	var fresh := not is_instance_valid(_puppets.get(multiplayer.get_remote_sender_id()))
	var pup := _puppet(multiplayer.get_remote_sender_id())
	if pup:
		pup.apply_remote(pos, yaw, vel, flags)
		var me := FX.player as Player
		var scene := get_tree().current_scene
		# Both start on the same spot: the one who joins steps aside, out of the other one's face.
		if fresh and not _hosting and is_instance_valid(me) and scene and scene.has_method("make_room") \
				and Vector2(me.global_position.x - pos.x, me.global_position.z - pos.z).length() < 1.5:
			scene.make_room(pos)


func _puppet(id: int) -> Player:
	var pup: Player = _puppets.get(id)
	if is_instance_valid(pup):
		return pup
	var scene := get_tree().current_scene
	if scene == null:
		return null
	pup = PLAYER_SCENE.instantiate() as Player
	pup.is_remote = true
	pup.name = "Remote_%d" % id
	pup.get_node("CameraRig").free() # its camera and hands belong to the other game
	scene.add_child(pup)
	_puppets[id] = pup
	return pup


func _drop_puppet(id: int) -> void:
	var pup: Player = _puppets.get(id)
	if is_instance_valid(pup):
		pup.queue_free()
	_puppets.erase(id)


func _on_peer_connected(id: int) -> void:
	if _hosting:
		_wind.rpc_id(id, FX.wind_state())
	_update_status()


func _on_peer_disconnected(id: int) -> void:
	_drop_puppet(id)
	peer_left.emit(id)
	_update_status()


func _on_connected() -> void:
	_update_status()


func _on_failed() -> void:
	leave()
	_set_status("Could not reach the host (is the game hosting? same Tailscale network?)")


func _on_server_gone() -> void:
	leave()
	_set_status("The host left the game")


func _update_status() -> void:
	if not is_online():
		return
	var n := player_count()
	if _hosting:
		_set_status("Hosting on port %d: %s" % [DEFAULT_PORT,
			"waiting for players" if n == 1 else "%d players" % n])
	else:
		_set_status("Connected: %d players" % n)


func _set_status(text: String) -> void:
	status = text
	print("[net] ", text)
	status_changed.emit(text)


func _remember(address: String) -> void:
	last_address = address
	var cfg := ConfigFile.new()
	cfg.set_value("net", "last_address", address)
	cfg.save(SETTINGS)


## This machine's Tailscale addresses (100.64.0.0/10), for the menu.
func tailscale_ips() -> PackedStringArray:
	var out := PackedStringArray()
	for ip in IP.get_local_addresses():
		var parts := ip.split(".")
		if parts.size() == 4 and parts[0] == "100" and int(parts[1]) >= 64 and int(parts[1]) < 128:
			out.append(ip)
	return out


func flags_text(f: int) -> String:
	return "%s%s%s%s" % ["C" if f & 1 else "-", "S" if f & 2 else "-", "F" if f & 4 else "-", "V" if f & 8 else "-"]


func _run_test(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await get_tree().create_timer(1.0).timeout
		t += 1.0
		var me := FX.player as Player
		var line := "[nettest] t=%.0f online=%s players=%d me=%s" % [t, is_online(), player_count(),
			me.global_position.snapped(Vector3.ONE * 0.01) if is_instance_valid(me) else "-"]
		for id in _puppets:
			var pup: Player = _puppets[id]
			if is_instance_valid(pup):
				line += " | peer %d at %s vel=%.1f %s" % [id, pup.global_position.snapped(Vector3.ONE * 0.01),
					Vector2(pup.velocity.x, pup.velocity.z).length(), flags_text(pup.net_flags())]
		var scene := get_tree().current_scene
		line += " | wind %.3f" % FX.wind_strength
		var rbs: Dictionary = scene.get("_remote_birds") if scene else {}
		for id in rbs:
			var rb: Dictionary = rbs[id]
			var flying: int = rb.crows.filter(func(c: Crow) -> bool: return is_instance_valid(c)).size()
			line += " | bird of %d at %s, %d crows" % [id, (rb.proxy as Node3D).global_position.snapped(Vector3.ONE * 0.1), flying]
		print(line)
		# --netevents: this game fires each co-op event once, a second apart.
		if _args.has("netevents") and scene and is_online():
			match int(t):
				3: scene.spawn_beetles()
				4: scene.launch_meteor()
				5: scene.spawn_crow()
				6: scene.toggle_bird()
				7: Input.action_press("move_forward") # fly on a bit
				11: scene.toggle_bird()
		if _args.has("netshot") and not _puppets.is_empty():
			var img := get_viewport().get_texture().get_image()
			img.save_png("%s/net_%02d.png" % [_args["netshot"], int(t)])
		if _args.has("netwalk") and int(t) % 3 == 0 and is_instance_valid(me):
			Input.action_press("jump") # one jump every few seconds
			await get_tree().create_timer(0.2).timeout
			Input.action_release("jump")
	leave()
	get_tree().quit()
