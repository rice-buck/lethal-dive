class_name Rubble
extends Node3D
## A passage collapse: boulders drop from the roof over about a second, with a cloud of dust and a
## rumble, and end up plugging the passage completely (a sphere of collision wider than the tunnel).
## The cave layout guarantees there's always another way round (Cave.connected_without).

var radius := 2.0
var passage := -1
var _rocks: Array = []           # [MeshInstance3D, final position, start delay]
var _t := 0.0
var _done := false


func build(site: Node3D, cave: Cave, pi: int, t: float, sd: int) -> void:
	name = "Rubble"
	passage = pi
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var ps: Dictionary = cave.passages[pi]
	var at := cave.passage_point(pi, t)
	var ahead := cave.passage_point(pi, minf(t + 0.05, 1.0)) - cave.passage_point(pi, maxf(t - 0.05, 0.0))
	var along := ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD
	radius = maxf(float(ps["w"]), float(ps["h"])) + 0.6
	global_position = at
	# Collision: a plug wider than the passage, so nothing gets through.
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	add_child(body)
	var sh := SphereShape3D.new()
	sh.radius = radius
	var cs := CollisionShape3D.new()
	cs.shape = sh
	body.add_child(cs)
	# Visual: a heap of broken rock filling the passage, a few big slabs on top.
	var mat := Shaders.cave_rock()
	var n := int(clampf(radius * 7.0, 10.0, 30.0))
	for i in n:
		var k := MeshKit.new()
		var s := rng.randf_range(0.35, 0.9) * clampf(radius / 2.0, 0.7, 1.6)
		k.rock(1.0, Transform3D(Basis().scaled(Vector3(s, s * rng.randf_range(0.45, 0.8), s * rng.randf_range(0.7, 1.1))), Vector3.ZERO), Color(0.62, 0.62, 0.62), rng.randi(), 4, 6, 0.45)
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit()
		mi.material_override = mat
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		dir -= along * dir.dot(along) * 0.6
		var final := dir * rng.randf_range(0.0, radius * 0.85)
		mi.position = final + Vector3.UP * rng.randf_range(2.0, 4.0)
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		mi.visible = false
		add_child(mi)
		_rocks.append([mi, final, rng.randf_range(0.0, 0.8)])
	# Falling stones and a brief dust cloud.
	var stones := CPUParticles3D.new()
	stones.one_shot = true
	stones.amount = 60
	stones.lifetime = 1.6
	stones.explosiveness = 0.6
	stones.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	stones.emission_sphere_radius = radius
	stones.position = Vector3.UP * radius
	stones.direction = Vector3.DOWN
	stones.spread = 25.0
	stones.initial_velocity_min = 1.0
	stones.initial_velocity_max = 3.0
	stones.gravity = Vector3(0, -6.0, 0)
	stones.scale_amount_min = 0.5
	stones.scale_amount_max = 2.0
	var sm := BoxMesh.new()
	sm.size = Vector3(0.07, 0.06, 0.08)
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.45, 0.42, 0.37)
	sm.material = smat
	stones.mesh = sm
	add_child(stones)
	stones.emitting = true
	var dust := CPUParticles3D.new()
	dust.one_shot = true
	dust.amount = 40
	dust.lifetime = 4.0
	dust.explosiveness = 0.8
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = radius * 0.8
	dust.direction = Vector3.UP
	dust.spread = 180.0
	dust.initial_velocity_min = 0.3
	dust.initial_velocity_max = 1.2
	dust.damping_min = 0.6
	dust.damping_max = 1.0
	dust.scale_amount_min = 3.0
	dust.scale_amount_max = 7.0
	var dm := SphereMesh.new()
	dm.radius = 0.15
	dm.height = 0.3
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.45, 0.42, 0.35, 0.18)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.material = dmat
	dust.mesh = dm
	add_child(dust)
	dust.emitting = true
	Sfx.play_at("rock_fall", site, at, 6.0, 0.8, 60.0)
	Sfx.play_at("cave_rumble", site, at, 4.0, 1.2, 80.0)


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var all := true
	for e in _rocks:
		var mi: MeshInstance3D = e[0]
		var final: Vector3 = e[1]
		var start: float = e[2]
		var k := clampf((_t - start) / 0.5, 0.0, 1.0)
		if k <= 0.0:
			all = false
			continue
		mi.visible = true
		mi.position = mi.position.lerp(final, k * k)
		if k < 1.0:
			all = false
	if all:
		_done = true
