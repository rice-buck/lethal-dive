class_name DivingBell
extends AnimatableBody3D
## The ship's lifeline: an octagonal steel diving bell hanging off the stern.
## - Holds an air reserve per dive that drains while it's down; refilling your tank spends it too.
## - When the reserve hits zero the bell surfaces on its own. Anyone outside is left behind.
## - Items dropped inside are stowed on racks (volume-limited) and unloaded to the cargo deck on surfacing.

signal departed
signal landed
signal surfaced

enum BellState { DOCKED, DESCENDING, BOTTOM, ASCENDING }

const A := 1.75          # interior apothem (center to inner wall)
const H := 2.8           # interior height
const T := 0.15          # wall thickness
const DOOR_W := 1.1
const DOOR_H := 2.2
const SIDE := 1.4497     # 2 * A * tan(22.5°)

var world: World
var bell_state: BellState = BellState.DOCKED
var dock_pos := Vector3.ZERO           # in parent (boat) space
var cable_anchor := Vector3.ZERO       # in parent (boat) space
var bottom_y := -20.0
var air := Balance.BELL_AIR_SECONDS
var used_volume := 0
var stowed: Array = []
var stow_root: Node3D
var cable_speed := 0.0                 # m/s, + = paying out (descending); drives the winch animation

var _slots: Array = []
var _slot_large: Array = []
var _slot_items: Array = []
var _warned: Dictionary = {}
var _cable: MeshInstance3D
var _gauge: Label3D
var _beacon: OmniLight3D
var _beacon_mat: StandardMaterial3D
var _lever: Node3D
var _lever_kick := 0.0
var _bubbles: CPUParticles3D
var _was_wet := false
var _t := 0.0
var _door: Node3D
var _door_shape: CollisionShape3D
var _door_open := 1.0          # 0 = shut, 1 = wide open
var _door_target := 1.0
const DOOR_SWING := -1.75     # radians; swings outward


static func panel_dir(deg: float) -> Vector3:
	var r := deg_to_rad(deg)
	return Vector3(sin(r), 0.0, cos(r))


func build(boat: Node3D, dock: Vector3, anchor: Vector3) -> void:
	name = "DivingBell"
	dock_pos = dock
	cable_anchor = anchor
	position = dock
	sync_to_physics = true
	collision_layer = Layers.WORLD
	collision_mask = 0
	_build_collision()
	_build_visual()
	_build_door()
	_build_lights()
	stow_root = Node3D.new()
	stow_root.name = "Stowed"
	add_child(stow_root)
	_build_slots()

	_cable = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.035
	cm.height = 1.0
	cm.radial_segments = 6
	_cable.mesh = cm
	_cable.material_override = Geo.mat(Color(0.1, 0.1, 0.1))
	boat.add_child(_cable)
	_update_cable()
	_update_gauge()


# ------------------------------------------------------------------ build

func _octagon_points(apothem: float, y0: float, y1: float) -> PackedVector3Array:
	var r := apothem / cos(PI / 8.0)
	var pts := PackedVector3Array()
	for i in 8:
		var d := panel_dir(22.5 + 45.0 * i) * r
		pts.append(Vector3(d.x, y0, d.z))
		pts.append(Vector3(d.x, y1, d.z))
	return pts


func _build_collision() -> void:
	var floor_shape := ConvexPolygonShape3D.new()
	floor_shape.points = _octagon_points(A + T, -0.2, 0.0)
	Geo.add_shape(self, floor_shape, Vector3.ZERO)
	var roof := ConvexPolygonShape3D.new()
	roof.points = _octagon_points(A + T, H, H + 0.2)
	Geo.add_shape(self, roof, Vector3.ZERO)
	for i in 8:
		var deg := 45.0 * i
		var d := panel_dir(deg) * (A + T * 0.5)
		if i == 4:
			# Door panel (-Z): two posts + lintel.
			var post_w := (SIDE - DOOR_W) * 0.5 + 0.05
			for s in [-1.0, 1.0]:
				var px := float(s) * (DOOR_W * 0.5 + post_w * 0.5)
				var ps := BoxShape3D.new()
				ps.size = Vector3(post_w, H, T)
				Geo.add_shape(self, ps, Vector3(px, H * 0.5, -(A + T * 0.5)))
			var ls := BoxShape3D.new()
			ls.size = Vector3(DOOR_W, H - DOOR_H, T)
			Geo.add_shape(self, ls, Vector3(0, DOOR_H + (H - DOOR_H) * 0.5, -(A + T * 0.5)))
		else:
			var bs := BoxShape3D.new()
			bs.size = Vector3(SIDE + 0.12, H, T)
			Geo.add_shape(self, bs, Vector3(d.x, H * 0.5, d.z), Vector3(0, deg, 0))


## Hinged steel door with a round porthole. Shut while the bell travels (you can't swim out on
## the way down or up); swings open on deck and on the seafloor.
func _build_door() -> void:
	_door = Node3D.new()
	_door.name = "Door"
	_door.position = Vector3(DOOR_W * 0.5, 0.0, -(A + T * 0.5))
	add_child(_door)
	var k := MeshKit.new()
	var yellow := Color(0.96, 0.72, 0.07)
	var dark := Color(0.12, 0.12, 0.13)
	var brass := Color(0.78, 0.6, 0.25)
	var w := DOOR_W - 0.04
	var h := DOOR_H - 0.03
	var th := 0.08
	var cx := -DOOR_W * 0.5                 # door centre, relative to the hinge
	var wy := 1.55                          # window height
	var hole := 0.2                         # half-size of the square cut-out
	var r := 0.16                           # glass radius
	# Plate around a square cut-out.
	k.box(Vector3(w, wy - hole, th), Transform3D(Basis(), Vector3(cx, (wy - hole) * 0.5, 0)), yellow)
	k.box(Vector3(w, h - wy - hole, th), Transform3D(Basis(), Vector3(cx, wy + hole + (h - wy - hole) * 0.5, 0)), yellow)
	var side_w := (w - hole * 2.0) * 0.5
	for sx in [-1.0, 1.0]:
		k.box(Vector3(side_w, hole * 2.0, th), Transform3D(Basis(), Vector3(cx + float(sx) * (hole + side_w * 0.5), wy, 0)), yellow)
	# Fill the square's corners down to the round window (both faces + the rim inside).
	var segs := 20
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var s0 := c0 / maxf(absf(c0.x), absf(c0.y)) * hole
		var s1 := c1 / maxf(absf(c1.x), absf(c1.y)) * hole
		for face in [-1.0, 1.0]:
			var z := float(face) * th * 0.5
			var o := Vector3(cx, wy, z)
			k.quad(o + Vector3(c0.x * r, c0.y * r, 0), o + Vector3(c1.x * r, c1.y * r, 0), o + Vector3(s1.x, s1.y, 0), o + Vector3(s0.x, s0.y, 0), Vector3(0, 0, float(face)), yellow)
		k.quad(Vector3(cx + c0.x * r, wy + c0.y * r, -th * 0.5), Vector3(cx + c1.x * r, wy + c1.y * r, -th * 0.5),
			Vector3(cx + c1.x * r, wy + c1.y * r, th * 0.5), Vector3(cx + c0.x * r, wy + c0.y * r, th * 0.5), -Vector3(c0.x + c1.x, c0.y + c1.y, 0).normalized(), dark)
	for face in [-1.0, 1.0]:
		k.torus(r + 0.025, 0.028, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(cx, wy, float(face) * (th * 0.5 + 0.01))), brass, 20, 6)
		for b in 8:
			var ba := TAU * float(b) / 8.0
			k.sphere(0.014, Transform3D(Basis(), Vector3(cx + cos(ba) * (r + 0.06), wy + sin(ba) * (r + 0.06), float(face) * (th * 0.5 + 0.012))), brass, 3, 5)
	# Hinges, wheel handle on both sides, rubber seal stripe.
	for hy in [0.35, h - 0.35]:
		k.cylinder(0.04, 0.04, 0.22, Transform3D(Basis(), Vector3(0.0, float(hy), 0)), dark, 8)
	for face in [-1.0, 1.0]:
		var hz := float(face) * (th * 0.5 + 0.06)
		k.torus(0.1, 0.014, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(cx - 0.32, 1.05, hz)), Color(0.8, 0.15, 0.1), 14, 5)
		k.rod(Vector3(cx - 0.32, 1.05, hz - float(face) * 0.06), Vector3(cx - 0.32, 1.05, hz), 0.02, 0.02, dark, 6)
		k.box(Vector3(w, 0.05, 0.01), Transform3D(Basis(), Vector3(cx, h - 0.12, float(face) * (th * 0.5 + 0.005))), dark)
		k.box(Vector3(w, 0.05, 0.01), Transform3D(Basis(), Vector3(cx, 0.12, float(face) * (th * 0.5 + 0.005))), dark)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.55
	mat.metallic = 0.3
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = mat
	_door.add_child(mi)
	# Glass.
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = r + 0.005
	gm.bottom_radius = r + 0.005
	gm.height = 0.02
	gm.radial_segments = 24
	glass.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.55, 0.8, 0.85, 0.22)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.roughness = 0.05
	gmat.metallic_specular = 1.0
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.material_override = gmat
	glass.rotation = Vector3(PI * 0.5, 0, 0)
	glass.position = Vector3(cx, wy, 0)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_door.add_child(glass)
	# Collision: one box filling the doorway, switched on only while the door is shut.
	_door_shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(DOOR_W, DOOR_H, T)
	_door_shape.shape = bs
	_door_shape.position = Vector3(0, DOOR_H * 0.5, -(A + T * 0.5))
	_door_shape.disabled = true
	add_child(_door_shape)


func _update_door(delta: float) -> void:
	var want := 1.0 if (bell_state == BellState.DOCKED or bell_state == BellState.BOTTOM) else 0.0
	if want != _door_target:
		_door_target = want
		Sfx.play_at("creak", self, global_position + Vector3(0, 1.2, -A), -6.0, 1.3)
	var was := _door_open
	_door_open = move_toward(_door_open, _door_target, delta / 0.9)
	if was > 0.0 and _door_open <= 0.0:
		Sfx.play_at("bell_clank", self, global_position + Vector3(0, 1.2, -A), -4.0, 1.5)
	var e := _door_open * _door_open * (3.0 - 2.0 * _door_open)
	_door.rotation.y = DOOR_SWING * e
	_door_shape.disabled = _door_open > 0.2


func door_closed() -> bool:
	return _door_open <= 0.2


func _pxf(deg: float, local: Vector3) -> Transform3D:
	# Transform for something on panel `deg`: local x = along the panel, z = outward.
	var b := Basis(Vector3.UP, deg_to_rad(deg))
	return Transform3D(b, b * local)


func _build_visual() -> void:
	var paint := MeshKit.new()
	var metal := MeshKit.new()
	var yellow := Color(0.96, 0.72, 0.07)
	var dark := Color(0.12, 0.12, 0.13)
	var inner_c := Color(0.62, 0.6, 0.55)
	for i in 8:
		var deg := 45.0 * i
		if i == 4:
			var post_w := (SIDE - DOOR_W) * 0.5 + 0.05
			for s in [-1.0, 1.0]:
				var px := float(s) * (DOOR_W * 0.5 + post_w * 0.5)
				paint.box(Vector3(post_w, H, T), _pxf(deg, Vector3(-px, H * 0.5, A + T * 0.5)), yellow)
				# hazard frame around the door
				for k in 7:
					var c := yellow if k % 2 == 0 else dark
					paint.box(Vector3(0.09, DOOR_H / 7.0, 0.05), _pxf(deg, Vector3(-px * 0.0 - float(s) * (DOOR_W * 0.5 + 0.045), DOOR_H / 7.0 * (k + 0.5), A + T + 0.02)), c)
			paint.box(Vector3(DOOR_W, H - DOOR_H, T), _pxf(deg, Vector3(0, DOOR_H + (H - DOOR_H) * 0.5, A + T * 0.5)), yellow)
			Geo.label(self, "DIVE BELL 01", Vector3(0, DOOR_H + 0.3, -(A + T + 0.04)), 36, Color(0.1, 0.1, 0.1), Vector3(0, 180, 0), 0.004)
		else:
			paint.box(Vector3(SIDE + 0.12, H, T), _pxf(deg, Vector3(0, H * 0.5, A + T * 0.5)), yellow)
			paint.box(Vector3(SIDE + 0.1, H - 0.1, 0.02), _pxf(deg, Vector3(0, H * 0.5, A - 0.005)), inner_c)
		# bands
		paint.box(Vector3(SIDE + 0.16, 0.25, T + 0.05), _pxf(deg, Vector3(0, 0.28, A + T * 0.5)), dark)
		paint.box(Vector3(SIDE + 0.16, 0.12, T + 0.05), _pxf(deg, Vector3(0, H - 0.08, A + T * 0.5)), dark)
		# rivets
		for row in [0.6, H - 0.3]:
			for k in 5:
				var rx := -SIDE * 0.4 + SIDE * 0.2 * k
				if i == 4 and absf(rx) < DOOR_W * 0.5 + 0.05 and float(row) < DOOR_H:
					continue
				metal.sphere(0.03, _pxf(deg, Vector3(rx, float(row), A + T + 0.01)), Color(0.35, 0.33, 0.3), 3, 5)
		# portholes on the side and back-diagonal panels
		if i in [1, 2, 6, 7]:
			metal.torus(0.27, 0.05, _pxf(deg, Vector3(0, 1.65, A + T + 0.02)) * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color(0.78, 0.6, 0.25), 16, 6)
			for b in 8:
				var a := TAU * float(b) / 8.0
				metal.sphere(0.022, _pxf(deg, Vector3(cos(a) * 0.27, 1.65 + sin(a) * 0.27, A + T + 0.07)), Color(0.7, 0.55, 0.22), 2, 4)
	# Glowing porthole glass (warm interior light seen from outside).
	for i in [1, 2, 6, 7]:
		var deg2 := 45.0 * float(i)
		var g := Geo.cyl(self, 0.24, 0.03, Vector3.ZERO, Color(1.0, 0.78, 0.45), false, Vector3.ZERO, -1.0, false, 1.8)
		g.transform = _pxf(deg2, Vector3(0, 1.65, A + T + 0.01)) * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
	# Floor (octagon), grating lines, roof plate, dome, lifting eye.
	paint.lathe([Vector2(A + T + 0.02, -0.2), Vector2(A + T + 0.02, 0.0)], 8, Transform3D.IDENTITY, dark, [], true, true, PI / 8.0)
	for gx in 7:
		paint.box(Vector3(0.04, 0.012, A * 1.9), Transform3D(Basis(), Vector3(-1.2 + gx * 0.4, 0.006, 0)), Color(0.22, 0.22, 0.24))
	paint.lathe([Vector2(A + T + 0.02, H), Vector2(A + T + 0.02, H + 0.2)], 8, Transform3D.IDENTITY, yellow, [], true, true, PI / 8.0)
	var dome: Array = []
	for k in 7:
		var th := PI * 0.5 * float(k) / 6.0
		dome.append(Vector2(cos(th) * (A + 0.05), H + 0.2 + sin(th) * 0.85))
	paint.lathe(dome, 16, Transform3D.IDENTITY, yellow)
	metal.torus(0.18, 0.05, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, H + 1.25, 0)), Color(0.3, 0.3, 0.32), 12, 6)
	metal.cylinder(0.12, 0.16, 0.25, Transform3D(Basis(), Vector3(0, H + 1.07, 0)), Color(0.3, 0.3, 0.32), 10)
	# Beacon cage.
	for k in 4:
		var a := TAU * float(k) / 4.0 + 0.4
		metal.rod(Vector3(0.75 + cos(a) * 0.18, H + 0.85, sin(a) * 0.18), Vector3(0.75 + cos(a) * 0.12, H + 1.25, sin(a) * 0.12), 0.012, 0.012, Color(0.25, 0.25, 0.25), 4)
	# Interior: shelves on four panels, gauges, pipes, lamp.
	for deg3 in [90.0, -90.0, 45.0, -45.0]:
		for hy in [0.85, 1.55]:
			paint.box(Vector3(SIDE - 0.1, 0.04, 0.46), _pxf(deg3, Vector3(0, hy, A - 0.24)), Color(0.38, 0.3, 0.22))
			for bx in [-0.55, 0.55]:
				metal.box(Vector3(0.03, 0.18, 0.4), _pxf(deg3, Vector3(float(bx), hy - 0.1, A - 0.24)), Color(0.3, 0.3, 0.32))
	for gx2 in [-0.55, 0.55]:
		metal.cylinder(0.11, 0.11, 0.05, _pxf(0.0, Vector3(float(gx2), 1.75, A - 0.04)) * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color(0.75, 0.6, 0.25), 14)
		paint.cylinder(0.09, 0.09, 0.02, _pxf(0.0, Vector3(float(gx2), 1.75, A - 0.07)) * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), Color(0.95, 0.95, 0.9), 14)
		paint.box(Vector3(0.012, 0.07, 0.005), _pxf(0.0, Vector3(float(gx2), 1.77, A - 0.085)) * Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3.ZERO), Color(0.8, 0.1, 0.1))
	metal.rod(Vector3(-1.4, H - 0.15, 0.6), Vector3(1.4, H - 0.15, 0.6), 0.04, 0.04, Color(0.45, 0.45, 0.47), 6)
	metal.rod(Vector3(-1.4, H - 0.15, -0.6), Vector3(1.4, H - 0.15, -0.6), 0.04, 0.04, Color(0.45, 0.45, 0.47), 6)
	metal.rod(Vector3(-0.9, H - 0.15, 0.6), Vector3(-1.0, 0.3, 1.5), 0.03, 0.03, Color(0.15, 0.15, 0.15), 5)
	paint.cylinder(0.14, 0.2, 0.15, Transform3D(Basis(), Vector3(0, H - 0.1, 0)), Color(0.95, 0.85, 0.6), 10)
	# Lever panel on the back wall (facing the door).
	paint.box(Vector3(0.7, 0.9, 0.08), _pxf(0.0, Vector3(0, 1.3, A - 0.05)), Color(0.2, 0.2, 0.22))
	paint.box(Vector3(0.5, 0.08, 0.03), _pxf(0.0, Vector3(0, 1.62, A - 0.1)), Color(0.9, 0.75, 0.1))

	var pm := MeshInstance3D.new()
	pm.name = "BellPaint"
	pm.mesh = paint.commit()
	var pmat := StandardMaterial3D.new()
	pmat.vertex_color_use_as_albedo = true
	pmat.roughness = 0.5
	pm.material_override = pmat
	add_child(pm)
	var mm := MeshInstance3D.new()
	mm.name = "BellMetal"
	mm.mesh = metal.commit()
	var mmat := StandardMaterial3D.new()
	mmat.vertex_color_use_as_albedo = true
	mmat.roughness = 0.3
	mmat.metallic = 0.8
	mm.material_override = mmat
	add_child(mm)

	# Lever handle (animated).
	_lever = Node3D.new()
	_lever.position = Vector3(0, 1.25, A - 0.12)
	add_child(_lever)
	var lk := MeshKit.new()
	lk.rod(Vector3.ZERO, Vector3(0, 0.42, 0), 0.03, 0.025, Color(0.75, 0.1, 0.08), 6)
	lk.sphere(0.06, Transform3D(Basis(), Vector3(0, 0.45, 0)), Color(0.9, 0.12, 0.1), 4, 8)
	lk.cylinder(0.06, 0.06, 0.1, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3.ZERO), Color(0.3, 0.3, 0.3), 8)
	var lm := MeshInstance3D.new()
	lm.mesh = lk.commit()
	lm.material_override = pmat
	_lever.add_child(lm)
	_lever.rotation.x = deg_to_rad(LEVER_UP)
	Interactable.make(self, Vector3(0.9, 1.0, 0.6), Vector3(0, 1.35, A - 0.35), "",
		_lever_use, _lever_prompt, "Bell lever").key = "lever"
	_build_screen(pmat)

	# Bubbles leaking from the roof vent while underwater.
	_bubbles = CPUParticles3D.new()
	_bubbles.amount = 24
	_bubbles.lifetime = 6.0
	_bubbles.local_coords = false
	_bubbles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_bubbles.emission_sphere_radius = 0.3
	_bubbles.direction = Vector3.UP
	_bubbles.spread = 15.0
	_bubbles.initial_velocity_min = 0.6
	_bubbles.initial_velocity_max = 1.2
	_bubbles.gravity = Vector3(0, 0.6, 0)
	_bubbles.scale_amount_min = 0.6
	_bubbles.scale_amount_max = 2.0
	var bm := SphereMesh.new()
	bm.radius = 0.035
	bm.height = 0.07
	bm.radial_segments = 6
	bm.rings = 3
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.85, 0.95, 1.0, 0.5)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.roughness = 0.1
	bm.material = bmat
	_bubbles.mesh = bm
	_bubbles.position = Vector3(0, H + 1.2, 0)
	_bubbles.emitting = false
	add_child(_bubbles)


func _build_lights() -> void:
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = Color(1.0, 0.8, 0.2)
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color(1.0, 0.75, 0.15)
	_beacon_mat.emission_energy_multiplier = 3.0
	var bulb := MeshInstance3D.new()
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.12
	bulb_mesh.height = 0.24
	bulb.mesh = bulb_mesh
	bulb.material_override = _beacon_mat
	bulb.position = Vector3(0.75, H + 1.0, 0)
	add_child(bulb)
	_beacon = OmniLight3D.new()
	_beacon.light_color = Color(1.0, 0.78, 0.3)
	_beacon.omni_range = 26.0
	_beacon.light_energy = 1.6
	_beacon.position = Vector3(0.75, H + 1.2, 0)
	add_child(_beacon)
	var inner := OmniLight3D.new()
	inner.light_color = Color(1.0, 0.85, 0.6)
	inner.omni_range = 5.0
	inner.light_energy = 1.3
	inner.position = Vector3(0, H - 0.4, 0)
	add_child(inner)


func _build_slots() -> void:
	for deg in [90.0, -90.0, 45.0, -45.0]:
		for hy in [0.87, 1.57]:
			for sx in [-0.42, 0.0, 0.42]:
				var xf := _pxf(float(deg), Vector3(float(sx), float(hy), A - 0.24))
				_add_slot(xf.origin, false)
	for deg2 in [-135.0, -90.0, -45.0, 45.0, 90.0, 135.0]:
		_add_slot(panel_dir(float(deg2)) * 1.15, true)
	for deg3 in [-120.0, -60.0, 60.0, 120.0]:
		_add_slot(panel_dir(float(deg3)) * 0.55, true)


func _add_slot(p: Vector3, large: bool) -> void:
	_slots.append(p)
	_slot_large.append(large)
	_slot_items.append(null)


# ------------------------------------------------------------------ movement / air

var _net_y := 0.0
var _net_has := false


func _physics_process(delta: float) -> void:
	_update_lever(delta)
	_t += delta
	if Net.is_client():
		_net_follow(delta)
		return
	var spd := Balance.BELL_SPEED * (Balance.BELL_FAST_MULT if Dev.fast_bell else 1.0)
	var y_before := position.y
	match bell_state:
		BellState.DESCENDING:
			position.y = move_toward(position.y, bottom_y, spd * delta)
			if position.y <= bottom_y + 0.001:
				bell_state = BellState.BOTTOM
				Sfx.play_at("bell_clank", self, global_position + Vector3(0, 1.0, 0), 2.0, 0.8)
				landed.emit()
		BellState.ASCENDING:
			position.y = move_toward(position.y, dock_pos.y, spd * delta)
			if position.y >= dock_pos.y - 0.001:
				position = dock_pos
				bell_state = BellState.DOCKED
				Sfx.play_at("bell_clank", self, global_position + Vector3(0, 1.0, 0), -2.0, 1.1)
				surfaced.emit()
	cable_speed = (y_before - position.y) / maxf(delta, 0.0001)
	_update_visuals(delta)


func _update_visuals(delta: float) -> void:
	var wet := global_position.y + H < Balance.WATER_Y
	if wet != _was_wet:
		_was_wet = wet
		_bubbles.emitting = wet
		Sfx.play_at("splash", self, global_position + Vector3(0, H, 0), 0.0)
	if bell_state != BellState.DOCKED:
		_drain_air(delta)
	_update_door(delta)
	_update_cable()
	_update_gauge()
	_update_beacon()


func _drain_air(delta: float) -> void:
	if not Dev.infinite_bell_air:
		air = maxf(air - delta, 0.0)
	for th in Balance.BELL_AIR_WARNINGS:
		var t: float = th
		if air <= t and not _warned.has(t):
			_warned[t] = true
			_announce("BELL AIR: %s left — get back to the bell!" % Balance.fmt_time(air))
	if air <= 0.0 and (bell_state == BellState.BOTTOM or bell_state == BellState.DESCENDING):
		if world != null and world.coop != null:
			world.coop.announce_banner("BELL AIR DEPLETED", "The bell is surfacing. Get inside!", 3.0)
		else:
			GameState.banner("BELL AIR DEPLETED", "The bell is surfacing. Get inside!", 3.0)
		start_ascent()


func _announce(text: String) -> void:
	if world != null and world.coop != null:
		world.coop.announce(text, 4.0)
		world.coop.fx("sfx", ["warn", -4.0])
	else:
		GameState.toast(text, 4.0)
	if world != null:
		Sfx.play("warn", world, -4.0)


## Gives up to `tank_seconds` of air from the reserve. Returns how much was actually given.
func supply_air(tank_seconds: float) -> float:
	if bell_state == BellState.DOCKED or Dev.infinite_bell_air:
		return tank_seconds
	if Net.is_client():
		# Our copy of the bell only mirrors the host's: breathe from it and tell the host.
		if air <= 0.0:
			return 0.0
		var c := tank_seconds * Balance.BELL_REFILL_COST
		air = maxf(air - c, 0.0)
		if world != null and world.coop != null:
			world.coop.used_bell_air(c)
		return tank_seconds
	var cost := tank_seconds * Balance.BELL_REFILL_COST
	if cost > air:
		tank_seconds = air / Balance.BELL_REFILL_COST
		cost = air
	air -= cost
	return tank_seconds


func start_descent(target_bottom_y: float) -> void:
	if bell_state != BellState.DOCKED:
		return
	bottom_y = target_bottom_y
	air = Balance.BELL_AIR_SECONDS
	_warned.clear()
	bell_state = BellState.DESCENDING
	departed.emit()


func start_ascent() -> void:
	if bell_state == BellState.BOTTOM or bell_state == BellState.DESCENDING:
		bell_state = BellState.ASCENDING


func dock_instantly() -> void:
	bell_state = BellState.DOCKED
	position = dock_pos
	cable_speed = 0.0
	_update_cable()


func is_docked() -> bool:
	return bell_state == BellState.DOCKED


func is_point_inside(global_p: Vector3) -> bool:
	var p := to_local(global_p)
	if p.y <= -0.05 or p.y >= H:
		return false
	var ax := absf(p.x)
	var az := absf(p.z)
	return ax < A and az < A and (ax + az) < A * 1.4142


## Little retro CRT above the lever: bell air, load, depth, status, your tank refilling.
func _build_screen(pmat: Material) -> void:
	var sz := Vector2(0.5, 0.33)
	var pos := Vector3(0, 2.2, A - 0.12)
	var face := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-8.0))
	var k := MeshKit.new()
	k.box(Vector3(sz.x + 0.08, sz.y + 0.08, 0.06), Transform3D(face, pos + face * Vector3(0, 0, -0.035)), Color(0.75, 0.72, 0.62))
	k.box(Vector3(sz.x - 0.12, sz.y - 0.1, 0.12), Transform3D(face, pos + face * Vector3(0, 0, -0.1)), Color(0.65, 0.62, 0.54))
	var hm := MeshInstance3D.new()
	hm.mesh = k.commit()
	hm.material_override = pmat
	add_child(hm)
	var ui := StatusScreen.new()
	ui.setup(world, "bell")
	var sc := Retro.screen(self, Vector2i(400, 260), ui, 0.4)
	var q := Retro.quad(sz.x, sz.y, sc[1])
	q.transform = Transform3D(face, pos + face * Vector3(0, 0, -0.003))
	add_child(q)


# ------------------------------------------------------------------ lever

## The lever has two resting positions and stays where you put it: pointing UP while the bell is
## docked or rising, pulled over towards you and DOWN while it's going down or on the bottom.
## Lowering the bell = pull it down; raising it = push it back up.
const LEVER_UP := -12.0      # handle pointing up (tipped a touch towards you)
const LEVER_DOWN := -165.0   # pulled over towards you and down


func _lever_angle_for_state() -> float:
	return deg_to_rad(LEVER_DOWN if (bell_state == BellState.DESCENDING or bell_state == BellState.BOTTOM) else LEVER_UP)


func _pull_lever() -> void:
	Sfx.play_at("lever", self, _lever.global_position, 0.0)
	_lever_kick = 1.0


func _update_lever(delta: float) -> void:
	if _lever == null:
		return
	var target := _lever_angle_for_state()
	# A quick throw with a small bounce at the end of travel.
	_lever.rotation.x = move_toward(_lever.rotation.x, target, delta * (9.0 if _lever_kick > 0.0 else 3.0))
	if absf(_lever.rotation.x - target) < 0.001:
		_lever_kick = 0.0


func _lever_prompt(_p: Node) -> String:
	match bell_state:
		BellState.DOCKED:
			var reason := world.dive_block_reason()
			if reason != "":
				return reason
			return "E: Lower the bell  (dive %d of %d)" % [GameState.dives_done + 1, Balance.DIVES_PER_QUOTA]
		BellState.BOTTOM:
			return "E: Raise the bell  (end dive — %s of air left)" % Balance.fmt_time(air)
		BellState.DESCENDING:
			return "Descending..."
		_:
			return "Ascending..."


func _lever_use(_p: Node) -> void:
	match bell_state:
		BellState.DOCKED:
			var reason := world.dive_block_reason()
			if reason != "":
				if _p is Player:
					(_p as Player)._tell(reason, 3.0)
				return
			_pull_lever()
			start_descent(world.location.get_bell_landing_y())
		BellState.BOTTOM:
			_pull_lever()
			start_ascent()


# ------------------------------------------------------------------ stowing

func try_stow(it: Item, who: Player = null) -> bool:
	if used_volume + it.volume > Balance.BELL_CAPACITY:
		_tell(who, "The bell is full! (%d/%d)  The %s won't fit." % [used_volume, Balance.BELL_CAPACITY, it.display_name])
		return false
	var large := it.volume >= 3
	var idx := _find_slot(large)
	if idx == -1:
		_tell(who, "No floor space left in the bell for the %s." % it.display_name)
		return false
	_slot_items[idx] = it
	used_volume += it.volume
	stowed.append(it)
	var p: Vector3 = _slots[idx]
	it.stow_into(self, stow_root, p + Vector3(0, it.size.y * 0.5 + 0.03, 0))
	Sfx.play_at("stow", self, it.global_position, -4.0, randf_range(0.9, 1.15))
	return true


func _tell(who: Player, text: String) -> void:
	if who != null:
		who._tell(text, 3.0)
	else:
		GameState.toast(text, 3.0)


func slot_of(it: Item) -> int:
	return _slot_items.find(it)


## Co-op client: the host put `it` on rack slot `idx`.
func stow_at(it: Item, idx: int) -> void:
	if idx < 0 or idx >= _slots.size():
		return
	if _slot_items[idx] == it:
		return
	it.detach()
	if _slot_items[idx] != null and _slot_items[idx] != it:
		release_item(_slot_items[idx])
	_slot_items[idx] = it
	used_volume += it.volume
	stowed.append(it)
	var p: Vector3 = _slots[idx]
	it.stow_into(self, stow_root, p + Vector3(0, it.size.y * 0.5 + 0.03, 0))
	Sfx.play_at("stow", self, it.global_position, -4.0, randf_range(0.9, 1.15))


## Host -> clients: where the bell is and how it's doing.
func net_state() -> Array:
	return [position.y, int(bell_state), air, bottom_y]


func net_apply(a: Array) -> void:
	_net_y = float(a[0])
	var st := int(a[1]) as BellState
	if st != bell_state:
		if st == BellState.BOTTOM and bell_state == BellState.DESCENDING:
			Sfx.play_at("bell_clank", self, global_position + Vector3(0, 1.0, 0), 2.0, 0.8)
		elif st == BellState.DOCKED and bell_state == BellState.ASCENDING:
			Sfx.play_at("bell_clank", self, global_position + Vector3(0, 1.0, 0), -2.0, 1.1)
		if st == BellState.DESCENDING or (st == BellState.ASCENDING and bell_state == BellState.BOTTOM):
			_lever_kick = 1.0
		bell_state = st
		if st == BellState.DESCENDING:
			_warned.clear()
	air = float(a[2])
	bottom_y = float(a[3])
	if not _net_has:
		_net_has = true
		position.y = _net_y


## Client: glide to where the host's bell is (smoothly, so riding in it isn't jerky).
func _net_follow(delta: float) -> void:
	var y_before := position.y
	if _net_has:
		var spd := Balance.BELL_SPEED * (Balance.BELL_FAST_MULT if Dev.fast_bell else 1.0)
		var d := _net_y - position.y
		if absf(d) > 4.0:
			position.y = _net_y
		else:
			# Follow at the bell's own speed plus a little catch-up.
			position.y = move_toward(position.y, _net_y, (spd + absf(d) * 2.0) * delta)
		if bell_state == BellState.DOCKED and absf(position.y - dock_pos.y) < 0.5:
			position = dock_pos
	cable_speed = (y_before - position.y) / maxf(delta, 0.0001)
	_update_visuals(delta)


func _find_slot(large: bool) -> int:
	for pass_i in 2:
		for i in _slots.size():
			if _slot_items[i] != null:
				continue
			var is_large_slot: bool = _slot_large[i]
			if large and not is_large_slot:
				continue
			if not large and pass_i == 0 and is_large_slot:
				continue
			return i
	return -1


## Called by Item.detach() when a stowed item is picked back up.
func release_item(it: Item) -> void:
	var idx := _slot_items.find(it)
	if idx != -1:
		_slot_items[idx] = null
		used_volume -= it.volume
	stowed.erase(it)


## Empties the bell, handing back the items (still parented here; the caller re-stows them).
func take_all() -> Array:
	var out := stowed.duplicate()
	for it in out:
		(it as Item).container = null
	stowed.clear()
	for i in _slot_items.size():
		_slot_items[i] = null
	used_volume = 0
	return out


## Destroys everything in the bell (death penalty). Returns scrap value lost.
func discard_all() -> int:
	var lost := 0
	for it in take_all():
		var item := it as Item
		if item.is_scrap:
			lost += item.value
		item.queue_free()
	return lost


func stowed_value() -> int:
	var v := 0
	for it in stowed:
		v += (it as Item).value
	return v


# ------------------------------------------------------------------ visuals

func _update_cable() -> void:
	if _cable == null:
		return
	var bottom := position + Vector3(0, H + 1.3, 0)
	var length := maxf(cable_anchor.y - bottom.y, 0.05)
	_cable.position = Vector3(cable_anchor.x, bottom.y + length * 0.5, cable_anchor.z)
	_cable.scale = Vector3(1.0, length, 1.0)


func _update_gauge() -> void:
	if _gauge == null:
		return
	var air_text := Balance.fmt_time(air) if bell_state != BellState.DOCKED else "FULL"
	_gauge.text = "AIR  %s\nLOAD %d / %d" % [air_text, used_volume, Balance.BELL_CAPACITY]
	_gauge.modulate = Color(1.0, 0.3, 0.25) if (bell_state != BellState.DOCKED and air < 60.0) else Color(1.0, 0.9, 0.6)


func _update_beacon() -> void:
	var low := bell_state != BellState.DOCKED and air < 60.0
	var on := true
	if low:
		on = fmod(_t, 0.6) < 0.3
	else:
		on = fmod(_t, 2.0) < 1.7
	_beacon.visible = on
	_beacon_mat.emission_energy_multiplier = 3.0 if on else 0.2


func get_inspect_text() -> String:
	return "Diving bell — %s\nair %s / %s   load %d/%d vol (%d items, $%d)\nbottom_y %.1f   y %.1f" % [
		BellState.keys()[bell_state], Balance.fmt_time(air), Balance.fmt_time(Balance.BELL_AIR_SECONDS),
		used_volume, Balance.BELL_CAPACITY, stowed.size(), stowed_value(), bottom_y, global_position.y]
