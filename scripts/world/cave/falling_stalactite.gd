class_name FallingStalactite
extends Node3D
## A loose stalactite. It looks like any other, with a small hint: when you're close a thin
## trickle of grit falls from its root now and then, with a faint tick of rock. Swim under it and
## it cracks (loud), shudders with grit pouring off it for most of a second, then drops.
## A direct hit does 40 damage. It shatters on the floor and stays there as rubble.

enum S { HANGING, SHAKING, FALLING, FALLEN }

var world: World
var site: CaveSite
var state: S = S.HANGING
var length := 2.0
var top := Vector3.ZERO
var _mesh: MeshInstance3D
var _grit: CPUParticles3D
var _t := 0.0
var _tick_t := 0.0
var _vel := 0.0
var _floor_y := 0.0
var _rng := RandomNumberGenerator.new()


func setup(w: World, s: CaveSite, at: Vector3, l: float) -> void:
	world = w
	site = s
	top = at
	length = l
	name = "LooseStalactite"
	_rng.seed = int(at.x * 131.0 + at.z * 17.0)
	global_position = at
	_floor_y = at.y - site.cave.trace(at + Vector3.DOWN * 0.4, Vector3.DOWN, 40.0) - 0.4
	var k := MeshKit.new()
	k.lathe([Vector2(0.0, -1.0), Vector2(0.06, -0.92), Vector2(0.12, -0.7), Vector2(0.15, -0.5), Vector2(0.2, -0.25), Vector2(0.24, -0.02), Vector2(0.0, 0.0)], 9,
		Transform3D(Basis().scaled(Vector3(length * 0.75, length, length * 0.75)), Vector3.ZERO), Color(0.8, 0.76, 0.66))
	_mesh = MeshInstance3D.new()
	_mesh.mesh = k.commit()
	_mesh.material_override = Shaders.formation()
	add_child(_mesh)
	# A hairline crack near the root: you only see it if you look up (with a lamp).
	var ck := MeshKit.new()
	ck.cylinder(0.238 * 0.75 * length * 1.04, 0.236 * 0.75 * length * 1.04, 0.035, Transform3D(Basis(), Vector3(0, -0.07 * length, 0)), Color(0.12, 0.1, 0.08), 9, false)
	var crack := MeshInstance3D.new()
	crack.mesh = ck.commit()
	var cm := StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.roughness = 1.0
	crack.material_override = cm
	_mesh.add_child(crack)
	_grit = CPUParticles3D.new()
	_grit.amount = 16
	_grit.lifetime = 1.6
	_grit.emitting = false
	_grit.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_grit.emission_sphere_radius = 0.18
	_grit.direction = Vector3.DOWN
	_grit.spread = 12.0
	_grit.initial_velocity_min = 0.2
	_grit.initial_velocity_max = 0.6
	_grit.gravity = Vector3(0, -2.5, 0)
	_grit.scale_amount_min = 0.6
	_grit.scale_amount_max = 1.4
	var gm := BoxMesh.new()
	gm.size = Vector3(0.025, 0.025, 0.025)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.7, 0.66, 0.56)
	gm.material = gmat
	_grit.mesh = gm
	_grit.position = Vector3(0, -0.1, 0)
	add_child(_grit)


func trigger() -> void:
	if state != S.HANGING:
		return
	if world.coop != null:
		world.coop.creature_event(self, "trigger", [])
	state = S.SHAKING
	_t = 0.0
	Sfx.play_at("rock_crack", site, top, 6.0, _rng.randf_range(0.9, 1.1), 40.0)
	world.noise_event(top, 18.0)
	_grit.amount = 40
	_grit.emitting = true


func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	var p := world.player
	var pp := p.global_position + Vector3(0, 0.9, 0)
	var hd := Vector2(pp.x - top.x, pp.z - top.z).length()
	match state:
		S.HANGING:
			if not Dev.monsters:
				return
			# The hint: grit trickles and the rock ticks when you're close.
			if hd < Balance.STALACTITE_WARN_R and pp.y < top.y:
				_tick_t -= delta
				if _tick_t <= 0.0:
					_tick_t = _rng.randf_range(1.5, 3.5)
					_grit.restart()
					_grit.emitting = true
					Sfx.play_at("pebbles", site, top, -10.0, _rng.randf_range(0.9, 1.2), 15.0)
			# Anyone swimming under it brings it down (the host decides for everyone).
			if Net.is_host():
				for pl in (world.coop.all_players() if world.coop != null else [p]):
					var q := pl as Player
					if q.dead:
						continue
					var qp := q.global_position + Vector3(0, 0.9, 0)
					var qd := Vector2(qp.x - top.x, qp.z - top.z).length()
					if qd < Balance.STALACTITE_TRIGGER_R and qp.y < top.y - 0.5 and qp.y > _floor_y - 1.0:
						trigger()
						break
		S.SHAKING:
			_t += delta
			var a := 0.06 * minf(_t * 3.0, 1.0)
			_mesh.rotation = Vector3(sin(_t * 47.0) * a, 0, cos(_t * 53.0) * a)
			if _t >= Balance.STALACTITE_SHAKE:
				state = S.FALLING
				_vel = 0.5
				_grit.emitting = false
		S.FALLING:
			_vel = minf(_vel + 9.0 * delta, 11.0)
			global_position.y -= _vel * delta
			_mesh.rotation = _mesh.rotation.lerp(Vector3.ZERO, delta * 4.0)
			# Hit you? (the falling cone against your body)
			var tip := global_position + Vector3.DOWN * length
			# Cone axis against your body (feet to head).
			var body_a := p.global_position + Vector3(0, 0.2, 0)
			var body_b := p.global_position + Vector3(0, 1.6, 0)
			var cl := Geometry3D.get_closest_points_between_segments(global_position, tip, body_a, body_b)
			if (cl[0] as Vector3).distance_to(cl[1]) < 0.65 and not p.dead:
				p.take_hit(Balance.STALACTITE_DAMAGE, "Speared by a falling stalactite", global_position)
				Sfx.play_at("rock_fall", site, pp, 4.0, 1.4)
				_shatter()
				return
			if tip.y <= _floor_y:
				_shatter()


func _shatter() -> void:
	state = S.FALLEN
	Sfx.play_at("rock_fall", site, global_position + Vector3.DOWN * length, 4.0, _rng.randf_range(1.1, 1.3), 40.0)
	world.noise_event(global_position, 25.0)
	# Lie broken on the floor in a few pieces.
	global_position.y = _floor_y + 0.2
	_mesh.rotation = Vector3(PI * 0.5, _rng.randf() * TAU, 0)
	_mesh.scale = Vector3(1.0, 0.45, 1.0)
	for i in 3:
		var bit := MeshInstance3D.new()
		bit.mesh = _mesh.mesh
		bit.material_override = _mesh.material_override
		bit.scale = Vector3.ONE * _rng.randf_range(0.2, 0.35)
		bit.position = Vector3(_rng.randf_range(-1, 1), -0.1, _rng.randf_range(-1, 1))
		bit.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0)
		add_child(bit)
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.amount = 24
	puff.lifetime = 2.5
	puff.explosiveness = 0.9
	puff.direction = Vector3.UP
	puff.spread = 80.0
	puff.initial_velocity_min = 0.4
	puff.initial_velocity_max = 1.2
	puff.damping_min = 0.8
	puff.damping_max = 1.2
	puff.scale_amount_min = 2.0
	puff.scale_amount_max = 4.0
	var dm := SphereMesh.new()
	dm.radius = 0.12
	dm.height = 0.24
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.5, 0.47, 0.4, 0.2)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.material = dmat
	puff.mesh = dm
	add_child(puff)
	puff.emitting = true


func is_hanging() -> bool:
	return state == S.HANGING


# ------------------------------------------------------------------ co-op
# The host decides when it drops; then every machine lets it fall and checks its own diver.

func net_spawn_args() -> Array:
	return [top, length]


func net_build(w: World, s: Location, a: Array) -> void:
	setup(w, s as CaveSite, a[0], float(a[1]))
	if s is CaveSite:
		(s as CaveSite).traps.append(self)


func net_event(ev: String, _args: Array) -> void:
	if ev == "trigger":
		trigger()
