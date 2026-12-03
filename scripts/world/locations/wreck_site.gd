class_name WreckSite
extends Location
## Dive site 2: the wreck of the cargo steamer "Margaret Hale", 38 m down on a dark silt plain.
## Medium danger, richer scrap. The ship has 15 rooms over four levels (see Wreck); most of the good
## scrap is inside, in the dark. Something still walks her decks: the haunted diver (HauntedDiver),
## who can never leave the ship. Outside there's a debris field: crates, barrels, a capsized
## lifeboat, the fallen foremast and the anchor chain running out from the bow.

const FLOOR_Y := -38.0
const BELL_XZ := Vector2(0.0, 12.9)
const WRECK_POS := Vector3(0.0, FLOOR_Y - 0.7, -19.0)
const WRECK_YAW := 0.09
const SIZE := 200.0
const CELL := 2.0

var wreck: Wreck
var diver: HauntedDiver
var noise := FastNoiseLite.new()
var _layout := RandomNumberGenerator.new()
var _wreck_xf := Transform3D(Basis(Vector3.UP, WRECK_YAW), WRECK_POS)
var _placements: Dictionary = {}
var _groan_t := 8.0
var _ambient: AmbientLife
var _debris_body: StaticBody3D


func _init() -> void:
	location_id = "wreck"
	display_name = "Wreck of the Margaret Hale"
	subtitle = "38 m down. Something still walks her decks."
	is_dive_site = true
	scrap_pool = "wreck"
	fog_density = 0.038
	fog_color_shallow = Color(0.07, 0.27, 0.32)
	fog_color_deep = Color(0.015, 0.06, 0.07)
	dark_depth = 62.0
	sun_color = Color(0.85, 0.9, 0.95)
	sun_energy = 0.95
	sky_top = Color(0.33, 0.4, 0.5)
	sky_horizon = Color(0.62, 0.66, 0.7)
	air_fog_color = Color(0.65, 0.7, 0.75)
	light_shafts = false


func build(w: World) -> void:
	super.build(w)
	name = "Shipwreck"
	_layout.seed = 731
	noise.seed = 731
	noise.frequency = 0.018
	noise.fractal_octaves = 3
	wreck = Wreck.new()
	wreck.transform = _wreck_xf
	add_child(wreck)
	wreck.build(self, 731)
	_build_terrain()
	_debris_body = Geo.static_body(self, "DebrisCollision")
	_build_debris_field()
	_scatter_life()
	_flush_placements()
	_build_life()
	_build_bounds()


func get_bell_landing_y() -> float:
	return height_at(BELL_XZ.x, BELL_XZ.y) + 0.2


func dev_seafloor_point() -> Vector3:
	return Vector3(BELL_XZ.x, get_bell_landing_y() + 1.0, BELL_XZ.y - 5.0)


# ------------------------------------------------------------------ seabed

## Silt plain with soft dunes; dug out under the hull (so it never pokes into the holds), heaped up
## in banks along the sides, a long scar where the ship slid in, and a flat landing for the bell.
func height_at(x: float, z: float) -> float:
	var h := FLOOR_Y + noise.get_noise_2d(x, z) * 1.6 + sin(x * 0.11 + z * 0.05) * 0.4
	var lp := _wreck_xf.affine_inverse() * Vector3(x, 0, z)
	var dx := maxf(maxf(-34.5 - lp.x, lp.x - 31.0), 0.0)
	var dz := maxf(absf(lp.z) - 6.8, 0.0)
	var d := Vector2(dx, dz).length()
	if d <= 0.0:
		h = minf(h, FLOOR_Y - 1.6)
	else:
		var bank := 1.4
		if lp.z > 0.0 and lp.x > -0.5 and lp.x < 9.0:
			bank = 0.0   # silt washed out through the hull breach: the hole stays open
		h += bank * exp(-d * 0.45) - 0.2   # silt banked against the hull
	# Slide scar off the bow.
	if lp.x < -34.0 and absf(lp.z) < 4.0:
		h -= 0.9 * (1.0 - absf(lp.z) / 4.0) * exp((lp.x + 34.0) * 0.03)
	var lw := 1.0 - smoothstep(8.0, 15.0, Vector2(x, z).distance_to(BELL_XZ))
	h = lerpf(h, FLOOR_Y + 0.3, lw)
	return h


func _build_terrain() -> void:
	var n := int(SIZE / CELL)
	var half := SIZE * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hs: Array = []
	for iz in n + 1:
		for ix in n + 1:
			hs.append(height_at(-half + ix * CELL, -half + iz * CELL))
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
			if h < FLOOR_Y - 0.5:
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
		wx.size = Vector3(2.0, 120.0, SIZE)
		Geo.add_shape(b, wx, Vector3(float(s) * 92.0, -30.0, 0))
		var wz := BoxShape3D.new()
		wz.size = Vector3(SIZE, 120.0, 2.0)
		Geo.add_shape(b, wz, Vector3(0, -30.0, float(s) * 92.0))


# ------------------------------------------------------------------ debris field

func _debris_box(k: MeshKit, size: Vector3, xf: Transform3D, col: Color) -> void:
	k.box(size, xf, col)
	var bs := BoxShape3D.new()
	bs.size = size
	var cs := Geo.add_shape(_debris_body, bs, xf.origin)
	cs.basis = xf.basis


func _build_debris_field() -> void:
	var k := MeshKit.new()
	var wood := Color(0.36, 0.28, 0.18)
	# Crates and barrels spilled from the holds, mostly on the breach (starboard, +Z) side.
	for i in 26:
		var lx := _layout.randf_range(-28.0, 26.0)
		var lz := _layout.randf_range(8.0, 22.0) * (1.0 if _layout.randf() < 0.75 else -1.0)
		var p := _wreck_xf * Vector3(lx, 0, lz)
		if Vector2(p.x, p.z).distance_to(BELL_XZ) < 10.0:
			continue
		var y := height_at(p.x, p.z)
		if _layout.randf() < 0.6:
			var sz := Vector3(_layout.randf_range(0.9, 1.8), _layout.randf_range(0.7, 1.3), _layout.randf_range(0.9, 1.6))
			_debris_box(k, sz, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU) * Basis(Vector3.RIGHT, _layout.randf_range(-0.3, 0.3)), Vector3(p.x, y + sz.y * 0.35, p.z)), wood.lerp(Color(0.25, 0.22, 0.17), _layout.randf()))
		else:
			k.cylinder(0.32, 0.32, 0.9, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU) * Basis(Vector3.RIGHT, PI * 0.5), Vector3(p.x, y + 0.25, p.z)), Color(0.45, 0.2, 0.1), 12)
	# A shipping container half buried, tipped on its side.
	var cp := _wreck_xf * Vector3(8.0, 0, 18.0)
	_debris_box(k, Vector3(6.0, 2.5, 2.4), Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3.FORWARD, 0.35), Vector3(cp.x, height_at(cp.x, cp.z) + 0.8, cp.z)), Color(0.15, 0.32, 0.4))
	# Capsized lifeboat.
	var lb := _wreck_xf * Vector3(-10.0, 0, -16.0)
	var ly := height_at(lb.x, lb.z)
	k.lathe([Vector2(0.0, 0.0), Vector2(0.9, 0.15), Vector2(1.1, 0.7), Vector2(1.1, 0.9)], 14,
		Transform3D(Basis(Vector3.RIGHT, PI) * Basis(Vector3.FORWARD, PI * 0.5).scaled(Vector3(1.0, 2.6, 1.0)), Vector3(lb.x, ly + 1.0, lb.z)), Color(0.85, 0.82, 0.75))
	var lbs := BoxShape3D.new()
	lbs.size = Vector3(5.0, 1.0, 2.0)
	Geo.add_shape(_debris_body, lbs, Vector3(lb.x, ly + 0.5, lb.z))
	# The fallen foremast with its crow's nest, lying across the seabed.
	var m0 := _wreck_xf * Vector3(-14.0, 0, -9.0)
	var m1 := _wreck_xf * Vector3(-24.0, 0, -24.0)
	var a0 := Vector3(m0.x, height_at(m0.x, m0.z) + 0.4, m0.z)
	var a1 := Vector3(m1.x, height_at(m1.x, m1.z) + 0.4, m1.z)
	k.rod(a0, a1, 0.3, 0.22, Color(0.14, 0.14, 0.15), 10)
	var nest := a0.lerp(a1, 0.85)
	k.cylinder(0.9, 0.9, 1.0, Transform3D(MeshKit.basis_y((a1 - a0).normalized()), nest), Color(0.16, 0.16, 0.17), 12)
	var ms := CapsuleShape3D.new()
	ms.radius = 0.3
	ms.height = a0.distance_to(a1)
	var mcs := Geo.add_shape(_debris_body, ms, (a0 + a1) * 0.5)
	mcs.basis = MeshKit.basis_y((a1 - a0).normalized())
	# Anchor and its chain running out of the bow.
	var hawse := _wreck_xf * Vector3(-30.5, 7.5, 2.0)
	var anc := _wreck_xf * Vector3(-46.0, 0, 9.0)
	var anc_p := Vector3(anc.x, height_at(anc.x, anc.z) + 0.3, anc.z)
	var links := 70
	for i in links:
		var t := float(i) / float(links - 1)
		var p := hawse.lerp(anc_p, t)
		p.y = lerpf(hawse.y, anc_p.y, minf(t * 1.6, 1.0)) - sin(t * PI) * 1.0
		p.y = maxf(p.y, height_at(p.x, p.z) + 0.08)
		var b := Basis(Vector3.UP, float(i) * 0.3) * Basis(Vector3.RIGHT, PI * 0.5 * float(i % 2))
		k.torus(0.16, 0.045, Transform3D(b, p), Color(0.3, 0.2, 0.13), 8, 4)
	k.rod(anc_p, anc_p + Vector3(0, 2.2, 0), 0.1, 0.1, Color(0.25, 0.22, 0.2), 8)
	k.torus(0.9, 0.12, Transform3D(Basis(Vector3.FORWARD, PI * 0.5) * Basis(Vector3.RIGHT, PI * 0.5), anc_p + Vector3(0, 0.6, 0)), Color(0.25, 0.22, 0.2), 16, 6)
	# Rocks.
	for i in 40:
		var rx := _layout.randf_range(-85.0, 85.0)
		var rz := _layout.randf_range(-85.0, 85.0)
		var lp := _wreck_xf.affine_inverse() * Vector3(rx, 0, rz)
		if absf(lp.z) < 10.0 and lp.x > -38.0 and lp.x < 34.0:
			continue
		if Vector2(rx, rz).distance_to(BELL_XZ) < 12.0:
			continue
		var s := _layout.randf_range(0.8, 2.8)
		k.sphere(1.0, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3(s, s * 0.55, s * 0.8)), Vector3(rx, height_at(rx, rz) + s * 0.1, rz)), Color(0.28, 0.27, 0.25), 5, 8)
		var rs := SphereShape3D.new()
		rs.radius = s * 0.6
		Geo.add_shape(_debris_body, rs, Vector3(rx, height_at(rx, rz) + s * 0.05, rz))
	var mi := MeshInstance3D.new()
	mi.name = "Debris"
	mi.mesh = k.commit()
	mi.material_override = Shaders.rust()
	add_child(mi)


# ------------------------------------------------------------------ life (sparse, colder)

func _place(type: String, variant: int, xf: Transform3D, color: Color) -> void:
	var key := "%s:%d" % [type, variant]
	if not _placements.has(key):
		_placements[key] = []
	(_placements[key] as Array).append([xf, color])


func _scatter_life() -> void:
	# Seabed: sea whips, pale anemones, sponges and dead coral. Much sparser than the reef.
	for i in 900:
		var x := _layout.randf_range(-88.0, 88.0)
		var z := _layout.randf_range(-88.0, 88.0)
		if Vector2(x, z).distance_to(BELL_XZ) < 7.0:
			continue
		var lp := _wreck_xf.affine_inverse() * Vector3(x, 0, z)
		if absf(lp.z) < 7.0 and lp.x > -35.0 and lp.x < 31.0:
			continue
		if lp.z > 6.0 and lp.z < 15.0 and lp.x > -1.0 and lp.x < 10.0:
			continue   # keep the way into the hull breach clear
		var h := height_at(x, z)
		var roll := _layout.randf()
		var kind := "fan" if roll < 0.3 else ("anemone" if roll < 0.5 else ("sponge" if roll < 0.65 else ("staghorn" if roll < 0.8 else "grass")))
		var col := Color(0.6, 0.55, 0.5).lerp(Color(0.55, 0.3, 0.35), _layout.randf()) if kind != "grass" else Color(0.3, 0.35, 0.25)
		if kind == "staghorn":
			col = Color(0.7, 0.68, 0.62)   # dead, bleached
		var s := _layout.randf_range(0.6, 1.3)
		_place(kind, _layout.randi() % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, h - 0.05, z)), col)
	# Growth on the hull: anemones, fans and sponges stuck to the deck and the upper hull.
	for i in 380:
		var lx := _layout.randf_range(-26.0, 24.0)
		var lz := _layout.randf_range(-6.3, 6.3)
		var on_deck := _layout.randf() < 0.6
		var lpt := Vector3(lx, Wreck.DECK_Y + 0.05, lz)
		if on_deck:
			if (lx > -15.0 and lx < -9.0 and absf(lz) < 3.0) or (lx > -0.5 and lx < 5.5 and absf(lz) < 3.0) or lx > 10.0:
				continue
		else:
			lpt = Vector3(lx, _layout.randf_range(1.0, 7.5), signf(lz) * (Wreck.HALF_BEAM + 0.05))
			if lz > 0.0 and lx > 1.4 and lx < 7.4 and lpt.y < 5.8:
				continue   # not floating in the hull breach
			if lpt.y > 5.0 and lpt.y < 6.7:
				continue   # nor over the portholes
		var gp := _wreck_xf * lpt
		var kind2 := ["anemone", "fan", "sponge", "soft"][_layout.randi() % 4] as String
		var b := Basis(Vector3.UP, _layout.randf() * TAU)
		if not on_deck:
			b = Basis(Vector3.RIGHT, signf(lz) * PI * 0.5) * b
			b = Basis(Vector3.UP, WRECK_YAW) * b
		_place(kind2, _layout.randi() % 2, Transform3D(b.scaled(Vector3.ONE * _layout.randf_range(0.5, 1.0)), gp), Color(0.75, 0.55, 0.5).lerp(Color(0.5, 0.6, 0.55), _layout.randf()))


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
	for i in 10:
		var jp := Vector3(_layout.randf_range(-50.0, 50.0), _layout.randf_range(-30.0, -12.0), _layout.randf_range(-50.0, 40.0))
		_ambient.add_jelly(jp, Color(0.5, 0.9, 1.0) if i % 2 == 0 else Color(0.9, 0.6, 1.0), _layout.randf() * TAU)
	for i in 6:
		var cx := _layout.randf_range(-30.0, 30.0)
		var cz := _layout.randf_range(-10.0, 25.0)
		_ambient.add_crab(Vector3(cx, height_at(cx, cz), cz), self)
	# A few drab schools around the wreck and a group of residents hanging off the superstructure.
	for i in 5:
		var fs := FishSchool.new()
		fs.path_radius = Vector2(_layout.randf_range(10.0, 22.0), _layout.randf_range(8.0, 14.0))
		fs.path_speed = _layout.randf_range(0.05, 0.1) * (1.0 if i % 2 == 0 else -1.0)
		fs.colors = [Color(0.6, 0.62, 0.65), Color(0.45, 0.5, 0.55)] if i % 2 == 0 else [Color(0.75, 0.6, 0.3)]
		fs.fish_scale = _layout.randf_range(0.8, 1.2)
		add_child(fs)
		var c := _wreck_xf * Vector3(_layout.randf_range(-25.0, 25.0), 0, _layout.randf_range(-12.0, 12.0))
		fs.setup(world, _layout.randi_range(18, 30), Vector3(c.x, FLOOR_Y + _layout.randf_range(9.0, 16.0), c.z), 300 + i)
	var res := FishSchool.new()
	res.resident = true
	res.resident_radius = 1.2
	res.colors = [Color(0.5, 0.45, 0.4), Color(0.7, 0.55, 0.25)]
	res.variant = 1
	res.fish_scale = 1.6
	add_child(res)
	res.setup(world, 8, Vector3.ZERO, 399)
	var homes: Array = []
	for i in 8:
		homes.append(_wreck_xf * Vector3(_layout.randf_range(11.0, 24.0), _layout.randf_range(9.0, 15.0), _layout.randf_range(-8.0, 8.0)))
	res.set_homes(homes)


# ------------------------------------------------------------------ dive loop

func start_dive() -> void:
	# The diver is somewhere deep inside, far from the way you'll come in.
	diver = HauntedDiver.new()
	creatures_root.add_child(diver)
	diver.setup(world, self, wreck)
	_groan_t = 6.0


func end_dive() -> void:
	super.end_dive()
	diver = null


func _process(delta: float) -> void:
	# The ship groans and ticks: metal settling, somewhere inside.
	_groan_t -= delta
	if _groan_t <= 0.0 and world != null and world.player != null and world.player.head_under:
		_groan_t = _layout.randf_range(9.0, 20.0)
		var ri := _layout.randi() % wreck.rooms.size()
		var c := wreck.to_global((wreck.rooms[ri]["box"] as AABB).get_center())
		if _layout.randf() < 0.5:
			Sfx.play_at("metal_groan", self, c, 3.0, _layout.randf_range(0.7, 1.1), 60.0)
		else:
			Sfx.play_at("creak", self, c, 2.0, _layout.randf_range(0.35, 0.6))


func reroll_scrap() -> void:
	clear_items()
	rng.seed = GameState.rng.randi()
	var count := rng.randi_range(Balance.WRECK_SCRAP_MIN, Balance.WRECK_SCRAP_MAX)
	# Deeper inside = better odds (each room gets a weight).
	var weights := {"Chain Locker": 2, "Cargo Hold 1": 4, "Cargo Hold 2": 4, "Engine Room": 5, "Crew Corridor": 1,
		"Crew Cabins": 4, "Galley": 2, "Mess Hall": 3, "Captain's Cabin": 5, "Radio Room": 3, "Stairwell": 1, "The Bridge": 4}
	var space := get_world_3d().direct_space_state
	var probe := SphereShape3D.new()
	probe.radius = 0.35
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = probe
	q.collision_mask = Layers.WORLD
	for i in count:
		var pos := Vector3.ZERO
		if rng.randf() < 0.82:
			var total := 0
			for r in wreck.rooms:
				total += int(weights.get(r["name"], 1))
			var pick := rng.randi() % total
			var ri := 0
			for j in wreck.rooms.size():
				pick -= int(weights.get(wreck.rooms[j]["name"], 1))
				if pick < 0:
					ri = j
					break
			var b: AABB = wreck.rooms[ri]["box"]
			for attempt in 40:
				var lp := Vector3(rng.randf_range(b.position.x + 0.7, b.end.x - 0.7), b.position.y + 0.6, rng.randf_range(b.position.z + 0.7, b.end.z - 0.7))
				var gp := wreck.to_global(lp)
				q.transform = Transform3D(Basis(), gp)
				if space.intersect_shape(q, 1).is_empty():
					pos = gp
					break
		if pos == Vector3.ZERO:
			for attempt in 30:
				var lpo := Vector3(rng.randf_range(-30.0, 28.0), 0, rng.randf_range(8.0, 24.0) * (1.0 if rng.randf() < 0.6 else -1.0))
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
		return str(wreck.rooms[ri]["name"])
	var lp := wreck.to_local(p)
	if lp.x > -33.0 and lp.x < 30.0 and absf(lp.z) < 7.5 and lp.y > Wreck.DECK_Y - 0.5 and lp.y < 20.0:
		return "Main Deck"
	if Vector2(p.x, p.z).distance_to(BELL_XZ) < 14.0:
		return "The Landing"
	return "The Debris Field"


func dev_zones() -> Dictionary:
	var z := {
		"The Landing": Vector3(BELL_XZ.x, FLOOR_Y + 2.0, BELL_XZ.y - 6.0),
		"The Debris Field": _wreck_xf * Vector3(2.0, 2.5, 14.0),
		"Main Deck": _wreck_xf * Vector3(-7.0, Wreck.DECK_Y + 1.5, 0.0),
		"Hull breach (outside)": _wreck_xf * Vector3(4.5, 2.5, 9.5),
	}
	z["The Debris Field"].y = height_at(z["The Debris Field"].x, z["The Debris Field"].z) + 2.0
	z["Hull breach (outside)"].y = FLOOR_Y + 1.5
	for r in wreck.rooms:
		var nm: String = r["name"]
		if not z.has(nm):
			var b: AABB = r["box"]
			z[nm] = wreck.to_global(Vector3(b.get_center().x, b.position.y + 0.3, b.get_center().z))
	if diver != null and is_instance_valid(diver):
		z["Near the diver"] = diver.global_position + Vector3(0, 0, 0)
	return z
