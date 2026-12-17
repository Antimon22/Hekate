extends Node
## --dovetest: they circle and land; a crow comes near and all flee far away;
## it leaves and they come back.

func _ready() -> void:
	var doves := get_parent().get_node("Doves")
	Engine.time_scale = 4.0
	await _wait(45.0)
	_say(doves, "calm")
	var sat: int = doves.doves.filter(func(d: Object) -> bool: return d.state == 2).size()
	var crow := Node3D.new()
	get_parent().add_child(crow)
	crow.add_to_group("crow_visitors")
	crow.global_position = doves.ring(3.5, 30.0)
	await _wait(14.0)
	_say(doves, "crow there")
	var nearest := INF
	for d: Object in doves.doves:
		nearest = minf(nearest, doves.ring_distance(d.node.position))
	crow.queue_free()
	await _wait(60.0)
	_say(doves, "crow gone")
	var back: int = doves.doves.filter(func(d: Object) -> bool: return doves.ring_distance(d.node.position) < 45.0).size()
	print("[dovetest] %s" % ("ok" if sat > 2 and nearest > 70.0 and back > 50 else "FAILED: %d sat, nearest %.0f m, %d back" % [sat, nearest, back]))
	get_tree().quit()


func _say(doves: Node, what: String) -> void:
	var n := [0, 0, 0, 0]
	var sum := 0.0
	for d: Object in doves.doves:
		n[d.state] += 1
		sum += doves.ring_distance(d.node.position)
	print("[dovetest] %s: %d fly, %d land, %d sit, %d away, %.0f m from the ring" % [what, n[0], n[1], n[2], n[3], sum / doves.doves.size()])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
