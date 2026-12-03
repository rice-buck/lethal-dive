class_name ReefSite
extends Location
## The Coral Reef — starter dive site, designed around named areas:
##   The Landing      sandy plateau where the bell sets down (safe-ish, seagrass, rays overhead)
##   Coral Gardens    north: raised, colourful, dense coral, fish schools, rock shelters
##   The Spine        east: a rock ridge with narrow tunnels through it (shark can't follow)
##   Kelp Forest      south: tall swaying kelp, darker, rock shelters
##   The Sunken Sloop south-west: a small wreck, richer scrap
##   The Drop-off     west: the reef falls into the dark blue; richest scrap on the ledge, jellyfish
##   The Great Arch   north-east landmark
## Layout is fixed; scrap re-rolls every dive; the shark arrives some time into each dive.

const SIZE := 240.0
const CELL := 1.5
const LANDING_Y := -24.0
const BELL_XZ := Vector2(0.0, 12.9)
const TUNNEL_W := 1.4
const TUNNEL_H := 2.2
const GARDENS := Vector2(5.0, -42.0)
const KELP := Vector2(-6.0, 70.0)
const SLOOP := Vector2(-30.0, 48.0)
const ARCH := Vector2(30.0, -64.0)
const CLIFF_X := -52.0

const CORAL_COLORS := [
	Color(1.0, 0.45, 0.55), Color(1.0, 0.58, 0.3), Color(0.7, 0.45, 0.95), Color(0.35, 0.85, 0.8),
	Color(0.98, 0.85, 0.42), Color(0.92, 0.32, 0.38), Color(0.45, 0.7, 1.0), Color(1.0, 0.7, 0.82),
]

var noise := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var _layout := RandomNumberGenerator.new()
var _tunnels: Array = []       # Dictionary {z, x0, x1, floor}
var _caves: Array = []         # Vector3 interior floor centers
var _rocks: Array = []         # [Vector3, float radius]
var _coral_spots: Array = []   # Vector3, homes for resident fish
var _placements: Dictionary = {}   # "type:variant" -> Array of [Transform3D, Color]
var _coral_body: StaticBody3D
var _shark_timer := -1.0
var _ambient: AmbientLife


func _init() -> void:
	location_id = "reef"
	display_name = "Coral Reef"
	subtitle = "Shallow  •  Low danger  •  Sharks"
	is_dive_site = true
	scrap_pool = "reef"
	fog_density = 0.022
	fog_color_shallow = Color(0.1, 0.5, 0.6)
	fog_color_deep = Color(0.02, 0.14, 0.26)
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
	noise.seed = 4127
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	detail.seed = 991
	detail.frequency = 0.09
	_layout.seed = 99
	_plan_tunnels()
	_build_terrain()
	_build_tunnels()
	_build_caves()
	_build_arch()
	_build_sloop()
	_build_rocks()
	_coral_body = Geo.static_body(self, "CoralCollision")
	_scatter_flora()
	_flush_placements()
	_build_kelp()
	_build_vents()
	_build_life()
	_build_bounds()


func get_bell_landing_y() -> float:
	return LANDING_Y + 0.2


func dev_seafloor_point() -> Vector3:
	return Vector3(BELL_XZ.x, LANDING_Y + 1.0, BELL_XZ.y - 5.0)


# ------------------------------------------------------------------ terrain shape

func _bump(x: float, z: float, c: Vector2, r: float) -> float:
	var d := Vector2(x, z).distance_to(c) / r
	return exp(-d * d)


func _ridge_x(z: float) -> float:
	return 54.0 + sin(z * 0.035) * 7.0


func _ridge(x: float, z: float) -> float:
	var rx := x - _ridge_x(z)
	var along := 1.0 - smoothstep(60.0, 86.0, absf(z - 5.0))
	var crag := (1.0 - absf(noise.get_noise_2d(x * 2.5, z * 2.5))) * 4.0 - 1.5
	return exp(-(rx * rx) / (2.0 * 6.0 * 6.0)) * along * (11.0 + crag)


func _base_height(x: float, z: float) -> float:
	var h := -24.5 + noise.get_noise_2d(x, z) * 3.0 + detail.get_noise_2d(x, z) * 0.45
	h += 6.5 * _bump(x, z, GARDENS, 34.0)
	h -= 4.0 * _bump(x, z, KELP, 32.0)
	var cliff := 1.0 - smoothstep(CLIFF_X - 14.0, CLIFF_X, x)
	h = lerpf(h, -84.0 + noise.get_noise_2d(x * 2.0, z * 2.0) * 6.0, cliff)
	var rim := maxf(maxf(absf(z), x) - 92.0, 0.0)
	h += rim * 0.9
	var d := Vector2(x, z).distance_to(BELL_XZ)
	if d < 13.0:
		h = lerpf(LANDING_Y, h, clampf((d - 7.0) / 6.0, 0.0, 1.0))
	return h


func height_at(x: float, z: float) -> float:
	var h := _base_height(x, z) + _ridge(x, z)
	for t in _tunnels:
		var td: Dictionary = t
		var dz := absf(z - float(td["z"]))
		var x0 := float(td["x0"])
		var x1 := float(td["x1"])
		var fl := float(td["floor"])
		if dz < 2.3 and x > x0 and x < x1:
			h = minf(h, fl)
		elif dz < 4.5:
			# Sloped approach so both mouths are open and easy to swim into.
			var out := maxf(x0 - x, x - x1)
			if out >= 0.0 and out < 8.0:
				var ramp := fl + out * 0.45 + maxf(dz - 2.3, 0.0) * 0.8
				h = minf(h, ramp)
	return h


func _plan_tunnels() -> void:
	for zt in [-38.0, -8.0, 22.0, 48.0]:
		var z: float = zt
		var cx := _ridge_x(z)
		var x0 := cx - 13.0
		var x1 := cx + 13.0
		var fl := minf(minf(_base_height(x0, z), _base_height(x1, z)), _base_height(cx, z)) - 0.3
		_tunnels.append({"z": z, "x0": x0, "x1": x1, "floor": fl, "cx": cx})


func _build_terrain() -> void:
	var n := int(SIZE / CELL)
	var stride := n + 1
	var half := SIZE * 0.5
	var heights := PackedFloat32Array()
	heights.resize(stride * stride)
	for iz in stride:
		for ix in stride:
			heights[iz * stride + ix] = height_at(-half + ix * CELL, -half + iz * CELL)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in stride:
		for ix in stride:
			var x := -half + ix * CELL
			var z := -half + iz * CELL
			var h := heights[iz * stride + ix]
			var hl := heights[iz * stride + maxi(ix - 1, 0)]
			var hr := heights[iz * stride + mini(ix + 1, n)]
			var hd := heights[maxi(iz - 1, 0) * stride + ix]
			var hu := heights[mini(iz + 1, n) * stride + ix]
			var nrm := Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			st.set_normal(nrm)
			st.set_color(_floor_color(x, z, h, nrm))
			st.add_vertex(Vector3(x, h, z))
	for iz in n:
		for ix in n:
			var i00 := iz * stride + ix
			var i10 := i00 + 1
			var i01 := i00 + stride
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
	mi.material_override = Shaders.reef(Color.WHITE, 1.0, 0.55, 0.0, 1.0, 0.2, 0.0, false)
	add_child(mi)
	var body := Geo.static_body(self, "Seafloor")
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	Geo.add_shape(body, shape, Vector3.ZERO)


func _floor_color(x: float, z: float, h: float, nrm: Vector3) -> Color:
	var sand := Color(0.7, 0.64, 0.5)
	var n := detail.get_noise_2d(x * 0.35, z * 0.35)
	var g := _bump(x, z, GARDENS, 40.0)
	var k := _bump(x, z, KELP, 36.0)
	var c := sand.lerp(Color(0.88, 0.74, 0.66), g * 0.6)
	c = c.lerp(Color(0.5, 0.47, 0.36), k * 0.7)
	if n > 0.3:
		c = c.lerp(Color(0.38, 0.52, 0.3), clampf((n - 0.3) * 2.5, 0.0, 0.55))
	elif n < -0.4:
		c = c.lerp(Color(0.6, 0.58, 0.55), 0.45)
	var steep := clampf((1.0 - nrm.y) * 2.5, 0.0, 1.0)
	c = c.lerp(Color(0.46, 0.42, 0.38), steep)
	var abyss := 1.0 - smoothstep(CLIFF_X - 10.0, CLIFF_X + 2.0, x)
	c = c.lerp(Color(0.25, 0.3, 0.34), abyss * 0.8)
	return c.darkened(clampf((-h - 22.0) / 50.0, 0.0, 0.5))


# ------------------------------------------------------------------ structures

func _rock_mat() -> ShaderMaterial:
	return Shaders.reef(Color(0.52, 0.48, 0.44), 0.95, 0.6)


func _build_tunnels() -> void:
	var rock_mat := _rock_mat()
	for i in _tunnels.size():
		var t: Dictionary = _tunnels[i]
		var z: float = t["z"]
		var x0: float = t["x0"]
		var x1: float = t["x1"]
		var fl: float = t["floor"]
		var cx := (x0 + x1) * 0.5
		var length := x1 - x0
		var b := Geo.static_body(self, "Tunnel%d" % i, Vector3(cx, fl, z))
		var visual := MeshKit.new()
		var wall_h := TUNNEL_H + 1.6
		for s in [-1.0, 1.0]:
			var sz := Vector3(length, wall_h, 1.8)
			var pos := Vector3(0, wall_h * 0.5 - 1.0, float(s) * (TUNNEL_W * 0.5 + 0.9))
			var sh := BoxShape3D.new()
			sh.size = sz
			Geo.add_shape(b, sh, pos)
			visual.box(sz, Transform3D(Basis(), pos), Color(0.85, 0.82, 0.78))
		# Roof segments wherever the ridge rises above the tunnel.
		var seg := 2.0
		var xx := -length * 0.5
		while xx < length * 0.5:
			var wx := cx + xx + seg * 0.5
			var surface := _base_height(wx, z) + _ridge(wx, z) + 0.4
			var bottom := fl + TUNNEL_H
			if surface - bottom > 0.3:
				var rh := surface - bottom
				var rsz := Vector3(seg + 0.1, rh, 5.4)
				var rpos := Vector3(xx + seg * 0.5, TUNNEL_H + rh * 0.5, 0)
				var rs := BoxShape3D.new()
				rs.size = rsz
				Geo.add_shape(b, rs, rpos)
				visual.box(rsz, Transform3D(Basis(), rpos), Color(0.8, 0.77, 0.72))
			xx += seg
		# Boulders framing both mouths.
		for s in [-1.0, 1.0]:
			visual.rock(1.6, Transform3D(Basis(), Vector3(float(s) * length * 0.5, 1.6, 2.2)), Color(0.9, 0.86, 0.8), 30 + i * 7, 4, 8, 0.3)
			visual.rock(1.4, Transform3D(Basis(), Vector3(float(s) * length * 0.5, 1.8, -2.3)), Color(0.88, 0.85, 0.8), 31 + i * 7, 4, 8, 0.3)
		var mi := MeshInstance3D.new()
		mi.mesh = visual.commit()
		mi.material_override = rock_mat
		b.add_child(mi)
		# Faint bioluminescent glow so tunnels read as "safe" and are findable.
		var glow := OmniLight3D.new()
		glow.light_color = Color(0.3, 1.0, 0.85)
		glow.light_energy = 0.7
		glow.omni_range = 7.0
		glow.position = Vector3(0, 1.3, 0)
		glow.shadow_enabled = false
		b.add_child(glow)
		for g in 6:
			var gx := lerpf(-length * 0.4, length * 0.4, float(g) / 5.0)
			var gz := (TUNNEL_W * 0.5 - 0.1) * (1.0 if g % 2 == 0 else -1.0)
			_place("anemone", g % 3, Transform3D(Basis().scaled(Vector3.ONE * 0.6), Vector3(cx + gx, fl, z + gz)), Color(0.35, 1.0, 0.85))


func _build_caves() -> void:
	# Small rock shelters: 1.4 m doorway, room for a diver, not for a shark.
	var spots := [Vector2(-18, -30), Vector2(24, -26), Vector2(-24, 62), Vector2(12, 84), Vector2(-14, -58)]
	var rock_mat := _rock_mat()
	for i in spots.size():
		var sp: Vector2 = spots[i]
		var h := height_at(sp.x, sp.y)
		var yaw := _layout.randf() * 360.0
		var b := Geo.static_body(self, "Shelter%d" % i, Vector3(sp.x, h, sp.y), Vector3(0, yaw, 0))
		var k := MeshKit.new()
		var inner := 2.2
		var wt := 0.8
		var hh := TUNNEL_H + 0.2
		var parts := [
			[Vector3(inner + 2.0 * wt, hh + 1.0, wt), Vector3(0, hh * 0.5 - 0.5, inner * 0.5 + wt * 0.5)],
			[Vector3(wt, hh + 1.0, inner), Vector3(inner * 0.5 + wt * 0.5, hh * 0.5 - 0.5, 0)],
			[Vector3(wt, hh + 1.0, inner), Vector3(-inner * 0.5 - wt * 0.5, hh * 0.5 - 0.5, 0)],
			[Vector3((inner - TUNNEL_W) * 0.5 + wt, hh + 1.0, wt), Vector3(TUNNEL_W * 0.5 + ((inner - TUNNEL_W) * 0.5 + wt) * 0.5, hh * 0.5 - 0.5, -inner * 0.5 - wt * 0.5)],
			[Vector3((inner - TUNNEL_W) * 0.5 + wt, hh + 1.0, wt), Vector3(-TUNNEL_W * 0.5 - ((inner - TUNNEL_W) * 0.5 + wt) * 0.5, hh * 0.5 - 0.5, -inner * 0.5 - wt * 0.5)],
			[Vector3(inner + 2.0 * wt + 0.4, 1.0, inner + 2.0 * wt + 0.4), Vector3(0, hh + 0.5, 0)],
		]
		for part in parts:
			var sz: Vector3 = part[0]
			var pos: Vector3 = part[1]
			var sh := BoxShape3D.new()
			sh.size = sz
			Geo.add_shape(b, sh, pos)
			k.box(sz, Transform3D(Basis(), pos), Color(0.82, 0.78, 0.74))
		k.rock(1.9, Transform3D(Basis(), Vector3(0.3, hh + 1.1, 0.4)), Color(0.9, 0.86, 0.82), 60 + i, 4, 8, 0.32)
		k.rock(1.2, Transform3D(Basis(), Vector3(1.6, 0.7, 1.2)), Color(0.85, 0.82, 0.78), 70 + i, 4, 7, 0.3)
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit()
		mi.material_override = rock_mat
		b.add_child(mi)
		_caves.append(b.to_global(Vector3(0, 0, 0)))
		_coral_spots.append(b.to_global(Vector3(0, hh + 1.5, 0)))


func _build_arch() -> void:
	var h := height_at(ARCH.x, ARCH.y)
	var b := Geo.static_body(self, "GreatArch", Vector3(ARCH.x, h, ARCH.y), Vector3(0, 25, 0))
	var k := MeshKit.new()
	for s in [-1.0, 1.0]:
		var px := float(s) * 5.5
		for lvl in 4:
			k.rock(2.6 - lvl * 0.25, Transform3D(Basis(), Vector3(px + sin(lvl * 1.7) * 0.4, 1.5 + lvl * 3.0, cos(lvl * 2.1) * 0.4)), Color(0.9, 0.86, 0.8), 500 + lvl + int(s * 10.0), 5, 9, 0.28)
		var cyl := CylinderShape3D.new()
		cyl.radius = 2.2
		cyl.height = 13.0
		Geo.add_shape(b, cyl, Vector3(px, 5.5, 0))
	k.rock(1.0, Transform3D(Basis().scaled(Vector3(8.5, 2.0, 2.8)), Vector3(0, 12.5, 0)), Color(0.88, 0.84, 0.78), 777, 5, 10, 0.25)
	var lintel := BoxShape3D.new()
	lintel.size = Vector3(15.0, 3.0, 4.0)
	Geo.add_shape(b, lintel, Vector3(0, 12.5, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = _rock_mat()
	b.add_child(mi)
	for i in 10:
		var sp := b.to_global(Vector3(_layout.randf_range(-7, 7), 13.6, _layout.randf_range(-1.5, 1.5)))
		_place("soft" if i % 2 == 0 else "fan", i % 2, Transform3D(Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * _layout.randf_range(0.8, 1.3)), sp), _coral_color())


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
			# rotten deck planks
			var p0: Vector3 = prev[0]
			var p1: Vector3 = ring[0]
			if _layout.randf() > 0.25:
				k.quad(Vector3(-p0.x, 0.55, p0.z), Vector3(p0.x, 0.55, p0.z), Vector3(p1.x, 0.55, p1.z), Vector3(-p1.x, 0.55, p1.z), Vector3.UP, Color(0.36, 0.28, 0.2))
		prev = ring
	# Broken mast, boom and a torn sail.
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
	for i in 8:
		_place("tubes" if i % 3 == 0 else "anemone", i % 3, Transform3D(Basis().scaled(Vector3.ONE * 0.7), root.to_global(Vector3(_layout.randf_range(-1.2, 1.2), 0.6, _layout.randf_range(-3.5, 3.5)))), _coral_color())


func _build_rocks() -> void:
	var mat := _rock_mat()
	var shapes: Dictionary = {}
	var count := 0
	var tries := 0
	while count < 75 and tries < 600:
		tries += 1
		var x := _layout.randf_range(-95.0, 95.0)
		var z := _layout.randf_range(-95.0, 95.0)
		if Vector2(x, z).distance_to(BELL_XZ) < 16.0 or _near_structure(x, z, 7.0):
			continue
		var v := _layout.randi() % 6
		var s := _layout.randf_range(1.2, 3.8)
		if x < CLIFF_X + 4.0:
			s *= 1.4
		var h := height_at(x, z)
		var mesh := ReefFlora.get_mesh("rock", v)
		var body := Geo.static_body(self, "Rock%d" % count, Vector3(x, h - s * 0.25, z), Vector3(0, _layout.randf() * 360.0, 0))
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.scale = Vector3.ONE * s
		mi.material_override = mat
		body.add_child(mi)
		if not shapes.has(v):
			var cs := mesh.create_convex_shape()
			shapes[v] = cs.points
		var base_pts: PackedVector3Array = shapes[v]
		var pts := PackedVector3Array()
		for p in base_pts:
			pts.append(p * s)
		var sh := ConvexPolygonShape3D.new()
		sh.points = pts
		Geo.add_shape(body, sh, Vector3.ZERO)
		_rocks.append([Vector3(x, h, z), s])
		count += 1
		if _layout.randf() < 0.5:
			_coral_spots.append(Vector3(x, h + s * 0.8, z))


func _near_structure(x: float, z: float, r: float) -> bool:
	for t in _tunnels:
		var td: Dictionary = t
		if absf(z - float(td["z"])) < r and x > float(td["x0"]) - r and x < float(td["x1"]) + r:
			return true
	for c in _caves:
		var cp: Vector3 = c
		if Vector2(cp.x, cp.z).distance_to(Vector2(x, z)) < r:
			return true
	if Vector2(x, z).distance_to(SLOOP) < r + 5.0 or Vector2(x, z).distance_to(ARCH) < r + 7.0:
		return true
	return false


func _in_rock(x: float, z: float, margin: float) -> bool:
	for rk in _rocks:
		var c: Vector3 = rk[0]
		var r: float = rk[1]
		if Vector2(c.x, c.z).distance_to(Vector2(x, z)) < r + margin:
			return true
	return false


# ------------------------------------------------------------------ flora

func _coral_color() -> Color:
	return CORAL_COLORS[_layout.randi() % CORAL_COLORS.size()]


func _place(type: String, variant: int, xf: Transform3D, color: Color) -> void:
	var key := "%s:%d" % [type, variant]
	if not _placements.has(key):
		_placements[key] = []
	(_placements[key] as Array).append([xf, color])


func _density(x: float, z: float) -> float:
	var d := _bump(x, z, GARDENS, 38.0) * 1.0
	d += 0.35 * _bump(x, z, Vector2(_ridge_x(z), z), 18.0)
	d += 0.15
	var ld := Vector2(x, z).distance_to(BELL_XZ)
	if ld < 9.0:
		d = 0.0
	elif ld < 22.0:
		d *= 0.35
	if _bump(x, z, KELP, 30.0) > 0.4:
		d *= 0.3
	if x < CLIFF_X - 2.0:
		d = 0.0
	return d


func _scatter_flora() -> void:
	var tries := 0
	var placed := 0
	while placed < 950 and tries < 9000:
		tries += 1
		var x := _layout.randf_range(-92.0, 92.0)
		var z := _layout.randf_range(-92.0, 92.0)
		if _layout.randf() > _density(x, z) or _near_structure(x, z, 2.5) or _in_rock(x, z, 0.3):
			continue
		var h := height_at(x, z)
		var c := _coral_color()
		var yaw := Basis(Vector3.UP, _layout.randf() * TAU)
		var roll := _layout.randf()
		var s := _layout.randf_range(0.7, 1.4)
		var pos := Vector3(x, h - 0.05, z)
		if roll < 0.22:
			_place("staghorn", _layout.randi() % 4, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
		elif roll < 0.36:
			var bs := s * _layout.randf_range(0.6, 1.1)
			_place("brain", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * bs), pos - Vector3(0, 0.15, 0)), c.lerp(Color(0.85, 0.75, 0.55), 0.5))
			var sph := SphereShape3D.new()
			sph.radius = 0.8 * bs
			Geo.add_shape(_coral_body, sph, pos + Vector3(0, 0.2 * bs, 0))
		elif roll < 0.46:
			_place("table", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
			var cyl := CylinderShape3D.new()
			cyl.radius = 1.0 * s
			cyl.height = 0.25 * s
			Geo.add_shape(_coral_body, cyl, pos + Vector3(0, 0.78 * s, 0))
		elif roll < 0.58:
			_place("tubes", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
		elif roll < 0.66:
			_place("sponge", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c.lerp(Color(0.9, 0.55, 0.3), 0.5))
			var sc := CylinderShape3D.new()
			sc.radius = 0.45 * s
			sc.height = 1.2 * s
			Geo.add_shape(_coral_body, sc, pos + Vector3(0, 0.6 * s, 0))
		elif roll < 0.76:
			_place("fan", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s * 1.4), pos), c)
		elif roll < 0.88:
			_place("anemone", _layout.randi() % 3, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c.lightened(0.15))
		else:
			_place("soft", _layout.randi() % 2, Transform3D(yaw.scaled(Vector3.ONE * s), pos), c)
		if _layout.randf() < 0.15:
			_coral_spots.append(pos + Vector3(0, 1.2, 0))
		placed += 1

	# Seagrass meadows on the sand.
	var grass_n := 0
	tries = 0
	while grass_n < 4500 and tries < 20000:
		tries += 1
		var gx := _layout.randf_range(-90.0, 90.0)
		var gz := _layout.randf_range(-90.0, 90.0)
		var meadow := detail.get_noise_2d(gx * 0.25, gz * 0.25)
		var near_landing := Vector2(gx, gz).distance_to(BELL_XZ)
		if meadow < 0.1 or near_landing < 7.0 or gx < CLIFF_X:
			continue
		var gh := height_at(gx, gz)
		var b := Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3(1.0, _layout.randf_range(0.5, 1.5), 1.0))
		_place("grass", 0, Transform3D(b, Vector3(gx, gh - 0.05, gz)), Color(0.4, 0.62, 0.3).lerp(Color(0.55, 0.65, 0.3), _layout.randf()))
		grass_n += 1

	# Little critters on the sand.
	for i in 140:
		var sx := _layout.randf_range(-80.0, 80.0)
		var sz := _layout.randf_range(-80.0, 80.0)
		if sx < CLIFF_X or _in_rock(sx, sz, 0.2):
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


func _flush_placements() -> void:
	var sway_of := {"anemone": [0.28, 1.6], "soft": [0.06, 1.0], "fan": [0.03, 0.9], "grass": [0.22, 1.3]}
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
		mmi.name = "Flora_" + type + "_" + str(variant)
		mmi.multimesh = mm
		var sw: Array = sway_of.get(type, [0.0, 1.0])
		var double_sided := type == "grass" or type == "fan"
		mmi.material_override = Shaders.reef(Color.WHITE, 0.75, 0.5, float(sw[0]), float(sw[1]), 0.0, 0.0, not double_sided)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if (type == "grass" or type == "starfish" or type == "shell") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mmi)
	_placements.clear()


func _build_kelp() -> void:
	var list: Array = []
	var tries := 0
	while list.size() < 300 and tries < 3000:
		tries += 1
		var a := _layout.randf() * TAU
		var r := sqrt(_layout.randf())
		var x := KELP.x + cos(a) * r * 38.0
		var z := KELP.y + sin(a) * r * 26.0
		if _in_rock(x, z, 0.5) or _near_structure(x, z, 2.0) or Vector2(x, z).distance_to(SLOOP) < 8.0:
			continue
		var s := _layout.randf_range(0.6, 1.3)
		var b := Basis(Vector3.UP, _layout.randf() * TAU).scaled(Vector3.ONE * s)
		list.append([Transform3D(b, Vector3(x, height_at(x, z) - 0.1, z)), Color(1, 1, 1).darkened(_layout.randf() * 0.25)])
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


func _build_vents() -> void:
	var spots := [Vector3(12, 0, -36), Vector3(-6, 0, -50), Vector3(_ridge_x(5.0) - 8.0, 0, 5.0), Vector3(-38, 0, 10)]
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
	for sp in spots:
		var p: Vector3 = sp
		var vent := CPUParticles3D.new()
		vent.amount = 26
		vent.lifetime = 9.0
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
		vent.position = Vector3(p.x, height_at(p.x, p.z) + 0.1, p.z)
		add_child(vent)


func _build_life() -> void:
	_ambient = AmbientLife.new()
	_ambient.name = "AmbientLife"
	add_child(_ambient)
	_ambient.add_ray(Vector3(GARDENS.x, -11.0, GARDENS.y), 26.0, 2.2, 0.0)
	_ambient.add_ray(Vector3(BELL_XZ.x - 10.0, -15.0, BELL_XZ.y + 20.0), 30.0, -2.0, 2.0)
	for i in 11:
		var jx := _layout.randf_range(CLIFF_X - 25.0, CLIFF_X - 6.0)
		var jz := _layout.randf_range(-60.0, 60.0)
		var jy := _layout.randf_range(-45.0, -18.0)
		var tint: Color = [Color(0.9, 0.4, 1.0), Color(0.35, 0.75, 1.0), Color(1.0, 0.5, 0.7)][i % 3]
		_ambient.add_jelly(Vector3(jx, jy, jz), tint, _layout.randf() * TAU)

	var schools := [
		[Vector3(GARDENS.x, -14.0, GARDENS.y), Vector2(20, 14), 0.1, [Color(1.0, 0.85, 0.15), Color(1.0, 0.75, 0.1)], 0, 28, 1.0],
		[Vector3(GARDENS.x - 15.0, -12.0, GARDENS.y + 8.0), Vector2(14, 18), -0.13, [Color(0.25, 0.55, 1.0), Color(0.15, 0.4, 0.95)], 0, 26, 0.9],
		[Vector3(BELL_XZ.x, -17.0, BELL_XZ.y), Vector2(16, 13), 0.09, [Color(0.85, 0.88, 0.92)], 0, 30, 1.1],
		[Vector3(KELP.x, -18.0, KELP.y), Vector2(18, 10), -0.08, [Color(0.95, 0.55, 0.2), Color(0.95, 0.95, 0.9)], 1, 20, 1.0],
		[Vector3(_ridge_x(-20.0) - 12.0, -16.0, -20.0), Vector2(10, 22), 0.11, [Color(0.4, 0.95, 0.75)], 0, 22, 0.9],
	]
	var seed_i := 10
	for sc in schools:
		var arr: Array = sc
		var fs := FishSchool.new()
		fs.path_radius = arr[1]
		fs.path_speed = arr[2]
		fs.colors = arr[3]
		fs.variant = arr[4]
		fs.fish_scale = arr[6]
		add_child(fs)
		fs.setup(world, int(arr[5]), arr[0], seed_i)
		seed_i += 1

	# Resident reef fish hovering around coral heads.
	for v in 2:
		var res := FishSchool.new()
		res.resident = true
		res.variant = v
		res.colors = [Color(1.0, 0.5, 0.2), Color(0.3, 0.8, 1.0), Color(1.0, 0.9, 0.3), Color(0.9, 0.35, 0.7), Color(0.4, 1.0, 0.6)] if v == 0 \
			else [Color(1.0, 0.85, 0.3), Color(0.95, 0.95, 0.95), Color(0.3, 0.4, 0.9)]
		res.fish_scale = 0.8 if v == 0 else 1.2
		add_child(res)
		var n := 90 if v == 0 else 40
		res.setup(world, n, Vector3(0, -20, 0), 40 + v)
		var homes: Array = []
		for i in n:
			if _coral_spots.is_empty():
				break
			var spot: Vector3 = _coral_spots[_layout.randi() % _coral_spots.size()]
			homes.append(spot + Vector3(_layout.randf_range(-0.8, 0.8), _layout.randf_range(0.0, 0.8), _layout.randf_range(-0.8, 0.8)))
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
	if xz.distance_to(SLOOP) < 15.0:
		return "The Sunken Sloop"
	if xz.distance_to(ARCH) < 15.0:
		return "The Great Arch"
	if p.x < CLIFF_X + 5.0:
		return "The Drop-off"
	if absf(p.x - _ridge_x(p.z)) < 17.0 and absf(p.z - 5.0) < 80.0:
		return "The Spine"
	if xz.distance_to(KELP) < 38.0:
		return "Kelp Forest"
	if xz.distance_to(GARDENS) < 44.0:
		return "Coral Gardens"
	return "Open Reef"


func dev_zones() -> Dictionary:
	var t: Dictionary = _tunnels[1]
	return {
		"The Landing": Vector3(BELL_XZ.x, LANDING_Y + 2.0, BELL_XZ.y - 6.0),
		"Coral Gardens": Vector3(GARDENS.x, height_at(GARDENS.x, GARDENS.y) + 4.0, GARDENS.y),
		"The Spine (tunnel)": Vector3(float(t["x0"]) - 3.0, float(t["floor"]) + 2.4, float(t["z"])),
		"Kelp Forest": Vector3(KELP.x, height_at(KELP.x, KELP.y) + 3.0, KELP.y),
		"The Sunken Sloop": Vector3(SLOOP.x + 5.0, height_at(SLOOP.x + 5.0, SLOOP.y) + 3.0, SLOOP.y),
		"The Drop-off": Vector3(CLIFF_X + 4.0, height_at(CLIFF_X + 4.0, 0.0) + 3.0, 0.0),
		"The Great Arch": Vector3(ARCH.x, height_at(ARCH.x, ARCH.y + 8.0) + 4.0, ARCH.y + 8.0),
	}


# ------------------------------------------------------------------ dives / scrap / shark

func start_dive() -> void:
	_shark_timer = Balance.SHARK_SPAWN_DELAY_FIRST if GameState.dives_done == 0 else Balance.SHARK_SPAWN_DELAY


func end_dive() -> void:
	super.end_dive()
	_shark_timer = -1.0


func _process(delta: float) -> void:
	if _shark_timer > 0.0 and Dev.monsters:
		_shark_timer -= delta
		if _shark_timer <= 0.0 and get_monsters().is_empty():
			spawn_shark(false)


func spawn_shark(near_player: bool) -> Shark:
	var pos := Vector3.ZERO
	var pp := world.player.global_position
	if near_player:
		var fwd := -world.player.camera.global_transform.basis.z
		fwd.y = 0.0
		pos = pp + fwd.normalized() * 18.0 + Vector3(0, 2.0, 0)
	else:
		for attempt in 20:
			var x := rng.randf_range(-85.0, 85.0)
			var z := rng.randf_range(-85.0, 85.0)
			if Vector2(x, z).distance_to(Vector2(pp.x, pp.z)) > 50.0 and x > CLIFF_X:
				pos = Vector3(x, height_at(x, z) + 6.0, z)
				break
	pos.y = clampf(pos.y, height_at(pos.x, pos.z) + 3.0, -4.0)
	var s := Shark.new()
	creatures_root.add_child(s)
	s.build(world, self, pos)
	return s


func reroll_scrap() -> void:
	clear_items()
	rng.seed = GameState.rng.randi()
	var count := rng.randi_range(Balance.REEF_SCRAP_MIN, Balance.REEF_SCRAP_MAX)
	for i in count:
		var roll := rng.randf()
		var pool := "reef"
		var pos := Vector3.ZERO
		if roll < 0.28:
			pos = _rand_in(GARDENS, 34.0, 1.0)
		elif roll < 0.46:
			var t: Dictionary = _tunnels[rng.randi() % _tunnels.size()]
			pos = Vector3(rng.randf_range(float(t["x0"]) + 4.0, float(t["x1"]) - 4.0), float(t["floor"]) + 0.7, float(t["z"]) + rng.randf_range(-0.3, 0.3))
		elif roll < 0.52 and not _caves.is_empty():
			var c: Vector3 = _caves[rng.randi() % _caves.size()]
			pos = c + Vector3(rng.randf_range(-0.4, 0.4), 0.8, rng.randf_range(-0.4, 0.4))
		elif roll < 0.68:
			pos = _rand_in(KELP, 30.0, 0.8)
		elif roll < 0.84:
			pool = "wreck"
			pos = _rand_in(SLOOP, 9.0, 0.8)
		else:
			pool = "wreck"
			var z := rng.randf_range(-70.0, 70.0)
			var x := rng.randf_range(CLIFF_X + 1.0, CLIFF_X + 9.0)
			pos = Vector3(x, height_at(x, z) + 0.8, z)
		var it := ItemDB.create_item(ItemDB.pick_from_pool(pool, rng), rng)
		it.position = pos
		it.rotation = Vector3(0, rng.randf() * TAU, 0)
		items_root.add_child(it)


func _rand_in(center: Vector2, radius: float, lift: float) -> Vector3:
	for attempt in 25:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var x := center.x + cos(a) * r
		var z := center.y + sin(a) * r
		if _in_rock(x, z, 0.6) or _near_structure(x, z, 1.5) or x < CLIFF_X:
			continue
		return Vector3(x, height_at(x, z) + lift, z)
	return Vector3(center.x, height_at(center.x, center.y) + lift + 1.0, center.y)
