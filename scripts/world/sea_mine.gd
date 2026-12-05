class_name SeaMine
extends Node3D
## An old naval contact mine: a rusty steel ball bristling with detonator horns, moored to a
## sinker on the bottom by a chain, swaying a little in the current. Touch it (or put a spear in
## it) and it goes off: everything within KILL_R dies outright, heavy damage further out, a shock
## that shakes you, and a blast every olm in the cave hears. A mine caught in the blast goes off too.
## Warnings: the chain clinks now and then when you're near, and your lamp picks out the horns.

const BODY_R := 0.5
const TOUCH_R := 0.85          # body + horns: closer than this to the centre and it's touched
const KILL_R := 4.5
const HURT_R := 9.0

var world: World
var site: Node3D
var anchor := Vector3.ZERO
var center := Vector3.ZERO     # where the ball floats (rest position)
var exploded := false
var _pivot: Node3D
var _ball: Node3D
var _chain: MeshInstance3D
var _t := 0.0
var _phase := 0.0
var _clink_t := 3.0
var _rng := RandomNumberGenerator.new()
var _spawn_args: Array = []


func setup(w: World, s: Node3D, anchor_pos: Vector3, float_y: float, sd: int) -> void:
	_spawn_args = [anchor_pos, float_y, sd]
	world = w
	site = s
	anchor = anchor_pos
	name = "SeaMine"
	add_to_group("monsters")
	add_to_group("sea_mines")
	_rng.seed = sd
	_phase = _rng.randf() * TAU
	global_position = anchor
	var h := float_y - anchor.y
	center = anchor + Vector3.UP * h
	_pivot = Node3D.new()
	add_child(_pivot)
	_build(h)


func _build(h: float) -> void:
	var steel := Color(0.24, 0.27, 0.24)
	var rust := Color(0.38, 0.22, 0.12)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.55
	mat.roughness = 0.62
	# Sinker: a squat rusty block half sunk in the silt.
	var ks := MeshKit.new()
	ks.box(Vector3(0.7, 0.4, 0.7), Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(0, 0.05, 0)), rust.darkened(0.2))
	ks.torus(0.08, 0.02, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.3, 0)), steel, 8, 4)
	var sm := MeshInstance3D.new()
	sm.mesh = ks.commit()
	sm.material_override = mat
	add_child(sm)
	# Chain: alternating links up to the ball (sways with it).
	var kc := MeshKit.new()
	var link := 0.15
	var n := int((h - BODY_R) / link)
	for i in n:
		var y := 0.3 + float(i) * link
		var b := Basis(Vector3.UP, PI * 0.5 * float(i % 2)) * Basis(Vector3.RIGHT, PI * 0.5)
		kc.torus(0.055, 0.016, Transform3D(b.scaled(Vector3(1.0, 1.0, 1.6)), Vector3(0, y + link * 0.5, 0)), steel.lerp(rust, _rng.randf_range(0.3, 0.8)), 8, 4)
	_chain = MeshInstance3D.new()
	_chain.mesh = kc.commit()
	_chain.material_override = mat
	_pivot.add_child(_chain)
	# The ball: riveted hemispheres with a flange round the middle, horns all over the top half.
	_ball = Node3D.new()
	_ball.position = Vector3.UP * h
	_pivot.add_child(_ball)
	var kb := MeshKit.new()
	kb.sphere(BODY_R, Transform3D(), steel, 10, 16)
	kb.torus(BODY_R + 0.01, 0.035, Transform3D(), steel.darkened(0.2), 24, 4)
	for i in 28:
		var a := TAU * float(i) / 28.0
		kb.sphere(0.018, Transform3D(Basis(), Vector3(cos(a) * (BODY_R + 0.04), 0.03, sin(a) * (BODY_R + 0.04))), steel.lightened(0.1), 3, 4)
	# Rust bleeding down from the horns and patches here and there.
	for i in 9:
		var a2 := _rng.randf() * TAU
		var el := _rng.randf_range(-0.6, 0.5)
		var dirp := Vector3(cos(a2) * cos(el), sin(el), sin(a2) * cos(el))
		kb.sphere(_rng.randf_range(0.08, 0.16), Transform3D(Basis().scaled(Vector3(1.0, 1.6, 0.35)).rotated(Vector3.UP, -a2), dirp * (BODY_R - 0.02)), rust, 4, 6)
	# Horns (Hertz horns): short stubby studs with domed caps, spread over the upper half and a few below.
	var horn_dirs: Array = [Vector3.UP]
	for i in 6:
		var a3 := TAU * float(i) / 6.0
		horn_dirs.append(Vector3(cos(a3) * 0.75, 0.66, sin(a3) * 0.75).normalized())
	for i in 4:
		var a4 := TAU * float(i) / 4.0 + 0.4
		horn_dirs.append(Vector3(cos(a4) * 0.9, -0.42, sin(a4) * 0.9).normalized())
	for d in horn_dirs:
		var root: Vector3 = d * (BODY_R - 0.02)
		kb.cylinder(0.075, 0.075, 0.03, Transform3D(MeshKit.basis_y(d), root + d * 0.01), steel.darkened(0.15), 10)   # flange
		kb.cylinder(0.045, 0.04, 0.2, Transform3D(MeshKit.basis_y(d), root + d * 0.1), steel.lerp(rust, 0.3), 8)
		kb.sphere(0.05, Transform3D(Basis(), root + d * 0.2), steel.lerp(rust, 0.5), 4, 6)
	# Lifting eye on top, shackle underneath.
	kb.torus(0.06, 0.016, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, BODY_R + 0.24, 0)), steel, 8, 4)
	kb.torus(0.05, 0.018, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, -BODY_R - 0.04, 0)), steel, 8, 4)
	var bm := MeshInstance3D.new()
	bm.mesh = kb.commit()
	bm.material_override = mat
	_ball.add_child(bm)


func ball_pos() -> Vector3:
	return _ball.global_position if _ball != null else center


func _physics_process(delta: float) -> void:
	if exploded or world == null:
		return
	_t += delta
	# Sway on its chain (a slow pendulum about the sinker).
	_pivot.rotation = Vector3(sin(_t * 0.37 + _phase) * 0.045, 0.0, cos(_t * 0.29 + _phase * 1.3) * 0.045)
	_ball.rotation.y += delta * 0.05
	var p := world.player
	if p == null or not Dev.monsters:
		return
	var bp := ball_pos()
	# Touched? (a diver's body is a capsule; test its axis against the ball). The host checks
	# every diver; the mine then goes off on every machine.
	if Net.is_host():
		for pl in (world.coop.all_players() if world.coop != null else [p]):
			var q := pl as Player
			if q.dead:
				continue
			var feet := q.global_position + Vector3(0, 0.35, 0)
			var head := q.global_position + Vector3(0, 1.45, 0)
			var cl := Geometry3D.get_closest_point_to_segment(bp, feet, head)
			if cl.distance_to(bp) < TOUCH_R + 0.35:
				detonate()
				return
	if p.dead:
		return
	# The chain clinks now and then when you're near.
	var d := bp.distance_to(p.global_position)
	if d < 14.0:
		_clink_t -= delta
		if _clink_t <= 0.0:
			_clink_t = _rng.randf_range(4.0, 9.0)
			Sfx.play_at("mine_chain", world, anchor.lerp(bp, 0.6), -6.0, _rng.randf_range(0.85, 1.15), 18.0)


func detonate() -> void:
	if exploded:
		return
	exploded = true
	if world.coop != null:
		world.coop.creature_event(self, "boom", [])
	var bp := ball_pos()
	Sfx.play_at("mine_blast", world, bp, 12.0, _rng.randf_range(0.9, 1.05), 160.0)
	if world.has_method("noise_event"):
		world.noise_event(bp, 90.0)
	_spawn_blast(bp)
	_ball.visible = false
	_chain.visible = false
	var p := world.player
	if p != null and not p.dead:
		var d := bp.distance_to(p.global_position + Vector3(0, 0.9, 0))
		p.add_trauma(clampf(1.4 - d / 25.0, 0.2, 1.0))
		if d < KILL_R:
			p.take_hit(9999.0, "Blown apart by a sea mine", bp)
		elif d < HURT_R:
			p.take_hit(lerpf(70.0, 15.0, (d - KILL_R) / (HURT_R - KILL_R)), "Caught by a sea mine's blast", bp)
	# Monsters caught in it get hurt / scared off, and nearby mines go up too (the host decides;
	# the other machines just see it happen). Each machine hurts only its own diver, above.
	if not Net.is_host():
		remove_from_group("monsters")
		return
	for m in get_tree().get_nodes_in_group("monsters"):
		if m == self or not (m is Node3D):
			continue
		var md := (m as Node3D).global_position.distance_to(bp)
		if m is SeaMine:
			if not (m as SeaMine).exploded and (m as SeaMine).ball_pos().distance_to(bp) < KILL_R + 1.5:
				var other: SeaMine = m
				get_tree().create_timer(0.35).timeout.connect(other.detonate)
		elif md < HURT_R and m.has_method("on_speared"):
			m.call("on_speared", 100.0, ((m as Node3D).global_position - bp).normalized())
	remove_from_group("monsters")


func _spawn_blast(at: Vector3) -> void:
	var fx := Node3D.new()
	fx.name = "MineBlast"
	site.add_child(fx)
	fx.global_position = at
	# Flash.
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.75, 0.45)
	l.light_energy = 14.0
	l.omni_range = 26.0
	l.shadow_enabled = false
	fx.add_child(l)
	var tw := fx.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.7).set_ease(Tween.EASE_OUT)
	# A boiling ball of bubbles, then a column rising.
	var g := GPUParticles3D.new()
	g.amount = 220
	g.lifetime = 3.5
	g.one_shot = true
	g.explosiveness = 0.9
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.6
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 9.0
	pm.damping_min = 4.0
	pm.damping_max = 7.0
	pm.gravity = Vector3(0, 2.5, 0)
	pm.scale_min = 0.6
	pm.scale_max = 2.4
	g.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 6
	sm.rings = 3
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.85, 0.93, 1.0, 0.55)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.roughness = 0.1
	sm.material = bm
	g.draw_pass_1 = sm
	g.visibility_aabb = AABB(Vector3(-12, -8, -12), Vector3(24, 30, 24))
	fx.add_child(g)
	g.emitting = true
	# Shrapnel and churned-up silt.
	var g2 := GPUParticles3D.new()
	g2.amount = 60
	g2.lifetime = 2.5
	g2.one_shot = true
	g2.explosiveness = 1.0
	var pm2 := ParticleProcessMaterial.new()
	pm2.direction = Vector3.UP
	pm2.spread = 180.0
	pm2.initial_velocity_min = 4.0
	pm2.initial_velocity_max = 14.0
	pm2.damping_min = 5.0
	pm2.damping_max = 8.0
	pm2.gravity = Vector3(0, -2.0, 0)
	pm2.angular_velocity_min = -400.0
	pm2.angular_velocity_max = 400.0
	g2.process_material = pm2
	var bx := BoxMesh.new()
	bx.size = Vector3(0.08, 0.03, 0.06)
	var bxm := StandardMaterial3D.new()
	bxm.albedo_color = Color(0.25, 0.2, 0.15)
	bx.material = bxm
	g2.draw_pass_1 = bx
	g2.visibility_aabb = AABB(Vector3(-15, -15, -15), Vector3(30, 30, 30))
	fx.add_child(g2)
	g2.emitting = true
	get_tree().create_timer(6.0).timeout.connect(fx.queue_free)


# Spear: a spear in a mine sets it off.
func spear_test(a: Vector3, b: Vector3) -> bool:
	if exploded:
		return false
	var bp := ball_pos()
	return Geometry3D.get_closest_point_to_segment(bp, a, b).distance_to(bp) < TOUCH_R


func on_speared(_dmg: float, _dir: Vector3) -> void:
	detonate()


func threat_to(_p: Player) -> float:
	return 0.0


func get_inspect_text() -> String:
	return "Sea mine (%s)  float %.1f m off the bottom" % ["gone" if exploded else "live", center.y - anchor.y]


# ------------------------------------------------------------------ co-op

func net_spawn_args() -> Array:
	return _spawn_args


func net_build(w: World, s: Location, a: Array) -> void:
	setup(w, s, a[0], float(a[1]), int(a[2]))
	if "mines" in s:
		(s.get("mines") as Array).append(self)


func net_event(ev: String, _args: Array) -> void:
	if ev == "boom":
		detonate()
