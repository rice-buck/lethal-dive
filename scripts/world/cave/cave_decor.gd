class_name CaveDecor
extends Node3D
## Dresses a generated Cave: formations (stalactites, stalagmites, columns, flowstone curtains),
## breakdown boulders, crystal grottos, glowing grottos (glowworm threads + bioluminescent mats,
## each grotto its own colour, so they work as landmarks), the water surface of every air bell,
## the frayed guidelines lost divers left (with line arrows pointing out), their skeletons, pale
## cave fish and shrimp, and the warning sign at the entrance. Also picks where the anglers lurk
## and which stalactites are loose.
## Everything is placed by tracing the cave's distance field (no physics needed).

var site: CaveSite
var cave: Cave
var rng := RandomNumberGenerator.new()
var angler_spots: Array = []     # [body position, facing (into the room)]
var trap_spots: Array = []       # [ceiling point, length]
var skeleton_spots: Array = []   # floor points (scrap tends to lie near them)
var lines: Array = []            # polylines of old guideline (tests)
var formation_count := 0

var _tites: Array = []           # [Transform3D, Color] stalactites
var _mites: Array = []           # stalagmites
var _cols: Array = []            # columns
var _curtains: Array = []
var _crystals: Array = []
var _threads: Array = []         # [Transform3D, Color]
var _mats: Array = []
var _body: StaticBody3D
var _k: MeshKit                  # bones, boulders, lines, sign
var _scree: Array = [[], [], []]    # three rock shapes: [Transform3D, Color]
var _old_rope := Rope.Mesher.new()
var _route := {}                 # Vector3i cell -> Array of samples along every passage


func build(s: CaveSite, c: Cave, sd: int) -> void:
	site = s
	cave = c
	rng.seed = sd * 31 + 7
	_body = StaticBody3D.new()
	_body.name = "Formations"
	_body.collision_layer = Layers.WORLD
	_body.collision_mask = 0
	add_child(_body)
	_k = MeshKit.new()
	_build_route()
	for i in cave.chambers.size():
		_dress_chamber(i)
	for pi in cave.passages.size():
		_dress_passage(pi)
	_scatter_scree()
	_pick_traps()
	_old_lines()
	_pick_anglers()
	_entrance_sign()
	_air_surfaces()
	_life()
	_commit()


# ------------------------------------------------------------------ chambers

## Samples every metre along every passage centre line (they run chamber centre to chamber
## centre), so solid formations can be kept off the routes a diver has to swim.
func _build_route() -> void:
	for ps in cave.passages:
		var pts: Array = ps["pts"]
		for s in pts.size() - 1:
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s + 1]
			var n := int(a.distance_to(b)) + 1
			for k in n:
				var q := a.lerp(b, float(k) / n)
				var key := Vector3i(floori(q.x / 4.0), floori(q.y / 4.0), floori(q.z / 4.0))
				if not _route.has(key):
					_route[key] = []          # (an Array: a PackedVector3Array would be copied, not appended to)
				(_route[key] as Array).append(q)


## Would something solid around the vertical axis through `c` (radius r, from y0 up to y1) get in
## a diver's way along a passage route?
func _blocks_route(c: Vector3, r: float, y0: float, y1: float) -> bool:
	var reach := r + 1.15
	var lo := Vector3i(floori((c.x - reach) / 4.0), floori((y0 - 1.5) / 4.0), floori((c.z - reach) / 4.0))
	var hi := Vector3i(floori((c.x + reach) / 4.0), floori((y1 + 1.5) / 4.0), floori((c.z + reach) / 4.0))
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var key := Vector3i(x, y, z)
				if not _route.has(key):
					continue
				for q: Vector3 in _route[key]:
					if q.y > y0 - 1.0 and q.y < y1 + 1.0 and Vector2(q.x - c.x, q.z - c.z).length() < reach:
						return true
	return false


## Broken rock on every floor: chips, cobbles and the odd bigger block, half sunk in the silt.
## (Visual only, no collision, so they never block anything.)
func _scatter_scree() -> void:
	for ci in cave.chambers.size():
		var c: Dictionary = cave.chambers[ci]
		var cp: Vector3 = c["pos"]
		var r: Vector3 = c["r"]
		var n := int(clampf(r.x * r.z * 0.55, 10.0, 160.0))
		for i in n:
			var p := Vector3(cp.x + rng.randf_range(-0.95, 0.95) * r.x, cp.y, cp.z + rng.randf_range(-0.95, 0.95) * r.z)
			if not _bell_clear(p):
				continue
			_drop_scree(p, rng.randf_range(0.06, 0.32) * (2.4 if rng.randf() < 0.08 else 1.0), false)
	for pi in cave.passages.size():
		var ps: Dictionary = cave.passages[pi]
		if ps["kind"] == "squeeze":
			continue
		var l: float = ps["len"]
		var steps := int(l / 1.6)
		for k in steps:
			var q := cave.passage_point(pi, (float(k) + rng.randf()) / maxf(float(steps), 1.0))
			var side := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * float(ps["w"]) * 0.7
			if _bell_clear(q + side):
				_drop_scree(q + side, rng.randf_range(0.05, 0.22), false)


func _drop_scree(p: Vector3, sz: float, small_only: bool) -> void:
	if not cave.is_open(p, 0.3):
		return
	var d := cave.trace(p, Vector3.DOWN, 25.0)
	if d >= 25.0:
		return
	var f := p + Vector3.DOWN * d
	if small_only:
		sz = minf(sz, 0.12)
	var g := cave.gradient(f + Vector3.UP * 0.2)
	if -g.y < 0.55:
		return     # too steep to hold rubble
	var b := Basis(Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5).normalized(), rng.randf() * TAU)
	b = b.scaled(Vector3(sz, sz * rng.randf_range(0.5, 0.9), sz * rng.randf_range(0.7, 1.2)))
	var g2 := rng.randf_range(0.62, 0.9)
	_scree[rng.randi() % 3].append([Transform3D(b, f + Vector3.UP * sz * 0.15), Color(g2, g2, g2)])


func _bell_clear(p: Vector3) -> bool:
	return Vector2(p.x, p.z).distance_to(Cave.HOLE) > 7.0


func _dress_chamber(ci: int) -> void:
	var c: Dictionary = cave.chambers[ci]
	var cp: Vector3 = c["pos"]
	var r: Vector3 = c["r"]
	var size: String = c["size"]
	var n := {"small": rng.randi_range(4, 9), "medium": rng.randi_range(12, 26), "big": rng.randi_range(30, 55), "huge": rng.randi_range(55, 90)}[size] as int
	if c["kind"] == "entrance":
		n = 45
	var mid_y := lerpf(float(c["floor"]), cp.y + r.y, 0.4)
	for i in n:
		var p := Vector3(cp.x + rng.randf_range(-0.85, 0.85) * r.x, mid_y, cp.z + rng.randf_range(-0.85, 0.85) * r.z)
		if not cave.is_open(p, 0.5) or not _bell_clear(p):
			continue
		var up := cave.trace(p, Vector3.UP, 30.0)
		var down := cave.trace(p, Vector3.DOWN, 30.0)
		var free := up + down
		if free < 2.4:
			continue
		var ceil := p + Vector3.UP * up
		var flo := p + Vector3.DOWN * down
		var roll := rng.randf()
		if c["air"] and roll < 0.6:
			roll = 0.7       # nothing hanging into the trapped air
		if roll < 0.08 and free < 7.0 and free > 2.6:
			if not _blocks_route(flo, 0.5, flo.y, ceil.y):
				_column(ci, flo, ceil)
		elif roll < 0.6:
			if cave.gradient(ceil).y < 0.5:
				continue
			var cluster := rng.randi_range(1, 4)
			for k in cluster:
				var off := Vector3(rng.randf_range(-0.9, 0.9), 0, rng.randf_range(-0.9, 0.9)) if k > 0 else Vector3.ZERO
				var cp2 := ceil + off
				var u2 := cave.trace(cp2 + Vector3.DOWN * 0.8, Vector3.UP, 3.0)
				cp2 = cp2 + Vector3.DOWN * 0.8 + Vector3.UP * u2
				var l := minf(rng.randf_range(0.35, 1.0) * (1.6 if k == 0 else 0.7) * clampf(free * 0.18, 0.4, 3.0), free * 0.38)
				if l > 0.8 and _blocks_route(cp2, l * 0.2, cp2.y - l, cp2.y):
					l = 0.7
				_tites.append([_formation_xf(cp2 + Vector3.UP * 0.15, l, true), _tint()])
				if l > 1.0:
					_shape_capsule(cp2 + Vector3.DOWN * l * 0.45, l * 0.13, l * 0.9)
		else:
			if cave.gradient(flo).y > -0.5 or float(c["floor"]) > flo.y + 1.0:
				continue
			var l2 := minf(rng.randf_range(0.3, 1.0) * clampf(free * 0.16, 0.4, 2.6), free * 0.32)
			if l2 > 0.6 and _blocks_route(flo, l2 * 0.22, flo.y, flo.y + l2):
				l2 = 0.5
			_mites.append([_formation_xf(flo + Vector3.DOWN * 0.15, l2, false), _tint()])
			if l2 > 0.8:
				_shape_capsule(flo + Vector3.UP * l2 * 0.45, l2 * 0.17, l2 * 0.9)
	# Flowstone curtains along the ceiling of bigger rooms.
	if size != "small" and rng.randf() < 0.55:
		for i in rng.randi_range(2, 6):
			var p2 := Vector3(cp.x + rng.randf_range(-0.6, 0.6) * r.x, cp.y, cp.z + rng.randf_range(-0.6, 0.6) * r.z)
			if not cave.is_open(p2, 1.0) or not _bell_clear(p2):
				continue
			var up2 := cave.trace(p2, Vector3.UP, 20.0)
			var top := p2 + Vector3.UP * (up2 + 0.2)
			var l3 := rng.randf_range(0.8, 2.2)
			if cave.trace(p2, Vector3.DOWN, 20.0) + up2 < l3 + 2.5:
				continue
			_curtains.append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rng.randf_range(1.2, 2.6), l3, 1.0)), top), _tint()])
	# Breakdown: boulders fallen from the roof of big rooms.
	if size == "big" or size == "huge":
		for i in rng.randi_range(4, 10):
			var p3 := Vector3(cp.x + rng.randf_range(-0.7, 0.7) * r.x, mid_y, cp.z + rng.randf_range(-0.7, 0.7) * r.z)
			if not cave.is_open(p3, 1.5) or not _bell_clear(p3):
				continue
			var f3 := p3 + Vector3.DOWN * cave.trace(p3, Vector3.DOWN, 20.0)
			var s := rng.randf_range(0.7, 2.0)
			if _blocks_route(f3, s * 0.9, f3.y, f3.y + s * 1.2):
				continue
			_k.sphere(1.0, Transform3D(Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU).scaled(Vector3(s, s * 0.7, s * 0.9)), f3 + Vector3.UP * s * 0.3), Color(0.45, 0.42, 0.36), 4, 7)
			var bs := SphereShape3D.new()
			bs.radius = s * 0.7
			Geo.add_shape(_body, bs, f3 + Vector3.UP * s * 0.3)
	# Themes.
	var theme: String = c["theme"]
	if theme == "crystal":
		_crystal_room(ci)
	elif theme.begins_with("glow_"):
		_glow_room(ci, theme.substr(5))


func _tint() -> Color:
	return Color(0.82, 0.78, 0.68).lerp(Color(0.62, 0.48, 0.34), rng.randf() * rng.randf())


## A formation pointing down from (or up out of) p, length l.
func _formation_xf(p: Vector3, l: float, hanging: bool) -> Transform3D:
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(l * rng.randf_range(0.12, 0.2), l, l * rng.randf_range(0.12, 0.2)))
	if hanging:
		b = Basis(Vector3.RIGHT, PI) * b
	b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.08)) * b
	formation_count += 1
	return Transform3D(b, p)


func _column(ci: int, flo: Vector3, ceil: Vector3) -> void:
	var h := ceil.y - flo.y + 0.4
	var w := rng.randf_range(0.35, 0.9)
	_cols.append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, h, w)), Vector3(flo.x, flo.y - 0.2, flo.z)), _tint()])
	var cs := CylinderShape3D.new()
	cs.radius = w * 0.55
	cs.height = h
	Geo.add_shape(_body, cs, Vector3(flo.x, flo.y - 0.2 + h * 0.5, flo.z))
	formation_count += 1
	var _u := ci


func _shape_capsule(center: Vector3, radius: float, height: float) -> void:
	var cs := CapsuleShape3D.new()
	cs.radius = maxf(radius, 0.08)
	cs.height = maxf(height, cs.radius * 2.0 + 0.01)
	Geo.add_shape(_body, cs, center)


func _wall_point(from: Vector3, dir: Vector3, max_d: float) -> Array:
	var d := cave.trace(from, dir, max_d)
	if d >= max_d:
		return []
	var hit := from + dir.normalized() * d
	return [hit, -cave.gradient(hit)]


func _crystal_room(ci: int) -> void:
	var c: Dictionary = cave.chambers[ci]
	var cp: Vector3 = c["pos"]
	for i in rng.randi_range(10, 22):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.5), rng.randf_range(-1, 1)).normalized()
		var w := _wall_point(cp, dir, 25.0)
		if w.is_empty():
			continue
		var hit: Vector3 = w[0]
		var n: Vector3 = w[1]
		for k in rng.randi_range(3, 9):
			var dn := (n + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))).normalized()
			var l := rng.randf_range(0.2, 0.9)
			var b := MeshKit.basis_y(dn).scaled(Vector3(l * 0.22, l, l * 0.22))
			_crystals.append([Transform3D(b, hit - n * 0.1 + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))), Color(0.85, 0.8, 1.0).lerp(Color(0.6, 0.9, 1.0), rng.randf())])


func _glow_room(ci: int, col_name: String) -> void:
	var c: Dictionary = cave.chambers[ci]
	var cp: Vector3 = c["pos"]
	var r: Vector3 = c["r"]
	var col: Color = {"blue": Color(0.3, 0.65, 1.0), "green": Color(0.35, 1.0, 0.45), "violet": Color(0.75, 0.4, 1.0), "teal": Color(0.25, 1.0, 0.85)}[col_name]
	var n := int(r.x * r.z * 3.5)
	for i in n:
		var p := Vector3(cp.x + rng.randf_range(-0.9, 0.9) * r.x, cp.y, cp.z + rng.randf_range(-0.9, 0.9) * r.z)
		if not cave.is_open(p, 0.3):
			continue
		var up := cave.trace(p, Vector3.UP, 20.0)
		var top := p + Vector3.UP * (up + 0.05)
		var l := rng.randf_range(0.15, 0.9)
		_threads.append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, l, 1.0)), top), col.lerp(Color.WHITE, rng.randf() * 0.2)])
	for i in int(n * 0.6):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.9), rng.randf_range(-1, 1)).normalized()
		var w := _wall_point(cp, dir, 25.0)
		if w.is_empty():
			continue
		var s := rng.randf_range(0.15, 0.6)
		_mats.append([Transform3D(MeshKit.basis_y(w[1]).scaled(Vector3(s, 1.0, s)), (w[0] as Vector3) + (w[1] as Vector3) * 0.03), col])
	var l2 := OmniLight3D.new()
	l2.light_color = col
	l2.light_energy = 0.9
	l2.omni_range = maxf(r.x, r.z) * 1.4
	l2.omni_attenuation = 1.2
	l2.shadow_enabled = false
	l2.position = cp + Vector3.UP * r.y * 0.4
	add_child(l2)


# ------------------------------------------------------------------ passages

func _dress_passage(pi: int) -> void:
	var ps: Dictionary = cave.passages[pi]
	var kind: String = ps["kind"]
	if kind == "squeeze" or kind == "rift" or kind == "low":
		return
	var n := int(float(ps["len"]) / 4.0)
	for i in n:
		var p := cave.passage_point(pi, rng.randf_range(0.15, 0.85))
		if not cave.is_open(p, 0.6):
			continue
		var up := cave.trace(p, Vector3.UP, 10.0)
		var down := cave.trace(p, Vector3.DOWN, 10.0)
		if up + down < 3.0 or rng.randf() < 0.4:
			continue
		var l := minf(rng.randf_range(0.2, 0.6), (up + down) * 0.18)
		var top := p + Vector3.UP * up
		_tites.append([_formation_xf(top + Vector3.UP * 0.1, l, true), _tint()])


# ------------------------------------------------------------------ hazards

## Loose stalactites: big ones over open floor, never in the entrance cavern.
func _pick_traps() -> void:
	var want := rng.randi_range(12, 18)
	var tries := 0
	while trap_spots.size() < want and tries < 400:
		tries += 1
		var ci := rng.randi() % cave.chambers.size()
		var c: Dictionary = cave.chambers[ci]
		if c["kind"] != "chamber" or c["size"] == "small" or c["air"]:
			continue
		var cp: Vector3 = c["pos"]
		var r: Vector3 = c["r"]
		var p := Vector3(cp.x + rng.randf_range(-0.5, 0.5) * r.x, cp.y, cp.z + rng.randf_range(-0.5, 0.5) * r.z)
		if not cave.is_open(p, 1.2):
			continue
		var up := cave.trace(p, Vector3.UP, 20.0)
		var down := cave.trace(p, Vector3.DOWN, 20.0)
		if up + down < 6.0:
			continue
		var top := p + Vector3.UP * up
		if cave.gradient(top).y < 0.6:
			continue
		trap_spots.append([top + Vector3.UP * 0.15, rng.randf_range(1.6, 2.8)])


## Anglers sit with their backs to the wall of quiet side rooms, the lure out over the floor.
func _pick_anglers() -> void:
	var want := rng.randi_range(9, 13)
	# First: the lost divers at the ends of the old lines. Most of them met an anglerfish; it's
	# still there, its lure hanging just past the bones.
	for sk in skeleton_spots:
		if angler_spots.size() >= want or rng.randf() > 0.75:
			continue
		var ci := cave.chamber_at(sk)
		if ci == -1:
			continue
		var best: Array = []
		var bd := 3.5
		for attempt in 16:
			var spot := _angler_spot_in(ci, TAU * float(attempt) / 16.0 + rng.randf() * 0.3)
			if spot.is_empty():
				continue
			var lure: Vector3 = (spot[0] as Vector3) + (spot[1] as Vector3) * 2.4
			var d := Vector2(lure.x - sk.x, lure.z - sk.z).length()
			if d < bd:
				bd = d
				best = spot
		if not best.is_empty():
			angler_spots.append(best)
	var cands: Array = []
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if c["kind"] == "chamber" and not c["air"] and int(c["depth"]) >= 2 and c["size"] != "big":
			cands.append(i)
	_shuffle(cands)
	# Deeper rooms first-ish (a fixed random key per room, so the sort is consistent).
	var key := {}
	for ci in cands:
		key[ci] = (cave.chambers[ci]["pos"] as Vector3).y + rng.randf() * 30.0
	cands.sort_custom(func(a, b): return float(key[a]) < float(key[b]))
	for ci in cands:
		if angler_spots.size() >= want:
			break
		for attempt in 6:
			var spot := _angler_spot_in(ci, rng.randf() * TAU)
			if not spot.is_empty():
				angler_spots.append(spot)
				break


## A place in chamber `ci` for an anglerfish: hanging in the water a metre off the floor with its
## tail to the wall, facing into the room, its lure 2.4 m out in front over open floor.
## Returns [body position, facing] or [].
func _angler_spot_in(ci: int, ang: float) -> Array:
	var c: Dictionary = cave.chambers[ci]
	var cp: Vector3 = c["pos"]
	var start := Vector3(cp.x, float(c["floor"]) + 1.4, cp.z)
	if not cave.is_open(start, 0.8):
		return []
	var dir := Vector3(cos(ang), 0, sin(ang))
	var w := _wall_point(start, dir, 15.0)
	if w.is_empty():
		return []
	var hit: Vector3 = w[0]
	if hit.distance_to(start) < 3.2:
		return []
	var face := -dir
	var body := hit + face * 1.7
	var fd := cave.trace(body, Vector3.DOWN, 6.0)
	if fd > 5.5:
		return []
	body.y -= fd - 1.0
	if not cave.is_open(body, 0.85) or not cave.is_open(body + face * 1.0, 0.6):
		return []
	var lure := body + face * 2.4 + Vector3.DOWN * 0.4
	if not cave.is_open(lure, 0.45) or not cave.is_open(body + Vector3.UP * 1.3, 0.4):
		return []
	for e in angler_spots:
		if (e[0] as Vector3).distance_to(body) < 6.0:
			return []
	return [body, face]


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


# ------------------------------------------------------------------ lost divers

## Old lines from the entrance towards deep dead ends. Tied off near the floor every few metres,
## sagging between ties, broken in places, with line arrows pointing back out. Each ends where its
## diver did.
func _old_lines() -> void:
	var ends: Array = []
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if (cave.adj[i] as Array).size() == 1 and int(c["depth"]) >= 4 and c["kind"] == "chamber":
			ends.append(i)
	_shuffle(ends)
	var white := Color(0.85, 0.82, 0.7)
	for e in ends.slice(0, rng.randi_range(4, 6)):
		var route := cave.chamber_path(cave.entrance, e)
		if route.is_empty():
			continue
		var pts: Array = []
		var prev := cave.entrance
		for step in route:
			var to: int = step[0]
			var pi: int = step[1]
			var forward: bool = cave.passages[pi]["a"] == prev
			var n := maxi(2, int(float(cave.passages[pi]["len"]) / 5.0))
			for k in n + 1:
				var t := float(k) / float(n)
				pts.append(cave.passage_point(pi, t if forward else 1.0 - t))
			prev = to
		# Tie-offs near the floor.
		var ties: Array = []
		for p in pts:
			var q: Vector3 = p
			if not cave.is_open(q, 0.2) or Vector2(q.x, q.z).distance_to(Cave.HOLE) < 5.5:
				continue
			var down := cave.trace(q, Vector3.DOWN, 6.0)
			ties.append(q + Vector3.DOWN * maxf(down - rng.randf_range(0.3, 0.8), 0.0))
		if ties.size() < 3:
			continue
		lines.append(ties)
		var since_arrow := 0.0
		var dirty := white.lerp(Color(0.55, 0.45, 0.3), rng.randf_range(0.3, 0.7))
		for i in ties.size() - 1:
			var a: Vector3 = ties[i]
			var b: Vector3 = ties[i + 1]
			_k.sphere(0.035, Transform3D(Basis(), a), Color(0.3, 0.25, 0.2), 3, 4)   # tie-off knot
			var curve: PackedVector3Array
			if rng.randf() < 0.1 and i > 2:
				# Broken here: a frayed end trails from the tie-off and lies on the floor.
				var reach := minf(a.distance_to(b) * 0.45, 3.0)
				curve = Rope.hang(a, a + (b - a).normalized() * reach, 0.0, cave, true, 80)
			else:
				# Old line goes slack over the years: it sags and drapes over the rock.
				curve = Rope.hang(a, b, rng.randf_range(0.02, 0.09), cave, false, 70)
			_old_rope.add(curve, 0.012, dirty, 4, 0.6)
			for j in range(1, curve.size()):
				since_arrow += curve[j].distance_to(curve[j - 1])
				if since_arrow > 14.0:
					since_arrow = 0.0
					# Line arrow (points back towards the entrance).
					var back := (curve[j - 1] - curve[j]).normalized()
					_k.cylinder(0.07, 0.0, 0.16, Transform3D(MeshKit.basis_y(back).scaled(Vector3(1.0, 1.0, 0.3)), curve[j]), Color(0.75, 0.5, 0.1), 3)
		var last: Vector3 = ties[ties.size() - 1]
		skeleton_spots.append(last)
		_skeleton(last)
	# A couple more who never had a line.
	var spare: Array = ends.slice(6)
	for e2 in spare.slice(0, 3):
		var c2: Dictionary = cave.chambers[e2]
		var p2 := Vector3((c2["pos"] as Vector3).x, float(c2["floor"]) + 1.0, (c2["pos"] as Vector3).z)
		if cave.is_open(p2, 0.4):
			var f2 := p2 + Vector3.DOWN * cave.trace(p2, Vector3.DOWN, 6.0)
			skeleton_spots.append(f2)
			_skeleton(f2)


## Bones on the floor: skull, spine, ribs, pelvis, limbs, and their gear (twin tanks, fins, mask).
func _skeleton(at: Vector3) -> void:
	var bone := Color(0.78, 0.74, 0.62)
	var yaw := rng.randf() * TAU
	var b := Basis(Vector3.UP, yaw)
	var p := at + Vector3.UP * 0.1
	var o := func(v: Vector3) -> Vector3: return p + b * v
	_k.sphere(0.11, Transform3D(b, o.call(Vector3(0, 0.08, -0.95))), bone, 5, 7)
	_k.sphere(0.035, Transform3D(b, o.call(Vector3(-0.04, 0.12, -1.04))), Color(0.05, 0.05, 0.05), 3, 4)
	_k.sphere(0.035, Transform3D(b, o.call(Vector3(0.04, 0.12, -1.04))), Color(0.05, 0.05, 0.05), 3, 4)
	_k.rod(o.call(Vector3(0, 0.05, -0.8)), o.call(Vector3(0.02, 0.05, 0.05)), 0.025, 0.025, bone, 5)
	for i in 6:
		var z := -0.68 + i * 0.09
		for sx in [-1.0, 1.0]:
			_k.rod(o.call(Vector3(0, 0.07, z)), o.call(Vector3(float(sx) * 0.16, 0.0, z + 0.05)), 0.012, 0.01, bone, 4)
	_k.box(Vector3(0.28, 0.08, 0.16), Transform3D(b, o.call(Vector3(0, 0.04, 0.12))), bone)
	for sx2 in [-1.0, 1.0]:
		var s := float(sx2)
		_k.rod(o.call(Vector3(s * 0.2, 0.04, -0.72)), o.call(Vector3(s * 0.35, 0.03, -0.42)), 0.02, 0.018, bone, 4)
		_k.rod(o.call(Vector3(s * 0.35, 0.03, -0.42)), o.call(Vector3(s * 0.3 + rng.randf_range(-0.1, 0.1), 0.03, -0.15)), 0.016, 0.014, bone, 4)
		_k.rod(o.call(Vector3(s * 0.1, 0.04, 0.18)), o.call(Vector3(s * 0.16, 0.04, 0.6)), 0.026, 0.022, bone, 4)
		_k.rod(o.call(Vector3(s * 0.16, 0.04, 0.6)), o.call(Vector3(s * 0.18, 0.04, 1.0)), 0.02, 0.018, bone, 4)
		_k.box(Vector3(0.18, 0.02, 0.55), Transform3D(b * Basis(Vector3.UP, s * 0.2), o.call(Vector3(s * 0.2, 0.02, 1.3))), Color(0.12, 0.12, 0.13))   # fins
		_k.cylinder(0.09, 0.09, 0.62, Transform3D(b * Basis(Vector3.RIGHT, PI * 0.5), o.call(Vector3(s * 0.12, 0.2, -0.38))), Color(0.5, 0.35, 0.18), 8)    # tank
	_k.box(Vector3(0.16, 0.08, 0.06), Transform3D(b, o.call(Vector3(0.25, 0.03, -1.1))), Color(0.1, 0.1, 0.1))   # mask


func _entrance_sign() -> void:
	# The classic warning at the mouth of the main passage: a weathered plate on a post.
	var ent: Dictionary = cave.chambers[cave.entrance]
	var best: Array = []
	for e in cave.adj[cave.entrance]:
		var pi: int = e[1]
		var t := 0.12 if cave.passages[pi]["a"] == cave.entrance else 0.88
		best = [cave.passage_point(pi, t), cave.passage_point(pi, 0.0 if t < 0.5 else 1.0)]
		break
	if best.is_empty():
		return
	var mouth: Vector3 = best[0]
	var center: Vector3 = ent["pos"]
	var toward := (center - mouth)
	toward.y = 0.0
	toward = toward.normalized()
	# Beside the mouth of the main passage, out where you'll see it, clear of the bell.
	var spot := Vector3.INF
	var side := Vector3(toward.z, 0, -toward.x)
	for d in [2.0, 3.0, 4.0, 1.0, 5.0, 6.0]:
		for sd in [2.2, -2.2, 3.2, -3.2, 1.4, -1.4]:
			var tryp: Vector3 = mouth + toward * float(d) + side * float(sd)
			if cave.is_open(tryp, 0.6) and Vector2(tryp.x, tryp.z).distance_to(Cave.HOLE) > 7.5:
				spot = tryp
				break
		if spot != Vector3.INF:
			break
	if spot == Vector3.INF:
		# Anywhere open on the cavern floor, 8-14 m out from the bell, facing the middle.
		for k in 40:
			var a := float(k) * 2.399
			var rr := 8.0 + float(k % 7)
			var tryp := Vector3(Cave.HOLE.x + cos(a) * rr, center.y, Cave.HOLE.y + sin(a) * rr)
			if cave.is_open(tryp, 0.8):
				spot = tryp
				toward = Vector3(Cave.HOLE.x - tryp.x, 0, Cave.HOLE.y - tryp.z).normalized()
				break
	if spot == Vector3.INF:
		return
	var flo := spot + Vector3.DOWN * cave.trace(spot, Vector3.DOWN, 10.0)
	var yaw := atan2(toward.x, toward.z)
	add_child(build_warning_sign(flo, yaw, rng.randi()))


## The classic cave-diving warning sign: an enamelled steel plate (white, red border, skull and
## crossbones, rust bleeding from the bolts) on two galvanised posts driven into the silt, leaning
## a little. The lettering is sized to fit inside the plate's border.
static func build_warning_sign(flo: Vector3, yaw: float, sd: int) -> Node3D:
	var r := RandomNumberGenerator.new()
	r.seed = sd
	var root := Node3D.new()
	root.name = "Sign"
	root.position = flo
	root.rotation = Vector3(0, yaw, 0)
	var lean := Node3D.new()
	lean.rotation = Vector3(deg_to_rad(r.randf_range(-6.0, -2.0)), 0, deg_to_rad(r.randf_range(-4.0, 4.0)))
	root.add_child(lean)
	const W := 1.3
	const H := 1.0
	var top := 1.95
	var k := MeshKit.new()
	var steel := Color(0.5, 0.5, 0.48)
	for sx in [-0.5, 0.5]:
		var x := float(sx) * W * 0.8
		k.rod(Vector3(x, -0.35, -0.03), Vector3(x, top - 0.05, -0.03), 0.028, 0.028, steel, 8)
		k.cylinder(0.034, 0.034, 0.03, Transform3D(Basis(), Vector3(x, top - 0.05, -0.03)), steel.darkened(0.2), 8)
		# Silt and a few stones heaped round the foot.
		for st in 4:
			k.rock(r.randf_range(0.06, 0.13), Transform3D(Basis(), Vector3(x + r.randf_range(-0.18, 0.18), 0.0, r.randf_range(-0.18, 0.12))), Color(0.42, 0.4, 0.35), r.randi(), 3, 5, 0.4)
	# Back of the plate (bare steel) and the clamp bands round the posts.
	k.box(Vector3(W, H, 0.012), Transform3D(Basis(), Vector3(0, top - H * 0.5, -0.008)), Color(0.38, 0.36, 0.33))
	for sx2 in [-0.5, 0.5]:
		for yy in [top - 0.12, top - H + 0.12]:
			k.box(Vector3(0.09, 0.05, 0.06), Transform3D(Basis(), Vector3(float(sx2) * W * 0.8, float(yy), -0.03)), steel.darkened(0.3))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.55
	m.metallic = 0.4
	mi.material_override = m
	lean.add_child(mi)
	# The enamel face (drawn by a shader: border, skull, rust, grime).
	var face := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(W, H)
	face.mesh = qm
	face.position = Vector3(0, top - H * 0.5, 0.0)
	face.material_override = Shaders.warning_sign()
	lean.add_child(face)
	# Lettering, each line fitted to the space inside the border.
	var lines := [["STOP", Color(0.72, 0.08, 0.06), 0.17, top - 0.33],
		["PREVENT YOUR DEATH!", Color(0.08, 0.07, 0.07), 0.12, top - 0.53],
		["GO NO FARTHER", Color(0.72, 0.08, 0.06), 0.12, top - 0.69],
		["WITHOUT TRAINING AND A GUIDELINE", Color(0.12, 0.11, 0.1), 0.07, top - 0.84]]
	for ln in lines:
		var l := Label3D.new()
		l.text = ln[0]
		l.modulate = ln[1]
		l.outline_size = 0
		l.font_size = 64
		l.shaded = true
		l.double_sided = false
		l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var font: Font = ThemeDB.fallback_font
		var sz := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size)
		var max_w := W * 0.8
		var max_h: float = ln[2]
		l.pixel_size = minf(max_w / maxf(sz.x, 1.0), max_h / maxf(sz.y, 1.0))
		l.position = Vector3(0, float(ln[3]), 0.006)
		lean.add_child(l)
	return root


# ------------------------------------------------------------------ air bells, life

func _air_surfaces() -> void:
	for a in site.air_pockets:
		var c: Vector3 = a["center"]
		var r: Vector2 = a["r"]
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.0
		cm.bottom_radius = 1.0
		cm.height = 0.02
		cm.radial_segments = 32
		cm.rings = 1
		mi.mesh = cm
		mi.scale = Vector3(r.x + 1.5, 1.0, r.y + 1.5)
		mi.position = c
		mi.material_override = Shaders.pocket_water()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		# A faint glow off the water in the dome (so you can spot an air bell from below).
		var l := OmniLight3D.new()
		l.light_color = Color(0.6, 0.85, 0.9)
		l.light_energy = 0.6
		l.omni_range = 5.0
		l.shadow_enabled = false
		l.position = c + Vector3.UP * 0.8
		add_child(l)


func _life() -> void:
	var n := 0
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if c["kind"] == "entrance" or rng.randf() > 0.16 or n > 14:
			continue
		n += 1
		var cp: Vector3 = c["pos"]
		if not cave.is_open(cp, 1.0):
			continue
		var fs := FishSchool.new()
		fs.resident = true
		fs.resident_radius = 1.6
		fs.colors = [Color(0.92, 0.9, 0.88), Color(0.95, 0.85, 0.85)] if rng.randf() < 0.6 else [Color(0.95, 0.75, 0.72)]
		fs.fish_scale = rng.randf_range(0.35, 0.6)
		fs.variant = 1
		site.add_child(fs)
		fs.setup(site.world, rng.randi_range(6, 14), Vector3.ZERO, 900 + i)
		var homes: Array = []
		for k in 4:
			var hp := cp + Vector3(rng.randf_range(-0.5, 0.5) * (c["r"] as Vector3).x, rng.randf_range(-0.3, 0.3) * (c["r"] as Vector3).y, rng.randf_range(-0.5, 0.5) * (c["r"] as Vector3).z)
			if cave.is_open(hp, 0.8):
				homes.append(hp)
		if homes.is_empty():
			homes.append(cp)
		fs.set_homes(homes)


# ------------------------------------------------------------------ meshes

static func _formation_mesh(hanging: bool) -> ArrayMesh:
	# A tapering, slightly knobbly cone, base at y=0, tip at y=1 (flipped for stalactites by the transform).
	var k := MeshKit.new()
	var prof: Array = [Vector2(1.0, 0.0), Vector2(0.92, 0.08), Vector2(0.7, 0.22), Vector2(0.62, 0.35), Vector2(0.45, 0.55), Vector2(0.4, 0.66), Vector2(0.22, 0.85), Vector2(0.06, 0.97), Vector2(0.0, 1.0)]
	if not hanging:
		prof = [Vector2(1.0, 0.0), Vector2(0.9, 0.15), Vector2(0.82, 0.35), Vector2(0.75, 0.55), Vector2(0.62, 0.75), Vector2(0.48, 0.9), Vector2(0.3, 0.98), Vector2(0.0, 1.03)]
	k.lathe(prof, 9, Transform3D.IDENTITY, Color.WHITE)
	return k.commit()


static func _column_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	k.lathe([Vector2(1.6, 0.0), Vector2(1.1, 0.08), Vector2(0.7, 0.25), Vector2(0.55, 0.42), Vector2(0.6, 0.5), Vector2(0.52, 0.62), Vector2(0.75, 0.82), Vector2(1.2, 0.94), Vector2(1.6, 1.0)], 10, Transform3D.IDENTITY, Color.WHITE)
	return k.commit()


static func _curtain_mesh() -> ArrayMesh:
	# A wavy sheet hanging from y=0 down to y=-1, 1 m wide.
	var k := MeshKit.new()
	var n := 10
	for i in n:
		var x0 := -0.5 + float(i) / n
		var x1 := -0.5 + float(i + 1) / n
		var z0 := sin(float(i) * 1.3) * 0.12
		var z1 := sin(float(i + 1) * 1.3) * 0.12
		var b0 := -0.55 - absf(sin(float(i) * 2.1)) * 0.45
		var b1 := -0.55 - absf(sin(float(i + 1) * 2.1)) * 0.45
		k.quad(Vector3(x0, 0, z0), Vector3(x1, 0, z1), Vector3(x1, b1, z1), Vector3(x0, b0, z0), Vector3(0, 0, 1), Color.WHITE)
	return k.commit()


static func _crystal_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	k.lathe([Vector2(1.0, 0.0), Vector2(1.0, 0.8), Vector2(0.0, 1.0)], 6, Transform3D.IDENTITY, Color.WHITE, [], true, false, 0.0, true)
	return k.commit()


static func _thread_mesh() -> ArrayMesh:
	# Glowworm: a silk thread (0..-1) with a sticky bead at the end.
	var k := MeshKit.new()
	k.rod(Vector3.ZERO, Vector3(0, -1.0, 0), 0.004, 0.004, Color(0.5, 0.5, 0.5), 3, false)
	k.sphere(0.026, Transform3D(Basis().scaled(Vector3(1.0, 1.0 / 0.6, 1.0)), Vector3(0, -1.0, 0)), Color.WHITE, 3, 4)
	return k.commit()


## A colony of glowing specks on the rock (bioluminescent bacteria): many dots, densest in the
## middle, each a slightly different brightness.
static func _mat_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	var r := RandomNumberGenerator.new()
	r.seed = 99
	for i in 26:
		var a := r.randf() * TAU
		var d := pow(r.randf(), 0.7)
		var g := r.randf_range(0.35, 1.0)
		k.sphere(r.randf_range(0.04, 0.09) * (1.2 - d * 0.6), Transform3D(Basis().scaled(Vector3(1.0, 0.25, 1.0)), Vector3(cos(a) * d, 0.0, sin(a) * d)), Color(g, g, g), 2, 4)
	return k.commit()


## Instances are bucketed into 24 m cells, one MultiMesh each, so far-off ones are culled
## (a single cave-wide MultiMesh would always be drawn whole).
func _multi(list: Array, mesh: Mesh, mat: Material, range_end: float, nm: String) -> void:
	if list.is_empty():
		return
	var cells := {}
	for e in list:
		var o: Vector3 = (e[0] as Transform3D).origin
		var key := Vector3i(floori(o.x / 24.0), floori(o.y / 24.0), floori(o.z / 24.0))
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(e)
	var holder := Node3D.new()
	holder.name = nm
	add_child(holder)
	for key in cells:
		var part: Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = part.size()
		for i in part.size():
			var e2: Array = part[i]
			mm.set_instance_transform(i, e2[0])
			mm.set_instance_color(i, e2[1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = range_end
		holder.add_child(mmi)


func _commit() -> void:
	var form := Shaders.formation()
	_multi(_tites, _formation_mesh(true), form, 70.0, "Stalactites")
	_multi(_mites, _formation_mesh(false), form, 70.0, "Stalagmites")
	_multi(_cols, _column_mesh(), form, 80.0, "Columns")
	_multi(_curtains, _curtain_mesh(), Shaders.formation_sheet(), 60.0, "Curtains")
	_multi(_crystals, _crystal_mesh(), Shaders.crystal(), 60.0, "Crystals")
	_multi(_threads, _thread_mesh(), Shaders.biolum(), 50.0, "Glowworms")
	_multi(_mats, _mat_mesh(), Shaders.biolum(), 50.0, "GlowMats")
	var rockm := Shaders.cave_rock()
	for v in 3:
		var kr := MeshKit.new()
		kr.rock(1.0, Transform3D.IDENTITY, Color.WHITE, 101 + v * 7, 4, 6, 0.45)
		_multi(_scree[v], kr.commit(), rockm, 35.0, "Scree%d" % v)
	var rm := _old_rope.commit()
	if rm != null:
		var rmi := MeshInstance3D.new()
		rmi.name = "OldLines"
		rmi.mesh = rm
		rmi.material_override = Shaders.rope(0.0)
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(rmi)
	var mi := MeshInstance3D.new()
	mi.name = "Remains"
	mi.mesh = _k.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.8
	mi.material_override = m
	add_child(mi)
