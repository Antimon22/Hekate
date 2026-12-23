class_name Horizon
extends Node3D
## Distant country beyond the playable terrain: three rings of rolling hills
## (out to ~6 km) whose skylines overlap, so the environment fog turns them
## into layers of haze, plus dark woods and hedgerow tree lines on the
## nearer slopes. Built once in code: three draw calls for the hills, two
## for the trees.

@export var noise_seed := 4242
@export var angular_segments := 720
## Each layer: inner/outer radius (m), base height and hill amplitude (m),
## noise frequency, tree line height (m, 0 = none), tree line coverage.
@export var layers: Array[Dictionary] = [
	{"r0": 690.0, "r1": 2000.0, "base": 20.0, "amp": 56.0, "freq": 0.0027, "trees": 14.0, "cover": 0.6},
	{"r0": 1200.0, "r1": 3000.0, "base": 50.0, "amp": 112.0, "freq": 0.0012, "trees": 20.0, "cover": 0.45},
	{"r0": 2700.0, "r1": 6300.0, "base": 140.0, "amp": 210.0, "freq": 0.0006, "trees": 0.0, "cover": 0.0},
]
@export var edge_height := 12.0 ## where the first ring starts (without a Terrain; else just under the field's surface)
## The radii above are laid out for a field this wide (half its side, m), the
## first ring starting just inside its edge. A different Terrain (the sibling
## node "Terrain") pushes all rings out or in by the difference.
@export var designed_half := 768.0
@export var shader: Shader = preload("res://worlds/shadow/terrain/horizon.gdshader")
## The meadow's relief on the hills and the chain, so where you walk out of
## the field the ground goes on rolling as it does there (m).
@export var knoll_height := 16.0
@export var mid_height := 6.0
@export var bump_height := 1.8
@export var chain_relief := 0.8 ## a little less on the mountains: their flanks are steep enough

@export_group("Mountains")
## A mountain range on the skyline. Direction as a camera yaw (radians); the
## World sets it to behind-left of the first view. NAN = no mountains.
@export var mountain_azimuth := NAN
@export var mountain_span := deg_to_rad(80.0) ## arc the range covers
@export var mountain_radius := Vector2(4300.0, 7800.0) ## near/far edge (camera far = 8000 m)
@export var mountain_height := 650.0 ## ridge crests
@export var peak_height := 1500.0 ## the high peak rises this far above the ridges
@export var peak_distance := 6000.0
@export var peak_radius := 1900.0 ## foot of the peak
@export_range(-1.0, 1.0) var peak_offset := -0.12 ## along the arc, -1..1
## A chain of separate mountains in front of the high peak: rows of peaks,
## small in the nearest row, higher in each row behind (distance from the
## centre, m, and summit height, m). Empty = none.
@export var chain_rows: Array[Vector2] = [
	Vector2(2650.0, 420.0), Vector2(3150.0, 600.0), Vector2(3700.0, 830.0), Vector2(4250.0, 1100.0),
]
@export var chain_width := 5400.0 ## how wide each row is (m, across the view)
@export var chain_peaks := 5 ## peaks per row
## The chain's shape, gentle enough to climb on foot (--climb= measures it):
## how the slope steepens toward the summit (1 = an even cone), how rough the
## small ridges are, how deep the gullies cut (x + y * noise, times the height).
@export var chain_cone := 1.25
@export var crag_gain := 0.4
@export var crag_depth := Vector2(0.65, 0.45)
@export var crag_height := 150.0 ## but no gully deeper than this (m), on the high ones either
@export var chain_foot := Vector2(2.1, 2.7) ## foot radius per metre of height
## Cut the chain's summit nearest the field down to a level top (for the
## tower): its middle and height end up in `plateau`.
@export var summit_plateau := true
@export var plateau_radius := 55.0 ## flat this far round the middle
@export var plateau_cut := 90.0 ## how far below the tip the summit is cut (m)
@export var plateau_slope := 3.8 ## its shoulder runs out to this many times the radius
@export var plateau_spurs := 150.0 ## how far its spurs and gullies reach out and in (m)
@export_group("")

## The flattened summit: x, z = its middle, y = its height. INF = none.
var plateau := Vector3.INF
const EDGE_SINK := 3.0 ## the hills' inner edge lies this deep under the field (m)
var _field: Terrain
var _noises: Array[FastNoiseLite] = [] ## per hill ring
var _crags: FastNoiseLite
var _ridges: FastNoiseLite ## of the high range
var _summits: Array = []
var _chain_half := 0.0 ## the chain patch: half its arc (radians), near and far radius
var _chain_r := Vector2.ZERO
var _mats: Array[ShaderMaterial] = [] ## for set_haze
var _haze: Array[float] = []
var _vol: Array[float] = [] ## volumetric part of the haze (field fog copy), per material
var _ground: StaticBody3D ## collision of the hills, the chain and the mountains
var _rn: Array = [] ## relief noises (main thread)
var _bands := [] ## per-work-item results of _rows


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var terrain := get_parent().get_node_or_null("Terrain") as Terrain
	_field = terrain
	if terrain:
		var shift := terrain.size_m * 0.5 - designed_half
		var moved: Array[Dictionary] = []
		for L in layers:
			var M := L.duplicate()
			M.r0 += shift
			M.r1 += shift
			moved.append(M)
		layers = moved
	_rn = _relief_noises()
	# The rings you can walk out onto: the meadow's relief, and meshes fine
	# enough to show it (8 m apart at the field's edge, wider further out).
	layers[0]["relief"] = 1.0
	layers[0]["segs"] = 1440
	layers[0]["radii"] = _radii(layers[0].r0, layers[0].r1, 8.0, 1.015)
	if layers.size() > 1:
		layers[1]["relief"] = 0.7
		layers[1]["segs"] = 1080
		layers[1]["radii"] = _radii(layers[1].r0, layers[1].r1, 12.0, 1.02)
	var hill_mat := ShaderMaterial.new()
	hill_mat.shader = shader
	var tree_mat := ShaderMaterial.new()
	tree_mat.shader = shader
	tree_mat.set_shader_parameter("mode", 1)
	_scans(hill_mat)
	for m in [hill_mat, tree_mat]:
		_mats.append(m)
		_haze.append(0.0028) # the shader's default
		_vol.append(0.0)
	for li in layers.size():
		var L: Dictionary = layers[li]
		var noise := FastNoiseLite.new()
		noise.seed = noise_seed + li * 17
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = 4
		noise.fractal_gain = 0.4 # soft, rounded hills; little small-scale roughness
		noise.frequency = L.freq
		_noises.append(noise)
		_build_hills(L, noise, hill_mat, li)
		if L.trees > 0.0:
			_build_trees(L, noise, tree_mat, li)
	if not is_nan(mountain_azimuth):
		var mtn_mat := ShaderMaterial.new()
		mtn_mat.shader = shader
		mtn_mat.set_shader_parameter("mode", 2)
		_scans(mtn_mat)
		mtn_mat.set_shader_parameter("haze_density", 0.00035)
		mtn_mat.set_shader_parameter("haze_max", 0.72)
		_mats.append(mtn_mat)
		_haze.append(0.00035)
		_vol.append(0.0)
		_build_mountains(mtn_mat)
		if not chain_rows.is_empty():
			_build_chain(mtn_mat)
	if _ground:
		add_child(_ground)
	print("Horizon built in %d ms" % (Time.get_ticks_msec() - t0))


## The scanned ground (textures/CREDITS.md) for a surface's material.
func _scans(mat: ShaderMaterial) -> void:
	for n in ["cliff", "stone", "scree", "turf"]:
		for k in ["diff", "nor"]:
			mat.set_shader_parameter("%s_%s" % [n, k], load("res://worlds/shadow/terrain/textures/%s_%s.jpg" % [n, k]))


func _height(L: Dictionary, noise: FastNoiseLite, a: float, r: float, rn: Array) -> float:
	var u := clampf((r - L.r0) / (L.r1 - L.r0), 0.0, 1.0)
	# Rise from under the previous ring, crest around the middle, fall away
	# behind (hidden by the next ring).
	var profile := pow(sin(PI * u), 0.6)
	var x := cos(a) * r
	var z := sin(a) * r
	var hill := noise.get_noise_2d(x, z) * 0.5 + 0.5
	hill = smoothstep(0.15, 0.95, hill)
	var start := -30.0
	if L.r0 <= layers[0].r0:
		# always a little under the field, whatever its height there: the hills
		# come up out of it, and you walk onto them, never in under their edge
		start = edge_height
		if _field:
			start = _field.get_height(cos(a) * L.r0, sin(a) * L.r0) - EDGE_SINK
	var h := lerpf(start if u < 0.5 else -30.0, L.base + L.amp * hill, profile)
	# The meadow's own knolls and bumps on top (not at the inner edge, under the field).
	var k: float = L.get("relief", 0.0) * smoothstep(0.02, 0.18, u) * smoothstep(1.0, 0.8, u)
	if k > 0.0:
		h += _relief(rn, x, z) * k
	return h


## Knolls and bumps like the field's ground (terrain.gd: hills 13 m every
## ~220 m, detail ~1.2 m every ~30 m), plus a middle scale between them.
## Fresh noise objects per thread (they do not share well).
func _relief_noises() -> Array:
	var out := []
	for spec in [[0.0045, 4, 0], [0.013, 3, 1], [0.035, 2, 2]]:
		var n := FastNoiseLite.new()
		n.seed = noise_seed + 900 + spec[2]
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = spec[0]
		n.fractal_octaves = spec[1]
		out.append(n)
	return out


func _relief(rn: Array, x: float, z: float) -> float:
	return (rn[0] as FastNoiseLite).get_noise_2d(x, z) * knoll_height \
		+ (rn[1] as FastNoiseLite).get_noise_2d(x, z) * mid_height \
		+ (rn[2] as FastNoiseLite).get_noise_2d(x, z) * bump_height


## Radii from r0 to r1: `step` metres apart at first, each step `growth` times
## the last (fine where you walk and look closest, coarse far out); from
## `fine_to` on (if given) the steps start growing only there.
static func _radii(r0: float, r1: float, step: float, growth: float, fine_to := 0.0) -> PackedFloat32Array:
	var out := PackedFloat32Array([r0])
	var r := r0
	while r < r1:
		r = minf(r + step, r1)
		out.append(r)
		if r >= fine_to:
			step *= growth
	return out


## Rows of points, one per angle (`count` of them), computed on all cores:
## make.call(i, ctx) -> PackedVector3Array, where ctx = ctx_fn.call() is made
## once per work item (its own noise objects).
func _rows(count: int, make: Callable, ctx_fn: Callable) -> Array[PackedVector3Array]:
	var bands := 48
	_bands = []
	_bands.resize(bands)
	var work := func(b: int) -> void:
		var ctx = ctx_fn.call()
		var part: Array[PackedVector3Array] = []
		for i in range(b * count / bands, (b + 1) * count / bands):
			part.append(make.call(i, ctx))
		_bands[b] = part
	var task := WorkerThreadPool.add_group_task(work, bands, -1, true, "horizon")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var rows: Array[PackedVector3Array] = []
	for part in _bands:
		rows.append_array(part)
	_bands = []
	return rows


func _build_hills(L: Dictionary, noise: FastNoiseLite, mat: Material, li: int) -> void:
	var segs: int = L.get("segs", angular_segments)
	var radii: PackedFloat32Array = L.get("radii", PackedFloat32Array())
	if radii.is_empty():
		for ri in 29: # denser rings near the inner edge, where the slope is seen closest
			radii.append(lerpf(L.r0, L.r1, pow(ri / 28.0, 1.3)))
	var make := func(ai: int, ctx: Array) -> PackedVector3Array:
		var a := TAU * ai / segs
		var row := PackedVector3Array()
		for r in radii:
			row.append(Vector3(cos(a) * r, _height(L, ctx[0], a, r, ctx[1]), sin(a) * r))
		return row
	var ctx_fn := func() -> Array: return [noise.duplicate(), _relief_noises()]
	var rows := _rows(segs + 1, make, ctx_fn)
	_add_surface("Hills%d" % li, _grid(rows), mat)


## Woods and hedgerows: a band of tree cards on the near slope of the ring,
## at a radius that wanders slowly, switched on and off along the way.
func _build_trees(L: Dictionary, noise: FastNoiseLite, mat: Material, li: int) -> void:
	var wander := FastNoiseLite.new()
	wander.seed = noise_seed + 99 + li
	wander.frequency = 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := angular_segments
	var h: float = L.trees
	var bot := -5.0
	var arc := 0.0
	var prev := Vector3.ZERO
	var prev_s := 0.0
	for i in n + 1:
		var a := TAU * i / n
		var t := float(i) / n
		var u := 0.22 + 0.16 * wander.get_noise_1d(t * 9.0)
		var r: float = lerpf(L.r0, L.r1, u)
		var p := Vector3(cos(a) * r, _height(L, noise, a, r, _rn), sin(a) * r)
		# Woods come and go; their height ramps down at each end.
		var on := wander.get_noise_1d(t * 15.0 + 40.0) * 0.5 + 0.5
		var s := smoothstep(1.0 - L.cover, 1.0 - L.cover + 0.1, on)
		if i > 0:
			var seg := prev.distance_to(p)
			if s > 0.0 or prev_s > 0.0:
				var ta := 1.05 * prev_s
				var tb := 1.05 * s
				st.set_uv(Vector2(arc, bot / h)); st.add_vertex(prev + Vector3(0, bot, 0))
				st.set_uv(Vector2(arc + seg, bot / h)); st.add_vertex(p + Vector3(0, bot, 0))
				st.set_uv(Vector2(arc + seg, 1.05)); st.add_vertex(p + Vector3(0, h * tb, 0))
				st.set_uv(Vector2(arc, bot / h)); st.add_vertex(prev + Vector3(0, bot, 0))
				st.set_uv(Vector2(arc + seg, 1.05)); st.add_vertex(p + Vector3(0, h * tb, 0))
				st.set_uv(Vector2(arc, 1.05)); st.add_vertex(prev + Vector3(0, h * ta, 0))
			arc += seg
		prev = p
		prev_s = s
	st.generate_normals()
	_add_mesh("TreeLine%d" % li, st.commit(), mat)


## Rows of points (one row per angle, each outward along it) as one indexed
## mesh with smooth normals, and its collision in pieces (one per work item);
## built on all cores. Returns [mesh, shapes].
func _grid(rows: Array[PackedVector3Array]) -> Array:
	var n := rows.size()
	var w := rows[0].size()
	var bands := mini(48, n - 1)
	_bands = []
	_bands.resize(bands)
	var work := func(b: int) -> void:
		var a0 := b * (n - 1) / bands
		var a1 := (b + 1) * (n - 1) / bands # quads between rows a0 .. a1
		var v1 := a1 if b < bands - 1 else n # the last piece also takes the last row
		var verts := PackedVector3Array()
		var nrm := PackedVector3Array()
		verts.resize((v1 - a0) * w)
		nrm.resize((v1 - a0) * w)
		var k := 0
		for ai in range(a0, v1):
			var row := rows[ai]
			var prev := rows[maxi(ai - 1, 0)]
			var next := rows[mini(ai + 1, n - 1)]
			for ri in w:
				var across := next[ri] - prev[ri]
				var along := row[mini(ri + 1, w - 1)] - row[maxi(ri - 1, 0)]
				var nn := along.cross(across).normalized()
				verts[k] = row[ri]
				nrm[k] = -nn if nn.y < 0.0 else nn
				k += 1
		var idx := PackedInt32Array()
		idx.resize((a1 - a0) * (w - 1) * 6)
		var faces := PackedVector3Array()
		faces.resize(idx.size())
		k = 0
		for ai in range(a0, a1):
			var r0 := rows[ai]
			var r1 := rows[ai + 1]
			var a := ai * w
			var c := a + w
			for ri in w - 1:
				idx[k] = a + ri; idx[k + 1] = c + ri; idx[k + 2] = c + ri + 1
				idx[k + 3] = a + ri; idx[k + 4] = c + ri + 1; idx[k + 5] = a + ri + 1
				faces[k] = r0[ri]; faces[k + 1] = r1[ri]; faces[k + 2] = r1[ri + 1]
				faces[k + 3] = r0[ri]; faces[k + 4] = r1[ri + 1]; faces[k + 5] = r0[ri + 1]
				k += 6
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		_bands[b] = [verts, nrm, idx, shape]
	var task := WorkerThreadPool.add_group_task(work, bands, -1, true, "horizon mesh")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var verts := PackedVector3Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	var shapes := []
	for part in _bands:
		verts.append_array(part[0])
		nrm.append_array(part[1])
		idx.append_array(part[2])
		shapes.append(part[3])
	_bands = []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return [mesh, shapes]


## A surface of the horizon; with shapes (from _grid) you can walk on it
## (the tree lines are only cards).
func _add_mesh(n: String, mesh: Mesh, mat: Material, shapes := []) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 50.0
	add_child(mi)
	if shapes.is_empty():
		return
	if _ground == null:
		_ground = StaticBody3D.new()
		_ground.name = "Ground"
		_ground.collision_layer = 1
		_ground.collision_mask = 0 # into the tree at the end of _ready, all shapes at once
	for i in shapes.size():
		var col := CollisionShape3D.new()
		col.name = "%s%d" % [n, i]
		col.shape = shapes[i]
		_ground.add_child(col)


## _grid's result as a walkable surface.
func _add_surface(n: String, grid: Array, mat: Material) -> void:
	_add_mesh(n, grid[0], mat, grid[1])


# --- Mountain range -------------------------------------------------------------

## A range of real mountains far beyond the hills, centred on mountain_azimuth
## (world yaw of the direction, radians: x = -sin, z = -cos, like the camera).
## One peak stands well above the rest. Built as a polar patch of ridged noise.
func _build_mountains(mat: Material) -> void:
	var ridges := FastNoiseLite.new()
	ridges.seed = noise_seed + 301
	ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 5
	ridges.fractal_gain = 0.3 # no small steep ridges: you can climb it
	ridges.frequency = 0.00045
	_ridges = ridges
	var segs := 640 # about 13 m between points: you can walk up there too
	var radii := _radii(mountain_radius.x, mountain_radius.y, 14.0, 1.0)
	var half_span := mountain_span * 0.5
	var make := func(ai: int, ctx: Array) -> PackedVector3Array:
		var t := float(ai) / segs * 2.0 - 1.0 # -1 .. 1 across the range
		var a := mountain_azimuth + t * half_span
		var dir := Vector2(-sin(a), -cos(a))
		var row := PackedVector3Array()
		for r in radii:
			var p := dir * r
			row.append(Vector3(p.x, _mountain_height(ctx[0], t, a, r, ctx[1]), p.y))
		return row
	var ctx_fn := func() -> Array: return [ridges.duplicate(), _relief_noises()]
	_add_surface("Mountains", _grid(_rows(segs + 1, make, ctx_fn)), mat)


func _mountain_height(ridges: FastNoiseLite, t: float, a: float, r: float, rn: Array) -> float:
	var u := (r - mountain_radius.x) / (mountain_radius.y - mountain_radius.x)
	# Range body: rises out of the far hills, crests in the middle band, tapers
	# toward both ends of the arc so it does not stop abruptly.
	var across := pow(sin(PI * clampf(u, 0.0, 1.0)), 0.7)
	var along := smoothstep(1.0, 0.55, absf(t))
	var n := ridges.get_noise_2d(-sin(a) * r, -cos(a) * r) * 0.5 + 0.5
	var h := (mountain_height * (0.35 + 0.65 * n)) * across * along
	# The one high peak: a smooth cone, a little off centre.
	var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
	var pp := Vector2(-sin(pa), -cos(pa)) * peak_distance
	var d := Vector2(-sin(a) * r, -cos(a) * r).distance_to(pp) / peak_radius
	var cone := pow(maxf(1.0 - d, 0.0), 1.25)
	h += peak_height * cone * (0.8 + 0.2 * n)
	h += _relief(rn, -sin(a) * r, -cos(a) * r) * along * chain_relief
	return lerpf(-60.0, h, smoothstep(0.0, 0.08, u) * smoothstep(1.0, 0.9, u))


# --- Chain in front of the high peak ---------------------------------------------

## The summits of the chain: [position (x, z), height, foot radius], laid out
## in rows across the line of sight to the high peak, each row higher.
func _chain_summits() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed + 777
	var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
	var fwd := Vector2(-sin(pa), -cos(pa))
	var side := Vector2(-fwd.y, fwd.x)
	var out := []
	for ri in chain_rows.size():
		var row: Vector2 = chain_rows[ri]
		var n := chain_peaks + (ri % 2) # stagger rows so peaks do not line up
		for i in n:
			var s := (float(i) + 0.5) / n * 2.0 - 1.0 + rng.randf_range(-0.12, 0.12)
			var lateral := s * chain_width * 0.5
			var depth := row.x + rng.randf_range(-120.0, 120.0)
			# Peaks toward the ends of a row stay lower: the row bows down at its ends.
			var h := row.y * rng.randf_range(0.75, 1.15) * lerpf(1.0, 0.65, absf(s))
			out.append([fwd * depth + side * lateral, h, h * rng.randf_range(chain_foot.x, chain_foot.y)])
	return out


func _build_chain(mat: Material) -> void:
	var crags := FastNoiseLite.new()
	crags.seed = noise_seed + 555
	crags.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	crags.fractal_octaves = 5
	crags.fractal_gain = crag_gain
	crags.frequency = 0.0016
	_crags = crags
	var summits := _chain_summits()
	_summits = summits
	if summit_plateau:
		# the summit nearest the field, its top cut off a little below the tip
		var best: Array = summits[0]
		for sm in summits:
			if (sm[0] as Vector2).length() < (best[0] as Vector2).length():
				best = sm
		var c: Vector2 = best[0]
		plateau = Vector3(c.x, _chain_height(crags, summits, c, _rn) - plateau_cut, c.y)
	var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
	var r_near := chain_rows[0].x - 900.0
	var r_far := chain_rows[chain_rows.size() - 1].x + 1300.0
	# Arc wide enough for the whole width at the nearest row.
	var half := atan2(chain_width * 0.5 + 2000.0, r_near)
	_chain_half = half
	_chain_r = Vector2(r_near, r_far)
	# Fine enough to walk on near the field and the tower (about 7 m apart
	# there), a little coarser out toward the back rows.
	var segs := 900
	var radii := _radii(r_near, r_far, 7.0, 1.008, chain_rows[0].x + 700.0)
	var make := func(ai: int, ctx: Array) -> PackedVector3Array:
		var a := pa + (float(ai) / segs * 2.0 - 1.0) * half
		var dir := Vector2(-sin(a), -cos(a))
		var row := PackedVector3Array()
		for r in radii:
			var p := dir * r
			row.append(Vector3(p.x, _chain_height(ctx[0], summits, p, ctx[1]), p.y))
		return row
	var ctx_fn := func() -> Array: return [crags.duplicate(), _relief_noises()]
	var rows := _rows(segs + 1, make, ctx_fn)
	_add_surface("MountainChain", _grid(rows), mat)


func _chain_height(crags: FastNoiseLite, summits: Array, p: Vector2, rn: Array) -> float:
	var n := crags.get_noise_2d(p.x, p.y) * 0.5 + 0.5
	var h := -80.0 # sunk below the hills where no mountain stands
	for sm in summits:
		var d: float = p.distance_to(sm[0]) / sm[2]
		if d >= 1.0:
			continue
		# Steep near the top, long spurs at the foot; ridged noise cuts gullies.
		var cone := pow(1.0 - d, chain_cone)
		var cut: float = minf(sm[1] * crag_depth.y, crag_height) # the gullies' depth
		var m: float = cone * (sm[1] * (crag_depth.x + crag_depth.y * 0.75) + cut * (n - 0.75)) - 80.0 * (1.0 - cone)
		# Neighbouring mountains join in saddles a little above either slope.
		h = maxf(h, m) + 0.08 * maxf(0.0, minf(h, m) + 40.0) * cone
	h += _relief(rn, p.x, p.y) * chain_relief # knolls and bumps as in the field
	if plateau != Vector3.INF: # the level top for the tower
		var pd := p.distance_to(Vector2(plateau.x, plateau.z))
		# its shoulder runs out in spurs and gullies, not as an even mound
		var spur := (0.75 - n) * plateau_spurs * smoothstep(plateau_radius, plateau_radius * 1.8, pd)
		h = lerpf(h, plateau.y, smoothstep(plateau_radius * plateau_slope, plateau_radius, pd + spur))
	return h


## The height of the country beyond the field at x, z (hills, the chain in
## front of the high peak, the high range); -30 where there is nothing. For birds flying out.
func ground_height(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var a := atan2(z, x)
	var h := -30.0
	for li in _noises.size():
		var L: Dictionary = layers[li]
		if r >= L.r0 and r <= L.r1:
			h = maxf(h, _height(L, _noises[li], a, r, _rn))
	if _crags and r >= _chain_r.x and r <= _chain_r.y:
		var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
		if absf(angle_difference(atan2(-x, -z), pa)) <= _chain_half:
			h = maxf(h, _chain_height(_crags, _summits, Vector2(x, z), _rn))
	if _ridges and r >= mountain_radius.x and r <= mountain_radius.y:
		var ma := atan2(-x, -z)
		var t := angle_difference(mountain_azimuth, ma) / (mountain_span * 0.5)
		if absf(t) <= 1.0:
			h = maxf(h, _mountain_height(_ridges, t, ma, r, _rn))
	return h


## Thin the haze (k = 1: as built; less high up, where you see far).
func set_haze(k: float) -> void:
	for i in _mats.size():
		_mats[i].set_shader_parameter("haze_density", _haze[i] * k)
		_mats[i].set_shader_parameter("vol_density", _vol[i] * k)


## Give the hills, tree lines and mountains the field's own fog (the environment's fog
## density and its volumetric fog, as built), so where the field ends and the
## hills begin the haze is the same and no edge shows. The mountains get it
## too: their feet stand in the same fog band, their tops rise out of it
## (the shader thins the even fog with height).
func match_fog(density: float, vol_density: float, vol_length: float) -> void:
	for i in _mats.size(): # hills, tree lines, mountains
		_haze[i] = density
		_vol[i] = vol_density
		_mats[i].set_shader_parameter("vol_length", vol_length)
		_mats[i].set_shader_parameter("haze_max", 0.95)
	set_haze(1.0)


## Cuts holes in the walkable surfaces (and what you see of them), for a
## tunnel: every triangle that touches one of the holes, each [x, z, radius,
## y0, y1] in this node's space, and reaches into its height band y0..y1
## (all layers: a lower one runs on hidden under a higher one).
func cut_holes(holes: Array) -> void:
	if holes.is_empty():
		return
	const CELL := 32.0
	var grid := {} # Vector2i -> holes touching that cell
	for h: Array in holes:
		var lo := Vector2i(floori((h[0] - h[2]) / CELL), floori((h[1] - h[2]) / CELL))
		var hi := Vector2i(floori((h[0] + h[2]) / CELL), floori((h[1] + h[2]) / CELL))
		for cx in range(lo.x, hi.x + 1):
			for cz in range(lo.y, hi.y + 1):
				var key := Vector2i(cx, cz)
				if not grid.has(key):
					grid[key] = []
				grid[key].append(h)
	var hit := func(a3: Vector3, b3: Vector3, c3: Vector3) -> bool:
		var y0 := minf(a3.y, minf(b3.y, c3.y))
		var y1 := maxf(a3.y, maxf(b3.y, c3.y))
		var lo := Vector2i(floori(minf(a3.x, minf(b3.x, c3.x)) / CELL), floori(minf(a3.z, minf(b3.z, c3.z)) / CELL))
		var hi := Vector2i(floori(maxf(a3.x, maxf(b3.x, c3.x)) / CELL), floori(maxf(a3.z, maxf(b3.z, c3.z)) / CELL))
		var t := PackedVector2Array([Vector2(a3.x, a3.z), Vector2(b3.x, b3.z), Vector2(c3.x, c3.z)])
		for cx in range(lo.x, hi.x + 1):
			for cz in range(lo.y, hi.y + 1):
				for h: Array in grid.get(Vector2i(cx, cz), []):
					if y1 < h[3] or y0 > h[4]:
						continue
					var o := Vector2(h[0], h[1])
					if Geometry2D.is_point_in_polygon(o, t):
						return true
					for e in 3:
						if Geometry2D.get_closest_point_to_segment(o, t[e], t[(e + 1) % 3]).distance_to(o) < h[2]:
							return true
		return false
	var cut := 0
	for child in get_children():
		var mi := child as MeshInstance3D
		if mi == null or not (mi.mesh is ArrayMesh) or mi.mesh.get_surface_count() != 1:
			continue
		var ab := mi.mesh.get_aabb()
		if not _holes_near(grid, CELL, Vector2(ab.position.x, ab.position.z), Vector2(ab.end.x, ab.end.z)):
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_INDEX] == null:
			continue
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var kept := PackedInt32Array()
		kept.resize(idx.size())
		var k := 0
		for i in range(0, idx.size(), 3):
			if hit.call(v[idx[i]], v[idx[i + 1]], v[idx[i + 2]]):
				continue
			kept[k] = idx[i]; kept[k + 1] = idx[i + 1]; kept[k + 2] = idx[i + 2]
			k += 3
		if k == idx.size():
			continue
		kept.resize(k)
		arrays[Mesh.ARRAY_INDEX] = kept
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mi.mesh = mesh
	if _ground == null:
		return
	for cs in _ground.get_children():
		var shape := (cs as CollisionShape3D).shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var f := shape.get_faces()
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in f:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
		if not _holes_near(grid, CELL, lo, hi):
			continue
		var kept := PackedVector3Array()
		for i in range(0, f.size(), 3):
			if hit.call(f[i], f[i + 1], f[i + 2]):
				cut += 1
			else:
				kept.append_array([f[i], f[i + 1], f[i + 2]])
		if kept.size() != f.size():
			shape.set_faces(kept)
	print("[horizon] %d holes, %d triangles of the ground cut away" % [holes.size(), cut])


static func _holes_near(grid: Dictionary, cell: float, lo: Vector2, hi: Vector2) -> bool:
	for cx in range(floori(lo.x / cell) - 1, floori(hi.x / cell) + 2):
		for cz in range(floori(lo.y / cell) - 1, floori(hi.y / cell) + 2):
			if grid.has(Vector2i(cx, cz)):
				return true
	return false
