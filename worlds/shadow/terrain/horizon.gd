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
@export var edge_height := 12.0 ## where the first ring starts (under the field's rim)
## The radii above are laid out for a field this wide (half its side, m), the
## first ring starting just inside its edge. A different Terrain (the sibling
## node "Terrain") pushes all rings out or in by the difference.
@export var designed_half := 768.0
@export var shader: Shader = preload("res://worlds/shadow/terrain/horizon.gdshader")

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
## Cut the chain's summit nearest the field down to a level top (for the
## tower): its middle and height end up in `plateau`.
@export var summit_plateau := true
@export var plateau_radius := 55.0 ## flat this far round the middle, sloping back by 2x
@export_group("")

## The flattened summit: x, z = its middle, y = its height. INF = none.
var plateau := Vector3.INF
var _noises: Array[FastNoiseLite] = [] ## per hill ring
var _crags: FastNoiseLite
var _summits: Array = []
var _chain_half := 0.0 ## the chain patch: half its arc (radians), near and far radius
var _chain_r := Vector2.ZERO
var _mats: Array[ShaderMaterial] = [] ## for set_haze
var _haze: Array[float] = []
var _vol: Array[float] = [] ## volumetric part of the haze (field fog copy), per material
var _ground: StaticBody3D ## collision of the hills, the chain and the mountains


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var terrain := get_parent().get_node_or_null("Terrain") as Terrain
	if terrain:
		var shift := terrain.size_m * 0.5 - designed_half
		var moved: Array[Dictionary] = []
		for L in layers:
			var M := L.duplicate()
			M.r0 += shift
			M.r1 += shift
			moved.append(M)
		layers = moved
	var hill_mat := ShaderMaterial.new()
	hill_mat.shader = shader
	var tree_mat := ShaderMaterial.new()
	tree_mat.shader = shader
	tree_mat.set_shader_parameter("mode", 1)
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
		mtn_mat.set_shader_parameter("haze_density", 0.00035)
		mtn_mat.set_shader_parameter("haze_max", 0.72)
		_mats.append(mtn_mat)
		_haze.append(0.00035)
		_vol.append(0.0)
		_build_mountains(mtn_mat)
		if not chain_rows.is_empty():
			_build_chain(mtn_mat)
	print("Horizon built in %d ms" % (Time.get_ticks_msec() - t0))


func _height(L: Dictionary, noise: FastNoiseLite, a: float, r: float) -> float:
	var u := clampf((r - L.r0) / (L.r1 - L.r0), 0.0, 1.0)
	# Rise from under the previous ring, crest around the middle, fall away
	# behind (hidden by the next ring).
	var profile := pow(sin(PI * u), 0.6)
	var hill := noise.get_noise_2d(cos(a) * r, sin(a) * r) * 0.5 + 0.5
	hill = smoothstep(0.15, 0.95, hill)
	var start: float = edge_height if L.r0 <= layers[0].r0 else -30.0
	return lerpf(start if u < 0.5 else -30.0, L.base + L.amp * hill, profile)


func _build_hills(L: Dictionary, noise: FastNoiseLite, mat: Material, li: int) -> void:
	var radial := 28
	var rows: Array[PackedVector3Array] = []
	for ai in angular_segments + 1:
		var a := TAU * ai / angular_segments
		var row := PackedVector3Array()
		for ri in radial + 1:
			# Denser rings near the inner edge, where the slope is seen closest.
			var u := pow(float(ri) / radial, 1.3)
			var r: float = lerpf(L.r0, L.r1, u)
			row.append(Vector3(cos(a) * r, _height(L, noise, a, r), sin(a) * r))
		rows.append(row)
	_add_mesh("Hills%d" % li, _grid(rows), mat, true)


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
		var p := Vector3(cos(a) * r, _height(L, noise, a, r), sin(a) * r)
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
## mesh with smooth normals.
func _grid(rows: Array[PackedVector3Array]) -> ArrayMesh:
	var w := rows[0].size()
	var verts := PackedVector3Array()
	for row in rows:
		verts.append_array(row)
	var idx := PackedInt32Array()
	idx.resize((rows.size() - 1) * (w - 1) * 6)
	var k := 0
	for ai in rows.size() - 1:
		var a := ai * w
		var b := a + w
		for ri in w - 1:
			idx[k] = a + ri; idx[k + 1] = b + ri; idx[k + 2] = b + ri + 1
			idx[k + 3] = a + ri; idx[k + 4] = b + ri + 1; idx[k + 5] = a + ri + 1
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var raw := ArrayMesh.new()
	raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var st := SurfaceTool.new()
	st.create_from(raw, 0)
	st.generate_normals()
	return st.commit()


func _add_mesh(n: String, mesh: Mesh, mat: Material, solid := false) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 50.0
	add_child(mi)
	if not solid: # the tree lines are only cards; hills and mountains you can walk on
		return
	if _ground == null:
		_ground = StaticBody3D.new()
		_ground.name = "Ground"
		_ground.collision_layer = 1
		_ground.collision_mask = 0
		add_child(_ground)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(mesh.get_faces())
	var col := CollisionShape3D.new()
	col.name = n
	col.shape = shape
	_ground.add_child(col)


# --- Mountain range -------------------------------------------------------------

## A range of real mountains far beyond the hills, centred on mountain_azimuth
## (world yaw of the direction, radians: x = -sin, z = -cos, like the camera).
## One peak stands well above the rest. Built as a polar patch of ridged noise.
func _build_mountains(mat: Material) -> void:
	var ridges := FastNoiseLite.new()
	ridges.seed = noise_seed + 301
	ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 6
	ridges.fractal_gain = 0.5
	ridges.frequency = 0.00045
	var segs := 360
	var radial := 96
	var half_span := mountain_span * 0.5
	var rows: Array[PackedVector3Array] = []
	for ai in segs + 1:
		var t := float(ai) / segs * 2.0 - 1.0 # -1 .. 1 across the range
		var a := mountain_azimuth + t * half_span
		var dir := Vector2(-sin(a), -cos(a))
		var row := PackedVector3Array()
		for ri in radial + 1:
			var r := lerpf(mountain_radius.x, mountain_radius.y, float(ri) / radial)
			var p := dir * r
			row.append(Vector3(p.x, _mountain_height(ridges, t, a, r), p.y))
		rows.append(row)
	_add_mesh("Mountains", _grid(rows), mat, true)


func _mountain_height(ridges: FastNoiseLite, t: float, a: float, r: float) -> float:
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
	var cone := pow(maxf(1.0 - d, 0.0), 1.6)
	h += peak_height * cone * (0.8 + 0.2 * n)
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
			out.append([fwd * depth + side * lateral, h, h * rng.randf_range(1.9, 2.5)])
	return out


func _build_chain(mat: Material) -> void:
	var crags := FastNoiseLite.new()
	crags.seed = noise_seed + 555
	crags.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	crags.fractal_octaves = 5
	crags.fractal_gain = 0.5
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
		plateau = Vector3(c.x, _chain_height(crags, summits, c) - 12.0, c.y)
	var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
	var r_near := chain_rows[0].x - 900.0
	var r_far := chain_rows[chain_rows.size() - 1].x + 1300.0
	# Arc wide enough for the whole width at the nearest row.
	var half := atan2(chain_width * 0.5 + 2000.0, r_near)
	_chain_half = half
	_chain_r = Vector2(r_near, r_far)
	# Fine enough to walk on (about 10 m by 15 m near the tower).
	var segs := 640
	var radial := 260
	var rows: Array[PackedVector3Array] = []
	for ai in segs + 1:
		var a := pa + (float(ai) / segs * 2.0 - 1.0) * half
		var dir := Vector2(-sin(a), -cos(a))
		var row := PackedVector3Array()
		for ri in radial + 1:
			var r := lerpf(r_near, r_far, float(ri) / radial)
			var p := dir * r
			row.append(Vector3(p.x, _chain_height(crags, summits, p), p.y))
		rows.append(row)
	_add_mesh("MountainChain", _grid(rows), mat, true)


func _chain_height(crags: FastNoiseLite, summits: Array, p: Vector2) -> float:
	var n := crags.get_noise_2d(p.x, p.y) * 0.5 + 0.5
	var h := -80.0 # sunk below the hills where no mountain stands
	for sm in summits:
		var d: float = p.distance_to(sm[0]) / sm[2]
		if d >= 1.0:
			continue
		# Steep near the top, long spurs at the foot; ridged noise cuts gullies.
		var cone := pow(1.0 - d, 1.7)
		var m: float = sm[1] * cone * (0.5 + 0.8 * n) - 80.0 * (1.0 - cone)
		# Neighbouring mountains join in saddles a little above either slope.
		h = maxf(h, m) + 0.08 * maxf(0.0, minf(h, m) + 40.0) * cone
	if plateau != Vector3.INF: # the level top for the tower
		var k := smoothstep(plateau_radius * 2.0, plateau_radius, p.distance_to(Vector2(plateau.x, plateau.z)))
		h = lerpf(h, plateau.y, k)
	return h


## The height of the country beyond the field at x, z (hills, the chain in
## front of the high peak); -30 where there is nothing. For birds flying out.
func ground_height(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var a := atan2(z, x)
	var h := -30.0
	for li in _noises.size():
		var L: Dictionary = layers[li]
		if r >= L.r0 and r <= L.r1:
			h = maxf(h, _height(L, _noises[li], a, r))
	if _crags and r >= _chain_r.x and r <= _chain_r.y:
		var pa := mountain_azimuth + peak_offset * mountain_span * 0.5
		if absf(angle_difference(atan2(-x, -z), pa)) <= _chain_half:
			h = maxf(h, _chain_height(_crags, _summits, Vector2(x, z)))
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
