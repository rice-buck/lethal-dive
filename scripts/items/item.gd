class_name Item
extends RigidBody3D
## A physical item: scrap to sell, or equipment (Flare extends this).
## States: WORLD (loose physics object), HELD (in a player's inventory), STOWED (frozen in the bell or cargo deck).
## Co-op note: `uid` is the stable network id; state changes go through the methods below.

enum State { WORLD, HELD, STOWED }

var item_id := ""
var display_name := ""
var value := 0
var weight := 1.0
var volume := 1
var two_handed := false
var is_scrap := true
var uid := 0
var state: State = State.WORLD
var size := Vector3(0.3, 0.3, 0.3)
var container: Node = null      # bell / boat cargo that currently stows this item
var vseed := 0                  # the seed its value + look were rolled from (co-op: clients rebuild it from this)
var net_dirty := false          # host: placement/state changed, tell the clients
var net_target := Transform3D() # client: where the host says this loose item is
var net_has_target := false
var _net_seen := false

var _shape: CollisionShape3D
var _visual: Node3D
var _scan_label: Label3D
var _marker_label: Label3D
var _scan_time := 0.0
var _color := Color.WHITE
var _mat_kind := "plastic"
var _mesh_inst: MeshInstance3D
var _motes: GPUParticles3D

static var _mats: Dictionary = {}


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	# Every item rolls from its own seed, so a co-op client can build the identical item.
	if vseed == 0:
		vseed = rng.randi() | 1
	var own := RandomNumberGenerator.new()
	own.seed = vseed
	rng = own
	item_id = id
	display_name = str(def["name"])
	value = rng.randi_range(int(def["min"]), int(def["max"]))
	weight = float(def["weight"])
	volume = int(def["volume"])
	two_handed = bool(def["two_handed"])
	is_scrap = bool(def["scrap"])
	size = def["size"]
	_color = def["color"]
	uid = GameState.next_uid()
	name = "%s_%d" % [id, uid]

	collision_layer = Layers.ITEMS
	collision_mask = Layers.WORLD | Layers.ITEMS
	mass = maxf(weight * 0.45, 0.3)
	continuous_cd = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	add_to_group("items")

	_shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	_shape.shape = bs
	add_child(_shape)

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var kit := MeshKit.new()
	_build_visual(kit, str(def["shape"]))
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = kit.commit()
	_mat_kind = str(def.get("mat", "plastic"))
	mi.material_override = Item.material_for(_mat_kind)
	_visual.add_child(mi)
	_mesh_inst = mi

	if is_scrap:
		_build_attention()
	_scan_label = _make_tag(Color(0.45, 1.0, 0.55))
	_marker_label = _make_tag(Color(1.0, 0.6, 0.15))


## No scanner: loose scrap gives itself away with a few faint golden motes drifting up off it
## (subtle: you notice them in the dark, you don't see them across a room).
func _build_attention() -> void:
	_motes = attention_fx(size)
	_motes.position = Vector3(0, size.y * 0.3, 0)
	add_child(_motes)


## The motes, as a reusable effect (the anglerfish's lure uses exactly the same one).
static func attention_fx(sz: Vector3) -> GPUParticles3D:
	var g := GPUParticles3D.new()
	g.name = "Motes"
	g.amount = 11
	g.lifetime = 3.2
	g.preprocess = 3.0
	g.randomness = 0.6
	g.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(maxf(sz.x, 0.15), maxf(sz.y, 0.1), maxf(sz.z, 0.15)) * 0.55
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 70.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.1
	pm.gravity = Vector3(0, 0.03, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.15
	pm.turbulence_noise_scale = 2.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.25, Color(1, 1, 1, 1))
	ramp.add_point(0.7, Color(1, 1, 1, 0.8))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	g.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.075, 0.075)
	qm.material = Shaders.mote()
	g.draw_pass_1 = qm
	g.visibility_aabb = AABB(Vector3(-1.5, -1.0, -1.5), Vector3(3.0, 3.5, 3.0))
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return g


func _update_attention() -> void:
	if _motes == null:
		return
	_motes.emitting = state == State.WORLD and global_position.y < Balance.WATER_Y


func _make_tag(color: Color) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0015
	l.font_size = 28
	l.outline_size = 8
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = Vector3(0, size.y * 0.5 + 0.25, 0)
	l.visible = false
	add_child(l)
	return l


# ------------------------------------------------------------------ physics

func _physics_process(_delta: float) -> void:
	if state != State.WORLD:
		return
	if Net.is_client():
		# Clients never simulate loose items: the host sends where they are.
		if not freeze:
			freeze = true
		if net_has_target:
			var xf := global_transform
			if xf.origin.distance_to(net_target.origin) > 3.0:
				global_transform = net_target
			else:
				global_transform = xf.interpolate_with(net_target, clampf(_delta * 15.0, 0.0, 1.0))
			if xf.origin.distance_to(net_target.origin) < 0.002:
				net_has_target = false
		return
	if global_position.y < Balance.WATER_Y:
		# Underwater: slow sinking, heavy things sink faster.
		gravity_scale = clampf(0.12 + weight / 150.0, 0.12, 0.8)
		linear_damp = 2.5
		angular_damp = 2.5
	else:
		gravity_scale = 1.0
		linear_damp = 0.1
		angular_damp = 0.5


func _process(delta: float) -> void:
	_update_attention()
	if _scan_time > 0.0:
		_scan_time -= delta
		if _scan_time <= 0.0 or state == State.HELD:
			_scan_label.visible = false
	var show_marker := Dev.show_markers and is_scrap and state != State.HELD and not _scan_label.visible
	if show_marker != _marker_label.visible:
		_marker_label.visible = show_marker
		_marker_label.text = "◆ $%d" % value


func show_scan(seconds: float) -> void:
	_scan_time = seconds
	if is_scrap:
		_scan_label.text = "%s\n$%d" % [display_name, value]
	else:
		_scan_label.text = display_name
	_scan_label.visible = true


# ------------------------------------------------------------------ state changes

## Remove from whatever bell/cargo slot holds it.
func detach() -> void:
	if container != null and is_instance_valid(container) and container.has_method("release_item"):
		container.call("release_item", self)
	container = null


func on_picked_up(holder: Node3D) -> void:
	detach()
	net_dirty = true
	state = State.HELD
	freeze = true
	_shape.set_deferred("disabled", true)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_scan_label.visible = false
	_move_to(holder)
	transform = Transform3D.IDENTITY


## Held items: the physics body stays hidden in the player's stash; only the visual model is
## moved onto the diver's hand so it is locked to the camera with no physics lag.
func show_in_hand(holder: Node3D) -> void:
	if _visual.get_parent() != holder:
		_visual.reparent(holder, false)
	var biggest := maxf(size.x, maxf(size.y, size.z))
	var fit := clampf((0.55 if two_handed else 0.24) / biggest, 0.35, 1.0)
	_visual.transform = Transform3D(Basis.from_euler(Vector3(0.0, 0.5, 0.0)).scaled(Vector3.ONE * fit), Vector3.ZERO)
	if has_method("hand_pose"):
		_visual.transform = call("hand_pose")
	_visual.visible = true
	_mesh_inst.material_override = Item.material_for(_mat_kind, true)


func hide_from_hand() -> void:
	if _visual.get_parent() != self:
		_visual.reparent(self, false)
	_visual.transform = Transform3D.IDENTITY
	_mesh_inst.material_override = Item.material_for(_mat_kind)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if is_instance_valid(_visual) and _visual.get_parent() != self:
			_visual.queue_free()
		if Net.is_host() and Net.is_online():
			Coop.item_gone(uid)
	elif what == NOTIFICATION_ENTER_TREE and not _net_seen:
		_net_seen = true
		if Net.is_host() and Net.is_online():
			Coop.item_new(self)


## Host: something about this item changed that clients should see.
func net_touch() -> void:
	net_dirty = true


## Item-specific state for co-op (flare lit, battery, spears...). Override in subclasses.
func net_extra() -> Dictionary:
	return {}


func net_apply_extra(_d: Dictionary) -> void:
	pass


func on_dropped(world_parent: Node3D, xform: Transform3D, vel: Vector3) -> void:
	hide_from_hand()
	net_dirty = true
	state = State.WORLD
	_move_to(world_parent)
	global_transform = xform
	_shape.set_deferred("disabled", false)
	freeze = Net.is_client()
	if not freeze:
		linear_velocity = vel


func stow_into(new_container: Node, parent: Node3D, local_pos: Vector3) -> void:
	hide_from_hand()
	net_dirty = true
	container = new_container
	state = State.STOWED
	freeze = true
	_shape.set_deferred("disabled", false)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_move_to(parent)
	transform = Transform3D(Basis.from_euler(Vector3(0.0, randf() * TAU, 0.0)), local_pos)


func _move_to(parent: Node3D) -> void:
	if get_parent() == parent:
		return
	if get_parent() == null:
		parent.add_child(self)
	else:
		reparent(parent, false)


func get_inspect_text() -> String:
	return "Item: %s  [%s]\nuid %d   state %s\nvalue $%d   weight %.1f lb   volume %d%s%s" % [
		display_name, item_id, uid, State.keys()[state], value, weight, volume,
		"   TWO-HANDED" if two_handed else "", "" if is_scrap else "   (equipment)"]


# ------------------------------------------------------------------ looks

static func material_for(kind: String, held: bool = false) -> StandardMaterial3D:
	var key := kind + ("|held" if held else "")
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match kind:
		"porcelain":
			m.roughness = 0.12
		"metal":
			m.roughness = 0.32
			m.metallic = 0.85
		"gold":
			m.roughness = 0.18
			m.metallic = 1.0
		"glass":
			m.roughness = 0.04
			m.metallic = 0.1
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		"wood":
			m.roughness = 0.85
		"fabric":
			m.roughness = 0.95
		_:
			m.roughness = 0.45
	if not held:
		m.next_pass = Shaders.glint()
	_mats[key] = m
	return m


## Little "pop" when an item lands in your hand.
func pop() -> void:
	var target := _visual.scale
	_visual.scale = target * 0.45
	var tw := create_tween()
	tw.tween_property(_visual, "scale", target, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _x(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, s: Vector3 = Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)).scaled_local(s), pos)


func _barnacles(k: MeshKit, n: int, half: Vector3, y_min: float) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = uid * 31 + n
	for i in n:
		var face := r.randi() % 3
		var p := Vector3(r.randf_range(-half.x, half.x), r.randf_range(y_min, half.y), r.randf_range(-half.z, half.z))
		var nrm := Vector3.UP
		if face == 0:
			p.y = half.y
		elif face == 1:
			p.x = half.x * (1.0 if r.randf() < 0.5 else -1.0)
			nrm = Vector3(signf(p.x), 0, 0)
		else:
			p.z = half.z * (1.0 if r.randf() < 0.5 else -1.0)
			nrm = Vector3(0, 0, signf(p.z))
		var sz := r.randf_range(0.012, 0.024)
		var g := r.randf_range(0.75, 0.92)
		k.cylinder(sz, sz * 0.45, sz * 0.9, Transform3D(MeshKit.basis_y(nrm), p + nrm * sz * 0.4), Color(g, g, g * 0.95), 6)


func _build_visual(k: MeshKit, shape: String) -> void:
	var c := _color
	var black := Color(0.03, 0.03, 0.03)
	match shape:
		"duck":
			k.sphere(0.14, _x(Vector3(0, -0.05, 0.02), Vector3.ZERO, Vector3(1.0, 0.72, 1.2)), c, 7, 14)
			k.cylinder(0.065, 0.0, 0.11, _x(Vector3(0, 0.0, 0.17), Vector3(60, 0, 0)), c, 10)
			k.sphere(0.088, _x(Vector3(0, 0.075, -0.08)), c, 7, 14)
			k.sphere(0.042, _x(Vector3(0, 0.055, -0.162), Vector3.ZERO, Vector3(1.25, 0.5, 1.4)), Color(1.0, 0.45, 0.08), 4, 10)
			for sx in [-1.0, 1.0]:
				k.sphere(0.015, _x(Vector3(float(sx) * 0.045, 0.1, -0.138)), black, 3, 6)
				k.sphere(0.005, _x(Vector3(float(sx) * 0.043, 0.106, -0.152)), Color.WHITE, 2, 4)
				k.sphere(0.07, _x(Vector3(float(sx) * 0.1, -0.03, 0.04), Vector3.ZERO, Vector3(0.45, 0.6, 1.0)), c.darkened(0.08), 4, 8)
		"mug":
			var white := c
			k.lathe([Vector2(0.0, -0.09), Vector2(0.076, -0.09), Vector2(0.082, 0.085), Vector2(0.07, 0.092), Vector2(0.066, -0.07), Vector2(0.0, -0.07)],
				18, Transform3D.IDENTITY, white, [white, white, white, white, Color(0.75, 0.72, 0.68), Color(0.3, 0.18, 0.08)])
			k.cylinder(0.0825, 0.0835, 0.04, _x(Vector3(0, 0.02, 0)), Color(0.85, 0.12, 0.18), 18, false)
			k.torus(0.045, 0.013, _x(Vector3(0.09, -0.005, 0), Vector3(90, 0, 0)), white, 14, 6)
			_barnacles(k, 5, Vector3(0.08, 0.09, 0.08), -0.08)
		"toilet":
			var w := c
			k.lathe([Vector2(0.17, -0.4), Vector2(0.12, -0.26), Vector2(0.15, -0.12)], 18, _x(Vector3.ZERO, Vector3.ZERO, Vector3(1, 1, 1.2)), w, [], true, false)
			k.lathe([Vector2(0.15, -0.12), Vector2(0.24, 0.02), Vector2(0.26, 0.1), Vector2(0.2, 0.12), Vector2(0.15, 0.0), Vector2(0.0, -0.06)],
				20, _x(Vector3(0, 0, -0.05), Vector3.ZERO, Vector3(1, 1, 1.25)), w, [w, w, w, w, w, Color(0.25, 0.42, 0.4)])
			k.torus(0.22, 0.03, _x(Vector3(0, 0.13, -0.05), Vector3.ZERO, Vector3(1, 1, 1.25)), w.darkened(0.05), 20, 6)
			k.cylinder(0.24, 0.24, 0.025, _x(Vector3(0, 0.34, 0.2), Vector3(-80, 0, 0), Vector3(1, 1, 1.2)), w, 20)
			k.box(Vector3(0.48, 0.36, 0.17), _x(Vector3(0, 0.2, 0.31)), w)
			k.box(Vector3(0.5, 0.04, 0.19), _x(Vector3(0, 0.4, 0.31)), w.darkened(0.04))
			k.rod(Vector3(0.18, 0.33, 0.21), Vector3(0.1, 0.33, 0.21), 0.012, 0.012, Color(0.75, 0.75, 0.78), 6)
			k.box(Vector3(0.2, 0.15, 0.01), _x(Vector3(-0.1, -0.2, -0.12)), Color(0.45, 0.5, 0.3))
			_barnacles(k, 14, Vector3(0.25, 0.4, 0.38), -0.35)
		"doll":
			var dress := c
			k.lathe([Vector2(0.12, -0.25), Vector2(0.1, -0.12), Vector2(0.065, 0.0), Vector2(0.05, 0.06)], 16, Transform3D.IDENTITY, dress, [], true, true)
			k.torus(0.118, 0.012, _x(Vector3(0, -0.24, 0)), Color(0.95, 0.93, 0.88), 16, 4)
			var skin := Color(0.97, 0.92, 0.88)
			for sx in [-1.0, 1.0]:
				k.rod(Vector3(float(sx) * 0.05, 0.04, 0), Vector3(float(sx) * 0.1, -0.08, -0.03), 0.018, 0.014, dress, 6)
				k.sphere(0.02, _x(Vector3(float(sx) * 0.1, -0.09, -0.03)), skin, 3, 6)
			k.sphere(0.078, _x(Vector3(0, 0.13, 0)), skin, 7, 14)
			k.sphere(0.084, _x(Vector3(0, 0.155, 0.012), Vector3.ZERO, Vector3(1.0, 0.8, 1.0)), Color(0.35, 0.2, 0.08), 5, 12)
			k.sphere(0.014, _x(Vector3(0.028, 0.135, -0.07)), black, 3, 6)
			k.sphere(0.014, _x(Vector3(-0.028, 0.135, -0.07)), black, 3, 6)
			k.sphere(0.012, _x(Vector3(0.042, 0.11, -0.064)), Color(0.95, 0.55, 0.55), 2, 5)
			k.sphere(0.012, _x(Vector3(-0.042, 0.11, -0.064)), Color(0.95, 0.55, 0.55), 2, 5)
			k.box(Vector3(0.02, 0.006, 0.005), _x(Vector3(0, 0.1, -0.076)), Color(0.7, 0.1, 0.1))
			k.box(Vector3(0.004, 0.07, 0.004), _x(Vector3(0.02, 0.14, -0.076), Vector3(0, 0, 25)), Color(0.25, 0.22, 0.2))   # crack
		"ships_bell":
			var brass := c
			var patina := Color(0.35, 0.6, 0.5)
			var prof := [Vector2(0.245, -0.26), Vector2(0.235, -0.22), Vector2(0.18, -0.13), Vector2(0.145, 0.0), Vector2(0.135, 0.14), Vector2(0.1, 0.2), Vector2(0.0, 0.22)]
			k.lathe(prof, 22, Transform3D.IDENTITY, brass, [brass, brass.darkened(0.1), brass.lerp(patina, 0.4), brass, brass.lerp(patina, 0.25), brass, brass])
			k.cylinder(0.24, 0.24, 0.005, _x(Vector3(0, -0.258, 0)), Color(0.08, 0.07, 0.06), 22, true)
			k.torus(0.06, 0.018, _x(Vector3(0, 0.27, 0), Vector3(0, 0, 90)), brass.darkened(0.15), 12, 6)
			k.sphere(0.045, _x(Vector3(0, -0.2, 0)), Color(0.3, 0.25, 0.18), 4, 8)
			_barnacles(k, 7, Vector3(0.16, 0.18, 0.16), -0.05)
		"porthole":
			var brass := c
			var patina := Color(0.35, 0.6, 0.5)
			k.torus(0.18, 0.04, _x(Vector3.ZERO, Vector3(90, 0, 0)), brass, 24, 8)
			k.torus(0.15, 0.02, _x(Vector3(0, 0, 0.035), Vector3(90, 0, 0)), brass.lerp(patina, 0.35), 24, 6)
			k.cylinder(0.15, 0.15, 0.012, _x(Vector3(0, 0, 0.03), Vector3(90, 0, 0)), Color(0.35, 0.5, 0.45, 0.6), 20)
			for i in 6:
				var a := TAU * float(i) / 6.0
				k.sphere(0.018, _x(Vector3(cos(a) * 0.18, sin(a) * 0.18, -0.035)), brass.darkened(0.2), 3, 6)
			k.box(Vector3(0.08, 0.05, 0.06), _x(Vector3(0.22, 0, 0.02)), brass.darkened(0.1))
			k.box(Vector3(0.05, 0.12, 0.05), _x(Vector3(-0.21, 0, 0)), brass.darkened(0.15))
			_barnacles(k, 6, Vector3(0.2, 0.2, 0.05), -0.2)
		"pocketwatch":
			var gold := c
			k.cylinder(0.06, 0.06, 0.022, Transform3D.IDENTITY, gold, 20)
			k.cylinder(0.052, 0.052, 0.004, _x(Vector3(0, 0.012, 0)), Color(0.92, 0.9, 0.82), 20, false)
			k.box(Vector3(0.004, 0.003, 0.035), _x(Vector3(0.0, 0.015, -0.015), Vector3(0, 25, 0)), black)
			k.box(Vector3(0.003, 0.003, 0.045), _x(Vector3(0.008, 0.016, 0.0), Vector3(0, -70, 0)), black)
			k.cylinder(0.01, 0.01, 0.018, _x(Vector3(0, 0, -0.068), Vector3(90, 0, 0)), gold.darkened(0.1), 8)
			k.torus(0.016, 0.004, _x(Vector3(0, 0, -0.086), Vector3(0, 0, 90)), gold, 10, 4)
			for i in 6:
				k.torus(0.008, 0.002, _x(Vector3(0.01 * i, 0, -0.1 - 0.012 * i), Vector3(0, 0, 90 * (i % 2))), gold.darkened(0.15), 6, 3)
		"wheel":
			var wood := c
			var brass2 := Color(0.75, 0.58, 0.25)
			k.torus(0.38, 0.035, _x(Vector3.ZERO, Vector3(90, 0, 0)), wood, 28, 8)
			k.cylinder(0.09, 0.09, 0.12, _x(Vector3.ZERO, Vector3(90, 0, 0)), brass2, 14)
			for i in 8:
				var a := TAU * float(i) / 8.0
				var d := Vector3(cos(a), sin(a), 0)
				k.rod(d * 0.06, d * 0.5, 0.022, 0.018, wood.darkened(0.1), 6)
				k.lathe([Vector2(0.0, 0.0), Vector2(0.028, 0.02), Vector2(0.022, 0.06), Vector2(0.032, 0.1), Vector2(0.0, 0.13)], 8,
					Transform3D(MeshKit.basis_y(d), d * 0.5), wood)
			_barnacles(k, 8, Vector3(0.35, 0.35, 0.03), -0.35)
		"bottle":
			var glass := c
			k.lathe([Vector2(0.0, -0.17), Vector2(0.05, -0.168), Vector2(0.055, -0.15), Vector2(0.055, 0.05), Vector2(0.03, 0.1), Vector2(0.02, 0.13), Vector2(0.023, 0.155)],
				16, Transform3D.IDENTITY, glass)
			k.cylinder(0.019, 0.021, 0.045, _x(Vector3(0, 0.175, 0)), Color(0.55, 0.38, 0.2), 10)
			k.cylinder(0.026, 0.026, 0.16, _x(Vector3(0, -0.06, 0)), Color(0.93, 0.86, 0.66), 10)
			k.torus(0.027, 0.004, _x(Vector3(0, -0.06, 0)), Color(0.7, 0.1, 0.1), 10, 4)
		"tooth":
			var gold := c
			k.sphere(0.055, _x(Vector3(0, 0.015, 0), Vector3.ZERO, Vector3(1.0, 0.75, 0.95)), gold, 6, 12)
			for i in 4:
				var a := TAU * float(i) / 4.0 + 0.6
				k.sphere(0.022, _x(Vector3(cos(a) * 0.025, 0.05, sin(a) * 0.025)), gold, 3, 6)
			k.cylinder(0.022, 0.006, 0.07, _x(Vector3(0.022, -0.045, 0), Vector3(0, 0, -8)), gold.darkened(0.1), 8)
			k.cylinder(0.022, 0.006, 0.07, _x(Vector3(-0.022, -0.045, 0), Vector3(0, 0, 8)), gold.darkened(0.1), 8)
		"laptop":
			var body_c := c
			k.box(Vector3(0.42, 0.028, 0.3), _x(Vector3(0, -0.12, 0)), body_c)
			for row in 4:
				for col in 10:
					k.box(Vector3(0.03, 0.006, 0.028), _x(Vector3(-0.17 + col * 0.038, -0.103, -0.11 + row * 0.04)), Color(0.12, 0.12, 0.14))
			k.box(Vector3(0.12, 0.004, 0.07), _x(Vector3(0, -0.105, 0.06 + 0.0)), body_c.darkened(0.15))
			var hinge := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-18.0)), Vector3(0, -0.106, 0.15))
			k.box(Vector3(0.42, 0.29, 0.02), hinge * Transform3D(Basis(), Vector3(0, 0.145, 0)), body_c)
			k.box(Vector3(0.38, 0.24, 0.004), hinge * Transform3D(Basis(), Vector3(0, 0.15, -0.012)), Color(0.04, 0.09, 0.12))
			k.box(Vector3(0.002, 0.2, 0.002), hinge * Transform3D(Basis(Vector3.FORWARD, 0.6), Vector3(0.05, 0.16, -0.015)), Color(0.6, 0.7, 0.75))
			k.box(Vector3(0.002, 0.12, 0.002), hinge * Transform3D(Basis(Vector3.FORWARD, -0.9), Vector3(0.08, 0.14, -0.015)), Color(0.6, 0.7, 0.75))
			_barnacles(k, 10, Vector3(0.2, -0.105, 0.14), -0.13)
		"head":
			var skin := c
			k.sphere(0.1, _x(Vector3(0, 0.07, 0), Vector3.ZERO, Vector3(1.0, 1.3, 1.08)), skin, 8, 14)
			k.sphere(0.022, _x(Vector3(0, 0.06, -0.105), Vector3.ZERO, Vector3(0.8, 1.4, 1.0)), skin, 3, 6)
			k.sphere(0.022, _x(Vector3(0.035, 0.1, -0.092)), skin.darkened(0.12), 3, 6)
			k.sphere(0.022, _x(Vector3(-0.035, 0.1, -0.092)), skin.darkened(0.12), 3, 6)
			k.cylinder(0.05, 0.055, 0.12, _x(Vector3(0, -0.1, 0)), skin, 12)
			k.cylinder(0.085, 0.09, 0.03, _x(Vector3(0, -0.18, 0)), Color(0.12, 0.12, 0.12), 14)
			_barnacles(k, 6, Vector3(0.08, 0.17, 0.08), 0.0)
		"hat":
			var navy := c
			k.lathe([Vector2(0.13, -0.045), Vector2(0.14, 0.02), Vector2(0.175, 0.06), Vector2(0.165, 0.078), Vector2(0.0, 0.088)], 20, Transform3D.IDENTITY,
				Color(0.95, 0.95, 0.93), [Color(0.95, 0.95, 0.93), Color(0.95, 0.95, 0.93), Color(0.95, 0.95, 0.93), Color(0.9, 0.9, 0.88), Color(0.95, 0.95, 0.93)])
			k.cylinder(0.133, 0.135, 0.045, _x(Vector3(0, -0.025, 0)), navy, 20)
			var visor: Array = []
			for i in 9:
				var a := PI * float(i) / 8.0
				visor.append(Vector2(cos(a) * 0.15, -sin(a) * 0.1))
			k.slab(visor, 0.01, _x(Vector3(0, -0.045, -0.06), Vector3(90 - 12, 0, 0)), Color(0.04, 0.04, 0.05))
			k.sphere(0.022, _x(Vector3(0, -0.02, -0.136), Vector3.ZERO, Vector3(1.4, 1.0, 0.5)), Color(1.0, 0.8, 0.25), 3, 8)
			k.rod(Vector3(-0.1, -0.045, -0.13), Vector3(0.1, -0.045, -0.13), 0.006, 0.006, Color(1.0, 0.8, 0.25), 4)
		"chest":
			var wood := c
			var band := Color(0.25, 0.23, 0.2)
			var gold := Color(0.9, 0.72, 0.2)
			k.box(Vector3(0.8, 0.4, 0.55), _x(Vector3(0, -0.1, 0)), wood)
			for i in 3:
				k.box(Vector3(0.805, 0.008, 0.555), _x(Vector3(0, -0.22 + i * 0.12, 0)), wood.darkened(0.35))
			k.cylinder(0.275, 0.275, 0.8, _x(Vector3(0, 0.1, 0), Vector3(0, 0, 90)), wood.darkened(0.1), 16)
			for bx in [-0.25, 0.25]:
				k.torus(0.28, 0.015, _x(Vector3(float(bx), 0.1, 0), Vector3(0, 0, 90)), band, 18, 4)
				k.box(Vector3(0.05, 0.4, 0.565), _x(Vector3(float(bx), -0.1, 0)), band)
			k.box(Vector3(0.1, 0.12, 0.03), _x(Vector3(0, 0.06, -0.285)), gold)
			k.cylinder(0.018, 0.018, 0.04, _x(Vector3(0, 0.03, -0.3), Vector3(90, 0, 0)), Color(0.1, 0.08, 0.05), 8)
			for i in 5:
				var a := float(i) * 1.3
				k.cylinder(0.035, 0.035, 0.008, _x(Vector3(-0.3 + i * 0.13, -0.3, -0.33 - sin(a) * 0.04), Vector3(cos(a) * 30.0, 0, sin(a) * 20.0)), gold, 10)
			_barnacles(k, 16, Vector3(0.4, 0.38, 0.28), -0.25)
		"flippers":
			for sx in [-1.0, 1.0]:
				var fx := float(sx) * 0.09
				k.box(Vector3(0.1, 0.07, 0.2), _x(Vector3(fx, 0.0, 0.18)), Color(0.08, 0.08, 0.09))          # foot pocket
				k.slab([Vector2(-0.06, 0.0), Vector2(0.06, 0.0), Vector2(0.09, 0.42), Vector2(0.0, 0.46), Vector2(-0.09, 0.42)], 0.012,
					_x(Vector3(fx, -0.02, 0.1), Vector3(-90, 0, 0)), c, c.darkened(0.35))
				k.box(Vector3(0.012, 0.016, 0.36), _x(Vector3(fx - 0.055, -0.01, -0.08)), c.darkened(0.4))   # rails
				k.box(Vector3(0.012, 0.016, 0.36), _x(Vector3(fx + 0.055, -0.01, -0.08)), c.darkened(0.4))
		"tank":
			var hh := size.y * 0.5
			k.lathe([Vector2(0.0, -hh), Vector2(size.x * 0.46, -hh), Vector2(size.x * 0.5, -hh + 0.04), Vector2(size.x * 0.5, hh - 0.12),
				Vector2(size.x * 0.38, hh - 0.05), Vector2(0.03, hh - 0.02)], 16, Transform3D.IDENTITY, c)
			k.cylinder(size.x * 0.505, size.x * 0.505, 0.05, _x(Vector3(0, hh - 0.2, 0)), Color(0.95, 0.95, 0.92), 16, false)
			k.cylinder(size.x * 0.505, size.x * 0.505, 0.03, _x(Vector3(0, -hh + 0.12, 0)), Color(0.1, 0.1, 0.1), 16, false)
			k.cylinder(0.03, 0.03, 0.08, _x(Vector3(0, hh + 0.02, 0)), Color(0.6, 0.6, 0.62), 8)              # valve
			k.cylinder(0.04, 0.04, 0.02, _x(Vector3(0.0, hh + 0.05, 0.0), Vector3(90, 0, 0)), Color(0.15, 0.15, 0.15), 10)
		"headlamp":
			k.torus(0.09, 0.012, _x(Vector3(0, -0.02, 0.02)), Color(0.12, 0.12, 0.13), 16, 5)                   # strap
			k.box(Vector3(0.1, 0.07, 0.06), _x(Vector3(0, 0.0, -0.08)), c)                                       # housing
			k.cylinder(0.03, 0.03, 0.012, _x(Vector3(0, 0.0, -0.115), Vector3(90, 0, 0)), Color(0.9, 0.95, 1.0), 12)   # lens
			k.box(Vector3(0.02, 0.012, 0.01), _x(Vector3(0.03, 0.04, -0.08)), Color(0.9, 0.2, 0.1))             # switch
		"speargun":
			var ln := 0.95
			k.rod(Vector3(0, 0.03, 0.42), Vector3(0, 0.03, -ln + 0.42), 0.018, 0.016, c, 8)                      # barrel
			k.box(Vector3(0.04, 0.035, 0.3), _x(Vector3(0, 0.0, 0.3)), c.lightened(0.1))                       # stock
			k.box(Vector3(0.035, 0.14, 0.05), _x(Vector3(0, -0.08, 0.3), Vector3(-15, 0, 0)), Color(0.2, 0.2, 0.2))   # grip
			k.torus(0.03, 0.006, _x(Vector3(0, -0.04, 0.24), Vector3(0, 90, 0)), Color(0.3, 0.3, 0.3), 10, 4)  # trigger guard
			k.box(Vector3(0.05, 0.04, 0.05), _x(Vector3(0, 0.03, -ln + 0.44)), Color(0.25, 0.25, 0.27))         # muzzle
			for sx in [-1.0, 1.0]:
				k.rod(Vector3(0.03 * float(sx), 0.03, -ln + 0.44), Vector3(0.02 * float(sx), 0.06, 0.05), 0.008, 0.008, Color(0.9, 0.35, 0.1), 5)   # bands
			k.box(Vector3(0.03, 0.06, 0.18), _x(Vector3(0.04, 0.0, 0.12)), Color(0.18, 0.18, 0.2))             # quiver
		"spears":
			for i in 6:
				var a := TAU * float(i) / 6.0
				var o := Vector3(cos(a) * 0.025, sin(a) * 0.025, 0)
				k.rod(o + Vector3(0, 0, 0.38), o + Vector3(0, 0, -0.32), 0.007, 0.007, c, 5)
				k.cylinder(0.012, 0.0, 0.06, _x(o + Vector3(0, 0, -0.35), Vector3(-90, 0, 0)), Color(0.85, 0.85, 0.88), 6)
			k.torus(0.04, 0.008, _x(Vector3(0, 0, 0.1), Vector3(90, 0, 0)), Color(0.9, 0.6, 0.1), 10, 4)
			k.torus(0.04, 0.008, _x(Vector3(0, 0, -0.15), Vector3(90, 0, 0)), Color(0.9, 0.6, 0.1), 10, 4)
		"geode":
			# A cracked-open half geode: rough grey-brown rind, the cavity facing up and lined with
			# violet crystal points.
			var rind := c
			k.lathe([Vector2(0.03, -0.13), Vector2(0.11, -0.1), Vector2(0.15, -0.03), Vector2(0.155, 0.02)], 14, _x(Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 1.0, 0.92)), rind, [], true, false)
			k.lathe([Vector2(0.155, 0.02), Vector2(0.13, 0.025)], 14, _x(Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 1.0, 0.92)), Color(0.88, 0.86, 0.84), [], false, false)
			k.lathe([Vector2(0.13, 0.025), Vector2(0.131, 0.026)], 14, _x(Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 1.0, 0.92)), Color(0.32, 0.18, 0.42), [], false, true)
			var gr := RandomNumberGenerator.new()
			gr.seed = 7
			for i in 26:
				var ga := gr.randf() * TAU
				var gd := sqrt(gr.randf()) * 0.11
				var gp := Vector3(cos(ga) * gd, 0.02, sin(ga) * gd * 0.92)
				var tilt := Vector3(cos(ga), 0, sin(ga)) * (gd / 0.11) * 0.7
				var gc := Color(0.55, 0.32, 0.78).lerp(Color(0.92, 0.85, 1.0), gr.randf() * 0.6)
				k.cylinder(0.014, 0.0, gr.randf_range(0.03, 0.06), Transform3D(MeshKit.basis_y((Vector3.UP + tilt).normalized()), gp), gc, 5)
			for i in 6:
				k.rock(0.05, _x(Vector3(cos(i * 1.1) * 0.1, -0.05, sin(i * 1.1) * 0.09)), rind.darkened(0.15), i + 3, 4, 6, 0.3)
		"ammonite":
			# A spiral shell in a slab of stone, standing on edge.
			var stone := Color(0.55, 0.52, 0.46)
			k.slab([Vector2(-0.17, -0.15), Vector2(0.16, -0.16), Vector2(0.18, 0.1), Vector2(0.05, 0.17), Vector2(-0.15, 0.13)], 0.05, _x(Vector3(0, 0, 0.02), Vector3(90, 0, 0)), stone, stone.darkened(0.2))
			var turns := 3.2
			var n_seg := 46
			for i in n_seg:
				var t := float(i) / float(n_seg - 1)
				var ang := t * turns * TAU
				var rr := 0.012 + 0.12 * pow(t, 1.35)
				var thick := 0.008 + 0.034 * pow(t, 1.2)
				var pos := Vector3(cos(ang) * rr, sin(ang) * rr, -0.01)
				var rib := 0.85 + 0.15 * (1.0 if i % 2 == 0 else 0.0)
				k.sphere(thick, Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.8)), pos), c * Color(rib, rib, rib), 4, 6)
		"nugget":
			k.rock(0.06, _x(Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.7, 0.85)), c, 11, 6, 9, 0.35)
			k.rock(0.035, _x(Vector3(0.045, 0.01, 0.02)), c.darkened(0.05), 5, 4, 7, 0.4)
			k.rock(0.03, _x(Vector3(-0.04, -0.005, -0.02)), c.lightened(0.05), 9, 4, 7, 0.4)
		"divelight":
			# Canister dive light: yellow body, black head, cracked lens, a clip and a hank of cord.
			k.cylinder(0.042, 0.042, 0.22, _x(Vector3(0, 0, 0.04), Vector3(90, 0, 0)), c, 14)
			k.cylinder(0.055, 0.05, 0.08, _x(Vector3(0, 0, -0.11), Vector3(90, 0, 0)), Color(0.08, 0.08, 0.09), 14)
			k.cylinder(0.046, 0.046, 0.006, _x(Vector3(0, 0, -0.152), Vector3(90, 0, 0)), Color(0.75, 0.8, 0.82), 14, false)
			for i in 3:
				k.torus(0.043, 0.006, _x(Vector3(0, 0, 0.0 + i * 0.05), Vector3(90, 0, 0)), Color(0.1, 0.1, 0.1), 14, 4)
			k.torus(0.022, 0.005, _x(Vector3(0, 0.05, 0.12)), Color(0.7, 0.72, 0.74), 10, 4)
			k.rod(Vector3(0, 0.0, 0.15), Vector3(0.05, -0.03, 0.2), 0.006, 0.006, Color(0.15, 0.15, 0.15), 5)
		"divecomp":
			# Wrist dive computer: a chunky square face on a cut strap.
			k.box(Vector3(0.07, 0.022, 0.07), _x(Vector3(0, 0.01, 0)), c)
			k.box(Vector3(0.052, 0.003, 0.046), _x(Vector3(0, 0.022, -0.004)), Color(0.5, 0.62, 0.55))
			for i in 4:
				k.box(Vector3(0.01, 0.006, 0.008), _x(Vector3(-0.042 + 0.028 * float(i % 2) * 3.0, 0.012, -0.022 + 0.044 * float(i / 2))), Color(0.6, 0.6, 0.62))
			k.box(Vector3(0.04, 0.005, 0.13), _x(Vector3(0, 0.0, 0.0), Vector3(0, 0, 0)), Color(0.08, 0.08, 0.09))
			k.box(Vector3(0.012, 0.004, 0.004), _x(Vector3(-0.012, 0.024, -0.01)), Color(0.05, 0.06, 0.05))
			k.box(Vector3(0.004, 0.004, 0.012), _x(Vector3(0.01, 0.024, 0.0)), Color(0.05, 0.06, 0.05))
		"reel":
			# Cave reel: a black frame with a handle, the spool of line sits in the middle (GuideReel).
			k.torus(0.075, 0.008, _x(Vector3(-0.03, 0, 0), Vector3(0, 0, 90)), c, 16, 4)
			k.torus(0.075, 0.008, _x(Vector3(0.03, 0, 0), Vector3(0, 0, 90)), c, 16, 4)
			k.rod(Vector3(-0.035, 0, 0), Vector3(0.035, 0, 0), 0.012, 0.012, Color(0.4, 0.4, 0.42), 6)
			k.box(Vector3(0.07, 0.11, 0.016), _x(Vector3(0, -0.12, 0.0)), c)
			k.rod(Vector3(0, -0.06, 0), Vector3(0, -0.18, 0), 0.016, 0.016, Color(0.2, 0.2, 0.22), 8)
			k.rod(Vector3(0.045, 0.04, 0.04), Vector3(0.045, 0.04, 0.075), 0.008, 0.008, Color(0.85, 0.85, 0.88), 6)
			k.torus(0.016, 0.004, _x(Vector3(0, 0.09, 0)), Color(0.75, 0.75, 0.78), 10, 4)
		"flare":
			k.cylinder(0.032, 0.032, 0.26, _x(Vector3(0, -0.02, 0)), c, 12)
			k.cylinder(0.0325, 0.0325, 0.06, _x(Vector3(0, -0.04, 0)), Color(1.0, 0.82, 0.1), 12, false)
			k.cylinder(0.034, 0.034, 0.04, _x(Vector3(0, -0.15, 0)), Color(0.1, 0.1, 0.1), 12)
		_:
			k.box(size, Transform3D.IDENTITY, c)
