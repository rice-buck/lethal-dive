class_name DiverSpear
extends Node3D
## The haunted diver's spear. Slower than yours (you can see it coming and duck out of the way),
## no line. Sticks in walls and stays there a while.

var world: World
var _vel := Vector3.ZERO
var _t := 0.0
var _stuck := false
var _shooter: HauntedDiver
var cosmetic := false    # co-op client copy: looks the same, hurts nobody (the host decides hits)


func launch(w: World, shooter: HauntedDiver, from: Vector3, dir: Vector3) -> void:
	world = w
	_shooter = shooter
	name = "DiverSpear"
	var k := MeshKit.new()
	k.rod(Vector3(0, 0, 0.5), Vector3(0, 0, -0.45), 0.011, 0.011, Color(0.45, 0.4, 0.33), 5)
	k.cylinder(0.022, 0.0, 0.1, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.5)), Color(0.6, 0.55, 0.45), 6)
	for sx in [-1.0, 1.0]:
		k.rod(Vector3(0, 0, -0.4), Vector3(0.035 * float(sx), 0, -0.32), 0.006, 0.004, Color(0.5, 0.45, 0.38), 3)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = Item.material_for("metal", true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD), from)
	_vel = dir * Balance.DIVER_SPEAR_SPEED


func _physics_process(delta: float) -> void:
	_t += delta
	if _stuck:
		if _t > 10.0:
			queue_free()
		return
	if _t > 1.3:
		_vel *= pow(0.05, delta)
	_vel.y -= 0.8 * delta
	var from := global_position
	var to := from + _vel * delta
	var tip := _vel.normalized() * 0.5
	var ex: Array[RID] = []
	if _shooter != null and is_instance_valid(_shooter):
		ex.append(_shooter.get_rid())
	var q := PhysicsRayQueryParameters3D.create(from + tip, to + tip, Layers.WORLD | Layers.PLAYER, ex)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col is Player:
			var p := col as Player
			Sfx.play_at("spear_hit_player", world, hit["position"], 4.0)
			if cosmetic:
				queue_free()
				return
			p.take_hit(Balance.DIVER_SPEAR_DAMAGE, "Speared by the drowned diver", from)
			queue_free()
			return
		global_position = (hit["position"] as Vector3) - tip * 0.6
		_stuck = true
		_t = 0.0
		Sfx.play_at("drop", world, global_position, 0.0, 1.8)
		return
	global_position = to
	if _vel.length() > 0.5:
		look_at(global_position + _vel, Vector3.UP if absf(_vel.normalized().y) < 0.98 else Vector3.FORWARD)
	if _vel.length() < 1.0 or _t > 4.0:
		queue_free()
