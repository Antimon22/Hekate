extends Node3D
## A StoneTower's ornament and its neighbour, built with the tower's stone
## helpers: four turrets corbelled out from the wall, rising over the
## glass roof; eight stepped buttresses down the facade, a gargoyle on every
## step; hooded statues on the coping; urns with small fires on the parapet;
## and (if the tower wants it, a second instance turned to twin_angle) a second round tower, seven storeys lower, joined to
## the main tower by three bridges on a common pier. Only to look at.

var tower: StoneTower ## the tower it decorates: its helpers build the stone
## Only the second tower and its bridges (the tower turns this node to its
## twin_angle); otherwise everything else.
var twin_only := false

## Over pillars of the ground floor's arcade (degrees, 0 = -Z).
const TURRETS := [45.0, 135.0, 225.0, 315.0]
const TURRET_R := 2.3
const TURRET_FOOT := -16.0 ## the corbel below ends here
const TURRET_TOP := 11.0 ## the machicolation starts here
const BUTTRESSES := 8 ## at 22.5°, 67.5°, ...
## Each step of a buttress: [top, depth out of the wall, width].
const STEPS := [[-90.0, 4.2, 2.6], [-54.0, 3.2, 2.2], [-24.0, 2.3, 1.8]]
## the second tower stands toward +Z, tower.twin_dist from the axis
const TWIN_R := 11.0
const TWIN_LOWER := 7 ## storeys fewer than the main tower
const BRIDGE_W := 3.6
## Bridges at the floors of these storeys (y = -STOREY * k); the first one
## reaches the second tower's top.
const BRIDGES := [7, 12, 17]

var storey: float
var slab: float
var basements: int
var facade_wall: float
var arch_ring: float
var roof_base: float
var rng := RandomNumberGenerator.new()
var stone: ShaderMaterial
var dark: ShaderMaterial
var outer: ShaderMaterial ## the outside: the tower's outer_tint
var slate := StandardMaterial3D.new()
var iron := StandardMaterial3D.new()
var shadow := StandardMaterial3D.new() ## inside doorways
var glow := StandardMaterial3D.new() ## lit windows
var bottom: float
var orn := SurfaceTool.new() ## all the boxy ornament in stone
var gar := SurfaceTool.new() ## the gargoyles, darker
var body := StaticBody3D.new() ## so crows can land on it


func _ready() -> void:
	storey = StoneTower.STOREY
	slab = StoneTower.SLAB
	basements = StoneTower.BASEMENTS
	facade_wall = StoneTower.FACADE_WALL
	arch_ring = StoneTower.ARCH_RING
	roof_base = StoneTower.ROOF_BASE
	rng.seed = 4711
	stone = tower._rock(0.9, 0.9)
	dark = tower.outer_rock(0.65, 0.5, 1.4)
	outer = tower.outer_rock(0.9, 0.9)
	slate.albedo_color = Color(0.12, 0.13, 0.16)
	slate.roughness = 0.65
	iron.albedo_color = Color(0.1, 0.09, 0.09)
	iron.metallic = 0.6
	iron.roughness = 0.5
	shadow.albedo_color = Color(0.015, 0.015, 0.02)
	shadow.roughness = 1.0
	glow.albedo_color = Color(0.05, 0.03, 0.02)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.58, 0.25)
	glow.emission_energy_multiplier = 1.6
	bottom = -basements * storey - slab
	body.name = "Ornament"
	add_child(body)
	orn.begin(Mesh.PRIMITIVE_TRIANGLES)
	gar.begin(Mesh.PRIMITIVE_TRIANGLES)
	if twin_only:
		_twin()
		_bridges()
	else:
		for a in TURRETS:
			_turret(deg_to_rad(a))
		for i in BUTTRESSES:
			_buttress(TAU * (i + 0.5) / BUTTRESSES)
		for i in 12:
			var a := TAU * (i + 0.5) / 12.0 # over a pillar
			if not _near_turret(a):
				_statue(a)
		for deg in tower.urn_angles: # not where doors stand
			_urn(deg_to_rad(deg))
	tower._mesh(orn.commit(), outer, Vector3.ZERO, self)
	tower._mesh(gar.commit(), dark, Vector3.ZERO, self)


func _near_turret(a: float) -> bool:
	for t in TURRETS:
		if absf(angle_difference(a, deg_to_rad(t))) < 0.1:
			return true
	return false


static func _dir(a: float) -> Vector3:
	return Vector3(sin(a), 0.0, -cos(a))


## Sideways along the wall at angle a (to the right looking out).
static func _side(a: float) -> Vector3:
	return Vector3(cos(a), 0.0, sin(a))


## A box of stone (own tint) placed by xf.
func _box(st: SurfaceTool, xf: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	var axes: Array[Vector3] = [Vector3.RIGHT * h.x, Vector3.UP * h.y, Vector3.BACK * h.z]
	st.set_color(Color(rng.randf(), 0.0, 0.0))
	for f in [[0, 1, 2], [1, 0, 2], [2, 0, 1]]:
		for sgn in [-1.0, 1.0]:
			var n: Vector3 = axes[f[0]] * sgn
			var u: Vector3 = axes[f[1]]
			var v: Vector3 = axes[f[2]]
			tower._quad(st, xf * (n - u - v), xf * (n + u - v), xf * (n + u + v), xf * (n - u + v),
				(xf.basis * n).normalized())


## Facing out of the tower at angle a (local +Z outward, +Y up), at pos.
static func _facing(a: float, pos: Vector3, s := 1.0) -> Transform3D:
	return Transform3D(Basis(-_side(a), Vector3.UP, _dir(a)).scaled(Vector3.ONE * s), pos)


func _part(xf: Transform3D, pos: Vector3, size: Vector3, st: SurfaceTool = null, rot := Vector3.ZERO) -> void:
	if st == null:
		st = orn
	_box(st, xf * Transform3D(Basis.from_euler(rot), pos), size)


func _cyl(top: float, bot: float, h: float, pos: Vector3, mat: Material, segs := 32) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bot
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return tower._mesh(c, mat, pos, self)


func _collide(shape: Shape3D, pos: Vector3, yaw := 0.0) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	cs.rotation.y = yaw
	body.add_child(cs)


# --- turrets --------------------------------------------------------------

## A round turret stuck to the wall at angle a: a stepped corbel, the shaft
## with string courses and a few lit slits, a machicolated parapet with
## merlons, a slate cone with an iron finial.
func _turret(a: float) -> void:
	var c := _dir(a) * (facade_wall + 2.0)
	var r := TURRET_R
	# the corbel: stepped rings narrowing down into the wall
	for i in 5:
		var rr := r + 0.12 - i * 0.42
		_cyl(rr, rr - 0.3, 0.75, c + Vector3.UP * (TURRET_FOOT - 0.375 - i * 0.75), outer)
	_cyl(r, r, TURRET_TOP - TURRET_FOOT, c + Vector3.UP * (TURRET_TOP + TURRET_FOOT) * 0.5, outer, 40)
	var y := TURRET_FOOT + 4.0
	while y < TURRET_TOP - 1.0:
		_cyl(r + 0.12, r + 0.12, 0.28, c + Vector3.UP * y, outer, 40)
		y += 6.0
	# lit slits, on the side facing out
	for k in 5:
		var wy := TURRET_FOOT + 2.5 + k * 5.4
		var wa := a + (k % 3 - 1) * 0.7
		if rng.randf() < 0.3:
			continue
		var w := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.22, 1.1, 0.12)
		w.mesh = bm
		w.material_override = glow
		add_child(w)
		var at := c + _dir(wa) * (r - 0.03) + Vector3.UP * wy
		w.transform = Transform3D(Basis.looking_at(_dir(wa)), at)
	# machicolation: corbels, a wider ring, merlons
	for i in 14:
		var b := TAU * i / 14.0
		_part(_facing(b, c + _dir(b) * (r + 0.18) + Vector3.UP * (TURRET_TOP + 0.3)),
			Vector3.ZERO, Vector3(0.3, 0.6, 0.45))
	_cyl(r + 0.45, r + 0.45, 0.55, c + Vector3.UP * (TURRET_TOP + 0.875), outer, 40)
	for i in 10:
		var b := TAU * (i + 0.5) / 10.0
		_part(_facing(b, c + _dir(b) * (r + 0.2) + Vector3.UP * (TURRET_TOP + 1.65)),
			Vector3.ZERO, Vector3(0.85, 1.0, 0.45))
	# the slate cone and its finial
	var cone_h := 7.5
	_cyl(0.03, r + 0.15, cone_h, c + Vector3.UP * (TURRET_TOP + 1.15 + cone_h * 0.5), slate, 40)
	var tip := c + Vector3.UP * (TURRET_TOP + 1.15 + cone_h)
	_cyl(0.04, 0.06, 1.4, tip + Vector3.UP * 0.5, iron, 8)
	var ball := SphereMesh.new()
	ball.radius = 0.13
	ball.height = 0.26
	tower._mesh(ball, iron, tip + Vector3.UP * 0.25, self)
	var cyl := CylinderShape3D.new()
	cyl.radius = r + 0.45
	cyl.height = TURRET_TOP + 1.15 + cone_h * 0.4 - TURRET_FOOT
	_collide(cyl, c + Vector3.UP * (TURRET_FOOT + cyl.height * 0.5))


# --- buttresses and gargoyles -----------------------------------------------

## A buttress down the facade at angle a: three steps, each narrower, in
## courses of stone; a sloped weathering on each step and a gargoyle
## crouching on it, spitting out.
func _buttress(a: float) -> void:
	var dir := _dir(a)
	var side := _side(a)
	var wall: float = facade_wall - 0.3 # sunk a little into the wall
	# on a plinth it runs down until a terrace is wide enough to take its foot
	var y0 := minf(bottom, tower.plinth_y(wall + STEPS[0][1]))
	for s in STEPS.size():
		var top: float = STEPS[s][0]
		var depth: float = STEPS[s][1]
		var width: float = STEPS[s][2]
		var n := int(round((top - y0) / 1.2))
		var h := (top - y0) / n
		for k in n:
			var c := dir * (wall + depth * 0.5) + Vector3.UP * (y0 + h * (k + 0.5))
			c += side * rng.randf_range(-0.03, 0.03)
			tower._stone(orn, c, side, Vector3(width * rng.randf_range(0.98, 1.02), h - 0.03, depth), rng)
		# the weathering: up to the next step's face (or the wall)
		var next: float = STEPS[s + 1][1] if s + 1 < STEPS.size() else 0.3
		_weathering(dir, side, wall + next, wall + depth, top, (depth - next) * 0.8 + 0.4, width)
		var g := dir * (wall + depth - 0.35) + Vector3.UP * (top + 0.35)
		_gargoyle(_facing(a, g, 1.3))
		var box := BoxShape3D.new()
		box.size = Vector3(width, top - y0, depth)
		_collide(box, dir * (wall + depth * 0.5) + Vector3.UP * (y0 + top) * 0.5, -a)
		y0 = top


## A wedge sloping up from r1 (outer, at y) to r0 (inner, at y + rise).
func _weathering(dir: Vector3, side: Vector3, r0: float, r1: float, y: float, rise: float, width: float) -> void:
	orn.set_color(Color(rng.randf(), 0.0, 0.0))
	var w := side * (width * 0.5 + 0.06)
	var ob := dir * (r1 + 0.08) + Vector3.UP * y
	var ib := dir * r0 + Vector3.UP * y
	var it := dir * r0 + Vector3.UP * (y + rise)
	var n := (dir * rise + Vector3.UP * (r1 + 0.08 - r0)).normalized()
	tower._quad(orn, ob - w, ob + w, it + w, it - w, n)
	tower._quad(orn, ob - w, ob + w, ib + w, ib - w, Vector3.DOWN)
	tower._quad(orn, ob + w, ib + w, it + w, it + w, side)
	tower._quad(orn, ob - w, ib - w, it - w, it - w, -side)


## A crouching beast leaning out over the drop, jaws open (+Z = out).
func _gargoyle(xf: Transform3D) -> void:
	_part(xf, Vector3(0, 0.25, 0.4), Vector3(0.55, 0.5, 1.3), gar, Vector3(-0.2, 0, 0)) # body
	for x in [-0.27, 0.27]:
		_part(xf, Vector3(x, 0.1, -0.05), Vector3(0.2, 0.5, 0.45), gar) # haunches
		_part(xf, Vector3(x, 0.15, 0.85), Vector3(0.16, 0.4, 0.2), gar, Vector3(0.3, 0, 0)) # forelegs
		_part(xf, Vector3(x * 1.3, 0.6, 0.25), Vector3(0.06, 0.55, 0.95), gar, Vector3(0.35, 0, x * 1.6)) # wings
		_part(xf, Vector3(x * 0.6, 0.95, 1.08), Vector3(0.07, 0.36, 0.07), gar, Vector3(-0.6, 0, -x)) # horns
	_part(xf, Vector3(0, 0.62, 1.2), Vector3(0.48, 0.42, 0.48), gar) # head
	_part(xf, Vector3(0, 0.66, 1.52), Vector3(0.34, 0.2, 0.3), gar) # snout
	_part(xf, Vector3(0, 0.38, 1.45), Vector3(0.36, 0.1, 0.42), gar, Vector3(0.4, 0, 0)) # jaw


# --- statues and urns ---------------------------------------------------------

## A hooded figure on the coping over a pillar, looking out, its hands on
## the pommel of a sword standing before it.
func _statue(a: float) -> void:
	var base := _dir(a) * (arch_ring + 0.3) + Vector3.UP * roof_base
	var xf := _facing(a, base)
	_part(xf, Vector3(0, 0.2, 0), Vector3(0.75, 0.4, 0.75))
	_part(xf, Vector3(0, 0.45, 0), Vector3(0.65, 0.1, 0.65))
	_cyl(0.24, 0.36, 1.55, base + Vector3.UP * 1.27, stone, 16) # the robe
	_part(xf, Vector3(0, 2.0, 0), Vector3(0.62, 0.24, 0.34)) # shoulders
	var head := SphereMesh.new()
	head.radius = 0.2
	head.height = 0.44
	head.radial_segments = 16
	head.rings = 8
	tower._mesh(head, stone, base + Vector3.UP * 2.32 + _dir(a) * 0.02, self)
	var hood := SphereMesh.new()
	hood.radius = 0.25
	hood.height = 0.56
	hood.radial_segments = 16
	hood.rings = 8
	tower._mesh(hood, stone, base + Vector3.UP * 2.36 - _dir(a) * 0.06, self)
	for x in [-0.24, 0.24]: # arms down to the hilt
		_part(xf, Vector3(x * 0.8, 1.62, 0.2), Vector3(0.14, 0.62, 0.16), orn, Vector3(0.55, 0, -x * 0.5))
	_part(xf, Vector3(0, 1.35, 0.42), Vector3(0.2, 0.14, 0.16)) # hands
	_part(xf, Vector3(0, 1.2, 0.46), Vector3(0.42, 0.07, 0.08)) # crossguard
	_part(xf, Vector3(0, 0.82, 0.46), Vector3(0.1, 0.72, 0.04)) # blade


## A stone urn on the parapet in the middle of an arch, a little fire in it.
func _urn(a: float) -> void:
	var p := _dir(a) * (arch_ring + 0.33) + Vector3.UP * 0.68
	_cyl(0.13, 0.18, 0.12, p + Vector3.UP * 0.06, stone, 16)
	_cyl(0.09, 0.11, 0.14, p + Vector3.UP * 0.19, stone, 16)
	var bowl := SphereMesh.new()
	bowl.radius = 0.25
	bowl.height = 0.36
	bowl.radial_segments = 20
	bowl.rings = 10
	bowl.is_hemisphere = false
	tower._mesh(bowl, stone, p + Vector3.UP * 0.4, self)
	_cyl(0.24, 0.2, 0.07, p + Vector3.UP * 0.56, stone, 20)
	tower._flame(p + Vector3.UP * 0.58, 0.55)


# --- the second tower ---------------------------------------------------------

func _twin_center() -> Vector3:
	return Vector3(0.0, 0.0, tower.twin_dist)


## A round tower like the main one, seven storeys lower, closed: a blind
## arcade on every storey, a cornice at each floor; on top a crenellated
## platform with a beacon fire and a small stair turret with a slate cone.
func _twin() -> void:
	var c := _twin_center()
	var top: float = -storey * TWIN_LOWER
	var wall := TWIN_R
	var mat: ShaderMaterial = tower.outer_rock(0.85, 0.9)
	# on a plinth it reaches down onto it (its outer side, where it is lowest)
	var foot := minf(bottom, tower.plinth_y(tower.twin_dist + wall) - 2.0)
	if tower.way:
		_twin_way(c, top)
	else:
		_cyl(wall, wall, top - foot, c + Vector3.UP * (top + foot) * 0.5, tower.outer_rock(0.75, 0.8), 64)
	if tower.plinth_storeys <= 0:
		var under := _cyl(wall, 2.5, 10.0, c + Vector3.UP * (bottom - 5.0), tower._rock(0.6, 0.5, 0.35), 48)
		under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ledge: ShaderMaterial = tower.outer_rock(0.85, 1.3)
	for k in range(TWIN_LOWER, int(-foot / storey) + 1):
		tower._mesh(tower._ring_slab(wall, wall + 1.3, -storey * k, 0.32), ledge, c, self)
	for k in range(TWIN_LOWER + 1, int(-foot / storey) + 1): # down to its foot
		tower._arcade(wall + 0.15, -storey * k, 16, 2.9, 0.9, 0.6, 13, storey, 8 if k <= TWIN_LOWER + 2 else 0,
			2.2, 1.0, mat, rng, c, false, self)
	if not tower.way:
		var cyl := CylinderShape3D.new()
		cyl.radius = wall + 0.6
		cyl.height = top - foot
		_collide(cyl, c + Vector3.UP * (top + foot) * 0.5)
		# the platform: paving, a parapet of merlons, open toward the bridge
		tower._mesh(tower._ring_slab(0.0, wall + 1.3, top + 0.3, 0.3), tower._rock(0.8, 1.4), c, self)
	var segs := 40
	var pr := wall + 0.9
	for i in segs:
		var b := TAU * (i + 0.5) / segs
		if absf(angle_difference(b, 0.0)) < 0.2: # the bridge comes in here
			continue
		var len := TAU * pr / segs + 0.04
		var xf := _facing(b, c + _dir(b) * pr + Vector3.UP * (top + 0.3))
		_part(xf, Vector3(0, 0.5, 0), Vector3(len, 1.0, 0.75))
		if i % 2 == 0:
			_part(xf, Vector3(0, 1.55, 0), Vector3(len - 0.05, 1.1, 0.7))
		var pb := BoxShape3D.new() # nobody falls off
		pb.size = Vector3(len, 1.6, 0.75)
		_collide(pb, c + _dir(b) * pr + Vector3.UP * (top + 1.1), PI - b)
	# gargoyles under the parapet
	for i in 6:
		var b := TAU * (i + 0.5) / 6.0
		_gargoyle(_facing(b, c + _dir(b) * (wall + 1.1) + Vector3.UP * (top - 0.8), 1.3))
	# the beacon: stepped base, an iron brazier, a big fire and its light
	var fire_at := c + Vector3.UP * (top + 0.3)
	_cyl(2.0, 2.2, 0.4, fire_at + Vector3.UP * 0.2, stone, 32)
	_cyl(1.3, 1.5, 0.5, fire_at + Vector3.UP * 0.65, stone, 32)
	_cyl(1.1, 0.5, 0.7, fire_at + Vector3.UP * 1.25, iron, 24)
	tower._flame(fire_at + Vector3.UP * 1.5, 3.2)
	tower._flame(fire_at + Vector3.UP * 1.55 + Vector3(0.4, 0, 0.3), 2.0)
	var light := OmniLight3D.new()
	light.light_color = tower.FIRE
	light.light_energy = 5.0
	light.set_meta("base", 5.0)
	light.omni_range = 34.0
	light.position = tower.build_xf * (fire_at + Vector3.UP * 3.0)
	tower._fade(light)
	tower.add_child(light)
	tower._torches.append(light)
	# the stair turret, off to one side
	var t := c + Vector3(6.0, top + 0.3, 4.5)
	_cyl(2.0, 2.0, 6.0, t + Vector3.UP * 3.0, stone, 32)
	_cyl(2.3, 2.3, 0.4, t + Vector3.UP * 6.2, stone, 32)
	_cyl(0.03, 2.4, 4.5, t + Vector3.UP * 8.65, slate, 32)
	_cyl(0.04, 0.06, 1.2, t + Vector3.UP * 11.3, iron, 8)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(1.0, 2.0, 0.1)
	door.mesh = dm
	door.material_override = glow
	add_child(door)
	var dd := (c - t) * Vector3(1, 0, 1)
	var dp := t + dd.normalized() * 1.97 + Vector3.UP * 1.0
	door.transform = Transform3D(Basis.looking_at(dd), dp)
	# beacon and stair turret are solid
	for s in [[2.2, 1.6, fire_at], [2.1, 6.4, t]]:
		var cs := CylinderShape3D.new()
		cs.radius = s[0]
		cs.height = s[1]
		_collide(cs, (s[2] as Vector3) + Vector3.UP * s[1] * 0.5)


## With the tower's way: the second tower hollow from the hall floor up, a
## door to the hall, a newel with a spiral stair round it up through an
## opening in the roof, a low wall round that opening, torches.
func _twin_way(c: Vector3, top: float) -> void:
	var W = tower.WAY
	var ts: Dictionary = tower.twin_stair()
	var fl: float = ts.y0
	var wall := TWIN_R
	var inner: float = ts.r1
	var dd: Vector3 = _dir(ts.door)
	# the shell, with an arched door toward the tunnel's slot
	var shell := [W.cyl(wall, fl - 0.5, top, c), W.cyl(inner, fl - 1.0, top + 1.0, c, 64, true)]
	shell.append_array(W.arch_hole(3.2, 3.2, 4.0, c + dd * (wall + inner) * 0.5 + Vector3.UP * fl, dd))
	var res: Array = W.bake(shell)
	tower._mesh(res[0], tower.outer_rock(0.75, 0.8), Vector3.ZERO, self)
	var cs := CollisionShape3D.new()
	cs.shape = res[1]
	body.add_child(cs)
	# the roof: paving, open over the top of the stair
	var a1: float = ts.a1
	var roof := [W.cyl(wall + 1.3, top, top + 0.3, c)]
	roof.append_array(W.sector_hole(c, ts.r0 - 0.05, inner + 0.05, a1 - deg_to_rad(tower.WAY_SLOT_TWIN), a1,
		top - 1.0, top + 1.0))
	res = W.bake(roof)
	tower._mesh(res[0], tower._rock(0.8, 1.4), Vector3.ZERO, self)
	cs = CollisionShape3D.new()
	cs.shape = res[1]
	body.add_child(cs)
	# the newel and the stair
	_cyl(ts.r0, ts.r0, top - fl, c + Vector3.UP * (top + fl) * 0.5, tower._rock(0.7, 0.4), 32)
	var newel := CylinderShape3D.new()
	newel.radius = ts.r0
	newel.height = top - fl
	_collide(newel, c + Vector3.UP * (top + fl) * 0.5)
	var steps := SurfaceTool.new()
	steps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces: PackedVector3Array = W.spiral(tower, steps, c, ts.r0, inner, ts.a0, fl, a1, ts.y1, rng)
	tower._mesh(steps.commit(), tower._rock(0.8, 0.6), Vector3.ZERO, self)
	var ramp := ConcavePolygonShape3D.new()
	ramp.backface_collision = true
	ramp.set_faces(faces)
	cs = CollisionShape3D.new()
	cs.shape = ramp
	body.add_child(cs)
	# a torch every quarter turn on the wall
	var b: float = ts.a0 + 0.6
	while b < a1 - 0.3:
		tower._sconce(c + _dir(b) * (inner - 0.05) + Vector3.UP * (tower.way_y(ts, b) + 2.4), -_dir(b), 3.0)
		tower._torches.back().omni_range = 15.0
		b += PI / 2.0
	# a warm glow up the newel (no shadows: it lights the steps all round)
	var gy := fl + 3.0
	while gy < top - 2.0:
		var g := OmniLight3D.new()
		g.light_color = Color(1.0, 0.7, 0.42)
		g.light_energy = 1.4
		g.omni_range = 11.0
		g.shadow_enabled = false
		g.position = tower.build_xf * (c + Vector3.UP * gy)
		tower._fade(g)
		tower.add_child(g)
		gy += 7.0
	# a low wall round the opening (the beacon guards its inner side), open
	# where you step out
	var s0: float = a1 - deg_to_rad(tower.WAY_SLOT_TWIN) - 0.04
	var y_roof := top + 0.3
	var pts: Array = tower._arc(c, inner + 0.25, s0, a1)
	for i in pts.size() - 1:
		_rail(pts[i], pts[i + 1], y_roof)
	_rail(c + _dir(s0) * (ts.r0 - 0.1), c + _dir(s0) * (inner + 0.25), y_roof)


## A low stone wall from a to b (plan) standing on y, solid.
func _rail(a: Vector3, b: Vector3, y: float) -> void:
	tower._ashlar(orn, a, b, y, 1.0, 0.4, Vector2(0.5, 1.0), rng)
	var box := BoxShape3D.new()
	box.size = Vector3(a.distance_to(b) + 0.05, 1.0, 0.4)
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.transform = Transform3D(Basis.looking_at((b - a).cross(Vector3.UP)), (a + b) * 0.5 + Vector3.UP * (y + 0.5))
	body.add_child(cs)


# --- bridges ------------------------------------------------------------------

## Three bridges from the main tower to the second one, along +Z: each
## crosses on two arches; between them a pier from the bottom up to the
## highest bridge. A dark doorway on the main tower's facade where each lands.
func _bridges() -> void:
	var za: float = facade_wall + 0.3
	var zb := tower.twin_dist - TWIN_R - 0.2
	var zp := (za + zb) * 0.5
	var pier_d := 3.0
	var pier_w := BRIDGE_W + 0.6
	var span := (zb - za - pier_d) * 0.5
	var r_in := span * 0.5
	var highest: float = -storey * BRIDGES[0]
	for k in BRIDGES:
		var y: float = -storey * k
		var spring := y - 0.75 - r_in - 0.95 - 0.1
		var arch: ArrayMesh = tower._arch_mesh(r_in, 0.95, BRIDGE_W, 23, rng, y - 0.75 - spring)
		for mid in [za + span * 0.5, zb - span * 0.5]:
			orn.append_from(arch, 0, Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(0.0, spring, mid)))
		# the deck, its parapets and their coping
		var a := Vector3(0.0, 0.0, za - 0.4)
		var b := Vector3(0.0, 0.0, zb + 0.4)
		tower._ashlar(orn, a, b, y - 0.75, 0.75, BRIDGE_W + 0.3, Vector2(0.8, 1.4), rng)
		for x in [-1.0, 1.0]:
			var off := Vector3(x * (BRIDGE_W * 0.5 - 0.2), 0.0, 0.0)
			tower._ashlar(orn, a + off, b + off, y, 0.95, 0.4, Vector2(0.6, 1.2), rng)
			tower._ashlar(orn, a + off, b + off, y + 0.95, 0.15, 0.52, Vector2(0.8, 1.5), rng)
		var deck := BoxShape3D.new()
		deck.size = Vector3(BRIDGE_W, 0.75, zb - za)
		_collide(deck, Vector3(0.0, y - 0.375, zp))
		for x in [-1.0, 1.0]: # its parapets are solid
			var pb := BoxShape3D.new()
			pb.size = Vector3(0.4, 1.1, zb - za + 0.8)
			_collide(pb, Vector3(x * (BRIDGE_W * 0.5 - 0.2), y + 0.55, zp))
		var open: bool = tower.way and k == BRIDGES[0] # a real door: the way goes in here
		if open: # and up the step onto the second tower's roof
			var wedge := BoxShape3D.new()
			wedge.size = Vector3(BRIDGE_W - 0.8, 0.4, 6.0)
			var wx := Transform3D(Basis(Vector3.RIGHT, -atan2(0.3, 6.0)), Vector3(0.0, y + 0.15 - 0.2, zb - 2.6))
			var wcs := CollisionShape3D.new()
			wcs.shape = wedge
			wcs.transform = wx
			body.add_child(wcs)
		# where it lands on the main tower: a doorway in the blind arch
		var dz: float = facade_wall + 0.03
		var hm := BoxMesh.new()
		hm.size = Vector3(2.6, 3.2, 0.05)
		var top := CylinderMesh.new()
		top.top_radius = 1.3
		top.bottom_radius = 1.3
		top.height = 0.05
		top.radial_segments = 24
		if not open:
			var hole := MeshInstance3D.new()
			hole.mesh = hm
			hole.material_override = shadow
			hole.position = Vector3(0.0, y + 1.6, dz)
			add_child(hole)
			var ti: MeshInstance3D = tower._mesh(top, shadow, Vector3(0.0, y + 3.15, dz), self)
			ti.rotation.x = PI / 2.0
		if k != BRIDGES[0]: # and in the second tower's wall (the top one lands on its roof)
			var h2 := MeshInstance3D.new()
			h2.mesh = hm
			h2.material_override = shadow
			h2.position = Vector3(0.0, y + 1.6, tower.twin_dist - TWIN_R - 0.03)
			add_child(h2)
			var t2: MeshInstance3D = tower._mesh(top, shadow, Vector3(0.0, y + 3.15, tower.twin_dist - TWIN_R - 0.03), self)
			t2.rotation.x = PI / 2.0
	# the pier, in courses, from the bottom up under the highest deck
	var y0 := minf(bottom, tower.plinth_y(zp + pier_d)) - 1.0
	var y1 := highest - 0.75
	var n := int(round((y1 - y0) / 1.2))
	var h := (y1 - y0) / n
	for i in n:
		var w := pier_w + (0.6 if i < 2 else 0.0) # a wider plinth
		tower._stone(orn, Vector3(rng.randf_range(-0.03, 0.03), y0 + h * (i + 0.5), zp), Vector3.RIGHT,
			Vector3(w, h - 0.03, pier_d + (0.6 if i < 2 else 0.0)), rng)
	for k in BRIDGES: # a cornice where each bridge springs
		var ys: float = -storey * k - 0.75 - r_in - 0.95 - 0.1
		tower._stone(orn, Vector3(0.0, ys - 0.15, zp), Vector3.RIGHT, Vector3(pier_w + 0.35, 0.3, pier_d + 0.35), rng)
	if tower.plinth_storeys <= 0:
		var foot := _cyl(2.6, 0.6, 8.0, Vector3(0.0, y0 - 4.0, zp), tower._rock(0.6, 0.5, 0.35), 16)
		foot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pbox := BoxShape3D.new()
	pbox.size = Vector3(pier_w, y1 - y0, pier_d)
	_collide(pbox, Vector3(0.0, (y0 + y1) * 0.5, zp))
