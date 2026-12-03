class_name FishSchool
extends MultiMeshInstance3D
## A school of small fish (one MultiMesh, one draw call) animated entirely on the GPU: the CPU never
## touches the fish after setup, so dozens of schools cost almost nothing per frame.
##   - school mode: the whole school follows a looping path around `home`.
##   - resident mode: each fish circles its own home spot near coral.
## Fish scatter away from the diver and from sharks through two global shader values that
## AmbientLife updates once per frame (fish_threat_a / fish_threat_b).

var world: World
var count := 24
var resident := false
var home := Vector3.ZERO
var path_radius := Vector2(18, 12)
var path_speed := 0.12
var colors: Array = [Color(1.0, 0.85, 0.2)]
var variant := 0
var fish_scale := 1.0
var resident_radius := 1.0    # how far residents roam around their home spot
var spread := 2.4             # school: how loose the school is

var _rng := RandomNumberGenerator.new()


static var _globals_ok := false


static func ensure_globals() -> void:
	if _globals_ok:
		return
	_globals_ok = true
	for n in ["fish_threat_a", "fish_threat_b"]:
		RenderingServer.global_shader_parameter_add(n, RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(0, -999, 0))


static func set_threats(a: Vector3, b: Vector3) -> void:
	RenderingServer.global_shader_parameter_set("fish_threat_a", a)
	RenderingServer.global_shader_parameter_set("fish_threat_b", b)


func setup(w: World, n: int, center: Vector3, rng_seed: int) -> void:
	ensure_globals()
	world = w
	count = n
	home = center
	_rng.seed = rng_seed
	top_level = true
	global_transform = Transform3D.IDENTITY
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = ReefFlora.get_mesh("fish", variant)
	mm.instance_count = count
	for i in count:
		var c: Color = colors[_rng.randi() % colors.size()]
		mm.set_instance_color(i, c.lightened(_rng.randf_range(-0.1, 0.15)))
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		var o := Vector3.ZERO
		if not resident:
			o = Vector3(_rng.randf_range(-spread, spread), _rng.randf_range(-1.0, 1.0) * spread * 0.4, _rng.randf_range(-spread, spread))
		mm.set_instance_custom_data(i, Color(o.x, o.y, o.z, _rng.randf()))
	multimesh = mm
	var mat := Shaders.fish_school() as ShaderMaterial
	mat.set_shader_parameter("mode", 1 if resident else 0)
	mat.set_shader_parameter("home", home)
	mat.set_shader_parameter("path_r", path_radius)
	mat.set_shader_parameter("path_speed", path_speed)
	mat.set_shader_parameter("phase0", _rng.randf() * TAU)
	mat.set_shader_parameter("fish_scale", fish_scale)
	mat.set_shader_parameter("res_radius", resident_radius)
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not resident:
		var ext := Vector3(path_radius.x + spread + 6.0, 4.0 + spread, path_radius.y + spread + 6.0)
		mm.custom_aabb = AABB(home - ext, ext * 2.0)
		visibility_range_end = 75.0
		visibility_range_end_margin = 8.0


## For residents: give each fish its own home spot (stored in the instance's custom data).
func set_homes(points: Array) -> void:
	if multimesh == null or points.is_empty():
		return
	var box := AABB(points[0], Vector3.ZERO)
	for i in mini(points.size(), count):
		var p: Vector3 = points[i]
		var cd := multimesh.get_instance_custom_data(i)
		multimesh.set_instance_custom_data(i, Color(p.x, p.y, p.z, cd.a))
		box = box.expand(p)
	multimesh.custom_aabb = box.grow(resident_radius * 2.0 + 6.0)
