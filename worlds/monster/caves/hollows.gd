extends RefCounted
## The ways into the giant: a passage through a ridge and a cave. Each is a line
## of rings [middle of the floor, radius]; chunk_import.gd takes the skin out
## where they go through it, caves.gd builds the rock around them.

const PASSAGE := [
	[Vector3(-28.35, 47.62, -64.05), 1.55], [Vector3(-27.75, 47.75, -64.75), 1.3], [Vector3(-27.1, 47.92, -65.5), 1.32],
	[Vector3(-26.45, 48.02, -66.25), 1.3], [Vector3(-25.8, 48.08, -67.0), 1.32], [Vector3(-25.2, 48.12, -67.7), 1.3],
	[Vector3(-24.75, 48.15, -68.25), 1.55]]
const CAVE := [
	[Vector3(35.7, 53.92, -66.0), 2.35], [Vector3(35.75, 53.93, -65.2), 1.75], [Vector3(35.85, 53.92, -64.3), 1.5],
	[Vector3(36.1, 53.88, -63.2), 1.4], [Vector3(36.6, 53.8, -62.1), 1.35], [Vector3(37.4, 53.72, -61.2), 1.45],
	[Vector3(38.4, 53.65, -60.5), 2.0], [Vector3(39.5, 53.6, -60.0), 3.0], [Vector3(40.7, 53.58, -59.6), 3.75],
	[Vector3(42.0, 53.57, -59.3), 4.0], [Vector3(43.3, 53.57, -59.1), 3.8], [Vector3(44.5, 53.58, -59.0), 3.1],
	[Vector3(45.4, 53.6, -58.95), 2.0], [Vector3(45.9, 53.7, -58.9), 0.3]]
const HIGH := 1.15 ## how much taller than wide


## The point lies in the open part of one of the hollows.
static func inside(p: Vector3) -> bool:
	for line: Array in [PASSAGE, CAVE.slice(0, 7)]:
		for i in line.size() - 1:
			var a: Vector3 = line[i][0]
			var b: Vector3 = line[i + 1][0]
			if p.distance_squared_to(a) > 16.0:
				continue
			var along := Vector2(b.x - a.x, b.z - a.z)
			var t := Vector2(p.x - a.x, p.z - a.z).dot(along) / along.length_squared()
			if t < 0.0 or t > 1.0:
				continue
			var mid := a.lerp(b, t)
			var r := minf(lerpf(line[i][1], line[i + 1][1], t), 1.45) - 0.22
			var up := p.y - mid.y
			var off := Vector2(p.x - mid.x, p.z - mid.z).length()
			if up < 0.1 or up > r * (0.75 + HIGH):
				continue
			var y := (up - r * 0.75) / HIGH
			if off * off + y * y < r * r:
				return true
	return false
