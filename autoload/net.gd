extends Node
## Co-op over ENet. One game hosts, the others join by address: a Tailscale
## 100.x IP (or its machine name) works across the internet without any
## router setup. Each game simulates only its own player and sends that
## player's state SEND_HZ times a second; the other games show it as a
## puppet (a Player with is_remote, see Player.apply_remote). The world is
## built from fixed seeds, so terrain, grass, rocks and lake already match.
##
## N opens the menu (NetMenu). For testing from the command line (after `--`):
##   --name=<name>          the name above your head (this run only)
##   --fakeversion=<x>      pretend to run another version (tests the mismatch warning)
##   --host[=port]          host right away
##   --join=<addr>[:port]   join right away
##   --netwalk              the local player keeps walking forward (and jumps)
##   --netcross             stand 3 s, then walk sideways across the view (third person)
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
## Set by the player's CrowForm while it flies as a bird: its
## position goes out too, so the others see a flock of crows there.
var local_bird: Node3D

var _peer: ENetMultiplayerPeer
var _puppets := {} # peer id -> Player
var _send_t := 0.0
var _hosting := false
var _args := {}
const NAME_MAX := 20
var player_name := "Player"
var _names := {} # peer id -> name
## Diagnosis (shown under the status): when each player's position last
## arrived, and which players run a different version of the game.
var _last_state := {} # peer id -> Time.get_ticks_msec()
var _state_count := {} # peer id -> states received
var _mismatch := {} # peer id -> true
var _version_ok := {} # peer id -> true once their fingerprint matched
var _world_of := {} # peer id -> world index (Worlds.ORDER) they are in
var _fingerprint := ""


## Fingerprint of the network code: two games can only understand each
## other's messages (RPCs) if this file is the same in both. Line endings
## are ignored (git may check it out with CRLF on one PC and LF on another).
func fingerprint() -> String:
	if _args.has("fakeversion"): # test: pretend to be another version
		return _args["fakeversion"]
	if _fingerprint.is_empty():
		var src := FileAccess.get_file_as_string("res://autoload/net.gd").replace("\r", "")
		_fingerprint = src.md5_text().left(8) if not src.is_empty() else "unknown"
	return _fingerprint


func _ready() -> void:
	(multiplayer as SceneMultiplayer).peer_packet.connect(_on_packet)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		last_address = cfg.get_value("net", "last_address", "")
		player_name = cfg.get_value("net", "player_name", "")
	if player_name.is_empty():
		player_name = OS.get_environment("USERNAME").left(NAME_MAX) # a start; change it in the menu
	if player_name.is_empty():
		player_name = "Player"
	var menu := NetMenu.new()
	menu.name = "Menu"
	add_child(menu)

	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if _args.has("name"):
		player_name = _args["name"].left(NAME_MAX) # for this run only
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
	for d in [_names, _last_state, _state_count, _mismatch, _version_ok, _world_of]:
		d.clear()
	_set_status("Offline")


func _physics_process(delta: float) -> void:
	if not is_online():
		return
	_send_t += delta
	if _send_t < 1.0 / SEND_HZ:
		return
	_send_t = 0.0
	var p := FX.player as Player
	if is_instance_valid(p) and not p.is_remote and p.is_inside_tree(): # not while the world changes
		_state.rpc(Worlds.index_of(Worlds.current_id()), p.global_position, p.body.rotation.y, p.velocity, p.net_flags())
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
	var pup: Variant = _puppets.get(id) # untyped: may be a freed puppet (gone with the old world)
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
	if event == "bird": # the crow form belongs to the player, in every world
		var form := _crow_form()
		if form and same_world(multiplayer.get_remote_sender_id()):
			form.net_bird_event(multiplayer.get_remote_sender_id(), args[0])
		return
	if event == "spider": # threads: they belong to that player's body
		var pup := get_puppet(multiplayer.get_remote_sender_id())
		if pup and pup.form and pup.form.has_method("net_event"):
			pup.form.net_event(args)
		return
	if event == "wink": # the crow man's eye
		var winker := get_puppet(multiplayer.get_remote_sender_id())
		var his := winker.body.get_node_or_null("AltModel") if winker else null
		if his and his.has_method("wink"):
			his.wink(args[0])
		return
	var scene := get_tree().current_scene
	if scene and scene.has_method("net_event") and same_world(multiplayer.get_remote_sender_id()):
		scene.net_event(event, multiplayer.get_remote_sender_id(), args)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _bird_state(pos: Vector3, vel: Vector3) -> void:
	var form := _crow_form()
	if form and same_world(multiplayer.get_remote_sender_id()):
		form.net_bird(multiplayer.get_remote_sender_id(), pos, vel)


## This game's player's crow form (key 1), if there is a player.
func _crow_form() -> CrowForm:
	var p := FX.player as Player
	return p.crow_form if is_instance_valid(p) and is_instance_valid(p.crow_form) else null


## Host -> a new player: the wind as it blows here (FX.wind_state).
@rpc("authority", "call_remote", "reliable")
func _wind(state: Array) -> void:
	FX.set_wind_state(state)


## One player's state; sent unreliably, so a lost packet is simply replaced
## by the next one. Clients' calls reach the other clients through the host.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(world: int, pos: Vector3, yaw: float, vel: Vector3, flags: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	_last_state[sender] = Time.get_ticks_msec()
	_state_count[sender] = int(_state_count.get(sender, 0)) + 1
	_world_of[sender] = world
	if not same_world(sender):
		_drop_puppet(sender) # in another world: not here
		return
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
	var old: Variant = _puppets.get(id) # untyped: may be a freed puppet (gone with the old world)
	if is_instance_valid(old):
		return old
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var pup := PLAYER_SCENE.instantiate() as Player
	pup.is_remote = true
	pup.name = "Remote_%d" % id
	pup.get_node("CameraRig").free() # its camera and hands belong to the other game
	pup.add_child(_name_tag())
	scene.add_child(pup)
	_puppets[id] = pup
	return pup


func _name_tag() -> Label3D:
	var tag := Label3D.new()
	tag.name = "NameTag"
	tag.position = Vector3(0.0, 2.15, 0.0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.fixed_size = true # same size on screen near and far
	tag.pixel_size = 0.0007
	tag.no_depth_test = true # seen through grass and hills: you can always find each other
	tag.render_priority = 10
	tag.font_size = 36
	tag.outline_size = 10
	tag.modulate = Color(0.75, 0.9, 1.0)
	tag.outline_modulate = Color(0.0, 0.0, 0.0, 0.8)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return tag


func _drop_puppet(id: int) -> void:
	var pup: Variant = _puppets.get(id) # untyped: may be a freed puppet (gone with the old world)
	if is_instance_valid(pup):
		pup.queue_free()
	_puppets.erase(id)


func _on_peer_connected(id: int) -> void:
	# Raw bytes, not an RPC: this must get through even when the RPCs of two
	# different versions do not line up.
	(multiplayer as SceneMultiplayer).send_bytes(("HEKATE " + fingerprint()).to_utf8_buffer(), id)
	_hello.rpc_id(id, player_name)
	if _hosting:
		_wind.rpc_id(id, FX.wind_state())
	_update_status()


func _on_packet(id: int, bytes: PackedByteArray) -> void:
	var msg := bytes.get_string_from_utf8()
	if not msg.begins_with("HEKATE "):
		return
	var theirs := msg.trim_prefix("HEKATE ")
	if theirs == fingerprint():
		_version_ok[id] = true
		_mismatch.erase(id)
	else:
		_mismatch[id] = true
		push_warning("[net] peer %d runs a different version (%s, this game %s)" % [id, theirs, fingerprint()])
		_set_status("Different game versions! Both: git pull, then restart the game")


## One line per other player for the status corner: is their data arriving?
func peer_report() -> String:
	if not is_online():
		return ""
	var lines := PackedStringArray()
	var me := FX.player as Node3D
	for id in multiplayer.get_peers():
		var who := name_of(id) if _names.has(id) else "Player %d" % id
		var line := who + ": "
		if _mismatch.has(id):
			line += "DIFFERENT VERSION - both git pull and restart"
		elif not _last_state.has(id):
			line += "connected, but no position received yet"
		else:
			var age := (Time.get_ticks_msec() - int(_last_state[id])) / 1000.0
			var pup := get_puppet(id)
			if not same_world(id):
				line += "in %s" % world_title_of(id)
			elif age > 2.0:
				line += "no position for %.0f s" % age
			elif pup == null:
				line += "positions arrive, but no character made"
			elif pup.find_children("*", "MeshInstance3D", true, false).is_empty():
				line += "character model missing on this PC (reimport)"
			elif not pup.visible:
				line += "flying as a bird"
			else:
				var d := me.global_position.distance_to(pup.global_position) if is_instance_valid(me) else 0.0
				line += "%d m away, OK" % roundi(d)
			if not _version_ok.has(id) and not _mismatch.has(id):
				line += " (version not confirmed)"
		lines.append(line)
	return "\n".join(lines)


func _on_peer_disconnected(id: int) -> void:
	_drop_puppet(id)
	_names.erase(id)
	_last_state.erase(id)
	_state_count.erase(id)
	_mismatch.erase(id)
	_version_ok.erase(id)
	_world_of.erase(id)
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
	_save()


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("net", "last_address", last_address)
	cfg.set_value("net", "player_name", player_name)
	cfg.save(SETTINGS)


## Your name, shown above your head in the other games.
func set_player_name(n: String) -> void:
	n = n.strip_edges().left(NAME_MAX)
	if n.is_empty() or n == player_name:
		return
	player_name = n
	_save()
	if is_online():
		_hello.rpc(player_name)


## Another player's name (sent to each new peer on connect, and on change).
@rpc("any_peer", "call_remote", "reliable")
func _hello(n: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	_names[id] = n.strip_edges().left(NAME_MAX)


func name_of(id: int) -> String:
	return _names.get(id, "Player")


## Name tags: the other players' names and how far away they are, kept
## readable at any distance and drawn through grass and hills.
func _process(_delta: float) -> void:
	var me := FX.player as Node3D
	var cam := get_viewport().get_camera_3d()
	var from := cam.global_position if cam and cam.is_inside_tree() else (me.global_position if is_instance_valid(me) and me.is_inside_tree() else Vector3.ZERO)
	for id in _puppets:
		var pup: Variant = _puppets[id] # untyped: may be a freed puppet (gone with the old world)
		if not is_instance_valid(pup) or not pup.is_inside_tree():
			continue
		var tag := pup.get_node_or_null("NameTag") as Label3D
		if tag:
			var d := from.distance_to(pup.global_position)
			tag.text = name_of(id) if d < 12.0 else "%s\n%d m" % [name_of(id), roundi(d)]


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
			var pup: Variant = _puppets[id]
			if is_instance_valid(pup) and pup.is_inside_tree():
				line += " | peer %d at %s vel=%.1f %s" % [id, pup.global_position.snapped(Vector3.ONE * 0.01),
					Vector2(pup.velocity.x, pup.velocity.z).length(), flags_text(pup.net_flags())]
		var scene := get_tree().current_scene
		line += " | wind %.3f" % FX.wind_strength
		var form := _crow_form()
		var rbs: Dictionary = form.remote_birds() if form else {}
		for id in rbs:
			var rb: Dictionary = rbs[id]
			var flying: int = rb.crows.filter(func(c: Variant) -> bool: return is_instance_valid(c)).size()
			line += " | bird of %d at %s, %d crows" % [id, (rb.proxy as Node3D).global_position.snapped(Vector3.ONE * 0.1), flying]
		print(line)
		# --netevents: this game fires each co-op event once, a second apart.
		if _args.has("netevents") and scene and is_online():
			match int(t):
				3: scene.spawn_beetles()
				4: scene.launch_meteor()
				5: scene.spawn_crow()
				6, 11:
					if _crow_form():
						_crow_form().toggle()
				7: Input.action_press("move_forward") # fly on a bit
		if _args.has("netshot") and not _puppets.is_empty():
			var img := get_viewport().get_texture().get_image()
			img.save_png("%s/net_%02d.png" % [_args["netshot"], int(t)])
		# --netcross: stand a few seconds, then walk sideways (third person) across the other's view.
		if _args.has("netcross") and int(t) == 3 and is_instance_valid(me) and me.rig:
			me.rig.set_view(CameraRig.Mode.THIRD, me.rig.yaw, me.rig.pitch)
			Input.action_press("move_right")
		if _args.has("netwalk") and int(t) % 3 == 0 and is_instance_valid(me):
			Input.action_press("jump") # one jump every few seconds
			await get_tree().create_timer(0.2).timeout
			Input.action_release("jump")
	leave()
	get_tree().quit()


## Is that player in the same world as this game? (Unknown yet: assume so.)
func same_world(id: int) -> bool:
	return int(_world_of.get(id, Worlds.index_of(Worlds.current_id()))) == Worlds.index_of(Worlds.current_id())


## Name of the world another player is in.
func world_title_of(id: int) -> String:
	var i := int(_world_of.get(id, -1))
	return Worlds.title_of(Worlds.ORDER[i]) if i >= 0 and i < Worlds.ORDER.size() else "?"
