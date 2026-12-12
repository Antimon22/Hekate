class_name CharacterAnimator
extends AnimationTree
## Drives the character from the player's movement using the Quaternius
## Universal Animation Library clips (CC0, art/animations/ual).
##
## Tree:  loco (Idle/Walk/Jog/Sprint by ground speed) -> loco_scale (foot-sync)
##        -> crouch_blend (with crouch Idle/Fwd -> crouch_scale)
##        -> air_blend (with Jump air loop) -> land (one-shot Jump_Land) -> output

## Clip names in the library, and the ground speed each was animated at
## (measured from the root-motion version: tools/measure_anims.gd).
const IDLE := "Idle"
const WALK := "Walk"
const JOG := "Jog_Fwd"
const SPRINT := "Sprint"
const AIR := "Jump"
const LAND := "Jump_Land"
const CROUCH_IDLE := "Crouch_Idle"
const CROUCH_FWD := "Crouch_Fwd"
const CROUCH_SPEED := 0.75
const WALK_SPEED := 0.97
const JOG_SPEED := 5.36
const SPRINT_SPEED := 8.25
const LOOPING := [IDLE, WALK, JOG, SPRINT, AIR, CROUCH_IDLE, CROUCH_FWD]

@export var land_min_impact := 4.0 ## m/s of fall speed before the landing clip plays
@export var land_max_ground_speed := 2.0 ## don't interrupt running with a landing

var player: Player
var _air := 0.0
var _crouch := 0.0
var _speed := 0.0


func _ready() -> void:
	player = owner as Player
	var ap := get_node(anim_player) as AnimationPlayer
	for name in LOOPING:
		if ap.has_animation(name):
			ap.get_animation(name).loop_mode = Animation.LOOP_LINEAR

	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = SPRINT_SPEED
	loco.sync = true
	loco.add_blend_point(_clip(IDLE), 0.0, -1, &"idle")
	loco.add_blend_point(_clip(WALK), WALK_SPEED, -1, &"walk")
	loco.add_blend_point(_clip(JOG), JOG_SPEED, -1, &"jog")
	loco.add_blend_point(_clip(SPRINT), SPRINT_SPEED, -1, &"sprint")

	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.min_space = 0.0
	crouch.max_space = CROUCH_SPEED
	crouch.sync = true
	crouch.add_blend_point(_clip(CROUCH_IDLE), 0.0, -1, &"crouch_idle")
	crouch.add_blend_point(_clip(CROUCH_FWD), CROUCH_SPEED, -1, &"crouch_fwd")

	var land := AnimationNodeOneShot.new()
	land.fadein_time = 0.06
	land.fadeout_time = 0.3

	var tree := AnimationNodeBlendTree.new()
	tree.add_node("loco", loco, Vector2(0, 0))
	tree.add_node("loco_scale", AnimationNodeTimeScale.new(), Vector2(200, 0))
	tree.add_node("crouch", crouch, Vector2(0, 120))
	tree.add_node("crouch_scale", AnimationNodeTimeScale.new(), Vector2(200, 120))
	tree.add_node("crouch_blend", AnimationNodeBlend2.new(), Vector2(300, 40))
	tree.add_node("air", _clip(AIR), Vector2(200, 160))
	tree.add_node("air_blend", AnimationNodeBlend2.new(), Vector2(400, 60))
	tree.add_node("land_clip", _clip(LAND), Vector2(400, 220))
	tree.add_node("land", land, Vector2(600, 100))
	tree.connect_node("loco_scale", 0, "loco")
	tree.connect_node("crouch_scale", 0, "crouch")
	tree.connect_node("crouch_blend", 0, "loco_scale")
	tree.connect_node("crouch_blend", 1, "crouch_scale")
	tree.connect_node("air_blend", 0, "crouch_blend")
	tree.connect_node("air_blend", 1, "air")
	tree.connect_node("land", 0, "air_blend")
	tree.connect_node("land", 1, "land_clip")
	tree.connect_node("output", 0, "land")
	tree_root = tree
	active = true

	player.landed.connect(_on_landed)


func _clip(name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = name
	return n


func _process(delta: float) -> void:
	if player == null:
		return
	var v := player.velocity
	var target_speed := Vector2(v.x, v.z).length()
	_speed = lerpf(_speed, target_speed, 1.0 - exp(-12.0 * delta))
	var in_air := 0.0 if player.is_on_floor() else 1.0
	_air = move_toward(_air, in_air, delta * (7.0 if in_air > _air else 12.0))

	set("parameters/loco/blend_position", minf(_speed, SPRINT_SPEED))
	# Foot sync: inside the clip range the blend already matches; beyond it, speed up playback.
	set("parameters/loco_scale/scale", maxf(1.0, _speed / SPRINT_SPEED))
	set("parameters/air_blend/blend_amount", _air)

	_crouch = move_toward(_crouch, 1.0 if player.is_crouching else 0.0, delta * 6.0)
	set("parameters/crouch_blend/blend_amount", smoothstep(0.0, 1.0, _crouch))
	set("parameters/crouch/blend_position", minf(_speed, CROUCH_SPEED))
	set("parameters/crouch_scale/scale", maxf(1.0, _speed / CROUCH_SPEED))

	# Cancel a landing clip as soon as the player moves off.
	if target_speed > land_max_ground_speed and get("parameters/land/active"):
		set("parameters/land/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


func _on_landed(impact_speed: float) -> void:
	var hv := Vector2(player.velocity.x, player.velocity.z).length()
	if impact_speed >= land_min_impact and hv < land_max_ground_speed:
		set("parameters/land/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
