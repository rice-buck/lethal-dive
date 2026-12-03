class_name ReefFlora
extends RefCounted
## Procedural mesh prototypes for the reef (built once, cached, instanced many times).
## Most meshes use white/grey vertex colors so per-instance colors tint them.

static var _cache: Dictionary = {}


static func get_mesh(id: String, variant: int = 0) -> ArrayMesh:
	var key := "%s_%d" % [id, variant]
	if _cache.has(key):
		return _cache[key]
	var m: ArrayMesh
	match id:
		"staghorn":
			m = _staghorn(variant)
		"brain":
			m = _brain(variant)
		"table":
			m = _table(variant)
		"tubes":
			m = _tubes(variant)
		"fan":
			m = _fan(variant)
		"anemone":
			m = _anemone(variant)
		"sponge":
			m = _sponge(variant)
		"soft":
			m = _soft(variant)
		"grass":
			m = _grass()
		"kelp":
			m = _kelp(variant)
		"starfish":
			m = _starfish()
		"urchin":
			m = _urchin()
		"shell":
			m = _shell()
		"rock":
			m = _rock(variant)
		"fish":
			m = _fish(variant)
		"ray":
			m = _ray()
		"jelly":
			m = _jelly()
		"shark":
			m = _shark()
		"palm":
			m = _palm(variant)
		"gull":
			m = _gull()
		"glow":
			m = _glow(variant)
		"seeds":
			m = _seeds()
		"turtle":
			m = _turtle()
		"crab":
			m = _crab()
		_:
			var k := MeshKit.new()
			k.box(Vector3.ONE * 0.3, Transform3D.IDENTITY, Color.MAGENTA)
			m = k.commit()
	_cache[key] = m
	return m


static func _xf(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, s: Vector3 = Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(rot_deg * (PI / 180.0)).scaled_local(s)
	return Transform3D(b, pos)


# ------------------------------------------------------------------ corals

static func _staghorn(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 100 + v
	for trunk in rng.randi_range(3, 5):
		var dir := Vector3(rng.randf_range(-0.5, 0.5), 1.0, rng.randf_range(-0.5, 0.5)).normalized()
		var start := Vector3(rng.randf_range(-0.25, 0.25), 0.0, rng.randf_range(-0.25, 0.25))
		_branch(k, rng, start, dir, rng.randf_range(0.5, 0.8), 0.07, 0)
	return k.commit()


static func _branch(k: MeshKit, rng: RandomNumberGenerator, start: Vector3, dir: Vector3, length: float, radius: float, depth: int) -> void:
	var end := start + dir * length
	var tip_c := Color(1.0, 1.0, 1.0)
	var base_c := Color(0.75, 0.75, 0.75)
	k.rod(start, end, radius, radius * 0.72, base_c.lerp(tip_c, depth / 3.0), 6, false, base_c.lerp(tip_c, (depth + 1) / 3.0))
	if depth >= 3:
		k.sphere(radius * 0.75, Transform3D(Basis(), end), Color(1.1, 1.1, 1.1), 3, 6)
		return
	for i in rng.randi_range(1, 3):
		var nd := (dir + Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(0.0, 0.4), rng.randf_range(-0.7, 0.7))).normalized()
		_branch(k, rng, end, nd, length * rng.randf_range(0.6, 0.85), radius * 0.72, depth + 1)


static func _brain(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rings := 10
	var segs := 20
	var prof: Array = []
	var cols: Array = []
	for i in rings + 1:
		var th := -0.25 + (PI * 0.5 + 0.25) * float(i) / float(rings)
		prof.append(Vector2(cos(th) * 1.0, sin(th) * 0.75 + 0.18))
		var groove := 0.78 + 0.22 * sin(float(i) * 2.7 + float(v))
		cols.append(Color(groove, groove, groove))
	k.lathe(prof, segs, Transform3D.IDENTITY, Color.WHITE, cols, true, false)
	# meandering ridges
	var rng := RandomNumberGenerator.new()
	rng.seed = 200 + v
	for r in 9:
		var a := rng.randf() * TAU
		var e := rng.randf_range(0.2, 1.2)
		var p0 := Vector3(cos(a) * cos(e), sin(e) * 0.75 + 0.18, sin(a) * cos(e)) * 1.0
		var p1 := Vector3(cos(a + 0.5) * cos(e + 0.2), sin(e + 0.2) * 0.75 + 0.18, sin(a + 0.5) * cos(e + 0.2))
		k.rod(p0, p1, 0.045, 0.045, Color(1.05, 1.05, 1.05), 5, true)
	return k.commit()


static func _table(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	k.cylinder(0.14, 0.1, 0.7, _xf(Vector3(0, 0.35, 0)), Color(0.7, 0.7, 0.7), 8)
	# wavy plate
	var segs := 22
	var r := 1.0
	var top := 0.78
	var nu := Vector3.UP
	for j in segs:
		var a0 := TAU * float(j) / float(segs)
		var a1 := TAU * float(j + 1) / float(segs)
		var w0 := 1.0 + 0.08 * sin(a0 * 7.0 + float(v))
		var w1 := 1.0 + 0.08 * sin(a1 * 7.0 + float(v))
		var e0 := Vector3(cos(a0) * r * w0, top + 0.05 * sin(a0 * 5.0), sin(a0) * r * w0)
		var e1 := Vector3(cos(a1) * r * w1, top + 0.05 * sin(a1 * 5.0), sin(a1) * r * w1)
		var c := Vector3(0, top + 0.06, 0)
		k.tri(c, e0, e1, nu, nu, nu, Color.WHITE, Color(0.9, 0.9, 0.9), Color(0.9, 0.9, 0.9))
		var c2 := Vector3(0, top - 0.05, 0)
		var b0 := e0 - Vector3(0, 0.08, 0)
		var b1 := e1 - Vector3(0, 0.08, 0)
		k.tri(c2, b0, b1, -nu, -nu, -nu, Color(0.6, 0.6, 0.6), Color(0.6, 0.6, 0.6), Color(0.6, 0.6, 0.6))
		var en := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		k.quad(e0, e1, b1, b0, en, Color(0.8, 0.8, 0.8))
	return k.commit()


static func _tubes(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + v
	for i in rng.randi_range(4, 7):
		var r := rng.randf_range(0.09, 0.17)
		var h := rng.randf_range(0.4, 1.3)
		var pos := Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
		var tilt := Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-12, 12))
		var prof := [Vector2(r * 1.1, 0.0), Vector2(r, h * 0.6), Vector2(r * 1.15, h), Vector2(r * 0.8, h + 0.02), Vector2(r * 0.75, h - 0.15)]
		var cols := [Color(0.7, 0.7, 0.7), Color(0.95, 0.95, 0.95), Color(1.1, 1.1, 1.1), Color(0.5, 0.5, 0.5), Color(0.15, 0.12, 0.12)]
		k.lathe(prof, 10, _xf(pos, tilt), Color.WHITE, cols, false, false)
		k.cylinder(r * 0.76, r * 0.76, 0.02, _xf(pos + Vector3(0, h - 0.14, 0), tilt), Color(0.08, 0.06, 0.06), 10)
	return k.commit()


static func _fan(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 400 + v
	_fan_branch(k, rng, Vector3.ZERO, Vector3(0, 1, 0), 0.55, 0.035, 0)
	return k.commit()


static func _fan_branch(k: MeshKit, rng: RandomNumberGenerator, start: Vector3, dir: Vector3, length: float, radius: float, depth: int) -> void:
	var end := start + dir * length
	k.rod(start, end, radius, radius * 0.8, Color(0.85, 0.85, 0.85), 4, false, Color(1.0, 1.0, 1.0))
	if depth >= 4:
		return
	for s in [-1.0, 1.0]:
		var ang: float = s * rng.randf_range(0.25, 0.6)
		var nd := Vector3(dir.x * cos(ang) - dir.y * sin(ang), dir.x * sin(ang) + dir.y * cos(ang), 0.0).normalized()
		_fan_branch(k, rng, end, nd, length * rng.randf_range(0.7, 0.85), radius * 0.78, depth + 1)


static func _anemone(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 500 + v
	k.cylinder(0.22, 0.26, 0.25, _xf(Vector3(0, 0.12, 0)), Color(0.6, 0.6, 0.6), 12)
	k.cylinder(0.12, 0.12, 0.02, _xf(Vector3(0, 0.255, 0)), Color(0.3, 0.3, 0.3), 10)
	for i in 26:
		var a := TAU * float(i) / 26.0 + rng.randf() * 0.2
		var rr := rng.randf_range(0.1, 0.24)
		var base := Vector3(cos(a) * rr, 0.24, sin(a) * rr)
		var dir := Vector3(cos(a) * 0.6, 1.0, sin(a) * 0.6).normalized()
		var len := rng.randf_range(0.25, 0.45)
		k.rod(base, base + dir * len, 0.025, 0.012, Color(0.9, 0.9, 0.9), 4, false, Color(1.3, 1.3, 1.3))
	return k.commit()


static func _sponge(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var h := 0.9 + float(v) * 0.25
	var prof := [Vector2(0.3, 0.0), Vector2(0.42, h * 0.4), Vector2(0.48, h), Vector2(0.38, h + 0.03), Vector2(0.34, h - 0.3)]
	var cols := [Color(0.6, 0.6, 0.6), Color(0.9, 0.9, 0.9), Color(1.0, 1.0, 1.0), Color(0.55, 0.55, 0.55), Color(0.2, 0.15, 0.15)]
	k.lathe(prof, 12, Transform3D.IDENTITY, Color.WHITE, cols, true, false, 0.0, true)
	k.cylinder(0.34, 0.34, 0.02, _xf(Vector3(0, h - 0.29, 0)), Color(0.1, 0.08, 0.08), 12)
	return k.commit()


static func _soft(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 600 + v
	for i in rng.randi_range(5, 9):
		var p := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.15, 0.6), rng.randf_range(-0.35, 0.35))
		var r := rng.randf_range(0.12, 0.26)
		k.rod(Vector3(p.x * 0.4, 0, p.z * 0.4), p, 0.07, 0.05, Color(0.75, 0.75, 0.75), 6, false)
		k.sphere(r, _xf(p, Vector3.ZERO, Vector3(1.0, 0.8, 1.0)), Color(1.0, 1.0, 1.0), 5, 8)
	return k.commit()


static func _grass() -> ArrayMesh:
	var k := MeshKit.new()
	k.slab([Vector2(-0.035, 0.0), Vector2(0.035, 0.0), Vector2(0.02, 0.7), Vector2(0.0, 1.0), Vector2(-0.02, 0.7)], 0.01,
		Transform3D.IDENTITY, Color.WHITE)
	return k.commit()


static func _kelp(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 700 + v
	var h := 12.0
	k.rod(Vector3.ZERO, Vector3(0, h, 0), 0.05, 0.03, Color(0.7, 0.7, 0.7), 5, false)
	var y := 0.6
	var side := 1.0
	while y < h:
		var len := rng.randf_range(0.6, 1.1)
		var w := rng.randf_range(0.12, 0.2)
		var ang := rng.randf() * 360.0
		var xf := _xf(Vector3(0, y, 0), Vector3(0, ang, side * 35.0))
		k.slab([Vector2(0, 0), Vector2(w, len * 0.3), Vector2(w * 0.6, len), Vector2(0, len * 0.9), Vector2(-w * 0.3, len * 0.4)], 0.01, xf, Color.WHITE)
		y += rng.randf_range(0.35, 0.6)
		side = -side
	k.sphere(0.08, _xf(Vector3(0, h, 0)), Color(1.2, 1.2, 1.0), 4, 6)
	return k.commit()


static func _starfish() -> ArrayMesh:
	var k := MeshKit.new()
	var pts: Array = []
	for i in 10:
		var a := TAU * float(i) / 10.0
		var r := 0.2 if i % 2 == 0 else 0.07
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	k.slab(pts, 0.04, _xf(Vector3(0, 0.02, 0), Vector3(-90, 0, 0)), Color.WHITE)
	return k.commit()


static func _urchin() -> ArrayMesh:
	var k := MeshKit.new()
	k.sphere(0.1, _xf(Vector3(0, 0.08, 0), Vector3.ZERO, Vector3(1, 0.8, 1)), Color(0.35, 0.35, 0.35), 5, 8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 34:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1), rng.randf_range(-1, 1)).normalized()
		k.rod(Vector3(0, 0.08, 0) + d * 0.08, Vector3(0, 0.08, 0) + d * rng.randf_range(0.22, 0.32), 0.012, 0.002, Color(0.25, 0.25, 0.25), 3, false)
	return k.commit()


static func _shell() -> ArrayMesh:
	var k := MeshKit.new()
	var prof: Array = []
	for i in 7:
		var t := float(i) / 6.0
		prof.append(Vector2(sin(t * PI * 0.5) * 0.12, cos(t * PI * 0.5) * 0.05))
	prof.reverse()
	k.lathe(prof, 9, _xf(Vector3(0, 0.0, 0), Vector3.ZERO, Vector3(1, 1, 0.8)), Color.WHITE, [], false, false, 0.0, true)
	for i in 6:
		var a := -0.9 + float(i) * 0.36
		k.rod(Vector3(0, 0.05, 0), Vector3(sin(a) * 0.12, 0.0, cos(a) * 0.1), 0.006, 0.006, Color(0.75, 0.7, 0.65), 3, false)
	return k.commit()


static func _rock(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	k.rock(1.0, _xf(Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.75 + float(v % 3) * 0.15, 1.0)), Color(1, 1, 1), 1000 + v, 5, 9, 0.3)
	if v % 2 == 0:
		k.rock(0.55, _xf(Vector3(0.75, -0.1, 0.3)), Color(0.95, 0.95, 0.95), 2000 + v, 4, 7, 0.3)
	return k.commit()


# ------------------------------------------------------------------ creatures

static func _fish(v: int) -> ArrayMesh:
	# Nose at -Z, ~0.32 m long. White-ish with darker back; instance color tints.
	var k := MeshKit.new()
	var prof := [Vector2(0.0, -0.16), Vector2(0.035, -0.13), Vector2(0.05, -0.06), Vector2(0.045, 0.04), Vector2(0.02, 0.1), Vector2(0.008, 0.13)]
	var cols := [Color(0.9, 0.9, 0.9), Color(1, 1, 1), Color(1, 1, 1), Color(0.95, 0.95, 0.95), Color(0.9, 0.9, 0.9), Color(0.8, 0.8, 0.8)]
	var body_xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled_local(Vector3(0.55 if v == 1 else 0.7, 1.0, 1.35 if v == 1 else 1.0)), Vector3.ZERO)
	k.lathe(prof, 8, body_xf, Color.WHITE, cols)
	var tail := [Vector2(0.0, 0.0), Vector2(0.07, 0.07), Vector2(0.05, 0.0), Vector2(0.07, -0.07)]
	k.slab(tail, 0.008, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, 0.12)), Color(0.85, 0.85, 0.85))
	k.slab([Vector2(-0.05, 0.0), Vector2(0.03, 0.0), Vector2(-0.02, 0.05 if v != 1 else 0.09)], 0.006,
		Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0.035, 0.0)), Color(0.8, 0.8, 0.8))
	k.sphere(0.009, _xf(Vector3(0.026, 0.01, -0.11)), Color(0.02, 0.02, 0.02), 3, 5)
	k.sphere(0.009, _xf(Vector3(-0.026, 0.01, -0.11)), Color(0.02, 0.02, 0.02), 3, 5)
	return k.commit()


static func _ray() -> ArrayMesh:
	# Eagle ray, nose at -Z, wingspan along X (~3.2 m).
	var k := MeshKit.new()
	var wing := [Vector2(0.0, -0.7), Vector2(0.6, -0.35), Vector2(1.6, 0.15), Vector2(0.9, 0.2), Vector2(0.2, 0.5), Vector2(0.0, 0.5)]
	k.slab(wing, 0.06, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color.WHITE)
	var wing2: Array = []
	for p in wing:
		wing2.append(Vector2(-p.x, p.y))
	k.slab(wing2, 0.06, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color.WHITE)
	k.sphere(0.22, _xf(Vector3(0, 0.03, -0.55), Vector3.ZERO, Vector3(0.9, 0.6, 1.3)), Color.WHITE, 5, 8)
	k.rod(Vector3(0, 0, 0.45), Vector3(0, 0, 2.4), 0.03, 0.005, Color(0.8, 0.8, 0.8), 4, false)
	return k.commit()


static func _jelly() -> ArrayMesh:
	var k := MeshKit.new()
	var prof: Array = []
	for i in 7:
		var t := float(i) / 6.0
		prof.append(Vector2(sin(t * PI * 0.5) * 0.35, cos(t * PI * 0.5) * 0.3))
	prof.reverse()
	k.lathe(prof, 14, Transform3D.IDENTITY, Color.WHITE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	for i in 12:
		var a := TAU * float(i) / 12.0
		var top := Vector3(cos(a) * 0.28, 0.0, sin(a) * 0.28)
		var bot := top * 0.6 + Vector3(rng.randf_range(-0.1, 0.1), -rng.randf_range(0.8, 1.5), rng.randf_range(-0.1, 0.1))
		k.rod(top, bot, 0.012, 0.004, Color(0.8, 0.8, 0.8), 3, false)
	for i in 4:
		var a := TAU * float(i) / 4.0
		k.rod(Vector3(cos(a) * 0.05, 0.0, sin(a) * 0.05), Vector3(cos(a) * 0.12, -0.7, sin(a) * 0.12), 0.04, 0.015, Color(1.2, 1.2, 1.2), 5, false)
	return k.commit()


static func _shark() -> ArrayMesh:
	# ~3.4 m reef shark. Nose at -Z. Vertex colors darken eyes, gills, mouth (shader adds countershading).
	var k := MeshKit.new()
	var body := [
		Vector2(0.0, -1.7), Vector2(0.12, -1.6), Vector2(0.24, -1.4), Vector2(0.33, -1.05), Vector2(0.38, -0.6),
		Vector2(0.37, -0.1), Vector2(0.31, 0.4), Vector2(0.22, 0.85), Vector2(0.13, 1.2), Vector2(0.08, 1.45), Vector2(0.06, 1.55)]
	# Lathe along Y, then rotate Y→+Z and squash: narrower than tall.
	var body_xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled_local(Vector3(0.78, 1.0, 1.0)), Vector3.ZERO)
	k.lathe(body, 14, body_xf, Color.WHITE)
	# Snout flattening hint: darker mouth line
	k.box(Vector3(0.36, 0.02, 0.32), _xf(Vector3(0, -0.13, -1.28), Vector3(8, 0, 0)), Color(0.15, 0.12, 0.12))
	# Eyes
	for s in [-1.0, 1.0]:
		k.sphere(0.035, _xf(Vector3(s * 0.2, 0.06, -1.32)), Color(0.02, 0.02, 0.02), 4, 6)
		# Gill slits
		for g in 4:
			var gz := -0.92 + g * 0.07
			k.box(Vector3(0.01, 0.16, 0.015), _xf(Vector3(s * 0.285, -0.02, gz), Vector3(0, 0, s * 8.0)), Color(0.25, 0.25, 0.27))
	# Dorsal fin
	k.slab([Vector2(-0.4, 0.0), Vector2(0.25, 0.0), Vector2(0.28, 0.05), Vector2(0.2, 0.6)], 0.05,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0.3, -0.25)), Color(0.95, 0.95, 0.95))
	# Second dorsal + anal fins
	k.slab([Vector2(-0.08, 0.0), Vector2(0.08, 0.0), Vector2(0.0, 0.12)], 0.03,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0.17, 0.75)), Color.WHITE)
	k.slab([Vector2(-0.08, 0.0), Vector2(0.08, 0.0), Vector2(0.02, -0.12)], 0.03,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, -0.15, 0.8)), Color.WHITE)
	# Pectoral fins (swept back, slightly down)
	for s in [-1.0, 1.0]:
		var pts := [Vector2(0.0, -0.15), Vector2(0.0, 0.15), Vector2(0.6, 0.35), Vector2(0.55, 0.22)]
		var pb := Basis(Vector3.RIGHT, PI * 0.5)
		if s < 0.0:
			pts = [Vector2(0.0, -0.15), Vector2(0.0, 0.15), Vector2(-0.6, 0.35), Vector2(-0.55, 0.22)]
		var xf := Transform3D(Basis(Vector3.FORWARD, s * -0.35) * pb, Vector3(s * 0.25, -0.15, -0.55))
		k.slab(pts, 0.04, xf, Color(0.92, 0.92, 0.92))
	# Tail (heterocercal: bigger upper lobe)
	k.slab([Vector2(0.0, 0.0), Vector2(0.15, 0.0), Vector2(0.55, 0.72), Vector2(0.42, 0.75)], 0.04,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0.0, 1.45)), Color(0.95, 0.95, 0.95))
	k.slab([Vector2(0.0, 0.0), Vector2(0.15, 0.0), Vector2(0.4, -0.42), Vector2(0.3, -0.45)], 0.04,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0.0, 1.45)), Color(0.95, 0.95, 0.95))
	return k.commit()


# ------------------------------------------------------------------ shore

static func _palm(v: int) -> ArrayMesh:
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 800 + v
	var h := 6.5 + float(v) * 0.6
	var bend := rng.randf_range(0.6, 1.4)
	var prev := Vector3.ZERO
	var segs := 7
	for i in segs:
		var t := float(i + 1) / float(segs)
		var p := Vector3(bend * t * t, h * t, 0)
		var shade := 0.85 + 0.15 * float(i % 2)
		k.rod(prev, p, lerpf(0.24, 0.15, t - 0.14), lerpf(0.24, 0.15, t), Color(0.5 * shade, 0.38 * shade, 0.24 * shade), 8, false)
		prev = p
	k.sphere(0.32, _xf(prev), Color(0.35, 0.28, 0.15), 4, 7)
	for f in 8:
		var a := TAU * float(f) / 8.0 + rng.randf() * 0.3
		var droop := rng.randf_range(25.0, 45.0)
		var xf := Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.BACK, deg_to_rad(-droop)), prev)
		k.slab([Vector2(0.0, -0.05), Vector2(1.2, -0.35), Vector2(2.6, -1.1), Vector2(1.3, 0.05), Vector2(0.0, 0.08)], 0.03,
			xf * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color(0.22, 0.52, 0.2))
	for c in 3:
		var a := TAU * float(c) / 3.0
		k.sphere(0.13, _xf(prev + Vector3(cos(a) * 0.25, -0.3, sin(a) * 0.25)), Color(0.4, 0.3, 0.12), 4, 6)
	return k.commit()


static func _gull() -> ArrayMesh:
	var k := MeshKit.new()
	k.sphere(0.12, _xf(Vector3.ZERO, Vector3.ZERO, Vector3(0.8, 0.8, 2.0)), Color(0.95, 0.95, 0.95), 4, 7)
	for s in [-1.0, 1.0]:
		k.slab([Vector2(0.0, -0.1), Vector2(s * 0.5, -0.05), Vector2(s * 0.9, 0.12), Vector2(s * 0.45, 0.12), Vector2(0.0, 0.12)], 0.02,
			Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.03, 0)), Color(0.85, 0.85, 0.88))
	k.box(Vector3(0.04, 0.03, 0.1), _xf(Vector3(0, 0, -0.27)), Color(1.0, 0.7, 0.1))
	return k.commit()


# ------------------------------------------------------------------ Phase 4.1 additions

static func _glow(v: int) -> ArrayMesh:
	# Bioluminescent tube plant (sinkholes, drop-off): bulbs at the tips glow (reef shader emission).
	var k := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 950 + v
	for i in rng.randi_range(4, 7):
		var base := Vector3(rng.randf_range(-0.25, 0.25), 0.0, rng.randf_range(-0.25, 0.25))
		var tip := base + Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.5, 1.1), rng.randf_range(-0.2, 0.2))
		k.rod(base, tip, 0.035, 0.02, Color(0.35, 0.35, 0.4), 5, false, Color(0.7, 0.7, 0.75))
		k.sphere(0.07, Transform3D(Basis().scaled(Vector3(1, 1.4, 1)), tip + Vector3(0, 0.05, 0)), Color(1.2, 1.2, 1.2), 4, 7)
	return k.commit()


static func _seeds() -> ArrayMesh:
	var k := MeshKit.new()
	for i in 6:
		var a := TAU * float(i) / 6.0
		k.sphere(0.06, _xf(Vector3(cos(a) * 0.07, -float(i % 3) * 0.06, sin(a) * 0.07)), Color.WHITE, 3, 6)
	return k.commit()


static func _turtle() -> ArrayMesh:
	# Sea turtle, nose at -Z, flippers span along X (flap via the ray shader).
	var k := MeshKit.new()
	var shell: Array = []
	for i in 7:
		var t := float(i) / 6.0
		shell.append(Vector2(sin(t * PI * 0.5) * 0.55, cos(t * PI * 0.5) * 0.25))
	shell.reverse()
	k.lathe(shell, 12, _xf(Vector3.ZERO, Vector3.ZERO, Vector3(0.9, 1.0, 1.25)), Color(0.42, 0.36, 0.22), [], false, false, 0.0, true)
	k.cylinder(0.5, 0.5, 0.06, _xf(Vector3(0, -0.02, 0), Vector3.ZERO, Vector3(0.9, 1.0, 1.25)), Color(0.85, 0.8, 0.6), 12)
	k.sphere(0.13, _xf(Vector3(0, 0.03, -0.78), Vector3.ZERO, Vector3(1.0, 0.85, 1.2)), Color(0.5, 0.5, 0.35), 5, 8)
	k.sphere(0.02, _xf(Vector3(0.08, 0.07, -0.86)), Color(0.02, 0.02, 0.02), 2, 4)
	k.sphere(0.02, _xf(Vector3(-0.08, 0.07, -0.86)), Color(0.02, 0.02, 0.02), 2, 4)
	for s in [-1.0, 1.0]:
		var sd: float = s
		k.slab([Vector2(0.0, -0.1), Vector2(0.95 * sd, 0.15), Vector2(0.85 * sd, 0.3), Vector2(0.0, 0.12)], 0.04,
			Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.35 * sd, -0.02, -0.35)), Color(0.5, 0.5, 0.35))
		k.slab([Vector2(0.0, -0.06), Vector2(0.4 * sd, 0.12), Vector2(0.0, 0.1)], 0.03,
			Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.3 * sd, -0.02, 0.5)), Color(0.5, 0.5, 0.35))
	return k.commit()


static func _crab() -> ArrayMesh:
	var k := MeshKit.new()
	var shell := Color(0.85, 0.3, 0.15)
	k.sphere(0.1, _xf(Vector3(0, 0.06, 0), Vector3.ZERO, Vector3(1.3, 0.55, 1.0)), shell, 4, 10)
	for s in [-1.0, 1.0]:
		var sd: float = s
		for l in 3:
			var z := -0.04 + l * 0.04
			k.rod(Vector3(0.1 * sd, 0.05, z), Vector3(0.2 * sd, 0.07, z + 0.02), 0.01, 0.008, shell, 4, false)
			k.rod(Vector3(0.2 * sd, 0.07, z + 0.02), Vector3(0.25 * sd, 0.0, z + 0.03), 0.008, 0.005, shell, 4, false)
		k.rod(Vector3(0.08 * sd, 0.06, -0.08), Vector3(0.14 * sd, 0.08, -0.17), 0.015, 0.015, shell, 4, false)
		k.sphere(0.035, _xf(Vector3(0.14 * sd, 0.08, -0.2), Vector3.ZERO, Vector3(1.0, 0.7, 1.4)), shell.lightened(0.1), 3, 6)
		k.rod(Vector3(0.03 * sd, 0.09, -0.08), Vector3(0.04 * sd, 0.14, -0.09), 0.006, 0.006, Color(0.1, 0.1, 0.1), 3, false)
	return k.commit()
