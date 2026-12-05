class_name WreckSite
extends Location
## Dive site 2: a sunken ocean liner, 52 m down on a dark silt plain. A new ship every visit
## (GameState.wreck_seed): new name, new compartments, new rooms, new ways in. The bell lands on the
## seabed beside her starboard side, about 16 m from the hull, roughly amidships.
## Three drowned divers haunt her, each in his own third of the ship. Outside: a debris field of
## fallen funnels, lifeboats, deck chairs, crates, coal and suitcases.

const FLOOR_Y := -52.0
const BELL_XZ := Vector2(0.0, 12.9)
const SIZE := 360.0
const CELL := 3.0
const HALF := 170.0

var wreck: Wreck
var mines: Array = []
var divers: Array = []
var diver: HauntedDiver          # the first one (old callers / tests)
var noise := FastNoiseLite.new()
var _layout := RandomNumberGenerator.new()
var _wreck_xf := Transform3D.IDENTITY
var _placements: Dictionary = {}
var _groan_t := 8.0
var _ambient: AmbientLife
var _debris_body: StaticBody3D


func _init() -> void:
	location_id = "wreck"
	display_name = "The Liner"
	subtitle = "52 m down. They never left her."
	is_dive_site = true
	scrap_pool = "wreck"
	fog_density = 0.036
	surface_clarity = 1.2
	fog_color_shallow = Color(0.07, 0.27, 0.32)
	fog_color_deep = Color(0.012, 0.05, 0.06)
	dark_depth = 70.0
	sun_color = Color(0.85, 0.9, 0.95)
	sun_energy = 0.95
	sky_top = Color(0.33, 0.4, 0.5)
	sky_horizon = Color(0.62, 0.66, 0.7)
	air_fog_color = Color(0.65, 0.7, 0.75)
	light_shafts = false


func build(w: World) -> void:
	super.build(w)
	name = "Shipwreck"
	var sd := GameState.wreck_seed
	_layout.seed = sd
	noise.seed = sd
	noise.frequency = 0.014
	noise.fractal_octaves = 3
	# Lie her alongside the bell: starboard hull ~16 m off, somewhere along her length.
	var yaw := _layout.randf_range(-0.06, 0.06)
	var along := _layout.randf_range(-45.0, 45.0)
	var basis := Basis(Vector3.UP, yaw)
	var origin := Vector3(along, FLOOR_Y - 1.4, BELL_XZ.y - 16.0 - Wreck.HB)
	_wreck_xf = Transform3D(basis, origin)
	wreck = Wreck.new()
	wreck.transform = _wreck_xf
	add_child(wreck)
	wreck.build(self, sd)
	display_name = "Wreck of the %s" % _title(wreck.ship_name)
	_build_terrain()
	_debris_body = Geo.static_body(self, "DebrisCollision")
	_build_debris_field()
	_scatter_life()
	_flush_placements()
	_build_life()
	_build_bounds()


static func _title(s: String) -> String:
	var out := ""
	for wd in s.split(" "):
		out += wd.substr(0, 1) + wd.substr(1).to_lower() + " "
	return out.strip_edges()


func get_bell_landing_y() -> float:
	return height_at(BELL_XZ.x, BELL_XZ.y) + 0.2


func dev_seafloor_point() -> Vector3:
	return Vector3(BELL_XZ.x, get_bell_landing_y() + 1.0, BELL_XZ.y - 5.0)


# ------------------------------------------------------------------ seabed

## Silt plain with soft dunes; dug out under the hull, heaped in banks along her sides (except where
## the hull is open), a long scar where she ploughed in bow first, and a flat landing for the bell.
func height_at(x: float, z: float) -> float:
	var h := FLOOR_Y + noise.get_noise_2d(x, z) * 1.8 + sin(x * 0.07 + z * 0.04) * 0.5
	var lp := _wreck_xf.affine_inverse() * Vector3(x, 0, z)
	# Dug out a full terrain cell wider than the hull, so the mesh never rises into her sides.
	var dx := maxf(maxf(Wreck.BOW_TIP - 4.0 - lp.x, lp.x - Wreck.STERN_TIP - 4.0), 0.0)
	var dz := maxf(absf(lp.z) - (Wreck.HB + 4.0), 0.0)
	var d := Vector2(dx, dz).length()
	if d <= 0.0:
		h = minf(h, FLOOR_Y - 2.2)
	else:
		h += 1.6 * exp(-d * 0.35) - 0.3
	if lp.x < Wreck.BOW_TIP and absf(lp.z) < 6.0:
		h -= 1.4 * (1.0 - absf(lp.z) / 6.0) * exp((lp.x - Wreck.BOW_TIP) * 0.02)
	var lw := 1.0 - smoothstep(9.0, 15.0, Vector2(x, z).distance_to(BELL_XZ))
	h = lerpf(h, FLOOR_Y + 0.3, lw)
	return h


func _build_terrain() -> void:
	var n := int(SIZE / CELL)
	var half := SIZE * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hs := PackedFloat32Array()
	hs.resize((n + 1) * (n + 1))
	for iz in n + 1:
		for ix in n + 1:
			hs[iz * (n + 1) + ix] = height_at(-half + ix * CELL, -half + iz * CELL)
	var stride := n + 1
	for iz in n + 1:
		for ix in n + 1:
			var x := -half + ix * CELL
			var z := -half + iz * CELL
			var h: float = hs[iz * stride + ix]
			var hl: float = hs[iz * stride + maxi(ix - 1, 0)]
			var hr: float = hs[iz * stride + mini(ix + 1, n)]
			var hd: float = hs[maxi(iz - 1, 0) * stride + ix]
			var hu: float = hs[mini(iz + 1, n) * stride + ix]
			var nrm := Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			var t := noise.get_noise_2d(x * 3.0, z * 3.0) * 0.5 + 0.5
			var col := Color(0.34, 0.33, 0.27).lerp(Color(0.24, 0.25, 0.22), t)
			if h < FLOOR_Y - 1.0:
				col = col.darkened(0.3)
			st.set_normal(nrm)
			st.set_color(col)
			st.add_vertex(Vector3(x, h, z))
	for iz in n:
		for ix in n:
			var i00 := iz * stride + ix
			var i10 := i00 + 1
			var i01 := i00 + stride
			var i11 := i01 + 1
			for idx in [i00, i10, i11, i00, i11, i01]:
				st.add_index(idx)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "SeafloorMesh"
	mi.mesh = mesh
	mi.material_override = Shaders.reef(Color.WHITE, 1.0, 0.25, 0.0, 1.0, 0.25, 0.0, false)
	add_child(mi)
	var body := Geo.static_body(self, "Seafloor")
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	Geo.add_shape(body, shape, Vector3.ZERO)


func _build_bounds() -> void:
	var b := Geo.static_body(self, "Bounds")
	for s in [-1.0, 1.0]:
		var wx := BoxShape3D.new()
		wx.size = Vector3(2.0, 140.0, SIZE)
		Geo.add_shape(b, wx, Vector3(float(s) * HALF, -30.0, 0))
		var wz := BoxShape3D.new()
		wz.size = Vector3(SIZE, 140.0, 2.0)
		Geo.add_shape(b, wz, Vector3(0, -30.0, float(s) * HALF))


# ------------------------------------------------------------------ debris field

func _debris_box(k: MeshKit, size: Vector3, xf: Transform3D, col: Color) -> void:
	k.box(size, xf, col)
	var bs := BoxShape3D.new()
	bs.size = size
	var cs := Geo.add_shape(_debris_body, bs, xf.origin)
	cs.basis = xf.basis


func _ground(lx: float, lz: float) -> Vector3:
	var p := _wreck_xf * Vector3(lx, 0, lz)
	p.y = height_at(p.x, p.z)
	return p


func _far_from_bell(p: Vector3, r: float) -> bool:
	return Vector2(p.x, p.z).distance_to(BELL_XZ) > r


func _build_debris_field() -> void:
	var k := MeshKit.new()
	var wood := Color(0.36, 0.28, 0.18)
	var buff := Color(0.72, 0.5, 0.22)
	var white := Color(0.75, 0.73, 0.66)
	var side := 1.0 if _layout.randf() < 0.6 else -1.0
	# One or two funnels that tore off as she went down, lying on the silt.
	for i in _layout.randi_range(1, 2):
		var fx: float = wreck.funnel_x[_layout.randi() % wreck.funnel_x.size()] + _layout.randf_range(-8.0, 8.0)
		var fz := side * _layout.randf_range(26.0, 36.0) * (1.0 if i == 0 else -1.0)
		var c := _ground(fx, fz)
		if not _far_from_bell(c, 16.0):
			c = _ground(fx, -fz)
		var yaw := _layout.randf_range(-0.6, 0.6)
		var fb := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, PI * 0.5 + _layout.randf_range(-0.1, 0.1))
		var len := _layout.randf_range(11.0, 15.0)
		k.cylinder(3.4, 3.4, len, Transform3D(fb.scaled(Vector3(1.0, 1.0, 0.72)), c + Vector3(0, 2.0, 0)), buff, 18, false)
		k.cylinder(3.42, 3.42, 2.6, Transform3D(fb.scaled(Vector3(1.0, 1.0, 0.72)), c + Vector3(0, 2.0, 0) + fb * Vector3(0, len * 0.5 - 1.3, 0)), Color(0.08, 0.08, 0.08), 18, false)
		var cs := CapsuleShape3D.new()
		cs.radius = 2.4
		cs.height = len
		var csn := Geo.add_shape(_debris_body, cs, c + Vector3(0, 2.0, 0))
		csn.basis = fb
	# Lifeboats, some capsized.
	for i in 4:
		var lb := _ground(_layout.randf_range(-80.0, 80.0), side * _layout.randf_range(22.0, 50.0) * (1.0 if _layout.randf() < 0.7 else -1.0))
		if not _far_from_bell(lb, 12.0):
			continue
		var up := _layout.randf() < 0.5
		var lbb := Basis(Vector3.UP, _layout.randf() * TAU) * Basis(Vector3.FORWARD, PI * 0.5) * (Basis(Vector3.RIGHT, PI) if up else Basis())
		k.lathe([Vector2(0.0, -0.1), Vector2(0.9, 0.1), Vector2(1.1, 0.7), Vector2(1.12, 0.9)], 14, Transform3D(lbb.scaled(Vector3(1.0, 3.0, 1.0)), lb + Vector3(0, 0.9, 0)), white)
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.2, 1.0, 2.2)
		Geo.add_shape(_debris_body, bs, lb + Vector3(0, 0.5, 0))
	# Spilled cargo, deck chairs, coal heaps, suitcases and the shoes of the people who never left.
	for i in 70:
		var lx := _layout.randf_range(Wreck.X0 - 10.0, Wreck.X1 + 10.0)
		var lz := side * _layout.randf_range(16.0, 46.0) * (1.0 if _layout.randf() < 0.75 else -1.0)
		var p := _ground(lx, lz)
		if not _far_from_bell(p, 10.0):
			continue
		var roll := _layout.randf()
		if roll < 0.3:
			var sz := Vector3(_layout.randf_range(0.9, 1.8), _layout.randf_range(0.7, 1.3), _layout.randf_range(0.9, 1.6))
			_debris_box(k, sz, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU) * Basis(Vector3.RIGHT, _layout.randf_range(-0.3, 0.3)), p + Vector3(0, sz.y * 0.35, 0)), wood.lerp(Color(0.25, 0.22, 0.17), _layout.randf()))
		elif roll < 0.45:
			var cb := Basis(Vector3.UP, _layout.randf() * TAU) * Basis(Vector3.FORWARD, _layout.randf_range(-1.4, 1.4))
			k.box(Vector3(0.55, 0.05, 1.5), Transform3D(cb, p + Vector3(0, 0.3, 0)), wood)
			k.box(Vector3(0.55, 0.6, 0.05), Transform3D(cb * Basis(Vector3.RIGHT, -0.4), p + cb * Vector3(0, 0.5, 0.7)), wood)
		elif roll < 0.6:
			k.sphere(_layout.randf_range(0.6, 1.4), Transform3D(Basis().scaled(Vector3(1.0, 0.35, 1.0)), p), Color(0.06, 0.06, 0.06), 4, 7)
		elif roll < 0.78:
			k.box(Vector3(0.7, 0.4, 0.45), Transform3D(Basis(Vector3.UP, _layout.randf() * TAU), p + Vector3(0, 0.2, 0)), Color(0.35, 0.22, 0.12).lerp(Color(0.2, 0.15, 0.1), _layout.randf()))
		else:
			for s in 2:
				var sp := p + Vector3(s * 0.22, 0.06, _layout.randf_range(-0.05, 0.05))
				k.box(Vector3(0.1, 0.1, 0.28), Transform3D(Basis(Vector3.UP, _layout.randf_range(-0.3, 0.3)), sp), Color(0.12, 0.09, 0.06))
	# Rocks out on the plain.
	for i in 60:
		var rx := _layout.randf_range(-HALF + 10.0, HALF - 10.0)
		var rz := _layout.randf_range(-HALF + 10.0, HALF - 10.0)
		var lp := _wreck_xf.affine_inverse() * Vector3(rx, 0, rz)
		if absf(lp.z) < Wreck.HB + 8.0 and lp.x > Wreck.BOW_TIP - 6.0 and lp.x < Wreck.STERN_TIP + 6.0:
			continue
		if Vector2(rx, rz).distance_to(BELL_XZ) < 14.0:
			continue
		var s2 := _layout.randf_range(0.8, 3.0)
		k.sphere(1.0, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3(s2, s2 * 0.55, s2 * 0.8)), Vector3(rx, height_at(rx, rz) + s2 * 0.1, rz)), Color(0.28, 0.27, 0.25), 5, 8)
		var rs := SphereShape3D.new()
		rs.radius = s2 * 0.6
		Geo.add_shape(_debris_body, rs, Vector3(rx, height_at(rx, rz) + s2 * 0.05, rz))
	var mi := MeshInstance3D.new()
	mi.name = "Debris"
	mi.mesh = k.commit()
	mi.material_override = Shaders.rust()
	add_child(mi)


# ------------------------------------------------------------------ life (sparse, cold)

func _place(type: String, variant: int, xf: Transform3D, color: Color) -> void:
	var key := "%s:%d" % [type, variant]
	if not _placements.has(key):
		_placements[key] = []
	(_placements[key] as Array).append([xf, color])


func _scatter_life() -> void:
	for i in 1400:
		var x := _layout.randf_range(-HALF + 5.0, HALF - 5.0)
		var z := _layout.randf_range(-HALF + 5.0, HALF - 5.0)
		if Vector2(x, z).distance_to(BELL_XZ) < 7.0:
			continue
		var lp := _wreck_xf.affine_inverse() * Vector3(x, 0, z)
		if absf(lp.z) < Wreck.HB + 1.0 and lp.x > Wreck.BOW_TIP - 2.0 and lp.x < Wreck.STERN_TIP + 2.0:
			continue
		var roll := _layout.randf()
		var kind := "fan" if roll < 0.3 else ("anemone" if roll < 0.5 else ("sponge" if roll < 0.65 else ("staghorn" if roll < 0.8 else "grass")))
		var col := Color(0.6, 0.55, 0.5).lerp(Color(0.55, 0.3, 0.35), _layout.randf()) if kind != "grass" else Color(0.3, 0.35, 0.25)
		if kind == "staghorn":
			col = Color(0.7, 0.68, 0.62)
		var s := _layout.randf_range(0.6, 1.3)
		_place(kind, _layout.randi() % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, height_at(x, z) - 0.05, z)), col)
	# Growth on the open decks and the hull (kept clear of the openings).
	for i in 900:
		var lx := _layout.randf_range(Wreck.X0 + 2.0, Wreck.X1 - 2.0)
		var lz := _layout.randf_range(-Wreck.HB + 0.3, Wreck.HB - 0.3)
		var on_deck := _layout.randf() < 0.55
		var lpt: Vector3
		var b := Basis(Vector3.UP, _layout.randf() * TAU)
		if on_deck:
			lpt = Vector3(lx, wreck._deck_top_at(lx, lz) + 0.02, lz)
			if wreck.room_at_local(lpt + Vector3(0, -0.3, 0)) != -1 and _near_opening(lpt + Vector3(0, -0.3, 0)):
				continue
		else:
			lpt = Vector3(lx, _layout.randf_range(1.0, 15.0), signf(lz) * (Wreck.HB + 0.06))
			if _near_opening(lpt - Vector3(0, 0, signf(lz) * 0.2)):
				continue
			b = Basis(Vector3.RIGHT, signf(lz) * PI * 0.5) * b
		var gp := _wreck_xf * lpt
		var kind2 := ["anemone", "fan", "sponge", "soft"][_layout.randi() % 4] as String
		b = _wreck_xf.basis * b
		_place(kind2, _layout.randi() % 2, Transform3D(b.scaled(Vector3.ONE * _layout.randf_range(0.5, 1.0)), gp), Color(0.75, 0.55, 0.5).lerp(Color(0.5, 0.6, 0.55), _layout.randf()))


## Is this local point within ~1.5 m of an opening of the room it's in?
func _near_opening(lp: Vector3) -> bool:
	var ri := wreck.room_at_local(lp)
	if ri == -1:
		ri = wreck.room_at_local(lp - Vector3(0, 0, signf(lp.z) * 0.4))
	if ri == -1:
		return false
	for pidx in wreck.room_portals[ri]:
		var p: Dictionary = wreck.portals[pidx]
		if int(p["b"]) != -1:
			continue
		var axis: int = p["axis"]
		var uv := Wreck._uv_axes(axis)
		var r := Rect2(p["min"], p["max"] - p["min"]).grow(1.5)
		if r.has_point(Vector2(lp[uv[0]], lp[uv[1]])):
			return true
	return false


func _flush_placements() -> void:
	for key in _placements:
		var parts := str(key).split(":")
		var list: Array = _placements[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = ReefFlora.get_mesh(parts[0], int(parts[1]))
		mm.instance_count = list.size()
		for i in list.size():
			var e: Array = list[i]
			mm.set_instance_transform(i, e[0])
			mm.set_instance_color(i, e[1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = Shaders.reef(Color.WHITE, 0.8, 0.2, 0.05, 0.9, 0.0, 0.0, parts[0] != "fan" and parts[0] != "grass")
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 80.0
		add_child(mmi)
	_placements.clear()


func _build_life() -> void:
	_ambient = AmbientLife.new()
	_ambient.name = "AmbientLife"
	add_child(_ambient)
	for i in 14:
		var jp := Vector3(_layout.randf_range(-90.0, 90.0), _layout.randf_range(-40.0, -14.0), _layout.randf_range(-60.0, 50.0))
		_ambient.add_jelly(jp, Color(0.5, 0.9, 1.0) if i % 2 == 0 else Color(0.9, 0.6, 1.0), _layout.randf() * TAU)
	for i in 8:
		var cx := _layout.randf_range(-40.0, 40.0)
		var cz := _layout.randf_range(4.0, 25.0)
		_ambient.add_crab(Vector3(cx, height_at(cx, cz), cz), self)
	for i in 7:
		var fs := FishSchool.new()
		fs.path_radius = Vector2(_layout.randf_range(14.0, 30.0), _layout.randf_range(8.0, 16.0))
		fs.path_speed = _layout.randf_range(0.04, 0.09) * (1.0 if i % 2 == 0 else -1.0)
		fs.colors = [Color(0.6, 0.62, 0.65), Color(0.45, 0.5, 0.55)] if i % 2 == 0 else [Color(0.75, 0.6, 0.3)]
		fs.fish_scale = _layout.randf_range(0.8, 1.2)
		add_child(fs)
		var c := _wreck_xf * Vector3(_layout.randf_range(-90.0, 90.0), 0, _layout.randf_range(-20.0, 20.0))
		fs.setup(world, _layout.randi_range(18, 30), Vector3(c.x, FLOOR_Y + _layout.randf_range(26.0, 34.0), c.z), 300 + i)


# ------------------------------------------------------------------ dive loop

func client_start_dive() -> void:
	divers.clear()
	mines.clear()


func start_dive() -> void:
	divers.clear()
	var n := Balance.WRECK_DIVERS + (1 if GameState.crew_size() >= Balance.COOP_MONSTERS_AT else 0)
	var span := Wreck.X1 - Wreck.X0
	for i in n:
		var d := HauntedDiver.new()
		creatures_root.add_child(d)
		var terr := Vector2(Wreck.X0 + span * float(i) / float(n) - 4.0, Wreck.X0 + span * float(i + 1) / float(n) + 4.0)
		d.setup(world, self, wreck, terr, i)
		divers.append(d)
	diver = divers[0] if not divers.is_empty() else null
	_groan_t = 6.0
	_spawn_mines()


## Old sea mines moored around the wreck: in the open water off her sides and ends and over the
## debris field, but never alongside the hull, near the bell or on the way from the bell to her.
func _spawn_mines() -> void:
	mines.clear()
	var r := RandomNumberGenerator.new()
	r.seed = _layout.seed + GameState.dives_done * 7919 + 11
	var space := get_world_3d().direct_space_state
	var tries := 0
	while mines.size() < Balance.WRECK_MINES and tries < 600:
		tries += 1
		var x := r.randf_range(Wreck.BOW_TIP - 40.0, Wreck.STERN_TIP + 40.0)
		var lz := r.randf_range(-Wreck.HB - 55.0, Wreck.HB + 55.0)
		var wp := _wreck_xf * Vector3(x, 0.0, lz)
		var lp := _wreck_xf.affine_inverse() * wp
		if lp.x > Wreck.BOW_TIP - 10.0 and lp.x < Wreck.STERN_TIP + 10.0 and absf(lp.z) < Wreck.HB + 9.0:
			continue          # alongside or over the hull: leave her approaches clear
		if Vector2(wp.x, wp.z).distance_to(BELL_XZ) < 20.0:
			continue
		# The stretch of water between the bell and her side stays clear too.
		if absf(wp.x - BELL_XZ.x) < 22.0 and wp.z > _wreck_xf.origin.z and wp.z < BELL_XZ.y + 8.0:
			continue
		var ground := height_at(wp.x, wp.z)
		var fy := ground + r.randf_range(4.0, 18.0)
		var ball := Vector3(wp.x, fy, wp.z)
		var q := PhysicsShapeQueryParameters3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 2.2
		q.shape = sp
		q.transform = Transform3D(Basis(), ball)
		q.collision_mask = Layers.WORLD
		if not space.intersect_shape(q, 1).is_empty():
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ball, Vector3(wp.x, ground - 3.0, wp.z), Layers.WORLD))
		if hit.is_empty() or absf((hit["position"] as Vector3).y - ground) > 1.5:
			continue          # something other than the seabed underneath (debris, the hull)
		var near := false
		for m in mines:
			if (m as SeaMine).center.distance_to(ball) < 16.0:
				near = true
		if near:
			continue
		var mine := SeaMine.new()
		creatures_root.add_child(mine)
		mine.setup(world, self, Vector3(wp.x, (hit["position"] as Vector3).y, wp.z), fy, r.randi())
		mines.append(mine)


func end_dive() -> void:
	super.end_dive()
	divers.clear()
	diver = null


func _process(delta: float) -> void:
	_groan_t -= delta
	if _groan_t <= 0.0 and world != null and world.player != null and world.player.head_under:
		_groan_t = _layout.randf_range(8.0, 18.0)
		var ri := _layout.randi() % wreck.rooms.size()
		var c := wreck.to_global((wreck.rooms[ri]["box"] as AABB).get_center())
		if c.distance_to(world.player.global_position) > 70.0:
			c = world.player.global_position + Vector3(_layout.randf_range(-25, 25), _layout.randf_range(-5, 5), _layout.randf_range(-25, 25))
		if _layout.randf() < 0.5:
			Sfx.play_at("metal_groan", self, c, 3.0, _layout.randf_range(0.7, 1.1), 70.0)
		else:
			Sfx.play_at("creak", self, c, 2.0, _layout.randf_range(0.35, 0.6), 50.0)


## Scrap: ~85% inside, weighted to the deep and the grand rooms; the rest in the debris field.
func reroll_scrap() -> void:
	clear_items()
	rng.seed = GameState.rng.randi()
	var count := rng.randi_range(Balance.WRECK_SCRAP_MIN, Balance.WRECK_SCRAP_MAX)
	count = roundi(Balance.crew_scale(float(count), Balance.COOP_SCRAP_PER_EXTRA, GameState.crew_size()))
	var kind_w := {"cabin": 3, "suite": 6, "store": 4, "mail": 5, "cargo": 8, "boiler": 4, "engine": 6, "forepeak": 4, "aft": 4,
		"dining": 6, "lounge": 6, "library": 5, "atrium": 8, "bridge": 6, "wireless": 5, "officers": 4, "gym": 3, "galley": 3,
		"hospital": 3, "pool": 4, "cafe": 4, "suite_hall": 6, "corridor": 1, "stair": 1, "trunk": 2, "foyer": 2, "bath": 2,
		"bath_hall": 3, "court": 2, "shop": 3}
	var weights: Array = []
	var total := 0
	for r in wreck.rooms:
		var wgt := int(kind_w.get(r["kind"], 2))
		if int(r["deck"]) <= 2:
			wgt += 2   # deeper = better
		weights.append(wgt)
		total += wgt
	var space := get_world_3d().direct_space_state
	var probe := SphereShape3D.new()
	probe.radius = 0.35
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = probe
	q.collision_mask = Layers.WORLD
	for i in count:
		var pos := Vector3.ZERO
		if rng.randf() < 0.85:
			var pick := rng.randi() % total
			var ri := 0
			for j in weights.size():
				pick -= int(weights[j])
				if pick < 0:
					ri = j
					break
			var b: AABB = wreck.rooms[ri]["box"]
			for attempt in 30:
				var lp := Vector3(rng.randf_range(b.position.x + 0.7, b.end.x - 0.7), b.position.y + 0.65, rng.randf_range(b.position.z + 0.7, b.end.z - 0.7))
				var gp := wreck.to_global(lp)
				q.transform = Transform3D(Basis(), gp)
				if space.intersect_shape(q, 1).is_empty():
					pos = gp
					break
		if pos == Vector3.ZERO:
			for attempt in 30:
				var lpo := Vector3(rng.randf_range(Wreck.X0, Wreck.X1), 0, rng.randf_range(16.0, 32.0) * (1.0 if rng.randf() < 0.7 else -1.0))
				var gpo := _wreck_xf * lpo
				if Vector2(gpo.x, gpo.z).distance_to(BELL_XZ) > 10.0:
					pos = Vector3(gpo.x, height_at(gpo.x, gpo.z) + 0.8, gpo.z)
					break
		if pos == Vector3.ZERO:
			continue
		var it := ItemDB.create_item(ItemDB.pick_from_pool("wreck", rng), rng)
		it.position = pos
		it.rotation = Vector3(0, rng.randf() * TAU, 0)
		items_root.add_child(it)


# ------------------------------------------------------------------ zones

func zone_at(p: Vector3) -> String:
	var ri := wreck.room_at(p)
	if ri != -1:
		return wreck.zone_of(ri)
	var lp := wreck.to_local(p)
	if absf(lp.z) < Wreck.HB + 1.0 and lp.x > Wreck.BOW_TIP and lp.x < Wreck.STERN_TIP:
		if lp.y > Wreck.S1_TOP - 0.5 and lp.x > wreck.deckhouse.x and lp.x < wreck.deckhouse.y and absf(lp.z) < Wreck.S1_HB + 0.5:
			return "Boat Deck"
		if lp.y > Wreck.MAIN_DECK - 0.5:
			if lp.x > wreck.deckhouse.x and lp.x < wreck.deckhouse.y:
				return "Promenade"
			if lp.x < Wreck.X0 + 25.0:
				return "Forecastle"
			if lp.x > Wreck.X1 - 25.0:
				return "Poop Deck"
			return "Well Deck"
		if lp.x < Wreck.X0:
			return "The Bow"
		if lp.x > Wreck.X1:
			return "The Stern"
		return "The Hull"
	if Vector2(p.x, p.z).distance_to(BELL_XZ) < 14.0:
		return "The Landing"
	return "The Debris Field"


func dev_zones() -> Dictionary:
	var z := {
		"The Landing": Vector3(BELL_XZ.x, FLOOR_Y + 2.0, BELL_XZ.y - 6.0),
		"Boat Deck": _wreck_xf * Vector3((wreck.deckhouse.x + wreck.deckhouse.y) * 0.5, Wreck.S1_TOP + 1.5, Wreck.S1_HB - 1.5),
		"Promenade": _wreck_xf * Vector3((wreck.deckhouse.x + wreck.deckhouse.y) * 0.5, Wreck.MAIN_DECK + 1.2, Wreck.HB - 1.4),
		"Forecastle": _wreck_xf * Vector3(Wreck.X0 + 8.0, Wreck.MAIN_DECK + 2.0, 0.0),
	}
	for i in wreck.entrances.size():
		z["Way in %d" % (i + 1)] = _wreck_xf * (wreck.entrances[i] as Vector3)
	var seen := {}
	for r in wreck.rooms:
		var nm: String = r["zone"]
		if seen.has(nm) or seen.size() >= 26:
			continue
		seen[nm] = true
		var b: AABB = r["box"]
		var lp := Vector3(b.get_center().x, b.position.y + 0.4, b.get_center().z)
		var ri := wreck.rooms.find(r)
		if ri >= 0 and not (wreck.room_nodes[ri] as Array).is_empty():
			lp = wreck.nav_pos[(wreck.room_nodes[ri] as Array)[0]] - Vector3(0, 0.8, 0)
		z[nm] = wreck.to_global(lp)
	for i in divers.size():
		if is_instance_valid(divers[i]):
			z["Near diver %d" % (i + 1)] = (divers[i] as Node3D).global_position + Vector3(0, -0.5, 0)
	return z
