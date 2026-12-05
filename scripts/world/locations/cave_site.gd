class_name CaveSite
extends Location
## Dive site 3: the flooded caves. A blue hole in the seabed (~34 m) opens into the Entrance
## Cavern (~47 m), where the bell lands. From there the cave (Cave) branches into a maze of
## chambers and passages ~140 m in every direction, down to ~128 m at the bottom of The Abyss.
## New layout every visit (GameState.cave_seed).
##
## Dangers: getting lost (no structure to follow; bring a guideline reel), passages that collapse
## behind or ahead of you (there's always another way round), stalactites that fall, anglerfish
## whose lures look like scrap, and two blind olms that hunt by sound (hold your breath, Q).
## Help: air bells (domes of trapped air: a quick top-up), glowing grottos as landmarks, the frayed
## lines old divers left behind (some lead out, some lead to them).

const BELL_XZ := Cave.HOLE
const BOUNDS := 46.0

var cave: Cave
var decor: CaveDecor
var noise := FastNoiseLite.new()
var olms: Array = []
var anglers: Array = []
var traps: Array = []
var mines: Array = []
var air_pockets: Array = []      # {chamber, center (Vector3: x, y_air, z), r: Vector2, reserve, stale_told}
var guide_lines: Node3D
var rubble_root: Node3D
var _layout := RandomNumberGenerator.new()
var _drip_t := 3.0
var _rumble_t := 25.0
var _region_t := 0.0
var _region := [-1, -1]          # [chamber, passage] the player is in
var _prev_region := [-1, -1]
var _collapses := 0
var _collapse_cd := 0.0
var _pending_collapse := {}       # {passage, t, side}
var _dive_t := 0.0


func _init() -> void:
	location_id = "cave"
	display_name = "The Blue Hole"
	subtitle = "47 m to the entrance. Nobody knows how deep it goes."
	is_dive_site = true
	scrap_pool = "cave"
	fog_density = 0.034
	surface_clarity = 1.2
	fog_color_shallow = Color(0.06, 0.3, 0.38)
	fog_color_deep = Color(0.01, 0.06, 0.08)
	dark_depth = 75.0
	sun_color = Color(0.85, 0.9, 0.95)
	sun_energy = 1.0
	sky_top = Color(0.3, 0.42, 0.55)
	sky_horizon = Color(0.62, 0.68, 0.72)
	air_fog_color = Color(0.65, 0.72, 0.78)
	light_shafts = true


func build(w: World) -> void:
	super.build(w)
	name = "Caves"
	var sd := GameState.cave_seed
	_layout.seed = sd + 17
	cave = Cave.new()
	add_child(cave)
	cave.generate(sd)
	rubble_root = Node3D.new()
	rubble_root.name = "Rubble"
	add_child(rubble_root)
	guide_lines = Node3D.new()
	guide_lines.name = "GuideLines"
	add_child(guide_lines)
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if c["air"]:
			var cp: Vector3 = c["pos"]
			air_pockets.append({"chamber": i, "center": Vector3(cp.x, c["y_air"], cp.z), "r": c["air_r"], "reserve": Balance.AIR_POCKET_RESERVE, "stale_told": false})
	decor = CaveDecor.new()
	decor.name = "Decor"
	add_child(decor)
	decor.build(self, cave, sd)
	_build_bounds()


func _build_bounds() -> void:
	# Walls only above the seabed (the caves below are bounded by rock).
	var b := Geo.static_body(self, "Bounds")
	for s in [-1.0, 1.0]:
		var wx := BoxShape3D.new()
		wx.size = Vector3(2.0, 60.0, BOUNDS * 2.0)
		Geo.add_shape(b, wx, Vector3(BELL_XZ.x + float(s) * BOUNDS, Cave.SEABED_Y + 27.0, BELL_XZ.y))
		var wz := BoxShape3D.new()
		wz.size = Vector3(BOUNDS * 2.0, 60.0, 2.0)
		Geo.add_shape(b, wz, Vector3(BELL_XZ.x, Cave.SEABED_Y + 27.0, BELL_XZ.y + float(s) * BOUNDS))


func get_bell_landing_y() -> float:
	# The level pad the cave carves out for the bell (Cave.PAD_Y).
	return Cave.PAD_Y - 0.05


func height_at(x: float, z: float) -> float:
	return cave.seabed_at(x, z)


func dev_seafloor_point() -> Vector3:
	return Vector3(BELL_XZ.x + 4.0, get_bell_landing_y() + 1.2, BELL_XZ.y - 4.0)


## How far into the dark the camera is (0 = open water / under the hole, 1 = deep in the cave).
func cave_darkness(p: Vector3) -> float:
	var hd := Vector2(p.x, p.z).distance_to(BELL_XZ)
	var below := Cave.SEABED_Y - p.y
	if below < 0.0:
		return 0.0
	var k := smoothstep(10.0, 30.0, hd)
	k = maxf(k, smoothstep(-52.0, -64.0, p.y))
	return clampf(k, 0.0, 1.0)


## Direct sunlight only reaches down to the seabed; below it, only the glow through the hole.
func sun_factor(p: Vector3) -> float:
	return 1.0 - smoothstep(Cave.SEABED_Y + 1.0, Cave.SEABED_Y - 5.0, p.y)


# ------------------------------------------------------------------ air bells

func air_pocket_at(p: Vector3) -> int:
	for i in air_pockets.size():
		var a: Dictionary = air_pockets[i]
		var c: Vector3 = a["center"]
		var r: Vector2 = a["r"]
		if p.y > c.y and p.y < c.y + 8.0:
			var dx := (p.x - c.x) / (r.x + 0.5)
			var dz := (p.z - c.z) / (r.y + 0.5)
			if dx * dx + dz * dz < 1.0 and cave.field(p) < 0.0:
				return i
	return -1


## The water line above `p`: inside an air bell's footprint it's the bell's water surface.
## Returns [y, air bell index] (index -1 = not under an air bell; y is then meaningless).
func water_level_at(p: Vector3) -> Array:
	for i in air_pockets.size():
		var a: Dictionary = air_pockets[i]
		var c: Vector3 = a["center"]
		var r: Vector2 = a["r"]
		if p.y > c.y - 4.0 and p.y < c.y + 8.0:
			var dx := (p.x - c.x) / (r.x + 0.5)
			var dz := (p.z - c.z) / (r.y + 0.5)
			if dx * dx + dz * dz < 1.0:
				return [c.y, i]
	return [0.0, -1]


## Breathe from an air bell: tops your tank up from its reserve (each bell holds a limited amount).
func breathe_pocket(i: int, want: float) -> float:
	var a: Dictionary = air_pockets[i]
	var got := minf(want, float(a["reserve"]))
	a["reserve"] = float(a["reserve"]) - got
	if float(a["reserve"]) <= 0.0 and not a["stale_told"]:
		a["stale_told"] = true
		GameState.toast("The air in this bell has gone stale.", 3.0)
	return got


# ------------------------------------------------------------------ dive loop

## Client: the same resets as start_dive(), without spawning anything (the host does that).
func client_start_dive() -> void:
	_dive_t = 0.0
	for a in air_pockets:
		a["reserve"] = Balance.AIR_POCKET_RESERVE
		a["stale_told"] = false
	for c in rubble_root.get_children():
		c.queue_free()
	for p in cave.passages:
		p["collapsed"] = false
	cave.clear_plugs()
	for c in guide_lines.get_children():
		c.queue_free()
	olms.clear()
	anglers.clear()
	traps.clear()
	mines.clear()


## Client: something the host's cave did.
func net_event(ev: String, a: Array) -> void:
	if ev != "collapse":
		return
	var pi := int(a[0])
	var spot: Dictionary = a[3]
	var ps: Dictionary = cave.passages[pi]
	ps["collapsed"] = true
	var at: Vector3 = spot["center"]
	var r: Rubble = Rubble.new()
	rubble_root.add_child(r)
	r.build(self, cave, pi, spot, int(a[4]))
	var p := world.player
	if at.distance_to(p.global_position) < 18.0:
		var ahead := bool(a[2])
		p.add_trauma(0.9 if ahead else 0.6)
		GameState.toast("Rocks come down in front of you!" if ahead else "A passage just collapsed nearby.", 3.5)


func start_dive() -> void:
	_dive_t = 0.0
	_collapses = 0
	_collapse_cd = Balance.COLLAPSE_GRACE
	_pending_collapse = {}
	for a in air_pockets:
		a["reserve"] = Balance.AIR_POCKET_RESERVE
		a["stale_told"] = false
	for c in rubble_root.get_children():
		c.queue_free()
	for p in cave.passages:
		p["collapsed"] = false
	cave.clear_plugs()      # the cave "settles" between dives: last dive's collapses are gone
	for c in guide_lines.get_children():
		c.queue_free()
	olms.clear()
	anglers.clear()
	traps.clear()
	mines.clear()
	_spawn_monsters()
	_spawn_mines()


## A few old sea mines moored in the bigger rooms (never in passages, never on the line between a
## room's ways in and out, never near the bell): enough to make you look before you swim.
func _spawn_mines() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = _layout.seed + GameState.dives_done * 7919 + 5
	var cands: Array = []
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if c["kind"] == "chamber" and not c["air"] and c["size"] != "small" and int(c["depth"]) >= 1:
			cands.append(i)
	for i in range(cands.size() - 1, 0, -1):
		var j := r.randi() % (i + 1)
		var t = cands[i]
		cands[i] = cands[j]
		cands[j] = t
	var want := Balance.CAVE_MINES
	for ci in cands:
		if mines.size() >= want:
			break
		var c: Dictionary = cave.chambers[ci]
		var cp: Vector3 = c["pos"]
		var rr: Vector3 = c["r"]
		for attempt in 10:
			var p := cp + Vector3(r.randf_range(-0.75, 0.75) * rr.x, r.randf_range(-0.3, 0.3) * rr.y, r.randf_range(-0.75, 0.75) * rr.z)
			if Vector2(p.x, p.z).distance_to(BELL_XZ) < 16.0 or not cave.is_open(p, 2.0):
				continue
			var down := cave.trace(p, Vector3.DOWN, 20.0)
			var up := cave.trace(p, Vector3.UP, 20.0)
			if down >= 20.0:
				continue
			var floor_p := p + Vector3.DOWN * down
			var fy := floor_p.y + clampf(r.randf_range(2.2, 5.0), 1.6, down + up - 1.6)
			var ball := Vector3(p.x, fy, p.z)
			if not cave.is_open(ball, 1.8) or decor._blocks_route(ball, 1.7, ball.y - 1.0, ball.y + 1.0):
				continue
			var near := false
			for m in mines:
				if (m as SeaMine).center.distance_to(ball) < 25.0:
					near = true
			for a in anglers:
				if (a as Angler).lure_pos().distance_to(ball) < 6.0:
					near = true
			if near:
				continue
			var mine := SeaMine.new()
			creatures_root.add_child(mine)
			mine.setup(world, self, floor_p, fy, r.randi())
			mines.append(mine)
			break


func end_dive() -> void:
	super.end_dive()
	olms.clear()
	anglers.clear()
	traps.clear()


func _spawn_monsters() -> void:
	# Olms, each with its own sector of the cave around the hole.
	var ang := _layout.randf() * TAU
	var n_olms := Balance.OLM_COUNT + (1 if GameState.crew_size() >= Balance.COOP_MONSTERS_AT else 0)
	for i in n_olms:
		var o := Olm.new()
		creatures_root.add_child(o)
		var a := ang + TAU * float(i) / float(n_olms)
		var dir := Vector2(cos(a), sin(a))
		o.setup(world, self, cave, dir, i)
		olms.append(o)
	# Anglers in quiet side rooms, more of them deeper.
	for spot in decor.angler_spots:
		var a := Angler.new()
		creatures_root.add_child(a)
		a.setup(world, self, spot[0], spot[1])
		anglers.append(a)
	# Falling stalactites.
	for t in decor.trap_spots:
		var fs := FallingStalactite.new()
		creatures_root.add_child(fs)
		fs.setup(world, self, t[0], t[1])
		traps.append(fs)


func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	var p := world.player
	# Collapses (host): anyone down in the cave can bring a passage down.
	if Net.is_host():
		var anyone := false
		for pl in (world.coop.all_players() if world.coop != null else [p]):
			var q := pl as Player
			if not q.dead and (q.head_under or q.in_air_pocket):
				anyone = true
		if anyone:
			_dive_t += delta
			_collapse_cd = maxf(_collapse_cd - delta, 0.0)
			_region_t -= delta
			if _region_t <= 0.0:
				_region_t = 0.2
				for pl2 in (world.coop.all_players() if world.coop != null else [p]):
					var q2 := pl2 as Player
					if not q2.dead and (q2.head_under or q2.in_air_pocket):
						_update_region(q2)
	if not p.head_under and not p.in_air_pocket:
		return
	# Ambience: drips, distant rumbles (around you, on your own machine).
	_drip_t -= delta
	if _drip_t <= 0.0:
		_drip_t = _layout.randf_range(1.5, 5.0)
		var dp := p.global_position + Vector3(_layout.randf_range(-12, 12), _layout.randf_range(-2, 6), _layout.randf_range(-12, 12))
		Sfx.play_at("drip", self, dp, -6.0, _layout.randf_range(0.8, 1.3), 30.0)
	_rumble_t -= delta
	if _rumble_t <= 0.0:
		_rumble_t = _layout.randf_range(25.0, 60.0)
		Sfx.play_at("cave_rumble", self, p.global_position + Vector3(_layout.randf_range(-40, 40), -10, _layout.randf_range(-40, 40)), -2.0, _layout.randf_range(0.7, 1.0), 90.0)


# ------------------------------------------------------------------ collapses

## Track which chamber/passage you're in; passages can come down behind you as you leave them, or
## ahead of you as you approach. Only ever a passage whose loss leaves every chamber reachable.
var _regions: Dictionary = {}     # peer -> [this region, previous region]


func _update_region(p: Player) -> void:
	var pos := p.global_position + Vector3(0, 0.8, 0)
	var ch := cave.chamber_at(pos)
	var pa: Array = cave.passage_at(pos) if ch == -1 else [-1, 0.0]
	var reg: Array = _regions.get(p.peer_id, [[-1, -1], [-1, -1]])
	reg[1] = reg[0]
	reg[0] = [ch, pa[0]]
	_regions[p.peer_id] = reg
	_prev_region = reg[1]
	_region = reg[0]
	if not _pending_collapse.is_empty():
		var pc: Dictionary = _pending_collapse
		var spot0: Dictionary = pc["spot"]
		var at: Vector3 = spot0["center"]
		# Never on top of anyone: wait until every diver is clear of where the plug will be.
		var clear := true
		for pl in (world.coop.all_players() if world.coop != null else [p]):
			var q := pl as Player
			if not q.dead and at.distance_to(q.global_position + Vector3(0, 0.8, 0)) <= float(spot0["r"]) + 2.5:
				clear = false
		if clear:
			_collapse(pc["passage"], pc["t"], pc["ahead"], spot0)
			_pending_collapse = {}
		return
	if _collapses >= Balance.COLLAPSE_MAX or _collapse_cd > 0.0 or not Dev.monsters:
		return
	# Left a passage into a chamber: maybe it comes down behind you.
	if _prev_region[1] != -1 and ch != -1:
		var pi: int = _prev_region[1]
		var ps: Dictionary = cave.passages[pi]
		if (ps["a"] == ch or ps["b"] == ch) and _layout.randf() < Balance.COLLAPSE_BEHIND_CHANCE:
			var t := 0.2 if ps["a"] == ch else 0.8
			_try_collapse(pi, t, false)
		return
	# Approaching a passage mouth from a chamber: maybe it comes down in front of you.
	if ch != -1 and p.velocity.length() > 1.0:
		for e in cave.adj[ch]:
			var pi2: int = e[1]
			var ps2: Dictionary = cave.passages[pi2]
			if ps2["collapsed"]:
				continue
			var t2 := 0.15 if ps2["a"] == ch else 0.85
			var mouth := cave.passage_point(pi2, t2)
			var to := mouth - pos
			if to.length() < 9.0 and to.length() > 4.5 and to.normalized().dot(p.velocity.normalized()) > 0.6:
				if _layout.randf() < Balance.COLLAPSE_AHEAD_CHANCE:
					_try_collapse(pi2, t2, true)
				break


func _try_collapse(pi: int, t: float, ahead: bool) -> bool:
	var ps: Dictionary = cave.passages[pi]
	if ps["collapsed"] or float(ps["len"]) < 6.0 or ps["kind"] == "shaft":
		return false
	if not cave.connected_without(pi):
		return false
	var spot := cave.plug_spot(pi, t)
	if spot.is_empty():
		return false
	_collapse_cd = Balance.COLLAPSE_COOLDOWN
	_pending_collapse = {"passage": pi, "t": t, "ahead": ahead, "spot": spot}
	return true


## Bring passage `pi` down: rocks fall, then the passage is filled with solid rock for good (a
## thick plug whose rim is buried in the walls all round, so there's no squeezing past it).
func _collapse(pi: int, t: float, ahead: bool, spot: Dictionary = {}) -> bool:
	if spot.is_empty():
		spot = cave.plug_spot(pi, t)
	if spot.is_empty():
		return false
	var ps: Dictionary = cave.passages[pi]
	ps["collapsed"] = true
	_collapses += 1
	var at: Vector3 = spot["center"]
	var sd := _layout.randi()
	if world.coop != null:
		world.coop.location_event("collapse", [pi, t, ahead, spot, sd])
	var r: Rubble = Rubble.new()
	rubble_root.add_child(r)
	r.build(self, cave, pi, spot, sd)
	world.noise_event(at, 40.0)
	var p := world.player
	var near := at.distance_to(p.global_position) < 18.0
	if near:
		p.add_trauma(0.9 if ahead else 0.6)
		GameState.toast("Rocks come down in front of you!" if ahead else "The passage behind you just collapsed.", 3.5)
	for o in olms:
		if is_instance_valid(o):
			(o as Olm).passage_closed(pi)
	return true


## Dev: bring down the nearest passage that can safely go.
func dev_collapse_near() -> void:
	var pos := world.player.global_position
	var best := -1
	var bd := INF
	for pi in cave.passages.size():
		var ps: Dictionary = cave.passages[pi]
		if ps["collapsed"]:
			continue
		var d := cave.passage_point(pi, 0.5).distance_to(pos)
		if d < bd and float(ps["len"]) >= 6.0 and ps["kind"] != "shaft" and cave.connected_without(pi) and not cave.plug_spot(pi, 0.5).is_empty():
			bd = d
			best = pi
	if best == -1:
		GameState.toast("Nothing nearby can collapse safely.", 2.0)
		return
	_collapse(best, 0.5, true)


# ------------------------------------------------------------------ scrap

## Scrap rests on chamber floors: deeper and further in = more of it and better.
func reroll_scrap() -> void:
	clear_items()
	rng.seed = GameState.rng.randi()
	var count := rng.randi_range(Balance.CAVE_SCRAP_MIN, Balance.CAVE_SCRAP_MAX)
	count = roundi(Balance.crew_scale(float(count), Balance.COOP_SCRAP_PER_EXTRA, GameState.crew_size()))
	var weights: Array = []
	var total := 0.0
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		var w := 1.0 + float(c["depth"]) * 0.35 + maxf(-(c["pos"] as Vector3).y - 50.0, 0.0) * 0.04
		if c["kind"] == "entrance":
			w = 0.15
		if (cave.adj[i] as Array).size() == 1:
			w *= 1.6          # dead ends hide things
		weights.append(w)
		total += w
	var placed := 0
	var spots: Array = decor.skeleton_spots.duplicate()
	for attempt in count * 6:
		if placed >= count:
			break
		var pos := Vector3.INF
		if not spots.is_empty() and rng.randf() < 0.35:
			pos = (spots.pop_back() as Vector3) + Vector3(rng.randf_range(-1.2, 1.2), 0.6, rng.randf_range(-1.2, 1.2))
		else:
			var pick := rng.randf() * total
			var ci := 0
			for j in weights.size():
				pick -= float(weights[j])
				if pick <= 0.0:
					ci = j
					break
			var c: Dictionary = cave.chambers[ci]
			var cp: Vector3 = c["pos"]
			var r: Vector3 = c["r"]
			var probe := cp + Vector3(rng.randf_range(-0.6, 0.6) * r.x, 0.5, rng.randf_range(-0.6, 0.6) * r.z)
			if not cave.is_open(probe, 0.6):
				continue
			var down := cave.trace(probe, Vector3.DOWN, r.y * 2.0 + 4.0)
			pos = probe + Vector3.DOWN * down + Vector3.UP * 0.5
		if pos == Vector3.INF or not cave.is_open(pos, 0.35) or air_pocket_at(pos) != -1:
			continue
		var it := ItemDB.create_item(ItemDB.pick_from_pool("cave", rng), rng)
		it.position = pos
		it.rotation = Vector3(0, rng.randf() * TAU, 0)
		items_root.add_child(it)
		placed += 1


# ------------------------------------------------------------------ zones

func zone_at(p: Vector3) -> String:
	if p.y > Cave.SEABED_Y + 1.0:
		return "The Blue Hole"
	var ch := cave.chamber_at(p + Vector3(0, 0.8, 0))
	if ch != -1:
		var nm: String = cave.chambers[ch]["name"]
		return nm
	var pa: Array = cave.passage_at(p + Vector3(0, 0.8, 0))
	if pa[0] != -1:
		match str(cave.passages[pa[0]]["kind"]):
			"squeeze":
				return "A Squeeze"
			"low":
				return "A Low Crawl"
			"rift":
				return "A Rift"
			"chimney":
				return "A Chimney"
			"shaft":
				return "The Great Shaft"
	return ""


func dev_zones() -> Dictionary:
	var z := {"The Blue Hole": Vector3(BELL_XZ.x + 6.0, Cave.SEABED_Y + 3.0, BELL_XZ.y + 6.0)}
	var seen := {}
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		var nm: String = c["name"]
		if seen.has(nm):
			continue
		seen[nm] = true
		z[nm] = _floor_spot(i)
	var deepest := 0
	for i in cave.chambers.size():
		if (cave.chambers[i]["pos"] as Vector3).y < (cave.chambers[deepest]["pos"] as Vector3).y:
			deepest = i
	z["Deepest chamber"] = _floor_spot(deepest)
	var far := 0
	for i in cave.chambers.size():
		if cave.chambers[i]["depth"] > cave.chambers[far]["depth"]:
			far = i
	z["Furthest in (by passages)"] = _floor_spot(far)
	for i in air_pockets.size():
		z["Air bell %d" % (i + 1)] = _floor_spot(air_pockets[i]["chamber"])
	for pi in cave.passages.size():
		if cave.passages[pi]["kind"] == "squeeze":
			z["A squeeze"] = cave.passage_point(pi, 0.5) - Vector3(0, 0.8, 0)
			break
	for i in mini(anglers.size(), 4):
		if is_instance_valid(anglers[i]):
			z["Angler %d (lure)" % (i + 1)] = (anglers[i] as Angler).lure_pos() + (anglers[i] as Angler).facing() * 6.0 - Vector3(0, 0.8, 0)
	for i in olms.size():
		if is_instance_valid(olms[i]):
			z["Near olm %d" % (i + 1)] = (olms[i] as Olm).global_position + Vector3(0, -0.5, 0)
	return z


## A spot on the floor of a chamber (for teleports).
func _floor_spot(ci: int) -> Vector3:
	var c: Dictionary = cave.chambers[ci]
	var cp: Vector3 = c["pos"]
	var probe := cp
	if not cave.is_open(probe, 0.8):
		probe = Vector3(cp.x, float(c["floor"]) + 1.5, cp.z)
	var down := cave.trace(probe, Vector3.DOWN, 20.0)
	return probe + Vector3.DOWN * down + Vector3.UP * 0.3
