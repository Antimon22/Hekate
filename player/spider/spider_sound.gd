class_name SpiderSound
extends Node3D
## Everything she sounds like. It only listens to the SpiderForm (state, clip,
## thread), so it works for another player's puppet as well.
## Real recordings, CC0 from freesound.org: player/spider/sounds/LICENSES.md

const DIR := "res://player/spider/sounds/"
const FILES := {step_hard = 16, step_soft = 8, step_thread = 6, jump = 2, land = 2, abdomen = 0, shoot = 3, hit = 2, glue = 2,
	voice_jump = 3, voice_thread = 2, hiss = 3, giggle = 3, click = 3, breath = 1}
const LOUD := {step_hard = -9.0, step_soft = -9.0, step_thread = -17.0, jump = -8.0, land = -3.0, abdomen = -8.0, shoot = -1.0, hit = -1.0, glue = -5.0,
	voice_jump = -5.0, voice_thread = -7.0, hiss = -4.0, giggle = -5.0, click = -8.0, breath = -9.0}
## From the mouth, one at a time: how wide it opens, and for how long.
const VOICE := {voice_jump = [0.6, 0.35], voice_thread = [0.5, 0.35], hiss = [0.95, 0.8], giggle = [0.45, 0.9], click = [0.2, 0.3], breath = [0.25, 0.8]}

var form: SpiderForm
var count := {} ## how often each was played (tests)
var _players := {}
var _u := 0.0
var _clip := ""
var _state := -1
var _crouched := false
var _thread: SpiderThread
var _arrived := false
var _fixed := false
var _quiet := 6.0
var _soft := false
var _soft_t := 0.0


func _ready() -> void:
	process_priority = 10
	for n: String in FILES:
		var r := AudioStreamRandomizer.new()
		r.random_pitch = 1.12 if n.begins_with("step") else 1.05
		r.random_volume_offset_db = 2.5 if n.begins_with("step") else 0.8
		if FILES[n] == 0:
			r.add_stream(-1, load(DIR + n + ".wav"))
		for i: int in FILES[n]:
			r.add_stream(-1, load(DIR + "%s_%d.wav" % [n, i + 1]))
		var p := AudioStreamPlayer3D.new()
		p.stream = r
		p.max_polyphony = 10 if n.begins_with("step") else 2
		p.unit_size = 7.0
		p.max_distance = 60.0
		p.panning_strength = 0.6
		add_child(p)
		p.position = Vector3(0, 1.9, 0.3) if VOICE.has(n) else Vector3(0, 0.3, 0)
		_players[n] = p


func play(n: String, db := 0.0, at := Vector3.INF) -> void:
	var p: AudioStreamPlayer3D = _players[n]
	if VOICE.has(n):
		for m: String in VOICE:
			_players[m].stop()
		_quiet = randf_range(6.0, 13.0)
		form.face.speak(VOICE[n][0], VOICE[n][1])
	if at != Vector3.INF:
		p.top_level = true
		p.global_position = at
	p.volume_db = LOUD[n] + db
	p.play()
	count[n] = count.get(n, 0) + 1


func _physics_process(delta: float) -> void:
	_soft_t -= delta
	if _soft_t <= 0.0:
		_soft_t = 0.3
		_soft = form.on_soft_ground()


func _process(delta: float) -> void:
	if not form.player.visible:
		return
	_states()
	_steps()
	_thread_sounds()
	_now_and_then(delta)


func _states() -> void:
	var z := form.state
	if z != _state:
		match z:
			SpiderForm.State.AIR:
				if _state == SpiderForm.State.CROUCH_JUMP:
					play("jump")
					if randf() < 0.75:
						play("voice_jump")
				elif _state == SpiderForm.State.LEAVING:
					play("jump")
					play("voice_thread")
			SpiderForm.State.LANDING:
				play("land")
			SpiderForm.State.TURNING:
				play("abdomen")
			SpiderForm.State.CLIMBING:
				play("voice_thread")
		_state = z
	if form.player.is_crouching != _crouched:
		_crouched = form.player.is_crouching
		if _crouched:
			play("click", -3.0)


## A sound as each foot comes down (clips.json has the moments, "tritte").
func _steps() -> void:
	var c := form.anim.current_animation
	if c == "" or not form.clips.has(c) or not form.clips[c].has("tritte"):
		_clip = c
		return
	var u := form.anim.current_animation_position / form.anim.current_animation_length
	if c == _clip:
		var d := wrapf(u - _u, -0.5, 0.5)
		var a := _u if d >= 0.0 else u
		var feet: Array = form.clips[c].tritte
		for i in feet.size():
			# Not every one of the eight, or the patter turns into noise.
			if i % 4 == 3 or (c == "rope_walk" and i % 2 == 1) or (c == "run" and i % 4 == 1):
				continue
			if fposmod(float(feet[i]) - a, 1.0) < absf(d):
				if c == "rope_walk":
					play("step_thread")
				else:
					play("step_soft" if _soft else "step_hard", {run = 3.0, walk = 0.0, crouch_walk = -7.0}.get(c, -3.0))
	_clip = c
	_u = u


func _thread_sounds() -> void:
	var f: SpiderThread = form.threads.back() if not form.threads.is_empty() else null
	if f == null:
		_thread = null
		return
	if f != _thread:
		_thread = f
		_arrived = f.arrived
		_fixed = f.fixed
		if not f.arrived:
			play("shoot", 0.0, f.end)
			play("hiss")
	if f.arrived and not _arrived:
		_arrived = true
		play("hit", 0.0, f.target.lerp(global_position, 0.45)) # nearer to her, so far hits are heard too
	if f.fixed and not _fixed:
		_fixed = true
		play("glue", 0.0, f.end)


## Standing about she lets herself be heard: clicks, a giggle, a breath, rarely a hiss.
func _now_and_then(delta: float) -> void:
	if form.state not in [SpiderForm.State.GROUND, SpiderForm.State.THREAD, SpiderForm.State.CLING]:
		return
	_quiet -= delta * (1.0 if _clip in ["idle", "crouch", "rope_idle"] else 0.45)
	if _quiet <= 0.0:
		var w := randf()
		if form.player.is_crouching:
			play("breath" if w < 0.5 else "click", -4.0)
		else:
			play("click" if w < 0.4 else ("giggle" if w < 0.75 else ("breath" if w < 0.9 else "hiss")), -2.0)
