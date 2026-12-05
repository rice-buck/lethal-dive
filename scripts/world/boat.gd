class_name Boat
extends Node3D
## Home base: the salvage boat "QUOTA QUEEN". Bow points -Z, stern +Z. Deck surface at y = DECK_Y.
## Layout (stern to bow): diving bell on its A-frame + winch, cargo deck (port + starboard),
## drone landing pad, flare crate, wheelhouse with the helm, ship terminal and quota board.
## Collision is simple invisible boxes; visuals are procedural meshes (see MeshKit).

const DECK_Y := 1.5
const HALF_W := 4.0
const BOW_Z := -11.0
const STERN_Z := 11.0
const BOW_TIP_Z := -15.5
const CABIN_BACK_Z := -4.0
const CABIN_HALF_W := 3.0
const CABIN_H := 2.7
const GANGWAY_Z := Vector2(-3.2, -1.2)   # starboard gap that opens at the shore
const SHEAVE := Vector3(0.0, 8.0, 12.9)
const WINCH := Vector3(-2.75, 2.05, 10.05)

var world: World
var body: StaticBody3D
var bell: DivingBell
var cargo_root: Node3D
var loose_root: Node3D
var sailing := false

var _stern_gate: CollisionShape3D
var _gangway_gate: CollisionShape3D
var _gangway_chain: MeshInstance3D
var _cargo_slots: Array = []
var _cargo_items: Array = []
var _radar: Node3D
var _wheel: Node3D
var _drum: Node3D
var _sheave: Node3D
var _board: Label3D
var _board_t := 0.0
var _paint: MeshKit
var _metal: MeshKit


func build() -> void:
	name = "Boat"
	body = Geo.static_body(self, "Hull")
	_paint = MeshKit.new()
	_metal = MeshKit.new()

	_build_collision()
	_build_hull_visual()
	_build_deck_visual()
	_build_rails_visual()
	_build_cabin()
	_build_deck_props()
	_build_aframe()
	_build_cargo_area()

	_add_mesh(_paint.commit(), _std_mat(0.55, 0.0), "Paint")
	_add_mesh(_metal.commit(), _std_mat(0.35, 0.7), "Metal")

	cargo_root = Node3D.new()
	cargo_root.name = "Cargo"
	add_child(cargo_root)
	loose_root = Node3D.new()
	loose_root.name = "LooseItems"
	add_child(loose_root)

	bell = DivingBell.new()
	bell.world = world
	add_child(bell)
	var dock := Vector3(0, DECK_Y, STERN_Z + DivingBell.A + DivingBell.T)
	bell.build(self, dock, SHEAVE + Vector3(0, -0.35, 0))
	set_bell_docked(true)
	set_at_shore(false)


func spawn_point() -> Vector3:
	return Vector3(0, DECK_Y + 0.1, 2.0)


func contains_point(p: Vector3) -> bool:
	return absf(p.x) < HALF_W + 0.2 and p.z > BOW_Z - 0.5 and p.z < STERN_Z + 0.3 and p.y > DECK_Y - 0.6


# ------------------------------------------------------------------ helpers

func _std_mat(roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = roughness
	m.metallic = metallic
	return m


func _add_mesh(mesh: Mesh, mat: Material, node_name: String, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	(parent if parent != null else self).add_child(mi)
	return mi


func _box_shape(size: Vector3, pos: Vector3) -> CollisionShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return Geo.add_shape(body, s, pos)


func _xf(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), pos)


# ------------------------------------------------------------------ collision (invisible)

func _build_collision() -> void:
	var length := STERN_Z - BOW_Z
	var mid_z := (STERN_Z + BOW_Z) * 0.5
	_box_shape(Vector3(HALF_W * 2, 3.3, length), Vector3(0, -0.15, mid_z))
	# Invisible railings (tall so you can't jump overboard).
	var gate_h := 2.6
	var gy := DECK_Y + gate_h * 0.5
	_box_shape(Vector3(0.2, gate_h, length), Vector3(-HALF_W, gy, mid_z))
	var s1 := GANGWAY_Z.x - BOW_Z
	_box_shape(Vector3(0.2, gate_h, s1), Vector3(HALF_W, gy, BOW_Z + s1 * 0.5))
	var s2 := STERN_Z - GANGWAY_Z.y
	_box_shape(Vector3(0.2, gate_h, s2), Vector3(HALF_W, gy, GANGWAY_Z.y + s2 * 0.5))
	_box_shape(Vector3(HALF_W * 2, gate_h, 0.2), Vector3(0, gy, BOW_Z))
	_box_shape(Vector3(HALF_W - 1.0, gate_h, 0.2), Vector3(-(HALF_W + 1.0) * 0.5, gy, STERN_Z))
	_box_shape(Vector3(HALF_W - 1.0, gate_h, 0.2), Vector3((HALF_W + 1.0) * 0.5, gy, STERN_Z))
	_stern_gate = _box_shape(Vector3(2.0, gate_h, 0.2), Vector3(0, gy, STERN_Z - 0.1))
	_gangway_gate = _box_shape(Vector3(0.2, gate_h, GANGWAY_Z.y - GANGWAY_Z.x), Vector3(HALF_W, gy, (GANGWAY_Z.x + GANGWAY_Z.y) * 0.5))
	# Wheelhouse.
	var cy := DECK_Y + CABIN_H * 0.5
	var depth := CABIN_BACK_Z - BOW_Z
	var cmid := (CABIN_BACK_Z + BOW_Z) * 0.5
	_box_shape(Vector3(0.15, CABIN_H, depth), Vector3(-CABIN_HALF_W, cy, cmid))
	_box_shape(Vector3(0.15, CABIN_H, depth), Vector3(CABIN_HALF_W, cy, cmid))
	_box_shape(Vector3(CABIN_HALF_W * 2, CABIN_H, 0.15), Vector3(0, cy, BOW_Z + 0.3))
	var seg_w := CABIN_HALF_W - 0.8
	_box_shape(Vector3(seg_w, CABIN_H, 0.15), Vector3(-(0.8 + seg_w * 0.5), cy, CABIN_BACK_Z))
	_box_shape(Vector3(seg_w, CABIN_H, 0.15), Vector3(0.8 + seg_w * 0.5, cy, CABIN_BACK_Z))
	_box_shape(Vector3(1.6, 0.5, 0.15), Vector3(0, DECK_Y + CABIN_H - 0.25, CABIN_BACK_Z))
	_box_shape(Vector3(CABIN_HALF_W * 2 + 0.4, 0.2, depth + 0.6), Vector3(0, DECK_Y + CABIN_H + 0.1, cmid))
	_box_shape(Vector3(5.4, 1.0, 0.6), Vector3(0, DECK_Y + 0.5, BOW_Z + 0.75))         # console
	_box_shape(Vector3(0.8, 1.0, 1.4), Vector3(-CABIN_HALF_W + 0.5, DECK_Y + 0.5, -7.5))  # terminal desk
	_box_shape(Vector3(0.9, 0.95, 1.3), Vector3(CABIN_HALF_W - 0.55, DECK_Y + 0.47, -7.5))  # chart table
	_box_shape(Vector3(1.0, 0.6, 0.7), Vector3(2.9, DECK_Y + 0.3, -3.3))                # flare crate
	# Deck clutter.
	for z in [-0.5, 0.35]:
		var c := CylinderShape3D.new()
		c.radius = 0.33
		c.height = 0.95
		Geo.add_shape(body, c, Vector3(3.15, DECK_Y + 0.47, float(z)))
	_box_shape(Vector3(1.0, 0.9, 1.0), Vector3(3.0, DECK_Y + 0.45, 10.1))   # crates
	_box_shape(Vector3(1.3, 1.1, 1.0), WINCH + Vector3(0, -0.05, 0))        # winch


# ------------------------------------------------------------------ hull

func _w(z: float) -> float:
	if z >= -6.0:
		return HALF_W
	var u := clampf((-6.0 - z) / (-6.0 - BOW_TIP_Z), 0.0, 1.0)
	return HALF_W * sqrt(maxf(1.0 - u * u, 0.0))


func _keel(z: float) -> float:
	var u := clampf((-8.0 - z) / (-8.0 - BOW_TIP_Z), 0.0, 1.0)
	return lerpf(-1.8, 0.3, pow(u, 1.6))


func _sheer(z: float) -> float:
	var u := clampf((-4.0 - z) / (-4.0 - BOW_TIP_Z), 0.0, 1.0)
	return DECK_Y + 0.9 * u * u


func _build_hull_visual() -> void:
	var k := MeshKit.new()
	var fy := [0.0, 0.22, 0.48, 0.7, 0.88, 1.0]
	var fx := [1.0, 1.0, 0.98, 0.9, 0.62, 0.0]
	var stations: Array = []
	var z := STERN_Z
	while z > BOW_TIP_Z + 0.01:
		stations.append(z)
		z -= 1.0 if z > -5.0 else 0.75
	stations.append(BOW_TIP_Z)
	var prev: Array = []
	for si in stations.size():
		var sz: float = stations[si]
		var w := _w(sz)
		var top := _sheer(sz) + 0.15
		var keel := _keel(sz)
		var ring: Array = []
		for r in fy.size():
			ring.append(Vector3(w * float(fx[r]), top + (keel - top) * float(fy[r]), sz))
		if si > 0:
			var bow_hint := -0.6 if sz < -6.0 else 0.0
			for side in [-1.0, 1.0]:
				var sg: float = side
				for r in fy.size() - 1:
					var a: Vector3 = prev[r]
					var b: Vector3 = prev[r + 1]
					var c: Vector3 = ring[r + 1]
					var d: Vector3 = ring[r]
					a.x *= sg
					b.x *= sg
					c.x *= sg
					d.x *= sg
					var hint := Vector3(sg, 0.4 - float(r) * 0.25, bow_hint)
					k.flat_tri(a, b, c, hint, Color.WHITE)
					k.flat_tri(a, c, d, hint, Color.WHITE)
		else:
			# Transom (flat stern face).
			var center := Vector3(0, (top + keel) * 0.5, sz)
			for side in [-1.0, 1.0]:
				var sg2: float = side
				for r in fy.size() - 1:
					var p0: Vector3 = ring[r]
					var p1: Vector3 = ring[r + 1]
					p0.x *= sg2
					p1.x *= sg2
					k.flat_tri(center, p0, p1, Vector3.BACK, Color.WHITE)
		prev = ring
	_add_mesh(k.commit(), Shaders.hull(), "HullMesh")

	# Bulwark inner face + gunwale cap (paint kit).
	var cap_c := Color(0.55, 0.38, 0.22)
	var inner_c := Color(0.92, 0.92, 0.9)
	for si in stations.size() - 1:
		var z0: float = stations[si]
		var z1: float = stations[si + 1]
		var w0 := _w(z0)
		var w1 := _w(z1)
		var t0 := _sheer(z0) + 0.15
		var t1 := _sheer(z1) + 0.15
		var d0 := DECK_Y if z0 > BOW_Z else _sheer(z0) - 0.1
		var d1 := DECK_Y if z1 > BOW_Z else _sheer(z1) - 0.1
		for side in [-1.0, 1.0]:
			var sg: float = side
			var i0 := Vector3(sg * maxf(w0 - 0.12, 0.0), 0, z0)
			var i1 := Vector3(sg * maxf(w1 - 0.12, 0.0), 0, z1)
			_paint.quad(Vector3(i0.x, d0, z0), Vector3(i1.x, d1, z1), Vector3(i1.x, t1, z1), Vector3(i0.x, t0, z0), Vector3(-sg, 0, 0), inner_c)
			_paint.quad(Vector3(i0.x, t0, z0), Vector3(i1.x, t1, z1), Vector3(sg * w1, t1, z1), Vector3(sg * w0, t0, z0), Vector3.UP, cap_c)
	# Name boards.
	for side in [-1.0, 1.0]:
		var sg3: float = side
		Geo.label(self, "QUOTA QUEEN", Vector3(sg3 * (_w(-8.0) + 0.03), 0.95, -8.0), 64, Color(0.95, 0.95, 0.9), Vector3(0, 90.0 * sg3, 0), 0.008)
	Geo.label(self, "QUOTA QUEEN\nport marlow", Vector3(0, 0.6, STERN_Z + 0.03), 56, Color(0.95, 0.95, 0.9), Vector3.ZERO, 0.007)
	# Fenders hanging over the sides.
	for side in [-1.0, 1.0]:
		var sg4: float = side
		for fz in [-6.0, -1.0, 4.0, 9.0]:
			var fp := Vector3(sg4 * (HALF_W + 0.17), 0.75, float(fz))
			_paint.cylinder(0.16, 0.16, 0.6, _xf(fp), Color(0.95, 0.95, 0.95), 10)
			_paint.sphere(0.16, _xf(fp + Vector3(0, 0.3, 0)), Color(0.95, 0.95, 0.95), 4, 10)
			_paint.sphere(0.16, _xf(fp - Vector3(0, 0.3, 0)), Color(0.95, 0.95, 0.95), 4, 10)
			_paint.rod(fp + Vector3(0, 0.45, 0), Vector3(sg4 * HALF_W, DECK_Y + 0.15, float(fz)), 0.015, 0.015, Color(0.6, 0.5, 0.3), 4)


func _build_deck_visual() -> void:
	var k := MeshKit.new()
	k.box(Vector3(HALF_W * 2 - 0.24, 0.04, STERN_Z - BOW_Z), _xf(Vector3(0, DECK_Y - 0.015, (STERN_Z + BOW_Z) * 0.5)), Color.WHITE)
	# Raised foredeck in front of the wheelhouse.
	var z := BOW_Z
	while z > BOW_TIP_Z + 0.6:
		var z1 := z - 0.75
		var w0 := maxf(_w(z) - 0.12, 0.0)
		var w1 := maxf(_w(z1) - 0.12, 0.0)
		k.quad(Vector3(-w0, _sheer(z) - 0.1, z), Vector3(w0, _sheer(z) - 0.1, z), Vector3(w1, _sheer(z1) - 0.1, z1), Vector3(-w1, _sheer(z1) - 0.1, z1), Vector3.UP, Color.WHITE)
		z = z1
	_add_mesh(k.commit(), Shaders.planks(), "Deck")


func _build_rails_visual() -> void:
	var steel := Color(0.82, 0.84, 0.86)
	var segs := [
		[Vector3(-HALF_W + 0.06, 0, BOW_Z), Vector3(-HALF_W + 0.06, 0, STERN_Z)],
		[Vector3(HALF_W - 0.06, 0, BOW_Z), Vector3(HALF_W - 0.06, 0, GANGWAY_Z.x)],
		[Vector3(HALF_W - 0.06, 0, GANGWAY_Z.y), Vector3(HALF_W - 0.06, 0, STERN_Z)],
		[Vector3(-HALF_W, 0, STERN_Z - 0.06), Vector3(-1.0, 0, STERN_Z - 0.06)],
		[Vector3(1.0, 0, STERN_Z - 0.06), Vector3(HALF_W, 0, STERN_Z - 0.06)],
	]
	for sgm in segs:
		var a: Vector3 = sgm[0]
		var b: Vector3 = sgm[1]
		var top := DECK_Y + 1.05
		_metal.rod(Vector3(a.x, top, a.z), Vector3(b.x, top, b.z), 0.03, 0.03, steel, 6)
		_metal.rod(Vector3(a.x, top - 0.5, a.z), Vector3(b.x, top - 0.5, b.z), 0.02, 0.02, steel, 5)
		var posts := maxi(int(a.distance_to(b) / 1.6), 1)
		for i in posts + 1:
			var p := a.lerp(b, float(i) / float(posts))
			_metal.rod(Vector3(p.x, DECK_Y, p.z), Vector3(p.x, top, p.z), 0.025, 0.025, steel, 5)
	# Gangway chain (hidden at the shore).
	var gk := MeshKit.new()
	var gz := (GANGWAY_Z.x + GANGWAY_Z.y) * 0.5
	for i in 9:
		var t := float(i) / 8.0
		var zz := lerpf(GANGWAY_Z.x, GANGWAY_Z.y, t)
		var sag := sin(t * PI) * 0.18
		gk.torus(0.05, 0.012, _xf(Vector3(HALF_W - 0.06, DECK_Y + 0.95 - sag, zz), Vector3(90 if i % 2 == 0 else 0, 0, 0)), Color(0.95, 0.75, 0.1), 8, 4)
	gk.box(Vector3(0.02, 0.18, 0.3), _xf(Vector3(HALF_W - 0.04, DECK_Y + 0.7, gz)), Color(0.9, 0.15, 0.1))
	_gangway_chain = _add_mesh(gk.commit(), _std_mat(0.4, 0.5), "GangwayChain")


func _build_cabin() -> void:
	var white := Color(0.94, 0.94, 0.92)
	var trim := Color(0.08, 0.2, 0.32)
	var frame := Color(0.15, 0.17, 0.2)
	var depth := CABIN_BACK_Z - BOW_Z
	var cmid := (CABIN_BACK_Z + BOW_Z) * 0.5
	var y_low := DECK_Y + 1.0
	var y_win := DECK_Y + 1.85
	var glass := MeshKit.new()
	var front_z := BOW_Z + 0.3
	# Side walls: lower panel, upper panel, window posts and glass.
	for side in [-1.0, 1.0]:
		var sx: float = side * CABIN_HALF_W
		_paint.box(Vector3(0.14, 1.0, depth), _xf(Vector3(sx, DECK_Y + 0.5, cmid)), white)
		_paint.box(Vector3(0.14, CABIN_H - 1.85, depth), _xf(Vector3(sx, y_win + (CABIN_H - 1.85) * 0.5, cmid)), white)
		_paint.box(Vector3(0.16, 0.08, depth), _xf(Vector3(sx, y_low, cmid)), trim)
		for pz in [BOW_Z + 0.35, -9.0, -7.2, -5.4, CABIN_BACK_Z]:
			_paint.box(Vector3(0.16, 0.85, 0.18), _xf(Vector3(sx, y_low + 0.425, float(pz))), frame)
		glass.box(Vector3(0.03, 0.85, depth), _xf(Vector3(sx, y_low + 0.425, cmid)), Color(0.5, 0.75, 0.85, 0.35))
	# Front wall with three big windows.
	_paint.box(Vector3(CABIN_HALF_W * 2, 1.0, 0.14), _xf(Vector3(0, DECK_Y + 0.5, front_z)), white)
	_paint.box(Vector3(CABIN_HALF_W * 2, CABIN_H - 1.85, 0.14), _xf(Vector3(0, y_win + (CABIN_H - 1.85) * 0.5, front_z)), white)
	for px in [-CABIN_HALF_W, -1.0, 1.0, CABIN_HALF_W]:
		_paint.box(Vector3(0.2, 0.85, 0.16), _xf(Vector3(float(px), y_low + 0.425, front_z)), frame)
	glass.box(Vector3(CABIN_HALF_W * 2, 0.85, 0.03), _xf(Vector3(0, y_low + 0.425, front_z)), Color(0.5, 0.75, 0.85, 0.35))
	# Back wall with the door.
	var seg_w := CABIN_HALF_W - 0.8
	for side in [-1.0, 1.0]:
		var cx: float = side * (0.8 + seg_w * 0.5)
		_paint.box(Vector3(seg_w, CABIN_H, 0.14), _xf(Vector3(cx, DECK_Y + CABIN_H * 0.5, CABIN_BACK_Z)), white)
		_paint.box(Vector3(0.7, 0.5, 0.05), _xf(Vector3(cx, DECK_Y + 2.0, CABIN_BACK_Z + 0.08)), Color(0.5, 0.75, 0.85))
	_paint.box(Vector3(1.6, 0.5, 0.14), _xf(Vector3(0, DECK_Y + CABIN_H - 0.25, CABIN_BACK_Z)), white)
	for side in [-1.0, 1.0]:
		_paint.box(Vector3(0.1, CABIN_H - 0.5, 0.2), _xf(Vector3(float(side) * 0.85, DECK_Y + (CABIN_H - 0.5) * 0.5, CABIN_BACK_Z)), trim)
	_paint.box(Vector3(1.8, 0.1, 0.2), _xf(Vector3(0, DECK_Y + CABIN_H - 0.5, CABIN_BACK_Z)), trim)
	# Roof with overhang, roof rail, mast.
	var roof_y := DECK_Y + CABIN_H + 0.1
	_paint.box(Vector3(CABIN_HALF_W * 2 + 0.5, 0.2, depth + 0.8), _xf(Vector3(0, roof_y, cmid)), trim)
	_paint.box(Vector3(CABIN_HALF_W * 2 + 0.52, 0.06, depth + 0.82), _xf(Vector3(0, roof_y - 0.12, cmid)), white)
	for side in [-1.0, 1.0]:
		var rx: float = side * (CABIN_HALF_W + 0.1)
		_metal.rod(Vector3(rx, roof_y + 0.5, BOW_Z), Vector3(rx, roof_y + 0.5, CABIN_BACK_Z + 0.3), 0.025, 0.025, Color(0.82, 0.84, 0.86), 5)
		for pz in [BOW_Z, -7.5, CABIN_BACK_Z + 0.3]:
			_metal.rod(Vector3(rx, roof_y, float(pz)), Vector3(rx, roof_y + 0.5, float(pz)), 0.025, 0.025, Color(0.82, 0.84, 0.86), 5)
	var mast_base := Vector3(0, roof_y + 0.1, -6.0)
	_metal.rod(mast_base, mast_base + Vector3(0, 3.2, 0), 0.08, 0.05, Color(0.85, 0.85, 0.85), 8)
	_metal.rod(mast_base + Vector3(-0.8, 2.3, 0), mast_base + Vector3(0.8, 2.3, 0), 0.03, 0.03, Color(0.85, 0.85, 0.85), 5)
	_metal.rod(mast_base + Vector3(0.4, 0, 0.5), mast_base + Vector3(0.4, 1.8, 0.5), 0.015, 0.008, Color(0.2, 0.2, 0.2), 4)
	_paint.cylinder(0.12, 0.02, 0.35, _xf(mast_base + Vector3(-0.5, 0.25, -2.5), Vector3(-90, 0, 0)), Color(0.85, 0.85, 0.85), 8)   # horn
	_metal.cylinder(0.22, 0.25, 0.3, _xf(Vector3(1.6, roof_y + 0.3, BOW_Z + 0.6), Vector3(-80, 0, 0)), Color(0.2, 0.2, 0.22), 10)  # searchlight
	# Radar (spins).
	_radar = Node3D.new()
	_radar.position = mast_base + Vector3(0, 3.3, 0)
	add_child(_radar)
	var rk := MeshKit.new()
	rk.box(Vector3(1.6, 0.12, 0.18), Transform3D.IDENTITY, Color(0.92, 0.92, 0.9))
	rk.cylinder(0.06, 0.06, 0.2, _xf(Vector3(0, -0.12, 0)), Color(0.3, 0.3, 0.3), 6)
	_add_mesh(rk.commit(), _std_mat(0.4, 0.2), "Radar", _radar)
	# Navigation lights.
	Geo.sphere(self, 0.08, Vector3(-CABIN_HALF_W - 0.12, roof_y - 0.05, BOW_Z + 0.4), Color(1.0, 0.1, 0.1), false, -1.0, false, 4.0)
	Geo.sphere(self, 0.08, Vector3(CABIN_HALF_W + 0.12, roof_y - 0.05, BOW_Z + 0.4), Color(0.1, 1.0, 0.2), false, -1.0, false, 4.0)
	Geo.sphere(self, 0.07, mast_base + Vector3(0, 3.0, 0.15), Color(1.0, 1.0, 0.9), false, -1.0, false, 4.0)
	_add_mesh(glass.commit(), _glass_mat(), "Windows")

	# --- Interior ---
	var console_z := BOW_Z + 0.75
	_paint.box(Vector3(5.4, 1.0, 0.6), _xf(Vector3(0, DECK_Y + 0.5, console_z)), Color(0.22, 0.24, 0.27))
	_paint.box(Vector3(5.4, 0.08, 0.75), _xf(Vector3(0, DECK_Y + 1.05, console_z + 0.03), Vector3(-15, 0, 0)), Color(0.16, 0.17, 0.2))
	Geo.box(self, Vector3(0.7, 0.42, 0.04), Vector3(-1.4, DECK_Y + 1.38, console_z - 0.18), Color(0.15, 0.9, 0.55), false, Vector3(-15, 0, 0), false, 1.6)   # sonar
	Geo.box(self, Vector3(0.7, 0.42, 0.04), Vector3(1.4, DECK_Y + 1.38, console_z - 0.18), Color(0.2, 0.55, 1.0), false, Vector3(-15, 0, 0), false, 1.6)    # chart plotter
	for gx in [-0.7, -0.45, 0.45, 0.7]:
		_paint.cylinder(0.06, 0.06, 0.03, _xf(Vector3(float(gx), DECK_Y + 1.12, console_z + 0.2), Vector3(-15 + 90, 0, 0)), Color(0.95, 0.95, 0.9), 10)
	for lx in [0.9, 1.05]:
		_metal.rod(Vector3(float(lx), DECK_Y + 1.08, console_z + 0.15), Vector3(float(lx), DECK_Y + 1.35, console_z + 0.28), 0.015, 0.015, Color(0.6, 0.6, 0.62), 4)
		_paint.sphere(0.035, _xf(Vector3(float(lx), DECK_Y + 1.36, console_z + 0.29)), Color(0.85, 0.15, 0.1), 3, 6)
	# Helm wheel (spins while sailing).
	_wheel = Node3D.new()
	_wheel.position = Vector3(0, DECK_Y + 1.3, console_z + 0.45)
	add_child(_wheel)
	var wk := MeshKit.new()
	wk.torus(0.36, 0.03, _xf(Vector3.ZERO, Vector3(90, 0, 0)), Color(0.55, 0.35, 0.18), 20, 6)
	for i in 8:
		var a := TAU * float(i) / 8.0
		wk.rod(Vector3.ZERO, Vector3(cos(a), sin(a), 0) * 0.46, 0.018, 0.022, Color(0.5, 0.32, 0.16), 5)
	wk.cylinder(0.07, 0.07, 0.12, _xf(Vector3.ZERO, Vector3(90, 0, 0)), Color(0.75, 0.6, 0.25), 10)
	_add_mesh(wk.commit(), _std_mat(0.5, 0.1), "Wheel", _wheel)
	_metal.rod(Vector3(0, DECK_Y + 1.3, console_z + 0.1), Vector3(0, DECK_Y + 1.3, console_z + 0.42), 0.03, 0.03, Color(0.5, 0.5, 0.5), 6)
	Interactable.make(self, Vector3(1.4, 1.4, 0.9), Vector3(0, DECK_Y + 1.2, BOW_Z + 1.4), "",
		world.helm_use, world.helm_prompt, "Helm").key = "helm"
	# Captain's chair.
	_metal.cylinder(0.05, 0.05, 0.6, _xf(Vector3(0, DECK_Y + 0.3, -8.7)), Color(0.4, 0.4, 0.42), 6)
	_paint.box(Vector3(0.55, 0.1, 0.5), _xf(Vector3(0, DECK_Y + 0.62, -8.7)), Color(0.45, 0.12, 0.1))
	_paint.box(Vector3(0.55, 0.55, 0.08), _xf(Vector3(0, DECK_Y + 0.92, -8.45), Vector3(10, 0, 0)), Color(0.45, 0.12, 0.1))
	# Ship terminal (store + drone orders): desk + computer.
	var tx := -CABIN_HALF_W + 0.5
	_paint.box(Vector3(0.8, 1.0, 1.4), _xf(Vector3(tx, DECK_Y + 0.5, -7.5)), Color(0.3, 0.3, 0.32))
	_build_terminal_computer(tx)
	Interactable.make(self, Vector3(1.0, 1.3, 1.5), Vector3(-CABIN_HALF_W + 0.8, DECK_Y + 1.1, -7.5), "E: Use ship terminal",
		world.open_terminal, Callable(), "Ship terminal")
	var term := get_child(get_child_count() - 1) as Interactable
	term.key = "terminal"
	term.local_only = true
	# Chart table + quota board.
	var chx := CABIN_HALF_W - 0.55
	_paint.box(Vector3(0.9, 0.95, 1.3), _xf(Vector3(chx, DECK_Y + 0.47, -7.5)), Color(0.45, 0.32, 0.2))
	_paint.box(Vector3(0.7, 0.01, 1.0), _xf(Vector3(chx, DECK_Y + 0.955, -7.5), Vector3(0, 8, 0)), Color(0.92, 0.88, 0.75))
	_paint.cylinder(0.05, 0.045, 0.1, _xf(Vector3(chx - 0.2, DECK_Y + 1.0, -7.0)), Color(0.95, 0.95, 0.92), 10)
	_build_status_screen()
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.88, 0.7)
	lamp.omni_range = 7.0
	lamp.light_energy = 1.0
	lamp.position = Vector3(0, DECK_Y + CABIN_H - 0.3, cmid)
	add_child(lamp)
	_paint.cylinder(0.15, 0.2, 0.12, _xf(Vector3(0, DECK_Y + CABIN_H - 0.12, cmid)), Color(0.95, 0.9, 0.7), 10)


## A chunky late-80s computer: CRT monitor on a base unit with a floppy drive, beige keyboard.
func _build_terminal_computer(tx: float) -> void:
	var beige := Color(0.8, 0.77, 0.68)
	var k := MeshKit.new()
	var z := -7.5
	var y0 := DECK_Y + 1.0
	k.box(Vector3(0.5, 0.14, 0.62), _xf(Vector3(tx - 0.02, y0 + 0.07, z)), beige)                     # base unit
	k.box(Vector3(0.01, 0.025, 0.22), _xf(Vector3(tx + 0.23, y0 + 0.08, z - 0.14)), Color(0.1, 0.1, 0.1))  # floppy slot
	k.box(Vector3(0.012, 0.02, 0.02), _xf(Vector3(tx + 0.235, y0 + 0.08, z + 0.2)), Color(0.9, 0.2, 0.1))   # HDD LED
	k.box(Vector3(0.44, 0.44, 0.5), _xf(Vector3(tx - 0.02, y0 + 0.37, z)), beige)                        # CRT body
	k.box(Vector3(0.3, 0.32, 0.4), _xf(Vector3(tx - 0.24, y0 + 0.36, z)), beige.darkened(0.08))          # tube back
	k.box(Vector3(0.04, 0.46, 0.52), _xf(Vector3(tx + 0.2, y0 + 0.37, z)), beige.lightened(0.05))        # bezel
	k.box(Vector3(0.04, 0.05, 0.1), _xf(Vector3(tx + 0.21, y0 + 0.17, z + 0.18)), Color(0.55, 0.52, 0.45))  # badge
	# Keyboard with key rows.
	k.box(Vector3(0.22, 0.035, 0.52), _xf(Vector3(tx + 0.4, y0 + 0.02, z), Vector3(0, 0, -6)), beige)
	for row in 4:
		for col in 12:
			k.box(Vector3(0.03, 0.016, 0.032), _xf(Vector3(tx + 0.32 + row * 0.042, y0 + 0.045 - row * 0.004, z - 0.23 + col * 0.042)), Color(0.62, 0.6, 0.53) if (row + col) % 5 else Color(0.5, 0.48, 0.42))
	_add_mesh(k.commit(), _std_mat(0.7, 0.0), "TerminalComputer")
	var ui := StatusScreen.new()
	ui.setup(world, "term")
	var sc := Retro.screen(self, Vector2i(320, 240), ui, 0.5)
	var q := Retro.quad(0.42, 0.32, sc[1])
	q.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(tx + 0.221, y0 + 0.38, z))
	add_child(q)


## The big retro status CRT hanging from the wheelhouse ceiling, facing you as you walk in.
func _build_status_screen() -> void:
	var sz := Vector2(1.5, 0.78)
	var pos := Vector3(0, DECK_Y + CABIN_H - 0.62, BOW_Z + 1.05)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-14.0))
	var k := MeshKit.new()
	var beige := Color(0.78, 0.75, 0.66)
	k.box(Vector3(sz.x + 0.16, sz.y + 0.16, 0.12), Transform3D(tilt, pos + tilt * Vector3(0, 0, -0.07)), beige)
	k.box(Vector3(sz.x - 0.2, sz.y - 0.2, 0.42), Transform3D(tilt, pos + tilt * Vector3(0, 0, -0.32)), beige.darkened(0.1))   # tube housing
	k.box(Vector3(0.18, 0.05, 0.05), Transform3D(tilt, pos + tilt * Vector3(sz.x * 0.5 - 0.12, -sz.y * 0.5 - 0.05, 0.0)), Color(0.15, 0.15, 0.15))
	k.box(Vector3(0.04, 0.04, 0.012), Transform3D(tilt, pos + tilt * Vector3(sz.x * 0.5 - 0.3, -sz.y * 0.5 - 0.045, 0.0)), Color(0.2, 1.0, 0.3))   # power LED
	for sx in [-0.5, 0.5]:
		k.rod(pos + Vector3(float(sx), 0.25, -0.3), Vector3(float(sx), DECK_Y + CABIN_H, pos.z - 0.3), 0.025, 0.025, Color(0.25, 0.25, 0.27), 5)
	_add_mesh(k.commit(), _std_mat(0.6, 0.0), "StatusMonitor")
	var ui := StatusScreen.new()
	ui.setup(world, "ship")
	var sc := Retro.screen(self, Vector2i(640, 330), ui, 0.45)
	var q := Retro.quad(sz.x, sz.y, sc[1])
	q.transform = Transform3D(tilt, pos + tilt * Vector3(0, 0, -0.005))
	add_child(q)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.35, 1.0, 0.55)
	glow.light_energy = 0.35
	glow.omni_range = 2.5
	glow.position = pos + Vector3(0, -0.3, 0.6)
	add_child(glow)


## Where drone deliveries land (top of the pad on the deck).
func pad_position() -> Vector3:
	return to_global(Vector3(-2.2, DECK_Y + 0.02, -1.8))


func _glass_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic = 0.3
	return m


func _build_deck_props() -> void:
	# Drone landing pad (terminal orders are delivered here: see Delivery).
	var pad := Vector3(-2.2, DECK_Y + 0.02, -1.8)
	_paint.cylinder(1.5, 1.5, 0.02, _xf(pad), Color(0.2, 0.21, 0.23), 24)
	_metal.torus(1.45, 0.04, _xf(pad + Vector3(0, 0.01, 0)), Color(0.95, 0.75, 0.1), 24, 4)
	_paint.box(Vector3(0.14, 0.03, 1.2), _xf(pad + Vector3(-0.4, 0.01, 0)), Color.WHITE)
	_paint.box(Vector3(0.14, 0.03, 1.2), _xf(pad + Vector3(0.4, 0.01, 0)), Color.WHITE)
	_paint.box(Vector3(0.8, 0.03, 0.14), _xf(pad + Vector3(0, 0.01, 0)), Color.WHITE)
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		Geo.sphere(self, 0.05, pad + Vector3(cos(a) * 1.45, 0.05, sin(a) * 1.45), Color(1.0, 0.6, 0.1), false, -1.0, false, 3.0)

	# Flare crate with the lid propped open.
	var crate := Vector3(2.9, DECK_Y + 0.3, -3.3)
	_paint.box(Vector3(1.0, 0.6, 0.7), _xf(crate), Color(0.72, 0.13, 0.1))
	_paint.box(Vector3(1.04, 0.06, 0.74), _xf(crate + Vector3(0, -0.2, 0)), Color(0.5, 0.08, 0.06))
	_paint.box(Vector3(1.02, 0.05, 0.72), _xf(crate + Vector3(0, 0.45, -0.38), Vector3(-75, 0, 0)), Color(0.72, 0.13, 0.1))
	for i in 6:
		_paint.rod(crate + Vector3(-0.35 + i * 0.14, 0.1, -0.1), crate + Vector3(-0.3 + i * 0.14, 0.34, 0.1), 0.03, 0.03, Color(0.85, 0.1, 0.08), 6)
	Interactable.make(self, Vector3(1.1, 0.9, 0.9), crate + Vector3(0, 0.1, 0), "",
		world.take_flare, world.flare_prompt, "Flare crate").key = "flares"

	# Life rings on the wheelhouse back wall.
	var stripes := [Color(1.0, 0.45, 0.1), Color(0.95, 0.95, 0.95)]
	for side in [-1.0, 1.0]:
		_paint.striped_torus(0.32, 0.08, _xf(Vector3(float(side) * 2.0, DECK_Y + 1.5, CABIN_BACK_Z + 0.17), Vector3(90, 0, 0)), stripes, 8, 8)
	# Fuel drums.
	for dz in [-0.5, 0.35]:
		var dp := Vector3(3.15, DECK_Y + 0.47, float(dz))
		_paint.cylinder(0.32, 0.32, 0.92, _xf(dp), Color(0.2, 0.35, 0.65) if dz < 0.0 else Color(0.75, 0.2, 0.12), 14)
		_metal.torus(0.325, 0.02, _xf(dp + Vector3(0, 0.15, 0)), Color(0.5, 0.5, 0.5), 14, 4)
		_metal.torus(0.325, 0.02, _xf(dp + Vector3(0, -0.15, 0)), Color(0.5, 0.5, 0.5), 14, 4)
	# Crates at the starboard stern corner.
	var cr := Vector3(3.0, DECK_Y + 0.25, 10.1)
	_paint.box(Vector3(1.0, 0.5, 1.0), _xf(cr), Color(0.6, 0.45, 0.26))
	_paint.box(Vector3(0.7, 0.4, 0.7), _xf(cr + Vector3(0.05, 0.45, 0.05), Vector3(0, 18, 0)), Color(0.55, 0.4, 0.22))
	# Coiled rope + bollards.
	for r in 4:
		_paint.torus(0.32 - r * 0.02, 0.035, _xf(Vector3(-3.1, DECK_Y + 0.04 + r * 0.06, 0.4)), Color(0.75, 0.62, 0.4), 16, 5)
	for side in [-1.0, 1.0]:
		for bz in [-2.0, 4.0]:
			var bp := Vector3(float(side) * 3.55, DECK_Y, float(bz))
			_metal.cylinder(0.08, 0.08, 0.3, _xf(bp + Vector3(0, 0.15, -0.12)), Color(0.25, 0.25, 0.27), 8)
			_metal.cylinder(0.08, 0.08, 0.3, _xf(bp + Vector3(0, 0.15, 0.12)), Color(0.25, 0.25, 0.27), 8)
	# Flag at the stern.
	var pole := Vector3(3.7, DECK_Y, 10.75)
	_metal.rod(pole, pole + Vector3(0, 3.4, 0), 0.03, 0.02, Color(0.85, 0.85, 0.85), 6)
	var flag := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.1, 0.65)
	qm.subdivide_width = 10
	qm.subdivide_depth = 4
	flag.mesh = qm
	flag.material_override = Shaders.flag(Color(0.95, 0.75, 0.1), Color(0.08, 0.15, 0.32))
	flag.position = pole + Vector3(0.0, 3.05, 0.55)
	flag.rotation_degrees = Vector3(0, -90, 0)
	add_child(flag)
	# Deck lamp by the wheelhouse door.
	var dl := OmniLight3D.new()
	dl.light_color = Color(1.0, 0.85, 0.6)
	dl.omni_range = 6.0
	dl.light_energy = 0.6
	dl.position = Vector3(0, DECK_Y + 2.5, CABIN_BACK_Z + 0.4)
	add_child(dl)


func _build_aframe() -> void:
	var yellow := Color(0.95, 0.65, 0.08)
	var top_z := STERN_Z + 0.6
	for side in [-1.0, 1.0]:
		var sx: float = side
		var foot := Vector3(sx * 1.75, DECK_Y, STERN_Z - 1.6)
		var top := Vector3(sx * 1.5, 8.0, top_z)
		_paint.rod(foot, top, 0.14, 0.12, yellow, 8)
		_paint.box(Vector3(0.45, 0.12, 0.45), _xf(foot + Vector3(0, 0.06, 0)), Color(0.3, 0.3, 0.32))
		var ram0 := Vector3(sx * 1.75, DECK_Y + 0.1, STERN_Z - 3.2)
		var ram1 := foot.lerp(top, 0.45)
		_metal.rod(ram0, ram0.lerp(ram1, 0.55), 0.07, 0.07, Color(0.3, 0.3, 0.32), 8)
		_metal.rod(ram0.lerp(ram1, 0.5), ram1, 0.04, 0.04, Color(0.85, 0.85, 0.88), 8)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.15
		cyl.height = foot.distance_to(top)
		cs.shape = cyl
		cs.transform = Transform3D(MeshKit.basis_y(top - foot), (foot + top) * 0.5)
		body.add_child(cs)
	_paint.rod(Vector3(-1.6, 8.0, top_z), Vector3(1.6, 8.0, top_z), 0.15, 0.15, yellow, 8)
	_paint.box(Vector3(0.3, 0.3, SHEAVE.z - top_z + 0.4), _xf(Vector3(0, 8.15, (top_z + SHEAVE.z) * 0.5)), yellow)
	for side in [-1.0, 1.0]:
		_paint.box(Vector3(0.05, 0.6, 0.5), _xf(Vector3(float(side) * 0.15, 7.95, SHEAVE.z)), yellow)
	# Sheave (pulley) — spins with the cable.
	_sheave = Node3D.new()
	_sheave.position = SHEAVE
	add_child(_sheave)
	var sk := MeshKit.new()
	sk.cylinder(0.25, 0.25, 0.12, _xf(Vector3.ZERO, Vector3(0, 0, 90)), Color(0.3, 0.3, 0.32), 14)
	sk.box(Vector3(0.14, 0.4, 0.05), Transform3D.IDENTITY, Color(0.9, 0.9, 0.9))
	_add_mesh(sk.commit(), _std_mat(0.4, 0.6), "Sheave", _sheave)
	# Winch drum on the port side — spins with the cable.
	_paint.box(Vector3(0.1, 1.0, 0.9), _xf(WINCH + Vector3(-0.6, -0.05, 0)), Color(0.25, 0.27, 0.3))
	_paint.box(Vector3(0.1, 1.0, 0.9), _xf(WINCH + Vector3(0.6, -0.05, 0)), Color(0.25, 0.27, 0.3))
	_paint.box(Vector3(1.3, 0.12, 1.0), _xf(WINCH + Vector3(0, -0.5, 0)), Color(0.2, 0.21, 0.23))
	_paint.box(Vector3(0.4, 0.35, 0.5), _xf(WINCH + Vector3(-0.85, -0.3, 0)), Color(0.85, 0.55, 0.08))   # motor
	_drum = Node3D.new()
	_drum.position = WINCH
	add_child(_drum)
	var dk := MeshKit.new()
	dk.cylinder(0.32, 0.32, 1.05, _xf(Vector3.ZERO, Vector3(0, 0, 90)), Color(0.35, 0.36, 0.38), 14)
	for i in 6:
		dk.torus(0.33, 0.03, _xf(Vector3(-0.4 + i * 0.16, 0, 0), Vector3(0, 0, 90)), Color(0.12, 0.12, 0.12), 14, 4)
	dk.box(Vector3(1.1, 0.06, 0.06), _xf(Vector3(0, 0.33, 0)), Color(0.9, 0.75, 0.1))
	_add_mesh(dk.commit(), _std_mat(0.45, 0.5), "Drum", _drum)
	_metal.rod(WINCH + Vector3(0, 0.33, 0), SHEAVE + Vector3(0, 0.25, 0), 0.03, 0.03, Color(0.12, 0.12, 0.12), 5)
	# Floodlight on the A-frame for the bell well.
	var flood := SpotLight3D.new()
	flood.light_color = Color(1.0, 0.92, 0.75)
	flood.spot_range = 22.0
	flood.spot_angle = 38.0
	flood.light_energy = 1.6
	flood.position = Vector3(0, 7.7, top_z - 0.2)
	flood.rotation_degrees = Vector3(-80, 0, 0)
	add_child(flood)
	Geo.sphere(self, 0.12, Vector3(0, 7.75, top_z - 0.2), Color(1.0, 0.95, 0.8), false, -1.0, false, 3.0)


func _build_cargo_area() -> void:
	var plate := Color(0.36, 0.38, 0.4)
	for zone_x in [-2.4, 2.4]:
		var zx: float = zone_x
		_metal.box(Vector3(2.3, 0.03, 8.7), _xf(Vector3(zx, DECK_Y + 0.01, 5.25)), plate)
		# hazard stripes along the edges
		for i in 22:
			var c := Color(0.95, 0.75, 0.1) if i % 2 == 0 else Color(0.1, 0.1, 0.1)
			var zz := 0.95 + i * 0.4
			_paint.box(Vector3(0.1, 0.035, 0.4), _xf(Vector3(zx - 1.12, DECK_Y + 0.02, zz)), c)
			_paint.box(Vector3(0.1, 0.035, 0.4), _xf(Vector3(zx + 1.12, DECK_Y + 0.02, zz)), c)
		for ty in [1.4, 5.25, 9.1]:
			for tx in [-1.0, 1.0]:
				_metal.torus(0.06, 0.012, _xf(Vector3(zx + float(tx) * 0.95, DECK_Y + 0.04, float(ty))), Color(0.6, 0.6, 0.6), 8, 4)
	_add_cargo_layer(0)


func _add_cargo_layer(layer_i: int) -> void:
	var y := DECK_Y + layer_i * 0.75
	for zone_x in [-2.4, 2.4]:
		for row in 12:
			for col in 3:
				var zx: float = zone_x
				_cargo_slots.append(Vector3(zx - 0.7 + col * 0.7, y, 1.35 + row * 0.7))
				_cargo_items.append(null)


# ------------------------------------------------------------------ animation

func _process(delta: float) -> void:
	if _radar != null:
		_radar.rotate_y(delta * 2.2)
	if sailing and _wheel != null:
		_wheel.rotation.z = sin(Time.get_ticks_msec() * 0.0015) * 1.4
	if bell != null and _drum != null:
		var spd := bell.cable_speed
		_drum.rotate_x(-spd * delta / 0.32)
		_sheave.rotate_x(spd * delta / 0.25)
	_board_t -= delta
	if _board_t <= 0.0 and _board != null:
		_board_t = 0.5
		_board.text = "QUOTA\n$%d / $%d\n\nDIVES  %d / %d\nCARGO  $%d" % [
			GameState.sold_this_cycle, GameState.quota, GameState.dives_done, Balance.DIVES_PER_QUOTA, cargo_value()]


# ------------------------------------------------------------------ cargo

func cargo_add(it: Item) -> void:
	var idx := _cargo_items.find(null)
	if idx == -1:
		_add_cargo_layer(int(_cargo_slots.size() / 72.0))
		idx = _cargo_items.find(null)
	_cargo_items[idx] = it
	var p: Vector3 = _cargo_slots[idx]
	it.stow_into(self, cargo_root, p + Vector3(0, it.size.y * 0.5 + 0.02, 0))


func slot_of(it: Item) -> int:
	return _cargo_items.find(it)


## Co-op client: the host put `it` in cargo slot `idx`.
func cargo_put(it: Item, idx: int) -> void:
	while idx >= _cargo_items.size():
		_add_cargo_layer(int(_cargo_slots.size() / 72.0))
	if _cargo_items[idx] == it:
		return
	it.detach()
	_cargo_items[idx] = it
	var p: Vector3 = _cargo_slots[idx]
	it.stow_into(self, cargo_root, p + Vector3(0, it.size.y * 0.5 + 0.02, 0))


## Called by Item.detach() when an item is picked up off the cargo deck.
func release_item(it: Item) -> void:
	var idx := _cargo_items.find(it)
	if idx != -1:
		_cargo_items[idx] = null


func get_cargo_items() -> Array:
	var out: Array = []
	for it in _cargo_items:
		if it != null and is_instance_valid(it):
			out.append(it)
	return out


func get_loose_items() -> Array:
	var out: Array = []
	for c in loose_root.get_children():
		if c is Item and not c.is_queued_for_deletion():
			out.append(c)
	return out


func cargo_value() -> int:
	var v := 0
	for it in get_cargo_items():
		v += (it as Item).value
	for it in get_loose_items():
		v += (it as Item).value
	return v


# ------------------------------------------------------------------ gates

func set_bell_docked(docked: bool) -> void:
	_stern_gate.set_deferred("disabled", docked)


func set_at_shore(at_shore: bool) -> void:
	_gangway_gate.set_deferred("disabled", at_shore)
	_gangway_chain.visible = not at_shore
