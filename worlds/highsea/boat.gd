extends AnimatableBody3D
## A clinker-built wooden rowboat, 6.4 m long, built from code: overlapping
## planks (strakes) tarred dark outside, bare weathered wood inside, ribs,
## keel and stem, risers, three thwarts, floorboards, two oars in their
## oarlocks' reach, a short mast with its sail furled, shrouds, a pennant
## that shows the wind, a coil of rope and an old brass lantern.
##
## It floats (ride()): fifteen points along the hull feel the water, and
## heave, pitch and roll follow them as springs with weight and damping,
## so it lags, overshoots and rolls on like a real boat. Players standing
## on it are carried along as on any moving platform.
## Bow toward -Z, waterline at y = 0 in its own space.

const LENGTH := 6.4
const BEAM := 2.1
const FLOOR_Y := 0.05 ## top of the floorboards
const WALL := 0.035 ## planking thickness
const STRAKES := 7
const LAND := 0.02 ## how far each plank stands out over the one below
const ALONG := 48
const THWART_H := 0.4 ## seat height above the floorboards
const THWARTS := [0.24, 0.42, 0.88] ## along the boat (0 bow, 1 stern); the last is the stern seat
const MAST_T := 0.24
const MAST_H := 3.0
const TEX := "res://worlds/highsea/assets/tex/"

var pennant: Node3D ## turned to the wind by the world
var pennant_mat: ShaderMaterial
var lantern_light: OmniLight3D
var _paint: StandardMaterial3D
var _wood: StandardMaterial3D
var _wood_tri: StandardMaterial3D
var _floor: StandardMaterial3D
var _iron: StandardMaterial3D
var _rope: StandardMaterial3D
var _canvas: StandardMaterial3D

# Floating: heave (m), pitch and roll (rad) with their speeds.
var _heave := 0.0
var _vh := 0.0
var _pitch := 0.0
var _vp := 0.0
var _roll := 0.0
var _vr := 0.0
var _started := false


func _ready() -> void:
	sync_to_physics = true
	_paint = _pbr("wood_peeling_paint_weathered", Color(0.85, 0.85, 0.85))
	_wood = _pbr("rough_wood", Color(0.95, 0.9, 0.82))
	_wood_tri = _pbr("rough_wood", Color(0.95, 0.9, 0.82), 1.6)
	_floor = _pbr("weathered_planks", Color.WHITE)
	_iron = StandardMaterial3D.new()
	_iron.albedo_color = Color(0.09, 0.08, 0.075)
	_iron.metallic = 0.8
	_iron.roughness = 0.55
	_rope = StandardMaterial3D.new()
	_rope.albedo_color = Color(0.52, 0.43, 0.3)
	_rope.roughness = 0.95
	_canvas = StandardMaterial3D.new()
	_canvas.albedo_color = Color(0.72, 0.66, 0.54)
	_canvas.roughness = 0.95
	var cn := NoiseTexture2D.new() # coarse weave, as a gentle bump
	var nn := FastNoiseLite.new()
	nn.frequency = 0.06
	cn.noise = nn
	cn.seamless = true
	cn.as_normal_map = true
	cn.bump_strength = 1.5
	_canvas.normal_enabled = true
	_canvas.normal_texture = cn
	_canvas.uv1_triplanar = true
	_canvas.uv1_scale = Vector3.ONE * 2.0

	_build_hull()
	_build_transom()
	_build_trim()
	_build_ribs()
	_build_floor()
	for t in THWARTS:
		_thwart(t)
	_oarlocks(0.5)
	_oar(-0.32, 0.03)
	_oar(0.3, -0.04)
	_mast()
	_rope_coil(Vector3(0.12, FLOOR_Y, z_at(0.13)))
	_lantern()
	_collision()


# ------------------------------------------------------------------ shape ----
## t: 0 = bow (stem), 1 = stern (transom).
static func z_at(t: float) -> float:
	return -LENGTH * 0.5 + t * LENGTH


## Half the beam at the top edge. The sea shader has the same formula.
static func half_width(t: float) -> float:
	if t < 0.5:
		return BEAM * 0.5 * pow(sin(t / 0.5 * PI * 0.5), 0.65)
	return lerpf(BEAM * 0.5, BEAM * 0.5 * 0.72, smoothstep(0.5, 1.0, t))


## Height of the top edge (sheer): rises toward the bow, a little at the stern.
static func sheer(t: float) -> float:
	return 0.62 + 0.3 * pow(maxf(0.0, 1.0 - t / 0.3), 2.0) + 0.12 * pow(maxf(0.0, (t - 0.75) / 0.25), 2.0)


## Bottom of the hull: sweeps up into the stem at the bow, lifts toward the transom.
static func keel(t: float) -> float:
	return -0.36 + 0.95 * pow(maxf(0.0, 1.0 - t / 0.22), 2.0) + 0.18 * pow(maxf(0.0, (t - 0.7) / 0.3), 2.0)


## Right half of a cross-section, u = 0 at the keel .. 1 at the top edge.
static func section(t: float, u: float) -> Vector2:
	var w := half_width(t)
	var k := keel(t)
	var s := sheer(t)
	var p0 := Vector2(0.0, k)
	var p1 := Vector2(0.62 * w, k)
	var p2 := Vector2(0.97 * w, lerpf(k, s, 0.35))
	var p3 := Vector2(w, s)
	var v := 1.0 - u
	return p0 * v * v * v + p1 * 3.0 * v * v * u + p2 * 3.0 * v * u * u + p3 * u * u * u


## Outward normal of the section (right side).
static func section_normal(t: float, u: float) -> Vector2:
	var a := section(t, maxf(u - 0.01, 0.0))
	var b := section(t, minf(u + 0.01, 1.0))
	var tg := (b - a).normalized()
	return Vector2(tg.y, -tg.x)


## Inner half width of the hull at height y.
static func inner_half_at(t: float, y: float) -> float:
	var prev := section(t, 0.0)
	if y <= prev.y:
		return 0.0
	for i in range(1, 41):
		var p := section(t, i / 40.0)
		if p.y >= y:
			var f := inverse_lerp(prev.y, p.y, y)
			return maxf(lerpf(prev.x, p.x, f) - WALL - 0.01, 0.0)
		prev = p
	return maxf(prev.x - WALL - 0.01, 0.0)


# ------------------------------------------------------------------- hull ----
func _build_hull() -> void:
	var outer := SurfaceTool.new()
	outer.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 3
	for side in [-1.0, 1.0]:
		for j in STRAKES:
			var u0 := float(j) / STRAKES
			var u1 := float(j + 1) / STRAKES
			var grid: Array[PackedVector3Array] = []
			var base: PackedVector3Array = []
			for i in ALONG + 1:
				var t := float(i) / ALONG
				var row := PackedVector3Array()
				var stem := minf(t * 10.0, 1.0) # the lands run out at the stem
				for r in rows + 1:
					var f := float(r) / rows
					var u := lerpf(u0, u1, f)
					var p := section(t, u)
					var n := section_normal(t, u)
					var off := LAND * (1.0 - f) * stem
					row.append(Vector3(side * (p.x + n.x * off), p.y + n.y * off, z_at(t)))
				grid.append(row)
				var pb := section(t, u0)
				base.append(Vector3(side * pb.x, pb.y, z_at(t)))
			outer.set_smooth_group(j + 1 + (0 if side < 0 else 20))
			for i in ALONG:
				for r in rows:
					var v0 := (u0 + (u1 - u0) * float(r) / rows) * 1.5
					var v1 := (u0 + (u1 - u0) * float(r + 1) / rows) * 1.5
					_quad_uv(outer, grid[i][r], grid[i + 1][r], grid[i + 1][r + 1], grid[i][r + 1],
						Vector2(grid[i][r].z / 1.6, v0), Vector2(grid[i + 1][r].z / 1.6, v0),
						Vector2(grid[i + 1][r].z / 1.6, v1), Vector2(grid[i][r].z / 1.6, v1))
			# The plank's lower edge: the step you see between two strakes.
			outer.set_smooth_group(100 + j + (0 if side < 0 else 20))
			if j > 0:
				for i in ALONG:
					_quad_uv(outer, base[i], base[i + 1], grid[i + 1][0], grid[i][0],
						Vector2(base[i].z / 1.6, 0.0), Vector2(base[i + 1].z / 1.6, 0.0),
						Vector2(base[i + 1].z / 1.6, 0.02), Vector2(base[i].z / 1.6, 0.02))
	outer.generate_normals()
	outer.generate_tangents()
	_mesh(outer.commit(), _paint)

	# Inside: one smooth skin of bare wood.
	var inner := SurfaceTool.new()
	inner.begin(Mesh.PRIMITIVE_TRIANGLES)
	var across := 20
	for i in ALONG:
		var ta := float(i) / ALONG
		var tb := float(i + 1) / ALONG
		for r in range(-across, across):
			var ua := absf(float(r)) / across
			var ub := absf(float(r + 1)) / across
			var sa := -1.0 if r < 0 else 1.0
			var sb := -1.0 if r + 1 < 0 else 1.0
			var a := _inner_pt(ta, ua, sa)
			var b := _inner_pt(ta, ub, sb)
			var c := _inner_pt(tb, ub, sb)
			var d := _inner_pt(tb, ua, sa)
			_quad_uv(inner, a, b, c, d,
				Vector2(r / 13.0, a.z / 1.3), Vector2((r + 1) / 13.0, b.z / 1.3),
				Vector2((r + 1) / 13.0, c.z / 1.3), Vector2(r / 13.0, d.z / 1.3))
	inner.generate_normals()
	inner.generate_tangents()
	_mesh(inner.commit(), _wood)


func _inner_pt(t: float, u: float, side: float) -> Vector3:
	var p := section(t, u)
	var n := section_normal(t, u)
	var x := maxf(p.x - n.x * WALL, 0.0)
	return Vector3(side * x, p.y - n.y * WALL, z_at(t))


## The flat stern: planks across, outside and inside.
func _build_transom() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z := z_at(1.0)
	var mid := Vector3(0.0, (keel(1.0) + sheer(1.0)) * 0.5, z)
	var ring := PackedVector3Array()
	for i in range(20, -1, -1):
		var p := section(1.0, i / 20.0)
		ring.append(Vector3(-p.x, p.y, z))
	for i in range(1, 21):
		var p := section(1.0, i / 20.0)
		ring.append(Vector3(p.x, p.y, z))
	ring.append(ring[0])
	for zz in [z + 0.005, z - WALL]:
		for i in ring.size() - 1:
			var a := ring[i]
			var b := ring[i + 1]
			a.z = zz
			b.z = zz
			var m := mid
			m.z = zz
			st.set_uv(Vector2(m.x, m.y) * 0.8)
			st.add_vertex(m)
			st.set_uv(Vector2(a.x, a.y) * 0.8)
			st.add_vertex(a)
			st.set_uv(Vector2(b.x, b.y) * 0.8)
			st.add_vertex(b)
	st.generate_normals()
	st.generate_tangents()
	_mesh(st.commit(), _paint)


## Gunwales, rubbing strakes, keel and stem.
func _build_trim() -> void:
	for side in [-1.0, 1.0]:
		var top := PackedVector3Array()
		var rub := PackedVector3Array()
		for i in range(1, ALONG + 1):
			var t := float(i) / ALONG
			var p := section(t, 1.0)
			top.append(Vector3(side * (p.x - WALL * 0.5), p.y + 0.022, z_at(t)))
			var q := section(t, 0.9)
			var n := section_normal(t, 0.9)
			rub.append(Vector3(side * (q.x + n.x * (LAND + 0.012)), q.y + n.y * (LAND + 0.012), z_at(t)))
		_sweep(top, 0.075, 0.045, _wood)
		_sweep(rub, 0.032, 0.045, _wood)
	# Keel along the bottom, running up into the stem at the bow.
	var k := PackedVector3Array()
	k.append(Vector3(0.0, sheer(0.0) + 0.12, z_at(0.0) - 0.05))
	k.append(Vector3(0.0, sheer(0.0) - 0.05, z_at(0.0) - 0.02))
	for i in range(0, ALONG + 1):
		var t := float(i) / ALONG
		k.append(Vector3(0.0, keel(t) - 0.035, z_at(t) - 0.03 * (1.0 - minf(t * 6.0, 1.0))))
	_sweep(k, 0.07, 0.085, _wood, Vector3.RIGHT)
	# Breasthook: the knee that ties the gunwales at the bow.
	var bt := 0.07
	var bw := inner_half_at(bt, sheer(bt) - 0.03) * 2.0
	_mesh(_bm(Vector3(bw, 0.045, 0.26)), _wood_tri, Vector3(0.0, sheer(bt) - 0.005, z_at(bt)))


## Ribs (frames) across the inside, every ~40 cm.
func _build_ribs() -> void:
	var t := 0.1
	while t < 0.97:
		var path := PackedVector3Array()
		for i in range(18, -1, -1):
			path.append(_inner_pt(t, i / 18.0, -1.0) + _inward(t, i / 18.0, -1.0) * 0.016)
		for i in range(1, 19):
			path.append(_inner_pt(t, i / 18.0, 1.0) + _inward(t, i / 18.0, 1.0) * 0.016)
		_sweep(path, 0.045, 0.03, _wood, Vector3(0.0, 0.0, 1.0))
		t += 0.4 / LENGTH


func _inward(t: float, u: float, side: float) -> Vector3:
	var n := section_normal(t, u)
	return Vector3(-n.x * side, -n.y, 0.0)


## Floorboards (one weathered plank floor), risers that carry the thwarts.
func _build_floor() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 30
	var t0 := 0.11
	var t1 := 0.975
	for s in steps:
		var ta := lerpf(t0, t1, float(s) / steps)
		var tb := lerpf(t0, t1, float(s + 1) / steps)
		var wa := inner_half_at(ta, FLOOR_Y) - 0.01
		var wb := inner_half_at(tb, FLOOR_Y) - 0.01
		var a := Vector3(-wa, FLOOR_Y, z_at(ta))
		var b := Vector3(wa, FLOOR_Y, z_at(ta))
		var c := Vector3(wb, FLOOR_Y, z_at(tb))
		var d := Vector3(-wb, FLOOR_Y, z_at(tb))
		_quad_uv(st, a, b, c, d, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), Vector2(d.x, d.z))
	st.generate_normals()
	st.generate_tangents()
	_mesh(st.commit(), _floor)
	for side in [-1.0, 1.0]:
		var riser := PackedVector3Array()
		var y := FLOOR_Y + THWART_H - 0.06
		for i in 33:
			var t := lerpf(0.16, 0.95, i / 32.0)
			riser.append(Vector3(side * (inner_half_at(t, y) - 0.012), y, z_at(t)))
		_sweep(riser, 0.03, 0.07, _wood)


func _thwart(t: float) -> void:
	var y := FLOOR_Y + THWART_H
	var w := inner_half_at(t, y) * 2.0 + 0.02
	var depth := 0.42 if t > 0.8 else 0.24
	_mesh(_bm(Vector3(w, 0.04, depth)), _wood_tri, Vector3(0.0, y - 0.02, z_at(t)))
	if t < 0.8:
		_mesh(_bm(Vector3(0.07, THWART_H - 0.04, 0.07)), _wood_tri, Vector3(0.0, FLOOR_Y + (THWART_H - 0.04) * 0.5, z_at(t)))
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(w, 0.04, depth)
	cs.shape = shape
	cs.position = Vector3(0.0, y - 0.02, z_at(t))
	add_child(cs)


## Iron oarlocks (rowlocks) on both gunwales.
func _oarlocks(t: float) -> void:
	for side in [-1.0, 1.0]:
		var p := section(t, 1.0)
		var at := Vector3(side * (p.x - WALL * 0.5), p.y + 0.045, z_at(t))
		_mesh(_bm(Vector3(0.06, 0.02, 0.1)), _iron, at)
		for dz in [-0.04, 0.04]:
			var horn := CylinderMesh.new()
			horn.top_radius = 0.008
			horn.bottom_radius = 0.01
			horn.height = 0.09
			_mesh(horn, _iron, at + Vector3(0.0, 0.05, dz))


## An oar lying fore and aft on the thwarts, its blade toward the bow.
func _oar(x: float, yaw: float) -> void:
	var oar := Node3D.new()
	oar.position = Vector3(x, FLOOR_Y + THWART_H + 0.028, z_at(0.33))
	oar.rotation = Vector3(0.0, yaw, 0.0)
	add_child(oar)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.022
	shaft.bottom_radius = 0.026
	shaft.height = 2.3
	shaft.radial_segments = 10
	var s := _mesh(shaft, _wood, Vector3(0.0, 0.0, 0.35), oar)
	s.rotation.x = PI * 0.5
	var grip := CylinderMesh.new()
	grip.top_radius = 0.017
	grip.bottom_radius = 0.017
	grip.height = 0.22
	var g := _mesh(grip, _wood, Vector3(0.0, 0.0, 1.6), oar)
	g.rotation.x = PI * 0.5
	var blade := _mesh(_bm(Vector3(0.13, 0.014, 0.62)), _wood_tri, Vector3(0.0, 0.0, -1.08), oar)
	blade.rotation.z = 0.12
	var leather := CylinderMesh.new()
	leather.top_radius = 0.03
	leather.bottom_radius = 0.03
	leather.height = 0.16
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.25, 0.15, 0.08)
	lm.roughness = 0.8
	var l := _mesh(leather, lm, Vector3(0.0, 0.0, 0.85), oar)
	l.rotation.x = PI * 0.5


## Mast through the forward thwart, sail furled to its yard and lashed
## along it, two shrouds and a forestay, and a pennant at the top.
func _mast() -> void:
	var z := z_at(MAST_T)
	var m := CylinderMesh.new()
	m.top_radius = 0.032
	m.bottom_radius = 0.055
	m.height = MAST_H
	m.radial_segments = 12
	_mesh(m, _wood, Vector3(0.0, FLOOR_Y + MAST_H * 0.5, z))
	var top := Vector3(0.0, FLOOR_Y + MAST_H, z)
	var truck := CylinderMesh.new()
	truck.top_radius = 0.045
	truck.bottom_radius = 0.045
	truck.height = 0.05
	_mesh(truck, _wood, top + Vector3.UP * 0.02)
	# Yard with the furled sail, hoisted a little and lashed to the mast.
	var bundle := Node3D.new()
	bundle.position = Vector3(0.0, FLOOR_Y + 1.55, z + 0.1)
	bundle.rotation.x = -0.06
	add_child(bundle)
	var yard := CylinderMesh.new()
	yard.top_radius = 0.025
	yard.bottom_radius = 0.025
	yard.height = 2.4
	_mesh(yard, _wood, Vector3.ZERO, bundle)
	var sail := CapsuleMesh.new()
	sail.radius = 0.085
	sail.height = 2.0
	sail.radial_segments = 12
	_mesh(sail, _canvas, Vector3(0.0, 0.0, 0.05), bundle)
	for y in [-0.7, -0.25, 0.25, 0.7]:
		var ring := TorusMesh.new()
		ring.inner_radius = 0.085
		ring.outer_radius = 0.1
		_mesh(ring, _rope, Vector3(0.0, y, 0.05), bundle)
	# Standing rigging.
	for side in [-1.0, 1.0]:
		var p := section(0.3, 1.0)
		_line(top - Vector3(0, 0.08, 0), Vector3(side * p.x, p.y + 0.04, z_at(0.3)))
	_line(top - Vector3(0, 0.08, 0), Vector3(0.0, sheer(0.0) + 0.1, z_at(0.0) - 0.03))
	# Pennant (wind vane): a cloth strip, turned and flapping in the wind.
	pennant = Node3D.new()
	pennant.position = top + Vector3.UP * 0.02
	add_child(pennant)
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.13)
	q.subdivide_width = 20
	q.center_offset = Vector3(0.45, -0.065, 0.0)
	pennant_mat = ShaderMaterial.new()
	pennant_mat.shader = preload("res://worlds/highsea/pennant.gdshader")
	var pm := MeshInstance3D.new()
	pm.mesh = q
	pm.material_override = pennant_mat
	pm.extra_cull_margin = 1.0
	pennant.add_child(pm)


func _line(a: Vector3, b: Vector3, r := 0.006) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 5
	c.rings = 1
	var mi := _mesh(c, _rope, (a + b) * 0.5)
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.FORWARD if absf(dir.z) < 0.9 else Vector3.RIGHT).normalized()
	mi.basis = Basis(side, dir, side.cross(dir).normalized())


func _rope_coil(at: Vector3) -> void:
	for i in 4:
		var t := TorusMesh.new()
		t.inner_radius = 0.13 - i * 0.012
		t.outer_radius = 0.16 - i * 0.012
		t.rings = 24
		var mi := _mesh(t, _rope, at + Vector3(i * 0.006, 0.015 + i * 0.026, 0.0))
		mi.rotation = Vector3(0.04 * i, i * 0.7, 0.03)


## The old brass lantern (Poly Haven, CC0) on the stern seat.
func _lantern() -> void:
	var scene := load("res://worlds/highsea/assets/lantern/Lantern_01_1k.gltf") as PackedScene
	var at := Vector3(0.45, FLOOR_Y + THWART_H, z_at(0.9))
	if scene:
		var l := scene.instantiate() as Node3D
		add_child(l)
		var aabb := _bounds(l)
		var s := 0.34 / maxf(aabb.size.y, 0.001)
		l.scale = Vector3.ONE * s
		l.position = at - Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z) * s
		l.rotation.y = 0.6
	lantern_light = OmniLight3D.new()
	lantern_light.light_color = Color(1.0, 0.62, 0.28)
	lantern_light.light_energy = 0.6
	lantern_light.omni_range = 6.0
	lantern_light.shadow_enabled = false
	lantern_light.position = at + Vector3.UP * 0.15
	add_child(lantern_light)
	var flame := StandardMaterial3D.new()
	flame.albedo_color = Color(1.0, 0.7, 0.35)
	flame.emission_enabled = true
	flame.emission = Color(1.0, 0.55, 0.2)
	flame.emission_energy_multiplier = 4.0
	var f := SphereMesh.new()
	f.radius = 0.018
	f.height = 0.05
	_mesh(f, flame, at + Vector3.UP * 0.13)


static func _bounds(n: Node) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var rel := (n as Node3D).global_transform.affine_inverse() * mi.global_transform
			var b := rel * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		stack.append_array(c.get_children())
	return box


## Floor boxes along the boat and walls at both sides (a little above the
## gunwale, so you do not stumble overboard by accident; a jump clears them).
func _collision() -> void:
	var steps := 12
	for s in steps:
		var ta := lerpf(0.1, 1.0, float(s) / steps)
		var tb := lerpf(0.1, 1.0, float(s + 1) / steps)
		var w := minf(inner_half_at(ta, FLOOR_Y), inner_half_at(tb, FLOOR_Y)) + 0.04
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(w * 2.0, 0.3, z_at(tb) - z_at(ta) + 0.02)
		cs.shape = shape
		cs.position = Vector3(0.0, FLOOR_Y - 0.15, (z_at(ta) + z_at(tb)) * 0.5)
		add_child(cs)
	var segs := 20
	for side in [-1.0, 1.0]:
		for s in segs:
			var ta := float(s) / segs
			var tb := float(s + 1) / segs
			var a := Vector3(side * section(ta, 1.0).x, FLOOR_Y, z_at(ta))
			var b := Vector3(side * section(tb, 1.0).x, FLOOR_Y, z_at(tb))
			var len := a.distance_to(b)
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = Vector3(0.12, 0.85, len + 0.06)
			cs.shape = shape
			cs.position = (a + b) * 0.5 + Vector3(0.06 * side, 0.425, 0.0)
			cs.rotation.y = atan2(b.x - a.x, b.z - a.z)
			add_child(cs)
	var tr := CollisionShape3D.new()
	var ts := BoxShape3D.new()
	ts.size = Vector3(half_width(1.0) * 2.0, 0.85, 0.12)
	tr.shape = ts
	tr.position = Vector3(0.0, FLOOR_Y + 0.425, z_at(1.0) + 0.06)
	add_child(tr)
	var mc := CollisionShape3D.new()
	var ms := CylinderShape3D.new()
	ms.radius = 0.06
	ms.height = MAST_H
	mc.shape = ms
	mc.position = Vector3(0.0, FLOOR_Y + MAST_H * 0.5, z_at(MAST_T))
	add_child(mc)


# ------------------------------------------------------------------- ride ----
const SAMPLE_Z := [-2.6, -1.3, 0.0, 1.3, 2.6]
const SAMPLE_X := [-0.85, 0.0, 0.85]
## Natural frequency (rad/s) and damping of heave, pitch and roll. Roll is
## the least damped: a small boat rolls on after the wave has passed.
const HEAVE := Vector2(2.6, 0.55)
const PITCH := Vector2(2.4, 0.45)
const ROLL := Vector2(2.2, 0.28)
const MAX_ROLL := 0.42 ## ~24°: the gunwale stays out of the water
const MAX_PITCH := 0.3


## Float on the sea: `height` gives the water height at (x, z); `heel`
## leans the boat (wind pressure), radians, + lifts the starboard side.
func ride(height: Callable, at: Vector3, yaw: float, heel: float, delta: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var sum := 0.0
	var szh := 0.0
	var szz := 0.0
	var sxh := 0.0
	var sxx := 0.0
	var cnt := 0
	for z in SAMPLE_Z:
		for x in SAMPLE_X:
			var p: Vector3 = at + b * Vector3(x, 0.0, z)
			var h: float = height.call(p.x, p.z)
			sum += h
			szh += z * h
			szz += z * z
			sxh += x * h
			sxx += x * x
			cnt += 1
	var th := sum / cnt
	var tp := clampf(atan(-szh / szz), -MAX_PITCH, MAX_PITCH)
	var tr := clampf(atan(sxh / sxx) * 0.8 + heel, -MAX_ROLL, MAX_ROLL)
	if not _started or delta <= 0.0:
		_started = true
		_heave = th
		_pitch = tp
		_roll = tr
	else:
		var steps := 2
		var dt := delta / steps
		for i in steps:
			_vh += (HEAVE.x * HEAVE.x * (th - _heave) - 2.0 * HEAVE.y * HEAVE.x * _vh) * dt
			_vp += (PITCH.x * PITCH.x * (tp - _pitch) - 2.0 * PITCH.y * PITCH.x * _vp) * dt
			_vr += (ROLL.x * ROLL.x * (tr - _roll) - 2.0 * ROLL.y * ROLL.x * _vr) * dt
			_heave += _vh * dt
			_pitch += _vp * dt
			_roll = clampf(_roll + _vr * dt, -MAX_ROLL * 1.1, MAX_ROLL * 1.1)
			_pitch = clampf(_pitch, -MAX_PITCH * 1.1, MAX_PITCH * 1.1)
	global_transform = Transform3D(b * Basis.from_euler(Vector3(_pitch, 0.0, _roll)), Vector3(at.x, _heave - 0.03, at.z))


## A blow from outside: turning speeds (rad/s) and lift (m/s) the springs then
## swing out (the leviathan's shoves, splashes and roar).
func kick(roll: float, pitch: float, lift: float) -> void:
	_vr += roll
	_vp += pitch
	_vh += lift


## World position of a point on the boat (bow: Vector3(0, sheer(0), z_at(0))).
func point(local: Vector3) -> Vector3:
	return global_transform * local


# ----------------------------------------------------------------- helpers ---
static func _quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(ub); st.add_vertex(b)
	st.set_uv(uc); st.add_vertex(c)
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(uc); st.add_vertex(c)
	st.set_uv(ud); st.add_vertex(d)


## A beam of rectangular section (width × height) along a path; `side_hint`
## says which way is "across" (the height then stands at right angles to it).
func _sweep(path: PackedVector3Array, width: float, height: float, mat: Material, side_hint := Vector3.RIGHT) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	var rings: Array[PackedVector3Array] = []
	var dists := PackedFloat32Array()
	var dist := 0.0
	var n := path.size()
	for i in n:
		var tg := (path[mini(i + 1, n - 1)] - path[maxi(i - 1, 0)]).normalized()
		var up := tg.cross(side_hint)
		up = up.normalized() if up.length() > 0.01 else Vector3.UP
		var sd := up.cross(tg).normalized()
		var ring := PackedVector3Array()
		for c in corners:
			ring.append(path[i] + sd * c.x * width + up * c.y * height)
		rings.append(ring)
		if i > 0:
			dist += path[i].distance_to(path[i - 1])
		dists.append(dist)
	for f in 4:
		st.set_smooth_group(f + 1)
		for i in n - 1:
			var a := rings[i][f]
			var b := rings[i][(f + 1) % 4]
			var c := rings[i + 1][(f + 1) % 4]
			var d := rings[i + 1][f]
			_quad_uv(st, a, b, c, d, Vector2(0.0, dists[i]), Vector2(0.12, dists[i]),
				Vector2(0.12, dists[i + 1]), Vector2(0.0, dists[i + 1]))
	st.generate_normals()
	st.generate_tangents()
	return _mesh(st.commit(), mat)


func _mesh(mesh: Mesh, mat: Material, pos := Vector3.ZERO, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _bm(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


## A Poly Haven PBR material (colour, GL normal map, AO/roughness/metal map).
## triplanar > 0: mapped in the mesh's own space at that many tiles per metre.
func _pbr(id: String, tint: Color, triplanar := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + id + "_diff_1k.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(TEX + id + "_nor_gl_1k.jpg")
	var arm: Texture2D = load(TEX + id + "_arm_1k.jpg")
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if triplanar > 0.0:
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * triplanar
	return m


## For HomeKey (K): the way-home door always stands on the deck, on the
## centreline between the thwarts, a couple of steps from you: aft of you
## when you are forward, forward of you when you are aft.
func home_door_spot(_wanted: Vector3, player_at: Vector3) -> Vector3:
	var t := (to_local(player_at).z + LENGTH * 0.5) / LENGTH
	var door_t := 0.72 if t < 0.58 else 0.5
	return point(Vector3(0.0, FLOOR_Y - 0.02, z_at(door_t)))
