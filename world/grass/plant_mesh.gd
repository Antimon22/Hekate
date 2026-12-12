class_name PlantMesh
## Procedural meshes for the plant layers. Built in metres at a nominal height H,
## then y is divided by H, so the shader can scale height per plant (y in 0..1).
##
## Vertex COLOR carries data for plants.gdshader:
##   r = part / 8  (0 stem, 1 leaf, 2 petal, 3 flower centre, 4 cattail head,
##                  5 grass seed head, 6 dead thatch)
##   g = per-element random 0..1
##   b = position along the element 0..1 (root..tip, or centre..petal tip)
##   a = 1 for optional parts the shader may hide per plant (cattails)
## UV.x = sway anchor height (0..1): flower heads sway rigidly with the point
##        they hang from instead of being sheared by the height-based bend.

const STEM := 0
const LEAF := 1
const PETAL := 2
const CENTRE := 3
const CATTAIL := 4
const SEED := 5
const THATCH := 6

var _st := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()
var _h := 1.0
var _anchor := -1.0 # metres; < 0 means "use the vertex's own height"


func _init(nominal_height: float, seed_value: int) -> void:
	_h = nominal_height
	_rng.seed = seed_value
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


## Clump of rushes: thin stiff stems, arching strap leaves, optional cattails.
static func rushes(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(2.0, 1234)
	var hi := detail > 0
	var stems := 11 if hi else 5
	for i in stems:
		var a := m._rng.randf() * TAU
		var base := Vector3(cos(a), 0, sin(a)) * m._rng.randf_range(0.0, 0.07)
		var lean := Vector3(cos(a), 0, sin(a)) * m._rng.randf_range(0.04, 0.22)
		var top := base + lean + Vector3(0, 2.0 * m._rng.randf_range(0.6, 0.97), 0)
		m._stem(base, top, 0.018 if hi else 0.03, 4 if hi else 2, hi, STEM, 0.0)
	for i in (5 if hi else 2):
		var a := m._rng.randf() * TAU
		m._leaf(Vector3(cos(a), 0, sin(a)) * 0.03, a, 2.0 * m._rng.randf_range(0.5, 0.75),
			0.045 if hi else 0.07, m._rng.randf_range(0.25, 0.5), 5 if hi else 2)
	for i in 2:
		var a := m._rng.randf() * TAU
		var base := Vector3(cos(a), 0, sin(a)) * 0.03
		var top := base + Vector3(cos(a), 0, sin(a)) * 0.08 + Vector3(0, 2.0 * m._rng.randf_range(0.92, 1.0), 0)
		m._stem(base, top, 0.018 if hi else 0.03, 4 if hi else 2, hi, STEM, 1.0)
		var head_a := base.lerp(top, 0.74)
		var head_b := base.lerp(top, 0.85)
		m._tube(head_a, head_b, 0.02, 6 if hi else 4, CATTAIL, 1.0)
	return m._commit()


## Oxeye daisy: two wiry stems, each with one head of narrow white rays
## drooping slightly around a domed yellow disc.
static func daisy(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(0.95, 311)
	var hi := detail > 0
	var heads := [[Vector3(0.03, 0.95, 0.01), Vector3(0.35, 1, 0.1), 0.043],
		[Vector3(-0.1, 0.8, 0.07), Vector3(-0.45, 1, 0.3), 0.037],
		[Vector3(0.12, 0.72, -0.1), Vector3(0.3, 1, -0.5), 0.04]]
	for hd in heads:
		var top: Vector3 = hd[0]
		m._polystem(m._bow(Vector3.ZERO, top, 0.035, 5 if hi else 2), 0.0075 if hi else 0.014, hi)
		var n := (hd[1] as Vector3).normalized()
		m._rays(top, n, hd[2], 17 if hi else 7, hi)
		m._dome(top, n, hd[2] * 0.34, hd[2] * 0.22, 8 if hi else 4, CENTRE)
	if hi:
		for i in 3:
			m._leaf(Vector3(0, 0.1 + i * 0.16, 0), i * 2.1 + 0.4, 0.08, 0.011, 0.8, 2)
	return m._commit()


## Yarrow: upright stem, feathery leaves, flat-topped cluster of tiny florets.
static func yarrow(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(1.05, 512)
	var hi := detail > 0
	var top := Vector3(0.02, 0.97, -0.01)
	m._polystem(m._bow(Vector3.ZERO, top, 0.025, 5 if hi else 2), 0.008 if hi else 0.016, hi)
	var plane := top + Vector3(0, 0.06, 0)
	if hi:
		for i in 5:
			m._leaf(Vector3(0, 0.08 + i * 0.15, 0), i * 2.4, 0.13, 0.009, 0.55, 2)
		for i in 8:
			var a := TAU * i / 8.0 + m._rng.randf_range(-0.3, 0.3)
			var e := plane + Vector3(cos(a), 0, sin(a)) * m._rng.randf_range(0.01, 0.032) \
				- Vector3(0, m._rng.randf_range(0.005, 0.015), 0)
			m._polystem([top, top.lerp(e, 0.5) + Vector3(0, 0.01, 0), e], 0.0035, false)
		for i in 34:
			var rr := 0.046 * sqrt(m._rng.randf())
			var a := m._rng.randf() * TAU
			var p := plane + Vector3(cos(a) * rr, -0.012 * pow(rr / 0.046, 2.0), sin(a) * rr)
			m._floret(p, Vector3(cos(a) * 0.15, 1, sin(a) * 0.15).normalized(), m._rng.randf_range(0.0065, 0.009), 5)
	else:
		m._dome(plane - Vector3(0, 0.012, 0), Vector3.UP, 0.05, 0.012, 6, PETAL)
	return m._commit()


## Harebell: thin arching stem with nodding violet bells on curved pedicels.
static func harebell(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(0.9, 913)
	var hi := detail > 0
	var top := Vector3(0.09, 0.9, 0.02)
	m._polystem(m._bow(Vector3.ZERO, top, 0.05, 6 if hi else 2), 0.006 if hi else 0.012, hi)
	var tips := [[top, Vector3(1, 0, 0.2)]]
	for b in [[0.62, Vector3(-0.08, 0.72, 0.05)], [0.74, Vector3(0.12, 0.8, -0.09)]]:
		var from := Vector3.ZERO.lerp(top, b[0])
		var to: Vector3 = b[1]
		m._polystem([from, from.lerp(to, 0.5) + Vector3(0, 0.02, 0), to], 0.005 if hi else 0.01, false)
		tips.append([to, Vector3(to.x - from.x, 0, to.z - from.z).normalized()])
	for t in tips:
		var at: Vector3 = t[0]
		var out: Vector3 = t[1]
		var hang := at + out * 0.022 - Vector3(0, 0.016, 0)
		m._polystem([at, at + out * 0.014 + Vector3(0, 0.004, 0), hang], 0.003, false)
		m._bell(hang, (out * 0.35 - Vector3.UP).normalized(), 0.034, 0.016, 8 if hi else 4, hi)
	return m._commit()


## Meadow buttercup: branching stems with small glossy five-petal cups.
static func buttercup(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(0.85, 141)
	var hi := detail > 0
	var top := Vector3(0.0, 0.85, 0.02)
	m._polystem(m._bow(Vector3.ZERO, top, 0.03, 5 if hi else 2), 0.007 if hi else 0.014, hi)
	var ends := [top]
	for b in [[0.5, Vector3(0.13, 0.74, 0.05)], [0.6, Vector3(-0.11, 0.79, -0.06)], [0.45, Vector3(0.04, 0.66, -0.13)]]:
		var from := Vector3.ZERO.lerp(top, b[0])
		m._polystem([from, from.lerp(b[1], 0.5) + Vector3(0, 0.03, 0), b[1]], 0.005 if hi else 0.01, false)
		ends.append(b[1])
	for e: Vector3 in ends:
		var n := Vector3(e.x * 2.0, 1.0, e.z * 2.0).normalized()
		m._cup(e, n, 0.019, 5, hi)
		m._dome(e + n * 0.002, n, 0.0055, 0.004, 5 if hi else 3, CENTRE)
	if hi:
		for i in 3:
			m._leaf(Vector3(0, 0.05 + i * 0.1, 0), i * 2.2, 0.1, 0.03, 0.9, 2)
	return m._commit()


## Flowering meadow grass: a few culms, each ending in a loose, drooping
## panicle of tiny spikelets on thin branches (think Yorkshire fog / bent).
static func panicle_grass(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(1.75, 2207)
	var hi := detail > 0
	for c in (3 if hi else 2):
		var a := m._rng.randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		var base := out * m._rng.randf_range(0.0, 0.04)
		var top := base + out * m._rng.randf_range(0.05, 0.2) + Vector3.UP * 1.75 * m._rng.randf_range(0.78, 1.0)
		m._polystem(m._bow(base, top, 0.04, 4 if hi else 1), 0.0055 if hi else 0.011, hi)
		if hi and c < 2:
			m._leaf(base + Vector3.UP * 0.25, a + 0.6, 0.35, 0.009, 0.6, 3)
		# Panicle axis continues the culm and droops over.
		var dir := ((top - base).normalized() + out * 0.5).normalized()
		var head_len := m._rng.randf_range(0.15, 0.21)
		var mid := top + dir * head_len * 0.5 + Vector3.DOWN * head_len * 0.05
		var tip := top + dir * head_len * 0.85 + Vector3.DOWN * head_len * 0.3
		if not hi:
			m._spindle(top, mid, tip, 0.03, SEED)
			continue
		m._anchor = top.y
		var axis_pts := [top, mid, tip]
		for k in 2:
			m._strip(axis_pts[k], axis_pts[k + 1], 0.003, 0.002, SEED, 0.3 + 0.35 * k)
		# Branches leave the axis at a narrow angle and droop with it, so the
		# head reads as a soft, nodding plume; spikelets crowd their outer half.
		for wv in 6:
			var t := 0.06 + wv * 0.16
			var at: Vector3 = top.lerp(mid, t * 2.0) if t < 0.5 else mid.lerp(tip, (t - 0.5) * 2.0)
			var adir: Vector3 = (mid - top).normalized() if t < 0.5 else (tip - mid).normalized()
			for b in 3:
				var ba := TAU * (b + m._rng.randf() * 0.6) / 3.0
				var radial := Vector3(cos(ba), 0, sin(ba))
				radial = (radial - adir * radial.dot(adir)).normalized()
				var bdir := (adir * 0.85 + radial * 0.45 + Vector3.DOWN * 0.12).normalized()
				var blen := head_len * m._rng.randf_range(0.2, 0.34) * (1.0 - t * 0.55)
				var bend_end := at + bdir * blen
				m._strip(at, bend_end, 0.0022, 0.0012, SEED, 0.6)
				for s in 4:
					var sp := at.lerp(bend_end, 0.35 + s * 0.2)
					var sd := (bdir + radial * m._rng.randf_range(-0.3, 0.5) + Vector3(0, m._rng.randf_range(-0.4, 0.1), 0)).normalized()
					m._spikelet(sp, sd, 0.012, 0.0045)
		m._anchor = -1.0
	return m._commit()


## Timothy-like grass: stiff culms with dense cylindrical seed spikes.
static func timothy(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(1.7, 3301)
	var hi := detail > 0
	for c in (3 if hi else 2):
		var a := m._rng.randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		var base := out * m._rng.randf_range(0.0, 0.03)
		var top := base + out * m._rng.randf_range(0.02, 0.1) + Vector3.UP * 1.7 * m._rng.randf_range(0.8, 1.0)
		m._polystem(m._bow(base, top, 0.025, 4 if hi else 1), 0.006 if hi else 0.012, hi)
		if hi and c == 0:
			m._leaf(base + Vector3.UP * 0.2, a - 0.7, 0.3, 0.01, 0.5, 3)
		var sdir := (top - base).normalized()
		var spike_len := m._rng.randf_range(0.07, 0.11)
		if hi:
			m._anchor = top.y
			m._tube(top, top + sdir * spike_len, 0.0048, 6, SEED, 0.0)
			m._anchor = -1.0
		else:
			m._spindle(top, top + sdir * spike_len * 0.5, top + sdir * spike_len, 0.012, SEED)
	return m._commit()


## Ground cover for under the tall grass: clover, a plantain rosette and
## fallen dead blades (thatch). Nominal height 0.15 m.
static func ground_cover(detail: int) -> ArrayMesh:
	var m := PlantMesh.new(0.15, 4409)
	var hi := detail > 0
	# Clover: trefoils on short stalks, one white flower head.
	for i in (10 if hi else 4):
		var p := Vector3(m._rng.randf_range(-0.2, 0.2), 0, m._rng.randf_range(-0.2, 0.2))
		var ht := m._rng.randf_range(0.04, 0.11)
		var top := p + Vector3(m._rng.randf_range(-0.02, 0.02), ht, m._rng.randf_range(-0.02, 0.02))
		m._polystem([p, top], 0.0025, false)
		m._trefoil(top, m._rng.randf() * TAU, 0.016, 5 if hi else 3)
	# Broad upright leaves (dock / sorrel-like) give the base some bulk.
	for i in (4 if hi else 2):
		var b := Vector3(m._rng.randf_range(-0.18, 0.18), 0, m._rng.randf_range(-0.18, 0.18))
		m._leaf(b, m._rng.randf() * TAU, m._rng.randf_range(0.18, 0.3), 0.05, 0.9, 3 if hi else 1)
	if hi:
		var fp := Vector3(0.03, 0.13, -0.02)
		m._polystem([Vector3(0.04, 0, -0.03), fp], 0.003, false)
		m._dome(fp - Vector3(0, 0.008, 0), Vector3.UP, 0.011, 0.016, 6, PETAL)
	# Plantain rosette: lance leaves lying almost flat.
	for i in (5 if hi else 3):
		var a := TAU * i / (5.0 if hi else 3.0) + m._rng.randf_range(-0.3, 0.3)
		m._leaf(Vector3(-0.15, 0.003, 0.1), a, 0.08, 0.035, 2.2, 3 if hi else 1)
	# Fallen dead blades.
	for i in (6 if hi else 3):
		var a := m._rng.randf() * TAU
		var s := Vector3(m._rng.randf_range(-0.2, 0.2), 0.005, m._rng.randf_range(-0.2, 0.2))
		var e := s + Vector3(cos(a), 0, sin(a)) * m._rng.randf_range(0.25, 0.45)
		var mid := s.lerp(e, 0.5) + Vector3(0, m._rng.randf_range(0.01, 0.04), 0)
		m._strip(s, mid, 0.012, 0.01, THATCH, 0.3)
		m._strip(mid, e, 0.01, 0.002, THATCH, 0.8)
	return m._commit()


# --- building blocks (metres) ---

## Flat tapered strip a -> b (horizontal-ish things, panicle branches, thatch).
func _strip(a: Vector3, b: Vector3, w0: float, w1: float, part: int, along: float) -> void:
	var r := _rng.randf()
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP)
	if side.length() < 0.1:
		side = axis.cross(Vector3.FORWARD)
	side = side.normalized()
	var n := side.cross(axis).normalized()
	if n.y < 0.0:
		n = -n
	_quad(a - side * w0 * 0.5, a + side * w0 * 0.5, b + side * w1 * 0.5, b - side * w1 * 0.5, n, part, r, along, along, 0.0)


## Two crossed spindle-shaped cards a -> m -> b (far-LOD seed heads).
func _spindle(a: Vector3, mid: Vector3, b: Vector3, w: float, part: int) -> void:
	var r := _rng.randf()
	_anchor = a.y
	var axis := (b - a).normalized()
	var s1 := axis.cross(Vector3.FORWARD).normalized()
	var s2 := axis.cross(s1).normalized()
	for s: Vector3 in [s1, s2]:
		var n := s.cross(axis).normalized()
		_vert(a, n, part, r, 0.0, 0.0); _vert(mid + s * w * 0.5, n, part, r, 0.5, 0.0); _vert(mid - s * w * 0.5, n, part, r, 0.5, 0.0)
		_vert(mid - s * w * 0.5, n, part, r, 0.5, 0.0); _vert(mid + s * w * 0.5, n, part, r, 0.5, 0.0); _vert(b, n, part, r, 1.0, 0.0)
	_anchor = -1.0


## One spikelet: a small pointed diamond.
func _spikelet(c: Vector3, d: Vector3, length: float, w: float) -> void:
	var r := _rng.randf()
	var s := d.cross(Vector3.UP)
	if s.length() < 0.1:
		s = d.cross(Vector3.FORWARD)
	s = s.normalized()
	var n := s.cross(d).normalized()
	var m := c + d * length * 0.4
	_vert(c, n, SEED, r, 0.4, 0.0); _vert(m + s * w * 0.5, n, SEED, r, 0.7, 0.0); _vert(m - s * w * 0.5, n, SEED, r, 0.7, 0.0)
	_vert(m - s * w * 0.5, n, SEED, r, 0.7, 0.0); _vert(m + s * w * 0.5, n, SEED, r, 0.7, 0.0); _vert(c + d * length, n, SEED, r, 1.0, 0.0)


## Clover trefoil: three rounded leaflets around the stalk top, facing up.
func _trefoil(c: Vector3, rot: float, radius: float, seg: int) -> void:
	_anchor = c.y
	for l in 3:
		var a := rot + TAU * l / 3.0
		var d := Vector3(cos(a), 0, sin(a))
		var lc := c + d * radius * 1.05 + Vector3.UP * 0.002
		var r := _rng.randf()
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var e0 := Vector3(cos(a0), 0, sin(a0)) * radius
			var e1 := Vector3(cos(a1), 0, sin(a1)) * radius
			_vert(lc, Vector3.UP, LEAF, r, 0.2, 0.0); _vert(lc + e0, Vector3.UP, LEAF, r, 1.0, 0.0); _vert(lc + e1, Vector3.UP, LEAF, r, 1.0, 0.0)
	_anchor = -1.0

func _stem(a: Vector3, b: Vector3, w: float, segs: int, crossed: bool, part: int, optional: float) -> void:
	_anchor = -1.0 # bends with its own height
	var r := _rng.randf()
	var axis := (b - a).normalized()
	var sides := [axis.cross(Vector3.FORWARD).normalized()]
	if crossed:
		sides.append(axis.cross(sides[0]).normalized())
	for side: Vector3 in sides:
		var n := side.cross(axis).normalized()
		for i in segs:
			var t0 := float(i) / segs
			var t1 := float(i + 1) / segs
			var w0 := w * (1.0 - 0.6 * t0)
			var w1 := w * (1.0 - 0.6 * t1)
			var p0 := a.lerp(b, t0)
			var p1 := a.lerp(b, t1)
			_quad(p0 - side * w0 * 0.5, p0 + side * w0 * 0.5, p1 + side * w1 * 0.5, p1 - side * w1 * 0.5,
				n, part, r, t0, t1, optional)


## Strap leaf arching outward in direction `ang`.
func _leaf(base: Vector3, ang: float, length: float, w: float, arch: float, segs: int) -> void:
	_anchor = -1.0 # bends with its own height
	var r := _rng.randf()
	var out := Vector3(cos(ang), 0, sin(ang))
	var side := Vector3(-out.z, 0, out.x)
	var prev_p := base
	var prev_w := w
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var p := base + out * length * arch * t * t + Vector3.UP * length * t * (1.0 - 0.35 * arch * t)
		var cw := w * (1.0 - t * t) + 0.002
		var axis := (p - prev_p).normalized()
		var n := side.cross(axis).normalized()
		_quad(prev_p - side * prev_w * 0.5, prev_p + side * prev_w * 0.5, p + side * cw * 0.5, p - side * cw * 0.5,
			n, LEAF, r, float(i - 1) / segs, t, 0.0)
		prev_p = p
		prev_w = cw


func _tube(a: Vector3, b: Vector3, radius: float, sides: int, part: int, optional: float) -> void:
	var r := _rng.randf()
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.FORWARD).normalized()
	var v := axis.cross(u)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var n := (d0 + d1).normalized()
		_quad(a + d0 * radius, a + d1 * radius, b + d1 * radius, b + d0 * radius, n, part, r, 0.0, 1.0, optional)
	# Rounded caps.
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		_tri(b + d0 * radius, b + d1 * radius, b + axis * radius * 1.2, axis, part, r, 1.0, optional)
		_tri(a + d1 * radius, a + d0 * radius, a - axis * radius, -axis, part, r, 0.0, optional)


## Points from a to b with a gentle sideways bow (natural stem curve).
func _bow(a: Vector3, b: Vector3, sag: float, segs: int) -> Array:
	var side := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized()
	var pts := []
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(a.lerp(b, t) + side * sag * sin(PI * t))
	return pts


## Tapered stem along a polyline (crossed quads when `crossed`).
func _polystem(pts: Array, w: float, crossed: bool) -> void:
	_anchor = -1.0 # bends with its own height
	var r := _rng.randf()
	var n_seg := pts.size() - 1
	for i in n_seg:
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var t0 := float(i) / n_seg
		var t1 := float(i + 1) / n_seg
		var axis := (p1 - p0).normalized()
		var sides := [axis.cross(Vector3.FORWARD).normalized()]
		if crossed:
			sides.append(axis.cross(sides[0]).normalized())
		for side: Vector3 in sides:
			var w0 := w * (1.0 - 0.45 * t0)
			var w1 := w * (1.0 - 0.45 * t1)
			_quad(p0 - side * w0 * 0.5, p0 + side * w0 * 0.5, p1 + side * w1 * 0.5, p1 - side * w1 * 0.5,
				side.cross(axis).normalized(), STEM, r, t0, t1, 0.0)


func _frame(n: Vector3) -> Array:
	var u := n.cross(Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.FORWARD).normalized()
	return [u, n.cross(u)]


## Daisy rays: narrow strap petals that droop toward the tips.
func _rays(c: Vector3, n: Vector3, radius: float, count: int, hi: bool) -> void:
	_anchor = c.y
	var f := _frame(n)
	var u: Vector3 = f[0]
	var v: Vector3 = f[1]
	var widths := [1.0, 0.9, 0.35] if hi else [1.0, 0.5]
	var segs := widths.size() - 1
	for i in count:
		var r := _rng.randf()
		var a := TAU * i / count + _rng.randf_range(-0.08, 0.08)
		var d := u * cos(a) + v * sin(a)
		var s := u * cos(a + PI * 0.5) + v * sin(a + PI * 0.5)
		var plen := radius * _rng.randf_range(0.85, 1.05)
		var r0 := radius * 0.3
		var w := TAU * radius * 0.55 / count * 1.15
		var droop := _rng.randf_range(0.1, 0.35)
		var prev := c + d * r0 + n * 0.002
		for k in segs:
			var t := float(k + 1) / segs
			var p := c + d * (r0 + (plen - r0) * t) + n * (0.002 - plen * droop * t * t)
			var nn := (n - d * droop * t).normalized()
			_quad(prev - s * w * 0.5 * widths[k], prev + s * w * 0.5 * widths[k],
				p + s * w * 0.5 * widths[k + 1], p - s * w * 0.5 * widths[k + 1],
				nn, PETAL, r, float(k) / segs, t, 0.0)
			prev = p


## Low cone/dome (flower disc), smooth normals.
func _dome(c: Vector3, n: Vector3, radius: float, height: float, sides: int, part: int) -> void:
	_anchor = c.y
	var f := _frame(n)
	var u: Vector3 = f[0]
	var v: Vector3 = f[1]
	var r := _rng.randf()
	var apex := c + n * height
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		_vert(c + d0 * radius, (d0 * 0.7 + n).normalized(), part, r, 1.0, 0.0)
		_vert(c + d1 * radius, (d1 * 0.7 + n).normalized(), part, r, 1.0, 0.0)
		_vert(apex, n, part, r, 0.0, 0.0)


## Tiny star-shaped floret (yarrow).
func _floret(c: Vector3, n: Vector3, radius: float, petals: int) -> void:
	_anchor = c.y
	var f := _frame(n)
	var u: Vector3 = f[0]
	var v: Vector3 = f[1]
	var r := _rng.randf()
	var pts := 2 * petals
	for i in pts:
		var a0 := TAU * i / pts
		var a1 := TAU * (i + 1) / pts
		var q0 := radius * (1.0 if i % 2 == 0 else 0.6)
		var q1 := radius * (1.0 if (i + 1) % 2 == 0 else 0.6)
		_vert(c, n, PETAL, r, 0.0, 0.0)
		_vert(c + (u * cos(a0) + v * sin(a0)) * q0, n, PETAL, r, 1.0, 0.0)
		_vert(c + (u * cos(a1) + v * sin(a1)) * q1, n, PETAL, r, 1.0, 0.0)


## Nodding bell (harebell): narrow at the top, swelling, then flaring into
## five pointed lobes that curl outward. Smooth normals; green sepals at the base.
## Ring resolution: 10 in hi detail (lobe tip / notch alternating), 5 in lo.
func _bell(apex: Vector3, axis: Vector3, length: float, radius: float, _sides: int, hi: bool) -> void:
	_anchor = apex.y
	var f := _frame(axis)
	var u: Vector3 = f[0]
	var v: Vector3 = f[1]
	var r := _rng.randf()
	# Profile: [position along the axis (0..1+), radius factor]
	var prof := [[0.0, 0.16], [0.1, 0.42], [0.32, 0.7], [0.62, 0.86], [0.88, 0.97], [1.0, 1.04]] \
		if hi else [[0.0, 0.3], [0.5, 0.8], [1.0, 1.05]]
	var n_side := 10 if hi else 5
	var rings := []
	for k in prof.size():
		var t: float = prof[k][0]
		var rf: float = prof[k][1]
		# Slope of the profile -> tilt of the normal toward -axis.
		var kp: int = mini(k + 1, prof.size() - 1)
		var km: int = maxi(k - 1, 0)
		var slope: float = (float(prof[kp][1]) - float(prof[km][1])) * radius \
			/ maxf((float(prof[kp][0]) - float(prof[km][0])) * length, 0.0001)
		var ring := []
		for i in n_side:
			var a := TAU * i / n_side
			var d := u * cos(a) + v * sin(a)
			ring.append([apex + axis * length * t + d * radius * rf, (d - axis * slope).normalized(), t])
		rings.append(ring)
	if hi:
		# Lobes: tips curl outward and slightly back up; notches stay at the rim.
		var ring := []
		for i in n_side:
			var a := TAU * i / n_side
			var d := u * cos(a) + v * sin(a)
			var tip := i % 2 == 0
			var t := 1.16 if tip else 1.02
			var rf := 1.45 if tip else 1.08
			var p := apex + axis * length * t + d * radius * rf - axis * (0.06 * length if tip else 0.0)
			ring.append([p, (d * 0.6 - axis).normalized(), 1.0])
		rings.append(ring)
	for k in rings.size() - 1:
		var ra: Array = rings[k]
		var rb: Array = rings[k + 1]
		for i in n_side:
			var j := (i + 1) % n_side
			for q in [ra[i], ra[j], rb[j], ra[i], rb[j], rb[i]]:
				_vert(q[0], q[1], PETAL, r, minf(q[2], 1.0), 0.0)
	# Closed top where the pedicel attaches.
	_dome(apex - axis * 0.002, -axis, radius * 0.17, length * 0.12, 5, STEM)
	if hi:
		# Sepals: five thin green spikes pressed back against the bell.
		for i in 5:
			var a := TAU * (i + 0.5) / 5.0
			var d := u * cos(a) + v * sin(a)
			var base := apex + axis * length * 0.08 + d * radius * 0.4
			var tip := base + axis * length * 0.32 + d * radius * 0.42
			var s := d.cross(axis).normalized() * 0.0016
			var nn := (d - axis * 0.3).normalized()
			_vert(base - s, nn, LEAF, r, 0.3, 0.0); _vert(base + s, nn, LEAF, r, 0.3, 0.0); _vert(tip, nn, LEAF, r, 1.0, 0.0)

## Buttercup cup: broad rounded petals angled up around the centre.
func _cup(c: Vector3, n: Vector3, radius: float, petals: int, hi: bool) -> void:
	_anchor = c.y
	var f := _frame(n)
	var u: Vector3 = f[0]
	var v: Vector3 = f[1]
	for i in petals:
		var r := _rng.randf()
		var a := TAU * i / petals + _rng.randf_range(-0.1, 0.1)
		var d := u * cos(a) + v * sin(a)
		var s := u * cos(a + PI * 0.5) + v * sin(a + PI * 0.5)
		var w := 2.0 * radius * sin(PI / petals) * 1.25
		var root := c + d * radius * 0.15
		var mid := c + d * radius * 0.6 + n * radius * 0.35
		var tip := c + d * radius * 1.0 + n * radius * 0.75
		var nn := (n - d * 0.6).normalized() # cupped: faces inward/up
		_quad(root - s * w * 0.2, root + s * w * 0.2, mid + s * w * 0.5, mid - s * w * 0.5, nn, PETAL, r, 0.0, 0.5, 0.0)
		if hi:
			var sl := c + d * radius * 0.9 + n * radius * 0.62 - s * w * 0.42
			var sr := c + d * radius * 0.9 + n * radius * 0.62 + s * w * 0.42
			_vert(mid - s * w * 0.5, nn, PETAL, r, 0.5, 0.0); _vert(mid + s * w * 0.5, nn, PETAL, r, 0.5, 0.0); _vert(sr, nn, PETAL, r, 0.85, 0.0)
			_vert(mid - s * w * 0.5, nn, PETAL, r, 0.5, 0.0); _vert(sr, nn, PETAL, r, 0.85, 0.0); _vert(sl, nn, PETAL, r, 0.85, 0.0)
			_vert(sl, nn, PETAL, r, 0.85, 0.0); _vert(sr, nn, PETAL, r, 0.85, 0.0); _vert(tip, nn, PETAL, r, 1.0, 0.0)
		else:
			_vert(mid - s * w * 0.5, nn, PETAL, r, 0.5, 0.0); _vert(mid + s * w * 0.5, nn, PETAL, r, 0.5, 0.0); _vert(tip, nn, PETAL, r, 1.0, 0.0)


func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		part: int, r: float, t0: float, t1: float, optional: float) -> void:
	_vert(p0, n, part, r, t0, optional); _vert(p1, n, part, r, t0, optional); _vert(p2, n, part, r, t1, optional)
	_vert(p0, n, part, r, t0, optional); _vert(p2, n, part, r, t1, optional); _vert(p3, n, part, r, t1, optional)


func _tri(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3, part: int, r: float, t2: float, optional: float) -> void:
	var t01 := 0.55 if part == PETAL else t2
	_vert(p0, n, part, r, t01, optional); _vert(p1, n, part, r, t01, optional); _vert(p2, n, part, r, t2, optional)


func _vert(p: Vector3, n: Vector3, part: int, r: float, t: float, optional: float) -> void:
	_st.set_color(Color(part / 8.0, r, t, optional))
	_st.set_normal(n)
	_st.set_uv(Vector2((_anchor if _anchor >= 0.0 else p.y) / _h, 0.0))
	_st.add_vertex(Vector3(p.x, p.y / _h, p.z))


func _commit() -> ArrayMesh:
	_st.index()
	return _st.commit()
