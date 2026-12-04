class_name GuideLine
extends Node3D
## A guideline laid by a GuideReel. Between tie-offs the line hangs with a little slack, sinks a
## touch and drapes over the rock (Rope.hang), and it drifts very slightly in the current (rope
## shader). The stretch from the last tie-off to the reel in your hand is simulated live, so it
## swings and sags behind you as you swim. A knot marks each tie-off and a line arrow every few
## metres points back toward where the line started (the way out). It glows faintly so you can
## find it in the dark, but fades into the murk with distance like everything else.

const ARROW_EVERY := 5.0
const R := 0.011
const COL := Color(0.92, 0.95, 0.55)

var points: PackedVector3Array = []      # tie-offs
var cave: Cave
var _segs: Array = []                    # settled curves between tie-offs
var _fixed: MeshInstance3D
var _arrows: MeshInstance3D
var _live_mi: MeshInstance3D
var _live := Rope.Live.new()
var _mat: ShaderMaterial
var _arrow_mat: StandardMaterial3D
var _since_arrow := 0.0
var _live_on := false


func begin(start: Vector3, c: Cave = null) -> void:
	name = "GuideLine"
	cave = c
	_live.cave = c
	_mat = Shaders.rope(0.35)
	_arrow_mat = StandardMaterial3D.new()
	_arrow_mat.vertex_color_use_as_albedo = true
	_arrow_mat.roughness = 0.6
	_arrow_mat.emission_enabled = true
	_arrow_mat.emission = Color(0.5, 0.25, 0.05)
	_arrow_mat.emission_energy_multiplier = 0.5
	_fixed = _make_mi(_mat)
	_arrows = _make_mi(_arrow_mat)
	_live_mi = _make_mi(_mat)
	points.append(start)
	_rebuild()


func _make_mi(m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	mi.extra_cull_margin = 2.0
	add_child(mi)
	return mi


func last_point() -> Vector3:
	return points[points.size() - 1]


func add_point(p: Vector3) -> void:
	var a := last_point()
	points.append(p)
	if a.distance_to(p) > 0.05:
		_segs.append(Rope.hang(a, p, 0.025, cave, false, 60))
	_rebuild()
	# The live stretch now starts from the new tie-off.
	_live.pts = PackedVector3Array()


## The live stretch from the last tie-off to the reel (call every frame while laying).
func set_live(to: Vector3, delta: float = 0.016) -> void:
	var a := last_point()
	if a.distance_to(to) < 0.03:
		_live_mi.visible = false
		return
	_live.update(a, to, 0.04, delta)
	var m := Rope.Mesher.new()
	m.add(_live.pts, R, COL, 4, 0.0)
	_live_mi.mesh = m.commit()
	_live_mi.visible = true
	_live_on = true


func finish() -> void:
	_live_mi.visible = false
	_live_on = false


func _rebuild() -> void:
	var m := Rope.Mesher.new()
	var k := MeshKit.new()
	_since_arrow = 0.0
	for seg in _segs:
		var pts: PackedVector3Array = seg
		m.add(pts, R, COL, 4, 1.0)
		# Arrows every ARROW_EVERY metres along the hanging line, pointing back to the start.
		for i in range(1, pts.size()):
			var d := pts[i].distance_to(pts[i - 1])
			_since_arrow += d
			if _since_arrow >= ARROW_EVERY:
				_since_arrow = 0.0
				var back := (pts[i - 1] - pts[i]).normalized()
				k.cylinder(0.05, 0.0, 0.11, Transform3D(MeshKit.basis_y(back).scaled(Vector3(1.0, 1.0, 0.25)), pts[i]), Color(1.0, 0.55, 0.12), 3)
	for i in points.size():
		k.sphere(0.045 if i == 0 else 0.028, Transform3D(Basis(), points[i]), Color(1.0, 0.95, 0.5) if i == 0 else COL, 3, 5)
	_fixed.mesh = m.commit()
	_arrows.mesh = k.commit()


## Total laid length (tie-off to tie-off).
func length() -> float:
	var t := 0.0
	for i in range(1, points.size()):
		t += points[i - 1].distance_to(points[i])
	return t
