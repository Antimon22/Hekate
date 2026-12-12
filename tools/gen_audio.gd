extends SceneTree
## Synthesises the night soundscape into res://worlds/shadow/audio/gen/*.wav (run once,
## re-run after changing a recipe). Everything is procedural: no recordings.
## The wind/grass files are neutral "material"; audio/night_audio.gd shapes
## them live (filters, volume, panning) from the wind you see in the field.
##
## Usage: godot --headless --path . -s res://tools/gen_audio.gd

const OUT := "res://worlds/shadow/audio/gen/"
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	rng.seed = 7041
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if "--only=crow" in OS.get_cmdline_user_args():
		_crows()
		quit()
		return
	var t0 := Time.get_ticks_msec()
	_save("wind_low", _wind_low(30.0, 44100), 44100, true)
	_save("wind_howl", _wind_howl(30.0, 44100), 44100, true)
	_save("grass_rustle", _grass_wind(16.0, 44100, 260.0, 1900.0, 0.6), 44100, true)
	_save("cricket_field_a", _cricket_field(12.0, 44100, 4600.0, 4, 0.42), 44100, false)
	_save("cricket_field_b", _cricket_field(12.0, 44100, 5200.0, 3, 0.31), 44100, false)
	_save("cricket_field_c", _cricket_field(12.0, 44100, 4100.0, 5, 0.6), 44100, false)
	_save("cricket_trill", _cricket_trill(14.0, 44100, 2900.0), 44100, false)
	_save("night_chorus", _chorus(24.0, 22050), 22050, true)
	_save("owl_call", _owl(22050, true), 22050, false)
	_save("owl_hoot", _owl(22050, false), 22050, false)
	for i in 6:
		_save("step_grass_%d" % i, _step(44100, 1.0), 44100, false)
	_save("land_grass", _step(44100, 2.2), 44100, false)
	_save("meteor_roar", _meteor_roar(8.0, 44100), 44100, true)
	_save("meteor_boom", _meteor_boom(12.0, 44100), 44100, false)
	_save("meteor_quake", _meteor_quake(4.5, 44100), 44100, false)
	print("gen_audio: done in %d ms" % (Time.get_ticks_msec() - t0))
	quit()


# --- recipes -------------------------------------------------------------

## Wind through grass: a soft, dark "shhh" (pink noise between lo and hi Hz)
## that swells and flutters irregularly, like many blades moving together.
## No sharp transients: crackly bursts read as water/rain, not grass.
## flutter = how fast the texture moves (brush: faster, closer).
func _grass_wind(sec: float, sr: int, lo: float, hi: float, flutter: float) -> Array:
	var out := []
	for ch in 2:
		var n := int(sec * sr)
		var a := PackedFloat32Array(); a.resize(n)
		var p := _pink_state()
		var hp := 0.0
		var hp_k := _lp_k(lo, sr)
		var lp1 := 0.0; var lp2 := 0.0
		var lp_k := _lp_k(hi, sr)
		# Smooth random envelope: sum of a few slow sines with random phases.
		var ph := []
		var fr := []
		for k in 5:
			ph.append(rng.randf() * TAU)
			fr.append(rng.randf_range(0.6, 3.5) * flutter)
		for i in n:
			var w := _pink(p)
			hp += (w - hp) * hp_k
			var x := w - hp
			lp1 += (x - lp1) * lp_k
			lp2 += (lp1 - lp2) * lp_k # 12 dB/oct: keeps it dark
			var t := float(i) / sr
			var e := 0.0
			for k in 5:
				e += sin(TAU * fr[k] * t + ph[k])
			e = 0.6 + 0.4 * (e / 5.0)
			a[i] = lp2 * e
		out.append(a)
	return _loopable(out, sr, 1.5)

## Deep wind body: brown noise, low-passed, with a slow natural swell baked
## in (runtime adds the big gust/wave dynamics). Stereo, decorrelated.
func _wind_low(sec: float, sr: int) -> Array:
	var out := []
	for ch in 2:
		var n := int(sec * sr)
		var a := PackedFloat32Array(); a.resize(n)
		var b := 0.0
		var lp := 0.0
		var lp_k := _lp_k(420.0, sr)
		for i in n:
			b = b * 0.996 + rng.randf_range(-1.0, 1.0) * 0.06
			lp += (b - lp) * lp_k
			a[i] = lp
		_swell(a, sr, 0.12, 0.3)
		out.append(a)
	return _loopable(out, sr, 2.0)


## Hollow, moaning wind: pink noise through two slowly sweeping resonances.
func _wind_howl(sec: float, sr: int) -> Array:
	var out := []
	for ch in 2:
		var n := int(sec * sr)
		var a := PackedFloat32Array(); a.resize(n)
		var p := _pink_state()
		var bp1 := _bp_state(); var bp2 := _bp_state()
		var ph := rng.randf() * TAU
		for i in n:
			var w := _pink(p)
			var t := float(i) / sr
			var sweep := 0.5 + 0.5 * sin(t * 0.21 + ph) * sin(t * 0.077 + ph * 2.0)
			if i % 64 == 0:
				_bp_set(bp1, lerpf(220.0, 380.0, sweep), 3.0, sr)
				_bp_set(bp2, lerpf(380.0, 600.0, 1.0 - sweep), 2.5, sr)
			a[i] = _bp(bp1, w) * 0.8 + _bp(bp2, w) * 0.45
		_swell(a, sr, 0.2, 0.45)
		out.append(a)
	return _loopable(out, sr, 2.0)


## Grass / leaf rustle: dense random micro-bursts of bright noise (each blade
## brushing another), over a faint hiss. density = bursts per second.
func _rustle(sec: float, sr: int, density: float, hiss: float) -> Array:
	var out := []
	var ctrl := 16 # envelope computed at sr/16, interpolated
	for ch in 2:
		var n := int(sec * sr)
		var nc := n / ctrl + 2
		var env := PackedFloat32Array(); env.resize(nc)
		var bursts := int(sec * density)
		for g in bursts:
			var start := rng.randi_range(0, nc - 1)
			var amp := pow(rng.randf(), 2.2) # many soft, few loud
			var decay := rng.randf_range(0.006, 0.05) * sr / ctrl
			var length := int(decay * 5.0)
			for k in length:
				var idx := start + k
				if idx >= nc:
					idx -= nc # wrap: seamless loop
				env[idx] += amp * exp(-k / decay) * minf(1.0, k / 2.0)
		var a := PackedFloat32Array(); a.resize(n)
		var hp1 := 0.0; var hp_prev := 0.0
		var hp_k := _lp_k(1800.0, sr)
		var lp := 0.0
		var lp_k := _lp_k(9000.0, sr)
		var low := 0.0
		for i in n:
			var w := rng.randf_range(-1.0, 1.0)
			hp1 += (w - hp1) * hp_k # low part
			var hp := w - hp1 # high-passed
			lp += (hp - lp) * lp_k
			var c := float(i) / ctrl
			var ci := int(c)
			var e := lerpf(env[ci], env[ci + 1], c - ci)
			a[i] = lp * (hiss + e)
			low = hp_prev
			hp_prev = hp
		out.append(a)
	return out


## Field cricket: chirps of `pulses` short tonal pulses at `freq` with a
## slight downward glide, every ~`period` s with natural jitter and pauses.
func _cricket_field(sec: float, sr: int, freq: float, pulses: int, period: float) -> Array:
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var t := rng.randf_range(0.05, 0.2)
	var f0 := freq * rng.randf_range(0.97, 1.03)
	while t < sec - 0.5:
		var amp := rng.randf_range(0.7, 1.0)
		var pt := t
		for p in pulses:
			var plen := rng.randf_range(0.016, 0.022)
			_tone_pulse(a, sr, pt, plen, f0 * (1.0 + 0.01 * p), -0.03, amp * (1.0 - 0.06 * p))
			pt += plen + rng.randf_range(0.012, 0.018)
		t += period * rng.randf_range(0.85, 1.2)
		if rng.randf() < 0.06:
			t += rng.randf_range(0.8, 2.5) # little pause
	_normalize(a, 0.8)
	return [a]


## Tree-cricket style trill: long bouts of fast pulses (~45/s).
func _cricket_trill(sec: float, sr: int, freq: float) -> Array:
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var t := 0.2
	while t < sec - 1.0:
		var bout := rng.randf_range(1.5, 4.0)
		var end := minf(t + bout, sec - 0.3)
		var f0 := freq * rng.randf_range(0.98, 1.02)
		while t < end:
			_tone_pulse(a, sr, t, 0.011, f0, -0.01, 0.6 + 0.4 * sin(t * 3.0))
			t += 1.0 / 45.0
		t += rng.randf_range(0.6, 1.8)
	_normalize(a, 0.6)
	return [a]


## Distant chorus: many far crickets blended into a soft shimmering bed.
func _chorus(sec: float, sr: int) -> Array:
	var out := []
	for ch in 2:
		var n := int(sec * sr)
		var a := PackedFloat32Array(); a.resize(n)
		for v in 9:
			var f := rng.randf_range(2500.0, 4800.0)
			var rate := rng.randf_range(28.0, 55.0) # pulses per second
			var lfo := rng.randf_range(0.05, 0.3)
			var ph := rng.randf() * TAU
			var amp := rng.randf_range(0.3, 1.0)
			var w := TAU * f / sr
			var phase := 0.0
			for i in n:
				var t := float(i) / sr
				var gate := maxf(sin(TAU * rate * t + ph), 0.0)
				gate *= gate
				var swell := 0.55 + 0.45 * sin(TAU * lfo * t + ph * 3.0)
				phase += w
				a[i] += sin(phase) * gate * swell * amp
		var lp := 0.0
		var k := _lp_k(4200.0, sr) # air absorption
		for i in n:
			lp += (a[i] - lp) * k
			a[i] = lp
		out.append(a)
	var res := _loopable(out, sr, 3.0)
	_normalize(res[0], 0.5); _normalize(res[1], 0.5)
	return res


## Tawny-owl-like hoot. full: "hooo ... hu, hu-hu-hooooo" (wavering end).
func _owl(sr: int, full: bool) -> Array:
	var sec := 6.5 if full else 1.6
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var f0 := rng.randf_range(390.0, 430.0)
	_hoot(a, sr, 0.15, 0.95, f0, 0.0)
	if full:
		_hoot(a, sr, 3.6, 0.12, f0 * 0.98, 0.0)
		_hoot(a, sr, 3.95, 0.1, f0 * 1.0, 0.0)
		_hoot(a, sr, 4.2, 0.1, f0 * 1.01, 0.0)
		_hoot(a, sr, 4.45, 1.5, f0 * 1.02, 7.0) # long wavering note
	_normalize(a, 0.8)
	return [a]


## Footstep in tall grass: a soft soil thump, a swish of blades and a few
## stem snaps. strength > 1 for landings.
func _step(sr: int, strength: float) -> Array:
	# A footfall on soft meadow soil: a deep, dull impact, heel then toe.
	# The impact is a single smooth pressure pulse (one raised-cosine bump,
	# ~60-75 Hz worth): weight without a ringing tone. A little very low,
	# filtered noise under it gives the soil texture. Nothing above ~150 Hz.
	var sec := 0.3 * minf(strength, 1.6)
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var heel := rng.randf_range(0.004, 0.01)
	var toe := heel + rng.randf_range(0.07, 0.1)
	var toe_amp := rng.randf_range(0.3, 0.45)
	var bump := rng.randf_range(0.013, 0.017) * minf(strength, 1.5) # pulse length (s)
	var p := _pink_state()
	var l := [0.0, 0.0, 0.0, 0.0]
	var k := _lp_k(rng.randf_range(90.0, 120.0), sr)
	var hp := 0.0; var hk := _lp_k(30.0, sr)
	for i in n:
		var t := float(i) / sr
		# impact pulses (heel strong, toe softer), with a small rebound
		var imp := _thud(t - heel, bump) + _thud(t - toe, bump * 0.85) * toe_amp
		# soil texture: noise through a 4-pole low-pass
		var w := _pink(p)
		var x := w
		for j in 4:
			l[j] += (x - l[j]) * k
			x = l[j]
		var tex := x * 3.0 * (_pat_env(t - heel, 0.003, 0.03) + _pat_env(t - toe, 0.004, 0.025) * toe_amp)
		var y := imp + tex
		hp += (y - hp) * hk
		a[i] = (y - hp) * strength
	_fade_out(a, sr, 0.03)
	_normalize(a, 0.9)
	return [a]


## One smooth low pressure pulse (raised cosine) with a gentle negative rebound.
func _thud(t: float, length: float) -> float:
	if t < 0.0 or t > length * 2.2:
		return 0.0
	if t < length:
		return 0.5 - 0.5 * cos(TAU * t / length)
	var u := (t - length) / (length * 1.2)
	return -0.25 * sin(PI * u) * (1.0 - u)

func _pat_env(t: float, attack: float, decay: float) -> float:
	if t < 0.0:
		return 0.0
	return minf(t / attack, 1.0) * exp(-maxf(t - attack, 0.0) / decay)

# --- building blocks -----------------------------------------------------

func _tone_pulse(a: PackedFloat32Array, sr: int, t0: float, length: float, f: float, glide: float, amp: float) -> void:
	var i0 := int(t0 * sr)
	var n := int(length * sr)
	var phase := 0.0
	for k in n:
		var i := i0 + k
		if i >= a.size():
			return
		var u := float(k) / n
		var env := sin(PI * minf(u * 1.6, 1.0)) * (1.0 - u * 0.4) # sharp onset, soft tail
		phase += TAU * f * (1.0 + glide * u) / sr
		a[i] += (sin(phase) + 0.08 * sin(phase * 2.0)) * env * amp


func _hoot(a: PackedFloat32Array, sr: int, t0: float, length: float, f: float, warble: float) -> void:
	var i0 := int(t0 * sr)
	var n := int(length * sr)
	var phase := 0.0
	var bp := _bp_state()
	_bp_set(bp, f, 6.0, sr)
	for k in n:
		var i := i0 + k
		if i >= a.size():
			return
		var t := float(k) / sr
		var u := float(k) / n
		var env := minf(t / 0.05, 1.0) * minf((length - t) / 0.12, 1.0)
		env = maxf(env, 0.0)
		var tremolo := 1.0 - 0.35 * (0.5 + 0.5 * sin(TAU * warble * t)) * minf(u * 3.0, 1.0) if warble > 0.0 else 1.0
		var ff := f * (1.0 + 0.05 * sin(PI * u) - 0.04 * u)
		phase += TAU * ff / sr
		var tone := sin(phase) + 0.12 * sin(phase * 2.0) + 0.04 * sin(phase * 3.0)
		var breath := _bp(bp, rng.randf_range(-1.0, 1.0)) * 0.25
		a[i] += (tone + breath) * env * tremolo


## Slow random swell baked into a bed (gentle; runtime adds the big moves).
func _swell(a: PackedFloat32Array, sr: int, rate: float, depth: float) -> void:
	var p1 := rng.randf() * TAU
	var p2 := rng.randf() * TAU
	for i in a.size():
		var t := float(i) / sr
		a[i] *= 1.0 - depth * (0.5 + 0.25 * sin(TAU * rate * t + p1) + 0.25 * sin(TAU * rate * 2.7 * t + p2))


## Make a bed loop seamlessly: crossfade the last `fade` seconds into the start.
func _loopable(chans: Array, sr: int, fade: float) -> Array:
	var out := []
	var f := int(fade * sr)
	for a: PackedFloat32Array in chans:
		var n := a.size() - f
		var b := PackedFloat32Array(); b.resize(n)
		for i in n:
			b[i] = a[i]
		for i in f:
			var u := float(i) / f
			b[i] = a[n + i] * (1.0 - u) + a[i] * u
		_normalize(b, 0.8)
		out.append(b)
	return out


func _normalize(a: PackedFloat32Array, peak: float) -> void:
	var m := 0.0
	for v in a:
		m = maxf(m, absf(v))
	if m > 0.0:
		var s := peak / m
		for i in a.size():
			a[i] *= s


func _fade_out(a: PackedFloat32Array, sr: int, sec: float) -> void:
	var f := mini(int(sec * sr), a.size())
	for i in f:
		a[a.size() - 1 - i] *= float(i) / f


func _lp_k(cutoff: float, sr: int) -> float:
	return 1.0 - exp(-TAU * cutoff / sr)


func _pink_state() -> PackedFloat32Array:
	var s := PackedFloat32Array(); s.resize(7)
	return s


## Paul Kellet's pink noise filter.
func _pink(s: PackedFloat32Array) -> float:
	var w := rng.randf_range(-1.0, 1.0)
	s[0] = 0.99886 * s[0] + w * 0.0555179
	s[1] = 0.99332 * s[1] + w * 0.0750759
	s[2] = 0.96900 * s[2] + w * 0.1538520
	s[3] = 0.86650 * s[3] + w * 0.3104856
	s[4] = 0.55000 * s[4] + w * 0.5329522
	s[5] = -0.7616 * s[5] - w * 0.0168980
	var o := s[0] + s[1] + s[2] + s[3] + s[4] + s[5] + s[6] + w * 0.5362
	s[6] = w * 0.115926
	return o * 0.11


## RBJ band-pass biquad. state: b0 b1 b2 a1 a2 x1 x2 y1 y2
func _bp_state() -> PackedFloat32Array:
	var s := PackedFloat32Array(); s.resize(9)
	return s


func _bp_set(s: PackedFloat32Array, f: float, q: float, sr: int) -> void:
	var w0 := TAU * f / sr
	var alpha := sin(w0) / (2.0 * q)
	var a0 := 1.0 + alpha
	s[0] = alpha / a0
	s[1] = 0.0
	s[2] = -alpha / a0
	s[3] = -2.0 * cos(w0) / a0
	s[4] = (1.0 - alpha) / a0


func _bp(s: PackedFloat32Array, x: float) -> float:
	var y := s[0] * x + s[1] * s[5] + s[2] * s[6] - s[3] * s[7] - s[4] * s[8]
	s[6] = s[5]; s[5] = x
	s[8] = s[7]; s[7] = y
	return y


func _save(name: String, chans: Array, sr: int, loop: bool) -> void:
	var stereo := chans.size() > 1
	var n: int = (chans[0] as PackedFloat32Array).size()
	var bytes := PackedByteArray()
	bytes.resize(n * (4 if stereo else 2))
	var o := 0
	for i in n:
		for ch in chans.size():
			bytes.encode_s16(o, int(clampf((chans[ch] as PackedFloat32Array)[i], -1.0, 1.0) * 32767.0))
			o += 2
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = stereo
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	var path := ProjectSettings.globalize_path(OUT + name + ".wav")
	wav.save_to_wav(path)
	print("  %s  %.1f s %s" % [name, float(n) / sr, "stereo" if stereo else "mono"])


## Meteor falling: a deep, steady, rumbling roar (no hiss: everything above
## ~600 Hz is filtered away), seamlessly looped. Its loudness is driven by
## meteor.gd (it grows as the meteor comes closer), so the clip itself is even.
func _meteor_roar(sec: float, sr: int) -> Array:
	var xf := int(0.8 * sr) # crossfade length for a seamless loop
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n + xf)
	var p := _pink_state()
	var b := 0.0
	var l1 := 0.0; var l2 := 0.0
	var k := _lp_k(600.0, sr)
	for i in n + xf:
		var t := float(i) / sr
		var w := _pink(p)
		b = (b + rng.randf_range(-1.0, 1.0) * 0.02) * 0.998 # brown rumble
		l1 += (w - l1) * k
		l2 += (l1 - l2) * k
		var flutter := 0.82 + 0.18 * sin(TAU * 6.0 * t + sin(TAU * 1.3 * t) * 2.0) * sin(TAU * 0.45 * t + 1.0)
		a[i] = (l2 * 1.2 + b * 4.0) * flutter
	for i in xf: # fold the tail over the start
		var g := float(i) / xf
		a[i] = a[i] * g + a[n + i] * (1.0 - g)
	a.resize(n)
	_normalize(a, 0.9)
	return [a]


## Impact: a heavy low thump, a short crumbling crack, then long rolling
## rumble that slowly darkens. All noise, no tones.
func _meteor_boom(sec: float, sr: int) -> Array:
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var p := _pink_state()
	var t1 := 0.0; var t2 := 0.0; var t3 := 0.0
	var c1 := 0.0; var c2 := 0.0
	var r1 := 0.0; var r2 := 0.0
	var b := 0.0
	var kt := _lp_k(110.0, sr)
	var kc := _lp_k(1400.0, sr)
	for i in n:
		var t := float(i) / sr
		var w := _pink(p)
		b = (b + rng.randf_range(-1.0, 1.0) * 0.03) * 0.999
		# thump: very low noise, fast attack, ~0.4 s decay
		t1 += (w - t1) * kt; t2 += (t1 - t2) * kt; t3 += (t2 - t3) * kt
		var thump := t3 * 16.0 * minf(t / 0.008, 1.0) * exp(-t / 0.7)
		# crack: brief, mid band, dull
		c1 += (w - c1) * kc; c2 += (c1 - c2) * kc
		var crack := c2 * minf(t / 0.004, 1.0) * exp(-t / 0.12) * 0.8
		# rumble: darkening, rolling (slow amplitude swells)
		var kr := _lp_k(lerpf(500.0, 80.0, minf(t / 7.0, 1.0)), sr)
		r1 += (w - r1) * kr; r2 += (r1 - r2) * kr
		var roll := 0.7 + 0.3 * sin(TAU * 0.9 * t + sin(TAU * 0.37 * t) * 2.5)
		var rumble := (r2 * 1.8 + b * 3.5) * exp(-t / 3.5) * roll * minf(t / 0.05, 1.0)
		a[i] = thump + crack + rumble
	_fade_out(a, sr, 0.5)
	_normalize(a, 0.95)
	return [a]


## Impact felt through the ground (it outruns the air blast): a deep, sudden
## thud and a short, rattling sub-rumble, almost no highs.
func _meteor_quake(sec: float, sr: int) -> Array:
	var n := int(sec * sr)
	var a := PackedFloat32Array(); a.resize(n)
	var p := _pink_state()
	var l1 := 0.0; var l2 := 0.0; var l3 := 0.0
	var b := 0.0
	var k := _lp_k(70.0, sr)
	var ph := 0.0
	for i in n:
		var t := float(i) / sr
		var w := _pink(p)
		b = (b + rng.randf_range(-1.0, 1.0) * 0.03) * 0.998
		l1 += (w - l1) * k; l2 += (l1 - l2) * k; l3 += (l2 - l3) * k
		# thud: a falling sub tone (45 -> 25 Hz)
		ph += TAU * lerpf(45.0, 25.0, minf(t / 0.6, 1.0)) / sr
		var thud := sin(ph) * minf(t / 0.01, 1.0) * exp(-t / 0.5)
		# rattle: the rumble comes in irregular shudders
		var rattle := 0.6 + 0.4 * sin(TAU * 7.0 * t + sin(TAU * 2.3 * t) * 3.0)
		var rumble := (l3 * 10.0 + b * 2.5) * rattle * minf(t / 0.03, 1.0) * exp(-t / 1.3)
		a[i] = thud * 0.9 + rumble
	_fade_out(a, sr, 0.4)
	_normalize(a, 0.95)
	return [a]


## Crow calls: six kinds, two birds each (crow_caw_0..11).
##  kaaw   - the classic call, falling at the end, 2-3 in a row
##  krok   - deep, guttural croak, heavy rasp
##  rattle - a dry "trrrk": the voice chopped into fast pulses
##  kaaah  - one long drawn, hoarse call sagging down
##  kak    - short clipped barks, 3-5 quick ones
##  kwaa   - upward, questioning call
## Low and dark: voice at 130-290 Hz, formants under 2.4 kHz. Rasp comes from
## irregular pulses, two beating sources and breath noise (see _caw).
const CROW_KINDS := ["kaaw", "krok", "rattle", "kaaah", "kak", "kwaa"]


func _crows() -> void:
	rng.seed = 9113
	var i := 0
	for bird in 2:
		for kind in CROW_KINDS:
			_save("crow_caw_%d" % i, _crow_call(44100, kind), 44100, false)
			i += 1


func _crow_call(sr: int, kind: String) -> Array:
	# Voice of this bird.
	var v := {
		"f0": rng.randf_range(190.0, 260.0),
		"rasp": rng.randf_range(0.55, 0.8),
		"form": rng.randf_range(0.85, 1.0),
		"lp": rng.randf_range(1800.0, 2400.0),
		"contour": "fall", "rattle": 0.0, "sub": 0.5,
	}
	var calls := 1
	var length := Vector2(0.3, 0.42)
	var gap := Vector2(0.14, 0.24)
	match kind:
		"kaaw":
			calls = rng.randi_range(2, 3)
		"krok":
			v.f0 *= 0.65; v.rasp = 0.95; v.sub = 0.9; v.lp = 1500.0; v.form *= 0.85
			v.contour = "arch"; calls = rng.randi_range(1, 2); length = Vector2(0.22, 0.3)
		"rattle":
			v.f0 *= 0.75; v.rattle = rng.randf_range(24.0, 34.0); v.contour = "flat"
			calls = rng.randi_range(1, 2); length = Vector2(0.45, 0.7); gap = Vector2(0.3, 0.45)
		"kaaah":
			v.contour = "sag"; length = Vector2(0.65, 0.9); v.rasp = 0.85
		"kak":
			v.f0 *= 1.1; v.contour = "flat"; calls = rng.randi_range(3, 5)
			length = Vector2(0.08, 0.13); gap = Vector2(0.07, 0.12)
		"kwaa":
			v.contour = "rise"; calls = rng.randi_range(1, 2); length = Vector2(0.3, 0.4)
	var starts: Array[float] = []
	var lens: Array[float] = []
	var t := 0.04
	for k in calls:
		var l := rng.randf_range(length.x, length.y) * (0.9 if k > 0 else 1.0)
		starts.append(t)
		lens.append(l)
		t += l + rng.randf_range(gap.x, gap.y)
	var a := PackedFloat32Array(); a.resize(int((t + 0.15) * sr))
	for k in calls:
		var vv := v.duplicate()
		vv.f0 *= rng.randf_range(0.95, 1.04)
		_caw(a, sr, starts[k], lens[k], vv)
	# Darken: 2-pole low-pass over the whole call.
	var l1 := 0.0; var l2 := 0.0
	var lk := _lp_k(v.lp, sr)
	for n in a.size():
		l1 += (a[n] - l1) * lk
		l2 += (l1 - l2) * lk
		a[n] = l2
	_fade_out(a, sr, 0.04)
	_normalize(a, 0.85)
	return [a]


## One call. No sine oscillators (they sound like a machine): the voice is a
## train of glottal pulses whose spacing and strength change every cycle
## (jitter/shimmer), two of them slightly apart like the two sides of a
## bird's syrinx (they beat and grind against each other), plus breath noise.
## That goes through three formant resonators that move as the beak opens
## and closes, "k-aa-w".
func _caw(a: PackedFloat32Array, sr: int, t0: float, length: float, v: Dictionary) -> void:
	var i0 := int(t0 * sr)
	var n := int(length * sr)
	var f0: float = v.f0
	var rasp: float = v.rasp
	var form: float = v.form
	var sub: float = v.sub
	var rattle: float = v.rattle
	var contour: String = v.contour
	var f1 := _bp_state(); var f2 := _bp_state(); var f3 := _bp_state()
	# Two pulse sources: [time to next pulse, current pulse decay value]
	var next := [0.0, 0.0]
	var ring := [0.0, 0.0]
	var side_ratio := 1.0 - 0.04 - sub * 0.06
	var drift := 0.0
	var hp := 0.0
	var hk := _lp_k(160.0, sr)
	var breath := 0.0
	var bk := _lp_k(1800.0, sr)
	for k in n:
		var i := i0 + k
		if i >= a.size():
			return
		var t := float(k) / sr
		var u := float(k) / n
		if k % 64 == 0: # beak opening: formants rise, then close again at the end
			var open := sin(PI * minf(u * 1.3, 1.0)) * (1.0 - 0.35 * u)
			_bp_set(f1, (380.0 + 420.0 * open) * form, 2.2, sr)
			_bp_set(f2, (900.0 + 450.0 * open) * form, 3.0, sr)
			_bp_set(f3, (1900.0 + 350.0 * open) * form, 4.0, sr)
		var env := minf(t / 0.015, 1.0) * clampf((length - t) / minf(0.09, length * 0.4), 0.0, 1.0)
		if rattle > 0.0:
			env *= 0.1 + 0.9 * pow(0.5 + 0.5 * sin(TAU * rattle * t), 3.0)
		var c := 1.0
		match contour:
			"fall": c = 0.88 + 0.16 * minf(u * 6.0, 1.0) - 0.22 * u * u
			"arch": c = 0.88 + 0.16 * sin(PI * minf(u * 1.4, 1.0))
			"flat": c = 0.96 + 0.05 * minf(u * 8.0, 1.0) - 0.05 * u
			"sag": c = 0.92 + 0.12 * minf(u * 5.0, 1.0) - 0.3 * u
			"rise": c = 0.84 + 0.28 * u * u + 0.05 * minf(u * 6.0, 1.0)
		drift = drift * 0.9995 + rng.randf_range(-1.0, 1.0) * 0.004 # slow wander
		var ff := f0 * c * (1.0 + drift)
		var x := 0.0
		for s in 2:
			next[s] -= 1.0
			if next[s] <= 0.0:
				# New cycle: irregular length and strength.
				var fs: float = ff * (side_ratio if s == 1 else 1.0)
				next[s] += sr / fs * (1.0 + rng.randf_range(-1.0, 1.0) * (0.04 + 0.1 * rasp))
				ring[s] = (1.0 if s == 0 else 0.55 + 0.35 * sub) * rng.randf_range(1.0 - 0.6 * rasp, 1.0)
			x += ring[s]
			ring[s] *= 0.82 # a soft pulse, not a click
		# Breath: noise, louder where the pulses are, darkened.
		breath += (rng.randf_range(-1.0, 1.0) - breath) * bk
		x += breath * rasp * (1.2 + 2.0 * (ring[0] + ring[1]))
		var y := _bp(f1, x) + _bp(f2, x) * 0.7 + _bp(f3, x) * 0.25
		hp += (y - hp) * hk
		a[i] += (y - hp) * env
