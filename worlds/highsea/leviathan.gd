extends Node3D
## Something huge passing under the boat: a whale-like body some forty
## metres long, deep enough that the see-through sea shows only a dark,
## blue-veiled shape sliding beneath you. It comes out of the deep blue on
## one side, crosses right under the boat and fades out on the other.
## pass_under() starts it; the sea shader darkens the water over it
## (shade()), and the world plays a low groan meanwhile.

const LENGTH := 44.0
const RADIUS := 4.6
const DEPTH := 15.0 ## centre of the body below the calm surface
const RANGE := 110.0 ## starts and ends this far from the boat
const DURATION := 34.0

var active := false
var progress := 0.0 ## 0..1 along the pass
var _from := Vector3.ZERO
var _dir := Vector3.FORWARD
var _mesh: MeshInstance3D
var _mat: ShaderMaterial


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://worlds/highsea/leviathan.gdshader")
	_mat.set_shader_parameter("length", LENGTH)
	_mesh = MeshInstance3D.new()
	_mesh.name = "Body"
	_mesh.mesh = _body_mesh()
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	visible = false


## Start a pass under `center`, heading `angle` (radians around +Y), sideways by `offset` metres.
func pass_under(center: Vector3, angle: float, offset: float) -> void:
	_dir = Vector3(sin(angle), 0.0, cos(angle))
	var side := Vector3(_dir.z, 0.0, -_dir.x)
	_from = Vector3(center.x, -DEPTH, center.z) - _dir * RANGE + side * offset
	progress = 0.0
	active = true
	visible = true


func _process(delta: float) -> void:
	if not active:
		return
	progress += delta / DURATION
	if progress >= 1.0:
		active = false
		visible = false
		return
	# Glides in slightly rising toward the middle, sinking away again.
	var p := _from + _dir * RANGE * 2.0 * progress
	p.y += sin(progress * PI) * 2.5 + sin(progress * TAU * 3.0) * 0.4
	global_position = p
	var pitch := cos(progress * PI) * 0.06
	global_basis = Basis.looking_at(_dir, Vector3.UP) * Basis(Vector3.RIGHT, pitch)
	_mat.set_shader_parameter("presence", presence())


## How strongly it is there: fades in and out at the ends of the pass.
func presence() -> float:
	if not active:
		return 0.0
	return smoothstep(0.0, 0.18, progress) * (1.0 - smoothstep(0.82, 1.0, progress))


## For the sea shader: (centre x, centre z, dir x, dir z), (length, width, depth, strength).
func shade() -> Array:
	if not active:
		return [Vector4.ZERO, Vector4(1.0, 1.0, DEPTH, 0.0)]
	var p := global_position
	return [Vector4(p.x, p.z, _dir.x, _dir.z), Vector4(LENGTH, RADIUS * 2.6, -p.y - RADIUS, presence())]


## A long whale-like body, head toward -Z: blunt head, widest a third of the
## way back, a long tapering tail stock with horizontal flukes, and two long
## pectoral fins. UV.x runs head (0) to tail tip (1).
static func _body_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 40
	var seg := 18
	var pts: Array[PackedVector3Array] = []
	var us := PackedFloat32Array()
	for r in rings + 1:
		var t := float(r) / rings
		var z := -LENGTH * 0.5 + t * LENGTH * 0.9
		# Rounds out quickly behind the head, then a long taper to the tail stock.
		var prof := pow(sin(t / 0.3 * PI * 0.5), 0.5) if t < 0.3 else lerpf(1.0, 0.12, pow((t - 0.3) / 0.7, 1.4))
		var rad := RADIUS * maxf(prof, 0.08)
		var ring := PackedVector3Array()
		for s in seg:
			var a := TAU * s / seg
			# Flatter underneath, a broad back; wider than high.
			var y := sin(a) * rad * (0.85 if sin(a) > 0.0 else 0.7)
			ring.append(Vector3(cos(a) * rad * 1.1, y, z))
		pts.append(ring)
		us.append(t * 0.9)
	for r in rings:
		for s in seg:
			var s2 := (s + 1) % seg
			_quad(st, pts[r][s], pts[r][s2], pts[r + 1][s2], pts[r + 1][s], us[r], us[r + 1])
	# Close the head.
	var tip := Vector3(0.0, 0.0, -LENGTH * 0.5 - 0.6)
	for s in seg:
		_tri(st, tip, pts[0][(s + 1) % seg], pts[0][s], 0.0)
	# Flukes: two broad swept blades at the tail.
	var tz := -LENGTH * 0.5 + LENGTH * 0.9
	for side in [-1.0, 1.0]:
		var root_a := Vector3(0.0, 0.0, tz - 1.6)
		var root_b := Vector3(0.0, 0.0, tz + 0.3)
		var outer := Vector3(side * 6.5, 0.0, tz + 3.4)
		var notch := Vector3(side * 1.2, 0.0, tz + 1.6)
		for w in [[root_a, outer, root_b], [root_b, outer, notch]]:
			_tri(st, w[0], w[1], w[2], 0.97)
			_tri(st, w[0], w[2], w[1], 0.97)
	# Pectoral fins, long and narrow, angled back and down.
	var fz := -LENGTH * 0.5 + LENGTH * 0.22
	for side in [-1.0, 1.0]:
		var a := Vector3(side * RADIUS * 0.95, -RADIUS * 0.35, fz - 1.2)
		var b := Vector3(side * RADIUS * 0.95, -RADIUS * 0.35, fz + 1.4)
		var c := Vector3(side * (RADIUS + 9.0), -RADIUS * 1.2, fz + 6.5)
		var d := Vector3(side * (RADIUS + 8.5), -RADIUS * 1.15, fz + 7.6)
		for w in [[a, c, b], [b, c, d]]:
			_tri(st, w[0], w[1], w[2], 0.25)
			_tri(st, w[0], w[2], w[1], 0.25)
	st.generate_normals()
	return st.commit()


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: float, u1: float) -> void:
	for v in [[a, u0], [c, u1], [b, u0], [a, u0], [d, u1], [c, u1]]:
		st.set_uv(Vector2(v[1], 0.0))
		st.add_vertex(v[0])


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, u: float) -> void:
	for v in [a, b, c]:
		st.set_uv(Vector2(u, 0.0))
		st.add_vertex(v)
