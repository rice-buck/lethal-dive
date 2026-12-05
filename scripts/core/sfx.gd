class_name Sfx
extends RefCounted
## Every sound in the game is synthesized here at startup (no audio files needed).
## Replace any entry with a real recording later by loading an AudioStream in stream().

const RATE := 22050
const ALL := ["amb_surface", "amb_under", "breath", "heartbeat", "sting", "bite", "bell_clank", "lever",
	"winch", "pickup", "drop", "stow", "scan", "sell", "flare_ignite", "flare_loop", "splash", "warn",
	"death", "step", "creak", "drone", "eel_hiss", "radar_ping", "watch_beep", "eel_lunge", "key_click", "crt_on", "spear_fire", "spear_reload", "drone_buzz", "crate_open", "shark_hurt",
	"diver_breath", "diver_aim", "diver_fire", "diver_banish", "metal_groan", "spear_hit_player", "boot_clank", "diver_spot", "diver_strike",
	"drip", "cave_rumble", "rock_crack", "rock_fall", "pebbles", "olm_click", "olm_roar", "chomp", "gasp", "exhale_burst",
	"angler_creak", "reel_click", "reel_tie", "mine_blast", "mine_chain"]

static var _cache: Dictionary = {}
static var _lowpass_idx := -1


static func preload_all() -> void:
	for id in ALL:
		stream(str(id))


static func stream(id: String) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id]
	var s := _generate(id)
	_cache[id] = s
	return s


## One-shot non-positional sound.
static func play(id: String, parent: Node, volume_db: float = 0.0, pitch: float = 1.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream(id)
	p.volume_db = volume_db
	p.pitch_scale = pitch
	parent.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p


## One-shot positional sound.
static func play_at(id: String, parent: Node, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0,
		max_dist: float = 45.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(id)
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.max_distance = max_dist
	p.unit_size = 8.0
	parent.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)
	return p


## Muffles everything while the camera is underwater.
static func set_underwater(on: bool) -> void:
	# The game's sounds run through the bus named "Master" (Voice renames the real output "Out"
	# so crew voices can skip this filter).
	var bus := maxi(AudioServer.get_bus_index("Master"), 0)
	if _lowpass_idx == -1:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 1100.0
		lp.resonance = 0.6
		AudioServer.add_bus_effect(bus, lp)
		_lowpass_idx = AudioServer.get_bus_effect_count(bus) - 1
	AudioServer.set_bus_effect_enabled(bus, _lowpass_idx, on)


# ------------------------------------------------------------------ synthesis

static func _generate(id: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	match id:
		"amb_surface":
			return _wav(_amb_surface(rng), true)
		"amb_under":
			return _wav(_amb_under(rng), true)
		"breath":
			return _wav(_bubbles(rng, 1.1, 9, 0.35), false)
		"heartbeat":
			return _wav(_heartbeat(), true)
		"sting":
			return _wav(_sting(rng), false)
		"bite":
			return _wav(_bite(rng), false)
		"bell_clank":
			return _wav(_metal(rng, 2.4, 170.0, 1.0), false)
		"lever":
			return _wav(_lever(rng), false)
		"winch":
			return _wav(_winch(rng), true)
		"pickup":
			return _wav(_sweep(0.16, 520.0, 980.0, 0.35), false)
		"drop":
			return _wav(_thud(rng, 0.25, 120.0, 0.5), false)
		"stow":
			return _wav(_metal(rng, 0.5, 420.0, 0.45), false)
		"scan":
			return _wav(_ping(), false)
		"sell":
			return _wav(_coins(), false)
		"flare_ignite":
			return _wav(_ignite(rng), false)
		"flare_loop":
			return _wav(_hiss(rng), true)
		"splash":
			return _wav(_splash(rng), false)
		"warn":
			return _wav(_warn(), false)
		"death":
			return _wav(_death(rng), false)
		"step":
			return _wav(_thud(rng, 0.14, 95.0, 0.35), false)
		"creak":
			return _wav(_creak(rng), false)
		"drone":
			return _wav(_drone(rng), true)
		"eel_hiss":
			return _wav(_eel_hiss(rng), false)
		"radar_ping":
			return _wav(_tone_blip(1760.0, 0.22, 18.0), false)
		"watch_beep":
			return _wav(_watch_beep(), false)
		"eel_lunge":
			return _wav(_eel_lunge(rng), false)
		"key_click":
			return _wav(_key_click(rng), false)
		"crt_on":
			return _wav(_crt_on(rng), false)
		"spear_fire":
			return _wav(_spear_fire(rng), false)
		"spear_reload":
			return _wav(_spear_reload(rng), false)
		"drone_buzz":
			return _wav(_drone_loop(rng), true)
		"diver_breath":
			return _wav(_diver_breath(rng), true)
		"diver_aim":
			return _wav(_diver_aim(rng), false)
		"diver_fire":
			return _wav(_spear_fire(rng), false)
		"diver_banish":
			return _wav(_diver_banish(rng), false)
		"metal_groan":
			return _wav(_metal_groan(rng), false)
		"spear_hit_player":
			return _wav(_spear_hit_player(rng), false)
		"drip":
			return _wav(_drip(rng), false)
		"cave_rumble":
			return _wav(_cave_rumble(rng), false)
		"rock_crack":
			return _wav(_rock_crack(rng), false)
		"rock_fall":
			return _wav(_rock_fall(rng), false)
		"mine_blast":
			return _wav(_mine_blast(rng), false)
		"mine_chain":
			return _wav(_mine_chain(rng), false)
		"pebbles":
			return _wav(_pebbles(rng), false)
		"olm_click":
			return _wav(_olm_click(rng), false)
		"olm_roar":
			return _wav(_olm_roar(rng), false)
		"chomp":
			return _wav(_chomp(rng), false)
		"gasp":
			return _wav(_gasp(rng), false)
		"exhale_burst":
			return _wav(_exhale_burst(rng), false)
		"angler_creak":
			return _wav(_angler_creak(rng), false)
		"reel_click":
			return _wav(_reel_click(rng), false)
		"reel_tie":
			return _wav(_reel_tie(rng), false)
		"boot_clank":
			return _wav(_boot_clank(rng), false)
		"diver_spot":
			return _wav(_diver_spot(rng), false)
		"diver_strike":
			return _wav(_diver_strike(rng), false)
		"crate_open":
			return _wav(_crate_open(rng), false)
		"shark_hurt":
			return _wav(_shark_hurt(rng), false)
	return _wav(PackedFloat32Array([0.0, 0.0]), false)


static func _wav(data: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var n := data.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = n
	return w


static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	b.fill(0.0)
	return b


## Crossfades the last `fade` seconds onto the start so the loop is seamless. Output is shorter by `fade`.
static func _loopify(d: PackedFloat32Array, fade: float) -> PackedFloat32Array:
	var f := int(fade * RATE)
	var n := d.size() - f
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = d[i]
	for i in f:
		var k := float(i) / float(f)
		out[i] = d[i] * k + d[n + i] * (1.0 - k)
	return out


static func _normalize(d: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0001
	for v in d:
		m = maxf(m, absf(v))
	var g := peak / m
	for i in d.size():
		d[i] *= g
	return d


static func _amb_surface(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 6.0
	var d := _buf(length + 0.5)
	var brown := 0.0
	var lp := 0.0
	var hp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		brown = brown * 0.995 + rng.randf_range(-1.0, 1.0) * 0.06
		lp += (brown - lp) * 0.08
		var white := rng.randf_range(-1.0, 1.0)
		hp += (white - hp) * 0.35
		var swell := 0.55 + 0.45 * sin(TAU * t / length) * sin(TAU * 2.0 * t / length + 1.0)
		d[i] = lp * swell * 1.3 + hp * 0.035 * swell
	return _normalize(_loopify(d, 0.5), 0.55)


static func _amb_under(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 8.0
	var d := _buf(length + 0.6)
	var brown := 0.0
	var lp := 0.0
	var lp2 := 0.0
	for i in d.size():
		var t := float(i) / RATE
		brown = brown * 0.998 + rng.randf_range(-1.0, 1.0) * 0.04
		lp += (brown - lp) * 0.02
		lp2 += (lp - lp2) * 0.05
		var drone := sin(TAU * 43.75 * t) * 0.18 + sin(TAU * 55.0 * t) * 0.12 * (0.6 + 0.4 * sin(TAU * t / length))
		var groan := sin(TAU * (110.0 + 6.0 * sin(TAU * t / length * 2.0)) * t) * 0.03 * pow(maxf(sin(TAU * t / length), 0.0), 6.0)
		d[i] = lp2 * 3.0 + drone + groan
	return _normalize(_loopify(d, 0.6), 0.6)


static func _bubbles(rng: RandomNumberGenerator, length: float, count: int, peak: float) -> PackedFloat32Array:
	var d := _buf(length)
	for b in count:
		var start := int(rng.randf_range(0.02, length - 0.15) * RATE)
		var dur := rng.randf_range(0.04, 0.09)
		var f0 := rng.randf_range(260.0, 520.0)
		var amp := rng.randf_range(0.4, 1.0)
		var ph := 0.0
		var n := int(dur * RATE)
		for i in n:
			var k := float(i) / float(n)
			var f := f0 * (1.0 + k * 1.6)
			ph += TAU * f / RATE
			var env := sin(PI * k) * (1.0 - k)
			if start + i < d.size():
				d[start + i] += sin(ph) * env * amp
	# soft exhale hiss
	var lp := 0.0
	for i in d.size():
		var k := float(i) / d.size()
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
		d[i] += lp * 0.18 * sin(PI * minf(k * 1.4, 1.0))
	return _normalize(d, peak)


static func _heartbeat() -> PackedFloat32Array:
	var d := _buf(1.0)
	for beat in [[0.0, 1.0], [0.27, 0.7]]:
		var s := int(float(beat[0]) * RATE)
		var a: float = beat[1]
		for i in int(0.22 * RATE):
			var t := float(i) / RATE
			var env := exp(-t * 16.0) * minf(t * 400.0, 1.0)
			d[s + i] += (sin(TAU * 46.0 * t) + 0.4 * sin(TAU * 92.0 * t)) * env * a
	return _normalize(d, 0.9)


static func _sting(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(1.8)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var env := minf(t * 30.0, 1.0) * exp(-t * 1.6)
		p1 += TAU * (58.0 - t * 8.0) / RATE
		p2 += TAU * (61.5 - t * 9.0) / RATE
		p3 += TAU * (1450.0 - t * 500.0) / RATE
		var saw := fmod(p1 / TAU, 1.0) * 2.0 - 1.0
		var saw2 := fmod(p2 / TAU, 1.0) * 2.0 - 1.0
		lp += ((saw + saw2) * 0.5 - lp) * 0.08
		var screech := sin(p3 + sin(t * 40.0) * 2.0) * 0.12 * exp(-t * 2.5)
		var noise := rng.randf_range(-1.0, 1.0) * 0.25 * exp(-t * 8.0)
		d[i] = (lp * 0.9 + screech + noise) * env
	return _normalize(d, 0.85)


static func _bite(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(0.7)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.3
		var crunch := 1.0 if rng.randf() < 0.02 * exp(-t * 6.0) else 0.0
		d[i] = lp * exp(-t * 7.0) * 0.8 + sin(TAU * 70.0 * t) * exp(-t * 10.0) + crunch * 0.6
	return _normalize(d, 0.95)


static func _metal(rng: RandomNumberGenerator, length: float, base: float, peak: float) -> PackedFloat32Array:
	var d := _buf(length)
	var partials := [1.0, 2.32, 3.98, 5.35, 8.1, 11.3]
	var amps := [1.0, 0.6, 0.45, 0.3, 0.2, 0.12]
	var decays := [1.2, 1.8, 2.6, 3.6, 5.0, 7.0]
	for i in d.size():
		var t := float(i) / RATE
		var s := 0.0
		for k in partials.size():
			s += sin(TAU * base * float(partials[k]) * t) * float(amps[k]) * exp(-t * float(decays[k]) * (2.4 / length))
		var click := rng.randf_range(-1.0, 1.0) * exp(-t * 120.0)
		d[i] = s * minf(t * 800.0, 1.0) + click * 0.5
	return _normalize(d, peak)


static func _lever(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(0.45)
	for c in [0.0, 0.16]:
		var s := int(float(c) * RATE)
		for i in int(0.12 * RATE):
			var t := float(i) / RATE
			var v := sin(TAU * 900.0 * t) * 0.4 + sin(TAU * 1650.0 * t) * 0.3 + rng.randf_range(-1.0, 1.0) * 0.4
			d[s + i] += v * exp(-t * 55.0)
	return _normalize(d, 0.6)


static func _winch(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(2.2)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var hum := 0.0
		for h in 5:
			hum += sin(TAU * 60.0 * float(h + 1) * t) / float(h + 1)
		var rattle := 0.6 + 0.4 * sin(TAU * 10.0 * t)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.1
		d[i] = hum * 0.35 * rattle + lp * 0.25
	return _normalize(_loopify(d, 0.2), 0.45)


static func _sweep(length: float, f0: float, f1: float, peak: float) -> PackedFloat32Array:
	var d := _buf(length)
	var ph := 0.0
	for i in d.size():
		var k := float(i) / d.size()
		ph += TAU * lerpf(f0, f1, k) / RATE
		d[i] = sin(ph) * sin(PI * k) * (1.0 - k * 0.5)
	return _normalize(d, peak)


static func _thud(rng: RandomNumberGenerator, length: float, f: float, peak: float) -> PackedFloat32Array:
	var d := _buf(length)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.15
		d[i] = sin(TAU * f * (1.0 - t * 1.5) * t) * exp(-t * 28.0) + lp * exp(-t * 40.0) * 0.6
	return _normalize(d, peak)


static func _ping() -> PackedFloat32Array:
	var d := _buf(1.3)
	for echo in [[0.0, 1.0], [0.28, 0.35], [0.56, 0.12]]:
		var s := int(float(echo[0]) * RATE)
		var a: float = echo[1]
		for i in int(0.6 * RATE):
			var t := float(i) / RATE
			if s + i < d.size():
				d[s + i] += (sin(TAU * 1240.0 * t) + 0.3 * sin(TAU * 2480.0 * t)) * exp(-t * 7.0) * minf(t * 300.0, 1.0) * a
	return _normalize(d, 0.45)


static func _coins() -> PackedFloat32Array:
	var d := _buf(0.8)
	for note in [[0.0, 1568.0], [0.09, 2093.0], [0.18, 2637.0]]:
		var s := int(float(note[0]) * RATE)
		var f: float = note[1]
		for i in int(0.6 * RATE):
			var t := float(i) / RATE
			if s + i < d.size():
				d[s + i] += sin(TAU * f * t) * exp(-t * 9.0) * minf(t * 500.0, 1.0)
	return _normalize(d, 0.45)


static func _ignite(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(0.9)
	for i in d.size():
		var t := float(i) / RATE
		var crackle := rng.randf_range(-1.0, 1.0) if rng.randf() < 0.3 else 0.0
		d[i] = (rng.randf_range(-1.0, 1.0) * 0.6 + crackle * 0.5) * minf(t * 60.0, 1.0) * exp(-t * 3.5)
	return _normalize(d, 0.6)


static func _hiss(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(2.2)
	var lp := 0.0
	for i in d.size():
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.45
		var crackle := rng.randf_range(-1.0, 1.0) * 0.8 if rng.randf() < 0.004 else 0.0
		d[i] = lp * 0.5 + crackle
	return _normalize(_loopify(d, 0.2), 0.3)


static func _splash(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(1.1)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.2
		d[i] = lp * minf(t * 40.0, 1.0) * exp(-t * 4.0)
	var b := _bubbles(rng, 1.1, 7, 0.5)
	for i in d.size():
		d[i] += b[i] * 0.5
	return _normalize(d, 0.6)


static func _warn() -> PackedFloat32Array:
	var d := _buf(0.6)
	for s0 in [0.0, 0.22]:
		var s := int(float(s0) * RATE)
		for i in int(0.13 * RATE):
			var t := float(i) / RATE
			d[s + i] += signf(sin(TAU * 880.0 * t)) * 0.3 * minf(t * 200.0, 1.0) * minf((0.13 - t) * 200.0, 1.0)
	return _normalize(d, 0.35)


static func _death(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(3.0)
	var ph := 0.0
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		ph += TAU * lerpf(110.0, 36.0, t / 3.0) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.03
		d[i] = (sin(ph) * 0.6 + sin(ph * 1.5) * 0.25 + lp * 1.5) * minf(t * 4.0, 1.0) * exp(-t * 0.6)
	return _normalize(d, 0.75)


static func _creak(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(1.4)
	var ph := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var f := 180.0 + sin(t * 3.0) * 40.0 + rng.randf_range(-10.0, 10.0)
		ph += TAU * f / RATE
		var grain := 1.0 if fmod(t * 60.0, 1.0) < 0.3 else 0.3
		d[i] = sin(ph) * grain * sin(PI * t / 1.4) * 0.6
	return _normalize(d, 0.35)


static func _drone(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Tension bed while the shark circles you.
	var length := 4.0
	var d := _buf(length + 0.4)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.01
		var tone := sin(TAU * 73.4 * t) * 0.35 + sin(TAU * 77.8 * t) * 0.3 + sin(TAU * 146.8 * t) * 0.08 * (0.5 + 0.5 * sin(TAU * t / length))
		d[i] = tone + lp * 2.0
	return _normalize(_loopify(d, 0.4), 0.5)


static func _eel_hiss(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Raspy hiss + low throat rattle.
	var d := _buf(1.0)
	var lp := 0.0
	var hp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.35
		hp = w - lp
		var rattle := 0.5 + 0.5 * signf(sin(TAU * 28.0 * t))
		var env := minf(t * 12.0, 1.0) * exp(-t * 2.8)
		d[i] = (hp * 0.6 * (0.7 + 0.3 * rattle) + sin(TAU * 95.0 * t) * 0.25 * rattle) * env
	return _normalize(d, 0.6)



static func _tone_blip(freq: float, dur: float, decay: float) -> PackedFloat32Array:
	var d := _buf(dur)
	for i in d.size():
		var t := float(i) / RATE
		d[i] = (sin(TAU * freq * t) * 0.8 + sin(TAU * freq * 2.0 * t) * 0.15) * exp(-t * decay) * minf(t * 400.0, 1.0)
	return _normalize(d, 0.4)


static func _watch_beep() -> PackedFloat32Array:
	# Two short square-ish digital-watch beeps.
	var d := _buf(0.32)
	for i in d.size():
		var t := float(i) / RATE
		var on := (t < 0.08) or (t > 0.15 and t < 0.23)
		d[i] = (signf(sin(TAU * 3100.0 * t)) * 0.35 + sin(TAU * 3100.0 * t) * 0.3) if on else 0.0
	return _normalize(d, 0.3)


static func _eel_lunge(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Water whoosh + guttural snap.
	var d := _buf(0.7)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * (0.08 + 0.25 * exp(-t * 6.0))
		var whoosh := lp * minf(t * 20.0, 1.0) * exp(-t * 4.0) * 2.2
		var growl := sin(TAU * (70.0 + 30.0 * sin(TAU * 13.0 * t)) * t) * 0.5 * exp(-t * 5.0)
		var snap := 0.0
		if t > 0.32 and t < 0.36:
			snap = rng.randf_range(-1.0, 1.0) * (1.0 - (t - 0.32) / 0.04)
		d[i] = whoosh + growl + snap
	return _normalize(d, 0.7)


static func _key_click(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var d := _buf(0.06)
	for i in d.size():
		var t := float(i) / RATE
		d[i] = (rng.randf_range(-1.0, 1.0) * 0.6 + sin(TAU * 2200.0 * t) * 0.4) * exp(-t * 90.0)
	return _normalize(d, 0.35)


static func _crt_on(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# CRT power-on: thump + rising whine.
	var d := _buf(0.8)
	for i in d.size():
		var t := float(i) / RATE
		var thump := sin(TAU * 55.0 * t) * exp(-t * 14.0)
		var whine := sin(TAU * (9000.0 + 6000.0 * t) * t) * 0.05 * minf(t * 3.0, 1.0) * exp(-t * 2.0)
		d[i] = thump + whine + rng.randf_range(-1.0, 1.0) * 0.08 * exp(-t * 10.0)
	return _normalize(d, 0.45)



static func _diver_breath(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Demand-valve regulator through a brass helmet: a rasping inhale with a whistle, a pause, then a
	# long gurgling exhale of bubbles. 4.2 s loop, slow and heavy.
	var length := 4.2
	var d := _buf(length)
	var lp := 0.0
	var lp2 := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.18
		lp2 += (w - lp2) * 0.04
		var v := 0.0
		if t < 1.3:
			var e := sin(PI * t / 1.3)
			v += (lp * 0.9 + sin(TAU * (720.0 + 60.0 * t) * t) * 0.05) * e * e
		elif t > 1.7 and t < 3.9:
			var tt := t - 1.7
			var e2 := sin(PI * tt / 2.2)
			var gurgle := 0.0
			var ph := fmod(tt * 11.0 + sin(tt * 3.0), 1.0)
			gurgle = sin(TAU * (240.0 + 300.0 * ph) * tt) * exp(-ph * 6.0)
			v += (lp2 * 2.2 + gurgle * 0.35) * e2
		d[i] = v
	return _normalize(d, 0.7)


static func _diver_aim(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Ratchet clicks of a band being drawn back + a sharp valve hiss.
	var d := _buf(0.9)
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		var clicks := 0.0
		for c in 3:
			var ct := t - 0.08 - float(c) * 0.12
			if ct > 0.0:
				clicks += sin(TAU * 1900.0 * ct) * exp(-ct * 220.0)
		var hiss := w * 0.35 * smoothstep(0.45, 0.5, t) * exp(-maxf(t - 0.5, 0.0) * 6.0)
		d[i] = clicks + hiss
	return _normalize(d, 0.7)


static func _diver_banish(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A long falling moan through the helmet with a rush of bubbles.
	var d := _buf(2.6)
	var lp := 0.0
	var ph := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.08
		ph += TAU * (210.0 - 120.0 * t / 2.6 + sin(t * 9.0) * 6.0) / RATE
		var env := minf(t * 4.0, 1.0) * exp(-t * 0.9)
		d[i] = (sin(ph) * 0.5 + sin(ph * 2.01) * 0.2 + lp * 1.5) * env
	return _normalize(d, 0.7)


static func _metal_groan(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Deep hull stress: a slow bending tone with grinding overtones.
	var d := _buf(3.0)
	var ph := 0.0
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.03
		ph += TAU * (48.0 + 14.0 * sin(t * 1.3) + lp * 30.0) / RATE
		var env := sin(PI * t / 3.0)
		d[i] = (sin(ph) * 0.6 + sin(ph * 2.7) * 0.25 + sin(ph * 4.1) * 0.1) * env
	return _normalize(d, 0.6)


static func _spear_hit_player(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Thud into a wetsuit + a metallic ring.
	var d := _buf(0.6)
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		d[i] = (sin(TAU * 90.0 * t) * exp(-t * 18.0) + w * 0.4 * exp(-t * 30.0) + sin(TAU * 2300.0 * t) * 0.15 * exp(-t * 9.0))
	return _normalize(d, 0.8)


static func _drip(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A water drop landing in a cave: a short rising "plink" with a little resonance.
	var d := _buf(0.5)
	var f0 := rng.randf_range(900.0, 1500.0)
	var ph := 0.0
	for i in d.size():
		var t := float(i) / RATE
		ph += TAU * (f0 + 900.0 * minf(t * 25.0, 1.0)) / RATE
		d[i] = sin(ph) * exp(-t * 18.0) + sin(ph * 0.5) * 0.3 * exp(-t * 9.0)
	return _normalize(d, 0.5)


static func _cave_rumble(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Rock shifting somewhere: a long low rumble with grinding crackle.
	var d := _buf(3.5)
	var lp := 0.0
	var lp2 := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.01
		lp2 += (w - lp2) * 0.15
		var env := sin(PI * t / 3.5) * (0.7 + 0.3 * sin(t * 5.0))
		var crackle := lp2 * (1.0 if rng.randf() < 0.02 else 0.15)
		d[i] = (lp * 12.0 + crackle) * env
	return _normalize(d, 0.8)


static func _mine_blast(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# An underwater explosion: a hard thump you feel more than hear, a roaring wall of noise,
	# then the gas bubble collapsing (a second, softer thud) and a long churning rumble.
	var d := _buf(4.5)
	var lp := 0.0
	var lp2 := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.02
		lp2 += (w - lp2) * 0.25
		var thump := sin(TAU * (55.0 - t * 25.0) * t) * exp(-t * 5.0) * 2.0
		var roar := (lp * 9.0 + lp2 * 0.6) * exp(-t * 1.6) * smoothstep(0.0, 0.01, t)
		var t2 := t - 0.42
		var collapse := sin(TAU * 42.0 * t2) * exp(-t2 * 7.0) * 1.2 if t2 > 0.0 else 0.0
		var churn := lp * 5.0 * exp(-t * 0.8) * (0.6 + 0.4 * sin(t * 9.0))
		d[i] = thump + roar + collapse + churn
	return _normalize(d, 1.0)


static func _mine_chain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A mooring chain shifting: a few dull metal clinks and a groan.
	var d := _buf(1.4)
	for k in rng.randi_range(3, 5):
		var t0 := rng.randf_range(0.0, 1.0)
		var f := rng.randf_range(700.0, 1300.0)
		var s0 := int(t0 * RATE)
		for j in int(0.25 * RATE):
			if s0 + j < d.size():
				var tt := float(j) / RATE
				d[s0 + j] += (sin(TAU * f * tt) + sin(TAU * f * 1.47 * tt) * 0.5) * exp(-tt * 18.0) * rng.randf_range(0.4, 1.0)
	for i in d.size():
		var t := float(i) / RATE
		d[i] += sin(TAU * (90.0 + sin(t * 3.0) * 8.0) * t) * 0.25 * sin(PI * t / 1.4)
	return _normalize(d, 0.5)


static func _rock_crack(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A sharp crack of stone, then a short grind.
	var d := _buf(0.9)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.3
		var crack := w * exp(-t * 60.0) + sin(TAU * 1800.0 * t) * 0.3 * exp(-t * 40.0)
		var grind := lp * 0.5 * smoothstep(0.05, 0.15, t) * exp(-t * 4.0)
		d[i] = crack + grind
	return _normalize(d, 0.85)


static func _rock_fall(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Rocks crashing down: several heavy impacts in a heap.
	var d := _buf(1.6)
	var hits: Array = []
	for k in 9:
		hits.append([rng.randf_range(0.0, 0.9), rng.randf_range(0.4, 1.0), rng.randf_range(50.0, 120.0)])
	for i in d.size():
		var t := float(i) / RATE
		var v := 0.0
		for h in hits:
			var ht: float = t - float(h[0])
			if ht > 0.0:
				v += (sin(TAU * float(h[2]) * ht) + rng.randf_range(-0.6, 0.6)) * float(h[1]) * exp(-ht * 14.0)
		d[i] = v
	return _normalize(d, 0.9)


static func _pebbles(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A thin trickle of grit: tiny ticks.
	var d := _buf(0.8)
	for k in 12:
		var t0 := rng.randf_range(0.0, 0.7)
		var f := rng.randf_range(2500.0, 4500.0)
		var s0 := int(t0 * RATE)
		for j in int(0.02 * RATE):
			if s0 + j < d.size():
				var tt := float(j) / RATE
				d[s0 + j] += sin(TAU * f * tt) * exp(-tt * 300.0) * rng.randf_range(0.3, 1.0)
	return _normalize(d, 0.5)


static func _olm_click(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A burst of wet clicks, like knuckles under water.
	var d := _buf(0.7)
	var n := rng.randi_range(4, 7)
	for k in n:
		var t0 := float(k) * rng.randf_range(0.07, 0.1)
		var s0 := int(t0 * RATE)
		var f := rng.randf_range(380.0, 620.0)
		for j in int(0.05 * RATE):
			if s0 + j < d.size():
				var tt := float(j) / RATE
				d[s0 + j] += (sin(TAU * f * tt) + rng.randf_range(-0.5, 0.5)) * exp(-tt * 90.0)
	return _normalize(d, 0.7)


static func _olm_roar(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A gaping, gurgling bellow through water.
	var d := _buf(1.4)
	var ph := 0.0
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.05
		ph += TAU * (70.0 + 30.0 * sin(t * 13.0) + 40.0 * t) / RATE
		var env := minf(t * 8.0, 1.0) * exp(-t * 1.6)
		d[i] = (sin(ph) * 0.5 + sin(ph * 1.5) * 0.25 + lp * 3.0) * env
	return _normalize(d, 0.9)


static func _chomp(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Jaws snapping shut: a heavy wet thud.
	var d := _buf(0.6)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.2
		d[i] = sin(TAU * (110.0 - 60.0 * t) * t) * exp(-t * 10.0) + lp * 1.5 * exp(-t * 20.0)
	return _normalize(d, 0.9)


static func _gasp(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Breaking into air: a sharp inhale through the regulator, then a sigh.
	var d := _buf(1.3)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.3
		var inhale := smoothstep(0.0, 0.15, t) * (1.0 - smoothstep(0.3, 0.45, t))
		var sigh := smoothstep(0.6, 0.75, t) * exp(-(t - 0.75) * 4.0) * 0.5
		d[i] = lp * (inhale + sigh)
	return _normalize(d, 0.6)


static func _exhale_burst(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Couldn't hold it: a cough and a big roar of bubbles.
	var d := _buf(1.6)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.12
		var cough := sin(TAU * 140.0 * t) * exp(-t * 20.0)
		var ph := fmod(t * 16.0, 1.0)
		var bubbles := sin(TAU * (300.0 + 500.0 * ph) * t) * exp(-ph * 5.0) * smoothstep(0.1, 0.2, t) * exp(-t * 1.5)
		d[i] = cough + bubbles * 0.6 + lp * 1.5 * exp(-t * 2.0)
	return _normalize(d, 0.85)


static func _angler_creak(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Something big opening its mouth very slowly: a low creak.
	var d := _buf(0.8)
	var ph := 0.0
	for i in d.size():
		var t := float(i) / RATE
		ph += TAU * (60.0 + 20.0 * t + rng.randf_range(-6.0, 6.0)) / RATE
		var saw := fmod(ph / TAU, 1.0) * 2.0 - 1.0
		d[i] = saw * sin(PI * t / 0.8) * (0.6 + 0.4 * sin(t * 90.0))
	return _normalize(d, 0.55)


static func _reel_click(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# The ratchet of a guideline reel paying out.
	var d := _buf(0.25)
	for k in 4:
		var s0 := int(float(k) * 0.05 * RATE)
		for j in int(0.01 * RATE):
			if s0 + j < d.size():
				var tt := float(j) / RATE
				d[s0 + j] += sin(TAU * 2600.0 * tt) * exp(-tt * 500.0) * rng.randf_range(0.7, 1.0)
	return _normalize(d, 0.5)


static func _reel_tie(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Line pulled tight round a rock: a taut twang.
	var d := _buf(0.4)
	for i in d.size():
		var t := float(i) / RATE
		d[i] = sin(TAU * (520.0 + rng.randf_range(-2.0, 2.0)) * t) * exp(-t * 12.0) + sin(TAU * 1040.0 * t) * 0.3 * exp(-t * 18.0)
	return _normalize(d, 0.5)


static func _boot_clank(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# A lead boot coming down on steel deck plating: dull thud + a short metallic ring.
	var d := _buf(0.7)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.08
		var thud := sin(TAU * (70.0 - 30.0 * t) * t) * exp(-t * 14.0)
		var ring := (sin(TAU * 410.0 * t) * 0.5 + sin(TAU * 663.0 * t) * 0.35 + sin(TAU * 1170.0 * t) * 0.15) * exp(-t * 9.0) * 0.35
		d[i] = thud + ring + lp * 2.0 * exp(-t * 30.0)
	return _normalize(d, 0.8)


static func _diver_spot(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# He's seen you: a deep groan through the helmet rising under a metal-on-metal shriek.
	var d := _buf(1.8)
	var ph := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.25
		ph += TAU * (55.0 + 25.0 * t) / RATE
		ph2 += TAU * (1350.0 + 380.0 * sin(t * 7.0) + 220.0 * t) / RATE
		var groan := (sin(ph) * 0.6 + sin(ph * 2.02) * 0.3 + sin(ph * 3.1) * 0.15) * minf(t * 6.0, 1.0) * exp(-t * 0.9)
		var shriek := (sin(ph2) * 0.25 + lp * 0.15) * smoothstep(0.1, 0.4, t) * exp(-t * 1.6)
		d[i] = groan + shriek
	return _normalize(d, 0.85)


static func _diver_strike(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Wooden gun butt into you: a heavy blunt hit with a crack.
	var d := _buf(0.5)
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		d[i] = sin(TAU * 85.0 * t) * exp(-t * 16.0) + w * 0.6 * exp(-t * 45.0) + sin(TAU * 900.0 * t) * 0.15 * exp(-t * 25.0)
	return _normalize(d, 0.85)


static func _spear_fire(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Band snap (thwack) + whoosh of the spear leaving.
	var d := _buf(0.5)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.2
		var snap := (sin(TAU * 180.0 * t) * 0.8 + w * 0.5) * exp(-t * 40.0)
		var whoosh := lp * 1.6 * minf(t * 30.0, 1.0) * exp(-t * 7.0)
		d[i] = snap + whoosh
	return _normalize(d, 0.75)


static func _spear_reload(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Two mechanical clicks and a rubber stretch.
	var d := _buf(0.45)
	for i in d.size():
		var t := float(i) / RATE
		var v := 0.0
		for c in [0.0, 0.3]:
			var tc := t - float(c)
			if tc >= 0.0:
				v += (rng.randf_range(-1.0, 1.0) * 0.6 + sin(TAU * 1500.0 * tc) * 0.5) * exp(-tc * 120.0)
		v += sin(TAU * (90.0 + 200.0 * t) * t) * 0.25 * exp(-absf(t - 0.15) * 25.0)
		d[i] = v
	return _normalize(d, 0.5)


static func _drone_loop(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Four rotors buzzing, seamless 1 s loop.
	var d := _buf(1.0)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var v := 0.0
		for f in [118.0, 124.0, 131.0, 137.0]:
			v += (fposmod(t * float(f), 1.0) * 2.0 - 1.0) * 0.18
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.05
		d[i] = v + lp * 0.6
	return _normalize(d, 0.45)


static func _crate_open(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Latches clack, lid creaks open.
	var d := _buf(0.9)
	for i in d.size():
		var t := float(i) / RATE
		var v := 0.0
		for c in [0.0, 0.08]:
			var tc := t - float(c)
			if tc >= 0.0:
				v += rng.randf_range(-1.0, 1.0) * exp(-tc * 80.0)
		v += sin(TAU * (220.0 + 80.0 * sin(TAU * 7.0 * t)) * t) * 0.2 * smoothstep(0.15, 0.3, t) * exp(-(t - 0.15) * 4.0)
		d[i] = v
	return _normalize(d, 0.55)


static func _shark_hurt(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Thrash: churned water + low thump.
	var d := _buf(1.0)
	var lp := 0.0
	for i in d.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.12
		d[i] = lp * 2.0 * absf(sin(TAU * 6.0 * t)) * exp(-t * 2.5) + sin(TAU * 48.0 * t) * exp(-t * 9.0)
	return _normalize(d, 0.7)
