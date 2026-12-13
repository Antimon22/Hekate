class_name CrowPerches
## Shadow's rock outcrops as perches for the crows (CrowFlock.perches): each
## rock top found by casting down onto the rock's collision, with a few
## fairly level spots on it to walk and hop between. Only rocks big and high
## enough to stand above the 1.6 m grass.

const MIN_ROCK_RADIUS := 1.7
const MIN_ABOVE_GROUND := 0.9 ## rock top over the terrain, to clear the grass


static func find(space: PhysicsDirectSpaceState3D, rocks: RockField, terrain: Terrain, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r in rocks.rocks:
		var radius: float = r.radius
		if radius < MIN_ROCK_RADIUS:
			continue
		var c: Vector3 = r.pos
		var top := _cast(space, terrain, c)
		if top.y - terrain.get_height(c.x, c.z) < MIN_ABOVE_GROUND:
			continue
		var spots := PackedVector3Array([top])
		for k in 8:
			var a := k * TAU / 8.0 + rng.randf() * 0.4
			var q := c + Vector3(cos(a), 0.0, sin(a)) * radius * rng.randf_range(0.15, 0.4)
			var s := _cast(space, terrain, q)
			# Only fairly level spots near the summit.
			if absf(s.y - top.y) < radius * 0.18 and s.y - terrain.get_height(q.x, q.z) > MIN_ABOVE_GROUND:
				spots.append(s)
		if spots.size() >= 3:
			out.append({"center": top, "spots": spots, "radius": radius})
	return out


static func _cast(space: PhysicsDirectSpaceState3D, terrain: Terrain, at: Vector3) -> Vector3:
	var from := Vector3(at.x, terrain.get_height(at.x, at.z) + 30.0, at.z)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 60.0)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return Vector3(at.x, terrain.get_height(at.x, at.z), at.z)
	return hit.position
