extends SceneTree
## Prints the node tree, skeleton bones and animations of an imported scene.
## Usage: godot --headless --path . -s res://tools/inspect_glb.gd -- res://path/to/file.glb

func _initialize() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var root: Node = (load(path) as PackedScene).instantiate()
	_print_tree(root, 0)
	for sk in root.find_children("*", "Skeleton3D", true, false):
		var s := sk as Skeleton3D
		var names := PackedStringArray()
		for i in s.get_bone_count():
			names.append(s.get_bone_name(i))
		print("BONES(%d): %s" % [s.get_bone_count(), ", ".join(names)])
		var feet := []
		for b in ["foot_l", "ball_l", "head", "pelvis", "Head", "Hips"]:
			var i := s.find_bone(b)
			if i >= 0:
				feet.append("%s y=%.3f" % [b, s.get_bone_global_rest(i).origin.y])
		print("REST: ", feet)
	for ap in root.find_children("*", "AnimationPlayer", true, false):
		var p := ap as AnimationPlayer
		var list := PackedStringArray()
		for n in p.get_animation_list():
			list.append("%s(%.2fs)" % [n, p.get_animation(n).length])
		print("ANIMS(%d): %s" % [list.size(), ", ".join(list)])
	quit()


func _print_tree(n: Node, depth: int) -> void:
	if depth > 4:
		return
	var extra := ""
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		extra = " aabb=%s surfaces=%d" % [mi.get_aabb(), mi.mesh.get_surface_count()]
	print("  ".repeat(depth), n.name, " <", n.get_class(), ">", extra)
	for c in n.get_children():
		if not (c is AnimationPlayer and depth > 0 and false):
			_print_tree(c, depth + 1)
