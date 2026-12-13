class_name CrowForm
extends Node
## Key 1: the player comes apart into crows (CrowFlock.escort_count real ones,
## plus CrowFlock.sky_birds drawn on the GPU) that burst out of the body and
## wheel around you as you fly on as a bird (BirdCam). Again: back in the
## player (it reappears), and the crows scatter to perches or fly off.
##
## Belongs to the character, not to a world: the Player adds it, so it works
## in every world. The flock and the bird go into the world itself (not under
## the player, who is hidden while you fly) and ask the world what they need
## through optional hooks (see CrowFlock): crow_ground, crow_area,
## crow_can_perch, crow_perch_areas, crow_perches, crow_grass_height. A world
## can also hear about it: crow_form_changed(flying: bool) (Shadow turns off
## its grass shadows) and use the flock for its own crows: crow_flock_ready(flock).
## Co-op: other players' birds (Net routes "bird" events and bird positions here).

## How many crows circle another player who flies as a bird.
@export var remote_bird_crows := 40

var player: Player
var flock: CrowFlock
var bird: BirdCam
var _remote_birds := {} # peer id -> {"proxy": RemoteBird, "crows": Array[Crow]}


func _ready() -> void:
	player = get_parent() as Player
	flock = CrowFlock.new()
	flock.name = "Crows"
	bird = BirdCam.new()
	bird.name = "BirdCam"
	bird.flock = flock
	bird.landed.connect(func(at: Vector3) -> void: flock.land_escort(at, bird))
	bird.took_off.connect(func() -> void: flock.lift_escort(bird))
	# Into the world itself: the player's parent is busy adding its children now.
	_world().add_child.call_deferred(flock)
	_world().add_child.call_deferred(bird)
	if _world().has_method("crow_flock_ready"):
		_world().crow_flock_ready.call_deferred(flock)
	# A profile without the crow form: back on foot first.
	Profiles.changed.connect(_on_profile)
	Net.peer_left.connect(_drop_remote_bird)
	if " --crowform=" in " " + " ".join(OS.get_cmdline_user_args()):
		add_child(preload("res://player/crow_form/crow_form_tests.gd").new())


func _exit_tree() -> void:
	if Net.local_bird == bird:
		Net.local_bird = null


func _on_profile(p) -> void:
	if bird.active and not p.can_bird:
		toggle()


## The world the player is in: the scene it was placed in (a world may carry
## the player on something that moves, like Highsea's boat; the crows must not).
func _world() -> Node:
	return player.owner if player.owner else player.get_parent()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("bird"):
		toggle()
		get_viewport().set_input_as_handled()


func is_flying() -> bool:
	return bird != null and bird.active


## Key 1: into the crow form, or back into the player.
func toggle() -> void:
	if not bird.is_inside_tree():
		return
	if not bird.active and not Profiles.profile().can_bird:
		Profiles.show_toast("%s kann sich nicht verwandeln" % Profiles.profile().title)
		return
	Net.send_event("bird", [not bird.active])
	Net.local_bird = null if bird.active else bird
	if bird.active:
		bird.exit()
		flock.release_escort()
		_set_player_active(true)
		player.visible = true # body and first-person hands, shadows too
		player.rig.cam.make_current()
	else:
		flock.home = player.global_position
		_set_player_active(false)
		bird.enter(player.rig.cam)
		player.visible = false # nothing of the player stays: no body, no hands, no shadow
		flock.spawn_escort(bird, -1, player.global_position)
	if _world().has_method("crow_form_changed"):
		_world().crow_form_changed(bird.active)


## The player stands still (and ignores the keys) while you fly.
func _set_player_active(on: bool) -> void:
	if not on:
		player.velocity = Vector3.ZERO
		player.is_sprinting = false
	player.set_physics_process(on)
	player.rig.set_process(on)
	player.rig.set_process_unhandled_input(on)


# ------------------------------------------------------------------ co-op ----

## Stand-in for another player's BirdCam: the crows circle it (Crow.escort
## reads its position and velocity), and it follows the positions that
## player's game sends, carried forward a little like a puppet.
class RemoteBird extends Node3D:
	var velocity := Vector3.ZERO
	var eye_height := 0.3
	var _net_pos := Vector3.ZERO
	var _age := 0.0

	func receive(pos: Vector3, vel: Vector3) -> void:
		_net_pos = pos
		velocity = vel
		_age = 0.0

	func _process(delta: float) -> void:
		_age += delta
		var ahead := _net_pos + velocity * minf(_age, 0.15)
		global_position = global_position.lerp(ahead, 1.0 - exp(-10.0 * delta))


## Another player turned into crows (on) or back (off). From Net.
func net_bird_event(from_id: int, on: bool) -> void:
	if on:
		var pup := Net.get_puppet(from_id)
		var at := pup.global_position if pup else player.global_position
		_remote_bird(from_id, at + Vector3.UP * 1.4, at)
	else:
		_drop_remote_bird(from_id)


## Where another player's bird is now (about 20 times a second while they fly).
func net_bird(from_id: int, pos: Vector3, vel: Vector3) -> void:
	var rb: Dictionary = _remote_birds.get(from_id, {})
	if rb.is_empty():
		rb = _remote_bird(from_id, pos, null) # joined while they were already flying
	if not rb.is_empty():
		(rb.proxy as RemoteBird).receive(pos, vel)


## Crows burst out of the other player's body (burst_from) or just appear
## around their bird, and circle it until they land as a person again.
func _remote_bird(id: int, at: Vector3, burst_from: Variant) -> Dictionary:
	_drop_remote_bird(id)
	if not flock.is_inside_tree():
		return {}
	var proxy := RemoteBird.new()
	proxy.name = "RemoteBird_%d" % id
	_world().add_child(proxy)
	proxy.global_position = at
	proxy.receive(at, Vector3.ZERO)
	var crows: Array[Crow] = []
	for i in remote_bird_crows:
		var c := Crow.new()
		c.name = "RemoteCrow%d_%d" % [id, i]
		c.flock = flock
		c.perch = -1
		flock.add_child(c, true)
		var p := at + Vector3(randf_range(-3.0, 3.0), randf_range(-1.0, 2.0), randf_range(-3.0, 3.0))
		if burst_from is Vector3:
			p = (burst_from as Vector3) + Vector3(randf_range(-0.2, 0.2), randf_range(0.8, 1.7), randf_range(-0.2, 0.2))
		c.global_position = p
		flock.crows.append(c)
		c.join_escort(proxy, i, remote_bird_crows)
		c.group = -1 # their own orbit round this bird, not our flock's groups
		if burst_from is Vector3:
			var out := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
			c.burst((out + Vector3.UP * randf_range(0.6, 2.2)).normalized() * randf_range(6.0, 15.0))
		crows.append(c)
	var rb := {"proxy": proxy, "crows": crows}
	_remote_birds[id] = rb
	return rb


## They are back on foot (or gone): their crows fly off and the stand-in goes.
func _drop_remote_bird(id: int) -> void:
	var rb: Dictionary = _remote_birds.get(id, {})
	if rb.is_empty():
		return
	for c: Crow in rb.crows:
		if is_instance_valid(c):
			c.release(true)
	if is_instance_valid(rb.proxy):
		(rb.proxy as Node).queue_free()
	_remote_birds.erase(id)


## For Net's test printout: {peer id: {proxy, crows}}.
func remote_birds() -> Dictionary:
	return _remote_birds
