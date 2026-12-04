class_name Cave
extends Node3D
## A flooded cave system under the seabed, generated from a seed (new every visit).
##
## Shape: a blue hole in the seabed (~34 m) drops into the Entrance Cavern (~47 m) where the bell
## lands. From there a maze of chambers and passages spreads ~140 m in every direction and sinks
## to ~128 m at its deepest (The Abyss, at the bottom of a great shaft). Most chambers are small,
## some medium, few big; passages range from wide galleries to low crawls, tall rifts and squeezes
## only a diver fits through. Loops make it a maze rather than a tree; dead ends are common.
## A few chambers trap a dome of air in their ceiling.
##
## Geometry: chambers are clusters of noisy ellipsoids with flattened floors, passages are chains
## of elliptical capsules. Together with the seabed they define a signed distance field (negative =
## water), sampled on a sparse 0.75 m grid in 12 m chunks that are filled and meshed (surface nets)
## in parallel on worker threads. The same field answers queries (traces, clearance) at runtime.

const VOX := 0.75
const N := 16                      # cells per chunk side
const S := N + 2                   # samples per chunk side (one extra layer each side)
const CH := N * VOX                # chunk size (m)
const ORIGIN := Vector3(-156.0, -144.0, -144.0)
const HOLE := Vector2(0.0, 12.9)   # blue hole axis (= under the bell)
const SEABED_Y := -34.0
const SEABED_R := 60.0             # seabed surface is built this far around the hole
const SMOOTH := 1.1
const PAD_Y := -47.0         # the bell's landing pad (flat floor) in the Entrance Cavern
const PAD_R := 4.0
const PAD_BLEND := 1.8
const ROCK := 60.0

var rng := RandomNumberGenerator.new()
var seed_value := 0
var chambers: Array = []           # {pos, r, floor, size, name, kind, theme, air, y_air, air_r, lobes, depth}
var passages: Array = []           # {a, b, pts, w, h, kind, collapsed, len}
var adj: Array = []                # per chamber: [[other, passage], ...]
var entrance := 0
var abyss := -1

# Primitives (packed, read by the worker threads)
var p_kind := PackedByteArray()     # 0 ellipsoid, 1 capsule
var p_a := PackedVector3Array()     # ellipsoid centre | capsule start
var p_b := PackedVector3Array()     # ellipsoid radii  | capsule end
var p_c := PackedVector3Array()     # ellipsoid (floor_y, min r, 0) | capsule (w, h/w scale, 0)
var p_amp := PackedFloat32Array()
var p_min := PackedVector3Array()
var p_max := PackedVector3Array()
var p_owner := PackedInt32Array()   # chamber index (>=0) or -(passage index + 1)

var chunks: Array = []             # CaveChunk
var chunk_map := {}                # Vector3i -> CaveChunk
var mesh_root: Node3D
var body: StaticBody3D
var build_ms := {}
var _noise_seed := 0


func generate(sd: int) -> void:
	name = "Cave"
	seed_value = sd
	rng.seed = sd
	_noise_seed = sd % 100000
	var t0 := Time.get_ticks_msec()
	_gen_layout()
	_gen_prims()
	build_ms["layout"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_gen_chunks()
	build_ms["field+mesh"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_commit_meshes()
	build_ms["commit"] = Time.get_ticks_msec() - t0


# ================================================================== seabed

static func seabed_h(x: float, z: float, n: FastNoiseLite) -> float:
	var r := Vector2(x, z).distance_to(HOLE)
	var h := SEABED_Y + n.get_noise_2d(x * 0.6, z * 0.6) * 1.8 + sin(x * 0.05 + z * 0.03) * 0.8
	# A low rim around the hole, and the ground sloping in towards it.
	h += 1.6 * exp(-pow(r - 13.0, 2.0) / 30.0) - 1.2 * exp(-r * r / 400.0)
	return h


func seabed_at(x: float, z: float) -> float:
	var n := _make_noise()
	return seabed_h(x, z, n)


func _make_cell_noise() -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = _noise_seed + 17
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.3
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	n.cellular_jitter = 0.9
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n


func _make_ridge_noise() -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = _noise_seed + 73
	n.frequency = 0.21
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n.fractal_octaves = 2
	n.fractal_lacunarity = 2.3
	return n


func _make_strata_noise() -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = _noise_seed + 41
	n.frequency = 0.035
	n.fractal_octaves = 1
	return n


func _make_noise() -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = _noise_seed
	n.frequency = 0.11
	n.fractal_octaves = 2
	return n


# ================================================================== layout

func _gen_layout() -> void:
	var c0 := _chamber(Vector3(HOLE.x, -42.0, HOLE.y), Vector3(19.0, 6.5, 17.0), "huge", "Entrance Cavern")
	chambers[c0]["kind"] = "entrance"
	chambers[c0]["floor"] = -47.3
	entrance = c0
	var target := rng.randi_range(210, 240)
	var frontier: Array = [c0]
	var tries := 0
	while chambers.size() < target and not frontier.is_empty() and tries < 9000:
		tries += 1
		# Mostly extend from recent chambers (long winding branches), sometimes from anywhere.
		var fi := frontier.size() - 1 - mini(int(absf(rng.randfn(0.0, 3.0))), frontier.size() - 1)
		if rng.randf() < 0.25:
			fi = rng.randi() % frontier.size()
		var pi: int = frontier[fi]
		var parent: Dictionary = chambers[pi]
		var max_deg := 5 if pi == entrance else (3 if parent["size"] == "small" else 4)
		if (adj[pi] as Array).size() >= max_deg:
			frontier.remove_at(fi)
			continue
		var made := false
		for attempt in 10:
			var size := _roll_size()
			var r := _size_radii(size)
			var ang := rng.randf() * TAU
			var dir := Vector3(cos(ang), 0, sin(ang))
			var pr: Vector3 = parent["r"]
			var gap := rng.randf_range(7.0, 20.0)
			if rng.randf() < 0.2:
				gap += rng.randf_range(8.0, 16.0)     # long passages now and then
			var dist := maxf(pr.x, pr.z) * 0.8 + maxf(r.x, r.z) * 0.8 + gap
			var pos: Vector3 = (parent["pos"] as Vector3) + dir * dist
			var hd := Vector2(pos.x, pos.z).distance_to(HOLE)
			# Deeper the further from the entrance, with steps (chimneys) here and there.
			var target_y := -50.0 - hd * 0.42
			var ny: float = lerpf((parent["pos"] as Vector3).y + rng.randf_range(-4.5, 2.0), target_y, 0.25)
			var chimney := rng.randf() < 0.1
			if chimney:
				ny = (parent["pos"] as Vector3).y - rng.randf_range(9.0, 18.0)
			pos.y = clampf(ny, -124.0, -48.0)
			if hd > 138.0:
				continue
			if pos.y + r.y + 6.0 > seabed_at(pos.x, pos.z) - 4.0:
				continue
			if not _clear_for(pos, r, -1, 3.0):
				continue
			var ci := _chamber(pos, r, size, "")
			_connect(pi, ci, "chimney" if chimney else "")
			frontier.append(ci)
			made = true
			break
		if not made and rng.randf() < 0.5:
			frontier.remove_at(fi)
	_gen_abyss()
	_gen_loops()
	_finish_chambers()


func _roll_size() -> String:
	var r := rng.randf()
	if r < 0.62:
		return "small"
	if r < 0.9:
		return "medium"
	if r < 0.985:
		return "big"
	return "huge"


func _size_radii(size: String) -> Vector3:
	match size:
		"small":
			return Vector3(rng.randf_range(2.6, 4.2), rng.randf_range(1.9, 2.8), rng.randf_range(2.6, 4.2))
		"medium":
			return Vector3(rng.randf_range(5.0, 7.5), rng.randf_range(3.0, 4.6), rng.randf_range(5.0, 7.5))
		"big":
			return Vector3(rng.randf_range(9.0, 13.0), rng.randf_range(5.0, 7.5), rng.randf_range(9.0, 13.0))
	return Vector3(rng.randf_range(15.0, 19.0), rng.randf_range(7.0, 10.0), rng.randf_range(14.0, 18.0))


func _chamber(pos: Vector3, r: Vector3, size: String, nm: String) -> int:
	chambers.append({"pos": pos, "r": r, "floor": pos.y - r.y * 0.62, "size": size, "name": nm, "kind": "chamber",
		"theme": "", "air": false, "y_air": 0.0, "air_r": Vector2.ZERO, "lobes": [], "depth": 0})
	adj.append([])
	return chambers.size() - 1


## Is there room for a chamber here (clear of every other chamber by `margin`)?
func _clear_for(pos: Vector3, r: Vector3, ignore: int, margin: float) -> bool:
	for i in chambers.size():
		if i == ignore:
			continue
		var c: Dictionary = chambers[i]
		var cr: Vector3 = c["r"]
		var d := Vector2(pos.x - (c["pos"] as Vector3).x, pos.z - (c["pos"] as Vector3).z).length()
		var dy := absf(pos.y - (c["pos"] as Vector3).y)
		if d < maxf(r.x, r.z) + maxf(cr.x, cr.z) + margin and dy < r.y + cr.y + margin + 4.0:
			return false
	return true


func _connect(a: int, b: int, force_kind: String) -> int:
	var ca: Dictionary = chambers[a]
	var cb: Dictionary = chambers[b]
	var pa: Vector3 = ca["pos"]
	var pb: Vector3 = cb["pos"]
	var kind := force_kind
	if kind == "":
		var r := rng.randf()
		if r < 0.15:
			kind = "squeeze"
		elif r < 0.28:
			kind = "low"
		elif r < 0.4:
			kind = "rift"
		elif r < 0.58:
			kind = "big"
		else:
			kind = "tunnel"
	var w := 1.8
	var h := 1.7
	match kind:
		"tunnel":
			w = rng.randf_range(1.5, 2.3)
			h = w * rng.randf_range(0.8, 1.1)
		"big":
			w = rng.randf_range(2.6, 3.8)
			h = w * rng.randf_range(0.65, 0.9)
		"low":
			w = rng.randf_range(2.4, 3.4)
			h = 1.12
		"rift":
			w = 0.9
			h = rng.randf_range(2.2, 3.2)
		"squeeze":
			w = 1.7
			h = 1.55
		"chimney", "shaft":
			w = rng.randf_range(1.8, 2.6)
			h = w
	# Path: out of A, a few jittered bends, into B. Starts/ends at mid-floor height so the passage
	# leaves near the bottom of the chamber, not out of its ceiling.
	var ya: float = lerpf(pa.y, ca["floor"], 0.55) + h * 0.6
	var yb: float = lerpf(pb.y, cb["floor"], 0.55) + h * 0.6
	var start := Vector3(pa.x, maxf(ya, float(ca["floor"]) + h), pa.z)
	var end := Vector3(pb.x, maxf(yb, float(cb["floor"]) + h), pb.z)
	var pts: Array = [start]
	var seg := end - start
	var horiz := Vector2(seg.x, seg.z)
	var side := Vector3(-horiz.y, 0, horiz.x).normalized() if horiz.length() > 0.1 else Vector3.RIGHT
	var n := clampi(int(seg.length() / 7.0), 1, 6)
	for i in range(1, n + 1):
		var t := float(i) / float(n + 1)
		var p := start.lerp(end, t)
		if kind != "chimney" and kind != "shaft":
			p += side * rng.randf_range(-3.5, 3.5) + Vector3(0, rng.randf_range(-1.2, 1.2), 0)
		else:
			p += Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		pts.append(p)
	pts.append(end)
	var length := 0.0
	for i in pts.size() - 1:
		length += (pts[i] as Vector3).distance_to(pts[i + 1])
	passages.append({"a": a, "b": b, "pts": pts, "w": w, "h": h, "kind": kind, "collapsed": false, "len": length})
	var pi := passages.size() - 1
	(adj[a] as Array).append([b, pi])
	(adj[b] as Array).append([a, pi])
	return pi


## The great shaft: from a chamber partway out, straight down to The Abyss, a huge chamber at the
## bottom with a ring of small rooms around it.
func _gen_abyss() -> void:
	var best := -1
	var bd := INF
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		var hd := Vector2((c["pos"] as Vector3).x, (c["pos"] as Vector3).z).distance_to(HOLE)
		var score := absf(hd - 60.0) + absf((c["pos"] as Vector3).y + 68.0) * 0.5
		if c["size"] != "small" and score < bd and i != entrance:
			bd = score
			best = i
	if best == -1:
		return
	var top: Vector3 = chambers[best]["pos"]
	var bottom := Vector3(top.x + rng.randf_range(-6, 6), -116.0, top.z + rng.randf_range(-6, 6))
	var r := Vector3(rng.randf_range(16.0, 19.0), rng.randf_range(8.0, 10.0), rng.randf_range(15.0, 18.0))
	# Make room: drop anything already down there in the way (it hasn't been meshed yet).
	if not _clear_for(bottom, r, -1, 2.0):
		bottom.y = -122.0
	abyss = _chamber(bottom, r, "huge", "The Abyss")
	chambers[abyss]["kind"] = "abyss"
	var sp := _connect(best, abyss, "shaft")
	passages[sp]["w"] = 4.5
	passages[sp]["h"] = 4.5
	passages[sp]["pts"] = [top, top.lerp(bottom, 0.33) + Vector3(1.5, 0, -1.0), top.lerp(bottom, 0.66) + Vector3(-1.0, 0, 1.5), bottom + Vector3(0, r.y * 0.4, 0)]
	for i in rng.randi_range(5, 8):
		var ang := TAU * float(i) / 7.0 + rng.randf_range(-0.3, 0.3)
		var size := "small" if rng.randf() < 0.7 else "medium"
		var cr := _size_radii(size)
		var pos := bottom + Vector3(cos(ang), 0, sin(ang)) * (r.x + maxf(cr.x, cr.z) + rng.randf_range(6.0, 14.0))
		pos.y = clampf(bottom.y + rng.randf_range(-4.0, 3.0), -126.0, -100.0)
		if not _clear_for(pos, cr, -1, 2.5):
			continue
		var ci := _chamber(pos, cr, size, "")
		_connect(abyss, ci, "")


## Extra passages between nearby chambers that aren't already close in the graph: loops, so it's
## a maze and not a tree (and so collapses can never cut you off).
func _gen_loops() -> void:
	var added := 0
	for i in chambers.size():
		for j in range(i + 1, chambers.size()):
			if (adj[i] as Array).size() >= 5 or (adj[j] as Array).size() >= 5:
				continue
			var pi: Vector3 = chambers[i]["pos"]
			var pj: Vector3 = chambers[j]["pos"]
			var ri: Vector3 = chambers[i]["r"]
			var rj: Vector3 = chambers[j]["r"]
			var d := Vector2(pi.x - pj.x, pi.z - pj.z).length()
			if d > maxf(ri.x, ri.z) + maxf(rj.x, rj.z) + 20.0 or absf(pi.y - pj.y) > 9.0:
				continue
			if _graph_dist(i, j, 4) <= 3:
				continue
			if rng.randf() < 0.55:
				_connect(i, j, "")
				added += 1


func _graph_dist(a: int, b: int, limit: int) -> int:
	var seen := {a: 0}
	var q: Array = [a]
	while not q.is_empty():
		var c: int = q.pop_front()
		var d: int = seen[c]
		if c == b:
			return d
		if d >= limit:
			continue
		for e in adj[c]:
			var o: int = e[0]
			if not seen.has(o):
				seen[o] = d + 1
				q.append(o)
	return 999


## Names, depth rank (graph distance from the entrance), themes and air domes.
func _finish_chambers() -> void:
	var dist := {entrance: 0}
	var q: Array = [entrance]
	while not q.is_empty():
		var c: int = q.pop_front()
		for e in adj[c]:
			if not dist.has(e[0]):
				dist[e[0]] = int(dist[c]) + 1
				q.append(e[0])
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		c["depth"] = dist.get(i, 0)
		if c["kind"] == "chamber":
			var y: float = (c["pos"] as Vector3).y
			var band := "Upper Galleries" if y > -62.0 else ("The Middle Reaches" if y > -88.0 else "The Deep Run")
			c["name"] = band
			# Lobes: extra overlapping ellipsoids so rooms aren't simple eggs.
			if c["size"] != "small" or rng.randf() < 0.35:
				var r: Vector3 = c["r"]
				for l in rng.randi_range(1, 3 if c["size"] != "small" else 1):
					var ang := rng.randf() * TAU
					var off := Vector3(cos(ang) * r.x * rng.randf_range(0.4, 0.7), rng.randf_range(-0.2, 0.4) * r.y, sin(ang) * r.z * rng.randf_range(0.4, 0.7))
					(c["lobes"] as Array).append([off, r * rng.randf_range(0.5, 0.8)])
	# Named landmarks.
	var big_named := ["The Cathedral", "The Great Hall", "The Ballroom", "The Organ Loft"]
	var bi := 0
	for i in chambers.size():
		if chambers[i]["kind"] == "chamber" and (chambers[i]["size"] == "big" or chambers[i]["size"] == "huge") and bi < big_named.size():
			chambers[i]["name"] = big_named[bi]
			bi += 1
	# Themes: glowing life in some rooms, crystals in a few.
	var glow_cols := ["blue", "green", "violet", "teal"]
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		if c["kind"] != "chamber":
			continue
		var roll := rng.randf()
		if roll < 0.14:
			c["theme"] = "glow_" + str(glow_cols[rng.randi() % glow_cols.size()])
			if c["size"] != "small":
				c["name"] = {"glow_blue": "Glowworm Grotto", "glow_green": "The Green Room", "glow_violet": "The Lantern Room", "glow_teal": "Glowworm Grotto"}[c["theme"]]
		elif roll < 0.2 and float((c["pos"] as Vector3).y) < -70.0:
			c["theme"] = "crystal"
			c["name"] = "Crystal Grotto"
	# Air domes: medium rooms (tall enough that passages can't reach the trapped air).
	var air_count := 0
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		if c["kind"] != "chamber" or c["size"] != "medium" or (c["r"] as Vector3).y < 3.4:
			continue
		if rng.randf() < 0.22 and air_count < 9:
			var r: Vector3 = c["r"]
			var top: float = (c["pos"] as Vector3).y + r.y
			c["air"] = true
			c["y_air"] = top - 0.4
			c["air_r"] = Vector2(r.x * 0.5, r.z * 0.5)
			c["name"] = "Air Bell"
			c["lobes"] = []
			air_count += 1


# ================================================================== primitives

func _add_ellipsoid(c: Vector3, r: Vector3, floor_y: float, amp: float, owner: int) -> void:
	p_kind.append(0)
	p_a.append(c)
	p_b.append(r)
	p_c.append(Vector3(floor_y, minf(r.x, minf(r.y, r.z)), 0.0))
	p_amp.append(amp)
	var m := Vector3.ONE * (amp + SMOOTH + 1.0)
	p_min.append(c - r - m)
	p_max.append(c + r + m)
	p_owner.append(owner)


func _add_capsule(a: Vector3, b: Vector3, w: float, h: float, amp: float, owner: int) -> void:
	p_kind.append(1)
	p_a.append(a)
	p_b.append(b)
	p_c.append(Vector3(w, w / h, 0.0))
	p_amp.append(amp)
	var m := Vector3(w, maxf(h, w), w) + Vector3.ONE * (amp + SMOOTH + 1.0)
	p_min.append(Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z)) - m)
	p_max.append(Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z)) + m)
	p_owner.append(owner)


func _gen_prims() -> void:
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		var pos: Vector3 = c["pos"]
		var r: Vector3 = c["r"]
		var amp := clampf(minf(r.x, r.z) * 0.16, 0.5, 1.5)
		if c["kind"] == "entrance":
			amp = 0.9
		_add_ellipsoid(pos, r, c["floor"], amp, i)
		for lb in c["lobes"]:
			var off: Vector3 = lb[0]
			var lr: Vector3 = lb[1]
			_add_ellipsoid(pos + off, lr, c["floor"], amp * 0.9, i)
		if c["air"]:
			# The dome: a tall cap rising out of the chamber ceiling.
			var ar: Vector2 = c["air_r"]
			_add_ellipsoid(Vector3(pos.x, pos.y + r.y * 0.75, pos.z), Vector3(ar.x, r.y * 0.6 + 1.2, ar.y), -999.0, 0.35, i)
	# The blue hole throat, from above the seabed into the cavern ceiling.
	var ent: Dictionary = chambers[entrance]
	_add_capsule(Vector3(HOLE.x, SEABED_Y + 6.0, HOLE.y), Vector3(HOLE.x, (ent["pos"] as Vector3).y + 2.0, HOLE.y), 9.0, 9.0, 0.8, entrance)
	for pi in passages.size():
		var p: Dictionary = passages[pi]
		var pts: Array = p["pts"]
		var w: float = p["w"]
		var h: float = p["h"]
		var kind: String = p["kind"]
		var amp := 0.45 if kind != "squeeze" and kind != "rift" else 0.08
		if kind == "low":
			amp = 0.25
		if kind == "big" or kind == "shaft":
			amp = 0.8
		for s in pts.size() - 1:
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s + 1]
			var sw := w
			var sh := h
			if kind == "squeeze":
				# Only the middle of a squeeze is tight; it opens up towards each end.
				var mid := s > 0 and s < pts.size() - 2
				if not mid and pts.size() > 3:
					sw = 1.7
					sh = 1.6
				else:
					sw = 0.95      # a slot a diver just fits through; an olm can't
					sh = 1.35
			elif kind != "chimney" and kind != "shaft" and kind != "rift":
				sw *= rng.randf_range(0.85, 1.15)
				sh *= rng.randf_range(0.9, 1.1)
				sh = maxf(sh, 1.1)
			_add_capsule(a, b, sw, sh, amp, -(pi + 1))


# ================================================================== field

## Distance to one primitive (negative inside the carved space).
func _prim_d(i: int, p: Vector3) -> float:
	if p_kind[i] == 0:
		var c := p_a[i]
		var r := p_b[i]
		var k := Vector3((p.x - c.x) / r.x, (p.y - c.y) / r.y, (p.z - c.z) / r.z).length()
		var d := (k - 1.0) * p_c[i].y
		return maxf(d, p_c[i].x - p.y)
	var a := p_a[i]
	var ab := p_b[i] - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var q := p - (a + ab * t)
	var cc := p_c[i]
	return Vector3(q.x, q.y * cc.y, q.z).length() - cc.x


# ================================================================== chunks (threaded)

func _gen_chunks() -> void:
	var t0 := Time.get_ticks_msec()
	# Which chunks does each primitive touch?
	for i in p_kind.size():
		var k0 := _chunk_key(p_min[i])
		var k1 := _chunk_key(p_max[i])
		for cz in range(k0.z, k1.z + 1):
			for cy in range(k0.y, k1.y + 1):
				for cx in range(k0.x, k1.x + 1):
					var ch := _get_chunk(Vector3i(cx, cy, cz))
					ch.prims.append(i)
	# The open seabed around the hole.
	var nz := _make_noise()
	var k0s := _chunk_key(Vector3(HOLE.x - SEABED_R, SEABED_Y - 6.0, HOLE.y - SEABED_R))
	var k1s := _chunk_key(Vector3(HOLE.x + SEABED_R, SEABED_Y + 4.0, HOLE.y + SEABED_R))
	for cz in range(k0s.z, k1s.z + 1):
		for cx in range(k0s.x, k1s.x + 1):
			# Only the chunk layers the surface actually passes through.
			var lo := INF
			var hi := -INF
			for sx in 5:
				for sz in 5:
					var wx := ORIGIN.x + (float(cx * N) + float(sx) * N / 4.0) * VOX
					var wz := ORIGIN.z + (float(cz * N) + float(sz) * N / 4.0) * VOX
					var h := seabed_h(wx, wz, nz)
					lo = minf(lo, h)
					hi = maxf(hi, h)
			var ky0 := _chunk_key(Vector3(0, lo - 3.0, 0)).y
			var ky1 := _chunk_key(Vector3(0, hi + 3.0, 0)).y
			for cy in range(ky0, ky1 + 1):
				_get_chunk(Vector3i(cx, cy, cz)).seabed = true
	build_ms["assign"] = Time.get_ticks_msec() - t0
	var gid := WorkerThreadPool.add_group_task(_chunk_task, chunks.size(), -1, true, "Cave chunks")
	WorkerThreadPool.wait_for_group_task_completion(gid)


func _chunk_key(p: Vector3) -> Vector3i:
	return Vector3i(floori((p.x - ORIGIN.x) / CH), floori((p.y - ORIGIN.y) / CH), floori((p.z - ORIGIN.z) / CH))


func _get_chunk(k: Vector3i) -> CaveChunk:
	if chunk_map.has(k):
		return chunk_map[k]
	var ch := CaveChunk.new()
	ch.key = k
	chunk_map[k] = ch
	chunks.append(ch)
	return ch


static func _smin(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - h * h * k * 0.25


func _chunk_task(ci: int) -> void:
	var ch: CaveChunk = chunks[ci]
	var base := ch.key * N - Vector3i.ONE           # global sample index of local (0,0,0)
	var o := ORIGIN + Vector3(base) * VOX           # position of local sample (0,0,0)
	var count := S * S * S
	var vals := PackedFloat32Array()
	vals.resize(count)
	var amps := PackedFloat32Array()
	amps.resize(count)
	var noise := _make_noise()
	var cell := _make_cell_noise()
	var strata := _make_strata_noise()
	var ridge := _make_ridge_noise()
	# Base: rock, or the seabed surface. Any chunk around the hole that reaches up to the seabed
	# uses the seabed (water above it), otherwise the top of the throat would be capped with a
	# floating shell of rock.
	var mid := o + Vector3.ONE * (S * VOX * 0.5)
	var seabed_base := ch.seabed or (o.y + S * VOX > SEABED_Y - 6.0 and Vector2(mid.x, mid.z).distance_to(HOLE) < SEABED_R + 6.0)
	var bed := PackedByteArray()
	bed.resize(count)
	# Inside a squeeze or rift the field may never be tighter than the passage itself, whatever
	# rock relief a neighbouring chamber or passage brings with it.
	var tight := PackedFloat32Array()
	tight.resize(count)
	tight.fill(INF)
	if seabed_base:
		for c in S:
			for a in S:
				var wx := o.x + a * VOX
				var wz := o.z + c * VOX
				var h := seabed_h(wx, wz, noise)
				for b in S:
					var i := a + S * (b + S * c)
					vals[i] = h - (o.y + b * VOX)
					amps[i] = 0.5
					bed[i] = 1
	else:
		vals.fill(ROCK)
	# Carve every primitive that touches this chunk.
	for pi in ch.prims:
		var lo := ((p_min[pi] - o) / VOX).ceil()
		var hi := ((p_max[pi] - o) / VOX).floor()
		var ax0 := clampi(int(lo.x), 0, S - 1)
		var ay0 := clampi(int(lo.y), 0, S - 1)
		var az0 := clampi(int(lo.z), 0, S - 1)
		var ax1 := clampi(int(hi.x), 0, S - 1)
		var ay1 := clampi(int(hi.y), 0, S - 1)
		var az1 := clampi(int(hi.z), 0, S - 1)
		if ax0 > ax1 or ay0 > ay1 or az0 > az1:
			continue
		var amp := p_amp[pi]
		var kind := p_kind[pi]
		var pa := p_a[pi]
		var pb := p_b[pi]
		var pc := p_c[pi]
		var ab := pb - pa
		var ab2 := maxf(ab.length_squared(), 0.0001)
		for c in range(az0, az1 + 1):
			var wz := o.z + c * VOX
			for b in range(ay0, ay1 + 1):
				var wy := o.y + b * VOX
				var row := S * (b + S * c)
				for a in range(ax0, ax1 + 1):
					var wx := o.x + a * VOX
					var d := 0.0
					if kind == 0:
						var kx := (wx - pa.x) / pb.x
						var ky := (wy - pa.y) / pb.y
						var kz := (wz - pa.z) / pb.z
						d = maxf((sqrt(kx * kx + ky * ky + kz * kz) - 1.0) * pc.y, pc.x - wy)
					else:
						var px := wx - pa.x
						var py := wy - pa.y
						var pz := wz - pa.z
						var t := clampf((px * ab.x + py * ab.y + pz * ab.z) / ab2, 0.0, 1.0)
						var qx := px - ab.x * t
						var qy := (py - ab.y * t) * pc.y
						var qz := pz - ab.z * t
						d = sqrt(qx * qx + qy * qy + qz * qz) - pc.x
					var i := a + row
					if amp < 0.2 and d < tight[i]:
						tight[i] = d
					elif kind == 1 and d + 0.35 < tight[i]:
						tight[i] = d + 0.35     # rock relief may narrow other passages by 35 cm at most
					var cur := vals[i]
					if d < cur + SMOOTH:
						if d < cur:
							amps[i] = amp
							bed[i] = 0
						vals[i] = _smin(cur, d, SMOOTH)
	# Rock relief, only near the surface (far values can't change sign):
	#  - big soft lumps (the old noise),
	#  - blocky breakdown: cellular noise gives flat-ish facets meeting at hard creases,
	#  - bedding planes: limestone is layered, so walls step in and out in horizontal beds,
	#    with undercut ledges. How strongly varies from wall to wall.
	# Tight passages (low amp) get almost none of it, so they stay passable.
	for i in count:
		var v := vals[i]
		if v < 3.0 and v > -3.0:
			var a := i % S
			var b := (i / S) % S
			var c := i / (S * S)
			var wx := o.x + a * VOX
			var wy := o.y + b * VOX
			var wz := o.z + c * VOX
			var amp := amps[i]
			var nv := noise.get_noise_3d(wx, wy * 1.3, wz) * amp
			if bed[i] == 0 and amp < 0.2:
				# Squeezes and rifts: jagged, but only ever cut outwards (never tighter).
				nv -= (ridge.get_noise_3d(wx, wy * 1.2, wz) * 0.5 + 0.5) * 0.45 + (cell.get_noise_3d(wx, wy * 1.5, wz) * 0.5 + 0.5) * 0.25
			elif bed[i] == 0:
				var rk := clampf(amp, 0.08, 1.1)
				# Knobs and ribs (ridged), and blocky facets (cellular). Biased a little towards
				# water so the relief never narrows a passage much.
				nv += (ridge.get_noise_3d(wx, wy * 1.2, wz) - 0.15) * rk * 0.75
				nv += (cell.get_noise_3d(wx, wy * 1.5, wz) + 0.35) * rk * 0.45
				var st := strata.get_noise_2d(wx, wz)
				var strength := clampf(st * 1.6 + 0.55, 0.0, 1.0)
				var f := fposmod(wy / 2.3 + st * 1.7, 1.0)
				var prof := f / 0.22 if f < 0.22 else 1.0 - (f - 0.22) / 0.78
				nv += (prof - 0.5) * rk * 0.85 * strength
			vals[i] = minf(v + nv, tight[i]) if tight[i] < 0.0 else v + nv
	# The bell's landing pad: a flat, clear patch of floor in the Entrance Cavern, so the bell sits
	# on it instead of the rock relief poking up through its floor.
	if Vector2(mid.x, mid.z).distance_to(HOLE) < PAD_R + S * VOX and absf(mid.y - PAD_Y) < S * VOX + 8.0:
		for i in count:
			var a := i % S
			var b := (i / S) % S
			var c := i / (S * S)
			var wx := o.x + a * VOX
			var wy := o.y + b * VOX
			var wz := o.z + c * VOX
			var hd := Vector2(wx, wz).distance_to(HOLE)
			if hd > PAD_R + PAD_BLEND or wy > PAD_Y + 7.0 or wy < PAD_Y - 3.0:
				continue
			var k := 1.0 - smoothstep(PAD_R, PAD_R + PAD_BLEND, hd)
			var plane := PAD_Y - wy
			var v2 := vals[i]
			if wy > PAD_Y:
				vals[i] = lerpf(v2, minf(v2, plane), k)      # open water above the pad
			else:
				vals[i] = lerpf(v2, maxf(v2, plane), k)      # solid, level floor under it
	ch.vals = vals
	_mesh_chunk(ch, o)


## Naive surface nets: one vertex per cell the surface crosses, one quad per crossed edge.
func _mesh_chunk(ch: CaveChunk, o: Vector3) -> void:
	var vals := ch.vals
	var C := S - 1
	var SS := S * S
	var cell := PackedInt32Array()
	cell.resize(C * C * C)
	cell.fill(-1)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	# Quick out: no sign change in the whole chunk.
	var any_in := false
	var any_out := false
	for v in vals:
		if v < 0.0:
			any_in = true
		else:
			any_out = true
		if any_in and any_out:
			break
	if not (any_in and any_out):
		return
	for z in C:
		for y in C:
			var r0 := z * SS + y * S
			for x in C:
				var i0 := r0 + x
				var v0 := vals[i0]
				var v1 := vals[i0 + 1]
				var v2 := vals[i0 + S]
				var v3 := vals[i0 + S + 1]
				var v4 := vals[i0 + SS]
				var v5 := vals[i0 + SS + 1]
				var v6 := vals[i0 + SS + S]
				var v7 := vals[i0 + SS + S + 1]
				var m := 0
				if v0 < 0.0: m |= 1
				if v1 < 0.0: m |= 2
				if v2 < 0.0: m |= 4
				if v3 < 0.0: m |= 8
				if v4 < 0.0: m |= 16
				if v5 < 0.0: m |= 32
				if v6 < 0.0: m |= 64
				if v7 < 0.0: m |= 128
				if m == 0 or m == 255:
					continue
				var sx := 0.0
				var sy := 0.0
				var sz := 0.0
				var n := 0
				if (m & 1) != ((m >> 1) & 1):
					sx += v0 / (v0 - v1); n += 1
				if ((m >> 2) & 1) != ((m >> 3) & 1):
					sx += v2 / (v2 - v3); sy += 1.0; n += 1
				if ((m >> 4) & 1) != ((m >> 5) & 1):
					sx += v4 / (v4 - v5); sz += 1.0; n += 1
				if ((m >> 6) & 1) != ((m >> 7) & 1):
					sx += v6 / (v6 - v7); sy += 1.0; sz += 1.0; n += 1
				if (m & 1) != ((m >> 2) & 1):
					sy += v0 / (v0 - v2); n += 1
				if ((m >> 1) & 1) != ((m >> 3) & 1):
					sx += 1.0; sy += v1 / (v1 - v3); n += 1
				if ((m >> 4) & 1) != ((m >> 6) & 1):
					sy += v4 / (v4 - v6); sz += 1.0; n += 1
				if ((m >> 5) & 1) != ((m >> 7) & 1):
					sx += 1.0; sy += v5 / (v5 - v7); sz += 1.0; n += 1
				if (m & 1) != ((m >> 4) & 1):
					sz += v0 / (v0 - v4); n += 1
				if ((m >> 1) & 1) != ((m >> 5) & 1):
					sx += 1.0; sz += v1 / (v1 - v5); n += 1
				if ((m >> 2) & 1) != ((m >> 6) & 1):
					sy += 1.0; sz += v2 / (v2 - v6); n += 1
				if ((m >> 3) & 1) != ((m >> 7) & 1):
					sx += 1.0; sy += 1.0; sz += v3 / (v3 - v7); n += 1
				var inv := 1.0 / float(n)
				verts.append(o + Vector3(x + sx * inv, y + sy * inv, z + sz * inv) * VOX)
				var gx := (v1 + v3 + v5 + v7) - (v0 + v2 + v4 + v6)
				var gy := (v2 + v3 + v6 + v7) - (v0 + v1 + v4 + v5)
				var gz := (v4 + v5 + v6 + v7) - (v0 + v1 + v2 + v3)
				norms.append(-Vector3(gx, gy, gz).normalized())
				cell[x + C * (y + C * z)] = verts.size() - 1
	if verts.is_empty():
		return
	var idx := PackedInt32Array()
	var faces := PackedVector3Array()
	# Edges owned by this chunk start at local samples 1..N on every axis.
	for c in range(1, N + 1):
		for b in range(1, N + 1):
			for a in range(1, N + 1):
				var i := a + S * (b + S * c)
				var s0 := vals[i] < 0.0
				# x edge
				if s0 != (vals[i + 1] < 0.0):
					_quad(cell, C, idx, faces, verts, norms, Vector3i(a, b - 1, c - 1), Vector3i(a, b, c - 1), Vector3i(a, b, c), Vector3i(a, b - 1, c))
				if s0 != (vals[i + S] < 0.0):
					_quad(cell, C, idx, faces, verts, norms, Vector3i(a - 1, b, c - 1), Vector3i(a, b, c - 1), Vector3i(a, b, c), Vector3i(a - 1, b, c))
				if s0 != (vals[i + SS] < 0.0):
					_quad(cell, C, idx, faces, verts, norms, Vector3i(a - 1, b - 1, c), Vector3i(a, b - 1, c), Vector3i(a, b, c), Vector3i(a - 1, b, c))
	# Vertex colour: crevice darkening (how open the water is a little way off the wall).
	var cols := PackedColorArray()
	cols.resize(verts.size())
	for vi in verts.size():
		var probe := verts[vi] + norms[vi] * 1.6
		var g := ((probe - o) / VOX).round()
		var gi := Vector3i(clampi(int(g.x), 0, S - 1), clampi(int(g.y), 0, S - 1), clampi(int(g.z), 0, S - 1))
		var f := vals[gi.x + S * (gi.y + S * gi.z)]
		var open := clampf(-f / 1.6, 0.0, 1.0)
		var ao := 0.35 + 0.65 * open
		cols[vi] = Color(ao, ao, ao)
	ch.verts = verts
	ch.normals = norms
	ch.colors = cols
	ch.indices = idx
	ch.faces = faces
	ch.has_surface = idx.size() > 0


func _quad(cell: PackedInt32Array, C: int, idx: PackedInt32Array, faces: PackedVector3Array, verts: PackedVector3Array, norms: PackedVector3Array, c0: Vector3i, c1: Vector3i, c2: Vector3i, c3: Vector3i) -> void:
	var q0 := cell[c0.x + C * (c0.y + C * c0.z)]
	var q1 := cell[c1.x + C * (c1.y + C * c1.z)]
	var q2 := cell[c2.x + C * (c2.y + C * c2.z)]
	var q3 := cell[c3.x + C * (c3.y + C * c3.z)]
	if q0 < 0 or q1 < 0 or q2 < 0 or q3 < 0:
		return
	var p0 := verts[q0]
	var p1 := verts[q1]
	var p2 := verts[q2]
	var p3 := verts[q3]
	var nrm := norms[q0] + norms[q1] + norms[q2] + norms[q3]
	# Godot front faces are clockwise: emit so the face points into the water.
	if (p1 - p0).cross(p2 - p0).dot(nrm) > 0.0:
		idx.append_array([q0, q2, q1, q0, q3, q2])
		faces.append_array([p0, p2, p1, p0, p3, p2])
	else:
		idx.append_array([q0, q1, q2, q0, q2, q3])
		faces.append_array([p0, p1, p2, p0, p2, p3])


func _commit_meshes() -> void:
	mesh_root = Node3D.new()
	mesh_root.name = "Rock"
	add_child(mesh_root)
	body = StaticBody3D.new()
	body.name = "RockCollision"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	add_child(body)
	_rock_mat = Shaders.cave_rock()
	for ch in chunks:
		_commit_chunk(ch)


## Hand one chunk's mesh to the renderer and physics (replacing what it had, if anything).
func _commit_chunk(c: CaveChunk) -> void:
	if c.mi != null:
		c.mi.queue_free()
		c.mi = null
	if c.cs != null:
		c.cs.queue_free()
		c.cs = null
	if not c.has_surface:
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = c.verts
	arr[Mesh.ARRAY_NORMAL] = c.normals
	arr[Mesh.ARRAY_COLOR] = c.colors
	arr[Mesh.ARRAY_INDEX] = c.indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	c.mi = MeshInstance3D.new()
	c.mi.mesh = m
	c.mi.material_override = _rock_mat
	c.mi.visibility_range_end = 95.0
	mesh_root.add_child(c.mi)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(c.faces)
	shape.backface_collision = true
	c.cs = CollisionShape3D.new()
	c.cs.shape = shape
	body.add_child(c.cs)
	# Free what the renderer/physics now own.
	c.verts = PackedVector3Array()
	c.normals = PackedVector3Array()
	c.colors = PackedColorArray()
	c.indices = PackedInt32Array()
	c.faces = PackedVector3Array()


# ================================================================== collapses: solid rock plugs

var _rock_mat: ShaderMaterial
var _remesh: Array = []            # chunks being re-meshed on worker threads
var _remesh_gid := -1
var _remesh_done: Callable


## Where a plug of fallen rock would seal passage `pi` near `t`: a thick disc across the passage,
## big enough that its whole rim is buried in solid rock (so there is no way round it), and not
## touching any other passage or chamber. Returns {center, dir, r, half} or {} if nowhere fits.
func plug_spot(pi: int, t: float) -> Dictionary:
	var ps: Dictionary = passages[pi]
	var base := maxf(float(ps["w"]), float(ps["h"]))
	for k in 9:
		var tt := clampf(t + [0.0, 0.07, -0.07, 0.14, -0.14, 0.21, -0.21, 0.28, -0.28][k], 0.12, 0.88)
		var c := passage_point(pi, tt)
		var dir := (passage_point(pi, tt + 0.03) - passage_point(pi, tt - 0.03)).normalized()
		if dir.length() < 0.5:
			continue
		if field(c) > -0.2:
			continue
		var r := base + 0.9
		while r < base * 2.2 + 3.0:
			if _ring_sealed(c, dir, r) and not _plug_hits_others(pi, c, r):
				return {"center": c, "dir": dir, "r": r, "half": 1.3, "t": tt}
			r += 0.5
	return {}


func _ring_sealed(c: Vector3, dir: Vector3, r: float) -> bool:
	var u := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := dir.cross(u).normalized()
	for ring in [r - 0.3, r + 0.3]:
		for i in 28:
			var a := TAU * float(i) / 28.0
			for off in [-1.0, 0.0, 1.0]:
				var q: Vector3 = c + (u * cos(a) + v * sin(a)) * float(ring) + dir * float(off)
				if field(q) < 0.25:
					return false
	return true


func _plug_hits_others(pi: int, c: Vector3, r: float) -> bool:
	for i in chambers.size():
		var ch: Dictionary = chambers[i]
		var rr: Vector3 = ch["r"]
		if (ch["pos"] as Vector3).distance_to(c) < r + maxf(rr.x, rr.z) * 0.6 + 1.0:
			return true
	for qi in passages.size():
		if qi == pi:
			continue
		var pts: Array = passages[qi]["pts"]
		var reach := r + maxf(float(passages[qi]["w"]), float(passages[qi]["h"])) + 0.8
		for s in pts.size() - 1:
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s + 1]
			if Geometry3D.get_closest_point_to_segment(c, a, b).distance_to(c) < reach:
				return true
	return false


## Fill a disc of the passage with solid rock (the field itself changes, so the walls, collision,
## olm navigation and everything else agree it's sealed), then re-mesh the chunks it touches on
## worker threads. `done` is called on the main thread when the new rock is in place.
func apply_plug(spot: Dictionary, done: Callable) -> void:
	flush_remesh()
	var c: Vector3 = spot["center"]
	var dir: Vector3 = spot["dir"]
	var r: float = spot["r"]
	var half: float = spot["half"]
	var cell := _make_cell_noise()
	var reach := r + half + 1.5
	var k0 := _chunk_key(c - Vector3.ONE * (reach + VOX))
	var k1 := _chunk_key(c + Vector3.ONE * (reach + VOX))
	var touched: Array = []
	for cz in range(k0.z, k1.z + 1):
		for cy in range(k0.y, k1.y + 1):
			for cx in range(k0.x, k1.x + 1):
				var ch: CaveChunk = chunk_map.get(Vector3i(cx, cy, cz))
				if ch == null or ch.vals.is_empty():
					continue
				var o := ORIGIN + Vector3(ch.key * N - Vector3i.ONE) * VOX
				var changed := false
				var before := ch.vals.duplicate()     # (packed arrays are shared by reference)
				var vals := ch.vals
				for zz in S:
					var wz := o.z + zz * VOX
					if absf(wz - c.z) > reach:
						continue
					for yy in S:
						var wy := o.y + yy * VOX
						if absf(wy - c.y) > reach:
							continue
						for xx in S:
							var wx := o.x + xx * VOX
							var q := Vector3(wx, wy, wz) - c
							var dl := q.length()
							if dl > reach:
								continue
							# Rough, lumpy faces: a jumble of blocks, not a clean wall.
							var lump := (cell.get_noise_3d(wx * 1.6, wy * 1.6, wz * 1.6) + 0.3) * 0.45
							var d := minf(half - absf(q.dot(dir)) + lump, r - dl)
							var i := xx + S * (yy + S * zz)
							if d > vals[i]:
								vals[i] = d
								changed = true
				if changed:
					if not _plug_backup.has(ch.key):
						_plug_backup[ch.key] = before
					ch.vals = vals
					touched.append(ch)
	if touched.is_empty():
		done.call()
		return
	_remesh = touched
	_remesh_done = done
	_remesh_gid = WorkerThreadPool.add_group_task(_remesh_task, touched.size(), -1, true, "Cave remesh")
	set_process(true)


func _remesh_task(i: int) -> void:
	var ch: CaveChunk = _remesh[i]
	ch.has_surface = false
	ch.verts = PackedVector3Array()
	ch.normals = PackedVector3Array()
	ch.colors = PackedColorArray()
	ch.indices = PackedInt32Array()
	ch.faces = PackedVector3Array()
	_mesh_chunk(ch, ORIGIN + Vector3(ch.key * N - Vector3i.ONE) * VOX)


func _process(_delta: float) -> void:
	if _remesh_gid == -1:
		set_process(false)
		return
	if not WorkerThreadPool.is_group_task_completed(_remesh_gid):
		return
	WorkerThreadPool.wait_for_group_task_completion(_remesh_gid)
	_remesh_gid = -1
	for ch in _remesh:
		_commit_chunk(ch)
	_remesh = []
	set_process(false)
	if _remesh_done.is_valid():
		_remesh_done.call()


var _plug_backup := {}             # chunk key -> field values before any plug


## Undo every plug (between dives): restore the original field and re-mesh those chunks.
func clear_plugs() -> void:
	flush_remesh()
	if _plug_backup.is_empty():
		return
	var list: Array = []
	for key in _plug_backup:
		var ch: CaveChunk = chunk_map[key]
		ch.vals = _plug_backup[key]
		list.append(ch)
	_plug_backup.clear()
	_remesh = list
	_remesh_done = Callable()
	_remesh_gid = WorkerThreadPool.add_group_task(_remesh_task, list.size(), -1, true, "Cave remesh")
	flush_remesh()


## Finish any re-mesh in progress right now (tests; leaving the site).
func flush_remesh() -> void:
	if _remesh_gid != -1:
		WorkerThreadPool.wait_for_group_task_completion(_remesh_gid)
		_remesh_gid = -1
		for ch in _remesh:
			_commit_chunk(ch)
		_remesh = []
		if _remesh_done.is_valid():
			_remesh_done.call()


# ================================================================== queries

## The distance field at a point (negative = open water, positive = rock). Trilinear.
func field(p: Vector3) -> float:
	var g := (p - ORIGIN) / VOX
	var i0 := Vector3i(floori(g.x), floori(g.y), floori(g.z))
	var key := Vector3i(floori(float(i0.x) / N), floori(float(i0.y) / N), floori(float(i0.z) / N))
	var ch: CaveChunk = chunk_map.get(key)
	if ch == null or ch.vals.is_empty():
		var h := seabed_at(p.x, p.z)
		if Vector2(p.x, p.z).distance_to(HOLE) < SEABED_R + 30.0 and p.y > h:
			return -(p.y - h)
		return ROCK
	var l := i0 - key * N + Vector3i.ONE
	var f := g - Vector3(i0)
	var v := ch.vals
	var i := l.x + S * (l.y + S * l.z)
	var c00 := lerpf(v[i], v[i + 1], f.x)
	var c10 := lerpf(v[i + S], v[i + S + 1], f.x)
	var c01 := lerpf(v[i + S * S], v[i + S * S + 1], f.x)
	var c11 := lerpf(v[i + S * S + S], v[i + S * S + S + 1], f.x)
	return lerpf(lerpf(c00, c10, f.y), lerpf(c01, c11, f.y), f.z)


func gradient(p: Vector3) -> Vector3:
	var e := 0.3
	return Vector3(field(p + Vector3(e, 0, 0)) - field(p - Vector3(e, 0, 0)),
		field(p + Vector3(0, e, 0)) - field(p - Vector3(0, e, 0)),
		field(p + Vector3(0, 0, e)) - field(p - Vector3(0, 0, e))).normalized()


## March along a ray through the water; returns the distance to rock (or max_d).
func trace(from: Vector3, dir: Vector3, max_d: float) -> float:
	var t := 0.0
	var d := dir.normalized()
	while t < max_d:
		var f := field(from + d * t)
		if f > 0.0:
			# Refine.
			var lo := maxf(t - 0.4, 0.0)
			var hi := t
			for k in 6:
				var mid := (lo + hi) * 0.5
				if field(from + d * mid) > 0.0:
					hi = mid
				else:
					lo = mid
			return lo
		t += clampf(-f * 0.7, 0.15, 2.0)
	return max_d


func is_open(p: Vector3, clearance: float) -> bool:
	return field(p) < -clearance


# ================================================================== where am I

## Which chamber is this point in (-1 if none)?
func chamber_at(p: Vector3) -> int:
	var best := -1
	var bk := 1.15
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		var cp: Vector3 = c["pos"]
		var r: Vector3 = c["r"]
		var k := Vector3((p.x - cp.x) / (r.x + 1.0), (p.y - cp.y) / (r.y + 1.5), (p.z - cp.z) / (r.z + 1.0)).length()
		if k < bk:
			bk = k
			best = i
		for lb in c["lobes"]:
			var lp: Vector3 = cp + (lb[0] as Vector3)
			var lr: Vector3 = lb[1]
			var k2 := Vector3((p.x - lp.x) / (lr.x + 1.0), (p.y - lp.y) / (lr.y + 1.5), (p.z - lp.z) / (lr.z + 1.0)).length()
			if k2 < bk:
				bk = k2
				best = i
	return best


## Which passage is this point in (-1 if none)? Returns [passage, t along it 0..1].
func passage_at(p: Vector3) -> Array:
	var best := -1
	var bt := 0.0
	var bd := INF
	for pi in passages.size():
		var ps: Dictionary = passages[pi]
		var pts: Array = ps["pts"]
		var w: float = ps["w"]
		var h: float = ps["h"]
		var acc := 0.0
		var total: float = ps["len"]
		for s in pts.size() - 1:
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s + 1]
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d < maxf(w, h) + 0.8 and d < bd:
				bd = d
				best = pi
				bt = (acc + ab.length() * t) / maxf(total, 0.01)
			acc += ab.length()
	return [best, bt]


## A point along a passage (t = 0 at chamber a, 1 at chamber b).
func passage_point(pi: int, t: float) -> Vector3:
	var ps: Dictionary = passages[pi]
	var pts: Array = ps["pts"]
	var target := clampf(t, 0.0, 1.0) * float(ps["len"])
	var acc := 0.0
	for s in pts.size() - 1:
		var a: Vector3 = pts[s]
		var b: Vector3 = pts[s + 1]
		var l := a.distance_to(b)
		if acc + l >= target:
			return a.lerp(b, (target - acc) / maxf(l, 0.001))
		acc += l
	return pts[pts.size() - 1]


## Can every chamber still be reached from the entrance without passage `skip` (and without any
## passage already collapsed)?
func connected_without(skip: int) -> bool:
	var seen := {entrance: true}
	var q: Array = [entrance]
	while not q.is_empty():
		var c: int = q.pop_back()
		for e in adj[c]:
			var pi: int = e[1]
			if pi == skip or passages[pi]["collapsed"]:
				continue
			if not seen.has(e[0]):
				seen[e[0]] = true
				q.append(e[0])
	return seen.size() == chambers.size()


func chamber_path(from: int, to: int) -> Array:
	var prev := {from: -1}
	var q: Array = [from]
	while not q.is_empty():
		var c: int = q.pop_front()
		if c == to:
			break
		for e in adj[c]:
			if passages[e[1]]["collapsed"]:
				continue
			if not prev.has(e[0]):
				prev[e[0]] = [c, e[1]]
				q.append(e[0])
	if not prev.has(to):
		return []
	var out: Array = []
	var cur := to
	while cur != from:
		var pr: Array = prev[cur]
		out.push_front([cur, pr[1]])
		cur = pr[0]
	return out


# ================================================================== big-animal graph

var _bn_pos: Array = []           # node positions
var _bn_edges: Array = []         # per node: [[other, passage], ...]
var _bn_chamber: Array = []       # chamber index or -1
var _bn_passage: Array = []       # passage index or -1


## Graph for large animals: chamber centres plus the bend points of every passage at least
## `min_size` wide and tall (so olms never fit through squeezes or rifts). Built once, cached.
func big_graph(min_size: float) -> Array:
	if not _bn_pos.is_empty():
		return [_bn_pos, _bn_edges, _bn_chamber, _bn_passage]
	for i in chambers.size():
		var c: Dictionary = chambers[i]
		var p: Vector3 = c["pos"]
		if not is_open(p, 1.0):
			p = Vector3(p.x, float(c["floor"]) + 1.6, p.z)
		_bn_pos.append(_relax(p, 1.6))
		_bn_edges.append([])
		_bn_chamber.append(i)
		_bn_passage.append(-1)
	for pi in passages.size():
		var ps: Dictionary = passages[pi]
		var narrow := float(ps["w"]) < min_size or float(ps["h"]) < min_size
		if ps["kind"] == "squeeze" or ps["kind"] == "rift" or narrow:
			continue
		var pts: Array = ps["pts"]
		var prev: int = ps["a"]
		for s in range(1, pts.size() - 1):
			_bn_pos.append(_relax(pts[s], 1.4))
			_bn_edges.append([])
			_bn_chamber.append(-1)
			_bn_passage.append(pi)
			var n := _bn_pos.size() - 1
			(_bn_edges[prev] as Array).append([n, pi])
			(_bn_edges[n] as Array).append([prev, pi])
			prev = n
		(_bn_edges[prev] as Array).append([ps["b"], pi])
		(_bn_edges[ps["b"]] as Array).append([prev, pi])
	# Only keep legs an olm can actually swim straight along (the rock relief can pinch a passage
	# that is wide on paper). A leg that's too tight gets a relaxed midpoint; if that doesn't
	# help either, the leg is dropped.
	for a in _bn_pos.size():
		var keep: Array = []
		for e in _bn_edges[a]:
			var b: int = e[0]
			if clear_line(_bn_pos[a], _bn_pos[b], BIG_CLEAR):
				keep.append(e)
			else:
				var mid := _relax(((_bn_pos[a] as Vector3) + (_bn_pos[b] as Vector3)) * 0.5, 1.4)
				if clear_line(_bn_pos[a], mid, BIG_CLEAR) and clear_line(mid, _bn_pos[b], BIG_CLEAR):
					# Insert the midpoint node once (shared by both directions).
					var key := "%d_%d" % [mini(a, b), maxi(a, b)]
					var m: int = _bn_mid.get(key, -1)
					if m == -1:
						_bn_pos.append(mid)
						_bn_edges.append([])
						_bn_chamber.append(-1)
						_bn_passage.append(e[1])
						m = _bn_pos.size() - 1
						_bn_mid[key] = m
					keep.append([m, e[1]])
					(_bn_edges[m] as Array).append([a, e[1]])
		_bn_edges[a] = keep
	# The main connected network (validation can strand the odd node; olms live on the main one).
	_bn_main.clear()
	var comp_of := {}
	var best_comp: Array = []
	for st in _bn_pos.size():
		if comp_of.has(st):
			continue
		var comp: Array = [st]
		comp_of[st] = true
		var qi := 0
		while qi < comp.size():
			var c0: int = comp[qi]
			qi += 1
			for e in _bn_edges[c0]:
				if not comp_of.has(e[0]):
					comp_of[e[0]] = true
					comp.append(e[0])
		if comp.size() > best_comp.size():
			best_comp = comp
	for n0 in best_comp:
		_bn_main[n0] = true
	return [_bn_pos, _bn_edges, _bn_chamber, _bn_passage]


var _bn_main := {}


## Is big-graph node `n` on the main connected network?
func big_main(n: int) -> bool:
	return _bn_main.has(n)


const BIG_CLEAR := 1.0
var _tight_grid := {}


## Is this point inside a squeeze or rift (places too tight for an olm, however the rock relief
## turned out)? Spatial hash of their centre lines, built on first use.
func in_tight(p: Vector3) -> bool:
	if _tight_grid.is_empty():
		_tight_grid["built"] = true
		for ps in passages:
			if ps["kind"] != "squeeze" and ps["kind"] != "rift":
				continue
			var pts: Array = ps["pts"]
			var r := maxf(float(ps["w"]), 1.0) + 0.9
			var s0 := 1 if ps["kind"] == "squeeze" and pts.size() > 3 else 0
			var s1 := pts.size() - 2 if ps["kind"] == "squeeze" and pts.size() > 3 else pts.size() - 1
			for sg in range(s0, s1):
				var a: Vector3 = pts[sg]
				var b: Vector3 = pts[sg + 1]
				var n := int(a.distance_to(b) / 0.5) + 1
				for k in n + 1:
					var q := a.lerp(b, float(k) / n)
					var key := Vector3i(floori(q.x / 4.0), floori(q.y / 4.0), floori(q.z / 4.0))
					if not _tight_grid.has(key):
						_tight_grid[key] = []
					(_tight_grid[key] as Array).append([q, r])
	var k0 := Vector3i(floori(p.x / 4.0), floori(p.y / 4.0), floori(p.z / 4.0))
	for x in range(k0.x - 1, k0.x + 2):
		for y in range(k0.y - 1, k0.y + 2):
			for z in range(k0.z - 1, k0.z + 2):
				var cell: Array = _tight_grid.get(Vector3i(x, y, z), [])
				for e in cell:
					if p.distance_to(e[0]) < float(e[1]):
						return true
	return false
var _bn_mid := {}


## Nudge a point away from the walls until it has `want` metres of water around it (or as close
## as the space allows).
func _relax(p: Vector3, want: float) -> Vector3:
	var q := p
	for k in 8:
		var f := field(q)
		if f < -want:
			break
		q -= gradient(q) * (f + want) * 0.6
	return q if field(q) < field(p) else p


## Is a straight swim from a to b clear by `clearance` all the way?
func clear_line(a: Vector3, b: Vector3, clearance: float) -> bool:
	var d := a.distance_to(b)
	var n := int(d / 0.5) + 1
	for i in n + 1:
		if field(a.lerp(b, float(i) / n)) > -clearance:
			return false
	return true


func big_path(from: int, to: int) -> Array:
	if from < 0 or to < 0:
		return []
	if from == to:
		return [from]
	var goal: Vector3 = _bn_pos[to]
	var g := {from: 0.0}
	var came := {}
	var closed := {}
	var hn: Array = [from]
	var hf: Array = [(_bn_pos[from] as Vector3).distance_to(goal)]
	while not hn.is_empty():
		var cur: int = hn[0]
		Wreck._heap_pop(hn, hf)
		if cur == to:
			var path: Array = [cur]
			while came.has(cur):
				cur = came[cur]
				path.push_front(cur)
			return path
		if closed.has(cur):
			continue
		closed[cur] = true
		for e in _bn_edges[cur]:
			var nb: int = e[0]
			if closed.has(nb) or passages[e[1]]["collapsed"]:
				continue
			var tg: float = float(g[cur]) + (_bn_pos[cur] as Vector3).distance_to(_bn_pos[nb])
			if not g.has(nb) or tg < float(g[nb]):
				g[nb] = tg
				came[nb] = cur
				Wreck._heap_push(hn, hf, nb, tg + (_bn_pos[nb] as Vector3).distance_to(goal))
	return []


## Closest big-graph node that can be swum to in a straight line from `p` (falls back to the
## plain closest one).
func big_nearest(p: Vector3) -> int:
	var cand: Array = []
	for i in _bn_pos.size():
		var d := (_bn_pos[i] as Vector3).distance_squared_to(p)
		if d < 900.0 and not (_bn_edges[i] as Array).is_empty():
			cand.append([d, i])
	cand.sort_custom(func(x, y): return x[0] < y[0])
	for k in mini(cand.size(), 10):
		if clear_line(p, _bn_pos[cand[k][1]], 0.6):
			return cand[k][1]
	if not cand.is_empty():
		return cand[0][1]
	var best := -1
	var bd := INF
	for i in _bn_pos.size():
		var d2 := (_bn_pos[i] as Vector3).distance_squared_to(p)
		if d2 < bd:
			bd = d2
			best = i
	return best
