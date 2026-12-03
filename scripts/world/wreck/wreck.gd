class_name Wreck
extends Node3D
## The sunken cargo steamer "Margaret Hale". Built entirely from a list of ROOMS (box volumes) and
## PORTALS (doorways, hatches, holes) between them: every room grows its own walls, floor and ceiling,
## with holes cut wherever a portal sits on that face. The same data gives
##   - collision (one StaticBody3D of box shapes),
##   - the zone names shown on screen,
##   - the navigation graph the haunted diver walks (he only ever moves along it, so he can never
##     leave the ship).
## Local space: X along the ship (bow at -X), Y up from the hold floor, Z across (starboard +Z).
##
## Layout (lower decks are 8 m tall holds; the superstructure sits aft on the main deck at y = 8):
##   Chain Locker (forepeak) | Cargo Hold 1 | Cargo Hold 2 (hull breach, starboard) | Engine Room
##   Level A (y 8-11): corridor, three cabins, galley, mess hall (hatch down to the engine room)
##   Level B (y 11-14): captain's cabin, radio room, stair landing
##   Level C (y 14-17): the bridge (blown-out front windows)

const DECK_Y := 8.0
const HALF_BEAM := 6.5
const WALL := 0.22

var site: Node3D
var rooms: Array = []          # {name, zone, box: AABB, ext: bool (hull room)}
var portals: Array = []        # {a, b (room index or -1 = outside), axis 0/1/2, at, min: Vector2, max: Vector2}
var nav_pos: Array = []        # Vector3 (local)
var nav_room: Array = []       # room index per node
var nav_edges: Array = []      # Array[Array[int]]
var lookout_nodes: Array = []  # nodes just inside an opening to the outside
var lights: Array = []         # [OmniLight3D, base energy, flicker seed]
var solids: Array = []         # local AABBs of furniture/cargo with collision (nav avoids them)

var _body: StaticBody3D
var _paint := MeshKit.new()     # walls, floors (rust shader)
var _props := MeshKit.new()     # furniture, crates, engine (standard)
var _rng := RandomNumberGenerator.new()


func build(s: Node3D, seed_value: int) -> void:
	site = s
	name = "Wreck"
	_rng.seed = seed_value
	_body = StaticBody3D.new()
	_body.name = "WreckCollision"
	_body.collision_layer = Layers.WORLD
	_body.collision_mask = 0
	add_child(_body)
	_define_layout()
	for i in rooms.size():
		_build_room(i)
	_build_hull_dressing()
	_build_props()
	_build_lights()
	_build_nav()
	var wm := MeshInstance3D.new()
	wm.name = "Structure"
	wm.mesh = _paint.commit()
	wm.material_override = Shaders.rust()
	add_child(wm)
	var pm := MeshInstance3D.new()
	pm.name = "Props"
	pm.mesh = _props.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	pm.material_override = mat
	add_child(pm)


# ------------------------------------------------------------------ layout

func _room(nm: String, from: Vector3, to: Vector3, ext := true) -> int:
	rooms.append({"name": nm, "box": AABB(from, to - from), "ext": ext})
	return rooms.size() - 1


## Opening on the plane axis=at between rooms a and b (b = -1: to the outside). u,v are the two other
## axes in order (x:(z,y)  y:(x,z)  z:(x,y)).
func _portal(a: int, b: int, axis: int, at: float, umin: float, umax: float, vmin: float, vmax: float, kind := "door") -> void:
	portals.append({"a": a, "b": b, "axis": axis, "at": at, "min": Vector2(umin, vmin), "max": Vector2(umax, vmax), "kind": kind})


func _define_layout() -> void:
	var hb := HALF_BEAM
	# Lower decks.
	var locker := _room("Chain Locker", Vector3(-26, 0, -hb), Vector3(-20, 8, hb))
	var hold1 := _room("Cargo Hold 1", Vector3(-20, 0, -hb), Vector3(-4, 8, hb))
	var hold2 := _room("Cargo Hold 2", Vector3(-4, 0, -hb), Vector3(10, 8, hb))
	var engine := _room("Engine Room", Vector3(10, 0, -hb), Vector3(25, 8, hb))
	# Level A.
	var corr := _room("Crew Corridor", Vector3(10, 8, -1), Vector3(25, 11, 1))
	var cab1 := _room("Crew Cabins", Vector3(10, 8, 1), Vector3(15, 11, hb))
	var cab2 := _room("Crew Cabins", Vector3(15, 8, 1), Vector3(20, 11, hb))
	var galley := _room("Galley", Vector3(20, 8, 1), Vector3(25, 11, hb))
	var cab3 := _room("Crew Cabins", Vector3(10, 8, -hb), Vector3(15, 11, -1))
	var mess := _room("Mess Hall", Vector3(15, 8, -hb), Vector3(25, 11, -1))
	# Level B.
	var capt := _room("Captain's Cabin", Vector3(13, 11, -6), Vector3(20, 14, 6))
	var radio := _room("Radio Room", Vector3(20, 11, -6), Vector3(25, 14, -1))
	var landing := _room("Stairwell", Vector3(20, 11, -1), Vector3(25, 14, 6))
	# Level C.
	var bridge := _room("The Bridge", Vector3(19, 14, -6), Vector3(25, 17, 6))

	# Doors between rooms (1.6 m wide, 2.3 m tall: the diver and you both fit; a shark doesn't).
	_portal(locker, hold1, 0, -20.0, -0.8, 0.8, 0.0, 2.4)
	_portal(hold1, hold2, 0, -4.0, -0.9, 0.9, 0.0, 2.4)
	_portal(hold2, engine, 0, 10.0, 1.2, 2.8, 0.0, 2.4)
	_portal(corr, cab1, 2, 1.0, 12.0, 13.4, 8.0, 10.3)
	_portal(corr, cab2, 2, 1.0, 17.0, 18.4, 8.0, 10.3)
	_portal(corr, galley, 2, 1.0, 22.0, 23.4, 8.0, 10.3)
	_portal(corr, cab3, 2, -1.0, 12.0, 13.4, 8.0, 10.3)
	_portal(corr, mess, 2, -1.0, 17.0, 18.4, 8.0, 10.3)
	_portal(cab1, cab2, 0, 15.0, 3.6, 4.8, 8.0, 10.3)          # door knocked through between cabins
	_portal(capt, landing, 0, 20.0, 2.0, 3.4, 11.0, 13.3)
	_portal(radio, landing, 2, -1.0, 21.4, 22.8, 11.0, 13.3)
	# Hatches (vertical).
	_portal(mess, engine, 1, 8.0, 20.4, 22.4, -4.8, -2.8, "hatch")
	_portal(corr, landing, 1, 11.0, 22.4, 24.2, -0.9, 0.9, "hatch")
	_portal(landing, bridge, 1, 14.0, 22.4, 24.2, 1.2, 3.0, "hatch")
	# Ways in from outside.
	_portal(hold1, -1, 1, 8.0, -15.0, -9.0, -2.8, 2.8, "cargo hatch")
	_portal(hold2, -1, 1, 8.0, -0.5, 5.5, -2.8, 2.8, "cargo hatch")
	_portal(hold2, -1, 2, HALF_BEAM, 2.0, 6.8, 0.6, 5.2, "breach")
	_portal(corr, -1, 0, 10.0, -0.8, 0.8, 8.0, 10.3)              # front door of the superstructure
	_portal(galley, -1, 2, HALF_BEAM, 22.2, 23.8, 8.6, 10.4, "broken window")
	_portal(bridge, -1, 0, 19.0, -5.4, -1.6, 14.9, 16.9, "window")
	_portal(bridge, -1, 0, 19.0, -1.1, 1.1, 14.9, 16.9, "window")
	_portal(bridge, -1, 0, 19.0, 1.6, 5.4, 14.9, 16.9, "window")
	_portal(bridge, -1, 2, 6.0, 20.0, 21.4, 14.0, 16.3)           # bridge wing door
	# Small portholes: seen through, too small to swim through.
	for px in [-17.0, -12.0, -7.0, -1.0, 4.0]:
		for sz in [-1.0, 1.0]:
			if not (sz > 0.0 and px > 1.0 and px < 7.0):
				_portal(hold1 if px < -4.0 else hold2, -1, 2, HALF_BEAM * sz, px - 0.25, px + 0.25, 5.6, 6.1, "porthole")
	for px2 in [12.5, 17.5]:
		_portal(cab1 if px2 < 15.0 else cab2, -1, 2, HALF_BEAM, px2 - 0.25, px2 + 0.25, 9.4, 9.9, "porthole")
		_portal(cab3 if px2 < 15.0 else mess, -1, 2, -HALF_BEAM, px2 - 0.25, px2 + 0.25, 9.4, 9.9, "porthole")
	_portal(capt, -1, 0, 13.0, -4.2, -2.4, 12.0, 13.0, "porthole")
	_portal(capt, -1, 0, 13.0, 2.4, 4.2, 12.0, 13.0, "porthole")


# ------------------------------------------------------------------ walls with holes

func _uv_axes(axis: int) -> Array:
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
	for axis in 3:
		for side in [0, 1]:
			var at := lo[axis] if side == 0 else hi[axis]
			var uv := _uv_axes(axis)
			var ua: int = uv[0]
			var va: int = uv[1]
			var holes: Array = []
			for pt in portals:
				var p: Dictionary = pt
				if int(p["axis"]) != axis or absf(float(p["at"]) - at) > 0.01:
					continue
				if int(p["a"]) != ri and int(p["b"]) != ri:
					continue
				holes.append(Rect2(p["min"], p["max"] - p["min"]))
			var face := Rect2(Vector2(lo[ua], lo[va]), Vector2(hi[ua] - lo[ua], hi[va] - lo[va]))
			var inward := 1.0 if side == 0 else -1.0
			var exterior := _is_exterior(ri, axis, at)
			for cell in _cut(face, holes):
				_slab(cell, axis, ua, va, at, inward, exterior, axis == 1)
			for h in holes:
				_frame(h, axis, ua, va, at, inward)


## Is this face on the outside of the ship (no other room on the far side)?
func _is_exterior(ri: int, axis: int, at: float) -> bool:
	var box: AABB = rooms[ri]["box"]
	var probe := box.get_center()
	probe[axis] = at + (0.3 if at >= box.get_center()[axis] else -0.3)
	for j in rooms.size():
		if j != ri and (rooms[j]["box"] as AABB).grow(0.01).has_point(probe):
			return false
	return true


## Split a face rectangle into wall pieces around the holes (grid on the hole edges, then merged
## along rows).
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


func _slab(cell: Rect2, axis: int, ua: int, va: int, at: float, inward: float, exterior: bool, is_floor: bool) -> void:
	var c := Vector3.ZERO
	var sz := Vector3.ZERO
	c[ua] = cell.get_center().x
	c[va] = cell.get_center().y
	sz[ua] = cell.size.x
	sz[va] = cell.size.y
	c[axis] = at + inward * WALL * 0.5
	sz[axis] = WALL
	var col := _wall_color(exterior, is_floor, c)
	_paint.box(sz, Transform3D(Basis(), c), col)
	var shape := BoxShape3D.new()
	shape.size = sz
	Geo.add_shape(_body, shape, c)


func _wall_color(exterior: bool, is_floor: bool, at: Vector3) -> Color:
	if is_floor:
		return Color(0.32, 0.27, 0.22).lerp(Color(0.25, 0.2, 0.16), _rng.randf())
	if exterior:
		# Old hull paint: black topsides, red below the waterline stripe.
		return Color(0.42, 0.12, 0.08) if at.y < 4.0 else Color(0.12, 0.12, 0.13)
	return Color(0.36, 0.42, 0.37).lerp(Color(0.45, 0.43, 0.35), _rng.randf())


## A thin frame around every opening (door frames, hatch coamings, porthole rings).
func _frame(h: Rect2, axis: int, ua: int, va: int, at: float, inward: float) -> void:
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
		_paint.box(sz, Transform3D(Basis(), c), col)


# ------------------------------------------------------------------ outside of the hull

func _build_hull_dressing() -> void:
	var hb := HALF_BEAM
	var black := Color(0.12, 0.12, 0.13)
	var red := Color(0.42, 0.12, 0.08)
	# Bow: a tapered wedge around the chain locker, with solid collision.
	var bow_pts := [Vector3(-26, 0, -hb), Vector3(-26, 0, hb), Vector3(-32, 2, 0), Vector3(-26, 9, -hb), Vector3(-26, 9, hb), Vector3(-34, 9.6, 0)]
	_wedge(bow_pts, red, black)
	# Stern: rounded counter behind the engine room.
	var stern_pts := [Vector3(25, 0, -hb), Vector3(25, 0, hb), Vector3(29, 3, -3.5), Vector3(29, 3, 3.5), Vector3(25, 9, -hb), Vector3(25, 9, hb), Vector3(30, 9, -4), Vector3(30, 9, 4)]
	_wedge(stern_pts, red, black)
	# Rudder + broken propeller.
	_paint.box(Vector3(0.3, 4.0, 1.6), Transform3D(Basis(), Vector3(29.8, 1.6, 0)), red.darkened(0.2))
	_paint.box(Vector3(0.25, 0.25, 1.2), Transform3D(Basis(), Vector3(28.6, 1.5, 0)), Color(0.5, 0.4, 0.2))
	for b in 3:
		var a := TAU * float(b) / 3.0 + 0.4
		_paint.box(Vector3(0.12, 1.1, 0.4), Transform3D(Basis(Vector3.RIGHT, a), Vector3(28.4, 1.5, 0) + Vector3(0, cos(a), sin(a)) * 0.55), Color(0.55, 0.42, 0.22))
	# Waterline stripe + deck edge rails (bulwarks with a few gaps torn out).
	for sz in [-1.0, 1.0]:
		var z := float(sz) * (hb + 0.02)
		_paint.box(Vector3(45.0, 0.25, 0.04), Transform3D(Basis(), Vector3(2.5, 4.0, z)), Color(0.6, 0.55, 0.45))
		var x := -26.0
		while x < 9.5:
			var seg := _rng.randf_range(2.0, 5.0)
			if _rng.randf() > 0.18:
				var x1 := minf(x + seg, 10.0)
				_paint.box(Vector3(x1 - x, 0.9, 0.12), Transform3D(Basis(), Vector3((x + x1) * 0.5, DECK_Y + 0.45, float(sz) * (hb - 0.06))), black)
				var bs := BoxShape3D.new()
				bs.size = Vector3(x1 - x, 0.9, 0.12)
				Geo.add_shape(_body, bs, Vector3((x + x1) * 0.5, DECK_Y + 0.45, float(sz) * (hb - 0.06)))
			x += seg + _rng.randf_range(0.0, 0.8)
	# Hatch coamings (raised lips around the cargo hatches) and a fallen hatch cover.
	for hx in [[-15.0, -9.0], [-0.5, 5.5]]:
		var x0: float = hx[0]
		var x1b: float = hx[1]
		for sz2 in [-1.0, 1.0]:
			_paint.box(Vector3(x1b - x0 + 0.4, 0.6, 0.2), Transform3D(Basis(), Vector3((x0 + x1b) * 0.5, DECK_Y + 0.3, float(sz2) * 3.0)), black)
		for sx in [x0, x1b]:
			_paint.box(Vector3(0.2, 0.6, 6.0), Transform3D(Basis(), Vector3(sx, DECK_Y + 0.3, 0)), black)
	_paint.box(Vector3(5.6, 0.2, 5.0), Transform3D(Basis(Vector3.FORWARD, 0.5) * Basis(Vector3.UP, 0.3), Vector3(-7.0, DECK_Y + 1.2, 1.5)), Color(0.3, 0.25, 0.2))
	# Torn plates curling around the hull breach.
	for i in 7:
		var bx := _rng.randf_range(2.0, 6.8)
		var by := _rng.randf_range(0.6, 5.2)
		var on_edge := i % 2 == 0
		if on_edge:
			by = 0.6 if i % 4 == 0 else 5.2
		else:
			bx = 2.0 if i % 3 == 0 else 6.8
		_paint.box(Vector3(_rng.randf_range(0.6, 1.4), _rng.randf_range(0.4, 1.0), 0.06),
			Transform3D(Basis(Vector3(_rng.randf(), _rng.randf(), _rng.randf()).normalized(), _rng.randf_range(0.4, 1.2)), Vector3(bx, by, hb + 0.25)), red.darkened(0.3))
	# Name on the bow and the stern.
	for sz3 in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "MARGARET HALE"
		l.font_size = 140
		l.pixel_size = 0.006
		l.modulate = Color(0.75, 0.72, 0.62, 0.8)
		l.outline_size = 0
		l.position = Vector3(-23.0, 6.6, float(sz3) * (hb + 0.05))
		l.rotation = Vector3(0, 0.0 if sz3 > 0.0 else PI, 0)
		add_child(l)
	# Funnel (leaning) on the captain's deck roof, and a broken foremast stump.
	_paint.cylinder(1.1, 1.2, 4.0, Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(16.0, 16.0, 0)), black, 16)
	_paint.cylinder(1.12, 1.12, 0.5, Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(16.0, 17.2, 0.15)), red, 16, false)
	_paint.cylinder(0.25, 0.3, 3.0, Transform3D(Basis(), Vector3(-12.0, DECK_Y + 1.5, 4.4)), black, 10)
	# Bridge wing platform outside the side door.
	_paint.box(Vector3(2.5, 0.2, 1.8), Transform3D(Basis(), Vector3(20.7, 14.0, 6.9)), black)
	var wing := BoxShape3D.new()
	wing.size = Vector3(2.5, 0.2, 1.8)
	Geo.add_shape(_body, wing, Vector3(20.7, 14.0, 6.9))


## A closed convex chunk (bow/stern) from a few points: visual hull + matching collision.
func _wedge(pts: Array, low: Color, high: Color) -> void:
	var packed := PackedVector3Array()
	for p in pts:
		packed.append(p)
	var shape := ConvexPolygonShape3D.new()
	shape.points = packed
	var cs := CollisionShape3D.new()
	cs.shape = shape
	_body.add_child(cs)
	_convex_faces(packed, low, high)


## Triangulate a small convex point set by brute force: every triple whose plane has all other
## points on one side is a hull face.
func _convex_faces(pts: PackedVector3Array, low: Color, high: Color) -> void:
	var n := pts.size()
	var center := Vector3.ZERO
	for p in pts:
		center += p
	center /= float(n)
	for i in n:
		for j in range(i + 1, n):
			for k in range(j + 1, n):
				var a := pts[i]
				var b := pts[j]
				var c := pts[k]
				var nrm := (b - a).cross(c - a)
				if nrm.length() < 0.0001:
					continue
				nrm = nrm.normalized()
				var pos := 0
				var neg := 0
				for m in n:
					if m == i or m == j or m == k:
						continue
					var d := nrm.dot(pts[m] - a)
					if d > 0.001:
						pos += 1
					elif d < -0.001:
						neg += 1
				if pos > 0 and neg > 0:
					continue
				var out := nrm if nrm.dot(a - center) > 0.0 else -nrm
				var col := low if (a.y + b.y + c.y) / 3.0 < 4.0 else high
				_paint.flat_tri(a, b, c, out, col)


# ------------------------------------------------------------------ props

func _crate(pos: Vector3, size: Vector3, yaw: float, col: Color, collide := true) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, size.y * 0.5, 0))
	_props.box(size, xf, col)
	_props.box(Vector3(size.x + 0.02, 0.06, size.z + 0.02), Transform3D(xf.basis, xf.origin + Vector3(0, size.y * 0.3, 0)), col.darkened(0.3))
	_props.box(Vector3(size.x + 0.02, 0.06, size.z + 0.02), Transform3D(xf.basis, xf.origin - Vector3(0, size.y * 0.3, 0)), col.darkened(0.3))
	if collide:
		var bs := BoxShape3D.new()
		bs.size = size
		var cs := Geo.add_shape(_body, bs, xf.origin)
		cs.rotation.y = yaw
		var ext := maxf(size.x, size.z) * absf(sin(yaw)) * 0.5
		solids.append(AABB(xf.origin - size * 0.5 - Vector3(ext, 0, ext), size + Vector3(ext, 0, ext) * 2.0))


func _barrel(pos: Vector3, lying: bool) -> void:
	var col := [Color(0.5, 0.2, 0.1), Color(0.2, 0.3, 0.35), Color(0.45, 0.4, 0.2)][_rng.randi() % 3] as Color
	var b := Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, _rng.randf() * TAU) if lying else Basis()
	var up := 0.32 if lying else 0.45
	_props.cylinder(0.32, 0.32, 0.9, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * b, pos + Vector3(0, up, 0)), col, 12)


func _build_props() -> void:
	var wood := Color(0.42, 0.32, 0.2)
	var hb := HALF_BEAM
	# Cargo holds: stacks of crates and barrels along the walls; the middle stays open.
	for hold in [[-20.0, -4.0], [-4.0, 10.0]]:
		var x0: float = hold[0]
		var x1: float = hold[1]
		var x := x0 + 1.0
		while x < x1 - 1.2:
			for sz in [-1.0, 1.0]:
				if _rng.randf() < 0.75:
					var w := _rng.randf_range(1.2, 2.0)
					var h := _rng.randf_range(1.0, 1.8)
					var z := float(sz) * (hb - 1.2)
					if sz > 0.0 and x > 1.5 and x < 7.2 and x1 > 5.0:
						continue   # keep the breach clear
					_crate(Vector3(x, 0.0, z), Vector3(w, h, 1.6), _rng.randf_range(-0.15, 0.15), wood.lerp(Color(0.3, 0.25, 0.18), _rng.randf()))
					if _rng.randf() < 0.45:
						_crate(Vector3(x + _rng.randf_range(-0.2, 0.2), h, z), Vector3(w * 0.8, _rng.randf_range(0.8, 1.3), 1.4), _rng.randf_range(-0.3, 0.3), wood.darkened(0.1))
			x += _rng.randf_range(2.2, 3.2)
		for i in 6:
			_barrel(Vector3(_rng.randf_range(x0 + 2.0, x1 - 2.0), 0.0, _rng.randf_range(-2.5, 2.5)), _rng.randf() < 0.6)
	# A tipped-over car in hold 2 (cargo!).
	_props.box(Vector3(3.6, 1.2, 1.6), Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(6.0, 0.7, -3.4)), Color(0.2, 0.3, 0.45))
	_props.box(Vector3(2.0, 0.8, 1.4), Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(6.2, 1.55, -3.6)), Color(0.18, 0.26, 0.4))
	var car := BoxShape3D.new()
	car.size = Vector3(3.6, 1.8, 1.7)
	var cs := Geo.add_shape(_body, car, Vector3(6.0, 0.9, -3.45))
	cs.rotation.x = 0.25
	solids.append(AABB(Vector3(4.2, 0.0, -4.6), Vector3(3.6, 2.2, 2.4)))
	# Chain locker: heaps of anchor chain.
	for i in 18:
		_props.torus(0.18, 0.05, Transform3D(Basis(Vector3(_rng.randf(), _rng.randf(), _rng.randf()).normalized(), _rng.randf() * TAU), Vector3(_rng.randf_range(-25.0, -22.0), 0.2 + _rng.randf() * 0.5, _rng.randf_range(-5.0, -2.0))), Color(0.35, 0.22, 0.14), 8, 4)
	# Engine room: the engine block, cylinders, pipes, a catwalk.
	_crate(Vector3(17.5, 0.0, 0.0), Vector3(6.0, 3.2, 3.0), 0.0, Color(0.28, 0.3, 0.3))
	for i in 4:
		_props.cylinder(0.45, 0.45, 2.0, Transform3D(Basis(), Vector3(15.5 + i * 1.4, 4.2, 0)), Color(0.35, 0.36, 0.35), 12)
	for pz in [-5.9, -5.5, 5.5, 5.9]:
		_props.rod(Vector3(10.3, 7.2, float(pz)), Vector3(24.7, 7.2, float(pz)), 0.12, 0.12, Color(0.4, 0.3, 0.2), 8)
	_props.box(Vector3(8.0, 0.1, 1.0), Transform3D(Basis(), Vector3(15.5, 4.5, -5.6)), Color(0.25, 0.25, 0.25))
	for i in 3:
		_props.cylinder(0.8, 0.8, 2.6, Transform3D(Basis(), Vector3(12.5, 1.3, -4.0 + i * 2.0)), Color(0.32, 0.28, 0.22), 14)   # boilers
		var bs := CylinderShape3D.new()
		bs.radius = 0.8
		bs.height = 2.6
		Geo.add_shape(_body, bs, Vector3(12.5, 1.3, -4.0 + i * 2.0))
		solids.append(AABB(Vector3(11.7, 0.0, -4.8 + i * 2.0), Vector3(1.6, 2.6, 1.6)))
	# Crew cabins: bunks and lockers. Galley: stove + counter. Mess: long tables.
	for cab in [[10.0, 15.0, 1.0], [15.0, 20.0, 1.0], [10.0, 15.0, -1.0]]:
		var cx0: float = cab[0]
		var cside: float = cab[2]
		var cz := cside * 5.6
		_crate(Vector3(cx0 + 1.4, 8.0, cz), Vector3(2.2, 0.5, 0.9), 0.0, Color(0.3, 0.26, 0.2))
		_props.box(Vector3(2.2, 0.08, 0.9), Transform3D(Basis(), Vector3(cx0 + 1.4, 9.6, cz)), Color(0.3, 0.26, 0.2))
		_props.box(Vector3(2.0, 0.15, 0.8), Transform3D(Basis(Vector3.FORWARD, 0.2), Vector3(cx0 + 1.4, 8.6, cz)), Color(0.55, 0.52, 0.45))
		_crate(Vector3(cx0 + 4.2, 8.0, cz), Vector3(0.6, 2.0, 0.6), 0.0, Color(0.35, 0.4, 0.38))
	_crate(Vector3(21.0, 8.0, 5.7), Vector3(1.6, 0.9, 0.8), 0.0, Color(0.25, 0.25, 0.26))
	_crate(Vector3(23.4, 8.0, 5.7), Vector3(2.4, 0.9, 0.8), 0.0, Color(0.5, 0.5, 0.48))
	_crate(Vector3(17.6, 8.0, -4.0), Vector3(4.6, 0.8, 1.2), 0.08, wood)   # long table (clear of the hatch)
	for bz in [-4.9, -3.1]:
		_props.box(Vector3(4.2, 0.45, 0.35), Transform3D(Basis(), Vector3(17.6, 8.22, float(bz))), wood.darkened(0.2))
	# Captain's cabin: desk, bed, wardrobe, a sea chest. Radio room: radio sets. Bridge: wheel + telegraph.
	_crate(Vector3(15.0, 11.0, -4.0), Vector3(1.8, 0.8, 1.0), 0.0, Color(0.35, 0.2, 0.12))
	_crate(Vector3(18.5, 11.0, 4.6), Vector3(2.2, 0.5, 1.3), 0.0, Color(0.3, 0.2, 0.12))
	_props.box(Vector3(2.0, 0.2, 1.2), Transform3D(Basis(), Vector3(18.5, 11.6, 4.6)), Color(0.5, 0.15, 0.12))
	_crate(Vector3(13.5, 11.0, 4.8), Vector3(0.7, 2.2, 1.4), 0.0, Color(0.3, 0.18, 0.1))
	_crate(Vector3(22.5, 11.0, -5.4), Vector3(4.0, 0.9, 0.8), 0.0, Color(0.25, 0.27, 0.25))
	for i in 4:
		_props.box(Vector3(0.7, 0.5, 0.5), Transform3D(Basis(), Vector3(21.0 + i * 1.0, 12.15, -5.4)), Color(0.18, 0.18, 0.17))
		_props.cylinder(0.06, 0.06, 0.03, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(21.0 + i * 1.0, 12.2, -5.13)), Color(0.8, 0.7, 0.3), 8)
	_props.rod(Vector3(21.0, 14.0, 0), Vector3(21.0, 15.1, 0), 0.08, 0.08, Color(0.3, 0.2, 0.12), 8)
	_props.torus(0.45, 0.04, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(20.85, 15.3, 0)), Color(0.4, 0.25, 0.12), 16, 5)
	for s in 8:
		var a := TAU * float(s) / 8.0
		_props.rod(Vector3(20.85, 15.3, 0), Vector3(20.85, 15.3 + cos(a) * 0.55, sin(a) * 0.55), 0.02, 0.02, Color(0.4, 0.25, 0.12), 4)
	_props.cylinder(0.12, 0.15, 1.1, Transform3D(Basis(), Vector3(21.0, 14.55, 2.5)), Color(0.75, 0.6, 0.3), 10)
	_props.cylinder(0.28, 0.28, 0.12, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(21.0, 15.25, 2.5)), Color(0.85, 0.7, 0.35), 14)
	_crate(Vector3(23.5, 14.0, -3.5), Vector3(1.4, 1.0, 2.0), 0.0, Color(0.35, 0.25, 0.15))   # chart table
	# Silt drifts on the hold floors, debris on decks.
	for i in 40:
		var fx := _rng.randf_range(-19.0, 24.0)
		var fz := _rng.randf_range(-6.0, 6.0)
		_props.box(Vector3(_rng.randf_range(0.2, 0.7), 0.04, _rng.randf_range(0.2, 0.7)), Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(fx, 0.03, fz)), Color(0.4, 0.37, 0.3))


# ------------------------------------------------------------------ light

func _build_lights() -> void:
	# A few emergency lamps still glowing (eerie), most of the ship is pitch black.
	var spots := [
		[Vector3(17.0, 6.8, 5.0), Color(1.0, 0.3, 0.15), 1.4],     # engine room
		[Vector3(12.0, 10.6, 0.0), Color(1.0, 0.75, 0.4), 0.6],     # corridor
		[Vector3(22.5, 13.6, -3.0), Color(0.4, 1.0, 0.5), 0.5],     # radio room (a set still glows)
		[Vector3(-12.0, 7.4, -5.5), Color(1.0, 0.3, 0.15), 0.9],    # hold 1
	]
	for s in spots:
		var l := OmniLight3D.new()
		l.position = s[0]
		l.light_color = s[1]
		l.light_energy = s[2]
		l.omni_range = 7.0
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		add_child(l)
		lights.append([l, float(s[2]), _rng.randf() * 100.0])
		_props.box(Vector3(0.25, 0.15, 0.25), Transform3D(Basis(), (s[0] as Vector3) + Vector3(0, 0.15, 0)), Color(0.15, 0.15, 0.15))
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.08
		sm.height = 0.16
		bulb.mesh = sm
		var bm := StandardMaterial3D.new()
		bm.emission_enabled = true
		bm.emission = s[1]
		bm.emission_energy_multiplier = 3.0
		bm.albedo_color = s[1]
		bulb.material_override = bm
		bulb.position = s[0]
		add_child(bulb)


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for e in lights:
		var l: OmniLight3D = e[0]
		var base: float = e[1]
		var sd: float = e[2]
		var f := 0.75 + 0.25 * sin(t * 2.3 + sd)
		if fposmod(t * 0.7 + sd, 9.0) < 0.35:
			f *= 0.15 if fmod(t * 23.0, 1.0) < 0.5 else 0.8   # occasional stutter
		l.light_energy = base * f


# ------------------------------------------------------------------ navigation

## Graph for the diver: a few nodes per room (centre + spread points in big rooms), a node in every
## doorway/hatch to another room, and lookout nodes just inside openings to the outside. All in local
## space, at swimming height (1.0 m above the floor).
func _build_nav() -> void:
	var room_nodes: Array = []
	for ri in rooms.size():
		var b: AABB = rooms[ri]["box"]
		var list: Array = []
		var y := b.position.y + 1.1
		var c := b.get_center()
		var cands: Array = [Vector3(c.x, y, c.z)]
		if b.size.x > 8.0:
			for fx in [0.22, 0.78]:
				for fz in [-0.28, 0.28]:
					cands.append(Vector3(b.position.x + b.size.x * fx, y, c.z + b.size.z * fz))
		if b.size.y > 5.0:
			cands.append(Vector3(c.x, b.position.y + 5.0, c.z))   # high in the tall holds
		for cp in cands:
			var fp := _free_spot(cp, b)
			if fp != Vector3.INF:
				list.append(_node(fp, ri))
		room_nodes.append(list)
		for i in list.size():
			for j in range(i + 1, list.size()):
				_link_if_clear(list[i], list[j])
	for pt in portals:
		var p: Dictionary = pt
		var kind: String = p["kind"]
		if kind == "porthole":
			continue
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
			# Lookout just inside the opening: he comes here to watch (and shoot) outside.
			var inside := mid
			var ab: AABB = rooms[a]["box"]
			if axis == 1:
				inside.y = mid.y - 1.6
			else:
				var dir := 1.0 if ab.get_center()[axis] > mid[axis] else -1.0
				inside[axis] += dir * 1.2
			var fp2 := _free_spot(inside, ab)
			if fp2 == Vector3.INF:
				continue
			var n := _node(fp2, a)
			lookout_nodes.append(n)
			for rn in room_nodes[a]:
				_link_if_clear(n, rn)
			continue
		var dn := _node(mid, a)
		for rn in room_nodes[a]:
			_link_if_clear(dn, rn)
		for rn in room_nodes[b]:
			_link_if_clear(dn, rn)


## Nudge a node out of furniture (staying inside its room). INF if no free spot.
func _free_spot(p: Vector3, room: AABB) -> Vector3:
	var inner := room.grow(-0.45)
	for off in [Vector3.ZERO, Vector3(0, 0, 1.5), Vector3(0, 0, -1.5), Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0),
			Vector3(0, 0, 3.0), Vector3(0, 0, -3.0), Vector3(0, 1.2, 0), Vector3(1.5, 0, 1.5), Vector3(-1.5, 0, -1.5)]:
		var q: Vector3 = p + off
		if not inner.has_point(q):
			continue
		var blocked := false
		for sb in solids:
			if (sb as AABB).grow(0.5).has_point(q):
				blocked = true
				break
		if not blocked:
			return q
	return Vector3.INF


func segment_clear(a: Vector3, b: Vector3) -> bool:
	for sb in solids:
		if (sb as AABB).grow(0.35).intersects_segment(a, b):
			return false
	return true


func _link_if_clear(a: int, b: int) -> void:
	if segment_clear(nav_pos[a], nav_pos[b]):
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


## Room index containing a LOCAL point (-1 = outside the ship).
func room_at_local(p: Vector3) -> int:
	for i in rooms.size():
		if (rooms[i]["box"] as AABB).grow(0.05).has_point(p):
			return i
	return -1


func room_at(global_p: Vector3) -> int:
	return room_at_local(to_local(global_p))


func node_global(n: int) -> Vector3:
	return to_global(nav_pos[n])


## Closest graph node to a global point (prefers nodes in the same room).
func nearest_node(global_p: Vector3) -> int:
	var lp := to_local(global_p)
	var ri := room_at_local(lp)
	var best := -1
	var bd := INF
	for i in nav_pos.size():
		var d := (nav_pos[i] as Vector3).distance_squared_to(lp)
		if ri != -1 and int(nav_room[i]) != ri:
			d += 10000.0
		if d < bd:
			bd = d
			best = i
	return best


## A* over the graph. Returns node indices from start to goal (inclusive), or [] if unreachable.
func find_path(start: int, goal: int) -> Array:
	if start < 0 or goal < 0:
		return []
	var open: Array = [start]
	var came := {}
	var g := {start: 0.0}
	var f := {start: (nav_pos[start] as Vector3).distance_to(nav_pos[goal])}
	while not open.is_empty():
		var cur: int = open[0]
		var best_f: float = f[cur]
		for n in open:
			if float(f[n]) < best_f:
				best_f = f[n]
				cur = n
		if cur == goal:
			var path: Array = [cur]
			while came.has(cur):
				cur = came[cur]
				path.push_front(cur)
			return path
		open.erase(cur)
		for nb in nav_edges[cur]:
			var tg: float = float(g[cur]) + (nav_pos[cur] as Vector3).distance_to(nav_pos[nb])
			if not g.has(nb) or tg < float(g[nb]):
				came[nb] = cur
				g[nb] = tg
				f[nb] = tg + (nav_pos[nb] as Vector3).distance_to(nav_pos[goal])
				if not open.has(nb):
					open.append(nb)
	return []


func room_names() -> Array:
	var out: Array = []
	for r in rooms:
		if not out.has(r["name"]):
			out.append(r["name"])
	return out
