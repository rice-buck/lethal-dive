class_name HauntedDiver
extends CharacterBody3D
## The drowned diver of the Margaret Hale. A brass-helmeted hard-hat diver with a cut air hose who
## drifts through the wreck with a spear gun. He moves only along the wreck's room graph, so he can
## never leave the ship, but he WILL shoot out of windows, hatches and the hull breach.
##
## You hear him first (regulator breathing through the helmet) and see his bubbles rising through the
## decks. His portholes glow green; they turn red when he aims.
##
## Counter (DESIGN.md): break line of sight, change rooms, leave his search area. His reload is slow:
## after he fires, you have ~5 s. Three spear hits make him dissolve for a minute.

enum S { WANDER, INVESTIGATE, HUNT, AIM, SEARCH, STAGGER, BANISHED }

var world: World
var site: Location
var wreck: Wreck
var state: S = S.WANDER
var hits := 0

var _state_t := 0.0
var _path: Array = []
var _goal := -1
var _loaded := true
var _reload_t := 0.0
var _last_seen := Vector3.ZERO
var _seen_t := 99.0          # seconds since he last saw you
var _sees := false
var _aim_dir := Vector3.FORWARD
var _aim_point := Vector3.ZERO
var _grab_cd := 0.0
var _search_left := 0.0
var _pause := 0.0
var _grace := 0.0
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _yaw := 0.0
var _move_dir := Vector3.ZERO

# Visuals
var _rig: Node3D
var _arms: Node3D
var _legs: Array = []
var _hose: Array = []
var _glow_mat: StandardMaterial3D
var _light: OmniLight3D
var _bubbles: GPUParticles3D
var _breath: AudioStreamPlayer3D
var _fade := 1.0
var _body_mats: Array = []
var _debug: Label3D


func setup(w: World, s: Location, wr: Wreck) -> void:
	world = w
	site = s
	wreck = wr
	name = "HauntedDiver"
	_rng.seed = GameState.rng.randi()
	collision_layer = Layers.CREATURES
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.9
	cs.shape = cap
	add_child(cs)
	_build_model()
	_build_fx()
	_grace = Balance.DIVER_SPAWN_DELAY
	global_position = wreck.node_global(_spawn_node())
	_enter(S.WANDER)
	_breath.play.call_deferred(_rng.randf() * 4.0)


## Deep inside, as far from the bell as possible.
func _spawn_node() -> int:
	var bell_p := Vector3(0, -38, 13)
	if world != null and world.bell != null:
		bell_p = world.bell.global_position
	var best := 0
	var bd := -1.0
	for i in wreck.nav_pos.size():
		if wreck.lookout_nodes.has(i):
			continue
		var d := wreck.node_global(i).distance_to(bell_p) + _rng.randf() * 8.0
		if d > bd:
			bd = d
			best = i
	return best


# ------------------------------------------------------------------ model

func _build_model() -> void:
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)
	var brass := Color(0.62, 0.46, 0.2)
	var patina := Color(0.3, 0.45, 0.38)
	var canvas := Color(0.24, 0.21, 0.16)
	var rubber := Color(0.1, 0.1, 0.1)
	var lead := Color(0.25, 0.26, 0.27)
	# Body: canvas suit torso, corselet (brass shoulder plate), helmet, weight belt.
	var k := MeshKit.new()
	k.lathe([Vector2(0.0, -0.45), Vector2(0.26, -0.42), Vector2(0.3, -0.1), Vector2(0.3, 0.2), Vector2(0.26, 0.38), Vector2(0.0, 0.42)], 14, Transform3D.IDENTITY, canvas)
	k.lathe([Vector2(0.18, 0.5), Vector2(0.36, 0.34), Vector2(0.4, 0.28), Vector2(0.38, 0.24), Vector2(0.18, 0.4)], 16, Transform3D.IDENTITY, brass,
		[brass, brass.lerp(patina, 0.4), brass, brass.lerp(patina, 0.6), brass])
	for i in 8:
		var a := TAU * float(i) / 8.0
		k.sphere(0.022, Transform3D(Basis(), Vector3(cos(a) * 0.37, 0.3, sin(a) * 0.37)), brass.darkened(0.3), 3, 6)
	var helm := Transform3D(Basis(), Vector3(0, 0.74, 0))
	k.sphere(0.25, helm, brass.lerp(patina, 0.25), 9, 16)
	k.cylinder(0.2, 0.18, 0.1, Transform3D(Basis(), Vector3(0, 0.52, 0)), brass.darkened(0.15), 16)
	# Porthole rims (front, sides, top) + face grille.
	var ports := [[Vector3(0, 0.74, -0.25), Vector3(90, 0, 0), 0.11], [Vector3(-0.24, 0.76, -0.04), Vector3(0, 0, 90), 0.075],
		[Vector3(0.24, 0.76, -0.04), Vector3(0, 0, 90), 0.075], [Vector3(0, 0.96, -0.12), Vector3(-30, 0, 0), 0.06]]
	for pp in ports:
		var b := Basis.from_euler((pp[1] as Vector3) * (PI / 180.0))
		k.torus(float(pp[2]), 0.022, Transform3D(b, pp[0]), brass.darkened(0.2), 16, 5)
	for gx in [-0.05, 0.0, 0.05]:
		k.box(Vector3(0.012, 0.2, 0.012), Transform3D(Basis(), Vector3(float(gx), 0.74, -0.265)), brass.darkened(0.35))
	k.cylinder(0.035, 0.035, 0.12, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.72, 0.27)), brass, 8)   # hose fitting
	k.box(Vector3(0.62, 0.1, 0.36), Transform3D(Basis(), Vector3(0, -0.36, 0)), rubber)   # belt
	for bx in [-0.22, 0.0, 0.22]:
		k.box(Vector3(0.16, 0.18, 0.06), Transform3D(Basis(), Vector3(float(bx), -0.33, -0.2)), lead)
	k.box(Vector3(0.16, 0.24, 0.05), Transform3D(Basis(), Vector3(0, -0.05, 0.27)), lead)   # back weight
	_add_mesh(_rig, k)
	# Glowing portholes.
	var g := MeshKit.new()
	for pp in ports:
		var b2 := Basis.from_euler((pp[1] as Vector3) * (PI / 180.0))
		g.cylinder(float(pp[2]) - 0.01, float(pp[2]) - 0.01, 0.012, Transform3D(b2, pp[0]), Color.WHITE, 14)
	var gm := MeshInstance3D.new()
	gm.mesh = g.commit()
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.albedo_color = Color(0.5, 1.0, 0.6)
	_glow_mat.emission_enabled = true
	_glow_mat.emission = Color(0.4, 1.0, 0.5)
	_glow_mat.emission_energy_multiplier = 2.5
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.material_override = _glow_mat
	_rig.add_child(gm)
	# Arms + spear gun (one piece, pivots at the shoulders to aim).
	_arms = Node3D.new()
	_arms.position = Vector3(0, 0.28, 0)
	_rig.add_child(_arms)
	var ka := MeshKit.new()
	for sx in [-1.0, 1.0]:
		var sh := Vector3(float(sx) * 0.34, 0.0, 0.0)
		var el := Vector3(float(sx) * 0.3, -0.26, -0.22)
		var wr := Vector3(float(sx) * 0.1, -0.2, -0.48)
		ka.rod(sh, el, 0.12, 0.1, canvas, 8)
		ka.sphere(0.1, Transform3D(Basis(), el), canvas.darkened(0.1), 4, 8)
		ka.rod(el, wr, 0.1, 0.08, canvas, 8)
		ka.sphere(0.075, Transform3D(Basis(), wr), Color(0.2, 0.16, 0.12), 4, 8)   # leather mitt
	ka.box(Vector3(0.07, 0.09, 1.05), Transform3D(Basis(), Vector3(0.0, -0.13, -0.72)), Color(0.28, 0.2, 0.12))   # wooden stock
	ka.rod(Vector3(0, -0.07, -1.25), Vector3(0, -0.07, -0.4), 0.012, 0.012, Color(0.65, 0.66, 0.68), 5)   # spear
	ka.cylinder(0.022, 0.0, 0.08, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, -0.07, -1.29)), Color(0.7, 0.7, 0.72), 6)
	ka.rod(Vector3(-0.05, -0.1, -1.15), Vector3(-0.02, -0.09, -0.75), 0.012, 0.012, Color(0.12, 0.1, 0.08), 4)   # bands
	ka.rod(Vector3(0.05, -0.1, -1.15), Vector3(0.02, -0.09, -0.75), 0.012, 0.012, Color(0.12, 0.1, 0.08), 4)
	_add_mesh(_arms, ka)
	# Legs dangling, heavy lead boots.
	for sx2 in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(float(sx2) * 0.14, -0.42, 0)
		_rig.add_child(hip)
		var kl := MeshKit.new()
		kl.rod(Vector3.ZERO, Vector3(0, -0.45, 0.04), 0.15, 0.13, canvas, 8)
		kl.sphere(0.13, Transform3D(Basis(), Vector3(0, -0.45, 0.04)), canvas.darkened(0.1), 4, 8)
		kl.rod(Vector3(0, -0.45, 0.04), Vector3(0, -0.85, 0.08), 0.13, 0.11, canvas, 8)
		kl.box(Vector3(0.15, 0.13, 0.3), Transform3D(Basis(), Vector3(0, -0.92, 0.0)), lead.darkened(0.2))
		kl.box(Vector3(0.17, 0.04, 0.34), Transform3D(Basis(), Vector3(0, -0.985, 0.0)), Color(0.35, 0.28, 0.18))
		_add_mesh(hip, kl)
		_legs.append(hip)
	_rig.position = Vector3(0, 0.1, 0)
	# Severed air hose trailing from the back of the helmet.
	var hm := CylinderMesh.new()
	hm.top_radius = 0.032
	hm.bottom_radius = 0.032
	hm.height = 0.32
	hm.radial_segments = 6
	hm.rings = 1
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.12, 0.1, 0.08)
	hmat.roughness = 0.7
	_body_mats.append(hmat)
	for i in 7:
		var seg := MeshInstance3D.new()
		seg.mesh = hm
		seg.material_override = hmat
		seg.top_level = true
		add_child(seg)
		_hose.append(seg)


func _add_mesh(parent: Node3D, k: MeshKit) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.7
	m.metallic = 0.25
	mi.material_override = m
	_body_mats.append(m)
	parent.add_child(mi)


func _build_fx() -> void:
	_light = OmniLight3D.new()
	_light.position = Vector3(0, 0.84, -0.4)
	_light.light_color = Color(0.4, 1.0, 0.5)
	_light.light_energy = 0.7
	_light.omni_range = 4.0
	_light.shadow_enabled = false
	_rig.add_child(_light)
	_bubbles = GPUParticles3D.new()
	_bubbles.amount = 26
	_bubbles.lifetime = 2.4
	_bubbles.position = Vector3(0, 1.0, 0.1)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 1.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	_bubbles.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	sm.radial_segments = 6
	sm.rings = 3
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = bm
	_bubbles.draw_pass_1 = sm
	_bubbles.emitting = false
	_bubbles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 8, 4))
	_rig.add_child(_bubbles)
	_breath = AudioStreamPlayer3D.new()
	_breath.stream = Sfx.stream("diver_breath")
	_breath.unit_size = 5.0
	_breath.max_distance = 32.0
	_breath.volume_db = 2.0
	_breath.position = Vector3(0, 0.8, 0)
	add_child(_breath)
	_debug = Label3D.new()
	_debug.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_debug.position = Vector3(0, 1.6, 0)
	_debug.font_size = 40
	_debug.pixel_size = 0.005
	_debug.no_depth_test = true
	_debug.visible = false
	add_child(_debug)


# ------------------------------------------------------------------ brain

func _physics_process(delta: float) -> void:
	if world == null or world.player == null:
		return
	_t += delta
	_state_t += delta
	_grace = maxf(_grace - delta, 0.0)
	_grab_cd = maxf(_grab_cd - delta, 0.0)
	if not _loaded:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_loaded = true
			Sfx.play_at("spear_reload", world, global_position, -2.0, 0.7, 25.0)
	var p := world.player
	_perceive(p, delta)
	match state:
		S.WANDER:
			_do_wander(delta)
		S.INVESTIGATE:
			_do_investigate(delta)
		S.HUNT:
			_do_hunt(p, delta)
		S.AIM:
			_do_aim(p, delta)
		S.SEARCH:
			_do_search(delta)
		S.STAGGER:
			_move_dir = Vector3.ZERO
			if _state_t > 1.4:
				_last_seen = p.global_position
				_enter(S.HUNT)
		S.BANISHED:
			_do_banished(p, delta)
	_animate(delta)


func _can_target(p: Player) -> bool:
	return Dev.monsters and not p.dead and not p.in_air_pocket and p.head_under and state != S.BANISHED


func _head() -> Vector3:
	return global_position + Vector3(0, 0.84, 0)


func _perceive(p: Player, delta: float) -> void:
	_sees = false
	if not _can_target(p) or _grace > 0.0:
		_seen_t += delta
		return
	var eye := p.camera.global_position
	var to := eye - _head()
	var dist := to.length()
	var sight := Balance.DIVER_SIGHT_LAMP if p.lamp_on else Balance.DIVER_SIGHT
	var aware := state == S.HUNT or state == S.AIM or state == S.SEARCH
	if dist < sight:
		var fwd := Vector3(-sin(_yaw), 0, -cos(_yaw))
		var in_fov := aware or dist < 2.5 or fwd.dot(to.normalized()) > cos(deg_to_rad(Balance.DIVER_FOV_DEG * 0.5))
		if in_fov and _los(_head(), eye):
			_sees = true
	if _sees:
		_seen_t = 0.0
		_last_seen = p.global_position
		if state == S.WANDER or state == S.INVESTIGATE or state == S.SEARCH:
			_enter(S.HUNT)
		return
	_seen_t += delta
	# Hearing: sprint-kicking nearby gives you away.
	if (state == S.WANDER or state == S.SEARCH) and p.sprinting and dist < Balance.DIVER_HEAR:
		_last_seen = p.global_position
		_enter(S.INVESTIGATE)


func _los(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	match s:
		S.WANDER:
			_path.clear()
			_pause = _rng.randf_range(0.5, 2.0)
		S.INVESTIGATE:
			_go_near(_last_seen)
		S.SEARCH:
			_search_left = Balance.DIVER_SEARCH_TIME
			_go_near(_last_seen)
		S.AIM:
			_aim_point = world.player.camera.global_position - Vector3(0, 0.25, 0)
			Sfx.play_at("diver_aim", world, _head(), 2.0, 1.0, 30.0)
		S.STAGGER:
			_path.clear()


func _do_wander(delta: float) -> void:
	if _pause > 0.0:
		_pause -= delta
		_move_dir = Vector3.ZERO
		return
	if _path.is_empty():
		# Pick a room node 1-3 rooms away.
		var here := wreck.nearest_node(global_position)
		var tries := 0
		while tries < 10:
			tries += 1
			var g := _rng.randi() % wreck.nav_pos.size()
			if g != here and not wreck.lookout_nodes.has(g):
				_path = wreck.find_path(here, g)
				if not _path.is_empty():
					break
	if _follow(Balance.DIVER_WANDER_SPEED, delta):
		_pause = _rng.randf_range(2.0, 5.0)


func _do_investigate(delta: float) -> void:
	if _follow(Balance.DIVER_WANDER_SPEED * 1.6, delta) or _state_t > 15.0:
		_enter(S.SEARCH)


func _do_hunt(p: Player, delta: float) -> void:
	var dist := global_position.distance_to(p.global_position)
	if _sees:
		if dist < Balance.DIVER_GRAB_RANGE and _grab_cd <= 0.0:
			_grab_cd = 2.2
			Sfx.play_at("bite", world, p.global_position, 2.0, 0.6)
			p.take_hit(Balance.DIVER_GRAB_DAMAGE, "Dragged down by the drowned diver", global_position)
		if _loaded and dist < Balance.DIVER_SHOOT_RANGE and dist > 1.8 and _state_t > 0.5:
			_enter(S.AIM)
			return
		# Close in, but stay inside the ship: walk straight at you inside the same room, otherwise
		# along the graph to whichever node gets closest (lookouts if you're outside).
		var my_room := wreck.room_at(global_position)
		var your_room := wreck.room_at(p.global_position)
		if my_room != -1 and my_room == your_room and dist > 2.0:
			_steer_in_room(p.global_position, Balance.DIVER_HUNT_SPEED * (0.55 if not _loaded else 1.0), my_room, delta)
			_path.clear()
		elif your_room == -1:
			_go_lookout(p)
			_follow(Balance.DIVER_HUNT_SPEED, delta)
		else:
			if _path.is_empty() or _state_t > 1.0:
				_state_t = 0.6
				_go_near(p.global_position)
			_follow(Balance.DIVER_HUNT_SPEED, delta)
		return
	# Lost you.
	if _seen_t > 1.2:
		_enter(S.SEARCH)
		return
	_follow(Balance.DIVER_HUNT_SPEED, delta)


func _do_aim(p: Player, delta: float) -> void:
	_move_dir = Vector3.ZERO
	var lock := _state_t > Balance.DIVER_AIM_TIME - 0.3
	if not lock and _sees:
		_aim_point = p.camera.global_position - Vector3(0, 0.25, 0)
	if not _sees and not lock and _seen_t > 0.3:
		# You broke line of sight before he could fire: he holds the spear.
		_enter(S.HUNT)
		return
	_face(_aim_point, delta * 3.0)
	if _state_t >= Balance.DIVER_AIM_TIME:
		_fire()
		_enter(S.HUNT)


func _fire() -> void:
	var muzzle := _head() + Vector3(0, -0.5, 0) + (_aim_point - _head()).normalized() * 1.0
	var dir := (_aim_point - muzzle).normalized()
	var sp := DiverSpear.new()
	world.add_child(sp)
	sp.launch(world, self, muzzle, dir)
	Sfx.play_at("diver_fire", world, muzzle, 3.0, 0.8, 35.0)
	_loaded = false
	_reload_t = Balance.DIVER_RELOAD


func _do_search(delta: float) -> void:
	_search_left -= delta
	if _search_left <= 0.0:
		_enter(S.WANDER)
		return
	if _follow(Balance.DIVER_WANDER_SPEED * 1.5, delta):
		# Reached the spot: check a random neighbouring room node.
		var here := wreck.nearest_node(global_position)
		var nbs: Array = wreck.nav_edges[here]
		if not nbs.is_empty():
			_path = wreck.find_path(here, int(nbs[_rng.randi() % nbs.size()]))
			_pause = 0.0


func _do_banished(p: Player, _delta: float) -> void:
	_move_dir = Vector3.ZERO
	if _state_t > Balance.DIVER_BANISH_TIME:
		# Re-forms somewhere far from you.
		var best := 0
		var bd := -1.0
		for i in wreck.nav_pos.size():
			var d := wreck.node_global(i).distance_to(p.global_position) + _rng.randf() * 6.0
			if d > bd and not wreck.lookout_nodes.has(i):
				bd = d
				best = i
		global_position = wreck.node_global(best)
		hits = 0
		visible = true
		collision_layer = Layers.CREATURES
		_breath.play()
		_enter(S.WANDER)


## Head for the graph node nearest a point (same room if possible).
func _go_near(target: Vector3) -> void:
	var here := wreck.nearest_node(global_position)
	var goal := wreck.nearest_node(target)
	_goal = goal
	_path = wreck.find_path(here, goal)


## You're outside: go to the window/hatch/breach with a view of you.
func _go_lookout(p: Player) -> void:
	if not _path.is_empty() and wreck.lookout_nodes.has(_goal) and _state_t < 2.0:
		return
	_state_t = 0.0
	var best := -1
	var bd := INF
	for n in wreck.lookout_nodes:
		var np := wreck.node_global(n)
		var d := np.distance_to(p.global_position)
		if d < bd and d < Balance.DIVER_SHOOT_RANGE + 4.0:
			bd = d
			best = n
	if best == -1:
		return
	_goal = best
	_path = wreck.find_path(wreck.nearest_node(global_position), best)


## Move along _path. Returns true when the path is finished.
func _follow(speed: float, delta: float) -> bool:
	if _path.is_empty():
		_move_dir = Vector3.ZERO
		return true
	var target := wreck.node_global(int(_path[0]))
	var d := target - global_position
	var step := speed * delta
	if d.length() <= step + 0.05:
		global_position = target
		_path.pop_front()
		return _path.is_empty()
	_move_dir = d.normalized()
	global_position += _move_dir * step
	return false


func _steer_in_room(target: Vector3, speed: float, room: int, delta: float) -> void:
	var lp := wreck.to_local(global_position)
	var lt := wreck.to_local(target)
	var d := lt - lp
	d.y *= 0.6
	if d.length() < 0.05:
		return
	var nd := d.normalized()
	var np := lp + nd * speed * delta
	var box: AABB = (wreck.rooms[room]["box"] as AABB).grow(-0.4)
	np = np.clamp(box.position, box.end)
	if not wreck.segment_clear(lp, np):
		return
	_move_dir = wreck.to_global(np) - global_position
	if _move_dir.length() > 0.0001:
		_move_dir = _move_dir.normalized()
	global_position = wreck.to_global(np)


func _face(target: Vector3, rate: float) -> void:
	var d := target - global_position
	if Vector2(d.x, d.z).length() < 0.05:
		return
	var want := atan2(-d.x, -d.z)
	_yaw = lerp_angle(_yaw, want, clampf(rate, 0.0, 1.0))


# ------------------------------------------------------------------ hits

func on_speared(_dmg: float, dir: Vector3) -> void:
	if state == S.BANISHED:
		return
	hits += 1
	Sfx.play_at("shark_hurt", world, global_position, 0.0, 0.6)
	_bubbles.restart()
	if hits >= Balance.DIVER_HITS_TO_BANISH:
		_banish()
		return
	# Knocked back a little (kept inside his room).
	var room := wreck.room_at(global_position)
	if room != -1:
		var lp := wreck.to_local(global_position + dir * 0.8)
		var box: AABB = (wreck.rooms[room]["box"] as AABB).grow(-0.4)
		global_position = wreck.to_global(lp.clamp(box.position, box.end))
	_enter(S.STAGGER)


func _banish() -> void:
	Sfx.play_at("diver_banish", world, _head(), 4.0, 1.0, 40.0)
	GameState.toast("The diver comes apart in a cloud of silt and bubbles...", 3.0)
	_breath.stop()
	collision_layer = 0
	# Spears stuck in him drop out.
	for c in get_children():
		if c is Spear:
			(c as Spear).reparent(world)
			(c as Spear).state = Spear.S.SINKING
	var burst := _bubbles.duplicate() as GPUParticles3D
	world.add_child(burst)
	burst.global_position = _head()
	burst.amount = 80
	burst.one_shot = true
	burst.emitting = true
	get_tree().create_timer(4.0).timeout.connect(burst.queue_free)
	visible = false
	_enter(S.BANISHED)


# ------------------------------------------------------------------ look

func _animate(delta: float) -> void:
	if state != S.AIM:
		if _move_dir.length() > 0.1:
			_face(global_position + _move_dir, delta * 2.5)
		elif state == S.HUNT and _sees:
			_face(world.player.global_position, delta * 3.0)
	rotation = Vector3(0, _yaw, 0)
	# Bob and drift: he hangs in the water like a dead weight.
	_rig.position = Vector3(0, 0.1 + sin(_t * 0.9) * 0.06, 0)
	_rig.rotation = Vector3(-0.08 + sin(_t * 0.7) * 0.04 + _move_dir.length() * 0.18, 0, sin(_t * 0.55) * 0.05)
	var aiming := state == S.AIM
	var want_arm := -0.15
	if aiming:
		var to := _aim_point - _head()
		want_arm = atan2(to.y, Vector2(to.x, to.z).length()) + 0.25
	elif state == S.HUNT:
		want_arm = 0.05
	_arms.rotation.x = lerpf(_arms.rotation.x, want_arm, minf(delta * 5.0, 1.0))
	for i in _legs.size():
		var leg: Node3D = _legs[i]
		leg.rotation.x = 0.15 + sin(_t * (0.8 + i * 0.13) + i) * 0.12 + _move_dir.length() * 0.25
	# Portholes: green, red while aiming, flicker when reloading.
	var col := Color(0.4, 1.0, 0.5)
	var energy := 2.5
	if aiming:
		col = Color(1.0, 0.15, 0.1)
		energy = 4.0 + sin(_t * 30.0) * 1.0
	elif not _loaded:
		energy = 1.2 + (0.8 if fmod(_t * 7.0, 1.0) < 0.5 else 0.0)
	_glow_mat.emission = col
	_glow_mat.albedo_color = col
	_glow_mat.emission_energy_multiplier = energy
	_light.light_color = col
	_light.light_energy = 0.7 if not aiming else 1.6
	# Bubbles on the exhale part of the breathing loop.
	if _breath.playing:
		var ph := fmod(_breath.get_playback_position(), 4.2)
		_bubbles.emitting = ph > 1.7 and ph < 3.6
	else:
		_bubbles.emitting = false
	_update_hose()
	if _debug.visible != Dev.ai_debug:
		_debug.visible = Dev.ai_debug
	if Dev.ai_debug:
		_debug.text = "%s %.1f\nloaded %s sees %s hits %d" % [S.keys()[state], _state_t, _loaded, _sees, hits]


func _update_hose() -> void:
	var start := to_global(Vector3(0, 0.82, 0.32))
	var back := global_transform.basis.z
	var prev := start
	for i in _hose.size():
		var seg: MeshInstance3D = _hose[i]
		var f := float(i + 1)
		var p := start + back * f * 0.28 + Vector3(sin(_t * 1.3 + f * 0.7) * 0.06 * f, -0.06 * f * f * 0.3 + sin(_t + f) * 0.04, cos(_t * 1.1 + f) * 0.04 * f)
		var mid := (prev + p) * 0.5
		var dir := p - prev
		if dir.length() > 0.001:
			seg.global_transform = Transform3D(MeshKit.basis_y(dir.normalized()).scaled(Vector3(1, dir.length() / 0.32, 1)), mid)
		seg.visible = visible
		prev = p


# ------------------------------------------------------------------ audio / dev hooks

func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead or state == S.BANISHED:
		return 0.0
	var dist := global_position.distance_to(p.global_position)
	match state:
		S.AIM:
			return 1.0
		S.HUNT:
			return 0.85
		S.SEARCH, S.INVESTIGATE:
			return 0.45
	return clampf(0.35 * (1.0 - dist / 18.0), 0.0, 0.35)


func get_inspect_text() -> String:
	var room := wreck.room_at(global_position)
	return "Haunted diver — %s (%.1fs)\nroom %s   sees you %s   loaded %s (reload %.1fs)\nhits %d/%d   grace %.0fs" % [
		S.keys()[state], _state_t, wreck.rooms[room]["name"] if room != -1 else "?", _sees, _loaded, maxf(_reload_t, 0.0),
		hits, Balance.DIVER_HITS_TO_BANISH, _grace]


## Dev / tests.
func dev_force_hunt() -> void:
	_grace = 0.0
	_seen_t = 0.0
	_last_seen = world.player.global_position
	_enter(S.HUNT)


func dev_skip_grace() -> void:
	_grace = 0.0


func is_aiming() -> bool:
	return state == S.AIM


func is_loaded() -> bool:
	return _loaded
