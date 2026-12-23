## The way into the mountain under the tower (StoneTower.way): a fortified
## gate at the mountain's foot, facing the field, then a tunnel: a gallery
## straight into the mountain, rising gently, and stairs winding round the
## tower's axis up to the slot in the hall's floor. A child of the tower,
## built in its space; cuts the mountain open where the gate goes in.
class_name TowerTunnel
extends Node3D

const WAY := preload("res://shared/tower/tower_way.gd")
const HALF_W := 2.5 ## half the tunnel's width
const WALL_H := 3.0 ## walls, then a round vault
const GALLERY_GRADE := 0.1
const SPIRAL_GRADE := 0.3
const FILLET := 12.0 ## the bend from the gallery into the spiral
const TORCH_EVERY := 24.0
const COVER := 10.0 ## rock over the vault, at least, where the gallery may rise

var tower: StoneTower
var horizon: Horizon
var _pts: Array[Vector3] = [] ## floor points along the way (tower space)
var _ts: Array[Vector3] = [] ## horizontal direction there
var _spiral: Dictionary
var _gate: Transform3D ## at the gate's threshold, +Z out toward the field
var _gate_depth := 16.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 2024
	var field := WAY.angle_of(to_local(Vector3(0.0, global_position.y, 0.0)))
	var out := WAY.dir(field)
	var d_foot := _find_foot(out)
	var y_gate := _h(out * d_foot) + 0.3
	_gate = Transform3D(Basis(out.cross(Vector3.UP).normalized() * -1.0, Vector3.UP, out), out * d_foot + Vector3.UP * y_gate)
	_gate_depth = _passage_depth()
	_plan(out, field, d_foot - _gate_depth, y_gate)
	_build_tunnel()
	_build_gate()
	_cut()


## Height of the country (hills, mountain) at a point in tower space.
func _h(p: Vector3) -> float:
	var w := global_transform * Vector3(p.x, 0.0, p.z)
	return horizon.ground_height(w.x, w.z) - global_position.y


## How far out toward the field the mountain's foot is: where it levels off.
func _find_foot(out: Vector3) -> float:
	var top: float = tower.hall().floor
	var d := 150.0
	while d < 3000.0:
		var h0 := _h(out * d)
		if h0 < top - 250.0 and h0 - _h(out * (d + 30.0)) < 4.0:
			print("[tunnel] mountain foot %.0f m out, %.0f m below the hall" % [d, top - h0])
			return d
		d += 5.0
	push_warning("[tunnel] no foot found")
	return 900.0


## How deep the gatehouse must reach in: past where the slope rises over the
## passage, plus room behind.
func _passage_depth() -> float:
	var top := _gate.origin.y + WALL_H + HALF_W + 0.8
	var last := 0.0
	var z := 0.0
	while z < 80.0:
		var p := _gate * Vector3(0.0, 0.0, -z)
		if _h(p) < top:
			last = z
		z += 2.0
	return clampf(last + 10.0, 16.0, 60.0)


## The way's floor: the gallery from behind the gatehouse inward, a bend,
## then the spiral round the axis up to the hall's slot.
func _plan(out: Vector3, field: float, d_start: float, y0: float) -> void:
	var r: float = tower.way_tunnel_r
	var t := WAY.dir(field + PI / 2.0) # the spiral turns this way at the start
	var along := sqrt((r + FILLET) * (r + FILLET) - FILLET * FILLET)
	var lp := out * along # where the gallery meets the bend
	var cf := lp + t * FILLET # the bend's centre
	var cp := cf * r / (r + FILLET) # where the bend meets the spiral
	var p := out * d_start
	var step := 2.0
	while p.distance_to(lp) > step:
		_pts.append(p)
		_ts.append(-out)
		p += -out * step
	var v0 := lp - cf
	var v1 := cp - cf
	var ang := v0.signed_angle_to(v1, Vector3.UP)
	var n := maxi(2, int(ceil(absf(ang) * FILLET / step)))
	for i in n:
		var v := v0.rotated(Vector3.UP, ang * i / n)
		_pts.append(cf + v)
		_ts.append(Vector3.UP.cross(v).normalized() * signf(ang))
	# its floor rises at most GALLERY_GRADE, and only as far as leaves COVER
	# over the vault all the way on (the country dips into valleys)
	var cap := PackedFloat32Array()
	cap.resize(_pts.size())
	var lowest := INF
	for i in range(_pts.size() - 1, -1, -1):
		lowest = minf(lowest, _h(_pts[i]) - WALL_H - HALF_W - COVER)
		cap[i] = lowest
	var y := y0
	for i in _pts.size():
		if i > 0:
			var run := Vector2(_pts[i].x - _pts[i - 1].x, _pts[i].z - _pts[i - 1].z).length()
			y = clampf(cap[i], y, y + run * GALLERY_GRADE)
		_pts[i].y = y
	# the spiral: as many turns as make it about SPIRAL_GRADE steep
	var slot := tower.hall_slot()
	var a0 := WAY.angle_of(cp)
	var y1: float = slot.end.y
	var a1: float = slot.a
	while a1 < a0:
		a1 += TAU
	var best := a1
	while a1 < a0 + 40.0:
		var g := (y1 - y) / (r * (a1 - a0))
		if g <= SPIRAL_GRADE + 0.06: # rather steep than flat: flat, the hall's floor hangs too low over its end
			best = a1
			break
		a1 += TAU
	# room for your head where the way comes out from under the hall's floor (1.02 m thick)
	var room: float = slot.length * (y1 - y) / (r * (best - a0)) - 1.02
	if room < 2.0:
		push_warning("[tunnel] only %.2f m of headroom under the hall's floor" % room)
	print("[tunnel] %.2f m of headroom under the hall's floor" % room)
	_spiral = {"a0": a0, "y0": y, "a1": best, "y1": y1, "r": r}
	print("[tunnel] gallery %.0f m, spiral %.1f turns at %.2f, %.0f m up" % [d_start - along,
		(best - a0) / TAU, (y1 - y) / (r * (best - a0)), y1 - y0])
	var b := a0
	while b < best:
		_pts.append(WAY.dir(b) * r + Vector3.UP * lerpf(y, y1, (b - a0) / (best - a0)))
		_ts.append(WAY.dir(b + PI / 2.0))
		b += step / r
	_pts.append(WAY.dir(best) * r + Vector3.UP * y1)
	_ts.append(WAY.dir(best + PI / 2.0))


## The tunnel's walls and vault along the way, the gallery's floor, the
## spiral's steps; torches; all of it solid. Under the hall the vault is
## flattened under its floor, and in the slot the tunnel is open above.
func _build_tunnel() -> void:
	var slot := tower.hall_slot()
	var ceiling: float = tower.hall().floor - 1.02
	var end: Vector3 = _pts.back()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var floor_st := SurfaceTool.new()
	floor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var prof: Array[Vector2] = [Vector2(-HALF_W, -0.4), Vector2(-HALF_W, WALL_H)]
	for i in range(1, 12):
		var a := PI * (1.0 - i / 12.0)
		prof.append(Vector2(cos(a) * HALF_W, WALL_H + sin(a) * HALF_W))
	prof.append(Vector2(HALF_W, WALL_H))
	prof.append(Vector2(HALF_W, -0.4))
	var spiral_from := _pts.size() # first point on the spiral
	for i in _pts.size():
		if _pts[i].distance_to(WAY.dir(_spiral.a0) * _spiral.r + Vector3.UP * _spiral.y0) < 0.01:
			spiral_from = i
			break
	var ring := func(i: int) -> Array:
		var p := _pts[i]
		var right := _ts[i].cross(Vector3.UP).normalized()
		var in_slot: bool = p.distance_to(end) < slot.length
		var pts: Array[Vector3] = []
		for q in prof:
			var y := minf(p.y + q.y, ceiling)
			if in_slot and q.y > WALL_H - 0.01:
				y = maxf(p.y - 0.4, ceiling)
			pts.append(p + right * q.x + Vector3.UP * (y - p.y))
		return [pts, in_slot, right]
	var prev: Array = ring.call(0)
	var walked := 0.0
	var side := 1.0
	for i in range(1, _pts.size()):
		var cur: Array = ring.call(i)
		var a: Array[Vector3] = prev[0]
		var b: Array[Vector3] = cur[0]
		var open: bool = prev[1] or cur[1]
		for k in prof.size() - 1:
			if open and prof[k].y > WALL_H - 0.01 and prof[k + 1].y > WALL_H - 0.01:
				continue # the slot: nothing over you
			var mid := (prof[k] + prof[k + 1]) * 0.5
			var inward := (Vector2(0.0, minf(mid.y, WALL_H)) - mid).normalized()
			var r: Vector3 = cur[2]
			var nrm := (r * inward.x + Vector3.UP * inward.y).normalized()
			st.set_color(Color(_rng.randf(), 0.0, 0.0))
			tower._quad(st, a[k], a[k + 1], b[k + 1], b[k], nrm)
			faces.append_array([a[k], a[k + 1], b[k + 1], a[k], b[k + 1], b[k]])
		if i <= spiral_from: # the gallery's floor (the spiral has steps)
			var r0: Vector3 = prev[2]
			var r1: Vector3 = cur[2]
			var f := [_pts[i - 1] - r0 * HALF_W, _pts[i - 1] + r0 * HALF_W, _pts[i] + r1 * HALF_W, _pts[i] - r1 * HALF_W]
			floor_st.set_color(Color(_rng.randf(), 0.0, 0.0))
			tower._quad(floor_st, f[0], f[1], f[2], f[3], Vector3.UP)
			faces.append_array([f[0], f[1], f[2], f[0], f[2], f[3]])
		walked += _pts[i].distance_to(_pts[i - 1])
		if walked > TORCH_EVERY and not cur[1]:
			walked = 0.0
			side = -side
			var rr: Vector3 = cur[2]
			tower._sconce(_pts[i] + rr * side * (HALF_W - 0.05) + Vector3.UP * 2.3, -rr * side, 0.8)
		prev = cur
	var steps := SurfaceTool.new()
	steps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = _spiral.r
	faces.append_array(WAY.spiral(tower, steps, Vector3.ZERO, r - HALF_W, r + HALF_W, _spiral.a0, _spiral.y0,
		_spiral.a1, _spiral.y1, _rng))
	var vault := tower._mesh(st.commit(), tower._rock(0.55, 0.35), Vector3.ZERO, self)
	vault.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED # the moon stays out
	tower._mesh(floor_st.commit(), tower._rock(0.5, 0.9, 0.7), Vector3.ZERO, self)
	tower._mesh(steps.commit(), tower._rock(0.6, 0.5), Vector3.ZERO, self)
	var body := StaticBody3D.new()
	body.name = "Tunnel"
	add_child(body)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)


## The gatehouse: a block of stone with the arched way in, crenellated, two
## round towers with slate cones, walls running off along the slope, a
## paved apron in front, torches.
func _build_gate() -> void:
	var g := _gate
	var gx := g.basis.x
	var gz := g.basis.z
	var o := g.origin
	var d := _gate_depth
	var width := 26.0
	var height := 15.0
	var body := StaticBody3D.new()
	body.name = "Gate"
	add_child(body)
	var stone := tower.outer_rock(0.85, 0.9)
	# the block, the way through it shaped like the tunnel
	var parts := [WAY.box(Vector3(width, height + 4.0, d), o + Vector3.UP * (height * 0.5 - 2.0) - gz * d * 0.5, -gz, false)]
	parts.append_array(WAY.arch_hole(HALF_W * 2.0, WALL_H, d + 2.0, o - gz * d * 0.5, gz))
	_bake(body, parts, stone)
	# the apron out in front
	_bake(body, [WAY.box(Vector3(width + 8.0, 16.0, 14.0), o + Vector3.UP * -8.0 + gz * 7.0, -gz, false)],
		tower._rock(0.55, 1.2, 0.7))
	var stones := SurfaceTool.new()
	stones.begin(Mesh.PRIMITIVE_TRIANGLES)
	# an arch of wedge stones round the way in, a cornice and merlons on top
	var arch: ArrayMesh = tower._arch_mesh(HALF_W + 0.05, 1.0, 1.4, 17, _rng)
	var ai := tower._mesh(arch, stone, Vector3.ZERO, self)
	ai.transform = Transform3D(g.basis, o + Vector3.UP * WALL_H + gz * 0.3)
	var top := o + Vector3.UP * height
	tower._ashlar(stones, top + gz * 0.4 - gx * width * 0.5, top + gz * 0.4 + gx * width * 0.5, 0.0, 0.5, 1.6,
		Vector2(0.8, 1.6), _rng)
	var count := 9
	for i in count:
		var x := (i - (count - 1) * 0.5) * width / count
		tower._stone(stones, top + gz * 0.2 + gx * x + Vector3.UP * 1.25, gx, Vector3(1.6, 1.5, 1.0), _rng)
	# two round towers
	var slate := StandardMaterial3D.new()
	slate.albedo_color = Color(0.12, 0.13, 0.16)
	slate.roughness = 0.65
	for s in [-1.0, 1.0]:
		var c: Vector3 = o + gx * s * (width * 0.5 + 3.0) - gz * 2.0
		c.y = 0.0 # heights below are absolute
		var foot := minf(_h(c), o.y) - 4.0
		var t_top := o.y + height + 6.0
		_cyl_mesh(4.5, 5.0, t_top - foot, c + Vector3.UP * (t_top + foot) * 0.5, stone)
		_cyl_mesh(5.1, 4.5, 0.8, c + Vector3.UP * (t_top + 0.4), tower.outer_rock(0.85, 1.3))
		for j in 6:
			var b := TAU * (j * 2 + 0.5) / 12.0
			tower._stone(stones, c + WAY.dir(b) * 4.6 + Vector3.UP * (t_top + 1.5), Vector3(cos(b), 0.0, sin(b)),
				Vector3(2.2, 1.4, 0.9), _rng)
		_cyl_mesh(0.05, 5.4, 6.0, c + Vector3.UP * (t_top + 4.2), slate)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 4.8
		cyl.height = t_top - foot
		cs.shape = cyl
		cs.position = c + Vector3.UP * (t_top + foot) * 0.5
		body.add_child(cs)
		tower._sconce(c + gz * 4.6 + Vector3.UP * (o.y + 3.6), gz, 1.6)
		# a wall running off along the slope, crenellated
		var seg := 4.0
		for k in 7:
			var a: Vector3 = c + gx * s * (4.0 + seg * k)
			var b: Vector3 = a + gx * s * seg
			var m: Vector3 = (a + b) * 0.5 # (y 0: heights below are absolute)
			var gy := _h(m)
			var w_foot := gy - 3.0
			var w_top := gy + 7.0
			var wc: Vector3 = m + Vector3.UP * (w_top + w_foot) * 0.5
			tower._stone(stones, wc, gx, Vector3(seg + 0.05, w_top - w_foot, 2.0), _rng)
			if k % 2 == 0:
				tower._stone(stones, m + Vector3.UP * (w_top + 0.75), gx, Vector3(1.8, 1.5, 2.0), _rng)
			var wcs := CollisionShape3D.new()
			var wb := BoxShape3D.new()
			wb.size = Vector3(seg, w_top - w_foot, 2.0)
			wcs.shape = wb
			wcs.transform = Transform3D(g.basis, Vector3(wc.x, wc.y, wc.z))
			body.add_child(wcs)
	tower._mesh(stones.commit(), stone, Vector3.ZERO, self)
	# torches either side of the way in
	for s in [-1.0, 1.0]:
		tower._sconce(o + gx * s * (HALF_W + 1.6) + gz * 0.35 + Vector3.UP * 3.4, gz, 1.6)


func _cyl_mesh(top: float, bot: float, h: float, pos: Vector3, mat: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bot
	c.height = h
	c.radial_segments = 32
	c.rings = 1
	tower._mesh(c, mat, pos, self)


func _bake(body: StaticBody3D, parts: Array, mat: Material) -> void:
	var res := WAY.bake(parts)
	tower._mesh(res[0], mat, Vector3.ZERO, self)
	var cs := CollisionShape3D.new()
	cs.shape = res[1]
	body.add_child(cs)


## Opens the mountain where the passage goes through its slope, and under
## the hall where the stairs come up.
func _cut() -> void:
	var holes := []
	var z := -14.0 # the apron, the way through the gatehouse
	while z < _gate_depth + 2.0:
		holes.append(_hole(_gate * Vector3(0.0, 0.0, -z), 6.0, 2.0 if z < 0.0 else WALL_H + HALF_W + 0.5))
		z += 2.0
	# all along the tunnel, every layer of the country that runs through it
	# (the hills go on hidden under the mountain)
	var least := INF
	var least_gallery := INF
	for p in _pts:
		least = minf(least, _h(p) - p.y - WALL_H - HALF_W)
		if p.y <= _spiral.y0:
			least_gallery = minf(least_gallery, _h(p) - p.y - WALL_H - HALF_W)
		holes.append(_hole(p, HALF_W + 2.5, WALL_H + HALF_W + 0.5))
	print("[tunnel] least rock over the vault %.1f m (where it comes up under the hall: open), over the gallery %.1f m" % [least, least_gallery])
	horizon.cut_holes(holes)


## A hole round p (tower space) for Horizon.cut_holes, from 1.5 m under
## the floor up to `up` over it.
func _hole(p: Vector3, r: float, up: float) -> Array:
	var w := horizon.to_local(global_transform * p)
	return [w.x, w.z, r, w.y - 1.5, w.y + up]


## The way from in front of the gate to the hall's slot (world), to walk.
func way_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	var o := _gate.origin
	var gz := _gate.basis.z
	var n := 12
	for i in n + 1: # from the apron through the gatehouse
		out.append(to_global(o + gz * (10.0 - (10.0 + _gate_depth) * i / n)))
	for p in _pts:
		out.append(to_global(p))
	return out
