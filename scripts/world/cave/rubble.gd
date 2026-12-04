class_name Rubble
extends Node3D
## A passage collapse. Boulders drop from the roof over about a second with stones, a cloud of dust
## and a rumble; then the passage is filled with solid rock for good (Cave.apply_plug changes the
## distance field itself, so the walls, collision and the olms' navigation all agree it's sealed).
## Until the new rock is meshed a temporary cylinder blocks it. The broken boulders stay heaped
## against both faces of the plug. The cave layout guarantees there's always another way round
## (Cave.connected_without), and the plug is placed so its rim is buried in rock all round.

var radius := 2.0
var passage := -1
var spot := {}
var sealed := false
var _cave: Cave
var _temp: StaticBody3D
var _rocks: Array = []           # [MeshInstance3D, final position, start delay]
var _t := 0.0
var _done := false


func build(site: Node3D, cave: Cave, pi: int, spot_: Dictionary, sd: int) -> void:
	name = "Rubble"
	passage = pi
	spot = spot_
	_cave = cave
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var at: Vector3 = spot["center"]
	var along: Vector3 = spot["dir"]
	var half: float = spot["half"]
	radius = spot["r"]
	global_position = at
	# Collision until the rock is in place: a thick disc across the whole passage.
	_temp = StaticBody3D.new()
	_temp.collision_layer = Layers.WORLD
	_temp.collision_mask = 0
	add_child(_temp)
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = half * 2.0
	var cs := CollisionShape3D.new()
	cs.shape = sh
	cs.basis = MeshKit.basis_y(along)
	_temp.add_child(cs)
	var tw := (radius - 0.5)   # passage half-size, roughly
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
		# Heaped against both faces of the plug, piled higher at the bottom (they fell).
		var side := 1.0 if i % 2 == 0 else -1.0
		var u := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := along.cross(u).normalized()
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * tw * 0.9
		var disc := u * cos(a) * rr + v * sin(a) * rr
		disc.y = -absf(disc.y) * 0.7       # more of them low down
		var final := disc + along * side * (half + rng.randf_range(0.0, 0.9) * (1.0 - rr / maxf(tw, 0.1)) + 0.1)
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
	if _done and sealed:
		set_process(false)
		return
	_t += delta
	var all := true
	for e in _rocks:
		if _done:
			break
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
	if all and not _done:
		_done = true
	# Once the boulders are down, turn the passage into solid rock (dust hides the swap).
	if not sealed and _t > 1.3:
		sealed = true
		_cave.apply_plug(spot, _on_sealed)


func _on_sealed() -> void:
	if is_instance_valid(_temp):
		_temp.queue_free()


## Seal immediately (tests / dev).
func seal_now() -> void:
	if not sealed:
		sealed = true
		_cave.apply_plug(spot, _on_sealed)
	_cave.flush_remesh()
