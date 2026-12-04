class_name UnderwaterFX
extends Node
## Everything that changes when the camera goes under: fog/ambient by depth, screen distortion +
## vignette, god rays, marine snow and muffled audio. Runs per-camera (co-op friendly).

const SHAFT_COUNT := 22
const SHAFT_AREA := 34.0

var world: World
var snow: CPUParticles3D
var hurt := 0.0
var _overlay: ColorRect
var _overlay_mat: ShaderMaterial
var _shafts: MultiMeshInstance3D
var _shaft_mat: ShaderMaterial
var _shaft_base: Array = []
var _strength := 0.0
var _was_under := false


func setup(w: World) -> void:
	world = w
	name = "UnderwaterFX"
	_build_snow()
	_build_shafts()
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_mat = Shaders.screen_underwater()
	_overlay.material = _overlay_mat
	layer.add_child(_overlay)


func _build_snow() -> void:
	snow = CPUParticles3D.new()
	snow.name = "MarineSnow"
	snow.amount = 420
	snow.lifetime = 7.0
	snow.preprocess = 4.0
	snow.local_coords = false
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(12, 8, 12)
	snow.direction = Vector3(0, -1, 0)
	snow.spread = 180.0
	snow.initial_velocity_min = 0.02
	snow.initial_velocity_max = 0.12
	snow.gravity = Vector3(0, -0.04, 0)
	snow.scale_amount_min = 0.5
	snow.scale_amount_max = 1.4
	var m := SphereMesh.new()
	m.radius = 0.012
	m.height = 0.024
	m.radial_segments = 4
	m.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.95, 0.9, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material = mat
	snow.mesh = m
	snow.emitting = false
	world.player.camera.add_child(snow)


func _build_shafts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = MeshKit.cross_quads(3.2, 42.0)
	mm.instance_count = SHAFT_COUNT
	for i in SHAFT_COUNT:
		_shaft_base.append(Vector2(rng.randf_range(-SHAFT_AREA, SHAFT_AREA), rng.randf_range(-SHAFT_AREA, SHAFT_AREA)))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf_range(0.0, 0.8), rng.randf_range(0.5, 1.0), 0))
		mm.set_instance_transform(i, Transform3D())
	_shafts = MultiMeshInstance3D.new()
	_shafts.name = "LightShafts"
	_shafts.multimesh = mm
	_shaft_mat = Shaders.light_shaft()
	_shafts.material_override = _shaft_mat
	_shafts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shafts.custom_aabb = AABB(Vector3(-200, -120, -200), Vector3(400, 240, 400))
	world.add_child(_shafts)


func _process(delta: float) -> void:
	if world == null or world.player == null or world.location == null:
		return
	var env := world.env
	var loc := world.location
	var cam := world.player.camera
	var cam_pos := cam.global_position
	var under := not world.player.camera_in_air()
	var depth := maxf(Balance.WATER_Y - cam_pos.y, 0.0)
	var p := world.player

	_strength = move_toward(_strength, 1.0 if under else 0.0, delta * 3.0)
	hurt = maxf(hurt - delta * 1.8, 0.0)
	_overlay_mat.set_shader_parameter("strength", _strength)
	_overlay_mat.set_shader_parameter("hurt", hurt)
	var low_air := 0.0
	if p.head_under and not Dev.god_mode:
		low_air = clampf((40.0 - p.oxygen) / 40.0, 0.0, 1.0)
	_overlay_mat.set_shader_parameter("low_air", low_air)

	if under != _was_under:
		_was_under = under
		snow.emitting = under
		Sfx.set_underwater(under)

	# God rays: around the camera, fading with depth.
	# Inside a cave: daylight dies off quickly with distance from the way out.
	var dark := 0.0
	if loc.has_method("cave_darkness"):
		dark = float(loc.call("cave_darkness", cam_pos))
	var shaft_amt := 0.0
	if under and loc.light_shafts and not Dev.fullbright:
		shaft_amt = clampf(1.0 - depth / 55.0, 0.0, 1.0) * (1.0 - dark)
	_shaft_mat.set_shader_parameter("visible_amount", shaft_amt)
	_shafts.visible = shaft_amt > 0.01
	if _shafts.visible:
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(10.0)) * Basis(Vector3.FORWARD, deg_to_rad(6.0))
		for i in SHAFT_COUNT:
			var b: Vector2 = _shaft_base[i]
			var rx := fposmod(b.x - cam_pos.x + SHAFT_AREA, SHAFT_AREA * 2.0) - SHAFT_AREA
			var rz := fposmod(b.y - cam_pos.z + SHAFT_AREA, SHAFT_AREA * 2.0) - SHAFT_AREA
			_shafts.multimesh.set_instance_transform(i, Transform3D(tilt, Vector3(cam_pos.x + rx, Balance.WATER_Y, cam_pos.z + rz)))

	if Dev.fullbright:
		env.fog_enabled = false
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(1, 1, 1)
		env.ambient_light_energy = 1.3
		world.sun.light_energy = loc.sun_energy
		return

	env.fog_enabled = true
	if under:
		var t := clampf(depth / loc.dark_depth, 0.0, 1.0)
		var fog_c := loc.fog_color_shallow.lerp(loc.fog_color_deep, t)
		fog_c = fog_c.lerp(Color(0.004, 0.008, 0.01), dark * 0.92)
		env.background_mode = Environment.BG_COLOR
		env.background_color = fog_c
		env.fog_light_color = fog_c
		env.fog_light_energy = 1.0
		env.fog_density = loc.fog_density * (1.0 + t * 0.9)
		env.fog_sky_affect = 1.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = fog_c.lightened(0.35)
		env.ambient_light_energy = lerpf(0.85, 0.12, t) * (1.0 - dark * 0.93)
		var sunf := 1.0 - dark
		if loc.has_method("sun_factor"):
			sunf = minf(sunf, float(loc.call("sun_factor", cam_pos)))
		world.sun.light_energy = lerpf(loc.sun_energy * 0.85, loc.sun_energy * 0.08, t) * sunf
	elif p.cave_pocket != -1:
		# Up in a cave air bell: still air, pitch dark but for your lamp, a faint haze.
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.01, 0.012, 0.012)
		env.fog_light_color = Color(0.03, 0.035, 0.035)
		env.fog_light_energy = 1.0
		env.fog_density = 0.03
		env.fog_sky_affect = 1.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.25, 0.3, 0.3)
		env.ambient_light_energy = 0.05
		world.sun.light_energy = 0.0
	else:
		env.background_mode = Environment.BG_SKY
		env.fog_light_color = loc.air_fog_color
		env.fog_light_energy = 1.0
		env.fog_density = 0.0006
		env.fog_sky_affect = 0.05
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 1.0
		world.sun.light_energy = loc.sun_energy
