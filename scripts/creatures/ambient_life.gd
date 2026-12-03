class_name AmbientLife
extends Node3D
## Harmless background life: gliding eagle rays, drifting glowing jellyfish, circling gulls.
## Purely visual (no collision), updated cheaply every frame.

var _rays: Array = []      # [node, center, radius, speed, phase, depth]
var _jellies: Array = []   # [node, base, phase]
var _gulls: Array = []     # [node, center, radius, speed, phase, height]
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


func _process(delta: float) -> void:
	_t += delta
	for r in _rays:
		var mi: MeshInstance3D = r[0]
		var c: Vector3 = r[1]
		var rad: float = r[2]
		var spd: float = r[3]
		var ph: float = r[4]
		var a := _t * spd / rad + ph
		var pos := c + Vector3(cos(a) * rad, sin(a * 0.5) * 2.0, sin(a) * rad)
		var a2 := a + 0.02
		var ahead := c + Vector3(cos(a2) * rad, sin(a2 * 0.5) * 2.0, sin(a2) * rad)
		var dir := (ahead - pos).normalized()
		var bank := -0.25 * signf(spd)
		mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.FORWARD, bank), pos)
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
		var a2 := a + 0.02
		var ahead := c + Vector3(cos(a2) * rad, sin(a2 * 1.7) * 1.5, sin(a2) * rad)
		var flap := sin(_t * 6.0 + ph) * 0.25
		mi.global_transform = Transform3D(Basis.looking_at((ahead - pos).normalized(), Vector3.UP) * Basis(Vector3.FORWARD, 0.3 * signf(spd) + flap * 0.2), pos)
