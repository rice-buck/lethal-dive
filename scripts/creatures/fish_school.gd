class_name FishSchool
extends MultiMeshInstance3D
## A school of small fish (one MultiMesh) swimming a looping path, scattering from divers and sharks.
## Also used in "resident" mode: each fish circles its own home spot near coral.

var world: World
var count := 24
var resident := false
var home := Vector3.ZERO
var path_radius := Vector2(18, 12)
var path_speed := 0.12
var colors: Array = [Color(1.0, 0.85, 0.2)]
var variant := 0
var fish_scale := 1.0
var resident_radius := 1.0    # how far residents roam around their home (x)

var _offsets: Array = []      # Vector3 per fish (school offset or resident home)
var _flee: Array = []         # Vector3 per fish, current scatter displacement
var _params: Array = []       # Vector3(radius, speed, phase) for residents
var _prev: Array = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(w: World, n: int, center: Vector3, rng_seed: int) -> void:
	world = w
	count = n
	home = center
	_rng.seed = rng_seed
	_t = _rng.randf() * 100.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = ReefFlora.get_mesh("fish", variant)
	mm.instance_count = count
	for i in count:
		if resident:
			_offsets.append(Vector3.ZERO)
			_params.append(Vector3(_rng.randf_range(0.5, 1.6) * resident_radius, _rng.randf_range(0.6, 1.4) / resident_radius * (1.0 if _rng.randf() < 0.5 else -1.0), _rng.randf() * TAU))
		else:
			_offsets.append(Vector3(_rng.randf_range(-2.4, 2.4), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-2.4, 2.4)))
			_params.append(Vector3(0, 0, _rng.randf() * TAU))
		_flee.append(Vector3.ZERO)
		_prev.append(center)
		var c: Color = colors[_rng.randi() % colors.size()]
		mm.set_instance_color(i, c.lightened(_rng.randf_range(-0.1, 0.15)))
		mm.set_instance_custom_data(i, Color(_rng.randf(), _rng.randf(), 0, 0))
		mm.set_instance_transform(i, Transform3D(Basis(), center))
	multimesh = mm
	material_override = Shaders.fish()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## For residents: give each fish its own home spot.
func set_homes(points: Array) -> void:
	for i in mini(points.size(), count):
		_offsets[i] = points[i]
		_prev[i] = points[i]


func _process(delta: float) -> void:
	if multimesh == null:
		return
	_t += delta
	var threats: Array = []
	if world != null and world.player != null:
		threats.append(world.player.global_position + Vector3(0, 1.0, 0))
	if world != null and world.location != null:
		for s in world.location.get_threat_points():
			threats.append(s)
	var center := home
	var heading := Vector3.FORWARD
	if not resident:
		var a := _t * path_speed
		center = home + Vector3(cos(a) * path_radius.x, sin(a * 2.0) * 1.5, sin(a) * path_radius.y)
		var ahead := home + Vector3(cos(a + 0.05) * path_radius.x, sin((a + 0.05) * 2.0) * 1.5, sin(a + 0.05) * path_radius.y)
		heading = (ahead - center).normalized()
	for i in count:
		var base: Vector3
		if resident:
			var pr: Vector3 = _params[i]
			var ang := _t * pr.y + pr.z
			var h: Vector3 = _offsets[i]
			base = h + Vector3(cos(ang) * pr.x, sin(_t * 0.9 + pr.z) * 0.25, sin(ang) * pr.x)
		else:
			var o: Vector3 = _offsets[i]
			var pr2: Vector3 = _params[i]
			o += Vector3(sin(_t * 1.3 + pr2.z), sin(_t * 0.9 + pr2.z * 2.0) * 0.5, cos(_t * 1.1 + pr2.z)) * 0.35
			base = center + o
		# Scatter away from threats.
		var flee: Vector3 = _flee[i]
		var push := Vector3.ZERO
		for tp in threats:
			var tv: Vector3 = tp
			var d := base + flee - tv
			var dist := d.length()
			if dist < 5.0 and dist > 0.01:
				push += d / dist * (5.0 - dist) * 1.4
		flee = flee.lerp(push, clampf(delta * 2.5, 0.0, 1.0))
		_flee[i] = flee
		var pos := base + flee
		var prev: Vector3 = _prev[i]
		var vel := pos - prev
		var dir := vel.normalized() if vel.length() > 0.0005 else heading
		dir.y = clampf(dir.y, -0.6, 0.6)
		_prev[i] = pos
		var fb := Basis.looking_at(dir.normalized(), Vector3.UP).scaled(Vector3.ONE * fish_scale)
		multimesh.set_instance_transform(i, Transform3D(fb, to_local(pos)))
