extends SceneTree
## Measures natural ground speed of root-motion clips and the pelvis height profile of jump clips.
## Usage: godot --headless --path . -s res://tools/measure_anims.gd -- <rm.glb> <inplace.glb>

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var rm: Node = (load(args[0]) as PackedScene).instantiate()
	var ip: Node = (load(args[1]) as PackedScene).instantiate()
	var ap_rm := rm.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var ap_ip := ip.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer

	for n in ["Walk", "Jog_Fwd", "Sprint", "Crouch_Fwd"]:
		var a := ap_rm.get_animation(n)
		var t := a.find_track(NodePath("Armature/Skeleton3D:root"), Animation.TYPE_POSITION_3D)
		if t < 0:
			print(n, ": no root track; tracks=", a.get_track_count())
			continue
		var p0: Vector3 = a.track_get_key_value(t, 0)
		var p1: Vector3 = a.track_get_key_value(t, a.track_get_key_count(t) - 1)
		var d := p1 - p0
		print("SPEED %s: %.2f m/s  (moved %s over %.2fs)" % [n, Vector2(d.x, d.z).length() / a.length, d, a.length])

	for n in ["Jump_Start", "Jump", "Jump_Land", "Roll"]:
		var a := ap_ip.get_animation(n)
		var t := a.find_track(NodePath("Armature/Skeleton3D:pelvis"), Animation.TYPE_POSITION_3D)
		var line := PackedStringArray()
		var steps := 12
		for i in steps + 1:
			var time := a.length * i / steps
			line.append("%.2f" % (a.position_track_interpolate(t, time).y if t >= 0 else -1.0))
		print("PELVIS-Y %s (%.2fs): %s" % [n, a.length, " ".join(line)])
	rm.free()
	ip.free()
	quit()
