class_name ShoreSite
extends Location
## Where you sell. The boat docks against a pier; Marlow's Salvage shack sits on it.
## The starboard gangway opens here so you can walk off the boat.

var _npc: Node3D
var _t := 0.0


func _init() -> void:
	location_id = "shore"
	display_name = "Marlow's Landing"
	subtitle = "Sell your scrap  •  Quota is due"
	is_dive_site = false
	fog_density = 0.05
	surface_clarity = 1.6
	fog_color_shallow = Color(0.2, 0.45, 0.4)
	fog_color_deep = Color(0.08, 0.2, 0.22)
	dark_depth = 30.0
	air_fog_color = Color(0.95, 0.8, 0.65)
	sun_color = Color(1.0, 0.78, 0.55)
	sun_energy = 1.1
	sun_rotation = Vector3(-22, -60, 0)
	sky_top = Color(0.3, 0.42, 0.7)
	sky_horizon = Color(1.0, 0.72, 0.5)


func build(w: World) -> void:
	super.build(w)
	name = "Shore"
	var body := Geo.static_body(self, "ShoreGround")
	var sand := Color(0.86, 0.78, 0.58)
	var wet := Color(0.6, 0.55, 0.42)
	var g1 := Geo.box(body, Vector3(500, 2, 500), Vector3(0, -7, 0), wet, true)                              # seabed (top -6)
	var g2 := Geo.box(body, Vector3(24, 1, 160), Vector3(28, -2.4, 0), wet.lerp(sand, 0.5), true, Vector3(0, 0, 17))   # slope
	var g3 := Geo.box(body, Vector3(80, 6, 160), Vector3(79.5, -1.5, 0), sand, true)                          # beach (top 1.5)
	g1.material_override = Shaders.reef(wet, 1.0, 0.8, 0.0, 1.0, 0.3)
	g2.material_override = Shaders.reef(wet.lerp(sand, 0.5), 1.0, 0.8, 0.0, 1.0, 0.25)
	g3.material_override = Shaders.reef(sand, 1.0, 0.0, 0.0, 1.0, 0.18)

	_build_pier(body)
	_build_shack(body)
	_build_scenery(body)


func get_bell_landing_y() -> float:
	return -5.8


func dev_seafloor_point() -> Vector3:
	return Vector3(-6, -5.0, 0)


func _build_pier(body: StaticBody3D) -> void:
	var wood := Color(0.5, 0.36, 0.22)
	Geo.box(body, Vector3(8, 0.3, 16), Vector3(8.05, 1.35, -4), wood, true)        # main dock (x 4.05..12)
	Geo.box(body, Vector3(28, 0.3, 2.2), Vector3(26, 1.35, -1.5), wood, true)      # walkway to the beach
	for x in [4.4, 7.0, 9.6, 11.7]:
		for z in [-11.7, -7.0, -2.0, 3.7]:
			Geo.cyl(body, 0.16, 8.0, Vector3(x, -2.6, z), wood.darkened(0.3), false, Vector3.ZERO, -1.0, false)
	for x in [15.0, 20.0, 25.0, 30.0, 35.0]:
		for z in [-2.5, -0.5]:
			Geo.cyl(body, 0.14, 8.0, Vector3(x, -2.6, z), wood.darkened(0.3), false, Vector3.ZERO, -1.0, false)
	# Crates and a bollard for flavor.
	Geo.box(body, Vector3(0.9, 0.9, 0.9), Vector3(6.0, 1.95, 2.5), Color(0.6, 0.45, 0.25), true)
	Geo.box(body, Vector3(0.7, 0.7, 0.7), Vector3(6.1, 2.75, 2.45), Color(0.55, 0.4, 0.22), true, Vector3(0, 20, 0))
	Geo.cyl(body, 0.2, 0.6, Vector3(4.6, 1.8, -6.0), Color(0.2, 0.2, 0.2), true)


func _build_shack(body: StaticBody3D) -> void:
	var plank := Color(0.62, 0.5, 0.36)
	# Open front faces -X (toward the boat).
	Geo.box(body, Vector3(0.2, 3.0, 4.8), Vector3(12.0, 3.0, -9.25), plank, true)
	Geo.box(body, Vector3(4.2, 3.0, 0.2), Vector3(10.0, 3.0, -11.6), plank, true)
	Geo.box(body, Vector3(4.2, 3.0, 0.2), Vector3(10.0, 3.0, -6.9), plank, true)
	Geo.box(body, Vector3(5.2, 0.2, 5.6), Vector3(9.9, 4.6, -9.25), Color(0.35, 0.2, 0.15), true, Vector3(0, 0, -6))
	Geo.box(body, Vector3(1.6, 0.08, 5.0), Vector3(7.3, 4.25, -9.25), Color(0.85, 0.25, 0.2), false, Vector3(0, 0, 18))   # awning
	Geo.box(body, Vector3(0.6, 1.1, 4.0), Vector3(8.4, 2.05, -9.25), Color(0.45, 0.32, 0.2), true)                       # counter
	Geo.box(body, Vector3(0.8, 0.06, 4.2), Vector3(8.4, 2.63, -9.25), Color(0.55, 0.4, 0.25))
	Geo.box(body, Vector3(0.08, 0.7, 3.4), Vector3(7.62, 4.9, -9.25), Color(0.3, 0.2, 0.12), false, Vector3(0, 0, -6))   # sign board
	var sign_lbl := Geo.label(self, "MARLOW'S SALVAGE", Vector3(7.56, 4.9, -9.25), 64, Color(1.0, 0.85, 0.4), Vector3(0, -90, -6), 0.008)
	sign_lbl.outline_size = 0
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.75, 0.4)
	lamp.omni_range = 8.0
	lamp.light_energy = 1.4
	lamp.position = Vector3(9.0, 3.9, -9.25)
	add_child(lamp)

	# Marlow himself.
	_npc = Node3D.new()
	_npc.name = "Marlow"
	_npc.position = Vector3(10.0, 1.5, -9.25)
	add_child(_npc)
	var coat := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.32
	cap.height = 1.4
	coat.mesh = cap
	coat.material_override = Geo.mat(Color(0.95, 0.75, 0.1))
	coat.position = Vector3(0, 0.7, 0)
	_npc.add_child(coat)
	Geo.sphere(_npc, 0.22, Vector3(0, 1.6, 0), Color(0.9, 0.72, 0.6))
	Geo.box(_npc, Vector3(0.36, 0.22, 0.3), Vector3(-0.06, 1.47, 0), Color(0.85, 0.85, 0.85))         # beard
	Geo.cyl(_npc, 0.24, 0.16, Vector3(0, 1.8, 0), Color(0.15, 0.2, 0.35))                              # cap
	Geo.box(_npc, Vector3(0.2, 0.03, 0.3), Vector3(-0.22, 1.74, 0), Color(0.12, 0.15, 0.3))            # visor
	Geo.sphere(_npc, 0.03, Vector3(-0.2, 1.65, 0.08), Color.BLACK)
	Geo.sphere(_npc, 0.03, Vector3(-0.2, 1.65, -0.08), Color.BLACK)
	Geo.sphere(_npc, 0.045, Vector3(-0.23, 1.58, 0), Color(0.85, 0.5, 0.45))                           # nose

	var marlow := Interactable.make(self, Vector3(1.4, 1.8, 4.0), Vector3(8.1, 2.4, -9.25), "E: Talk to Marlow (sell scrap)",
		world.hud.open_merchant, Callable(), "Marlow (merchant)")
	marlow.key = "marlow"
	marlow.local_only = true


func _build_scenery(body: StaticBody3D) -> void:
	var deco := RandomNumberGenerator.new()
	deco.seed = 7
	var palm_mat := StandardMaterial3D.new()
	palm_mat.vertex_color_use_as_albedo = true
	palm_mat.roughness = 0.85
	palm_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 16:
		var x := deco.randf_range(44.0, 100.0)
		var z := deco.randf_range(-60.0, 60.0)
		if absf(z + 1.5) < 4.0:
			continue
		var tree := Geo.static_body(self, "Palm%d" % i, Vector3(x, 1.5, z), Vector3(0, deco.randf() * 360.0, 0))
		var mi := MeshInstance3D.new()
		mi.mesh = ReefFlora.get_mesh("palm", i % 4)
		mi.material_override = palm_mat
		tree.add_child(mi)
		var trunk := CylinderShape3D.new()
		trunk.radius = 0.25
		trunk.height = 6.0
		Geo.add_shape(tree, trunk, Vector3(0.4, 3.0, 0))
	var rock_mat := Shaders.reef(Color(0.6, 0.57, 0.52), 0.95, 0.5)
	for i in 22:
		var rx := deco.randf_range(14.0, 46.0)
		var rz := deco.randf_range(-70.0, 70.0)
		if absf(rz + 1.5) < 4.0:
			continue
		var rs := deco.randf_range(0.8, 2.4)
		var rock := MeshInstance3D.new()
		rock.mesh = ReefFlora.get_mesh("rock", i % 6)
		rock.material_override = rock_mat
		rock.scale = Vector3.ONE * rs
		rock.position = Vector3(rx, lerpf(-5.4, 1.5, clampf((rx - 16.5) / 23.0, 0.0, 1.0)) - rs * 0.3, rz)
		rock.rotation.y = deco.randf() * TAU
		add_child(rock)
	var life := AmbientLife.new()
	add_child(life)
	for i in 4:
		life.add_gull(Vector3(deco.randf_range(10, 40), deco.randf_range(10, 16), deco.randf_range(-20, 20)), deco.randf_range(8, 16), deco.randf_range(4, 6) * (1.0 if i % 2 == 0 else -1.0), deco.randf() * TAU)
	# Lighthouse.
	var lh := Geo.static_body(self, "Lighthouse", Vector3(95, 1.5, 45))
	Geo.cyl(lh, 2.2, 18.0, Vector3(0, 9.0, 0), Color(0.95, 0.95, 0.95), true, Vector3.ZERO, 1.6)
	for y in [4.0, 10.0, 15.5]:
		Geo.cyl(lh, 2.2 - y * 0.034, 1.6, Vector3(0, y, 0), Color(0.8, 0.12, 0.1), false, Vector3.ZERO, 2.2 - (y + 1.6) * 0.034)
	Geo.cyl(lh, 1.4, 1.6, Vector3(0, 18.8, 0), Color(1.0, 0.9, 0.5, 0.8), false, Vector3.ZERO, -1.0, true, 2.0)
	Geo.cyl(lh, 1.7, 0.8, Vector3(0, 20.0, 0), Color(0.15, 0.15, 0.15), false, Vector3.ZERO, 0.2)
	var beam := OmniLight3D.new()
	beam.light_color = Color(1.0, 0.9, 0.6)
	beam.omni_range = 30.0
	beam.light_energy = 1.5
	beam.position = Vector3(95, 20.3, 45)
	add_child(beam)


func _process(delta: float) -> void:
	_t += delta
	if _npc != null:
		_npc.position.y = 1.5 + sin(_t * 1.7) * 0.025
		_npc.rotation.y = sin(_t * 0.4) * 0.25
