extends RefCounted
## The sea's waves: Gerstner waves from long swell to short ripples, all
## running roughly with the wind. `storm` (0 calm .. 1 full storm) only
## scales their height and sharpness, never their length, so the sea can
## build up without the waves jumping. The same numbers drive the shader
## (sea.gdshader, uniforms from params()) and the boat's floating here; the
## boat feels only the first CPU_N (the ripples after them are too short to
## move it).

const G := 9.81
## The wind blows (and the waves run) toward this direction: degrees from +X toward +Z.
const WIND_DEG := 25.0
const N := 14
const CPU_N := 8
## Each wave: wavelength (m), direction off the wind (deg), height calm, height storm
## (amplitude, m), sharpness calm, sharpness storm (Q·k·A; their sum stays about 1).
const WAVES := [
	[140.0, 0.0, 0.32, 2.2, 0.05, 0.09],
	[92.0, 17.0, 0.27, 1.5, 0.05, 0.09],
	[61.0, -23.0, 0.22, 1.0, 0.05, 0.09],
	[39.0, 34.0, 0.16, 0.6, 0.05, 0.09],
	[25.0, -38.0, 0.11, 0.36, 0.05, 0.09],
	[15.5, 9.0, 0.07, 0.2, 0.05, 0.09],
	[9.5, -14.0, 0.042, 0.11, 0.05, 0.09],
	[5.8, 47.0, 0.024, 0.055, 0.05, 0.09],
	# Short wind waves and ripples, spread wide around the wind (only the
	# fine grid near the camera carries them).
	[4.1, -55.0, 0.018, 0.04, 0.03, 0.04],
	[3.1, 28.0, 0.014, 0.03, 0.03, 0.04],
	[2.3, -20.0, 0.011, 0.022, 0.03, 0.04],
	[1.7, 68.0, 0.008, 0.016, 0.03, 0.04],
	[1.25, -72.0, 0.006, 0.011, 0.03, 0.04],
	[0.9, 5.0, 0.0045, 0.008, 0.03, 0.04],
]


static func wind_dir() -> Vector3:
	var a := deg_to_rad(WIND_DEG)
	return Vector3(cos(a), 0.0, sin(a))


## One wave at storm s: [dir (Vector2), k, amplitude, horizontal amplitude, speed, wavelength].
static func wave(i: int, s: float) -> Array:
	var w: Array = WAVES[i]
	var a := deg_to_rad(WIND_DEG + w[1])
	var k: float = TAU / w[0]
	var amp := lerpf(w[2], w[3], s)
	var sharp := lerpf(w[4], w[5], s)
	return [Vector2(cos(a), sin(a)), k, amp, sharp / k, sqrt(G / k), w[0]]


## Shader uniforms: wave_a (dir.x, dir.z, k, amplitude), wave_b (speed, horizontal amplitude, wavelength, 0).
static func params(s: float) -> Array:
	var a: Array[Vector4] = []
	var b: Array[Vector4] = []
	for i in N:
		var w := wave(i, s)
		a.append(Vector4(w[0].x, w[0].y, w[1], w[2]))
		b.append(Vector4(w[4], w[3], w[5], 0.0))
	return [a, b]


## Displacement of the water point that rests at (x, z) when calm.
static func displace(x: float, z: float, t: float, s: float) -> Vector3:
	var d := Vector3.ZERO
	for i in CPU_N:
		var w := wave(i, s)
		var dir: Vector2 = w[0]
		var f: float = w[1] * (dir.x * x + dir.y * z - w[4] * t)
		var c := cos(f)
		d.x += w[3] * dir.x * c
		d.z += w[3] * dir.y * c
		d.y += w[2] * sin(f)
	return d


## Water height at world (x, z): finds the point that the waves push there.
static func height(x: float, z: float, t: float, s: float) -> float:
	var p := Vector2(x, z)
	for i in 3:
		var d := displace(p.x, p.y, t, s)
		p -= Vector2(p.x + d.x - x, p.y + d.z - z)
	return displace(p.x, p.y, t, s).y
