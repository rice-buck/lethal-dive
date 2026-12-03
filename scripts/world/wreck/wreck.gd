class_name Wreck
extends Node3D
## A sunken ocean liner, generated from a seed (new layout every visit). Titanic-scale: a 192 m
## parallel hull plus raked bow and rounded stern (~225 m overall), 26 m beam, five decks inside the
## hull (F to B) and a two-level superstructure (A Deck and the Boat Deck house) on top.
##
## Everything is DATA: a list of ROOMS (boxes) and PORTALS (doors, hatches, breaches, windows).
## Every room grows its own walls/floor/ceiling with holes cut where its portals are, which gives
##   - the mesh (per watertight compartment, so far parts are culled),
##   - the collision,
##   - the zone names shown on screen,
##   - the navigation graph the haunted divers walk (they only move along it, so they never leave).
## Local space: X along the ship (bow at -X), Y up from the keel, Z across (starboard +Z, the side
## that faces the bell).
##
## Layout, bow to stern, one watertight compartment (15-20 m) at a time:
##   lower decks:  Forepeak Stores | Cargo Holds | Boiler Rooms | Engine Room | Cargo Holds | Aft Stores
##                 (each one big multi-deck room, watertight doors between them at floor level)
##   cabin decks above them: two side corridors, outboard cabins, and in the middle either inboard
##                 cabins or a public room (dining saloon, library, swimming bath...), plus a stairwell
##                 (or a cargo hatch trunk over the holds) stacked through every deck with hatches.
##   superstructure: Grand Staircase atrium (glass dome), lounges, smoking room, café, suites; above it
##                 the Boat Deck house: bridge, wheelhouse, officers' quarters, wireless room, gymnasium.
##   ways in: hull breaches and open gangway doors (mostly on the bell side), cargo hatch trunks and
##                 deck hatches, promenade doors and broken windows, the Grand Staircase dome.

const HB := 13.0                 # half beam
const DH := 3.2                  # deck height
const MAIN_DECK := 16.0          # top of the hull (5 decks)
const X0 := -96.0                # parallel hull: bow end
const X1 := 96.0                 # ... stern end
const BOW_TIP := -122.0
const STERN_TIP := 108.0
const S1_HB := 10.0              # A Deck house half-width (promenade outside it)
const S2_HB := 7.0               # Boat Deck house half-width
const S1_TOP := MAIN_DECK + DH
const S2_TOP := S1_TOP + DH
const WALL := 0.22
const DECKS := ["F Deck", "E Deck", "D Deck", "C Deck", "B Deck", "A Deck", "Boat Deck"]
# Old names still used by a few callers.
const DECK_Y := MAIN_DECK
const HALF_BEAM := HB

const NAMES := ["OCEANIA", "AUGUSTA", "VALENTIA", "CORINTHIA", "MAJESTIC", "BRITANNIA", "AURELIA",
	"CELESTIA", "ADRIATIC", "MERIDIAN", "ARCADIA", "LUSITANIA", "PERSEPHONE", "MARGARET HALE"]
const PORTS := ["LIVERPOOL", "SOUTHAMPTON", "BELFAST", "GLASGOW", "NEW YORK"]

var site: Node3D
var ship_name := ""
var home_port := ""
var rooms: Array = []          # {name, zone, kind, box: AABB, comp, deck, solids: Array[AABB]}
var portals: Array = []        # {a, b (-1 = outside), axis, at, min: Vector2, max: Vector2, kind}
var room_portals: Array = []   # per room: indices into portals
var comps: Array = []          # {x0, x1, kind, top (deck index above the big room), rooms: []}
var comp_edges: Array = []     # x of every bulkhead
var nav_pos: Array = []
var nav_room: Array = []
var nav_edges: Array = []
var room_nodes: Array = []     # per room: its nav nodes
var lookout_nodes: Array = []
var nav_dead := {}              # nodes cut off from the main graph (never used)
var lights: Array = []
var deckhouse := Vector2.ZERO  # x range of A Deck house
var deckhouse2 := Vector2.ZERO # x range of the Boat Deck house
var atrium := -1
var funnel_x: Array = []
var entrances: Array = []      # local points just outside ways in (for tests / dev teleports)

var _rng := RandomNumberGenerator.new()
var _paint: Array = []         # MeshKit per compartment (structure)
var _props: Array = []         # MeshKit per compartment (furniture)
var _deco: MeshKit             # outside dressing (one chunk)
var _bodies: Array = []
var _deco_body: StaticBody3D
var _corridors := {}           # "comp:deck:side" -> room
var _stairs := {}              # "comp:deck" -> room (stairwell or trunk)
var _cabin_no := {}            # deck -> running number
var _big_room: Array = []      # comp -> its big lower room


func build(s: Node3D, seed_value: int) -> void:
	site = s
	name = "Wreck"
	_rng.seed = seed_value
	ship_name = NAMES[_rng.randi() % NAMES.size()]
	home_port = PORTS[_rng.randi() % PORTS.size()]
	_gen_compartments()
	for i in comps.size():
		_paint.append(MeshKit.new())
		_props.append(MeshKit.new())
		var b := StaticBody3D.new()
		b.name = "Hull_%d" % i
		b.collision_layer = Layers.WORLD
		b.collision_mask = 0
		add_child(b)
		_bodies.append(b)
	_deco = MeshKit.new()
	_deco_body = StaticBody3D.new()
	_deco_body.name = "Deck_Gear"
	_deco_body.collision_layer = Layers.WORLD
	_deco_body.collision_mask = 0
	add_child(_deco_body)
	_gen_lower_decks()
	_gen_superstructure()
	_gen_cabin_decks()
	_link_corridors()
	_link_vertical()
	_gen_openings()
	for i in rooms.size():
		_build_room(i)
	for i in rooms.size():
		rooms[i]["clear"] = _door_zones(i)
	for i in rooms.size():
		_furnish(i)
	_build_hull_dressing()
	_build_name()
	_build_lights()
	_build_nav()
	_commit_meshes()


# ================================================================== layout

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := _rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


func _comp_at(x: float) -> int:
	for i in comps.size():
		if x < float(comps[i]["x1"]) + 0.001:
			return maxi(i, 0)
	return comps.size() - 1


func _room(nm: String, zone: String, kind: String, from: Vector3, to: Vector3, deck: int) -> int:
	var box := AABB(from, to - from)
	var ci := _comp_at(box.get_center().x)
	rooms.append({"name": nm, "zone": zone, "kind": kind, "box": box, "comp": ci, "deck": deck, "solids": []})
	room_portals.append([])
	var idx := rooms.size() - 1
	for i in comps.size():
		if box.position.x < float(comps[i]["x1"]) - 0.01 and box.end.x > float(comps[i]["x0"]) + 0.01:
			(comps[i]["rooms"] as Array).append(idx)
	return idx


## Opening on the plane axis=at between rooms a and b (b = -1: to the outside). u,v are the other two
## axes in order (x: (z,y)   y: (x,z)   z: (x,y)).
func _portal(a: int, b: int, axis: int, at: float, umin: float, umax: float, vmin: float, vmax: float, kind := "door") -> int:
	portals.append({"a": a, "b": b, "axis": axis, "at": at, "min": Vector2(umin, vmin), "max": Vector2(umax, vmax), "kind": kind})
	var pi := portals.size() - 1
	(room_portals[a] as Array).append(pi)
	if b >= 0:
		(room_portals[b] as Array).append(pi)
	return pi


func _gen_compartments() -> void:
	var xs: Array = [X0]
	var x := X0
	while true:
		var l := _rng.randf_range(15.0, 20.0)
		if X1 - (x + l) < 11.0:
			xs.append(X1)
			break
		x += l
		xs.append(x)
	var n := xs.size() - 1
	var kinds: Array = []
	kinds.resize(n)
	kinds[0] = "forepeak"
	kinds[n - 1] = "aft"
	var m := n - 2
	var h1 := 2 if m >= 8 and _rng.randf() < 0.6 else 1
	var h2 := 2 if m >= 9 and _rng.randf() < 0.6 else 1
	var bo := maxi(m - h1 - h2 - 1, 2)
	while h1 + h2 + bo + 1 > m:
		if h2 > 1:
			h2 -= 1
		elif h1 > 1:
			h1 -= 1
		else:
			bo -= 1
	var k := 1
	for i in h1:
		kinds[k] = "cargo"
		k += 1
	for i in bo:
		kinds[k] = "boiler"
		k += 1
	kinds[k] = "engine"
	k += 1
	while k < n - 1:
		kinds[k] = "cargo"
		k += 1
	for i in n:
		var top := 2
		match kinds[i]:
			"cargo", "boiler":
				top = 3
			"engine":
				top = 4
		comps.append({"x0": float(xs[i]), "x1": float(xs[i + 1]), "kind": kinds[i], "top": top, "rooms": []})
		comp_edges.append(float(xs[i]))
	comp_edges.append(X1)
	# Superstructure over the boiler rooms and engine room (and a little past).
	var first_boiler := kinds.find("boiler")
	var eng := kinds.find("engine")
	deckhouse = Vector2(float(xs[first_boiler]) + _rng.randf_range(0.0, 4.0), minf(float(xs[eng + 1]) + _rng.randf_range(8.0, 18.0), X1 - 18.0))
	deckhouse2 = Vector2(deckhouse.x, minf(deckhouse.x + _rng.randf_range(44.0, 62.0), deckhouse.y - 10.0))


func _gen_lower_decks() -> void:
	var hold_no := 0
	var boiler_no := 0
	for ci in comps.size():
		var c: Dictionary = comps[ci]
		var x0: float = c["x0"]
		var x1: float = c["x1"]
		var top_y := float(c["top"]) * DH
		var nm := ""
		var zone := ""
		var y0 := 0.0
		match c["kind"]:
			"forepeak":
				nm = "Forepeak Stores"
			"cargo":
				hold_no += 1
				nm = "Cargo Hold %d" % hold_no
			"boiler":
				boiler_no += 1
				nm = "Boiler Room %d" % boiler_no
			"engine":
				nm = "Engine Room"
			"aft":
				nm = "Steering Gear & Stores"
		zone = nm
		var r := _room(nm, zone, str(c["kind"]), Vector3(x0, y0, -HB), Vector3(x1, top_y, HB), 0)
		_big_room.append(r)
	# Watertight doors at floor level along the whole lower ship (the firemen's passage).
	for ci in comps.size() - 1:
		var zc := _rng.randf_range(-3.0, 3.0)
		_portal(_big_room[ci], _big_room[ci + 1], 0, float(comps[ci]["x1"]), zc - 0.9, zc + 0.9, 0.0, 2.4, "watertight door")


func _gen_cabin_decks() -> void:
	for ci in comps.size():
		var c: Dictionary = comps[ci]
		var x0: float = c["x0"]
		var x1: float = c["x1"]
		var trunk: bool = c["kind"] == "cargo"
		var sw := 6.0 if trunk else 3.4
		var sx := _rng.randf_range(x0 + 3.2, x1 - 3.2 - sw)
		if trunk:
			sx = (x0 + x1) * 0.5 - sw * 0.5 + _rng.randf_range(-2.0, 2.0)
		c["slot"] = Vector2(sx, sx + sw)
		for d in range(int(c["top"]), 5):
			_gen_cabin_deck(ci, d, sx, sw, trunk)


func _deck_style(ci: int, d: int) -> String:
	var k: String = comps[ci]["kind"]
	if k == "forepeak":
		return "crew"
	if k == "aft" or (k == "cargo" and d <= 3 and ci > comps.size() / 2):
		return "third"
	if d == 4:
		return "first"
	return "second"


func _cabin_name(d: int, style: String) -> String:
	var no: int = _cabin_no.get(d, 0) + 1
	_cabin_no[d] = no
	var letter := str(DECKS[d]).substr(0, 1)
	match style:
		"crew":
			return "Crew Quarters"
		"third":
			return "Third Class Cabin %s-%d" % [letter, no]
	return "Cabin %s-%d" % [letter, no]


func _gen_cabin_deck(ci: int, d: int, sx: float, sw: float, trunk: bool) -> void:
	var c: Dictionary = comps[ci]
	var x0: float = c["x0"]
	var x1: float = c["x1"]
	var y0 := float(d) * DH
	var y1 := y0 + DH
	var deck: String = DECKS[d]
	var style := _deck_style(ci, d)
	var corr := {}
	for side in [-1.0, 1.0]:
		var z0 := 6.0 if side > 0.0 else -8.0
		var r := _room("%s Corridor" % deck, deck, "corridor", Vector3(x0, y0, z0), Vector3(x1, y1, z0 + 2.0), d)
		corr[side] = r
		_corridors["%d:%d:%d" % [ci, d, int(side)]] = r
	# Outboard cabins (one porthole each, door to the corridor).
	for side in [-1.0, 1.0]:
		var z0b := 8.0 if side > 0.0 else -HB
		var z1b := HB if side > 0.0 else -8.0
		var x := x0
		while x < x1 - 0.01:
			var w := _rng.randf_range(3.2, 4.6)
			if x1 - (x + w) < 3.0:
				w = x1 - x
			var kind := "cabin"
			var nm := _cabin_name(d, style)
			var roll := _rng.randf()
			if roll < 0.06:
				kind = "bath"
				nm = "Bathroom"
			elif roll < 0.11:
				kind = "store"
				nm = "Linen Room"
			elif style == "first" and roll < 0.2 and w > 4.0:
				kind = "suite"
				nm = "Parlour Suite"
			var r := _room(nm, deck, kind, Vector3(x, y0, z0b), Vector3(x + w, y1, z1b), d)
			var dx := _rng.randf_range(x + 0.35, x + w - 1.45)
			_portal(r, corr[side], 2, 8.0 * side, dx, dx + 1.1, y0, y0 + 2.2)
			x += w
	# Middle block: stairwell / hatch trunk slot + cabins or a public room either side of it.
	var slot_kind := "trunk" if trunk else "stair"
	var slot_name := "Cargo Hatch Trunk" if trunk else "%s Stairwell" % deck
	var sr := _room(slot_name, deck, slot_kind, Vector3(sx, y0, -6.0), Vector3(sx + sw, y1, 6.0), d)
	_stairs["%d:%d" % [ci, d]] = sr
	for side in [-1.0, 1.0]:
		var cz := 6.0 * float(side)
		var mx := sx + sw * 0.5
		_portal(sr, corr[side], 2, cz, mx - 0.8, mx + 0.8, y0, y0 + 2.3)
	for region in [Vector2(x0, sx), Vector2(sx + sw, x1)]:
		var r0: float = region.x
		var r1: float = region.y
		if r1 - r0 < 0.5:
			continue
		var public := not trunk and r1 - r0 > 7.0 and _rng.randf() < 0.4
		if public:
			var pk := _public_room(d, style)
			var pr := _room(pk[0], pk[0], pk[1], Vector3(r0, y0, -6.0), Vector3(r1, y1, 6.0), d)
			for side2 in [-1.0, 1.0]:
				for j in 2:
					var px := lerpf(r0 + 1.0, r1 - 2.4, 0.2 + 0.6 * float(j))
					_portal(pr, corr[side2], 2, 6.0 * side2, px, px + 1.4, y0, y0 + 2.3)
			var bx := sx if r1 <= sx + 0.01 else sx + sw
			_portal(pr, sr, 0, bx, -0.8, 0.8, y0, y0 + 2.3)
		else:
			for side3 in [-1.0, 1.0]:
				var z0c := 0.0 if side3 > 0.0 else -6.0
				var x2 := r0
				while x2 < r1 - 0.01:
					var w2 := _rng.randf_range(3.0, 4.4)
					if r1 - (x2 + w2) < 2.8:
						w2 = r1 - x2
					var kind2 := "cabin" if _rng.randf() > 0.12 else "store"
					var nm2 := _cabin_name(d, style) if kind2 == "cabin" else "Storeroom"
					var r2 := _room(nm2, deck, kind2, Vector3(x2, y0, z0c), Vector3(x2 + w2, y1, z0c + 6.0), d)
					var dx2 := _rng.randf_range(x2 + 0.3, x2 + w2 - 1.4)
					_portal(r2, corr[side3], 2, 6.0 * side3, dx2, dx2 + 1.1, y0, y0 + 2.2)
					x2 += w2


func _public_room(d: int, style: String) -> Array:
	var opts: Array
	if style == "first":
		opts = [["First Class Dining Saloon", "dining"], ["Reception Room", "lounge"], ["Turkish Bath", "bath_hall"],
			["Swimming Bath", "pool"], ["À la Carte Restaurant", "dining"], ["Squash Court", "court"], ["Barber Shop", "shop"]]
	elif style == "second":
		opts = [["Second Class Dining Saloon", "dining"], ["Library", "library"], ["Galley", "galley"], ["Pantry", "store"],
			["Hospital", "hospital"], ["Post Office", "mail"], ["Smoking Room", "lounge"]]
	else:
		opts = [["Third Class Dining Saloon", "dining"], ["General Room", "lounge"], ["Galley", "galley"], ["Mail Room", "mail"],
			["Crew Mess", "dining"], ["Storeroom", "store"]]
	var o: Array = opts[_rng.randi() % opts.size()]
	return o


func _gen_superstructure() -> void:
	var y0 := MAIN_DECK
	var y1 := S1_TOP
	# A Deck house.
	var x := deckhouse.x
	var a_rooms: Array = []
	# Grand Staircase: a two-level atrium with a glass dome, near the front of the house.
	var ax0 := x + _rng.randf_range(10.0, 18.0)
	var seq: Array = []
	seq.append([x, ax0])
	seq.append([ax0, ax0 + 10.0])     # atrium
	var xx := ax0 + 10.0
	while xx < deckhouse.y - 0.01:
		var l := _rng.randf_range(9.0, 14.0)
		if deckhouse.y - (xx + l) < 7.0:
			l = deckhouse.y - xx
		seq.append([xx, xx + l])
		xx += l
	var pub := [["First Class Lounge", "lounge"], ["Reading and Writing Room", "library"], ["Smoking Room", "lounge"],
		["Verandah Café", "cafe"], ["Card Room", "lounge"], ["Restaurant Reception", "dining"], ["Palm Court", "cafe"]]
	_shuffle(pub)
	var pi := 0
	for i in seq.size():
		var s: Array = seq[i]
		var sx0: float = s[0]
		var sx1: float = s[1]
		var r := -1
		if i == 1:
			r = _room("Grand Staircase", "Grand Staircase", "atrium", Vector3(sx0, y0, -S1_HB), Vector3(sx1, S2_TOP, S1_HB), 5)
			atrium = r
		elif _rng.randf() < 0.3 and i > 1:
			r = _room("Parlour Suites", "A Deck", "suite_hall", Vector3(sx0, y0, -S1_HB), Vector3(sx1, y1, S1_HB), 5)
		else:
			var p: Array = pub[pi % pub.size()]
			pi += 1
			r = _room(p[0], p[0], p[1], Vector3(sx0, y0, -S1_HB), Vector3(sx1, y1, S1_HB), 5)
		a_rooms.append(r)
		# Doors out to the promenade, and broken windows.
		for side in [-1.0, 1.0]:
			var dx := _rng.randf_range(sx0 + 1.0, sx1 - 2.6)
			_portal(r, -1, 2, S1_HB * side, dx, dx + 1.4, y0, y0 + 2.3, "promenade door")
			if sx1 - sx0 > 7.0 and _rng.randf() < 0.55:
				var wx := _rng.randf_range(sx0 + 0.8, sx1 - 2.2)
				if absf(wx - dx) > 2.0:
					_portal(r, -1, 2, S1_HB * side, wx, wx + 1.4, y0 + 1.0, y0 + 2.4, "broken window")
	for i in a_rooms.size() - 1:
		var bx: float = seq[i][1]
		var zc := _rng.randf_range(-4.0, 4.0)
		_portal(a_rooms[i], a_rooms[i + 1], 0, bx, zc - 0.8, zc + 0.8, y0, y0 + 2.3)
	# Front and back walls of the house open onto the deck.
	_portal(a_rooms[0], -1, 0, deckhouse.x, -0.8, 0.8, y0, y0 + 2.3, "door")
	_portal(a_rooms[a_rooms.size() - 1], -1, 0, deckhouse.y, -0.8, 0.8, y0, y0 + 2.3, "door")
	# Glass dome over the Grand Staircase.
	var ab: AABB = rooms[atrium]["box"]
	_portal(atrium, -1, 1, S2_TOP, ab.get_center().x - 2.6, ab.get_center().x + 2.6, -2.6, 2.6, "glass dome")
	# Boat Deck house (around the top of the atrium).
	var b_rooms: Array = []
	var bseq: Array = [["The Bridge", "bridge", 6.0], ["Wheelhouse", "bridge", 4.0], ["Chart Room", "officers", 4.0],
		["Officers' Quarters", "officers", 0.0], ["Captain's Quarters", "suite", 5.0], ["Wireless Room", "wireless", 4.0],
		["Officers' Quarters", "officers", 0.0], ["Gymnasium", "gym", 8.0]]
	# Lay the house out as spans either side of the atrium, with no gaps.
	var spans: Array = [Vector2(deckhouse2.x, ab.position.x), Vector2(ab.end.x, deckhouse2.y)]
	var bi := 0
	var prev_room := -1
	var prev_end := -1e9
	for sp in spans:
		var x0s: float = sp.x
		var x1s: float = sp.y
		var bx2 := x0s
		while x1s - bx2 > 0.01:
			var e: Array = bseq[mini(bi, bseq.size() - 1)]
			bi += 1
			var l2: float = e[2] if float(e[2]) > 0.0 else _rng.randf_range(5.0, 8.0)
			if x1s - (bx2 + l2) < 3.0:
				l2 = x1s - bx2
			var br := _room(e[0], e[0] if e[1] != "officers" else "Boat Deck", e[1], Vector3(bx2, S1_TOP, -S2_HB), Vector3(bx2 + l2, S2_TOP, S2_HB), 6)
			b_rooms.append(br)
			for side in [-1.0, 1.0]:
				var dx2 := _rng.randf_range(bx2 + 0.6, bx2 + l2 - 1.8)
				_portal(br, -1, 2, S2_HB * side, dx2, dx2 + 1.2, S1_TOP, S1_TOP + 2.2, "door")
			if prev_room != -1 and absf(prev_end - bx2) < 0.01:
				_portal(prev_room, br, 0, bx2, -0.7, 0.7, S1_TOP, S1_TOP + 2.2)
			elif absf(bx2 - ab.end.x) < 0.01:
				_portal(br, atrium, 0, bx2, -0.7, 0.7, S1_TOP, S1_TOP + 2.2)
			prev_room = br
			prev_end = bx2 + l2
			bx2 += l2
		if absf(x1s - ab.position.x) < 0.01 and prev_room != -1:
			_portal(prev_room, atrium, 0, x1s, -0.7, 0.7, S1_TOP, S1_TOP + 2.2)
		prev_room = -1
	# Bridge: blown-out front windows.
	if not b_rooms.is_empty():
		var bridge: int = b_rooms[0]
		var bb: AABB = rooms[bridge]["box"]
		for wz in [-5.0, -1.5, 2.0]:
			_portal(bridge, -1, 0, bb.position.x, float(wz), float(wz) + 2.6, S1_TOP + 1.0, S1_TOP + 2.6, "window")


func _link_corridors() -> void:
	for ci in comps.size() - 1:
		var bx: float = comps[ci]["x1"]
		for d in 5:
			for side in [-1, 1]:
				var a = _corridors.get("%d:%d:%d" % [ci, d, side])
				var b = _corridors.get("%d:%d:%d" % [ci + 1, d, side])
				if a != null and b != null:
					var z0 := 6.25 if side > 0 else -7.75
					_portal(a, b, 0, bx, z0, z0 + 1.5, float(d) * DH, float(d) * DH + 2.3, "door")


## Stairwells/trunks stacked through the decks with hatches; the lowest opens into the big room below,
## the top one onto the open deck or into the A Deck room above it.
func _link_vertical() -> void:
	for ci in comps.size():
		var c: Dictionary = comps[ci]
		var slot: Vector2 = c["slot"]
		var trunk: bool = c["kind"] == "cargo"
		var hx0 := slot.x + 0.6
		var hx1 := slot.y - 0.6
		var hz := 3.6 if trunk else 1.6
		var top := int(c["top"])
		var kind := "cargo hatch" if trunk else "hatch"
		_portal(_stairs["%d:%d" % [ci, top]], _big_room[ci], 1, float(top) * DH, hx0, hx1, -hz, hz, kind)
		for d in range(top, 4):
			_portal(_stairs["%d:%d" % [ci, d]], _stairs["%d:%d" % [ci, d + 1]], 1, float(d + 1) * DH, hx0, hx1, -hz, hz, kind)
		var up := room_at_local(Vector3((hx0 + hx1) * 0.5, MAIN_DECK + 0.5, 0.0))
		var st: int = _stairs["%d:%d" % [ci, 4]]
		if up == -1:
			_portal(st, -1, 1, MAIN_DECK, hx0, hx1, -hz, hz, kind)
			entrances.append(Vector3((hx0 + hx1) * 0.5, MAIN_DECK + 2.0, 0.0))
		else:
			var ub: AABB = rooms[up]["box"]
			var ux0 := maxf(hx0, ub.position.x + 0.3)
			var ux1 := minf(hx1, ub.end.x - 0.3)
			if ux1 - ux0 > 1.3:
				_portal(st, up, 1, MAIN_DECK, ux0, ux1, -minf(hz, 1.6), minf(hz, 1.6), "hatch")
	# The Grand Staircase continues down into whatever is below it.
	if atrium != -1:
		var ab: AABB = rooms[atrium]["box"]
		var cx := ab.get_center().x
		var below := room_at_local(Vector3(cx, MAIN_DECK - 0.5, 0.0))
		if below != -1:
			var bb: AABB = rooms[below]["box"]
			var hx0b := maxf(cx - 1.5, bb.position.x + 0.3)
			var hx1b := minf(cx + 1.5, bb.end.x - 0.3)
			var hz0 := maxf(-1.5, bb.position.z + 0.3)
			var hz1 := minf(1.5, bb.end.z - 0.3)
			if hx1b - hx0b > 1.2 and hz1 - hz0 > 1.2:
				_portal(atrium, below, 1, MAIN_DECK, hx0b, hx1b, hz0, hz1, "grand stair")


## Hull breaches and open gangway doors, mostly on the bell side (+Z).
func _gen_openings() -> void:
	var cands: Array = []
	for i in rooms.size():
		var b: AABB = rooms[i]["box"]
		if b.end.y <= MAIN_DECK + 0.01 and (absf(b.end.z - HB) < 0.01 or absf(b.position.z + HB) < 0.01):
			cands.append(i)
	_shuffle(cands)
	var breaches := 0
	var gangways := 0
	var want_b := _rng.randi_range(3, 5)
	for i in cands:
		var b: AABB = rooms[i]["box"]
		var star := b.end.z > 0.0
		if not star and _rng.randf() < 0.7:
			continue
		var kind: String = rooms[i]["kind"]
		var at := HB if star else -HB
		if breaches < want_b and (b.size.x > 5.0 or kind == "cabin"):
			var w := minf(_rng.randf_range(2.6, 5.0), b.size.x - 0.6)
			var h := minf(_rng.randf_range(2.0, 3.6), b.size.y - 0.4)
			var x0 := _rng.randf_range(b.position.x + 0.3, b.end.x - 0.3 - w)
			var y0 := _rng.randf_range(b.position.y + 0.2, b.end.y - 0.2 - h)
			if _clear_of_name(x0, x0 + w, y0, y0 + h):
				_portal(i, -1, 2, at, x0, x0 + w, y0, y0 + h, "breach")
				entrances.append(Vector3(x0 + w * 0.5, y0 + 1.0, at + signf(at) * 2.5))
				breaches += 1
				continue
		if star and gangways < 2 and kind == "cabin" and int(rooms[i]["deck"]) >= 3:
			rooms[i]["name"] = "Entrance Foyer"
			rooms[i]["kind"] = "foyer"
			var gx := _rng.randf_range(b.position.x + 0.4, b.end.x - 1.9)
			if _clear_of_name(gx, gx + 1.5, b.position.y, b.position.y + 2.3):
				_portal(i, -1, 2, at, gx, gx + 1.5, b.position.y, b.position.y + 2.3, "gangway door")
				entrances.append(Vector3(gx + 0.75, b.position.y + 1.0, at + 2.5))
				gangways += 1
		if breaches >= want_b and gangways >= 2:
			break


func _clear_of_name(x0: float, x1: float, y0: float, y1: float) -> bool:
	for r in [Vector2(X0 + 4.0, X0 + 4.0 + _name_len()), Vector2(X1 - 4.0 - _name_len(), X1 - 4.0)]:
		if x1 > r.x - 0.5 and x0 < r.y + 0.5 and y1 > 10.0 and y0 < 15.6:
			return false
	return true


# ================================================================== walls with holes

static func _uv_axes(axis: int) -> Array:
	match axis:
		0:
			return [2, 1]
		1:
			return [0, 2]
	return [0, 1]


func _build_room(ri: int) -> void:
	var r: Dictionary = rooms[ri]
	var box: AABB = r["box"]
	var lo := box.position
	var hi := box.end
	var ci: int = r["comp"]
	for axis in 3:
		for side in [0, 1]:
			var at: float = lo[axis] if side == 0 else hi[axis]
			var uv := _uv_axes(axis)
			var ua: int = uv[0]
			var va: int = uv[1]
			var holes: Array = []
			for pidx in room_portals[ri]:
				var p: Dictionary = portals[pidx]
				if int(p["axis"]) == axis and absf(float(p["at"]) - at) < 0.01:
					holes.append(Rect2(p["min"], p["max"] - p["min"]))
			var face := Rect2(Vector2(lo[ua], lo[va]), Vector2(hi[ua] - lo[ua], hi[va] - lo[va]))
			var inward := 1.0 if side == 0 else -1.0
			var exterior := _is_exterior(ri, axis, at, side)
			for cell in _cut(face, holes):
				_slab(ci, cell, axis, ua, va, at, inward, exterior, axis == 1, side == 1)
			for h in holes:
				_frame(ci, h, axis, ua, va, at, inward)
			if exterior and axis == 2 and holes.is_empty() and (r["kind"] == "cabin" or r["kind"] == "suite"):
				_porthole(ci, box, at, inward)


## Is this face on the outside of the ship (no other room on the far side)?
func _is_exterior(ri: int, axis: int, at: float, side: int) -> bool:
	var box: AABB = rooms[ri]["box"]
	var probe := box.get_center()
	probe[axis] = at + (0.3 if side == 1 else -0.3)
	if axis != 0:
		# Sample a couple of spots across the face (rooms above may only cover part of it).
		for f in [0.25, 0.75]:
			var p2 := probe
			p2.x = lerpf(box.position.x, box.end.x, f)
			if room_at_local(p2) == -1:
				return true
		return false
	return room_at_local(probe) == -1


## Split a face into wall pieces around the holes (grid on the hole edges, merged along rows).
func _cut(face: Rect2, holes: Array) -> Array:
	if holes.is_empty():
		return [face]
	var us: Array = [face.position.x, face.end.x]
	var vs: Array = [face.position.y, face.end.y]
	for h in holes:
		var hr: Rect2 = h
		us.append(clampf(hr.position.x, face.position.x, face.end.x))
		us.append(clampf(hr.end.x, face.position.x, face.end.x))
		vs.append(clampf(hr.position.y, face.position.y, face.end.y))
		vs.append(clampf(hr.end.y, face.position.y, face.end.y))
	us.sort()
	vs.sort()
	var out: Array = []
	for j in vs.size() - 1:
		var v0: float = vs[j]
		var v1: float = vs[j + 1]
		if v1 - v0 < 0.01:
			continue
		var in_run := false   # (coordinates go negative, so no -1 sentinel here)
		var run_start := 0.0
		for i in us.size() - 1:
			var u0: float = us[i]
			var u1: float = us[i + 1]
			if u1 - u0 < 0.01:
				continue
			var mid := Vector2((u0 + u1) * 0.5, (v0 + v1) * 0.5)
			var open := false
			for h in holes:
				if (h as Rect2).has_point(mid):
					open = true
			if open:
				if in_run:
					out.append(Rect2(run_start, v0, u0 - run_start, v1 - v0))
					in_run = false
			elif not in_run:
				in_run = true
				run_start = u0
		if in_run:
			out.append(Rect2(run_start, v0, (us[us.size() - 1] as float) - run_start, v1 - v0))
	return out


func _slab(ci: int, cell: Rect2, axis: int, ua: int, va: int, at: float, inward: float, exterior: bool, horizontal: bool, top: bool) -> void:
	var c := Vector3.ZERO
	var sz := Vector3.ZERO
	c[ua] = cell.get_center().x
	c[va] = cell.get_center().y
	sz[ua] = cell.size.x
	sz[va] = cell.size.y
	c[axis] = at + inward * WALL * 0.5
	sz[axis] = WALL
	var col := _wall_color(exterior, horizontal, top, c, axis)
	(_paint[ci] as MeshKit).box(sz, Transform3D(Basis(), c), col)
	if exterior and not horizontal:
		# Outer plating: a second, slightly proud layer with rivet seams.
		var c2 := c
		c2[axis] = at - inward * 0.02
		var sz2 := sz
		sz2[axis] = 0.04
		(_paint[ci] as MeshKit).box(sz2, Transform3D(Basis(), c2), col.darkened(0.06))
	var shape := BoxShape3D.new()
	shape.size = sz
	Geo.add_shape(_bodies[ci], shape, c)


func _wall_color(exterior: bool, horizontal: bool, top: bool, at: Vector3, axis: int) -> Color:
	if horizontal:
		if exterior and top:
			return Color(0.42, 0.38, 0.31).lerp(Color(0.34, 0.3, 0.25), _rng.randf())   # teak deck, silted
		return Color(0.33, 0.28, 0.23).lerp(Color(0.26, 0.22, 0.18), _rng.randf())
	if exterior:
		if at.y > MAIN_DECK - 0.1:
			return Color(0.72, 0.7, 0.64)            # white superstructure
		if at.y > MAIN_DECK - 1.2:
			return Color(0.75, 0.72, 0.64)           # white sheer strake
		if at.y < 9.0:
			return Color(0.4, 0.13, 0.08)            # red below the waterline
		return Color(0.1, 0.1, 0.11)                 # black topsides
	return Color(0.42, 0.44, 0.38).lerp(Color(0.5, 0.46, 0.38), _rng.randf())


func _frame(ci: int, h: Rect2, axis: int, ua: int, va: int, at: float, inward: float) -> void:
	var t := 0.08
	var d := WALL + 0.06
	var col := Color(0.22, 0.2, 0.18)
	for k in 4:
		var c := Vector3.ZERO
		var sz := Vector3.ZERO
		c[axis] = at + inward * WALL * 0.5
		sz[axis] = d
		match k:
			0:
				c[ua] = h.get_center().x
				c[va] = h.position.y
				sz[ua] = h.size.x + t * 2.0
				sz[va] = t
			1:
				c[ua] = h.get_center().x
				c[va] = h.end.y
				sz[ua] = h.size.x + t * 2.0
				sz[va] = t
			2:
				c[ua] = h.position.x
				c[va] = h.get_center().y
				sz[ua] = t
				sz[va] = h.size.y
			3:
				c[ua] = h.end.x
				c[va] = h.get_center().y
				sz[ua] = t
				sz[va] = h.size.y
		(_paint[ci] as MeshKit).box(sz, Transform3D(Basis(), c), col)


## Decorative porthole (glass + brass ring) on both faces of a cabin's outer wall.
func _porthole(ci: int, box: AABB, at: float, inward: float) -> void:
	var x := box.get_center().x + _rng.randf_range(-0.6, 0.6)
	var y := box.position.y + 1.9
	var k: MeshKit = _paint[ci]
	var rot := Basis(Vector3.RIGHT, PI * 0.5)
	for f in [-1.0, 1.0]:
		var z := 0.0
		if f < 0.0:
			z = at - inward * 0.045
		else:
			z = at + inward * (WALL + 0.012)
		k.cylinder(0.26, 0.26, 0.05, Transform3D(rot, Vector3(x, y, z)), Color(0.55, 0.42, 0.2), 10)
		k.cylinder(0.2, 0.2, 0.06, Transform3D(rot, Vector3(x, y, z)), Color(0.03, 0.06, 0.07) if f < 0.0 else Color(0.12, 0.22, 0.25), 10, true)


# ================================================================== furniture

## Boxes in front of every doorway / opening of a room (and under/over hatches) that furniture keeps
## out of, so nothing ever blocks a way through.
func _door_zones(ri: int) -> Array:
	var out: Array = []
	var box: AABB = rooms[ri]["box"]
	for pidx in room_portals[ri]:
		var p: Dictionary = portals[pidx]
		var axis: int = p["axis"]
		var uv := _uv_axes(axis)
		var lo := Vector3.ZERO
		var hi := Vector3.ZERO
		lo[uv[0]] = (p["min"] as Vector2).x - 0.4
		hi[uv[0]] = (p["max"] as Vector2).x + 0.4
		lo[uv[1]] = (p["min"] as Vector2).y - 0.4
		hi[uv[1]] = (p["max"] as Vector2).y + 0.4
		var at: float = p["at"]
		var depth := 1.6 if axis != 1 else 2.6
		if absf(at - box.position[axis]) < 0.01:
			lo[axis] = at
			hi[axis] = at + depth
		else:
			lo[axis] = at - depth
			hi[axis] = at
		if axis == 1:
			lo.y = box.position.y
			hi.y = box.end.y
		out.append(AABB(lo, hi - lo))
	return out


func _blocks_door(ri: int, center: Vector3, size: Vector3, yaw: float) -> bool:
	var ext := maxf(size.x, size.z) * absf(sin(yaw)) * 0.5
	var bb := AABB(center - size * 0.5 - Vector3(ext, 0, ext), size + Vector3(ext, 0, ext) * 2.0)
	for z in rooms[ri].get("clear", []):
		if (z as AABB).intersects(bb):
			return true
	return false


func _solid(ri: int, center: Vector3, size: Vector3, yaw: float = 0.0, collide := true) -> void:
	if collide:
		var bs := BoxShape3D.new()
		bs.size = size
		var cs := Geo.add_shape(_bodies[rooms[ri]["comp"]], bs, center)
		cs.rotation.y = yaw
	var ext := maxf(size.x, size.z) * absf(sin(yaw)) * 0.5
	(rooms[ri]["solids"] as Array).append(AABB(center - size * 0.5 - Vector3(ext, 0, ext), size + Vector3(ext, 0, ext) * 2.0))


func _pk(ri: int) -> MeshKit:
	return _props[rooms[ri]["comp"]]


## A box prop standing on the floor at (x, z) of room ri, with collision.
func _furn(ri: int, x: float, z: float, size: Vector3, col: Color, yaw := 0.0, y0 := -1.0, collide := true) -> void:
	var b: AABB = rooms[ri]["box"]
	var base := b.position.y + WALL if y0 < 0.0 else y0
	var c := Vector3(x, base + size.y * 0.5, z)
	if _blocks_door(ri, c, size, yaw):
		return
	_pk(ri).box(size, Transform3D(Basis(Vector3.UP, yaw), c), col)
	_solid(ri, c, size, yaw, collide)


func _furnish(ri: int) -> void:
	var r: Dictionary = rooms[ri]
	var b: AABB = r["box"]
	var k := _pk(ri)
	var wood := Color(0.36, 0.25, 0.16)
	var dark := Color(0.2, 0.17, 0.14)
	var fy := b.position.y + WALL
	match str(r["kind"]):
		"cabin", "suite", "officers":
			# Bed against the outer or inner wall, a wardrobe, a washstand, a chair, a trunk.
			var along_x := b.size.x > b.size.z
			var bed_z := b.position.z + 0.6 if b.get_center().z < 0.0 else b.end.z - 0.6
			var bx := _rng.randf_range(b.position.x + 1.2, b.end.x - 1.2)
			var bunk := str(r["name"]).begins_with("Third") or str(r["name"]) == "Crew Quarters"
			var bed_ok := not _blocks_door(ri, Vector3(bx, fy + 0.3, bed_z), Vector3(2.0, 1.6, 0.95), 0.0)
			if bed_ok:
				_furn(ri, bx, bed_z, Vector3(2.0, 0.55, 0.95), wood)
			if bed_ok:
				k.box(Vector3(1.9, 0.14, 0.85), Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.1, 0.1)), Vector3(bx, fy + 0.62, bed_z)), Color(0.55, 0.53, 0.47))
			if bunk and bed_ok:
				k.box(Vector3(2.0, 0.08, 0.95), Transform3D(Basis(), Vector3(bx, fy + 1.55, bed_z)), wood)
				for px in [-0.95, 0.95]:
					k.box(Vector3(0.07, 1.9, 0.07), Transform3D(Basis(), Vector3(bx + float(px), fy + 0.95, bed_z + 0.42 * signf(-bed_z))), wood.darkened(0.2))
			var wz := b.position.z + 0.45 if b.get_center().z > 0.0 else b.end.z - 0.45
			if absf(wz - bed_z) > 1.5:
				_furn(ri, b.position.x + 0.5, wz, Vector3(0.9, 2.0, 0.6), wood.darkened(0.1))
			if _rng.randf() < 0.7:
				_furn(ri, b.end.x - 0.45, b.get_center().z, Vector3(0.5, 0.9, 0.7), Color(0.6, 0.6, 0.58), 0.0, -1.0, false)   # washstand
			if _rng.randf() < 0.8:
				_tipped_chair(ri, Vector3(_rng.randf_range(b.position.x + 0.8, b.end.x - 0.8), fy, _rng.randf_range(b.position.z + 0.8, b.end.z - 0.8)), wood)
			if _rng.randf() < 0.5:
				k.box(Vector3(0.8, 0.45, 0.5), Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(_rng.randf_range(b.position.x + 0.6, b.end.x - 0.6), fy + 0.22, _rng.randf_range(b.position.z + 0.6, b.end.z - 0.6))), Color(0.35, 0.22, 0.12))
			if r["kind"] == "suite":
				_furn(ri, b.get_center().x, b.get_center().z, Vector3(1.2, 0.75, 0.8), wood)
				k.box(Vector3(1.6, 1.1, 0.4), Transform3D(Basis(), Vector3(b.get_center().x, fy + 0.55, b.position.z + 0.25)), Color(0.45, 0.42, 0.38))   # fireplace
			if along_x:
				pass
		"bath", "bath_hall":
			for i in int(maxf(1.0, b.size.x / 2.5)):
				var x := b.position.x + 1.2 + i * 2.5
				if x < b.end.x - 0.8:
					k.lathe([Vector2(0.0, 0.0), Vector2(0.45, 0.05), Vector2(0.5, 0.55), Vector2(0.45, 0.6)], 12, Transform3D(Basis().scaled(Vector3(1.0, 1.0, 1.7)), Vector3(x, fy, b.get_center().z + 1.2)), Color(0.82, 0.82, 0.78))
			_tiles(ri, Color(0.55, 0.62, 0.58), Color(0.35, 0.45, 0.42))
		"corridor":
			# Pipes along the ceiling, dead wall lamps, the odd fallen panel.
			var top := b.end.y - 0.25
			for pz in [b.position.z + 0.3, b.end.z - 0.3]:
				k.rod(Vector3(b.position.x, top, pz), Vector3(b.end.x, top, pz), 0.06, 0.06, Color(0.4, 0.3, 0.2), 6, false)
			var x2 := b.position.x + 2.0
			while x2 < b.end.x - 1.0:
				k.box(Vector3(0.18, 0.25, 0.1), Transform3D(Basis(), Vector3(x2, b.position.y + 2.2, b.position.z + 0.08)), Color(0.6, 0.55, 0.4))
				if _rng.randf() < 0.18:
					k.box(Vector3(1.2, 0.05, 1.6), Transform3D(Basis(Vector3.FORWARD, _rng.randf_range(0.4, 0.9)), Vector3(x2, fy + 0.6, b.get_center().z)), Color(0.55, 0.52, 0.46))
				x2 += _rng.randf_range(3.5, 6.0)
		"stair":
			# A flight of steps up one side (decorative, you swim past it) with a railing.
			var sx := b.position.x + 0.45
			for i in 10:
				var t := float(i) / 10.0
				k.box(Vector3(0.9, 0.12, 0.42), Transform3D(Basis(), Vector3(sx, fy + t * (DH - 0.4), lerpf(b.position.z + 0.6, b.position.z + 4.2, t))), wood.darkened(0.15))
			k.rod(Vector3(sx + 0.45, fy + 0.9, b.position.z + 0.6), Vector3(sx + 0.45, fy + DH - 0.1, b.position.z + 4.2), 0.03, 0.03, Color(0.55, 0.45, 0.25), 5)
		"trunk":
			for i in 3:
				k.rod(Vector3(b.position.x + 1.0 + i * 2.0, b.end.y, _rng.randf_range(-3.0, 3.0)), Vector3(b.position.x + 1.0 + i * 2.0 + _rng.randf(), b.position.y + _rng.randf_range(0.5, 2.5), _rng.randf_range(-3.0, 3.0)), 0.03, 0.03, Color(0.3, 0.22, 0.15), 4)
		"cargo":
			_furnish_hold(ri)
		"boiler":
			_furnish_boilers(ri)
		"engine":
			_furnish_engine(ri)
		"forepeak", "aft", "store", "mail":
			var n := int(b.size.x * b.size.z / 9.0)
			for i in mini(n, 26):
				var cx := _rng.randf_range(b.position.x + 0.9, b.end.x - 0.9)
				var cz := _rng.randf_range(b.position.z + 0.9, b.end.z - 0.9)
				if absf(cz) < 2.5 and b.size.z > 12.0:
					continue
				if r["kind"] == "mail":
					k.sphere(0.45, Transform3D(Basis().scaled(Vector3(1.0, 0.6, 1.4)), Vector3(cx, fy + 0.25, cz)), Color(0.55, 0.5, 0.38), 4, 7)
				else:
					var s := Vector3(_rng.randf_range(0.8, 1.6), _rng.randf_range(0.6, 1.4), _rng.randf_range(0.8, 1.4))
					_furn(ri, cx, cz, s, wood.lerp(dark, _rng.randf()), _rng.randf_range(-0.3, 0.3))
			if r["kind"] == "forepeak":
				for i in 30:
					k.torus(0.3, 0.08, Transform3D(Basis(Vector3(_rng.randf(), _rng.randf(), _rng.randf()).normalized(), _rng.randf() * TAU), Vector3(_rng.randf_range(b.position.x + 1.0, b.position.x + 4.0), fy + _rng.randf() * 0.8, _rng.randf_range(-2.0, 2.0))), Color(0.35, 0.22, 0.14), 8, 4)
		"dining", "cafe", "lounge", "library", "court", "shop", "hospital", "galley", "pool", "gym", "wireless", "bridge", "suite_hall", "foyer", "atrium":
			_furnish_public(ri)


func _tipped_chair(ri: int, p: Vector3, col: Color) -> void:
	var k := _pk(ri)
	var b := Basis(Vector3.UP, _rng.randf() * TAU)
	if _rng.randf() < 0.5:
		b = b * Basis(Vector3.FORWARD, PI * 0.5)
	k.box(Vector3(0.45, 0.06, 0.45), Transform3D(b, p + b * Vector3(0, 0.45, 0)), col)
	k.box(Vector3(0.45, 0.5, 0.06), Transform3D(b, p + b * Vector3(0, 0.72, 0.2)), col)
	for lx in [-0.18, 0.18]:
		for lz in [-0.18, 0.18]:
			k.box(Vector3(0.05, 0.45, 0.05), Transform3D(b, p + b * Vector3(float(lx), 0.22, float(lz))), col.darkened(0.2))


func _tiles(ri: int, a: Color, b2: Color) -> void:
	var b: AABB = rooms[ri]["box"]
	var k := _pk(ri)
	var x := b.position.x + 0.5
	var i := 0
	while x < b.end.x - 0.4:
		var z := b.position.z + 0.5
		while z < b.end.z - 0.4:
			if _rng.randf() < 0.7:
				k.box(Vector3(0.95, 0.02, 0.95), Transform3D(Basis(), Vector3(x, b.position.y + WALL + 0.01, z)), a if (i % 2 == 0) else b2)
			z += 1.0
			i += 1
		x += 1.0
		i += 1


func _furnish_hold(ri: int) -> void:
	var b: AABB = rooms[ri]["box"]
	var k := _pk(ri)
	var fy := b.position.y + WALL
	var wood := Color(0.4, 0.3, 0.2)
	# Crates stacked along the sides, a centre lane left open under the hatch.
	var x := b.position.x + 1.2
	while x < b.end.x - 1.2:
		for side in [-1.0, 1.0]:
			if _rng.randf() < 0.75:
				var w := _rng.randf_range(1.4, 2.4)
				var h := _rng.randf_range(1.0, 2.0)
				var z := float(side) * _rng.randf_range(6.5, 11.0)
				_furn(ri, x, z, Vector3(w, h, _rng.randf_range(1.4, 2.2)), wood.lerp(Color(0.3, 0.25, 0.18), _rng.randf()), _rng.randf_range(-0.2, 0.2))
				if _rng.randf() < 0.5:
					_furn(ri, x, z, Vector3(w * 0.8, _rng.randf_range(0.8, 1.4), 1.4), wood.darkened(0.15), _rng.randf_range(-0.3, 0.3), fy + h)
		x += _rng.randf_range(2.6, 3.6)
	for i in 10:
		var bp := Vector3(_rng.randf_range(b.position.x + 1.5, b.end.x - 1.5), fy, _rng.randf_range(-5.0, 5.0))
		k.cylinder(0.32, 0.32, 0.9, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, PI * 0.5 if _rng.randf() < 0.6 else 0.0), bp + Vector3(0, 0.35, 0)), [Color(0.5, 0.2, 0.1), Color(0.2, 0.3, 0.35), Color(0.45, 0.4, 0.2)][i % 3] as Color, 10)
	if _rng.randf() < 0.6:
		# A motor car, tipped on its side.
		var cx := _rng.randf_range(b.position.x + 3.0, b.end.x - 3.0)
		var cz := _rng.randf_range(-4.0, 4.0)
		var cb := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, 0.25)
		if _blocks_door(ri, Vector3(cx, fy + 0.9, cz), Vector3(4.0, 1.8, 4.0), 0.0):
			return
		k.box(Vector3(3.8, 1.1, 1.6), Transform3D(cb, Vector3(cx, fy + 0.7, cz)), Color(0.15, 0.25, 0.2))
		k.box(Vector3(1.8, 0.9, 1.4), Transform3D(cb, Vector3(cx, fy + 1.4, cz) + cb * Vector3(0.4, 0, 0)), Color(0.12, 0.2, 0.17))
		for wx in [-1.3, 1.3]:
			for wz in [-0.85, 0.85]:
				k.cylinder(0.38, 0.38, 0.18, Transform3D(cb * Basis(Vector3.RIGHT, PI * 0.5), Vector3(cx, fy + 0.4, cz) + cb * Vector3(float(wx), 0, float(wz))), Color(0.1, 0.1, 0.1), 10)
		_solid(ri, Vector3(cx, fy + 0.9, cz), Vector3(4.0, 1.8, 4.0))


func _furnish_boilers(ri: int) -> void:
	var b: AABB = rooms[ri]["box"]
	var k := _pk(ri)
	var fy := b.position.y + WALL
	var steel := Color(0.3, 0.28, 0.25)
	# Double-ended boilers lying fore-aft in a row across the ship; furnace doors at both ends.
	var len0 := minf(b.size.x - 6.0, 9.0)
	var cx0 := b.get_center().x + _rng.randf_range(-1.0, 1.0)
	for z in [-8.6, -3.0, 3.0, 8.6]:
		var zz := float(z)
		# Slide (and if needed shorten) a boiler so it never sits under the hatch or in a doorway.
		var len := len0
		var c := Vector3(cx0, fy + 2.4, zz)
		var placed := false
		for off in [0.0, 3.0, -3.0, 4.5, -4.5]:
			for ln in [len0, 6.0]:
				var cc := Vector3(cx0 + float(off), fy + 2.4, zz)
				if cc.x - float(ln) * 0.5 < b.position.x + 2.6 or cc.x + float(ln) * 0.5 > b.end.x - 2.6:
					continue
				if not _blocks_door(ri, cc, Vector3(float(ln), 4.7, 4.6), 0.0):
					c = cc
					len = ln
					placed = true
					break
			if placed:
				break
		if not placed:
			continue
		k.cylinder(2.3, 2.3, len, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c), steel, 18)
		_solid(ri, c, Vector3(len, 4.7, 4.6))
		for e in [-1.0, 1.0]:
			for fz in [-1.2, 0.0, 1.2]:
				k.cylinder(0.42, 0.42, 0.08, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c + Vector3(float(e) * (len * 0.5 + 0.03), -0.6, float(fz))), Color(0.12, 0.1, 0.09), 10)
		k.cylinder(0.7, 0.8, 2.0, Transform3D(Basis(), c + Vector3(0, 3.2, 0)), steel.darkened(0.2), 10)   # uptake
	# Coal spilled on the floor plates; a catwalk high on one side.
	for i in 22:
		k.sphere(_rng.randf_range(0.2, 0.5), Transform3D(Basis().scaled(Vector3(1.0, 0.5, 1.0)), Vector3(_rng.randf_range(b.position.x + 0.8, b.end.x - 0.8), fy + 0.05, _rng.randf_range(-12.0, 12.0))), Color(0.06, 0.06, 0.06), 3, 5)
	k.box(Vector3(b.size.x - 1.0, 0.08, 1.0), Transform3D(Basis(Vector3.RIGHT, _rng.randf_range(-0.2, 0.2)), Vector3(b.get_center().x, fy + 6.8, -11.8)), Color(0.25, 0.24, 0.22))


func _furnish_engine(ri: int) -> void:
	var b: AABB = rooms[ri]["box"]
	var k := _pk(ri)
	var fy := b.position.y + WALL
	var steel := Color(0.3, 0.32, 0.31)
	# Two four-storey reciprocating engines and a turbine housing aft between them.
	for z in [-6.0, 6.0]:
		var c := Vector3(b.get_center().x - 1.5, fy + 3.5, float(z))
		k.box(Vector3(b.size.x * 0.6, 7.0, 4.0), Transform3D(Basis(), c), steel)
		_solid(ri, c, Vector3(b.size.x * 0.6, 7.0, 4.0))
		for i in 4:
			var cy := Vector3(c.x - b.size.x * 0.24 + i * b.size.x * 0.16, fy + 8.2, float(z))
			k.cylinder(1.1, 1.1, 2.4, Transform3D(Basis(), cy), steel.lightened(0.08), 14)
			k.rod(cy + Vector3(0, 1.2, 0), cy + Vector3(0.3, 2.6, 0), 0.12, 0.12, Color(0.5, 0.42, 0.25), 6)
		# Catwalks around the cylinder heads.
		k.box(Vector3(b.size.x * 0.65, 0.08, 1.0), Transform3D(Basis(), Vector3(c.x, fy + 7.1, float(z) - 2.6 * signf(float(z)))), Color(0.22, 0.22, 0.2))
	var tc := Vector3(b.end.x - 2.5, fy + 1.8, 0.0)
	k.cylinder(1.8, 1.8, 4.0, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), tc), steel.darkened(0.1), 16)
	_solid(ri, tc, Vector3(4.0, 3.6, 3.6))
	for i in 6:
		var px := _rng.randf_range(b.position.x + 1.0, b.end.x - 1.0)
		k.rod(Vector3(px, b.end.y - 0.4, -12.5), Vector3(px, b.end.y - 0.4, 12.5), 0.15, 0.15, Color(0.4, 0.3, 0.2), 8, false)


func _furnish_public(ri: int) -> void:
	var r: Dictionary = rooms[ri]
	var b: AABB = r["box"]
	var k := _pk(ri)
	var fy := b.position.y + WALL
	var wood := Color(0.38, 0.26, 0.16)
	var kind: String = r["kind"]
	# Pillars down the middle of big rooms.
	if b.size.x * b.size.z > 120.0 and kind != "pool" and kind != "court" and kind != "atrium":
		var x := b.position.x + 4.0
		while x < b.end.x - 3.0:
			for z in [-3.5, 3.5]:
				if _blocks_door(ri, Vector3(x, b.get_center().y, float(z)), Vector3(0.6, b.size.y - 0.5, 0.6), 0.0):
					continue
				k.box(Vector3(0.6, b.size.y - WALL * 2.0, 0.6), Transform3D(Basis(), Vector3(x, b.get_center().y, float(z))), Color(0.6, 0.58, 0.52))
				_solid(ri, Vector3(x, b.get_center().y, float(z)), Vector3(0.6, b.size.y - 0.5, 0.6))
			x += 6.0
	match kind:
		"dining", "cafe", "suite_hall":
			var x2 := b.position.x + 1.6
			while x2 < b.end.x - 1.4:
				var z2 := b.position.z + 2.0
				while z2 < b.end.z - 1.6:
					if _rng.randf() < 0.8:
						var tilt := Basis(Vector3.UP, _rng.randf() * TAU)
						if _rng.randf() < 0.3:
							tilt = tilt * Basis(Vector3.FORWARD, PI * 0.5)
						var tp := Vector3(x2 + _rng.randf_range(-0.4, 0.4), fy, z2 + _rng.randf_range(-0.4, 0.4))
						k.cylinder(0.6, 0.6, 0.06, Transform3D(tilt, tp + tilt * Vector3(0, 0.75, 0)), Color(0.75, 0.72, 0.66), 12)
						k.cylinder(0.07, 0.07, 0.75, Transform3D(tilt, tp + tilt * Vector3(0, 0.37, 0)), wood, 6)
						for c in 3:
							_tipped_chair(ri, tp + Vector3(cos(c * 2.1), 0, sin(c * 2.1)) * 0.95, wood)
					z2 += 3.0
				x2 += 3.2
		"lounge", "library":
			for i in int(b.size.x * b.size.z / 14.0):
				var p := Vector3(_rng.randf_range(b.position.x + 1.0, b.end.x - 1.0), fy, _rng.randf_range(b.position.z + 1.0, b.end.z - 1.0))
				var yb := Basis(Vector3.UP, _rng.randf() * TAU)
				k.box(Vector3(0.9, 0.45, 0.85), Transform3D(yb, p + Vector3(0, 0.25, 0)), Color(0.35, 0.15, 0.12))
				k.box(Vector3(0.9, 0.6, 0.2), Transform3D(yb, p + yb * Vector3(0, 0.7, 0.35)), Color(0.32, 0.13, 0.1))
			if kind == "library":
				var x3 := b.position.x + 0.4
				while x3 < b.end.x - 1.0:
					_furn(ri, x3 + 0.5, b.position.z + 0.35, Vector3(1.0, 2.2, 0.45), wood.darkened(0.2))
					x3 += 1.3
			_furn(ri, b.get_center().x, b.position.z + 0.5, Vector3(2.0, 1.4, 0.6), Color(0.45, 0.42, 0.4))   # fireplace
			if _rng.randf() < 0.5:
				_furn(ri, b.end.x - 2.0, b.get_center().z + 2.0, Vector3(1.6, 1.1, 0.7), Color(0.08, 0.06, 0.05), 0.4)   # piano
		"pool":
			_tiles(ri, Color(0.55, 0.7, 0.72), Color(0.4, 0.55, 0.6))
			k.box(Vector3(b.size.x - 3.0, 0.5, b.size.z - 4.0), Transform3D(Basis(), Vector3(b.get_center().x, fy + 0.25, b.get_center().z)), Color(0.2, 0.4, 0.45))
		"galley":
			var x4 := b.position.x + 1.0
			while x4 < b.end.x - 1.5:
				_furn(ri, x4 + 0.8, -2.0, Vector3(1.6, 0.9, 1.0), Color(0.22, 0.22, 0.22))
				_furn(ri, x4 + 0.8, 2.0, Vector3(1.6, 0.9, 1.0), Color(0.55, 0.55, 0.52))
				for p in 2:
					k.cylinder(0.22, 0.22, 0.3, Transform3D(Basis(), Vector3(x4 + 0.5 + p * 0.6, fy + 1.05, -2.0)), Color(0.5, 0.42, 0.3), 8)
				x4 += 2.4
		"hospital":
			var x5 := b.position.x + 1.0
			while x5 < b.end.x - 1.0:
				_furn(ri, x5, -4.5, Vector3(0.9, 0.6, 1.9), Color(0.7, 0.7, 0.68))
				x5 += 1.8
		"gym":
			_furn(ri, b.get_center().x, b.get_center().z, Vector3(1.6, 1.2, 0.5), Color(0.4, 0.25, 0.15))   # vaulting horse
			_furn(ri, b.position.x + 1.5, 3.0, Vector3(1.4, 1.0, 0.5), Color(0.2, 0.2, 0.2))      # bicycle
			_furn(ri, b.end.x - 1.5, -3.0, Vector3(2.0, 0.4, 0.6), Color(0.35, 0.28, 0.2))       # rowing machine
		"wireless":
			_furn(ri, b.get_center().x, b.position.z + 0.6, Vector3(2.6, 0.9, 0.9), Color(0.25, 0.25, 0.24))
			for i in 4:
				k.box(Vector3(0.5, 0.45, 0.4), Transform3D(Basis(), Vector3(b.get_center().x - 0.9 + i * 0.6, fy + 1.15, b.position.z + 0.55)), Color(0.15, 0.15, 0.14))
		"bridge":
			var c := b.get_center()
			k.rod(Vector3(c.x, fy, c.z), Vector3(c.x, fy + 1.0, c.z), 0.08, 0.1, Color(0.35, 0.25, 0.15), 8)
			k.torus(0.5, 0.045, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(c.x - 0.1, fy + 1.3, c.z)), Color(0.4, 0.25, 0.12), 16, 5)
			for s in 8:
				var a := TAU * float(s) / 8.0
				k.rod(Vector3(c.x - 0.1, fy + 1.3, c.z), Vector3(c.x - 0.1, fy + 1.3 + cos(a) * 0.62, c.z + sin(a) * 0.62), 0.02, 0.02, Color(0.4, 0.25, 0.12), 4)
			for tz in [-2.5, 2.5]:
				k.cylinder(0.14, 0.18, 1.1, Transform3D(Basis(), Vector3(c.x, fy + 0.55, float(tz))), Color(0.75, 0.6, 0.3), 10)
				k.cylinder(0.3, 0.3, 0.12, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(c.x, fy + 1.25, float(tz))), Color(0.85, 0.7, 0.35), 14)
		"atrium":
			_furnish_atrium(ri)
		"foyer", "court", "shop":
			pass


func _furnish_atrium(ri: int) -> void:
	var b: AABB = rooms[ri]["box"]
	var k := _pk(ri)
	var fy := b.position.y + WALL
	var oak := Color(0.45, 0.32, 0.18)
	# Two flights rising to a landing at A Deck level, balustrades, a big clock panel, the fallen
	# chandelier, and a gallery ring around the upper level.
	for side in [-1.0, 1.0]:
		for i in 14:
			var t := float(i) / 14.0
			var p := Vector3(lerpf(b.position.x + 1.0, b.end.x - 2.6, t), fy + t * 2.9, side * 4.5)
			k.box(Vector3(0.45, 0.14, 3.0), Transform3D(Basis(), p), oak)
		k.rod(Vector3(b.position.x + 1.0, fy + 1.0, side * 3.0), Vector3(b.end.x - 2.6, fy + 3.9, side * 3.0), 0.05, 0.05, Color(0.55, 0.42, 0.22), 6)
	k.box(Vector3(2.4, 0.2, 12.0), Transform3D(Basis(), Vector3(b.end.x - 1.4, fy + 2.9, 0.0)), oak)
	_solid(ri, Vector3(b.end.x - 1.4, fy + 2.9, 0.0), Vector3(2.4, 0.2, 12.0))
	k.box(Vector3(0.2, 2.2, 1.8), Transform3D(Basis(), Vector3(b.end.x - 0.25, fy + 4.6, 0.0)), Color(0.4, 0.28, 0.16))
	k.cylinder(0.45, 0.45, 0.06, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(b.end.x - 0.38, fy + 4.9, 0.0)), Color(0.85, 0.8, 0.65), 16)
	for g in 12:
		var a := TAU * float(g) / 12.0
		k.rod(Vector3(b.get_center().x, fy + 0.1, 0.0), Vector3(b.get_center().x + cos(a) * 1.4, fy + 0.4 + _rng.randf() * 0.3, sin(a) * 1.4), 0.03, 0.02, Color(0.75, 0.65, 0.35), 4)
	k.sphere(0.45, Transform3D(Basis(), Vector3(b.get_center().x, fy + 0.35, 0.0)), Color(0.8, 0.75, 0.55), 5, 8)
	for side2 in [-1.0, 1.0]:
		k.box(Vector3(b.size.x - 1.0, 0.12, 1.4), Transform3D(Basis(), Vector3(b.get_center().x, S1_TOP, side2 * (S1_HB - 0.9))), oak)
		k.rod(Vector3(b.position.x + 0.5, S1_TOP + 0.9, side2 * (S1_HB - 1.6)), Vector3(b.end.x - 0.5, S1_TOP + 0.9, side2 * (S1_HB - 1.6)), 0.04, 0.04, Color(0.55, 0.42, 0.22), 6)


# ================================================================== outside of the ship

func _build_hull_dressing() -> void:
	var k := _deco
	var black := Color(0.1, 0.1, 0.11)
	var red := Color(0.4, 0.13, 0.08)
	var white := Color(0.72, 0.7, 0.64)
	var buff := Color(0.72, 0.5, 0.22)
	# Raked bow and rounded stern: solid convex chunks beyond the parallel hull.
	_wedge([Vector3(X0, 0, -HB), Vector3(X0, 0, HB), Vector3(X0 - 18.0, 0.5, 0), Vector3(X0, MAIN_DECK, -HB), Vector3(X0, MAIN_DECK, HB),
		Vector3(BOW_TIP, MAIN_DECK + 1.2, 0), Vector3(X0 - 12.0, MAIN_DECK + 0.8, -HB * 0.6), Vector3(X0 - 12.0, MAIN_DECK + 0.8, HB * 0.6)], red, black)
	_wedge([Vector3(X1, 0, -HB), Vector3(X1, 0, HB), Vector3(X1 + 6.0, 4.0, -HB * 0.6), Vector3(X1 + 6.0, 4.0, HB * 0.6),
		Vector3(X1, MAIN_DECK, -HB), Vector3(X1, MAIN_DECK, HB), Vector3(STERN_TIP, MAIN_DECK, -HB * 0.5), Vector3(STERN_TIP, MAIN_DECK, HB * 0.5),
		Vector3(STERN_TIP - 2.0, 9.0, -HB * 0.8), Vector3(STERN_TIP - 2.0, 9.0, HB * 0.8)], red, black)
	# Rudder and three propellers.
	k.box(Vector3(0.6, 8.0, 4.5), Transform3D(Basis(), Vector3(X1 + 8.0, 3.5, 0)), red.darkened(0.2))
	for pz in [-6.5, 0.0, 6.5]:
		var hub := Vector3(X1 + (3.0 if pz != 0.0 else 6.5), 3.0, float(pz))
		k.cylinder(0.5, 0.35, 1.2, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), hub), Color(0.6, 0.45, 0.22), 10)
		for bl in 3:
			var a := TAU * float(bl) / 3.0 + float(pz)
			k.box(Vector3(0.18, 2.6, 1.1), Transform3D(Basis(Vector3.RIGHT, a) * Basis(Vector3.UP, 0.4), hub + Vector3(0, cos(a), sin(a)) * 1.5), Color(0.62, 0.47, 0.24))
	# Waterline stripe the whole length.
	for sz in [-1.0, 1.0]:
		k.box(Vector3(X1 - X0, 0.3, 0.05), Transform3D(Basis(), Vector3((X0 + X1) * 0.5, 9.0, float(sz) * (HB + 0.05))), Color(0.65, 0.6, 0.5))
	# Bulwarks / rails along the weather deck, the promenade and the boat deck.
	_rail(Vector3(X0, MAIN_DECK, -HB + 0.1), Vector3(X1, MAIN_DECK, -HB + 0.1), 1.1, black)
	_rail(Vector3(X0, MAIN_DECK, HB - 0.1), Vector3(X1, MAIN_DECK, HB - 0.1), 1.1, black)
	_rail(Vector3(deckhouse.x, S1_TOP, -S1_HB + 0.1), Vector3(deckhouse.y, S1_TOP, -S1_HB + 0.1), 1.0, white)
	_rail(Vector3(deckhouse.x, S1_TOP, S1_HB - 0.1), Vector3(deckhouse.y, S1_TOP, S1_HB - 0.1), 1.0, white)
	# Bridge wings.
	for sz2 in [-1.0, 1.0]:
		var wc := Vector3(deckhouse2.x + 3.0, S1_TOP + 0.1, float(sz2) * (S2_HB + 1.6))
		k.box(Vector3(3.0, 0.2, 3.2), Transform3D(Basis(), wc), white)
		var ws := BoxShape3D.new()
		ws.size = Vector3(3.0, 0.2, 3.2)
		Geo.add_shape(_deco_body, ws, wc)
	# Funnels: four, on the Boat Deck. Some broke off and lie on the seabed (see WreckSite).
	var span := deckhouse.y - deckhouse.x
	for i in 4:
		var fx := deckhouse.x + span * (0.18 + 0.22 * float(i))
		if atrium != -1:
			var ab: AABB = rooms[atrium]["box"]
			if fx > ab.position.x - 4.0 and fx < ab.end.x + 4.0:
				fx = ab.end.x + 4.5   # never over the glass dome
		funnel_x.append(fx)
		var on_s2 := fx < deckhouse2.y and fx > deckhouse2.x
		var base_y := S2_TOP if on_s2 else S1_TOP
		var h := _rng.randf_range(1.0, 4.0)
		var fb := Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.7)), Vector3(fx, base_y + h * 0.5, 0))
		k.cylinder(3.4, 3.4, h, fb, buff, 18, false)
		# Jagged torn top.
		for j in 12:
			var a := TAU * float(j) / 12.0
			var th := _rng.randf_range(0.2, 1.2)
			k.box(Vector3(1.6, th, 0.12), Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(fx + cos(a) * 3.35, base_y + h + th * 0.5, sin(a) * 3.35 * 0.7)), buff.darkened(0.1))
		var fs := CylinderShape3D.new()
		fs.radius = 2.5
		fs.height = h
		Geo.add_shape(_deco_body, fs, Vector3(fx, base_y + h * 0.5, 0))
	# Ventilator cowls on the decks, davits along the boat deck (all the boats are gone).
	for i in 14:
		var vx := _rng.randf_range(X0 + 6.0, X1 - 6.0)
		var vz := _rng.randf_range(-HB + 2.0, HB - 2.0)
		var top := _deck_top_at(vx, vz)
		if top < 0.0:
			continue
		k.cylinder(0.35, 0.35, 1.6, Transform3D(Basis(), Vector3(vx, top + 0.8, vz)), white.darkened(0.15), 10)
		k.cylinder(0.55, 0.4, 0.8, Transform3D(Basis(Vector3.RIGHT, 1.2) * Basis(Vector3.UP, _rng.randf() * TAU), Vector3(vx, top + 1.7, vz)), white.darkened(0.15), 10)
	var dx := deckhouse.x + 3.0
	while dx < deckhouse.y - 3.0:
		for sz3 in [-1.0, 1.0]:
			var base := Vector3(dx, S1_TOP, float(sz3) * (S1_HB - 0.6))
			k.rod(base, base + Vector3(0, 2.4, 0), 0.1, 0.08, white.darkened(0.2), 6)
			k.rod(base + Vector3(0, 2.4, 0), base + Vector3(0, 2.9, float(sz3) * 1.2), 0.08, 0.06, white.darkened(0.2), 6)
		dx += _rng.randf_range(7.0, 10.0)
	# Masts (snapped), cargo cranes on the well decks, anchors in the bow.
	for mx0 in [X0 + 14.0, X1 - 22.0]:
		var mx: float = mx0
		if mx > deckhouse.x - 4.0 and mx < deckhouse.y + 4.0:
			mx = deckhouse.y + 6.0 if mx > (deckhouse.x + deckhouse.y) * 0.5 else deckhouse.x - 6.0
		# ... and never standing in a deck hatch.
		for pt in portals:
			var p: Dictionary = pt
			if int(p["b"]) == -1 and int(p["axis"]) == 1 and absf(float(p["at"]) - MAIN_DECK) < 0.01:
				var hx0: float = (p["min"] as Vector2).x
				var hx1: float = (p["max"] as Vector2).x
				if mx > hx0 - 4.5 and mx < hx1 + 4.5:
					mx = hx1 + 5.0 if mx > (hx0 + hx1) * 0.5 else hx0 - 5.0
		var mh := _rng.randf_range(5.0, 12.0)
		k.cylinder(0.45, 0.35, mh, Transform3D(Basis(Vector3.FORWARD, _rng.randf_range(-0.15, 0.15)), Vector3(float(mx), MAIN_DECK + mh * 0.5, 0)), black.lightened(0.1), 10)
		var ms := CylinderShape3D.new()
		ms.radius = 0.45
		ms.height = mh
		Geo.add_shape(_deco_body, ms, Vector3(float(mx), MAIN_DECK + mh * 0.5, 0))
		for cz in [-3.0, 3.0]:
			k.box(Vector3(0.7, 2.0, 0.7), Transform3D(Basis(), Vector3(float(mx) + 3.0, MAIN_DECK + 1.0, float(cz))), black)
			k.rod(Vector3(float(mx) + 3.0, MAIN_DECK + 2.0, float(cz)), Vector3(float(mx) + 9.0, MAIN_DECK + 5.0, float(cz) * 1.6), 0.12, 0.08, black, 6)
	for az in [-1.0, 1.0]:
		var ap := Vector3(X0 - 6.0, 12.0, float(az) * (HB * 0.72))
		k.rod(ap, ap + Vector3(0, -2.6, 0), 0.15, 0.15, Color(0.2, 0.18, 0.16), 6)
		k.torus(0.9, 0.16, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), ap + Vector3(0, -2.6, 0)), Color(0.2, 0.18, 0.16), 14, 5)


func _rail(a: Vector3, b: Vector3, h: float, col: Color) -> void:
	var k := _deco
	var x := a.x
	while x < b.x - 1.5:
		var seg := _rng.randf_range(4.0, 9.0)
		if _rng.randf() > 0.15:
			var x1 := minf(x + seg, b.x)
			k.box(Vector3(x1 - x, 0.06, 0.06), Transform3D(Basis(), Vector3((x + x1) * 0.5, a.y + h, a.z)), col)
			k.box(Vector3(x1 - x, 0.05, 0.05), Transform3D(Basis(), Vector3((x + x1) * 0.5, a.y + h * 0.5, a.z)), col)
			var p := x
			while p < x1:
				k.box(Vector3(0.06, h, 0.06), Transform3D(Basis(), Vector3(p, a.y + h * 0.5, a.z)), col)
				p += 1.5
			var bs := BoxShape3D.new()
			bs.size = Vector3(x1 - x, h, 0.1)
			Geo.add_shape(_deco_body, bs, Vector3((x + x1) * 0.5, a.y + h * 0.5, a.z))
		x += seg + _rng.randf_range(0.0, 1.5)


## Height of the open deck at (x, z), or -1 if it's covered.
func _deck_top_at(x: float, z: float) -> float:
	if x > deckhouse.x and x < deckhouse.y:
		if absf(z) < S1_HB:
			if x > deckhouse2.x and x < deckhouse2.y and absf(z) < S2_HB:
				return S2_TOP
			return S1_TOP
	return MAIN_DECK


## A closed convex chunk (bow / stern): visual hull + matching collision.
func _wedge(pts: Array, low: Color, high: Color) -> void:
	var packed := PackedVector3Array()
	for p in pts:
		packed.append(p)
	var shape := ConvexPolygonShape3D.new()
	shape.points = packed
	var cs := CollisionShape3D.new()
	cs.shape = shape
	_deco_body.add_child(cs)
	var n := packed.size()
	var center := Vector3.ZERO
	for p in packed:
		center += p
	center /= float(n)
	for i in n:
		for j in range(i + 1, n):
			for kk in range(j + 1, n):
				var a := packed[i]
				var b := packed[j]
				var c := packed[kk]
				var nrm := (b - a).cross(c - a)
				if nrm.length() < 0.0001:
					continue
				nrm = nrm.normalized()
				var pos := 0
				var neg := 0
				for m in n:
					if m == i or m == j or m == kk:
						continue
					var d := nrm.dot(packed[m] - a)
					if d > 0.001:
						pos += 1
					elif d < -0.001:
						neg += 1
				if pos > 0 and neg > 0:
					continue
				var out := nrm if nrm.dot(a - center) > 0.0 else -nrm
				var avg := (a.y + b.y + c.y) / 3.0
				var col := low if avg < 9.0 else (high if avg < MAIN_DECK - 0.8 else Color(0.72, 0.7, 0.64))
				if out.y > 0.7:
					col = Color(0.4, 0.36, 0.3)
				_deco.flat_tri(a, b, c, out, col)


# ================================================================== the name, welded on

## Stroke font (4 x 6 grid) for raised steel letters on the hull.
const GLYPHS := {
	"A": [[[0, 0], [0, 4], [2, 6], [4, 4], [4, 0]], [[0, 3], [4, 3]]],
	"B": [[[0, 0], [0, 6], [3, 6], [4, 5], [4, 4], [3, 3], [0, 3]], [[3, 3], [4, 2], [4, 1], [3, 0], [0, 0]]],
	"C": [[[4, 6], [1, 6], [0, 5], [0, 1], [1, 0], [4, 0]]],
	"D": [[[0, 0], [0, 6], [2.5, 6], [4, 4.5], [4, 1.5], [2.5, 0], [0, 0]]],
	"E": [[[4, 6], [0, 6], [0, 0], [4, 0]], [[0, 3], [3, 3]]],
	"F": [[[4, 6], [0, 6], [0, 0]], [[0, 3], [3, 3]]],
	"G": [[[4, 5], [3, 6], [1, 6], [0, 5], [0, 1], [1, 0], [3, 0], [4, 1], [4, 3], [2, 3]]],
	"H": [[[0, 0], [0, 6]], [[4, 0], [4, 6]], [[0, 3], [4, 3]]],
	"I": [[[1, 6], [3, 6]], [[2, 6], [2, 0]], [[1, 0], [3, 0]]],
	"J": [[[4, 6], [4, 1], [3, 0], [1, 0], [0, 1]]],
	"K": [[[0, 0], [0, 6]], [[4, 6], [0, 2.5]], [[1.2, 3.6], [4, 0]]],
	"L": [[[0, 6], [0, 0], [4, 0]]],
	"M": [[[0, 0], [0, 6], [2, 3], [4, 6], [4, 0]]],
	"N": [[[0, 0], [0, 6], [4, 0], [4, 6]]],
	"O": [[[1, 0], [0, 1], [0, 5], [1, 6], [3, 6], [4, 5], [4, 1], [3, 0], [1, 0]]],
	"P": [[[0, 0], [0, 6], [3, 6], [4, 5], [4, 4], [3, 3], [0, 3]]],
	"Q": [[[1, 0], [0, 1], [0, 5], [1, 6], [3, 6], [4, 5], [4, 1], [3, 0], [1, 0]], [[2.5, 1.5], [4, 0]]],
	"R": [[[0, 0], [0, 6], [3, 6], [4, 5], [4, 4], [3, 3], [0, 3]], [[2, 3], [4, 0]]],
	"S": [[[4, 5], [3, 6], [1, 6], [0, 5], [0, 4], [1, 3], [3, 3], [4, 2], [4, 1], [3, 0], [1, 0], [0, 1]]],
	"T": [[[0, 6], [4, 6]], [[2, 6], [2, 0]]],
	"U": [[[0, 6], [0, 1], [1, 0], [3, 0], [4, 1], [4, 6]]],
	"V": [[[0, 6], [2, 0], [4, 6]]],
	"W": [[[0, 6], [1, 0], [2, 3], [3, 0], [4, 6]]],
	"X": [[[0, 0], [4, 6]], [[0, 6], [4, 0]]],
	"Y": [[[0, 6], [2, 3], [4, 6]], [[2, 3], [2, 0]]],
	"Z": [[[0, 6], [4, 6], [0, 0], [4, 0]]],
}
const LETTER_H := 1.5


func _name_len() -> float:
	return float(ship_name.length()) * LETTER_H * 0.85


## Raised steel letters welded to the bow (both sides) and the stern with the port of registry.
## They're part of the hull mesh, so they're lit, fogged and rusted like the plating around them.
func _build_name() -> void:
	var cream := Color(0.78, 0.74, 0.62)
	for side in [-1.0, 1.0]:
		var z := float(side) * (HB + 0.03)
		# Read bow-to-stern on starboard, stern-to-bow on port (as seen from outside).
		_text(ship_name, X0 + 4.0, 13.2, z, float(side), LETTER_H, cream, _comp_at(X0 + 6.0))
		_text(ship_name, X1 - 4.0 - _name_len(), 13.2, z, float(side), LETTER_H, cream, _comp_at(X1 - 6.0))
		_text(home_port, X1 - 4.0 - float(home_port.length()) * LETTER_H * 0.6, 11.0, z, float(side), LETTER_H * 0.7, cream, _comp_at(X1 - 6.0))


func _text(txt: String, x_start: float, y: float, z: float, side: float, h: float, col: Color, ci: int) -> void:
	var k: MeshKit = _paint[ci]
	var s := h / 6.0
	var adv := h * 0.85
	var thick := s * 0.75
	var n := txt.length()
	for i in n:
		var ch := txt.substr(i, 1)
		if not GLYPHS.has(ch):
			continue
		# Starboard: letters run +X; port side is seen mirrored, so run them the other way.
		var slot := i if side > 0.0 else n - 1 - i
		var ox := x_start + float(slot) * adv
		var dirx := 1.0 if side > 0.0 else -1.0
		var base_x := ox if side > 0.0 else ox + h * 0.66
		for stroke in GLYPHS[ch]:
			var pts: Array = stroke
			for j in pts.size() - 1:
				var p0: Array = pts[j]
				var p1: Array = pts[j + 1]
				var a := Vector3(base_x + dirx * float(p0[0]) * s * 1.0, y + float(p0[1]) * s, z)
				var b := Vector3(base_x + dirx * float(p1[0]) * s * 1.0, y + float(p1[1]) * s, z)
				var d := b - a
				var l := d.length()
				if l < 0.001:
					continue
				var ang := atan2(d.y, d.x)
				var c := (a + b) * 0.5 + Vector3(0, 0, side * 0.04)
				k.box(Vector3(l + thick, thick, 0.08), Transform3D(Basis(Vector3.BACK, ang), c), col.darkened(_rng.randf() * 0.15))


# ================================================================== light

func _build_lights() -> void:
	var cands: Array = []
	for i in rooms.size():
		var kind: String = rooms[i]["kind"]
		if kind in ["corridor", "stair", "boiler", "engine", "atrium", "dining", "cargo", "lounge", "wireless", "bridge"]:
			cands.append(i)
	_shuffle(cands)
	var cols := [Color(1.0, 0.3, 0.15), Color(1.0, 0.72, 0.4), Color(0.4, 1.0, 0.5), Color(0.9, 0.85, 0.6)]
	for n in mini(16, cands.size()):
		var ri: int = cands[n]
		var b: AABB = rooms[ri]["box"]
		var p := Vector3(_rng.randf_range(b.position.x + 0.8, b.end.x - 0.8), b.end.y - 0.45, _rng.randf_range(b.position.z + 0.5, b.end.z - 0.5))
		var col: Color = cols[_rng.randi() % cols.size()]
		var l := OmniLight3D.new()
		l.position = p
		l.light_color = col
		l.light_energy = _rng.randf_range(0.6, 1.4)
		l.omni_range = minf(8.0, maxf(b.size.x, b.size.z))
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		add_child(l)
		lights.append([l, l.light_energy, _rng.randf() * 100.0])
		_pk(ri).box(Vector3(0.25, 0.15, 0.25), Transform3D(Basis(), p + Vector3(0, 0.15, 0)), Color(0.15, 0.15, 0.15))
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.08
		sm.height = 0.16
		bulb.mesh = sm
		var bm := StandardMaterial3D.new()
		bm.emission_enabled = true
		bm.emission = col
		bm.emission_energy_multiplier = 3.0
		bm.albedo_color = col
		bulb.material_override = bm
		bulb.position = p
		add_child(bulb)


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for e in lights:
		var l: OmniLight3D = e[0]
		var base: float = e[1]
		var sd: float = e[2]
		var f := 0.75 + 0.25 * sin(t * 2.3 + sd)
		if fposmod(t * 0.7 + sd, 9.0) < 0.35:
			f *= 0.15 if fmod(t * 23.0, 1.0) < 0.5 else 0.8
		l.light_energy = base * f


func _commit_meshes() -> void:
	var prop_mat := StandardMaterial3D.new()
	prop_mat.vertex_color_use_as_albedo = true
	prop_mat.roughness = 0.85
	for ci in comps.size():
		var wm := MeshInstance3D.new()
		wm.name = "Structure_%d" % ci
		wm.mesh = (_paint[ci] as MeshKit).commit()
		wm.material_override = Shaders.rust()
		add_child(wm)
		var pm := MeshInstance3D.new()
		pm.name = "Props_%d" % ci
		pm.mesh = (_props[ci] as MeshKit).commit()
		pm.material_override = prop_mat
		add_child(pm)
	var dm := MeshInstance3D.new()
	dm.name = "Outside"
	dm.mesh = _deco.commit()
	dm.material_override = Shaders.rust()
	add_child(dm)
	_paint.clear()
	_props.clear()


# ================================================================== navigation

## Graph for the divers: nodes spread over each room (a grid in big rooms, a second layer up high in
## tall ones), a node in every doorway/hatch, and lookouts just inside every opening to the outside.
func _build_nav() -> void:
	for ri in rooms.size():
		var b: AABB = rooms[ri]["box"]
		var list: Array = []
		var layers: Array = [b.position.y + 1.1]
		if b.size.y > 5.0:
			layers.append(b.end.y - 1.4)
		var nx := maxi(1, int(round(b.size.x / 7.0)))
		var nz := maxi(1, int(round(b.size.z / 7.0)))
		for y in layers:
			for ix in nx:
				for iz in nz:
					var p := Vector3(b.position.x + b.size.x * (float(ix) + 0.5) / float(nx), float(y), b.position.z + b.size.z * (float(iz) + 0.5) / float(nz))
					var fp := _free_spot(p, ri)
					if fp != Vector3.INF:
						list.append(_node(fp, ri))
		room_nodes.append(list)
		for i in list.size():
			for j in range(i + 1, list.size()):
				var pa: Vector3 = nav_pos[list[i]]
				var pb: Vector3 = nav_pos[list[j]]
				if pa.distance_to(pb) < 13.0:
					_link_if_clear(list[i], list[j], ri, ri)
	for pidx in portals.size():
		var p: Dictionary = portals[pidx]
		var axis: int = p["axis"]
		var uv := _uv_axes(axis)
		var mid := Vector3.ZERO
		mid[axis] = float(p["at"])
		mid[uv[0]] = ((p["min"] as Vector2).x + (p["max"] as Vector2).x) * 0.5
		mid[uv[1]] = ((p["min"] as Vector2).y + (p["max"] as Vector2).y) * 0.5
		if axis != 1:
			mid.y = minf((p["min"] as Vector2).y + 1.0, mid.y)
		var a: int = p["a"]
		var b: int = p["b"]
		if b == -1:
			var inside := mid
			var ab: AABB = rooms[a]["box"]
			if axis == 1:
				inside.y = mid.y - 1.6 if ab.get_center().y < mid.y else mid.y + 1.6
			else:
				var dir := 1.0 if ab.get_center()[axis] > mid[axis] else -1.0
				inside[axis] += dir * 1.2
			var fp2 := _free_spot(inside, a)
			if fp2 == Vector3.INF:
				continue
			var n := _node(fp2, a)
			lookout_nodes.append(n)
			(room_nodes[a] as Array).append(n)
			for rn in room_nodes[a]:
				if rn != n:
					_link_if_clear(n, rn, a, a)
			continue
		var dn := _node(mid, a)
		(room_nodes[a] as Array).append(dn)
		(room_nodes[b] as Array).append(dn)
		for rn in room_nodes[a]:
			if rn != dn:
				_link_if_clear(dn, rn, a, a)
		for rn in room_nodes[b]:
			if rn != dn:
				_link_if_clear(dn, rn, b, b)
	_prune_nav()


## Drop nodes that ended up cut off (boxed in by furniture), keeping the biggest connected graph.
func _prune_nav() -> void:
	var comp_of := {}
	var best_root := -1
	var best_size := 0
	for i in nav_pos.size():
		if comp_of.has(i):
			continue
		var stack: Array = [i]
		comp_of[i] = i
		var size := 0
		while not stack.is_empty():
			var n: int = stack.pop_back()
			size += 1
			for nb in nav_edges[n]:
				if not comp_of.has(nb):
					comp_of[nb] = i
					stack.append(nb)
		if size > best_size:
			best_size = size
			best_root = i
	for i in nav_pos.size():
		if comp_of[i] != best_root:
			nav_dead[i] = true
			nav_edges[i] = []
			lookout_nodes.erase(i)
	for ri in room_nodes.size():
		var keep: Array = []
		for n in room_nodes[ri]:
			if not nav_dead.has(n):
				keep.append(n)
		room_nodes[ri] = keep


func nav_alive(n: int) -> bool:
	return not nav_dead.has(n)


## Nudge a node out of furniture (staying inside its room). INF if no free spot.
func _free_spot(p: Vector3, ri: int) -> Vector3:
	var inner := (rooms[ri]["box"] as AABB).grow(-0.7)
	for off in [Vector3.ZERO, Vector3(0, 0, 1.5), Vector3(0, 0, -1.5), Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0),
			Vector3(0, 0, 3.0), Vector3(0, 0, -3.0), Vector3(0, 1.2, 0), Vector3(1.5, 0, 1.5), Vector3(-1.5, 0, -1.5),
			Vector3(3.0, 0, 0), Vector3(-3.0, 0, 0), Vector3(0, 2.4, 0)]:
		var q: Vector3 = p + off
		q = q.clamp(inner.position, inner.end)
		var blocked := false
		for sb in rooms[ri]["solids"]:
			if (sb as AABB).grow(0.5).has_point(q):
				blocked = true
				break
		if not blocked:
			return q
	return Vector3.INF


func segment_clear(a: Vector3, b: Vector3, room := -1) -> bool:
	var list: Array = []
	if room >= 0:
		list = rooms[room]["solids"]
	else:
		var ra := room_at_local(a)
		if ra >= 0:
			list = rooms[ra]["solids"]
	for sb in list:
		if (sb as AABB).grow(0.35).intersects_segment(a, b):
			return false
	return true


func _link_if_clear(a: int, b: int, ra: int, rb: int) -> void:
	if segment_clear(nav_pos[a], nav_pos[b], ra) and (ra == rb or segment_clear(nav_pos[a], nav_pos[b], rb)):
		_link(a, b)


func _node(p: Vector3, room: int) -> int:
	nav_pos.append(p)
	nav_room.append(room)
	nav_edges.append([])
	return nav_pos.size() - 1


func _link(a: int, b: int) -> void:
	if not (nav_edges[a] as Array).has(b):
		(nav_edges[a] as Array).append(b)
		(nav_edges[b] as Array).append(a)


# ================================================================== queries

## Room index containing a LOCAL point (-1 = outside the ship).
func room_at_local(p: Vector3) -> int:
	if comps.is_empty() or p.x < X0 - 0.1 or p.x > X1 + 0.1:
		return -1
	var ci := _comp_at(p.x)
	for i in [ci, ci - 1, ci + 1]:
		if i < 0 or i >= comps.size():
			continue
		for ri in comps[i]["rooms"]:
			if (rooms[ri]["box"] as AABB).grow(0.05).has_point(p):
				return ri
	return -1


func room_at(global_p: Vector3) -> int:
	return room_at_local(to_local(global_p))


func node_global(n: int) -> Vector3:
	return to_global(nav_pos[n])


## Closest graph node to a global point (searches the point's room first).
func nearest_node(global_p: Vector3) -> int:
	var lp := to_local(global_p)
	var ri := room_at_local(lp)
	var best := -1
	var bd := INF
	if ri != -1:
		for n in room_nodes[ri]:
			var d := (nav_pos[n] as Vector3).distance_squared_to(lp)
			if d < bd:
				bd = d
				best = n
		if best != -1:
			return best
	for i in nav_pos.size():
		if nav_dead.has(i):
			continue
		var d2 := (nav_pos[i] as Vector3).distance_squared_to(lp)
		if d2 < bd:
			bd = d2
			best = i
	return best


## A* over the graph with a binary heap. Returns node indices from start to goal, or [].
func find_path(start: int, goal: int) -> Array:
	if start < 0 or goal < 0:
		return []
	if start == goal:
		return [start]
	var goal_p: Vector3 = nav_pos[goal]
	var g := {start: 0.0}
	var came := {}
	var closed := {}
	var heap_n: Array = [start]
	var heap_f: Array = [(nav_pos[start] as Vector3).distance_to(goal_p)]
	while not heap_n.is_empty():
		var cur: int = heap_n[0]
		_heap_pop(heap_n, heap_f)
		if cur == goal:
			var path: Array = [cur]
			while came.has(cur):
				cur = came[cur]
				path.push_front(cur)
			return path
		if closed.has(cur):
			continue
		closed[cur] = true
		var cp: Vector3 = nav_pos[cur]
		var cg: float = g[cur]
		for nb in nav_edges[cur]:
			if closed.has(nb):
				continue
			var tg: float = cg + cp.distance_to(nav_pos[nb])
			if not g.has(nb) or tg < float(g[nb]):
				g[nb] = tg
				came[nb] = cur
				_heap_push(heap_n, heap_f, nb, tg + (nav_pos[nb] as Vector3).distance_to(goal_p))
	return []


static func _heap_push(hn: Array, hf: Array, n: int, f: float) -> void:
	hn.append(n)
	hf.append(f)
	var i := hn.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if float(hf[p]) <= f:
			break
		hn[i] = hn[p]
		hf[i] = hf[p]
		i = p
	hn[i] = n
	hf[i] = f


static func _heap_pop(hn: Array, hf: Array) -> void:
	var last_n: int = hn.pop_back()
	var last_f: float = hf.pop_back()
	if hn.is_empty():
		return
	var i := 0
	var size := hn.size()
	while true:
		var l := i * 2 + 1
		if l >= size:
			break
		var r := l + 1
		var m := l
		if r < size and float(hf[r]) < float(hf[l]):
			m = r
		if float(hf[m]) >= last_f:
			break
		hn[i] = hn[m]
		hf[i] = hf[m]
		i = m
	hn[i] = last_n
	hf[i] = last_f


func zone_of(ri: int) -> String:
	return str(rooms[ri]["zone"])


func room_names() -> Array:
	var out: Array = []
	for r in rooms:
		if not out.has(r["zone"]):
			out.append(r["zone"])
	return out
