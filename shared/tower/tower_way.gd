## Building blocks for walking through the tower: spiral stairs (stone steps
## over a smooth walkable ramp) and walls, floors and openings cut with CSG
## and baked into a mesh and a collision shape.
extends RefCounted


## Horizontal direction for an angle around a centre (0 = -Z), as the tower's.
static func dir(a: float) -> Vector3:
	return Vector3(sin(a), 0.0, -cos(a))


## The angle of a horizontal offset (the inverse of dir).
static func angle_of(v: Vector3) -> float:
	return atan2(v.x, -v.z)


## A spiral stair round c: from angle a0 at height y0 up to a1 at y1 (radians;
## a1 > a0 climbs turning +a), treads between radii r0 and r1, each about
## step_h high, a soffit thick below them. The stone steps go into st (the
## tower's quads, a tint per step); returns the faces of the smooth ramp
## through the middle of the treads, which is what you walk on.
static func spiral(tower: Node3D, st: SurfaceTool, c: Vector3, r0: float, r1: float, a0: float, y0: float,
		a1: float, y1: float, rng: RandomNumberGenerator, step_h := 0.25, thick := 0.6) -> PackedVector3Array:
	var n := maxi(1, int(ceil((y1 - y0) / step_h)))
	var da := (a1 - a0) / n
	var dh := (y1 - y0) / n
	var faces := PackedVector3Array()
	var ramp := func(b: float) -> float: return y0 + (b - a0) / (a1 - a0) * (y1 - y0)
	var bands := maxi(1, int(ceil((r1 - r0) / 0.5)))
	for i in n:
		var b0 := a0 + da * i
		var b1 := b0 + da
		var yt := y0 + dh * (i + 0.5)
		var i0 := c + dir(b0) * r0
		var o0 := c + dir(b0) * r1
		var i1 := c + dir(b1) * r0
		var o1 := c + dir(b1) * r1
		var up := Vector3.UP
		st.set_color(Color(rng.randf(), 0.0, 0.0))
		var tang := (dir(b0 + PI / 2.0))
		# tread, riser (facing down the stair), soffit, the two ends
		tower._quad(st, i0 + up * yt, o0 + up * yt, o1 + up * yt, i1 + up * yt, Vector3.UP)
		tower._quad(st, i0 + up * (yt - dh), o0 + up * (yt - dh), o0 + up * yt, i0 + up * yt, -tang)
		var s0: float = ramp.call(b0) - thick
		var s1: float = ramp.call(b1) - thick
		var sn := Vector3.DOWN + tang * (dh / (r0 + r1) * 2.0 / absf(da))
		tower._quad(st, i0 + up * s0, o0 + up * s0, o1 + up * s1, i1 + up * s1, sn.normalized())
		tower._quad(st, o0 + up * s0, o1 + up * s1, o1 + up * yt, o0 + up * yt, dir((b0 + b1) * 0.5))
		tower._quad(st, i0 + up * s0, i1 + up * s1, i1 + up * yt, i0 + up * yt, -dir((b0 + b1) * 0.5))
		# the ramp, in narrow rings: a quad across the whole width would tilt
		# half its triangles as steep as by the newel
		var h0: float = ramp.call(b0)
		var h1: float = ramp.call(b1)
		for j in bands:
			var ra := lerpf(r0, r1, float(j) / bands)
			var rb := lerpf(r0, r1, float(j + 1) / bands)
			var p0 := c + dir(b0) * ra + up * h0
			var q0 := c + dir(b0) * rb + up * h0
			var p1 := c + dir(b1) * ra + up * h1
			var q1 := c + dir(b1) * rb + up * h1
			faces.append_array([p0, q0, q1, p0, q1, p1])
	return faces


## Bakes CSG shapes (the first adds, the others carry their own operation)
## into [mesh, collision shape]; nothing stays in the tree.
static func bake(parts: Array) -> Array:
	var root := CSGCombiner3D.new()
	for p in parts:
		root.add_child(p)
	var shape := root.bake_collision_shape() # (bake_static_mesh gives nothing out of the tree)
	root.free()
	# what you see, from the same triangles: they wind as Godot's front faces do
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f: PackedVector3Array = shape.get_faces()
	for t in range(0, f.size(), 3):
		var n := (f[t + 2] - f[t]).cross(f[t + 1] - f[t]).normalized()
		for k in 3:
			st.set_normal(n)
			st.add_vertex(f[t + k])
	return [st.commit(), shape]


static func cyl(r: float, y0: float, y1: float, at := Vector3.ZERO, sides := 96, sub := false) -> CSGCylinder3D:
	var c := CSGCylinder3D.new()
	c.radius = r
	c.height = y1 - y0
	c.sides = sides
	c.position = at + Vector3.UP * (y0 + y1) * 0.5
	if sub:
		c.operation = CSGShape3D.OPERATION_SUBTRACTION
	return c


## A box (size) at pos, turned to face along `facing` (its -Z), subtracting if sub.
static func box(size: Vector3, pos: Vector3, facing := Vector3.FORWARD, sub := true) -> CSGBox3D:
	var b := CSGBox3D.new()
	b.size = size
	b.transform = Transform3D(Basis.looking_at(facing), pos)
	if sub:
		b.operation = CSGShape3D.OPERATION_SUBTRACTION
	return b


## A round-headed opening (to subtract) through a wall: width w, sill at y,
## straight sides h high, a half round on top; `out` = horizontal through it.
static func arch_hole(w: float, h: float, depth: float, pos: Vector3, out: Vector3) -> Array:
	var parts := [box(Vector3(w, h, depth), pos + Vector3.UP * h * 0.5, out)]
	var c := CSGCylinder3D.new()
	c.radius = w * 0.5
	c.height = depth
	c.sides = 24
	c.operation = CSGShape3D.OPERATION_SUBTRACTION
	var o := out.normalized()
	var side := o.cross(Vector3.UP).normalized()
	c.transform = Transform3D(Basis(side, o, side.cross(o)), pos + Vector3.UP * h) # its axis along out
	parts.append(c)
	return parts


## Boxes (to subtract) covering the ring sector a0 .. a1 between radii r0 and
## r1 round c, from y0 to y1.
static func sector_hole(c: Vector3, r0: float, r1: float, a0: float, a1: float, y0: float, y1: float) -> Array:
	var parts := []
	var n := maxi(2, int(ceil((a1 - a0) / deg_to_rad(5.0))))
	var da := (a1 - a0) / n
	for i in n:
		var am := a0 + da * (i + 0.5)
		var len := 2.0 * r1 * tan(da * 0.5) + 0.06
		var mid := (r0 + r1) * 0.5
		var size := Vector3(len, y1 - y0, r1 - r0)
		var pos := c + dir(am) * mid + Vector3.UP * (y0 + y1) * 0.5
		parts.append(box(size, pos, dir(am)))
	return parts
