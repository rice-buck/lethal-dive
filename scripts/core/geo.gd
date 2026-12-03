class_name Geo
extends RefCounted
## Graybox building helpers. Everything in the prototype is made of primitives,
## so real models can replace them later without touching gameplay code.
## When `collide` is true the parent MUST be a CollisionObject3D (StaticBody3D etc.).

static var _mats: Dictionary = {}


static func mat(color: Color, roughness: float = 0.9, emission_energy: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [color.to_html(true), roughness, emission_energy]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	if color.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission_energy
	_mats[key] = m
	return m


static func _finish(mi: MeshInstance3D, parent: Node3D, pos: Vector3, rot_deg: Vector3, color: Color, shadows: bool, emission: float) -> void:
	mi.material_override = mat(color, 0.85, emission)
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)


static func box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, collide: bool = false,
		rot_deg: Vector3 = Vector3.ZERO, shadows: bool = true, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	_finish(mi, parent, pos, rot_deg, color, shadows, emission)
	if collide:
		var s := BoxShape3D.new()
		s.size = size
		add_shape(parent, s, pos, rot_deg)
	return mi


static func cyl(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color, collide: bool = false,
		rot_deg: Vector3 = Vector3.ZERO, top_radius: float = -1.0, shadows: bool = true, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.bottom_radius = radius
	m.top_radius = radius if top_radius < 0.0 else top_radius
	m.height = height
	m.radial_segments = 14
	m.rings = 1
	mi.mesh = m
	_finish(mi, parent, pos, rot_deg, color, shadows, emission)
	if collide:
		var s := CylinderShape3D.new()
		s.radius = maxf(radius, m.top_radius)
		s.height = height
		add_shape(parent, s, pos, rot_deg)
	return mi


static func sphere(parent: Node3D, radius: float, pos: Vector3, color: Color, collide: bool = false,
		height: float = -1.0, shadows: bool = true, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0 if height < 0.0 else height
	m.radial_segments = 16
	m.rings = 8
	mi.mesh = m
	_finish(mi, parent, pos, Vector3.ZERO, color, shadows, emission)
	if collide:
		var s := SphereShape3D.new()
		s.radius = minf(radius, m.height * 0.5)
		add_shape(parent, s, pos, Vector3.ZERO)
	return mi


static func add_shape(body: Node3D, shape: Shape3D, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	cs.rotation_degrees = rot_deg
	body.add_child(cs)
	return cs


static func label(parent: Node3D, text: String, pos: Vector3, font_size: int = 64, color: Color = Color.WHITE,
		rot_deg: Vector3 = Vector3.ZERO, pixel_size: float = 0.01) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_size
	l.pixel_size = pixel_size
	l.modulate = color
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	l.rotation_degrees = rot_deg
	parent.add_child(l)
	return l


static func static_body(parent: Node3D, node_name: String, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = node_name
	b.collision_layer = Layers.WORLD
	b.collision_mask = 0
	b.position = pos
	b.rotation_degrees = rot_deg
	parent.add_child(b)
	return b
