class_name ReefSite
extends Location
## The Coral Reef — a dense, maze-like reef (inspired by Subnautica's shallows).
##
## Layout: the seafloor is split into Voronoi cells (~21 m). Every cell becomes one of:
##   reef block (raised 4–8 m, covered in coral, pockmarked with divots), tall reef block,
##   sinkhole (a bowl 7–12 m deep with glowing plants) or sandy clearing.
## Winding ~4 m sand channels run between the cells, so the reef reads as a maze of walls.
## Around that: the Kelp Forest (south), the Drop-off (west, terraced cliff into the dark),
## the Landing (bell plateau), the Sunken Sloop and the Great Arch.
## Monsters: three sharks, each patrolling its own third of the reef (they arrive one by one into
## each dive, and only one hunts you at a time), and moray eels in dens on the reef walls.
##
## Everything comes from one seed (GameState.reef_seed), rolled fresh every time you sail to the
## reef: a new maze, new landmark spots, new dens. The three dives of a visit share the layout.
const SIZE := 240.0
const CELL := 1.5
const LANDING_Y := -24.0
const BELL_XZ := Vector2(0.0, 12.9)
const VCELL := 21.0           # Voronoi cell size
const CH_HALF := 1.7          # half channel width
const WALL := 1.4             # wall slope width
const KELP_R := Vector2(42.0, 28.0)
var LAYOUT_SEED := 20261202
# Landmarks (picked from the seed in _pick_landmarks).
var KELP := Vector2(-4.0, 76.0)
var SLOOP := Vector2(-32.0, 44.0)
var ARCH := Vector2(30.0, -64.0)
const CLIFF_X := -54.0

enum Cell { BLOCK, TALL, PIT, CLEARING }
enum Surf { TOP, WALL_S, CHANNEL, PIT_S, CLEARING_S, KELP_S, CLIFF_S, SAND }

const CORAL_COLORS := [
	Color(1.0, 0.42, 0.55), Color(1.0, 0.56, 0.28), Color(0.72, 0.45, 0.98), Color(0.32, 0.86, 0.82),
	Color(0.98, 0.84, 0.38), Color(0.95, 0.3, 0.36), Color(0.42, 0.68, 1.0), Color(1.0, 0.68, 0.84),
	Color(0.55, 0.95, 0.45), Color(1.0, 0.35, 0.75),
]

var noise := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var divots := FastNoiseLite.new()
var _layout := RandomNumberGenerator.new()
var _cells: Dictionary = {}
var _n := 0
var _stride := 0
var _heights := PackedFloat32Array()
var _surf := PackedByteArray()
var _rocks: Array = []           # [Vector3, radius]
var _shelters: Array = []        # Vector3 interior floor
var _coral_spots: Array = []
var _pits: Array = []            # Vector3 pit centers
var _eels: Array = []
var _placements: Dictionary = {}
var _coral_body: StaticBody3D
var _shark_timer := -1.0
var _sharks_spawned := 0
var shark_homes: Array = []     # territory centres (one per shark), from the seed
var _ambient: AmbientLife


func _init() -> void:
	location_id = "reef"
	display_name = "Coral Reef"
	subtitle = "Shallow  •  Sharks  •  Eels"
	is_dive_site = true
	scrap_pool = "reef"
	fog_density = 0.024
	surface_clarity = 9.0
	fog_color_shallow = Color(0.08, 0.46, 0.58)
	fog_color_deep = Color(0.02, 0.12, 0.24)
	dark_depth = 85.0
	sun_energy = 1.35
	sun_rotation = Vector3(-62, 30, 0)
	sky_top = Color(0.14, 0.36, 0.75)
	sky_horizon = Color(0.55, 0.72, 0.86)
	air_fog_color = Color(0.5, 0.66, 0.8)
	light_shafts = true


func build(w: World) -> void:
	super.build(w)
	name = "CoralReef"
	LAYOUT_SEED = GameState.reef_seed
	_pick_landmarks()
	_pick_territories()
	noise.seed = LAYOUT_SEED
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	detail.seed = LAYOUT_SEED + 1
	detail.frequency = 0.09
	divots.seed = LAYOUT_SEED + 2
	divots.frequency = 0.11
	_layout.seed = LAYOUT_SEED
	_build_terrain()
	_coral_body = Geo.static_body(self, "CoralCollision")
	_build_coral_rocks()
	_build_arches()
	_build_shelters()
	_build_dens()
	_build_great_arch()
	_build_sloop()
	_build_dropoff_rocks()
	_scatter_flora()
	_build_kelp()
	_flush_placements()
	_build_vents_and_glow()
	_build_life()
	_build_bounds()


func get_bell_landing_y() -> float:
	return LANDING_Y + 0.2


func dev_seafloor_point() -> Vector3:
	return Vector3(BELL_XZ.x, LANDING_Y + 1.0, BELL_XZ.y - 5.0)


# ------------------------------------------------------------------ layout maths

func _cell_data(ci: Vector2i) -> Dictionary:
	if _cells.has(ci):
		return _cells[ci]
	var r := RandomNumberGenerator.new()
	r.seed = hash([ci.x, ci.y, LAYOUT_SEED])
	var center := Vector2((ci.x + r.randf_range(0.15, 0.85)) * VCELL, (ci.y + r.randf_range(0.15, 0.85)) * VCELL)
	var roll := r.randf()
	var kind := Cell.BLOCK
	if roll < 0.055:
		kind = Cell.PIT
	elif roll < 0.18:
		kind = Cell.CLEARING
	elif roll < 0.42:
		kind = Cell.TALL
	var d := {"center": center, "kind": kind, "h": r.randf_range(4.0, 6.0) + (2.5 if kind == Cell.TALL else 0.0), "depth": r.randf_range(7.0, 12.0)}
	_cells[ci] = d
	return d


## Returns [edge_distance_m, cell Dictionary].
func _voronoi(x: float, z: float) -> Array:
	var p := Vector2(x, z)
	var ci := Vector2i(floori(x / VCELL), floori(z / VCELL))
	var d1 := INF
	var d2 := INF
	var best: Dictionary = {}
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			var c := _cell_data(ci + Vector2i(ox, oy))
			var cp: Vector2 = c["center"]
			var dd := p.distance_to(cp)
			if dd < d1:
				d2 = d1
				d1 = dd
				best = c
			elif dd < d2:
				d2 = dd
	return [(d2 - d1) * 0.5 + noise.get_noise_2d(x * 3.0, z * 3.0) * 1.1, best]


func _kelp_w(x: float, z: float) -> float:
	var q := Vector2((x - KELP.x) / KELP_R.x, (z - KELP.y) / KELP_R.y)
	return 1.0 - smoothstep(0.75, 1.15, q.length())


func _landing_w(x: float, z: float) -> float:
	return 1.0 - smoothstep(9.0, 17.0, Vector2(x, z).distance_to(BELL_XZ))


## Height + surface classification straight from the layout (used to build the terrain grid).
func _raw(x: float, z: float) -> Array:
	var chan := -24.8 + noise.get_noise_2d(x, z) * 1.4
	var v := _voronoi(x, z)
	var e: float = v[0]
	var c: Dictionary = v[1]
	var kind: int = c["kind"]
	var h := chan
	var surf := Surf.CHANNEL
	match kind:
		Cell.BLOCK, Cell.TALL:
			var top := chan + float(c["h"]) + detail.get_noise_2d(x, z) * 0.7
			top -= maxf(divots.get_noise_2d(x, z) - 0.45, 0.0) * 9.0
			var t := smoothstep(CH_HALF, CH_HALF + WALL, e)
			h = lerpf(chan, top, t)
			surf = Surf.TOP if t > 0.85 else (Surf.WALL_S if t > 0.1 else Surf.CHANNEL)
		Cell.PIT:
			var t2 := smoothstep(CH_HALF, CH_HALF + 7.0, e)
			h = chan - float(c["depth"]) * t2 * t2 * (3.0 - 2.0 * t2)
			surf = Surf.PIT_S if t2 > 0.2 else Surf.CHANNEL
		_:
			h = chan + 0.5 * smoothstep(CH_HALF, CH_HALF + 3.0, e)
			surf = Surf.CLEARING_S if e > CH_HALF else Surf.CHANNEL
	# Kelp forest: sandy dunes.
	var kw := _kelp_w(x, z)
	if kw > 0.0:
		var kelp_floor := -27.0 + noise.get_noise_2d(x * 1.7, z * 1.7) * 1.8
		h = lerpf(h, kelp_floor, kw)
		if kw > 0.5:
			surf = Surf.KELP_S
	# Wreck clearing: the sloop sits in a sandy scour hollow ringed by coral walls.
	var sw := 1.0 - smoothstep(8.0, 14.0, Vector2(x, z).distance_to(SLOOP))
	if sw > 0.0:
		h = lerpf(h, -26.0 + noise.get_noise_2d(x * 2.0, z * 2.0) * 0.5, sw)
		if sw > 0.5:
			surf = Surf.SAND
	# Landing plateau.
	var lw := _landing_w(x, z)
	if lw > 0.0:
		h = lerpf(h, LANDING_Y + noise.get_noise_2d(x * 2.0, z * 2.0) * 0.4, lw)
		if lw > 0.5:
			surf = Surf.SAND
	if Vector2(x, z).distance_to(BELL_XZ) < 7.5:
		h = LANDING_Y
	# Drop-off: terraced cliff into the dark.
	if x < CLIFF_X + 6.0:
		var past := CLIFF_X + 6.0 - x
		var drop := smoothstep(5.0, 8.0, past) * 13.0 + smoothstep(13.0, 16.0, past) * 14.0 + smoothstep(23.0, 30.0, past) * 34.0
		var face := noise.get_noise_2d(z * 0.3, x * 0.3) * 2.5
		h = minf(h, -24.0 - drop + face * smoothstep(5.0, 9.0, past))
		if past > 4.0:
			surf = Surf.CLIFF_S
	# Rim (except the abyss side).
	var rim := maxf(maxf(absf(z), x) - 95.0, 0.0)
	h += rim * 1.0
	return [h, surf]


func _grid_index(x: float, z: float) -> Vector2i:
	var half := SIZE * 0.5
	return Vector2i(clampi(roundi((x + half) / CELL), 0, _n), clampi(roundi((z + half) / CELL), 0, _n))


## Height of the built terrain (bilinear on the mesh grid) — matches the collision.
func height_at(x: float, z: float) -> float:
	if _heights.is_empty():
		return float(_raw(x, z)[0])
	var half := SIZE * 0.5
	var fx := clampf((x + half) / CELL, 0.0, float(_n) - 0.001)
	var fz := clampf((z + half) / CELL, 0.0, float(_n) - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := _heights[iz * _stride + ix]
	var h10 := _heights[iz * _stride + ix + 1]
	var h01 := _heights[(iz + 1) * _stride + ix]
	var h11 := _heights[(iz + 1) * _stride + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func surface_at(x: float, z: float) -> int:
	var g := _grid_index(x, z)
	return _surf[g.y * _stride + g.x]


## Direction (xz) pointing out of the reef toward the nearest channel.
func _toward_channel(x: float, z: float) -> Vector3:
	var e0: float = _voronoi(x, z)[0]
	var ex: float = _voronoi(x + 0.5, z)[0]
	var ez: float = _voronoi(x, z + 0.5)[0]
	var g := Vector3(e0 - ex, 0.0, e0 - ez)
	return g.normalized() if g.length() > 0.0001 else Vector3.FORWARD


# ------------------------------------------------------------------ terrain

## Kelp forest on the north or south side, the wreck west of the landing, the arch opposite the kelp.
## The drop-off is always the west edge (the boat anchors facing it).
func _pick_landmarks() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = LAYOUT_SEED * 7 + 3
	var kelp_side := -1.0 if r.randf() < 0.5 else 1.0
	KELP = Vector2(r.randf_range(-8.0, 34.0), kelp_side * r.randf_range(66.0, 76.0))
	# Keep the wreck's sandy hollow well away from the landing, so the reef right around the bell is
	# always solid maze (a hollow next to the landing plateau made the start area look bare).
	var bell := Vector2(BELL_XZ.x, BELL_XZ.y)
	for attempt in 20:
		SLOOP = Vector2(r.randf_range(-42.0, -26.0), (-1.0 if r.randf() < 0.5 else 1.0) * r.randf_range(30.0, 62.0))
		if SLOOP.distance_to(bell) >= 46.0 and SLOOP.distance_to(KELP) > 34.0:
			break
	ARCH = Vector2(r.randf_range(12.0, 52.0), -kelp_side * r.randf_range(50.0, 70.0))


## Three shark territories, 120 deg apart around the landing. They don't overlap, and none of them
## covers the bell's plateau.
func _pick_territories() -> void:
	shark_homes.clear()
	var base := float(LAYOUT_SEED % 360) * PI / 180.0
	for i in Balance.SHARK_COUNT:
		var a := base + TAU * float(i) / float(Balance.SHARK_COUNT)
		var c := Vector2(BELL_XZ.x, BELL_XZ.y) + Vector2(cos(a), sin(a)) * Balance.SHARK_TERRITORY_DIST
		c = c.clamp(Vector2(-70, -70), Vector2(70, 70))
		shark_homes.append(Vector3(c.x, 0.0, c.y))


func _build_terrain() -> void:
	_n = int(SIZE / CELL)
	_stride = _n + 1
	var half := SIZE * 0.5
	_heights.resize(_stride * _stride)
	_surf.resize(_stride * _stride)
	for iz in _stride:
		for ix in _stride:
			var r := _raw(-half + ix * CELL, -half + iz * CELL)
			_heights[iz * _stride + ix] = r[0]
			_surf[iz * _stride + ix] = r[1]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in _stride:
		for ix in _stride:
			var x := -half + ix * CELL
			var z := -half + iz * CELL
			var h := _heights[iz * _stride + ix]
			var hl := _heights[iz * _stride + maxi(ix - 1, 0)]
			var hr := _heights[iz * _stride + mini(ix + 1, _n)]
			var hd := _heights[maxi(iz - 1, 0) * _stride + ix]
			var hu := _heights[mini(iz + 1, _n) * _stride + ix]
			var nrm := Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			st.set_normal(nrm)
			st.set_color(_floor_color(x, z, h, nrm, _surf[iz * _stride + ix]))
			st.add_vertex(Vector3(x, h, z))
	for iz in _n:
		for ix in _n:
			var i00 := iz * _stride + ix
			var i10 := i00 + 1
			var i01 := i00 + _stride
			var i11 := i01 + 1
			st.add_index(i00)
			st.add_index(i10)
			st.add_index(i11)
			st.add_index(i00)
			st.add_index(i11)
			st.add_index(i01)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "SeafloorMesh"
	mi.mesh = mesh
	mi.material_override = Shaders.reef(Color.WHITE, 1.0, 0.55, 0.0, 1.0, 0.18, 0.0, false)
	add_child(mi)
	var body := Geo.static_body(self, "Seafloor")
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	Geo.add_shape(body, shape, Vector3.ZERO)


func _floor_color(x: float, z: float, h: float, nrm: Vector3, surf: int) -> Color:
	var n := detail.get_noise_2d(x * 0.4, z * 0.4)
	var sand := Color(0.7, 0.64, 0.5)
	var c := sand
	match surf:
		Surf.TOP:
			# Reef tops: crusty coral rubble in pinks/purples/greens rather than sand.
			c = Color(0.62, 0.42, 0.5).lerp(Color(0.45, 0.42, 0.6), n * 0.5 + 0.5)
			if n > 0.35:
				c = c.lerp(Color(0.35, 0.55, 0.3), 0.6)
		Surf.WALL_S:
			c = Color(0.36, 0.3, 0.34).lerp(Color(0.62, 0.3, 0.45), clampf(n * 0.8 + 0.4, 0.0, 1.0))
			var m := detail.get_noise_2d(x * 1.3, z * 1.3 + 40.0)
			if m > 0.25:
				c = c.lerp(Color(0.85, 0.5, 0.25), 0.5)
			elif m < -0.3:
				c = c.lerp(Color(0.3, 0.5, 0.45), 0.5)
		Surf.PIT_S:
			c = Color(0.34, 0.36, 0.4).lerp(Color(0.25, 0.4, 0.42), n * 0.5 + 0.5)
		Surf.KELP_S:
			c = Color(0.46, 0.43, 0.32).lerp(Color(0.38, 0.42, 0.26), n * 0.5 + 0.5)
		Surf.CLIFF_S:
			c = Color(0.3, 0.32, 0.36)
		_:
			if n > 0.3:
				c = c.lerp(Color(0.42, 0.52, 0.32), clampf((n - 0.3) * 2.0, 0.0, 0.5))
	var steep := clampf((1.0 - nrm.y) * 2.2, 0.0, 1.0)
	if surf != Surf.WALL_S:
		c = c.lerp(Color(0.42, 0.36, 0.38), steep * 0.6)
	return c.darkened(clampf((-h - 24.0) / 50.0, 0.0, 0.55))


# ------------------------------------------------------------------ structures

func _rock_mat() -> ShaderMaterial:
	return Shaders.reef(Color(0.55, 0.5, 0.48), 0.95, 0.55)


func _add_rock(pos: Vector3, s: float, variant: int, tint: Color, collide: bool = true) -> void:
	var mesh := ReefFlora.get_mesh("rock", variant)
	var body := Geo.static_body(self, "Rock", pos, Vector3(0, _layout.randf() * 360.0, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = Vector3.ONE * s
	mi.material_override = Shaders.reef(tint, 0.95, 0.55)
	body.add_child(mi)
	if collide:
		var pts := PackedVector3Array()
		for p in (mesh.create_convex_shape() as ConvexPolygonShape3D).points:
			pts.append(p * s)
		var sh := ConvexPolygonShape3D.new()
		sh.points = pts
		Geo.add_shape(body, sh, Vector3.ZERO)
	_rocks.append([pos, s])


func _near_rock(x: float, z: float, margin: float) -> bool:
	for rk in _rocks:
		var c: Vector3 = rk[0]
		var r: float = rk[1]
		if Vector2(c.x, c.z).distance_to(Vector2(x, z)) < r + margin:
			return true
	return false


func _near_any(list: Array, x: float, z: float, r: float) -> bool:
	for p in list:
		var v: Vector3 = p
		if Vector2(v.x, v.z).distance_to(Vector2(x, z)) < r:
			return true
	return false


func _build_coral_rocks() -> void:
	# Encrusted boulders on reef tops and walls: break up the silhouette and make the maze solid.
	var tints := [Color(0.62, 0.45, 0.52), Color(0.5, 0.47, 0.6), Color(0.58, 0.52, 0.45), Color(0.45, 0.55, 0.5)]
	var placed := 0
	var tries := 0
	while placed < 560 and tries < 9000:
		tries += 1
		var x := _layout.randf_range(-92.0, 92.0)
		var z := _layout.randf_range(-92.0, 92.0)
		var sf := surface_at(x, z)
		if sf != Surf.TOP and sf != Surf.WALL_S:
			continue
		if Vector2(x, z).distance_to(BELL_XZ) < 18.0 or _near_rock(x, z, 1.0):
			continue
		var s := _layout.randf_range(0.8, 2.6) if sf == Surf.TOP else _layout.randf_range(0.9, 2.0)
		_add_rock(Vector3(x, height_at(x, z) - s * 0.3, z), s, _layout.randi() % 6, tints[_layout.randi() % tints.size()])
		placed += 1


func _build_arches() -> void:
	# Rock lintels spanning channels: swim-throughs that make the maze feel 3D.
	var made := 0
	var tries := 0
	while made < 14 and tries < 3000:
		tries += 1
		var x := _layout.randf_range(-85.0, 85.0)
		var z := _layout.randf_range(-85.0, 85.0)
		if surface_at(x, z) != Surf.CHANNEL or _kelp_w(x, z) > 0.2 or x < CLIFF_X + 8.0:
			continue
		if Vector2(x, z).distance_to(BELL_XZ) < 22.0:
			continue
		var v := _voronoi(x, z)
		var c: Dictionary = v[1]
		if int(c["kind"]) == Cell.PIT or int(c["kind"]) == Cell.CLEARING:
			continue
		var across := _toward_channel(x, z)
		var floor_y := height_at(x, z)
		var top_y := floor_y + float(c["h"]) - 0.6
		var yaw := atan2(across.x, across.z)
		var b := Geo.static_body(self, "SwimThrough%d" % made, Vector3(x, 0, z), Vector3(0, rad_to_deg(yaw), 0))
		var k := MeshKit.new()
		k.rock(1.0, Transform3D(Basis().scaled(Vector3(1.6, 1.1, 4.6)), Vector3(0, top_y, 0)), Color(0.9, 0.85, 0.85), 900 + made, 5, 9, 0.25)
		var sh := BoxShape3D.new()
		sh.size = Vector3(2.6, 1.6, 8.0)
		Geo.add_shape(b, sh, Vector3(0, top_y, 0))
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit()
		mi.material_override = Shaders.reef(Color(0.6, 0.48, 0.52), 0.95, 0.55)
		b.add_child(mi)
		for i in 5:
			_place("soft" if i % 2 == 0 else "staghorn", i % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU), b.to_global(Vector3(_layout.randf_range(-0.6, 0.6), top_y + 0.9, _layout.randf_range(-3.0, 3.0)))), _coral_color())
		made += 1


func _build_shelters() -> void:
	# Small rock caves at the foot of reef walls: 1.4 m doorway — a diver fits, a shark doesn't.
	var made := 0
	var tries := 0
	while made < 14 and tries < 4000:
		tries += 1
		var x := _layout.randf_range(-85.0, 85.0)
		var z := _layout.randf_range(-85.0, 85.0)
		var sf := surface_at(x, z)
		if sf != Surf.CHANNEL and sf != Surf.CLEARING_S and sf != Surf.KELP_S:
			continue
		if Vector2(x, z).distance_to(BELL_XZ) < 16.0 or _near_any(_shelters, x, z, 22.0) or x < CLIFF_X + 6.0 or _near_rock(x, z, 1.5):
			continue
		var h := height_at(x, z)
		var out := _toward_channel(x, z)
		var b := Geo.static_body(self, "Shelter%d" % made, Vector3(x, h, z), Vector3(0, rad_to_deg(atan2(-out.x, -out.z)), 0))
		var k := MeshKit.new()
		var inner := 2.2
		var wt := 0.8
		var hh := 2.4
		var tw := 1.4
		var parts := [
			[Vector3(inner + 2.0 * wt, hh + 1.0, wt), Vector3(0, hh * 0.5 - 0.5, inner * 0.5 + wt * 0.5)],
			[Vector3(wt, hh + 1.0, inner), Vector3(inner * 0.5 + wt * 0.5, hh * 0.5 - 0.5, 0)],
			[Vector3(wt, hh + 1.0, inner), Vector3(-inner * 0.5 - wt * 0.5, hh * 0.5 - 0.5, 0)],
			[Vector3((inner - tw) * 0.5 + wt, hh + 1.0, wt), Vector3(tw * 0.5 + ((inner - tw) * 0.5 + wt) * 0.5, hh * 0.5 - 0.5, -inner * 0.5 - wt * 0.5)],
			[Vector3((inner - tw) * 0.5 + wt, hh + 1.0, wt), Vector3(-tw * 0.5 - ((inner - tw) * 0.5 + wt) * 0.5, hh * 0.5 - 0.5, -inner * 0.5 - wt * 0.5)],
			[Vector3(inner + 2.0 * wt + 0.4, 1.0, inner + 2.0 * wt + 0.4), Vector3(0, hh + 0.5, 0)],
		]
		for part in parts:
			var sz: Vector3 = part[0]
			var pos: Vector3 = part[1]
			var sh := BoxShape3D.new()
			sh.size = sz
			Geo.add_shape(b, sh, pos)
			k.box(sz, Transform3D(Basis(), pos), Color(0.82, 0.76, 0.76))
		k.rock(2.0, Transform3D(Basis(), Vector3(0.3, hh + 1.1, 0.4)), Color(0.9, 0.8, 0.82), 60 + made, 4, 8, 0.32)
		k.rock(1.3, Transform3D(Basis(), Vector3(1.6, 0.7, 1.2)), Color(0.85, 0.78, 0.8), 70 + made, 4, 7, 0.3)
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit()
		mi.material_override = _rock_mat()
		b.add_child(mi)
		var glow := OmniLight3D.new()
		glow.light_color = Color(0.35, 1.0, 0.85)
		glow.light_energy = 0.5
		glow.omni_range = 3.5
		glow.position = Vector3(0, 1.4, 0)
		glow.shadow_enabled = false
		b.add_child(glow)
		for g in 3:
			_place("anemone", g, Transform3D(Basis().scaled(Vector3.ONE * 0.55), b.to_global(Vector3(-0.7 + g * 0.7, 0.0, 0.75))), Color(0.35, 1.0, 0.85))
		for g2 in 4:
			_place("soft", g2 % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU), b.to_global(Vector3(_layout.randf_range(-1.6, 1.6), hh + 1.0, _layout.randf_range(-1.6, 1.6)))), _coral_color())
		_shelters.append(b.to_global(Vector3.ZERO))
		_rocks.append([b.to_global(Vector3.ZERO), 2.2])
		made += 1


func _build_dens() -> void:
	# Eel dens: a boulder in a reef wall with a dark hole facing the channel.
	var made := 0
	var tries := 0
	while made < 12 and tries < 5000:
		tries += 1
		var x := _layout.randf_range(-85.0, 85.0)
		var z := _layout.randf_range(-85.0, 85.0)
		if surface_at(x, z) != Surf.WALL_S:
			continue
		if Vector2(x, z).distance_to(BELL_XZ) < 26.0 or _near_any(_shelters, x, z, 10.0) or x < CLIFF_X + 6.0:
			continue
		var den_ok := true
		for e in _eels:
			var ee := e as Eel
			if Vector2(ee.den_mouth.x, ee.den_mouth.z).distance_to(Vector2(x, z)) < 18.0:
				den_ok = false
				break
		if not den_ok:
			continue
		var out := _toward_channel(x, z)
		var dir := (out + Vector3(0, 0.25, 0)).normalized()
		var center := Vector3(x, height_at(x, z) + 0.6, z)
		_add_rock(center, 1.5, made % 6, Color(0.5, 0.44, 0.46))
		var mouth := center + dir * 1.3
		var hole := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.42
		hm.bottom_radius = 0.42
		hm.height = 0.04
		hole.mesh = hm
		hole.material_override = Geo.mat(Color(0.02, 0.02, 0.02))
		add_child(hole)
		hole.global_transform = Transform3D(MeshKit.basis_y(dir), mouth - dir * 0.08)
		var eel := Eel.new()
		residents_root().add_child(eel)
		eel.setup(world, mouth, dir, LAYOUT_SEED + made)
		_eels.append(eel)
		for i in 4:
			_place("anemone" if i < 2 else "tubes", i % 3, Transform3D(Basis().scaled(Vector3.ONE * 0.7), center + Vector3(_layout.randf_range(-1.4, 1.4), 1.0, _layout.randf_range(-1.4, 1.4))), _coral_color())
		made += 1


var _residents: Node3D


func residents_root() -> Node3D:
	if _residents == null:
		_residents = Node3D.new()
		_residents.name = "Residents"
		add_child(_residents)
	return _residents


func _build_great_arch() -> void:
	var h := height_at(ARCH.x, ARCH.y)
	var b := Geo.static_body(self, "GreatArch", Vector3(ARCH.x, h, ARCH.y), Vector3(0, 25, 0))
	var k := MeshKit.new()
	for s in [-1.0, 1.0]:
		var px := float(s) * 5.5
		for lvl in 5:
			k.rock(2.8 - lvl * 0.25, Transform3D(Basis(), Vector3(px + sin(lvl * 1.7) * 0.4, 1.0 + lvl * 3.0, cos(lvl * 2.1) * 0.4)), Color(0.9, 0.84, 0.82), 500 + lvl + int(s * 10.0), 5, 9, 0.28)
		var cyl := CylinderShape3D.new()
		cyl.radius = 2.4
		cyl.height = 16.0
		Geo.add_shape(b, cyl, Vector3(px, 7.0, 0))
	k.rock(1.0, Transform3D(Basis().scaled(Vector3(9.0, 2.2, 3.0)), Vector3(0, 15.0, 0)), Color(0.88, 0.82, 0.8), 777, 5, 10, 0.25)
	var lintel := BoxShape3D.new()
	lintel.size = Vector3(16.0, 3.2, 4.4)
	Geo.add_shape(b, lintel, Vector3(0, 15.0, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = Shaders.reef(Color(0.6, 0.52, 0.55), 0.95, 0.55)
	b.add_child(mi)
	for i in 14:
		var sp := b.to_global(Vector3(_layout.randf_range(-7, 7), 16.2, _layout.randf_range(-1.6, 1.6)))
		_place(["soft", "fan", "staghorn", "anemone"][i % 4], i % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * _layout.randf_range(0.8, 1.3)), sp), _coral_color())
	_rocks.append([Vector3(ARCH.x, h, ARCH.y), 7.0])


func _build_sloop() -> void:
	var h := height_at(SLOOP.x, SLOOP.y)
	var root := Geo.static_body(self, "SunkenSloop", Vector3(SLOOP.x, h + 0.3, SLOOP.y), Vector3(-6, 35, 28))
	var k := MeshKit.new()
	var stations := 10
	var half_len := 4.6
	var rows := [[1.0, 0.65], [1.0, 0.1], [0.82, -0.55], [0.45, -0.95], [0.0, -1.1]]
	var prev: Array = []
	var weathered := Color(0.32, 0.4, 0.36)
	var band := Color(0.7, 0.68, 0.6)
	for si in stations + 1:
		var z := lerpf(-half_len, half_len, float(si) / float(stations))
		var u := z / half_len
		var w := 1.5 * (sqrt(maxf(1.0 - u * u, 0.0)) if u < 0.0 else (1.0 - 0.35 * u * u))
		var ring: Array = []
		for r in rows:
			var rr: Array = r
			ring.append(Vector3(w * float(rr[0]), float(rr[1]), z))
		if si > 0:
			for side in [-1.0, 1.0]:
				var sg: float = side
				for ri in rows.size() - 1:
					var a: Vector3 = prev[ri]
					var b2: Vector3 = prev[ri + 1]
					var c: Vector3 = ring[ri + 1]
					var d: Vector3 = ring[ri]
					a.x *= sg
					b2.x *= sg
					c.x *= sg
					d.x *= sg
					var col := band if ri == 0 else weathered.darkened(_layout.randf() * 0.2)
					if _layout.randf() < 0.15:
						col = Color(0.3, 0.45, 0.25)
					var hint := Vector3(sg, 0.0, 0.0) + Vector3(0, -0.3 if ri > 1 else 0.0, 0)
					k.flat_tri(a, b2, c, hint, col)
					k.flat_tri(a, c, d, hint, col)
			var p0: Vector3 = prev[0]
			var p1: Vector3 = ring[0]
			if _layout.randf() > 0.25:
				k.quad(Vector3(-p0.x, 0.55, p0.z), Vector3(p0.x, 0.55, p0.z), Vector3(p1.x, 0.55, p1.z), Vector3(-p1.x, 0.55, p1.z), Vector3.UP, Color(0.36, 0.28, 0.2))
		prev = ring
	k.rod(Vector3(0, 0.5, -0.8), Vector3(0.3, 5.2, -0.6), 0.1, 0.07, Color(0.38, 0.3, 0.22), 8)
	k.rod(Vector3(0.3, 5.2, -0.6), Vector3(1.6, 4.0, 0.9), 0.06, 0.05, Color(0.36, 0.28, 0.2), 6)
	k.rod(Vector3(0.05, 1.6, -0.75), Vector3(0.0, 1.5, 2.6), 0.06, 0.05, Color(0.36, 0.28, 0.2), 6)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = Shaders.reef(Color.WHITE, 0.9, 0.5, 0.0, 1.0, 0.0, 0.0, false)
	root.add_child(mi)
	var sail := MeshInstance3D.new()
	var sk := MeshKit.new()
	sk.slab([Vector2(0.0, 0.0), Vector2(2.6, 0.2), Vector2(1.9, 1.6), Vector2(0.5, 3.4), Vector2(0.0, 3.6)], 0.02, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO), Color(0.78, 0.74, 0.66))
	sail.mesh = sk.commit()
	sail.material_override = Shaders.reef(Color.WHITE, 0.95, 0.45, 0.04, 0.8, 0.0, 0.0, false)
	sail.position = Vector3(0.1, 1.7, -0.7)
	root.add_child(sail)
	var hull_shape := BoxShape3D.new()
	hull_shape.size = Vector3(2.8, 1.6, 8.6)
	Geo.add_shape(root, hull_shape, Vector3(0, -0.2, 0))
	var mast := CylinderShape3D.new()
	mast.radius = 0.15
	mast.height = 4.8
	Geo.add_shape(root, mast, Vector3(0.15, 2.9, -0.7), Vector3(0, 0, -4))
	for i in 12:
		_place(["tubes", "anemone", "soft", "fan"][i % 4], i % 2, Transform3D(Basis().scaled(Vector3.ONE * 0.7), root.to_global(Vector3(_layout.randf_range(-1.2, 1.2), 0.6, _layout.randf_range(-3.5, 3.5)))), _coral_color())
	_rocks.append([Vector3(SLOOP.x, h, SLOOP.y), 5.0])


func _build_dropoff_rocks() -> void:
	# Boulders and outcrops along the cliff and on its ledges; coral clings to the ledges.
	for i in 40:
		var z := _layout.randf_range(-90.0, 90.0)
		var x := CLIFF_X + _layout.randf_range(-26.0, 4.0)
		var s := _layout.randf_range(1.5, 4.0)
		_add_rock(Vector3(x, height_at(x, z) - s * 0.2, z), s, _layout.randi() % 6, Color(0.38, 0.4, 0.44))
	for i in 900:
		var z2 := _layout.randf_range(-90.0, 90.0)
		var x2 := CLIFF_X + (_layout.randf_range(-6.0, 8.0) if i % 2 == 0 else _layout.randf_range(-26.0, 8.0))
		var h := height_at(x2, z2)
		var slope := absf(height_at(x2 + 1.0, z2) - height_at(x2 - 1.0, z2))
		if slope > 2.0:
			continue
		var kind: String = ["fan", "sponge", "soft", "tubes", "glow", "staghorn", "brain", "table"][_layout.randi() % 8]
		var col := _coral_color() if kind != "glow" else Color(0.3, 0.85, 1.0)
		_place(kind, _layout.randi() % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * _layout.randf_range(0.9, 1.9)), Vector3(x2, h - 0.05, z2)), col)


# ------------------------------------------------------------------ flora

func _coral_color() -> Color:
	return CORAL_COLORS[_layout.randi() % CORAL_COLORS.size()]


func _place(type: String, variant: int, xf: Transform3D, color: Color) -> void:
	var cx := clampi(floori((xf.origin.x + 120.0) / 40.0), 0, 5)
	var cz := clampi(floori((xf.origin.z + 120.0) / 40.0), 0, 5)
	var key := "%s:%d:%d:%d" % [type, variant, cx, cz]
	if not _placements.has(key):
		_placements[key] = []
	(_placements[key] as Array).append([xf, color])


func _scatter_flora() -> void:
	var tries := 0
	var placed := 0
	while placed < 10000 and tries < 70000:
		tries += 1
		var x := _layout.randf_range(-93.0, 93.0)
		var z := _layout.randf_range(-93.0, 93.0)
		var sf := surface_at(x, z)
		var accept := 0.0
		match sf:
			Surf.TOP:
				accept = 1.0
			Surf.WALL_S:
				accept = 1.0
			Surf.PIT_S:
				accept = 0.85
			Surf.CHANNEL:
				accept = 0.16
			Surf.CLEARING_S:
				accept = 0.14
			Surf.SAND:
				accept = 0.05 if Vector2(x, z).distance_to(BELL_XZ) > 8.0 else 0.0
			Surf.KELP_S:
				accept = 0.04
		if _layout.randf() > accept or _near_rock(x, z, 0.2):
			continue
		var h := height_at(x, z)
		var c := _coral_color()
		var yaw := Basis(Vector3.UP, _layout.randf() * TAU)
		var s := _layout.randf_range(0.7, 1.5)
		var pos := Vector3(x, h - 0.05, z)
		var r := _layout.randf()
		match sf:
			Surf.TOP:
				s *= _layout.randf_range(1.1, 1.7)
				if r < 0.24:
					_place("staghorn", _layout.randi() % 4, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
				elif r < 0.36:
					var bs := s * _layout.randf_range(0.7, 1.2)
					_place("brain", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * bs), pos - Vector3(0, 0.15, 0)), c.lerp(Color(0.85, 0.75, 0.55), 0.45))
					_collide_sphere(pos + Vector3(0, 0.1 * bs, 0), 0.7 * bs)
				elif r < 0.47:
					_place("table", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
					# (no collision: wide table discs were snagging divers)
				elif r < 0.58:
					_place("tubes", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
				elif r < 0.66:
					_place("sponge", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c.lerp(Color(0.9, 0.55, 0.3), 0.4))
					_collide_cyl(pos + Vector3(0, 0.55 * s, 0), 0.3 * s, 1.0 * s)
				elif r < 0.76:
					_place("soft", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
				elif r < 0.86:
					_place("anemone", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c.lightened(0.1))
				else:
					_place("fan", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s * 1.4), pos), c)
				if _layout.randf() < 0.08:
					_coral_spots.append(pos + Vector3(0, 1.0, 0))
			Surf.WALL_S:
				# Coral growing out of the walls: tilt outward toward the channel.
				var kind: String = ["fan", "sponge", "soft", "anemone", "tubes", "staghorn", "table"][_layout.randi() % 7]
				var out := _toward_channel(x, z)
				var tilt := Basis(out.cross(Vector3.UP).normalized(), -0.5) if out.cross(Vector3.UP).length() > 0.01 else Basis()
				_place(kind, _layout.randi() % 2, Transform3D((tilt * yaw).scaled(Vector3.ONE * s * 1.2), pos), c)
				if _layout.randf() < 0.05:
					_coral_spots.append(pos + Vector3(0, 0.8, 0))
			Surf.PIT_S:
				if r < 0.45:
					_place("glow", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), [Color(0.3, 0.9, 1.0), Color(0.6, 0.4, 1.0), Color(0.3, 1.0, 0.6)][_layout.randi() % 3])
				elif r < 0.6:
					_place("tubes", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c.darkened(0.2))
				elif r < 0.8:
					_place(["fan", "sponge", "soft"][_layout.randi() % 3], _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s * 1.1), pos), c.darkened(0.1))
				else:
					_place("anemone", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
			_:
				if r < 0.5:
					_place("anemone", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s * 0.8), pos), c)
				elif r < 0.75:
					_place("tubes", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s * 0.7), pos), c)
				else:
					_place("sponge", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s * 0.7), pos), c)
		placed += 1

	# Seagrass meadows in channels, clearings and around the landing.
	var grass_n := 0
	tries = 0
	while grass_n < 9000 and tries < 40000:
		tries += 1
		var gx := _layout.randf_range(-92.0, 92.0)
		var gz := _layout.randf_range(-92.0, 92.0)
		var gs := surface_at(gx, gz)
		if not (gs == Surf.CHANNEL or gs == Surf.CLEARING_S or gs == Surf.SAND or gs == Surf.KELP_S or gs == Surf.TOP):
			continue
		if detail.get_noise_2d(gx * 0.25, gz * 0.25) < (0.25 if gs == Surf.TOP else -0.05) or Vector2(gx, gz).distance_to(BELL_XZ) < 6.0:
			continue
		var b := Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3(1.0, _layout.randf_range(0.5, 1.6), 1.0))
		_place("grass", 0, Transform3D(b, Vector3(gx, height_at(gx, gz) - 0.05, gz)), Color(0.36, 0.6, 0.28).lerp(Color(0.55, 0.68, 0.3), _layout.randf()))
		grass_n += 1

	# Coral rubble / pebbles on channel floors.
	var pebbles := 0
	tries = 0
	while pebbles < 2200 and tries < 12000:
		tries += 1
		var px := _layout.randf_range(-92.0, 92.0)
		var pz := _layout.randf_range(-92.0, 92.0)
		var ps := surface_at(px, pz)
		if ps != Surf.CHANNEL and ps != Surf.CLEARING_S and ps != Surf.PIT_S:
			continue
		var pc := Color(0.62, 0.55, 0.55).lerp(Color(0.8, 0.55, 0.6), _layout.randf())
		_place("rock", _layout.randi() % 6, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * _layout.randf_range(0.1, 0.35)), Vector3(px, height_at(px, pz) - 0.03, pz)), pc)
		pebbles += 1

	# Little critters on the sand.
	for i in 260:
		var sx := _layout.randf_range(-90.0, 90.0)
		var sz := _layout.randf_range(-90.0, 90.0)
		var ss := surface_at(sx, sz)
		if ss == Surf.CLIFF_S or _near_rock(sx, sz, 0.2):
			continue
		var sh := height_at(sx, sz)
		var yaw2 := Basis(Vector3.UP, _layout.randf() * TAU)
		match i % 3:
			0:
				_place("starfish", 0, Transform3D(yaw2.scaled(Vector3.ONE * _layout.randf_range(0.8, 1.4)), Vector3(sx, sh, sz)),
					[Color(1.0, 0.45, 0.2), Color(0.95, 0.25, 0.35), Color(0.4, 0.5, 1.0)][_layout.randi() % 3])
			1:
				_place("urchin", 0, Transform3D(yaw2, Vector3(sx, sh - 0.03, sz)), Color(0.35, 0.2, 0.45))
			_:
				_place("shell", 0, Transform3D(yaw2.scaled(Vector3.ONE * _layout.randf_range(0.8, 1.5)), Vector3(sx, sh, sz)), Color(0.95, 0.88, 0.8))


func _collide_sphere(pos: Vector3, r: float) -> void:
	var s := SphereShape3D.new()
	s.radius = r
	Geo.add_shape(_coral_body, s, pos)


func _collide_cyl(pos: Vector3, r: float, h: float) -> void:
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	Geo.add_shape(_coral_body, c, pos)


func _build_kelp() -> void:
	var list: Array = []
	var tries := 0
	while list.size() < 650 and tries < 6000:
		tries += 1
		var a := _layout.randf() * TAU
		var r := sqrt(_layout.randf())
		var x := KELP.x + cos(a) * r * KELP_R.x * 1.05
		var z := KELP.y + sin(a) * r * KELP_R.y * 1.05
		if _near_rock(x, z, 0.6) or Vector2(x, z).distance_to(SLOOP) < 7.0:
			continue
		var s := _layout.randf_range(0.6, 1.35)
		var pos := Vector3(x, height_at(x, z) - 0.1, z)
		list.append([Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * s), pos), Color(1, 1, 1).darkened(_layout.randf() * 0.25)])
		# Glowing seed clusters (like Subnautica's creepvine).
		if _layout.randf() < 0.45:
			for c in _layout.randi_range(1, 3):
				var sy := _layout.randf_range(4.0, 11.0) * s
				_place("seeds", 0, Transform3D(Basis().scaled(Vector3.ONE * _layout.randf_range(0.8, 1.3)), pos + Vector3(_layout.randf_range(-0.15, 0.15), sy, _layout.randf_range(-0.15, 0.15))), Color(0.95, 1.0, 0.45))
	# Kelp floor: rocks + sponges.
	for i in 30:
		var a2 := _layout.randf() * TAU
		var r2 := sqrt(_layout.randf())
		var kx := KELP.x + cos(a2) * r2 * KELP_R.x
		var kz := KELP.y + sin(a2) * r2 * KELP_R.y
		if Vector2(kx, kz).distance_to(SLOOP) < 8.0:
			continue
		_add_rock(Vector3(kx, height_at(kx, kz) - 0.4, kz), _layout.randf_range(0.8, 2.2), _layout.randi() % 6, Color(0.45, 0.45, 0.4))
	for v in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = ReefFlora.get_mesh("kelp", v)
		var mine: Array = []
		for i in list.size():
			if i % 2 == v:
				mine.append(list[i])
		mm.instance_count = mine.size()
		for i in mine.size():
			var e: Array = mine[i]
			mm.set_instance_transform(i, e[0])
			mm.set_instance_color(i, e[1])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Kelp%d" % v
		mmi.multimesh = mm
		mmi.material_override = Shaders.kelp()
		add_child(mmi)


func _flush_placements() -> void:
	var sway_of := {"anemone": [0.28, 1.6], "soft": [0.06, 1.0], "fan": [0.03, 0.9], "grass": [0.22, 1.3], "glow": [0.1, 1.2]}
	var glow_of := {"glow": 1.6, "seeds": 2.5}
	for key in _placements:
		var parts := str(key).split(":")
		var type := parts[0]
		var variant := int(parts[1])
		var list: Array = _placements[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = ReefFlora.get_mesh(type, variant)
		mm.instance_count = list.size()
		for i in list.size():
			var e: Array = list[i]
			mm.set_instance_transform(i, e[0])
			mm.set_instance_color(i, e[1])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Flora_" + str(key).replace(":", "_")
		mmi.multimesh = mm
		var sw: Array = sway_of.get(type, [0.0, 1.0])
		var double_sided := type == "grass" or type == "fan"
		mmi.material_override = Shaders.reef(Color.WHITE, 0.75, 0.5, float(sw[0]), float(sw[1]), 0.0, float(glow_of.get(type, 0.0)), not double_sided)
		var small := type == "grass" or type == "starfish" or type == "shell" or type == "urchin" or type == "seeds"
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if small else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = 70.0 if small else 105.0
		mmi.visibility_range_end_margin = 8.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
	_placements.clear()


func _build_vents_and_glow() -> void:
	var bm := SphereMesh.new()
	bm.radius = 0.04
	bm.height = 0.08
	bm.radial_segments = 6
	bm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.1
	bm.material = mat
	var made := 0
	var tries := 0
	while made < 8 and tries < 600:
		tries += 1
		var x := _layout.randf_range(-80.0, 80.0)
		var z := _layout.randf_range(-80.0, 80.0)
		var sf := surface_at(x, z)
		if sf != Surf.TOP and sf != Surf.CHANNEL and sf != Surf.PIT_S:
			continue
		var vent := CPUParticles3D.new()
		vent.amount = 26
		vent.lifetime = 10.0
		vent.local_coords = false
		vent.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		vent.emission_sphere_radius = 0.15
		vent.direction = Vector3.UP
		vent.spread = 8.0
		vent.initial_velocity_min = 0.8
		vent.initial_velocity_max = 1.4
		vent.gravity = Vector3(0, 0.35, 0)
		vent.scale_amount_min = 0.5
		vent.scale_amount_max = 1.8
		vent.mesh = bm
		vent.position = Vector3(x, height_at(x, z) + 0.1, z)
		add_child(vent)
		made += 1
	# Glowing plankton drifting in the sinkholes.
	var pm := SphereMesh.new()
	pm.radius = 0.025
	pm.height = 0.05
	pm.radial_segments = 4
	pm.rings = 2
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.4, 1.0, 0.9)
	pmat.emission_enabled = true
	pmat.emission = Color(0.3, 1.0, 0.85)
	pmat.emission_energy_multiplier = 3.0
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.material = pmat
	var cells_seen: Dictionary = {}
	for ci in _cells:
		var c: Dictionary = _cells[ci]
		var cp: Vector2 = c["center"]
		if int(c["kind"]) != Cell.PIT or absf(cp.x) > 90.0 or absf(cp.y) > 90.0 or _kelp_w(cp.x, cp.y) > 0.3 or cp.x < CLIFF_X + 8.0:
			continue
		if cells_seen.has(cp):
			continue
		cells_seen[cp] = true
		var floor_y := height_at(cp.x, cp.y)
		_pits.append(Vector3(cp.x, floor_y, cp.y))
		var glow := CPUParticles3D.new()
		glow.amount = 60
		glow.lifetime = 12.0
		glow.preprocess = 6.0
		glow.local_coords = false
		glow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		glow.emission_box_extents = Vector3(6, 4, 6)
		glow.direction = Vector3.UP
		glow.spread = 180.0
		glow.initial_velocity_min = 0.05
		glow.initial_velocity_max = 0.2
		glow.gravity = Vector3(0, 0.02, 0)
		glow.mesh = pm
		glow.position = Vector3(cp.x, floor_y + 4.0, cp.y)
		add_child(glow)
		var light := OmniLight3D.new()
		light.light_color = Color(0.3, 0.9, 1.0)
		light.light_energy = 0.8
		light.omni_range = 9.0
		light.shadow_enabled = false
		light.position = Vector3(cp.x, floor_y + 2.0, cp.y)
		add_child(light)


func _build_life() -> void:
	_ambient = AmbientLife.new()
	_ambient.name = "AmbientLife"
	add_child(_ambient)
	_ambient.add_ray(Vector3(5.0, -10.0, -40.0), 28.0, 2.2, 0.0)
	_ambient.add_ray(Vector3(BELL_XZ.x - 10.0, -14.0, BELL_XZ.y + 18.0), 30.0, -2.0, 2.0)
	_ambient.add_ray(Vector3(40.0, -12.0, 20.0), 24.0, 1.8, 4.0)
	_ambient.add_turtle(Vector3(-10.0, -15.0, -20.0), 22.0, 1.2, 0.0)
	_ambient.add_turtle(Vector3(KELP.x, -16.0, KELP.y * 0.8), 18.0, -1.0, 3.0)   # over the kelp forest
	for i in 16:
		var jx := _layout.randf_range(CLIFF_X - 28.0, CLIFF_X - 4.0)
		var jz := _layout.randf_range(-70.0, 70.0)
		var jy := _layout.randf_range(-50.0, -18.0)
		var tint: Color = [Color(0.9, 0.4, 1.0), Color(0.35, 0.75, 1.0), Color(1.0, 0.5, 0.7)][i % 3]
		_ambient.add_jelly(Vector3(jx, jy, jz), tint, _layout.randf() * TAU)
	for i in 34:
		var cx := _layout.randf_range(-80.0, 80.0)
		var cz := _layout.randf_range(-80.0, 80.0)
		var cs := surface_at(cx, cz)
		if cs == Surf.CHANNEL or cs == Surf.SAND or cs == Surf.CLEARING_S:
			_ambient.add_crab(Vector3(cx, height_at(cx, cz), cz), self)

	var palettes := [
		[Color(1.0, 0.85, 0.15), Color(1.0, 0.75, 0.1)], [Color(0.25, 0.55, 1.0), Color(0.15, 0.4, 0.95)],
		[Color(0.85, 0.88, 0.92)], [Color(0.95, 0.55, 0.2), Color(0.95, 0.95, 0.9)], [Color(0.4, 0.95, 0.75)],
		[Color(1.0, 0.4, 0.6), Color(1.0, 0.85, 0.9)], [Color(0.55, 0.45, 1.0)], [Color(0.2, 0.9, 1.0), Color(1.0, 1.0, 0.3)],
	]
	var schools := 0
	var tries := 0
	while schools < 48 and tries < 900:
		tries += 1
		var x := _layout.randf_range(-85.0, 85.0)
		var z := _layout.randf_range(-85.0, 85.0)
		if x < CLIFF_X - 10.0:
			continue
		var fs := FishSchool.new()
		fs.path_radius = Vector2(_layout.randf_range(8.0, 18.0), _layout.randf_range(8.0, 18.0))
		fs.path_speed = _layout.randf_range(0.07, 0.14) * (1.0 if _layout.randf() < 0.5 else -1.0)
		fs.colors = palettes[schools % palettes.size()]
		fs.variant = 1 if schools % 5 == 3 else 0
		var small := schools % 3 == 0
		fs.fish_scale = _layout.randf_range(0.5, 0.7) if small else _layout.randf_range(0.8, 1.2)
		fs.spread = 1.6 if small else 2.4
		if small:
			fs.path_radius *= 0.6
			fs.path_speed *= 1.6
		add_child(fs)
		var n := _layout.randi_range(40, 70) if small else _layout.randi_range(20, 34)
		fs.setup(world, n, Vector3(x, height_at(x, z) + _layout.randf_range(2.5, 4.5) if small else height_at(x, z) + _layout.randf_range(5.0, 9.0), z), 100 + schools)
		schools += 1
	# Residents around coral heads + big lazy groupers.
	var sets := [
		[0, 240, 0.8, [Color(1.0, 0.5, 0.2), Color(0.3, 0.8, 1.0), Color(1.0, 0.9, 0.3), Color(0.9, 0.35, 0.7), Color(0.4, 1.0, 0.6)], 1.0],
		[1, 110, 1.2, [Color(1.0, 0.85, 0.3), Color(0.95, 0.95, 0.95), Color(0.3, 0.4, 0.9)], 1.2],
		[0, 40, 2.6, [Color(0.45, 0.38, 0.3), Color(0.35, 0.4, 0.35), Color(0.6, 0.45, 0.35)], 3.5],
	]
	for si in sets.size():
		var sd: Array = sets[si]
		var res := FishSchool.new()
		res.resident = true
		res.variant = int(sd[0])
		res.colors = sd[3]
		res.fish_scale = float(sd[2])
		res.resident_radius = float(sd[4])
		add_child(res)
		var n := int(sd[1])
		res.setup(world, n, Vector3(0, -20, 0), 40 + si)
		var homes: Array = []
		for i in n:
			var spot: Vector3 = _coral_spots[_layout.randi() % _coral_spots.size()] if not _coral_spots.is_empty() else Vector3(0, -20, 0)
			homes.append(spot + Vector3(_layout.randf_range(-0.8, 0.8), _layout.randf_range(0.0, 1.0) + (1.5 if si == 2 else 0.0), _layout.randf_range(-0.8, 0.8)))
		res.set_homes(homes)


func _build_bounds() -> void:
	var b := Geo.static_body(self, "Bounds")
	for s in [-1.0, 1.0]:
		var wall_x := BoxShape3D.new()
		wall_x.size = Vector3(2.0, 140.0, SIZE)
		Geo.add_shape(b, wall_x, Vector3(float(s) * 108.0, -40.0, 0))
		var wall_z := BoxShape3D.new()
		wall_z.size = Vector3(SIZE, 140.0, 2.0)
		Geo.add_shape(b, wall_z, Vector3(0, -40.0, float(s) * 108.0))


# ------------------------------------------------------------------ zones

func zone_at(p: Vector3) -> String:
	var xz := Vector2(p.x, p.z)
	if xz.distance_to(BELL_XZ) < 16.0:
		return "The Landing"
	if xz.distance_to(SLOOP) < 14.0:
		return "The Sunken Sloop"
	if xz.distance_to(ARCH) < 15.0:
		return "The Great Arch"
	if p.x < CLIFF_X + 5.0:
		return "The Drop-off"
	if _kelp_w(p.x, p.z) > 0.5:
		return "Kelp Forest"
	if surface_at(p.x, p.z) == Surf.PIT_S:
		return "The Sinkholes"
	return "Coral Maze"


func dev_zones() -> Dictionary:
	var z := {
		"The Landing": Vector3(BELL_XZ.x, LANDING_Y + 2.0, BELL_XZ.y - 6.0),
		"Coral Maze": Vector3(12.0, height_at(12.0, -30.0) + 6.0, -30.0),
		"Kelp Forest": Vector3(KELP.x, height_at(KELP.x, KELP.y) + 3.0, KELP.y),
		"The Sunken Sloop": Vector3(SLOOP.x + 6.0, height_at(SLOOP.x + 6.0, SLOOP.y) + 3.0, SLOOP.y),
		"The Drop-off": Vector3(CLIFF_X + 3.0, height_at(CLIFF_X + 3.0, 0.0) + 3.0, 0.0),
		"The Great Arch": Vector3(ARCH.x, height_at(ARCH.x, ARCH.y + 9.0) + 4.0, ARCH.y + 9.0),
	}
	if not _pits.is_empty():
		var pt: Vector3 = _pits[0]
		z["The Sinkholes"] = pt + Vector3(0, 3.0, 0)
	if not _shelters.is_empty():
		var sh: Vector3 = _shelters[0]
		z["Shelter (cave)"] = sh + Vector3(0, 1.0, 0)
	if not _eels.is_empty():
		var e := _eels[0] as Eel
		z["Eel den"] = e.den_mouth + e.den_dir * 7.0
	for i in shark_homes.size():
		var hm: Vector3 = shark_homes[i]
		z["Shark territory %d" % (i + 1)] = Vector3(hm.x, height_at(hm.x, hm.z) + 9.0, hm.z)
	return z


# ------------------------------------------------------------------ dives / scrap / monsters

func get_threat(p: Player) -> float:
	var t := super.get_threat(p)
	for e in _eels:
		t = maxf(t, (e as Eel).threat_to(p))
	return t


func static_creatures() -> Array:
	return _eels


func start_dive() -> void:
	_shark_timer = Balance.SHARK_SPAWN_DELAY_FIRST if GameState.dives_done == 0 else Balance.SHARK_SPAWN_DELAY
	_sharks_spawned = 0


func end_dive() -> void:
	super.end_dive()
	_shark_timer = -1.0


func _process(delta: float) -> void:
	if _shark_timer > 0.0 and Dev.monsters:
		_shark_timer -= delta
		if _shark_timer <= 0.0:
			# Sharks arrive one at a time, each into its own territory.
			if _sharks_spawned < shark_homes.size():
				spawn_territory_shark(_sharks_spawned)
				_sharks_spawned += 1
			if _sharks_spawned < shark_homes.size():
				_shark_timer = Balance.SHARK_SPAWN_STAGGER


## A shark for territory `i`, appearing on the side of its patch furthest from the diver.
func spawn_territory_shark(i: int) -> Shark:
	var home: Vector3 = shark_homes[i]
	var pp := world.player.global_position
	var away := Vector2(home.x - pp.x, home.z - pp.z)
	if away.length() < 0.1:
		away = Vector2(1, 0)
	var spot := Vector2(home.x, home.z) + away.normalized() * Balance.SHARK_TERRITORY_R * 0.6
	spot = spot.clamp(Vector2(-86, -86), Vector2(86, 86))
	var pos := Vector3(spot.x, height_at(spot.x, spot.y) + 7.0, spot.y)
	pos.y = minf(pos.y, -4.0)
	var s := Shark.new()
	creatures_root.add_child(s)
	s.build(world, self, pos, home, Balance.SHARK_TERRITORY_R)
	s.name = "Shark%d" % (i + 1)
	return s


func spawn_shark(near_player: bool) -> Shark:
	var pos := Vector3.ZERO
	var pp := world.player.global_position
	if near_player:
		var fwd := -world.player.camera.global_transform.basis.z
		fwd.y = 0.0
		pos = pp + fwd.normalized() * 18.0 + Vector3(0, 2.0, 0)
	else:
		for attempt in 30:
			var x := rng.randf_range(-85.0, 85.0)
			var z := rng.randf_range(-85.0, 85.0)
			if Vector2(x, z).distance_to(Vector2(pp.x, pp.z)) > 50.0 and x > CLIFF_X:
				pos = Vector3(x, height_at(x, z) + 7.0, z)
				break
	pos.y = minf(maxf(pos.y, height_at(pos.x, pos.z) + 3.0), -4.0)
	var s := Shark.new()
	creatures_root.add_child(s)
	s.build(world, self, pos)
	return s


func reroll_scrap() -> void:
	clear_items()
	rng.seed = GameState.rng.randi()
	var count := rng.randi_range(Balance.REEF_SCRAP_MIN, Balance.REEF_SCRAP_MAX)
	count = roundi(Balance.crew_scale(float(count), Balance.COOP_SCRAP_PER_EXTRA, GameState.crew_size()))
	for i in count:
		var roll := rng.randf()
		var pool := "reef"
		var want: Array = [Surf.TOP, Surf.CHANNEL, Surf.WALL_S]
		if roll < 0.15:
			want = [Surf.PIT_S]
		elif roll < 0.3:
			want = [Surf.KELP_S]
		elif roll < 0.45:
			pool = "wreck"
			want = []
		elif roll < 0.6:
			pool = "wreck"
			want = [Surf.CLIFF_S]
		var pos := Vector3.ZERO
		if want.is_empty():
			var a := rng.randf() * TAU
			var r := rng.randf_range(3.0, 9.0)
			pos = Vector3(SLOOP.x + cos(a) * r, 0, SLOOP.y + sin(a) * r)
		elif roll >= 0.6 and roll < 0.64 and not _shelters.is_empty():
			pos = _shelters[rng.randi() % _shelters.size()]
		else:
			for attempt in 60:
				var x := rng.randf_range(-88.0, 88.0)
				var z := rng.randf_range(-88.0, 88.0)
				if want.has(surface_at(x, z)) and not _near_rock(x, z, 0.8) and Vector2(x, z).distance_to(BELL_XZ) > 14.0:
					if want.has(Surf.CLIFF_S) and (height_at(x, z) < -60.0 or x < CLIFF_X - 22.0):
						continue
					pos = Vector3(x, 0, z)
					break
		if pos == Vector3.ZERO:
			pos = Vector3(BELL_XZ.x + rng.randf_range(-20, 20), 0, BELL_XZ.y - 20.0)
		pos.y = height_at(pos.x, pos.z) + 0.8
		var it := ItemDB.create_item(ItemDB.pick_from_pool(pool, rng), rng)
		it.position = pos
		it.rotation = Vector3(0, rng.randf() * TAU, 0)
		items_root.add_child(it)
