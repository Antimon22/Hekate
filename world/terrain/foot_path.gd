class_name FootPath
extends Node
## A worn footpath across the whole field: from the far edge behind the first
## view to the far edge ahead, passing a little to the left of the start.
## It meanders gently (two slow sine waves, nothing tight).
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
	# Lateral offset per metre of t (t = -n .. n), pushed left where the
	# meander would wade into the lake (the lake lies right of the first view).
	var n := terrain.size_m
	var lat := PackedFloat32Array()
	lat.resize(2 * n + 1)
	for i in lat.size():
		var t := float(i - n)
		var l := _lateral(t)
		if terrain.lake_enabled:
			while l < 600.0 and terrain.lake_dn(o.x + fwd.x * t + left.x * l, o.y + fwd.y * t + left.y * l) < lake_clear:
				l += 2.0
		lat[i] = l
	# Spread each push over its neighbours (running max, then running mean),
	# so the path bends round the water early and smoothly; never back into it.
	lat = _box(_run_max(lat, BEND), BEND)
	lat = _box(lat, BEND)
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
