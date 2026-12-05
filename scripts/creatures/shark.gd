class_name Shark
extends CharacterBody3D
## Reef shark. Behaviour loop:
##   PATROL  — cruises between waypoints.
##   CIRCLE  — noticed you: circles, tightening. Injured (bleeding) divers are noticed from further away.
##   CHASE   — you swam off: it follows faster than you can swim (sprinting barely outpaces it).
##   TELEGRAPH — stops, faces you, thrashes its tail (+ sting sound). Your cue to get somewhere tight.
##   CHARGE  — fast lunge. Bites if it reaches you, then RETREATs.
##   RETREAT — swims off for a while, then patrols again.
## Counter: tight spaces. It's too big for gaps under ~1.7 m (rock tunnels, caves, the bell).
## If it can't reach you for a few seconds it loses interest.

enum S { PATROL, CIRCLE, CHASE, TELEGRAPH, CHARGE, RETREAT, DEAD }

const BODY_LEN := 3.4

var world: World
var site: Location
var state: S = S.PATROL
var health := 100.0

var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _phase := 0.0
var _rate := 3.0
var _amp := 0.12
var _target := Vector3.ZERO
var _state_t := 0.0
var _circle_dir := 1.0
var _circle_ang := 0.0
var _circle_time := 9.0
var _no_reach_t := 0.0
var _charge_dir := Vector3.FORWARD
var _bitten := false
var _reach_t := 0.0
var _reachable := false
var _los := false
var _stuck_t := 0.0
var _reach_shape := SphereShape3D.new()
var _debug: Label3D
var _rng := RandomNumberGenerator.new()
## Territory: each shark patrols its own patch of reef and won't follow you far out of it.
var home := Vector3.ZERO        # territory centre (y ignored)
var home_r := 40.0
## Only one shark hunts you at a time (no ganging up). Whoever holds this is the hunter.
static var _hunter: Shark = null
# co-op
var _tp: Player = null             # the diver it's dealing with (host)
var _spawn_args: Array = []
var _net_xf := Transform3D()
var _net_has := false


func build(w: World, s: Location, pos: Vector3, territory: Vector3 = Vector3.INF, territory_r: float = 40.0) -> void:
	_spawn_args = [pos, territory, territory_r]
	home = pos if territory == Vector3.INF else territory
	home_r = territory_r
	world = w
	site = s
	name = "Shark"
	add_to_group("monsters")
	collision_layer = Layers.CREATURES
	collision_mask = Layers.WORLD
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_rng.randomize()
	_reach_shape.radius = Balance.SHARK_REACH_RADIUS

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.75
	cap.height = 3.0
	cs.shape = cap
	cs.rotation_degrees = Vector3(90, 0, 0)
	add_child(cs)

	_mesh = MeshInstance3D.new()
	_mesh.mesh = ReefFlora.get_mesh("shark")
	_mat = Shaders.shark()
	_mat.set_shader_parameter("body_len", BODY_LEN)
	_mat.set_shader_parameter("amp", 0.12)
	_mat.set_shader_parameter("phase", 0.0)
	_mesh.material_override = _mat
	add_child(_mesh)

	_debug = Label3D.new()
	_debug.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_debug.no_depth_test = true
	_debug.fixed_size = true
	_debug.pixel_size = 0.0015
	_debug.font_size = 26
	_debug.outline_size = 8
	_debug.modulate = Color(1.0, 0.5, 0.4)
	_debug.position = Vector3(0, 1.3, 0)
	_debug.visible = false
	add_child(_debug)

	global_position = pos
	_pick_waypoint()


# ------------------------------------------------------------------ brain

var _lunge := false


func _physics_process(delta: float) -> void:
	if world == null or world.player == null:
		return
	if Net.is_client():
		_net_puppet(delta)
		return
	if state == S.DEAD:
		_sink(delta)
		return
	_tp = CreatureNet.pick_target(self, _tp, world, CreatureNet.in_water)
	var p := _tp
	_state_t += delta
	var player_pos := p.global_position + Vector3(0, 0.9, 0)
	var valid := Dev.monsters and not p.dead and p.head_under and not p.in_air_pocket
	var dist := global_position.distance_to(player_pos)
	var bleeding := p.health < Balance.PLAYER_BLEED_HEALTH
	var detect := Balance.SHARK_DETECT_RADIUS * (Balance.SHARK_BLOOD_DETECT_MULT if bleeding else 1.0)

	_reach_t -= delta
	if _reach_t <= 0.0:
		_reach_t = 0.2
		_los = valid and dist < detect * 2.0 and _has_los(player_pos)
		_reachable = _los and _can_reach(player_pos)

	var desired := Vector3.ZERO
	var speed := Balance.SHARK_PATROL_SPEED
	var accel := 1.6
	var min_alt := 2.2
	match state:
		S.PATROL:
			_rate = 3.0
			_amp = 0.12
			if global_position.distance_to(_target) < 5.0 or _stuck_t > 2.5:
				_pick_waypoint()
			desired = (_target - global_position).normalized()
			if valid and dist < detect and _los and _in_territory(player_pos, 0.0) and _can_hunt():
				_enter(S.CIRCLE)
		S.CIRCLE:
			speed = Balance.SHARK_CIRCLE_SPEED
			_rate = 4.2
			_amp = 0.13
			var k := clampf(_state_t / _circle_time, 0.0, 1.0)
			var r := lerpf(Balance.SHARK_CIRCLE_RADIUS_START, Balance.SHARK_CIRCLE_RADIUS_END, k)
			_circle_ang += _circle_dir * speed / maxf(r, 1.0) * delta
			var orbit := player_pos + Vector3(cos(_circle_ang) * r, 1.0 + sin(_state_t * 0.6) * 1.2, sin(_circle_ang) * r)
			desired = (orbit - global_position).normalized()
			if not valid or dist > Balance.SHARK_GIVE_UP_RADIUS:
				_enter(S.PATROL)
			elif not _in_territory(player_pos, Balance.SHARK_LEASH):
				_enter(S.RETREAT)   # you left its patch of reef
			elif dist > r + 7.0 and _reachable:
				_enter(S.CHASE)
			elif not _reachable:
				_no_reach_t += delta
				if _no_reach_t > Balance.SHARK_LOSE_INTEREST_TIME:
					_enter(S.RETREAT)
			else:
				_no_reach_t = maxf(_no_reach_t - delta * 0.5, 0.0)
				if _state_t > _circle_time and dist < 16.0:
					_enter(S.TELEGRAPH)
		S.CHASE:
			speed = lerpf(Balance.SHARK_CHASE_SPEED, Balance.SHARK_CHASE_SPEED_MAX, clampf(_state_t / Balance.SHARK_CHASE_RAMP_TIME, 0.0, 1.0))
			accel = 2.2
			_rate = 6.5
			_amp = 0.15
			var lead := player_pos + p.velocity * 0.6 + Vector3(0, 0.8, 0)
			desired = (lead - global_position).normalized()
			if not valid or dist > Balance.SHARK_GIVE_UP_RADIUS:
				_enter(S.PATROL)
			elif not _in_territory(player_pos, Balance.SHARK_LEASH):
				_enter(S.RETREAT)
			elif not _reachable and _los:
				_no_reach_t += delta
				if _no_reach_t > Balance.SHARK_LOSE_INTEREST_TIME:
					_enter(S.RETREAT)
			elif dist < 9.0:
				# Ran you down: no more circling, a quick head-shake and it lunges.
				_lunge = true
				_enter(S.TELEGRAPH)
		S.TELEGRAPH:
			speed = Balance.SHARK_CHASE_SPEED if _lunge else 0.8
			accel = 3.0
			_rate = 11.0
			_amp = 0.22
			desired = (player_pos - global_position).normalized()
			if _state_t > (Balance.SHARK_LUNGE_TELEGRAPH_TIME if _lunge else Balance.SHARK_TELEGRAPH_TIME):
				_lunge = false
				if valid and _reachable:
					_charge_dir = (player_pos + p.velocity * 0.25 - global_position).normalized()
					_enter(S.CHARGE)
				else:
					_circle_time = 4.0
					_enter(S.CIRCLE)
		S.CHARGE:
			speed = Balance.SHARK_CHARGE_SPEED
			accel = 5.0
			min_alt = 1.0
			_rate = 15.0
			_amp = 0.16
			if valid:
				_charge_dir = _charge_dir.slerp((player_pos - global_position).normalized(), clampf(Balance.SHARK_CHARGE_HOMING * delta, 0.0, 1.0))
			desired = _charge_dir
			var head := global_position - global_transform.basis.z * (BODY_LEN * 0.45)
			if not _bitten and valid and head.distance_to(player_pos) < Balance.SHARK_BITE_RANGE:
				_bite(p)
			if _state_t > Balance.SHARK_CHARGE_TIME or (_bitten and _state_t > 0.5):
				if _bitten:
					_enter(S.RETREAT)
				else:
					_circle_time = _rng.randf_range(1.5, 3.0)
					_enter(S.CIRCLE)
			elif get_slide_collision_count() > 0 and _state_t > 0.3:
				# Slammed into rock: you were somewhere it can't fit.
				_circle_time = _rng.randf_range(2.5, 4.0)
				_enter(S.CIRCLE)
		S.RETREAT:
			speed = Balance.SHARK_PATROL_SPEED * 1.4
			_rate = 4.5
			var away := global_position - player_pos
			away.y = 0.0
			if away.length() < 0.1:
				away = Vector3.FORWARD
			# Head back home if it's strayed out of its territory, otherwise just away from you.
			var to_home := Vector3(home.x - global_position.x, 0.0, home.z - global_position.z)
			if to_home.length() > home_r * 0.6:
				away = to_home
			desired = (away.normalized() + Vector3(0, 0.15, 0)).normalized()
			if _state_t > Balance.SHARK_RETREAT_TIME:
				_enter(S.PATROL)

	desired = _avoid(desired, speed, min_alt, 0.6 if state == S.CHARGE else 1.0)
	velocity = velocity.lerp(desired * speed, clampf(accel * delta, 0.0, 1.0))
	move_and_slide()

	if state == S.PATROL and get_real_velocity().length() < 0.6:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	_orient(delta)
	_animate(delta)


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	if s == S.CIRCLE or s == S.CHASE or s == S.TELEGRAPH or s == S.CHARGE:
		_hunter = self
	elif _hunter == self:
		_hunter = null
	match s:
		S.CIRCLE:
			if _circle_time <= 0.0 or _circle_time > Balance.SHARK_CIRCLE_TIME_MAX + 0.01:
				_circle_time = _rng.randf_range(Balance.SHARK_CIRCLE_TIME_MIN, Balance.SHARK_CIRCLE_TIME_MAX)
			_circle_dir = 1.0 if _rng.randf() < 0.5 else -1.0
			var rel := global_position - (_tp.global_position if _tp != null else world.player.global_position)
			_circle_ang = atan2(rel.z, rel.x)
			_no_reach_t = 0.0
		S.TELEGRAPH:
			_sting()
		S.CHARGE:
			_bitten = false
		S.RETREAT:
			_circle_time = 0.0
		S.PATROL:
			_circle_time = 0.0
			_pick_waypoint()


## Hit by a spear (Phase 5): hurts, and it backs off. Three hits kill it.
func on_speared(dmg: float, dir: Vector3) -> void:
	if state == S.DEAD:
		return
	health -= dmg
	velocity += dir * 4.0
	Sfx.play_at("shark_hurt", world, global_position, 2.0)
	_bleed()
	if world.coop != null:
		world.coop.creature_event(self, "hurt", [])
	if health <= 0.0:
		state = S.DEAD
		_state_t = 0.0
		if _hunter == self:
			_hunter = null
		remove_from_group("monsters")
		collision_layer = 0
		if world.coop != null:
			world.coop.announce("The shark is dead.", 3.0)
		else:
			GameState.toast("The shark is dead.", 3.0)
		return
	_enter(S.RETREAT)


func _bleed() -> void:
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 3.0
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.spread = 180.0
	p.initial_velocity_max = 0.8
	p.gravity = Vector3.ZERO
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 5.0
	var m := QuadMesh.new()
	m.size = Vector2(0.25, 0.25)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.0, 0.02, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.material = mat
	p.mesh = m
	world.add_child(p)
	p.global_position = global_position
	p.emitting = true
	get_tree().create_timer(4.0).timeout.connect(p.queue_free)


## Dead: rolls belly-up and sinks, then disappears.
func _sink(delta: float) -> void:
	_state_t += delta
	velocity = velocity.lerp(Vector3(0, -0.7, 0), clampf(delta, 0.0, 1.0))
	global_position += velocity * delta
	rotation.z = lerpf(rotation.z, PI, clampf(delta * 0.8, 0.0, 1.0))
	_mat.set_shader_parameter("amp", lerpf(0.12, 0.0, clampf(_state_t, 0.0, 1.0)))
	if _state_t > 14.0:
		queue_free()


func force_charge() -> void:
	_enter(S.TELEGRAPH)


## The warning sting: everyone near enough to be in danger hears it.
func _sting() -> void:
	if world.player.global_position.distance_to(global_position) < 45.0:
		Sfx.play("sting", world, -2.0)


func _bite(p: Player) -> void:
	_bitten = true
	Sfx.play_at("bite", world, p.global_position, 4.0)
	if world.coop != null:
		world.coop.creature_event(self, "bite", [p.global_position])
	p.take_hit(Balance.SHARK_BITE_DAMAGE, "Mauled by a shark", global_position)


func _in_territory(p: Vector3, margin: float) -> bool:
	return Vector2(p.x - home.x, p.z - home.z).length() < home_r + margin


func _can_hunt() -> bool:
	return _hunter == null or _hunter == self or not is_instance_valid(_hunter) or _hunter.state == S.DEAD \
		or _hunter.state == S.PATROL or _hunter.state == S.RETREAT


func _exit_tree() -> void:
	if _hunter == self:
		_hunter = null


func _pick_waypoint() -> void:
	for attempt in 12:
		var a := _rng.randf() * TAU
		var rr := sqrt(_rng.randf()) * home_r * 0.9
		var x := clampf(home.x + cos(a) * rr, -88.0, 88.0)
		var z := clampf(home.z + sin(a) * rr, -88.0, 88.0)
		var floor_y := site.height_at(x, z)
		var y := minf(floor_y + _rng.randf_range(3.0, 8.0), -4.0)
		var cand := Vector3(x, y, z)
		if cand.distance_to(global_position) > minf(20.0, home_r * 0.6):
			_target = cand
			return
	_target = Vector3(home.x, global_position.y, home.z)


# ------------------------------------------------------------------ senses

func _has_los(target: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position, target, Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Can a body our size actually get to the diver? (False inside tunnels, caves, the bell.)
func _can_reach(target: Vector3) -> bool:
	if _tp != null and _tp.in_air_pocket:
		return false
	var to := target + Vector3(0, 0.3, 0)
	var motion := to - global_position
	var length := motion.length()
	if length < 1.2:
		return true
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _reach_shape
	params.transform = Transform3D(Basis(), global_position)
	params.motion = motion.normalized() * (length - 1.0)
	params.collision_mask = Layers.WORLD
	params.exclude = [get_rid()]
	var res := get_world_3d().direct_space_state.cast_motion(params)
	return res.size() > 0 and res[0] >= 0.99


func _avoid(desired: Vector3, speed: float, min_alt: float, strength: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	var origin := global_position
	var fwd := velocity.normalized() if velocity.length() > 0.5 else desired
	if fwd.length() < 0.01:
		fwd = -global_transform.basis.z
	var right := fwd.cross(Vector3.UP)
	right = right.normalized() if right.length() > 0.01 else Vector3.RIGHT
	var look := 4.0 + speed * 0.45
	var steer := desired
	for probe in [fwd, (fwd + right * 0.7).normalized(), (fwd - right * 0.7).normalized(), (fwd + Vector3.DOWN * 0.6).normalized()]:
		var dir: Vector3 = probe
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * look, Layers.WORLD, [get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit["position"]
			var hn: Vector3 = hit["normal"]
			var closeness := 1.0 - origin.distance_to(hp) / look
			steer += hn * closeness * 2.6 * strength
	var dq := PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * (min_alt + 1.0), Layers.WORLD, [get_rid()])
	var dh := space.intersect_ray(dq)
	if not dh.is_empty():
		var floor_p: Vector3 = dh["position"]
		var alt := origin.y - floor_p.y
		if alt < min_alt:
			steer.y += (min_alt - alt) * 1.2
	if origin.y > Balance.WATER_Y - 3.0:
		steer.y -= 1.2
	if steer.length() < 0.01:
		return desired
	return steer.normalized()


# ------------------------------------------------------------------ looks

func _orient(delta: float) -> void:
	var v := velocity
	if v.length() < 0.2:
		return
	var dir := v.normalized()
	dir.y = clampf(dir.y, -0.7, 0.7)
	dir = dir.normalized()
	var cur := global_transform.basis.orthonormalized()
	var turn := (-cur.z).cross(dir).y
	var target := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.FORWARD, clampf(turn * 2.5, -0.6, 0.6))
	var turn_rate := 6.0 if state == S.CHARGE else 2.5
	global_transform.basis = cur.slerp(target.orthonormalized(), clampf(turn_rate * delta, 0.0, 1.0))


func _animate(delta: float) -> void:
	_phase += _rate * delta
	_mat.set_shader_parameter("phase", _phase)
	var cur: float = _mat.get_shader_parameter("amp")
	_mat.set_shader_parameter("amp", lerpf(cur, _amp, clampf(delta * 3.0, 0.0, 1.0)))
	_debug.visible = Dev.ai_debug
	if Dev.ai_debug:
		_debug.text = "%s  %.1fs\nreach %s  los %s" % [S.keys()[state], _state_t, _reachable, _los]


## 0..1 how much danger the diver should feel (drives heartbeat / tension audio).
func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead:
		return 0.0
	var dist := global_position.distance_to(p.global_position)
	match state:
		S.TELEGRAPH, S.CHARGE:
			return 1.0
		S.CHASE:
			return 0.85
		S.CIRCLE:
			return clampf(0.45 + 0.45 * (1.0 - dist / 25.0), 0.3, 0.9)
		S.PATROL:
			return clampf(0.25 * (1.0 - dist / 30.0), 0.0, 0.25)
	return 0.05


func get_inspect_text() -> String:
	return "Shark — %s (%.1fs)%s\nreachable %s   line of sight %s   no-reach %.1fs\nhealth %.0f   speed %.1f m/s   territory r %.0f m" % [
		S.keys()[state], _state_t, "  HUNTING" if _hunter == self else "", _reachable, _los, _no_reach_t, health, velocity.length(), home_r]


# ------------------------------------------------------------------ co-op

func net_spawn_args() -> Array:
	return _spawn_args


func net_build(w: World, s: Location, a: Array) -> void:
	build(w, s, a[0], a[1], float(a[2]))


func net_state() -> Array:
	return [global_transform, int(state), _rate, _amp]


func net_apply(a: Array) -> void:
	_net_xf = a[0]
	var st := int(a[1]) as S
	if st != state:
		if st == S.TELEGRAPH:
			_sting()
		if st == S.DEAD:
			remove_from_group("monsters")
			collision_layer = 0
			_state_t = 0.0
		state = st
	_rate = float(a[2])
	_amp = float(a[3])
	if not _net_has:
		_net_has = true
		global_transform = _net_xf


func net_event(ev: String, args: Array) -> void:
	match ev:
		"bite":
			Sfx.play_at("bite", world, args[0], 4.0)
		"hurt":
			Sfx.play_at("shark_hurt", world, global_position, 2.0)
			_bleed()


func _net_puppet(delta: float) -> void:
	if _net_has:
		CreatureNet.follow(self, _net_xf, delta)
	_animate(delta)
