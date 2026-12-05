class_name Flare
extends Item
## Click (use) to ignite. Once lit it burns forever: hold it as a red light,
## or drop it to mark your path / light a room. Not sellable.

var lit := false
var _light: OmniLight3D
var _tip: MeshInstance3D
var _tip_mat: StandardMaterial3D
var _sparks: CPUParticles3D
var _t := 0.0


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	super.setup(id, def, rng)
	value = 0

	_tip_mat = StandardMaterial3D.new()
	_tip_mat.albedo_color = Color(0.6, 0.1, 0.08)
	_tip = MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 0.026
	m.bottom_radius = 0.034
	m.height = 0.05
	_tip.mesh = m
	_tip.material_override = _tip_mat
	_tip.position = Vector3(0, 0.145, 0)
	_visual.add_child(_tip)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.16, 0.1)
	_light.omni_range = Balance.FLARE_RANGE
	_light.light_energy = Balance.FLARE_ENERGY
	_light.shadow_enabled = false
	_light.position = Vector3(0, 0.25, 0)
	_light.visible = false
	_visual.add_child(_light)

	_sparks = CPUParticles3D.new()
	_sparks.amount = 20
	_sparks.lifetime = 1.4
	_sparks.local_coords = false
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_sparks.emission_sphere_radius = 0.03
	_sparks.direction = Vector3.UP
	_sparks.spread = 25.0
	_sparks.initial_velocity_min = 0.2
	_sparks.initial_velocity_max = 0.6
	_sparks.gravity = Vector3(0, 0.6, 0)
	_sparks.scale_amount_min = 0.5
	_sparks.scale_amount_max = 1.2
	var pm := SphereMesh.new()
	pm.radius = 0.018
	pm.height = 0.036
	pm.radial_segments = 6
	pm.rings = 3
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(1.0, 0.45, 0.3)
	pmat.emission_enabled = true
	pmat.emission = Color(1.0, 0.3, 0.2)
	pmat.emission_energy_multiplier = 2.0
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.material = pmat
	_sparks.mesh = pm
	_sparks.position = Vector3(0, 0.17, 0)
	_sparks.emitting = false
	_visual.add_child(_sparks)


func use_item(_player: Node) -> void:
	if not lit:
		ignite()


func ignite() -> void:
	if lit:
		return
	lit = true
	net_touch()
	Sfx.play_at("flare_ignite", self, global_position, -2.0)
	var hiss := AudioStreamPlayer3D.new()
	hiss.stream = Sfx.stream("flare_loop")
	hiss.volume_db = -12.0
	hiss.max_distance = 14.0
	hiss.unit_size = 3.0
	hiss.autoplay = true
	_visual.add_child(hiss)
	hiss.play()
	display_name = "Lit Flare"
	_light.visible = true
	_sparks.emitting = true
	_tip_mat.albedo_color = Color(1.0, 0.35, 0.25)
	_tip_mat.emission_enabled = true
	_tip_mat.emission = Color(1.0, 0.15, 0.1)
	_tip_mat.emission_energy_multiplier = 4.0


func _process(delta: float) -> void:
	super._process(delta)
	if lit:
		_t += delta
		_light.light_energy = Balance.FLARE_ENERGY * (0.85 + 0.15 * sin(_t * 23.0) * sin(_t * 7.0))


func net_extra() -> Dictionary:
	return {"lit": lit}


func net_apply_extra(d: Dictionary) -> void:
	if bool(d.get("lit", false)) and not lit:
		ignite()


func get_inspect_text() -> String:
	return super.get_inspect_text() + "\nlit: %s   light range %.0f m" % [lit, Balance.FLARE_RANGE]
