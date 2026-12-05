class_name Spear
extends Node3D
## A fired spear. Flies fast, slows in the water, then sinks.
## Hits scrap -> reels it back to the diver on a line. Hits a monster -> damages it (on_speared).
## Hits rock -> sticks, and can be pulled out again with E for the spear gun.

enum S { FLYING, REELING, STUCK, SINKING, IN_MONSTER }

var world: World
var gun: SpearGun
var state: S = S.FLYING
var _vel := Vector3.ZERO
var _t := 0.0
var _item: Item
var _rope: MeshInstance3D
var _mat: StandardMaterial3D
## Who fired it (their spear gun, their rope, they reel the catch in).
var shooter: Player
## Co-op: every spear has an id so the clients' copies can follow what the host's does.
var sid := 0
var cosmetic := false            # a client's copy: flies, but the host decides what it hits
static var _next_sid := 1


func launch(w: World, from_gun: SpearGun, from: Vector3, dir: Vector3, who: Player = null) -> void:
	world = w
	gun = from_gun
	shooter = who if who != null else w.player
	if not cosmetic:
		sid = _next_sid
		_next_sid += 1
		if w.coop != null:
			w.coop.fx("spear", [sid, from, dir, shooter.peer_id, from_gun.uid if from_gun != null else 0])
	if w.coop != null:
		w.coop.spears[sid] = self
	name = "Spear"
	top_level = true
	_mat = Item.material_for("metal", true)
	var k := MeshKit.new()
	k.rod(Vector3(0, 0, 0.45), Vector3(0, 0, -0.4), 0.007, 0.007, Color(0.75, 0.76, 0.78), 5)
	k.cylinder(0.016, 0.0, 0.08, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.44)), Color(0.9, 0.9, 0.92), 6)
	for sx in [-1.0, 1.0]:
		k.rod(Vector3(0, 0, -0.36), Vector3(0.025 * float(sx), 0, -0.3), 0.004, 0.003, Color(0.8, 0.8, 0.82), 3)   # barbs
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_rope = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.004
	cm.bottom_radius = 0.004
	cm.height = 1.0
	cm.radial_segments = 4
	cm.rings = 1
	_rope.mesh = cm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.9, 0.85, 0.7)
	_rope.material_override = rm
	_rope.top_level = true
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rope)
	global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD), from)
	_vel = dir * Balance.SPEAR_SPEED


func _physics_process(delta: float) -> void:
	if world == null or world.player == null:
		return
	if shooter == null or not is_instance_valid(shooter):
		shooter = world.player
	_t += delta
	match state:
		S.FLYING:
			if cosmetic:
				_fly_cosmetic(delta)
			else:
				_fly(delta)
		S.REELING:
			_reel(delta)
		S.SINKING:
			global_position += Vector3(0, -0.6, 0) * delta
			if _t > 4.0:
				queue_free()
		S.IN_MONSTER:
			if _t > 6.0:
				queue_free()
	_update_rope()


func _fly(delta: float) -> void:
	if _t > Balance.SPEAR_RANGE_TIME:
		_vel *= pow(0.02, delta)   # loses power fast
	_vel.y -= 1.2 * delta
	var from := global_position
	var to := from + _vel * delta
	var tip := _vel.normalized() * 0.45
	# Morays have no physics body: ask them directly.
	for m in get_tree().get_nodes_in_group("monsters"):
		if m.has_method("spear_test") and bool(m.call("spear_test", from + tip, to + tip)):
			_hit_monster(m, to)
			return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from + tip, to + tip, Layers.WORLD | Layers.ITEMS | Layers.CREATURES, [shooter.get_rid()])
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		var hp: Vector3 = hit["position"]
		if col is Item and (col as Item).state == Item.State.WORLD:
			_start_reel(col as Item, hp)
		elif col != null and col.has_method("on_speared"):
			_hit_monster(col, hp)
		else:
			_stick(hp - tip, hit["normal"])
		return
	global_position = to
	if _vel.length() > 0.5:
		look_at(global_position + _vel, Vector3.UP if absf(_vel.normalized().y) < 0.98 else Vector3.FORWARD)
	if _vel.length() < 1.0:
		state = S.SINKING
		_t = 0.0
		_tell_clients(S.SINKING, global_position, 0)


## A client's copy in flight: just the arc (the host says where it ends up).
func _fly_cosmetic(delta: float) -> void:
	if _t > Balance.SPEAR_RANGE_TIME:
		_vel *= pow(0.02, delta)
	_vel.y -= 1.2 * delta
	global_position += _vel * delta
	if _vel.length() > 0.5:
		look_at(global_position + _vel, Vector3.UP if absf(_vel.normalized().y) < 0.98 else Vector3.FORWARD)
	if _t > 6.0:
		queue_free()


func _tell_clients(st: S, at: Vector3, ref: int) -> void:
	if not cosmetic and world.coop != null:
		world.coop.fx("spear_s", [sid, int(st), at, ref])


## Client: the host's spear did something.
func net_state(st: int, at: Vector3, ref: int) -> void:
	match st:
		S.STUCK:
			_stick(at, Vector3.ZERO)
		S.REELING:
			var it: Item = Coop._live(world.coop.items.get(ref, null))
			if it != null:
				state = S.REELING
				_item = it
				global_position = at
				_t = 0.0
		S.IN_MONSTER:
			var m: Node = Coop._live(world.coop.creatures.get(ref, null))
			global_position = at
			if m != null and is_instance_valid(m) and m is Node3D:
				_hit_monster_visual(m as Node3D, at)
			else:
				queue_free()
		S.SINKING:
			global_position = at
			state = S.SINKING
			_t = 0.0
		_:
			queue_free()


func _start_reel(it: Item, at: Vector3) -> void:
	state = S.REELING
	_item = it
	_item.freeze = true
	global_position = at
	Sfx.play_at("drop", world, at, -2.0, 1.6)
	_tell_clients(S.REELING, at, it.uid)


func _reel(delta: float) -> void:
	if _item == null or not is_instance_valid(_item) or _item.state != Item.State.WORLD:
		_return_spear()
		return
	if cosmetic:
		global_position = _item.global_position
		return
	var p := shooter
	var cam := p.aim_xform()
	var target := cam.origin - cam.basis.z * 1.1 - Vector3(0, 0.3, 0)
	var pos := _item.global_position
	var d := target - pos
	if d.length() < 0.4 or _t > 8.0:
		_item.freeze = false
		if not p.give_item(_item):
			_item.linear_velocity = Vector3.ZERO
			_item.net_touch()
			p._tell("Reeled in the %s (hands full, it's floating by you)." % _item.display_name, 2.5)
		_return_spear()
		return
	_item.global_position = pos + d.normalized() * minf(Balance.SPEAR_REEL_SPEED * delta, d.length())
	global_position = _item.global_position
	look_at(global_position - d, Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.FORWARD)


func _return_spear() -> void:
	if cosmetic:
		queue_free()
		return
	if gun != null and is_instance_valid(gun):
		gun.add_spears(1)
	_tell_clients(S.FLYING, global_position, -1)    # (-1 = gone)
	queue_free()


func _hit_monster(m: Object, at: Vector3) -> void:
	m.call("on_speared", Balance.SPEAR_DAMAGE, _vel.normalized())
	Sfx.play_at("bite", world, at, -4.0, 0.7)
	if world.coop != null and m is Node:
		_tell_clients(S.IN_MONSTER, at, world.coop.cid_of(m as Node))
	if m is Node3D:
		_hit_monster_visual(m as Node3D, at)
	else:
		state = S.IN_MONSTER
		_t = 0.0
		_rope.visible = false


func _hit_monster_visual(m: Node3D, at: Vector3) -> void:
	if cosmetic:
		Sfx.play_at("bite", world, at, -4.0, 0.7)
	state = S.IN_MONSTER
	_t = 0.0
	if m is Node3D:
		var xf := global_transform
		global_position = at
		reparent(m as Node3D)
		top_level = false
		global_transform = Transform3D(xf.basis, at)
	_rope.visible = false


func _stick(at: Vector3, normal: Vector3) -> void:
	state = S.STUCK
	global_position = at
	_rope.visible = false
	Sfx.play_at("drop", world, at, -6.0, 2.2)
	_tell_clients(S.STUCK, at + (normal * 0.05 if normal.length() > 0.1 else Vector3.ZERO), 0)
	var ia := Interactable.make(self, Vector3(0.35, 0.35, 0.9), Vector3.ZERO, "", _pull_out, _pull_prompt, "Stuck spear")
	ia.key = "spear:%d" % sid
	# Lean it out of the surface a little so it reads as stuck in.
	if normal.length() > 0.1:
		global_position = at + normal * 0.05


func _pull_prompt(p: Node) -> String:
	for it in (p as Player).slots:
		if it is SpearGun:
			return "E: Pull out the spear"
	return "A spear (you need a spear gun to use it)"


func _pull_out(p: Node) -> void:
	for it in (p as Player).slots:
		if it is SpearGun:
			if (it as SpearGun).add_spears(1) > 0:
				Sfx.play("stow", p, -8.0, 1.8)
				_tell_clients(S.FLYING, global_position, -1)
				queue_free()
			else:
				(p as Player)._tell("The quiver is full.", 1.5)
			return


func _update_rope() -> void:
	var show := state == S.FLYING or state == S.REELING
	_rope.visible = show
	if not show or shooter == null or not is_instance_valid(shooter):
		return
	var cx := shooter.camera.global_transform if shooter.is_local else Transform3D(Basis.from_euler(Vector3(shooter.head.rotation.x, shooter.rotation.y, 0)), shooter.global_position + Vector3(0, 1.55, 0))
	var a := cx.origin - cx.basis.z * 0.6 + cx.basis.x * 0.1 - cx.basis.y * 0.12
	var b := global_position - global_transform.basis.z * -0.4
	var d := b - a
	var ln := d.length()
	if ln < 0.01:
		_rope.visible = false
		return
	_rope.global_transform = Transform3D(MeshKit.basis_y(d / ln) * Basis.from_scale(Vector3(1.0, ln, 1.0)), (a + b) * 0.5)
