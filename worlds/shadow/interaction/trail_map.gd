class_name TrailMap
extends Node
## Grass that remembers: a texture centred on the player (64 x 64 m) records
## where vegetation was trampled and which way it lies; it recovers slowly.
## Updated on the GPU: a SubViewport renders trail_map.gdshader each frame,
## reading a nested copy of its own previous result. Shaders read it through the
## effect bus: fx_interact_map / fx_interact_origin / fx_interact_size.
## Anything can leave marks: call stamp_ring() for one-shot rings.

@export var size_m := 64.0
@export var resolution := 512
@export var recover_seconds := 25.0
## Radius (m) of grass parted by the body (wider than the feet: tall grass is pushed aside), by gait, and how fast it flattens (amount per second).
@export var walk_radius := 0.8
@export var sprint_radius := 0.95
@export var crouch_radius := 0.65
@export var flatten_rate := 12.0 ## a running stride passes a spot in ~0.15 s
@export var stand_rate := 0.35 ## standing still slowly flattens a nest
## Recentre the map when the player is this far from its centre (metres).
@export var recentre_distance := 8.0

var _map: SubViewport # computes the new map every frame; its texture is the global
var _copy: SubViewport # nested inside _map, so it renders first: last frame's map
var _mat: ShaderMaterial
var _origin := Vector2.ZERO
var _origin_prev := Vector2.ZERO
var _ring := Vector4.ZERO
var _started := false
var _hooked: Player
var _hooked_others := {} # instance id -> puppet whose landings we listen to
const MAX_OTHERS := 4 ## must match trail_map.gdshader


func _ready() -> void:
	_map = _make_viewport()
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://worlds/shadow/interaction/trail_map.gdshader")
	_mat.set_shader_parameter("recover_seconds", recover_seconds)
	_map.add_child(_make_rect(_mat))
	add_child(_map)
	# The copy lives inside the map viewport: child viewports render before
	# their parent, so it always holds the previous frame's result. That keeps
	# one fixed output texture (re-binding a global texture every frame is costly).
	_copy = _make_viewport()
	var copy_mat := ShaderMaterial.new()
	copy_mat.shader = preload("res://worlds/shadow/interaction/trail_copy.gdshader")
	copy_mat.set_shader_parameter("src", _map.get_texture())
	_copy.add_child(_make_rect(copy_mat))
	_map.add_child(_copy)
	_mat.set_shader_parameter("prev", _copy.get_texture())
	RenderingServer.global_shader_parameter_set("fx_interact_map", _map.get_texture())
	RenderingServer.global_shader_parameter_set("fx_interact_size", size_m)


func _make_viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(resolution, resolution)
	vp.use_hdr_2d = true # 16-bit float: slow recovery needs more than 8 bits
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	return vp


func _make_rect(mat: ShaderMaterial) -> ColorRect:
	var rect := ColorRect.new()
	rect.size = Vector2(resolution, resolution)
	rect.material = mat
	return rect

## Flatten a ring of vegetation around a world position (e.g. a jump landing).
func stamp_ring(world_pos: Vector3, radius: float, amount: float) -> void:
	_ring = Vector4(world_pos.x, world_pos.z, radius, amount)


func _process(delta: float) -> void:
	var p: Player = FX.player as Player
	if not is_instance_valid(p) or not p.is_inside_tree():
		return
	if p != _hooked:
		_hooked = p
		p.landed.connect(_on_landed.bind(p))
	var pos := p.get_global_transform_interpolated().origin
	var pxz := Vector2(pos.x, pos.z)
	var texel := size_m / resolution
	if not _started:
		_origin = (pxz / texel).round() * texel
		_origin_prev = _origin
		_started = true
	elif pxz.distance_to(_origin) > recentre_distance:
		_origin = (pxz / texel).round() * texel # snap: shifted texels stay exact

	var mat := _mat
	mat.set_shader_parameter("shift", (_origin - _origin_prev) / size_m)
	mat.set_shader_parameter("dt", delta)

	# Footprints: only while on the ground.
	var own := _stamp(p, pxz)
	mat.set_shader_parameter("stamp", own[0])
	mat.set_shader_parameter("stamp_dir", own[1])
	# The other players in co-op (their puppets), up to MAX_OTHERS.
	var others: Array[Vector4] = []
	var other_dirs: Array[Vector2] = []
	for pup in Net.puppets():
		if others.size() == MAX_OTHERS:
			break
		if not pup.visible: # flying as a bird: no feet in the grass
			continue
		if pup != _hooked_others.get(pup.get_instance_id()):
			_hooked_others[pup.get_instance_id()] = pup
			pup.landed.connect(_on_landed.bind(pup))
		var s := _stamp(pup, Vector2(pup.global_position.x, pup.global_position.z))
		others.append(s[0])
		other_dirs.append(s[1])
	while others.size() < MAX_OTHERS:
		others.append(Vector4.ZERO)
		other_dirs.append(Vector2.ZERO)
	mat.set_shader_parameter("others", others)
	mat.set_shader_parameter("other_dirs", other_dirs)
	if _ring.w > 0.0:
		mat.set_shader_parameter("ring", Vector4(
			(_ring.x - _origin.x) / size_m + 0.5, (_ring.y - _origin.y) / size_m + 0.5, _ring.z / size_m, _ring.w))
		_ring.w = 0.0
	else:
		mat.set_shader_parameter("ring", Vector4.ZERO)

	RenderingServer.global_shader_parameter_set("fx_interact_origin", _origin)
	_origin_prev = _origin


## A player's footprint for this frame: [stamp (uv xy, radius, rate), lie direction].
func _stamp(p: Player, pxz: Vector2) -> Array:
	var hv := Vector2(p.velocity.x, p.velocity.z)
	var speed := hv.length()
	var radius := crouch_radius if p.is_crouching else (sprint_radius if p.is_sprinting else walk_radius)
	var rate := 0.0
	if p.grounded():
		rate = flatten_rate * clampf(speed / 3.0, 0.0, 1.0) if speed > 0.3 else stand_rate
	return [Vector4((pxz.x - _origin.x) / size_m + 0.5, (pxz.y - _origin.y) / size_m + 0.5, radius / size_m, rate),
		hv / maxf(speed, 0.001) if speed > 0.3 else Vector2.ZERO]


func _on_landed(impact_speed: float, p: Player) -> void:
	# A hard landing flattens a ring around the feet.
	if impact_speed > 3.0:
		stamp_ring(p.global_position, clampf(0.6 + impact_speed * 0.06, 0.6, 1.4), clampf(impact_speed / 9.0, 0.3, 0.9))

## Debug: save the current map (amount in blue) and print its stats.
func debug_save(path: String) -> void:
	var img := _map.get_texture().get_image()
	var mx := 0.0
	var n := 0
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			var b := img.get_pixel(x, y).b
			mx = maxf(mx, b)
			if b > 0.1:
				n += 1
	print("TRAIL origin=%s max=%.2f texels>0.1=%d format=%d" % [_origin, mx, n, img.get_format()])
	img.convert(Image.FORMAT_RGBA8)
	img.save_png(path)