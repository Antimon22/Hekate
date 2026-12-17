@tool
class_name GiantHand
extends RefCounted
## The skeleton of his shackled hand: five fingers of three bones each. The
## shaders (giant/hand.gdshaderinc) bend the skin with it, and the slices of
## collision made at import (chunk_import.gd, _hand_out) ride on the same bones,
## so one can stand on the moving hand. Both sides must reckon alike: JOINTS,
## RADII, WIDTHS and the formula in place() are the same in the shader.

## Knuckle, middle joint, end joint, tip: index, middle, ring, little finger, thumb.
const JOINTS: Array[Vector3] = [
	Vector3(-153, 28.5, -21), Vector3(-170, 33.5, -19.5), Vector3(-176, 43, -11.5), Vector3(-175, 53, -6.5),
	Vector3(-151, 27.5, -5), Vector3(-168.5, 31.5, -1.5), Vector3(-172, 44.5, 5.5), Vector3(-168, 57, 7),
	Vector3(-147.5, 26.5, 4), Vector3(-161.5, 31, 11.5), Vector3(-165.5, 43, 19.5), Vector3(-159, 55, 19.3),
	Vector3(-139.5, 25, 11), Vector3(-149, 30, 22.5), Vector3(-155.5, 41, 28.5), Vector3(-149.5, 52, 26.5),
	Vector3(-141.5, 42, -30), Vector3(-151.5, 48, -23.5), Vector3(-158.5, 51.5, -19.5), Vector3(-165, 55.5, -13)]
const RADII: Array[Vector4] = [Vector4(7.5, 6.5, 4.5, 1.5), Vector4(7.5, 6.3, 4.2, 1.5), Vector4(7, 6, 3.5, 1.5),
	Vector4(6, 5, 4, 2.5), Vector4(6.5, 5.3, 4.8, 1.8)]
## How far to both sides of a joint the skin takes part in the bend.
const WIDTHS: Array[Vector3] = [Vector3(7.5, 5.5, 3.5), Vector3(7.5, 5.5, 3.5), Vector3(7.5, 5.5, 3.5), Vector3(7.5, 5.5, 3.5), Vector3(5, 3.5, 3)]
const EDGE := -134.0 ## beyond this x only
## In the fist: degrees each bone has turned, and how far it leans along z.
const BEND: Array[Vector3] = [Vector3(78, 142, 212), Vector3(80, 143, 205), Vector3(80, 138, 205), Vector3(76, 132, 205)]
const LEAN: Array[Vector3] = [Vector3(-0.05, -0.02, 0.05), Vector3(-0.05, -0.02, 0), Vector3(-0.12, -0.05, -0.05), Vector3(-0.25, -0.12, -0.12)]
## The thumb gets out of the way first and then closes over the fingers.
const THUMB_OUT: Array[Vector3] = [Vector3(-0.75, 0.45, -0.5), Vector3(-0.8, 0.4, -0.2), Vector3(-0.8, 0.4, 0.1)]
const THUMB_SHUT: Array[Vector3] = [Vector3(-0.42, 0.8, 0.42), Vector3(-0.28, 0.12, 0.95), Vector3(0, -0.22, 0.97)]
const STEPS := 4 ## slices of collision per joint
const SLICES := 3 * STEPS

var turns := PackedVector4Array() ## 15 quaternions, finger by finger
var places := PackedVector3Array() ## where the 15 joints are now


func _init() -> void:
	turns.resize(15)
	places.resize(15)
	pose(0.0)


## grip 0 open .. 1 fist; `stir` moves the open fingers a little (radians of a clock).
func pose(grip: float, stir := 0.0, alive := 0.0) -> void:
	for f in 5:
		var q: Array[Quaternion] = []
		var play := alive * (1.0 - grip) * (0.5 + 0.5 * sin(stir + f * 1.3))
		if f < 4:
			var h := clampf(smoothstep(0.1 + 0.045 * (3 - f), 0.86 + 0.045 * (3 - f), grip) + play * 0.05, 0.0, 1.0)
			var d0 := bone(f, 0)
			var axis := Vector3(d0.x, 0.0, d0.z).normalized().cross(Vector3.UP).normalized()
			for k in 3:
				var part := 0.5 * (h + smoothstep(0.0, 1.0, h)) if k == 0 else h
				var bend := Quaternion(axis, deg_to_rad(BEND[f][k]) * part)
				var v := bend * bone(f, k)
				var w := Vector3(v.x, v.y, v.z * (1.0 - h) + LEAN[f][k] * h).normalized()
				q.append((Quaternion(v, w) * bend).normalized() if v.distance_squared_to(w) > 1e-8 else bend)
		else:
			var out := clampf(smoothstep(0.0, 0.35, grip) + play * 0.12, 0.0, 1.0)
			var shut := smoothstep(0.62, 1.0, grip)
			for k in 3:
				var a := Quaternion.IDENTITY.slerp(Quaternion(bone(f, k), THUMB_OUT[k].normalized()), out)
				q.append(a.slerp(Quaternion(bone(f, k), THUMB_SHUT[k].normalized()), shut).normalized())
		var before := Quaternion.IDENTITY
		var at := JOINTS[f * 4]
		for k in 3:
			if before.dot(q[k]) < 0.0:
				q[k] = -q[k]
			before = q[k]
			turns[f * 3 + k] = Vector4(q[k].x, q[k].y, q[k].z, q[k].w)
			places[f * 3 + k] = at
			at += q[k] * (JOINTS[f * 4 + k + 1] - JOINTS[f * 4 + k])


static func bone(f: int, k: int) -> Vector3:
	return (JOINTS[f * 4 + k + 1] - JOINTS[f * 4 + k]).normalized()


## Where on the hand a resting point is: (finger, how far round: joint + share
## of its bend 0..3, how much it belongs to the finger 0..1). x < 0: not at all.
static func place(p: Vector3) -> Vector3:
	if p.x > EDGE:
		return Vector3(-1, 0, 0)
	var near := 1e9
	var f := 0
	var u := 0.0
	for i in 5:
		for k in 3:
			var j := JOINTS[i * 4 + k]
			var e := JOINTS[i * 4 + k + 1] - j
			var t := clampf((p - j).dot(e) / e.length_squared(), 0.0 if k else -1.2, 1.0 if k < 2 else 1.3)
			var far := (p - j - e * t).length() - lerpf(RADII[i][k], RADII[i][k + 1], clampf(t, 0.0, 1.0))
			if far < near:
				near = far
				f = i
				u = k + t
	var free := smoothstep(0.5, 1.3, u)
	var on := 1.0 - smoothstep(3.5 + 4.0 * free, 10.0 + 3.0 * free, near)
	if on <= 0.0:
		return Vector3(-1, 0, 0)
	var k := clampi(roundi(u), 0, 2)
	var along := bone(f, k) if k == 0 else (bone(f, k) + bone(f, k - 1)).normalized()
	var s := (p - JOINTS[f * 4 + k]).dot(along)
	return Vector3(f, k + smoothstep(-WIDTHS[f][k], WIDTHS[f][k], s), on)


## The movement of slice `i` (1..SLICES) of finger `f` away from its rest.
func slice(f: int, i: int) -> Transform3D:
	var k := mini((i - 1) / STEPS, 2)
	var t := float(i - k * STEPS) / STEPS
	var b := turns[f * 3 + k]
	var a := turns[f * 3 + k - 1] if k else Vector4(0, 0, 0, 1)
	var m := a.lerp(b, t).normalized()
	var turned := Basis(Quaternion(m.x, m.y, m.z, m.w))
	return Transform3D(turned, places[f * 3 + k] - turned * JOINTS[f * 4 + k])


## The model's little finger is only a hollow shell: it goes, and a smaller copy
## of the ring finger takes its place (chunk_import.gd, _little_finger).
static func is_shell(at: Vector3) -> bool:
	return int(at.x) == 3 and at.z > 0.05 and at.y * (at.z if at.y < 1.0 else 1.0) > 1.15


static func is_ring(at: Vector3) -> bool:
	return int(at.x) == 2 and at.z > 0.5 and at.y > 0.1


## Takes a point of the ring finger to its place on the little one.
static func ring_to_little(p: Vector3, at: Vector3) -> Transform3D:
	var k := clampi(ceili(at.y) - 1, 0, 2)
	var t := at.y - k
	var b := Quaternion(bone(2, k), bone(3, k))
	var a := Quaternion(bone(2, k - 1), bone(3, k - 1)) if k else b
	var q := a.slerp(b, t)
	return Transform3D(Basis(q), JOINTS[12 + k] + q * ((p - JOINTS[8 + k])))


static func off_little(p: Vector3) -> float:
	var near := 1e9
	for k in 3:
		var a := JOINTS[12 + k]
		var c := Geometry3D.get_closest_point_to_segment(p, a, JOINTS[13 + k])
		near = minf(near, c.distance_to(p) - lerpf(RADII[3][k], RADII[3][k + 1], a.distance_to(c) / a.distance_to(JOINTS[13 + k])))
	return near
