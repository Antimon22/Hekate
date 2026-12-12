class_name FootPath
extends Node
## A worn footpath across the whole field: from the far edge behind the first
## view to the far edge ahead, passing a little to the left of the start.
## It winds round the hills the way a trodden path would: the route is the
## cheapest one through a grid of sideways offsets, where climbing costs far
## more than walking a little further (see _route()). Over flat ground it
## follows a gentle meander (two slow sine waves).
##
## Published as a distance field (global fx_path_mask, 1 px per metre, value =
## distance to the path centreline / max_dist), so each shader picks its own
## width: bare earth in the terrain, short worn grass on the shoulders, no
## flowers on the tread. See fx_path_dist() in fx_common.gdshaderinc.

@export var terrain: Terrain
## Start position and view direction (yaw, camera faces -Z at 0) of the first view.
var start := Vector3.ZERO
var start_yaw := 0.0

@export var pass_left := 20.0 ## metres left of the start where the path goes by
@export var drift_left := 0.12 ## ahead of the start it bends further left (m per m)
## Meander: amplitude (m) and wavelength (m) of two overlaid waves.
@export var wander_a := Vector2(28.0, 9.0)
@export var wander_len := Vector2(520.0, 210.0)
@export var edge_margin := 6.0 ## stop this far inside the terrain edge
@export var lake_clear := 1.3 ## keep at least this many shore radii from the lake centre (1 = shore)
## Route cost: metres of detour one metre of climbing is worth, a penalty on
## steep bits (per slope² per metre), and how strongly it keeps to the meander.
@export var climb_cost := 14.0
@export var steep_cost := 150.0
@export var pull_cost := 0.05 ## per metre walked, per (offset from the meander / 60 m)²
const MAX_DIST := 8.0 ## metres encoded in the mask (beyond: no effect)

var points := PackedVector2Array() ## centreline, ~1 m apart
var _dist := PackedByteArray()
var _side := 0
var _half := 0.0


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_build_points()
	_build_mask()
	var wet := 99.0
	for q in points:
		wet = minf(wet, terrain.lake_dn(q.x, q.y))
	print("FootPath: %d m in %d ms (closest to lake: %.2f shore radii)" % [points.size(), Time.get_ticks_msec() - t0, wet])


func _lateral(t: float) -> float:
	var w := wander_a.x * sin(TAU * t / wander_len.x + 1.3) + wander_a.y * sin(TAU * t / wander_len.y + 0.4)
	var w0 := wander_a.x * sin(1.3) + wander_a.y * sin(0.4)
	# Ease into the extra left drift ahead, so there is no kink at the start.
	var ahead := maxf(t, 0.0)
	var drift := drift_left * ahead * ahead / (ahead + 80.0)
	return pass_left + (w - w0) + drift


func _build_points() -> void:
	var fwd := Vector2(-sin(start_yaw), -cos(start_yaw))
	var left := Vector2(-cos(start_yaw), sin(start_yaw))
	var o := Vector2(start.x, start.z)
	var lim := terrain.size_m * 0.5 - edge_margin
	# Lateral offset per metre of t (t = -n .. n): the hill-avoiding route,
	# then pushed left wherever it would still wade into the lake (the lake
	# lies right of the first view).
	var n := terrain.size_m
	var lat := _route(o, fwd, left)
	var push := PackedFloat32Array()
	push.resize(lat.size())
	var pushed := false
	for i in lat.size():
		var t := float(i - n)
		var l := lat[i]
		if terrain.lake_enabled:
			while l < 600.0 and terrain.lake_dn(o.x + fwd.x * t + left.x * l, o.y + fwd.y * t + left.y * l) < lake_clear:
				l += 2.0
		push[i] = l - lat[i]
		pushed = pushed or push[i] > 0.0
	# Spread each push over its neighbours (running max, then running mean),
	# so the path bends round the water early and smoothly; never back into it.
	# Only the push is smoothed: the route keeps its bends round the hills.
	if pushed:
		push = _box(_box(_run_max(push, BEND), BEND), BEND)
		for i in lat.size():
			lat[i] += push[i]
	points = PackedVector2Array()
	var i0 := n
	while i0 > 0:
		var p := o + fwd * (i0 - 1 - n) + left * lat[i0 - 1]
		if absf(p.x) > lim or absf(p.y) > lim:
			break
		i0 -= 1
	for i in range(i0, lat.size()):
		var p := o + fwd * (i - n) + left * lat[i]
		if absf(p.x) > lim or absf(p.y) > lim:
			break
		points.append(p)


const BEND := 45 ## metres over which a lake detour is eased in and out

const RT_STEP := 6 ## metres along the base direction per route step
const RT_LAT := 3.0 ## metres between sideways offsets
const RT_LO := -240 ## sideways offsets searched (cells, times RT_LAT; + = left)
const RT_HI := 200
const RT_TURN := 2 ## most cells sideways per step (6 m over 6 m: 45°)


## Cheapest route (dynamic programming over t steps x sideways offsets):
## each step costs its length, plus climb_cost per metre up or down, plus
## steep_cost on steep bits, plus a weak pull toward the meander. Water is
## off limits; at the start (t = 0) it must pass close to pass_left.
## Returns the lateral offset for every metre t = -n .. n, smoothed.
func _route(o: Vector2, fwd: Vector2, left: Vector2) -> PackedFloat32Array:
	var n := terrain.size_m
	var steps := 2 * n / RT_STEP + 1
	var cells := RT_HI - RT_LO + 1
	var h := PackedFloat32Array()
	h.resize(steps * cells)
	var base := PackedFloat32Array()
	base.resize(steps * cells)
	var lake := terrain.lake_enabled
	var i_start := n / RT_STEP
	for s in steps:
		var t := float(s * RT_STEP - n)
		var pref := _lateral(t)
		for c in cells:
			var l := (c + RT_LO) * RT_LAT
			var q := o + fwd * t + left * l
			var k := s * cells + c
			h[k] = terrain.get_height(q.x, q.y)
			var dv := (l - pref) / 60.0
			var b := pull_cost * dv * dv * RT_STEP
			if lake and terrain.lake_dn(q.x, q.y) < lake_clear:
				b = INF
			if s == i_start and absf(l - pass_left) > 4.0:
				b = INF
			base[k] = b
	# Forward pass: cost = own base + cheapest reachable cell of the step before.
	var cost := PackedFloat32Array()
	cost.resize(steps * cells)
	var from := PackedInt32Array()
	from.resize(steps * cells)
	for c in cells:
		cost[c] = base[c]
	var lens := PackedFloat32Array()
	for d in range(-RT_TURN, RT_TURN + 1):
		lens.append(sqrt(RT_STEP * RT_STEP + (d * RT_LAT) * (d * RT_LAT)))
	for s in range(1, steps):
		var row := s * cells
		var prev := row - cells
		for c in cells:
			var b := base[row + c]
			from[row + c] = c
			if b == INF:
				cost[row + c] = INF
				continue
			var hc := h[row + c]
			var best := INF
			for d in range(-RT_TURN, RT_TURN + 1):
				var cp := c + d
				if cp < 0 or cp >= cells:
					continue
				var pc := cost[prev + cp]
				if pc == INF:
					continue
				var L: float = lens[d + RT_TURN]
				var dh := absf(hc - h[prev + cp])
				var g := dh / L
				var v := pc + L + climb_cost * dh + steep_cost * g * g * L
				if v < best:
					best = v
					from[row + c] = cp
			cost[row + c] = best + b
	# Back-track from the cheapest end cell.
	var row_end := (steps - 1) * cells
	var cc := 0
	for c in cells:
		if cost[row_end + c] < cost[row_end + cc]:
			cc = c
	var coarse := PackedFloat32Array()
	coarse.resize(steps)
	for s in range(steps - 1, -1, -1):
		coarse[s] = (cc + RT_LO) * RT_LAT
		cc = from[s * cells + cc]
	coarse = _box(_box(_box(coarse, 3), 3), 3) # round off the grid's corners into soft bends
	# Per metre, interpolated between the steps.
	var lat := PackedFloat32Array()
	lat.resize(2 * n + 1)
	for i in lat.size():
		var f := float(i) / RT_STEP
		var s0 := mini(int(f), steps - 2)
		lat[i] = lerpf(coarse[s0], coarse[s0 + 1], f - s0)
	return lat


static func _run_max(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		var m := a[i]
		for j in range(maxi(i - r, 0), mini(i + r, a.size() - 1) + 1):
			m = maxf(m, a[j])
		out[i] = m
	return out


static func _box(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		var s := 0.0
		var c := 0
		for j in range(maxi(i - r, 0), mini(i + r, a.size() - 1) + 1):
			s += a[j]
			c += 1
		out[i] = s / c
	return out


func _build_mask() -> void:
	_side = terrain.size_m
	_half = terrain.size_m * 0.5
	_dist.resize(_side * _side)
	_dist.fill(255)
	var r := MAX_DIST
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 1e-6)
		var x0 := maxi(int(floor(minf(a.x, b.x) - r + _half)), 0)
		var x1 := mini(int(ceil(maxf(a.x, b.x) + r + _half)), _side - 1)
		var z0 := maxi(int(floor(minf(a.y, b.y) - r + _half)), 0)
		var z1 := mini(int(ceil(maxf(a.y, b.y) + r + _half)), _side - 1)
		for iz in range(z0, z1 + 1):
			var pz := iz + 0.5 - _half
			var row := iz * _side
			for ix in range(x0, x1 + 1):
				var p := Vector2(ix + 0.5 - _half, pz)
				var u := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var d := p.distance_to(a + ab * u)
				if d < r:
					var v := int(d / r * 255.0)
					if v < _dist[row + ix]:
						_dist[row + ix] = v
	var img := Image.create_from_data(_side, _side, false, Image.FORMAT_L8, _dist)
	RenderingServer.global_shader_parameter_set("fx_path_mask", ImageTexture.create_from_image(img))
	RenderingServer.global_shader_parameter_set("fx_path_max", MAX_DIST)


## Distance (m) from world x/z to the path centreline, capped at MAX_DIST.
func distance(x: float, z: float) -> float:
	var ix := clampi(int(floor(x + _half)), 0, _side - 1)
	var iz := clampi(int(floor(z + _half)), 0, _side - 1)
	return _dist[iz * _side + ix] / 255.0 * MAX_DIST
