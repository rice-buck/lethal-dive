class_name AmbientLife
extends Node3D
## Harmless background life: gliding eagle rays, drifting glowing jellyfish, circling gulls.
## Purely visual (no collision), updated cheaply every frame.

var _rays: Array = []      # [node, center, radius, speed, phase, depth]
var _jellies: Array = []   # [node, base, phase]
var _gulls: Array = []     # [node, center, radius, speed, phase, height]
var _turtles: Array = []   # [node, center, radius, speed, phase]
var _crabs: Array = []     # [node, origin, dir, phase, site]
var _t := 0.0


func add_ray(center: Vector3, radius: float, speed: float, phase: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = ReefFlora.get_mesh("ray")
	mi.material_override = Shaders.ray_wings()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	_rays.append([mi, center, radius, speed, phase])


func add_jelly(pos: Vector3, tint: Color, phase: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = ReefFlora.get_mesh("jelly")
	mi.material_override = Shaders.jelly(tint)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	add_child(mi)
	var glow := OmniLight3D.new()
	glow.light_color = tint
	glow.light_energy = 0.6
	glow.omni_range = 3.5
	glow.shadow_enabled = false
	mi.add_child(glow)
	_jellies.append([mi, pos, phase])


func add_gull(center: Vector3, radius: float, speed: float, phase: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = ReefFlora.get_mesh("gull")
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	mi.material_override = m
	add_child(mi)
	_gulls.append([mi, center, radius, speed, phase])


func add_turtle(center: Vector3, radius: float, speed: float, phase: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = ReefFlora.get_mesh("turtle")
	var m := Shaders.ray_wings()
	m.set_shader_parameter("span", 1.0)
	m.set_shader_parameter("flap_speed", 1.1)
	m.set_shader_parameter("top_color", Color(1, 1, 1))
	m.set_shader_parameter("under_color", Color(1, 1, 1))
	mi.material_override = m
	add_child(mi)
	_turtles.append([mi, center, radius, speed, phase])


func add_crab(pos: Vector3, site: Location) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = ReefFlora.get_mesh("crab")
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.5
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var a := randf() * TAU
	_crabs.append([mi, pos, Vector3(cos(a), 0, sin(a)), randf() * TAU, site])


func _process(delta: float) -> void:
	_t += delta
	# Fish scatter from the diver and the nearest monster (read by every school's shader).
	var wv := get_parent() as Location
	if wv != null and wv.world != null and wv.world.player != null:
		var ta := wv.world.player.global_position + Vector3(0, 1.0, 0)
		var tb := Vector3(0, -999, 0)
		var pts := wv.get_threat_points()
		if not pts.is_empty():
			tb = pts[0]
		FishSchool.set_threats(ta, tb)
	for tu in _turtles:
		var mi: MeshInstance3D = tu[0]
		var c: Vector3 = tu[1]
		var rad: float = tu[2]
		var spd: float = tu[3]
		var ph: float = tu[4]
		var a := _t * spd / rad + ph
		var pos := c + Vector3(cos(a) * rad, sin(a * 0.7) * 1.5, sin(a) * rad)
		var a2 := a + 0.02 * signf(spd)   # look the way it actually moves (speed can be negative)
		var ahead := c + Vector3(cos(a2) * rad, sin(a2 * 0.7) * 1.5, sin(a2) * rad)
		mi.global_transform = Transform3D(Basis.looking_at((ahead - pos).normalized(), Vector3.UP), pos)   # nose is -Z
	for cr in _crabs:
		var mi: MeshInstance3D = cr[0]
		var o: Vector3 = cr[1]
		var d: Vector3 = cr[2]
		var ph: float = cr[3]
		var site: Location = cr[4]
		# Scuttle sideways back and forth, with little pauses.
		var s := sin(_t * 0.6 + ph)
		var step := clampf(s * 1.6, -1.0, 1.0) * 1.2
		var p := o + d * step
		p.y = site.height_at(p.x, p.z) + 0.02 + absf(sin(_t * 14.0 + ph)) * 0.01 * absf(cos(_t * 0.6 + ph))
		mi.global_transform = Transform3D(Basis.looking_at(d.cross(Vector3.UP).normalized(), Vector3.UP), p)
	for r in _rays:
		var mi: MeshInstance3D = r[0]
		var c: Vector3 = r[1]
		var rad: float = r[2]
		var spd: float = r[3]
		var ph: float = r[4]
		var a := _t * spd / rad + ph
		var pos := c + Vector3(cos(a) * rad, sin(a * 0.5) * 2.0, sin(a) * rad)
		var a2 := a + 0.02 * signf(spd)   # look the way it actually moves (speed can be negative)
		var ahead := c + Vector3(cos(a2) * rad, sin(a2 * 0.5) * 2.0, sin(a2) * rad)
		var dir := (ahead - pos).normalized()
		var bank := -0.25 * signf(spd)
		mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.FORWARD, bank), pos)   # nose is -Z
	for j in _jellies:
		var mi: MeshInstance3D = j[0]
		var base: Vector3 = j[1]
		var ph: float = j[2]
		mi.position = base + Vector3(sin(_t * 0.2 + ph) * 0.8, sin(_t * 0.5 + ph) * 1.2, cos(_t * 0.17 + ph) * 0.8)
		mi.rotation.y = _t * 0.1 + ph
	for g in _gulls:
		var mi: MeshInstance3D = g[0]
		var c: Vector3 = g[1]
		var rad: float = g[2]
		var spd: float = g[3]
		var ph: float = g[4]
		var a := _t * spd / rad + ph
		var pos := c + Vector3(cos(a) * rad, sin(a * 1.7) * 1.5, sin(a) * rad)
		var a2 := a + 0.02 * signf(spd)   # look the way it actually moves (speed can be negative)
		var ahead := c + Vector3(cos(a2) * rad, sin(a2 * 1.7) * 1.5, sin(a2) * rad)
		var flap := sin(_t * 6.0 + ph) * 0.25
		mi.global_transform = Transform3D(Basis.looking_at((ahead - pos).normalized(), Vector3.UP) * Basis(Vector3.FORWARD, 0.3 * signf(spd) + flap * 0.2), pos)
