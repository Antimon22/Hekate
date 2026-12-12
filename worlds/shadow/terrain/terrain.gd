class_name Terrain
extends Node3D
## Procedural heightfield. One height array drives the visible chunk meshes,
## the collision shape and (from M3) grass placement, so all three always agree.
## World extent: [-size/2, +size/2] on X and Z, 1 m grid.

@export var size_m := 3072 ## must be a multiple of chunk_size
@export var chunk_size := 64
@export var noise_seed := 1337
@export var hill_height := 13.0
@export var detail_height := 1.2
@export var rim_height := 20.0 ## gentle rise at the edge; the Horizon node supplies the skyline
@export var spawn_flat_radius := 40.0
## Where the player starts: on top of a rounded hill, well back from the lake,
## for a view over the field and the water.
@export var spawn_center := Vector2(-35.0, -12.0)
@export var spawn_hill_height := 10.0
@export var spawn_hill_radius := 65.0
@export var material: Material

@export_group("Lake")
## A large lake to the right of the first view (the camera starts facing the
## moon, so "right" is roughly +X). Its basin is carved into the heightfield;
## the water surface is the Lake node (world/water/lake.gd).
@export var lake_enabled := true
@export var lake_center := Vector2(150.0, 20.0)
@export var lake_radius := 115.0 ## average; the shore is wobbled by noise
@export var lake_depth := 7.0
@export var lake_shelf := 0.04 ## bed slope just off the shore (m per m)
@export var lake_bank := 0.08 ## least rise of the ground away from the shore (m per m)
@export_group("")

var heights := PackedFloat32Array()
var side := 0 ## vertices per side (size_m + 1)
var half := 0.0
## World height of the lake surface (-INF when there is no lake).
var water_level := -INF
var _lake_noise: FastNoiseLite


func _ready() -> void:
	generate()


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	side = size_m + 1
	half = size_m * 0.5
	var ms := []
	for step: Callable in [_build_heights, _build_meshes, _build_collision, _build_blocks, _publish_heightmap]:
		var t := Time.get_ticks_msec()
		step.call()
		ms.append(Time.get_ticks_msec() - t)
	print("Terrain generated in %d ms (heights %d, meshes %d, collision %d, blocks %d, publish %d)" % ([Time.get_ticks_msec() - t0] + ms))


# --- Queries (used by gameplay and grass placement) -------------------------

## Bilinear height at world x/z.
func get_height(x: float, z: float) -> float:
	var gx := clampf(x + half, 0.0, size_m - 0.001)
	var gz := clampf(z + half, 0.0, size_m - 0.001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var i := iz * side + ix
	var h00 := heights[i]
	var h10 := heights[i + 1]
	var h01 := heights[i + side]
	var h11 := heights[i + side + 1]
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fz)


## Conservative min/max height over a square world area (for culling bounds).
func height_range(corner: Vector2, size: float) -> Vector2:
	var b0 := Vector2i(((corner + Vector2(half, half)) / BLOCK).floor())
	var b1 := Vector2i(((corner + Vector2(half + size, half + size)) / BLOCK).floor())
	var lo := INF
	var hi := -INF
	for bz in range(clampi(b0.y, 0, _blocks - 1), clampi(b1.y, 0, _blocks - 1) + 1):
		for bx in range(clampi(b0.x, 0, _blocks - 1), clampi(b1.x, 0, _blocks - 1) + 1):
			lo = minf(lo, _block_min[bz * _blocks + bx])
			hi = maxf(hi, _block_max[bz * _blocks + bx])
	return Vector2(lo, hi)


func get_normal(x: float, z: float) -> Vector3:
	var e := 0.5
	return Vector3(
		get_height(x - e, z) - get_height(x + e, z),
		2.0 * e,
		get_height(x, z - e) - get_height(x, z + e)).normalized()


# --- Generation ---------------------------------------------------------------

func _build_heights() -> void:
	var hills := FastNoiseLite.new()
	hills.seed = noise_seed
	hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	hills.frequency = 0.0045
	hills.fractal_type = FastNoiseLite.FRACTAL_FBM
	hills.fractal_octaves = 4

	var detail := FastNoiseLite.new()
	detail.seed = noise_seed + 1
	detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail.frequency = 0.035
	detail.fractal_octaves = 2

	var rim := FastNoiseLite.new()
	rim.seed = noise_seed + 2
	rim.frequency = 0.012
	rim.fractal_octaves = 3

	# The noise is sampled on coarser grids here (calls into the noise objects
	# do not run well side by side on threads) and interpolated per metre on
	# all cores: hills every 4 m (smooth cubic), detail every 2 m, rim every 8 m.
	_grids = [_noise_grid(hills, 4), _noise_grid(detail, 2), _noise_grid(rim, 8)]
	_bands = []
	_bands.resize(BANDS)
	_parallel(_height_band, BANDS)
	heights = PackedFloat32Array()
	for b in _bands:
		heights.append_array(b)
	_bands = []
	_grids = []
	var w := _carve_lake()
	# Field level stays near 0 (the spawn hill rises above it): the ground fog
	# layer (night_env fog_height) is set for that level.
	var h0 := _raw_height(spawn_center.x, spawn_center.y) - spawn_hill_height
	for i in heights.size():
		heights[i] -= h0
	water_level = w - h0
	RenderingServer.global_shader_parameter_set("fx_water_level", water_level)
	_publish_lake_mask()


const BANDS := 64 ## work items for the threaded passes
var _grids: Array[PackedFloat32Array] = [] ## coarse noise grids (hills, detail, rim)
var _bands := [] ## per-band results of a threaded pass


## Noise sampled every `step` metres over the terrain, with a margin for the
## cubic interpolation (one row/column before, two after).
func _noise_grid(noise: FastNoiseLite, step: int) -> PackedFloat32Array:
	var n := size_m / step + 4
	var g := PackedFloat32Array()
	g.resize(n * n)
	var k := 0
	for j in n:
		var z := (j - 1) * step - half
		for i in n:
			g[k] = noise.get_noise_2d((i - 1) * step - half, z)
			k += 1
	return g



## Runs fn(0 .. count-1) on the worker threads and waits for all of them.
func _parallel(fn: Callable, count: int) -> void:
	var task := WorkerThreadPool.add_group_task(fn, count, -1, true, "terrain")
	WorkerThreadPool.wait_for_group_task_completion(task)


## Rows [b*side/BANDS, (b+1)*side/BANDS) of the raw heightfield (before the lake).
func _height_band(b: int) -> void:
	var gh := _grids[0]
	var gd := _grids[1]
	var gr := _grids[2]
	var nh := size_m / 4 + 4
	var nd := size_m / 2 + 4
	var nr := size_m / 8 + 4
	# Everything in locals and the lookups inlined: member reads and passing
	# the arrays to functions per vertex make the threads wait on each other.
	var sd := side
	var hf := half
	var sc := spawn_center
	var hill_h := hill_height
	var det_h := detail_height
	var flat_r := spawn_flat_radius
	var sh_h := spawn_hill_height
	var sh_r := spawn_hill_radius
	var rim_h := rim_height
	var z0 := b * sd / BANDS
	var z1 := (b + 1) * sd / BANDS
	var out := PackedFloat32Array()
	out.resize((z1 - z0) * sd)
	var k := 0
	for iz in range(z0, z1):
		var z := iz - hf
		# Rows of the hill grid around this z (cubic across them below).
		var hz := iz >> 2
		var tz := (iz & 3) * 0.25
		var dz := iz >> 1
		var fdz := (iz & 1) * 0.5
		var rz := iz >> 3
		var frz := (iz & 7) * 0.125
		for ix in sd:
			var x := ix - hf
			var d := sqrt(x * x + z * z)
			var ds := Vector2(x, z).distance_to(sc)
			# Hills: Catmull-Rom on the 4 m grid (no creases along its lines).
			var hx := ix >> 2
			var tx := (ix & 3) * 0.25
			var i := hz * nh + hx
			var a0 := gh[i]; var a1 := gh[i + 1]; var a2 := gh[i + 2]; var a3 := gh[i + 3]
			var r0 := a1 + 0.5 * tx * (a2 - a0 + tx * (2.0 * a0 - 5.0 * a1 + 4.0 * a2 - a3 + tx * (3.0 * (a1 - a2) + a3 - a0)))
			i += nh
			a0 = gh[i]; a1 = gh[i + 1]; a2 = gh[i + 2]; a3 = gh[i + 3]
			var r1 := a1 + 0.5 * tx * (a2 - a0 + tx * (2.0 * a0 - 5.0 * a1 + 4.0 * a2 - a3 + tx * (3.0 * (a1 - a2) + a3 - a0)))
			i += nh
			a0 = gh[i]; a1 = gh[i + 1]; a2 = gh[i + 2]; a3 = gh[i + 3]
			var r2 := a1 + 0.5 * tx * (a2 - a0 + tx * (2.0 * a0 - 5.0 * a1 + 4.0 * a2 - a3 + tx * (3.0 * (a1 - a2) + a3 - a0)))
			i += nh
			a0 = gh[i]; a1 = gh[i + 1]; a2 = gh[i + 2]; a3 = gh[i + 3]
			var r3 := a1 + 0.5 * tx * (a2 - a0 + tx * (2.0 * a0 - 5.0 * a1 + 4.0 * a2 - a3 + tx * (3.0 * (a1 - a2) + a3 - a0)))
			var hills := r1 + 0.5 * tz * (r2 - r0 + tz * (2.0 * r0 - 5.0 * r1 + 4.0 * r2 - r3 + tz * (3.0 * (r1 - r2) + r3 - r0)))
			# Detail (2 m grid) and rim (8 m grid): bilinear.
			var j := (dz + 1) * nd + (ix >> 1) + 1
			var fx := (ix & 1) * 0.5
			var det := lerpf(lerpf(gd[j], gd[j + 1], fx), lerpf(gd[j + nd], gd[j + nd + 1], fx), fdz)
			j = (rz + 1) * nr + (ix >> 3) + 1
			fx = (ix & 7) * 0.125
			var rim := lerpf(lerpf(gr[j], gr[j + 1], fx), lerpf(gr[j + nr], gr[j + nr + 1], fx), frz)
			var h := hills * hill_h + det * det_h
			# Gentler ground around spawn.
			h *= lerpf(0.25, 1.0, smoothstep(0.0, flat_r, ds))
			# The spawn hill: a smooth dome with a broad, gentle top.
			var hd := minf(ds / sh_r, 1.0)
			h += sh_h * (0.5 + 0.5 * cos(PI * hd)) * (1.0 - 0.15 * hd)
			# Ring of taller hills near the edge; noisy so it reads as a skyline.
			var r := smoothstep(hf * 0.55, hf * 0.98, d)
			h += r * r * rim_h * (0.65 + 0.35 * rim)
			out[k] = h
			k += 1
	_bands[b] = out


# --- Lake ---------------------------------------------------------------------

## Distance from the lake centre in units of the (noisy) shore radius:
## < 1 is water, 1 is the shoreline.
func lake_dn(x: float, z: float) -> float:
	if not lake_enabled:
		return INF
	var p := Vector2(x, z) - lake_center
	var l := p.length()
	if l < 0.001:
		return 0.0
	var d := p / l
	# Sampled on circles, so the shore closes on itself: a few big lobes and bays.
	var r := lake_radius * (1.0
		+ 0.26 * _lake_noise.get_noise_2d(d.x * 60.0, d.y * 60.0)
		+ 0.07 * _lake_noise.get_noise_2d(d.x * 220.0 + 500.0, d.y * 220.0))
	return l / r


## Shapes the basin and returns the water level (before the spawn offset).
## Ground profile across the shore: a shelf, then the deep bowl inside;
## outside, the bank rises at least lake_bank so the water never spills.
func _carve_lake() -> float:
	if not lake_enabled:
		return -INF
	_lake_noise = FastNoiseLite.new()
	_lake_noise.seed = noise_seed + 7
	_lake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_lake_noise.frequency = 0.01
	_lake_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	var bed_noise := FastNoiseLite.new()
	bed_noise.seed = noise_seed + 8
	bed_noise.frequency = 0.03

	# Water sits a little below the mean ground height along the shoreline.
	var w := 0.0
	var n := 96
	for i in n:
		var d := Vector2.from_angle(i * TAU / n)
		var lo := 0.0
		var hi := lake_radius * 2.0
		for _s in 20: # bisect for the shoreline along this ray
			var m := (lo + hi) * 0.5
			var q := lake_center + d * m
			if lake_dn(q.x, q.y) < 1.0: lo = m
			else: hi = m
		var s := lake_center + d * lo
		w += _raw_height(s.x, s.y)
	w = w / n - 0.6

	var reach := lake_radius * 1.4 * 1.5 # largest radius the noise allows, plus the bank band
	var x0 := clampi(int(lake_center.x - reach + half), 0, side - 1)
	var x1 := clampi(int(lake_center.x + reach + half), 0, side - 1)
	var z0 := clampi(int(lake_center.y - reach + half), 0, side - 1)
	var z1 := clampi(int(lake_center.y + reach + half), 0, side - 1)
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var x := ix - half
			var z := iz - half
			var dn := lake_dn(x, z)
			if dn > 1.5:
				continue
			var i := iz * side + ix
			var h := heights[i]
			if dn < 1.0:
				var bed := w - (1.0 - dn) * lake_radius * lake_shelf \
					- lake_depth * smoothstep(0.9, 0.3, dn)
				bed += bed_noise.get_noise_2d(x, z) * 0.6 * smoothstep(0.97, 0.8, dn)
				heights[i] = minf(bed, w - 0.05)
			else:
				var bank := w + (dn - 1.0) * lake_radius * lake_bank
				heights[i] = lerpf(bank, h, smoothstep(1.06, 1.5, dn))
	return w


## Lake mask for the shaders (2 m texels over the whole terrain):
## R = the basin itself (no grass under the water), G = the shore zone (rushes).
## Without it every hollow below the water level would go bare.
func _publish_lake_mask() -> void:
	var res := 2
	var n := size_m / res + 1
	var data := PackedByteArray()
	data.resize(n * n * 2)
	# Zero (no lake) beyond the widest the shore can wobble out; only the box
	# around the lake is worked out.
	var reach := lake_radius * 1.4 * 1.35 + res if lake_enabled else -1.0
	var x0 := clampi(int((lake_center.x - reach + half) / res), 0, n)
	var x1 := clampi(int((lake_center.x + reach + half) / res) + 1, 0, n)
	var z0 := clampi(int((lake_center.y - reach + half) / res), 0, n)
	var z1 := clampi(int((lake_center.y + reach + half) / res) + 1, 0, n)
	for iz in range(z0, z1):
		for ix in range(x0, x1):
			var dn := lake_dn(ix * res - half, iz * res - half)
			var k := (iz * n + ix) * 2
			data[k] = int(255.0 * (1.0 - smoothstep(1.02, 1.12, dn)))
			data[k + 1] = int(255.0 * (1.0 - smoothstep(1.0, 1.35, dn)))
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RG8, data)
	RenderingServer.global_shader_parameter_set("fx_lake_mask", ImageTexture.create_from_image(img))


func _raw_height(x: float, z: float) -> float:
	var ix := clampi(int(round(x + half)), 0, side - 1)
	var iz := clampi(int(round(z + half)), 0, side - 1)
	return heights[iz * side + ix]


func _build_meshes() -> void:
	var chunks := size_m / chunk_size
	var cs1 := chunk_size + 1
	# Index buffer is identical for every chunk.
	var indices := PackedInt32Array()
	indices.resize(chunk_size * chunk_size * 6)
	var k := 0
	for z in chunk_size:
		for x in chunk_size:
			var a := z * cs1 + x
			var b := a + 1
			var c := a + cs1
			var d := c + 1
			# Alternate the diagonal for a less regular look.
			if (x + z) % 2 == 0:
				indices[k] = a; indices[k + 1] = b; indices[k + 2] = d
				indices[k + 3] = a; indices[k + 4] = d; indices[k + 5] = c
			else:
				indices[k] = a; indices[k + 1] = b; indices[k + 2] = c
				indices[k + 3] = b; indices[k + 4] = d; indices[k + 5] = c
			k += 6

	# Vertex arrays for each row of chunks on the worker threads; meshes here.
	_bands = []
	_bands.resize(chunks)
	_parallel(_chunk_row, chunks)
	for cz in chunks:
		for cx in chunks:
			var arrays: Array = _bands[cz][cx]
			arrays[Mesh.ARRAY_INDEX] = indices
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, material)
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.mesh = mesh
			add_child(mi)
	_bands = []


## Mesh arrays (vertex, normal, uv; index added later) for the chunks of row cz.
func _chunk_row(cz: int) -> void:
	var cs1 := chunk_size + 1
	var hs := heights # one local reference: member reads per vertex stall the threads
	var sd := side
	var hf := half
	var inv := 1.0 / size_m
	var row := []
	for cx in size_m / chunk_size:
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		verts.resize(cs1 * cs1)
		normals.resize(cs1 * cs1)
		uvs.resize(cs1 * cs1)
		var j := 0
		for z in cs1:
			var iz := cz * chunk_size + z
			for x in cs1:
				var ix := cx * chunk_size + x
				var i := iz * sd + ix
				verts[j] = Vector3(ix - hf, hs[i], iz - hf)
				# Same as _grid_normal(), inlined.
				var l := hs[i - 1] if ix > 0 else hs[i]
				var r := hs[i + 1] if ix < sd - 1 else hs[i]
				var d := hs[i - sd] if iz > 0 else hs[i]
				var u := hs[i + sd] if iz < sd - 1 else hs[i]
				normals[j] = Vector3(l - r, 2.0, d - u).normalized()
				uvs[j] = Vector2(ix * inv, iz * inv)
				j += 1
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		row.append(arrays)
	_bands[cz] = row


func _grid_normal(ix: int, iz: int) -> Vector3:
	var l := heights[iz * side + maxi(ix - 1, 0)]
	var r := heights[iz * side + mini(ix + 1, side - 1)]
	var d := heights[maxi(iz - 1, 0) * side + ix]
	var u := heights[mini(iz + 1, side - 1) * side + ix]
	return Vector3(l - r, 2.0, d - u).normalized()


const BLOCK := 16
var _blocks := 0
var _block_min := PackedFloat32Array()
var _block_max := PackedFloat32Array()


func _build_blocks() -> void:
	_blocks = size_m / BLOCK
	_block_min.resize(_blocks * _blocks)
	_block_max.resize(_blocks * _blocks)
	_bands = []
	_bands.resize(_blocks)
	_parallel(_block_row, _blocks)
	for bz in _blocks:
		for bx in _blocks:
			_block_min[bz * _blocks + bx] = _bands[bz][0][bx]
			_block_max[bz * _blocks + bx] = _bands[bz][1][bx]
	_bands = []


func _block_row(bz: int) -> void:
	var lo_row := PackedFloat32Array()
	var hi_row := PackedFloat32Array()
	lo_row.resize(_blocks)
	hi_row.resize(_blocks)
	for bx in _blocks:
		var lo := INF
		var hi := -INF
		for z in range(bz * BLOCK, bz * BLOCK + BLOCK + 1):
			for x in range(bx * BLOCK, bx * BLOCK + BLOCK + 1):
				var h := heights[z * side + x]
				lo = minf(lo, h)
				hi = maxf(hi, h)
		lo_row[bx] = lo
		hi_row[bx] = hi
	_bands[bz] = [lo_row, hi_row]


## Share the heightfield with every shader via the effect bus.
func _publish_heightmap() -> void:
	var img := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	RenderingServer.global_shader_parameter_set("fx_height_map", ImageTexture.create_from_image(img))
	RenderingServer.global_shader_parameter_set("fx_terrain_size", float(size_m))


func _build_collision() -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = side
	shape.map_depth = side
	shape.map_data = heights
	var col := CollisionShape3D.new()
	col.shape = shape
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(col)
	add_child(body)
