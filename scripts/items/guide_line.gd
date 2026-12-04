class_name GuideLine
extends Node3D
## A guideline laid by a GuideReel: a thin bright line between tie-offs, with a small knot at each
## tie-off and a line arrow every few metres. Every arrow points back toward where the line
## started (the way out). Glows faintly so it reads in the dark, but fades into the murk with
## distance like everything else.

const ARROW_EVERY := 5.0
const R := 0.012

var points: PackedVector3Array = []
var _fixed: MeshInstance3D
var _live: MeshInstance3D
var _mat: StandardMaterial3D
var _since_arrow := 0.0
var _kit: MeshKit


func begin(start: Vector3) -> void:
	name = "GuideLine"
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fixed = MeshInstance3D.new()
	_fixed.material_override = _mat
	_fixed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fixed.top_level = true
	add_child(_fixed)
	_live = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = R
	cm.bottom_radius = R
	cm.height = 1.0
	cm.radial_segments = 4
	cm.rings = 1
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.9, 1.0, 0.35)
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.material = lm
	_live.mesh = cm
	_live.top_level = true
	_live.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_live)
	_kit = MeshKit.new()
	points.append(start)
	_knot(start, true)
	_rebuild()


func last_point() -> Vector3:
	return points[points.size() - 1]


func add_point(p: Vector3) -> void:
	var a := last_point()
	points.append(p)
	var seg := p - a
	var l := seg.length()
	if l > 0.01:
		var col := Color(0.9, 1.0, 0.35)
		_kit.cylinder(R, R, l, Transform3D(MeshKit.basis_y(seg / l), (a + p) * 0.5), col, 4, false)
		# Arrows every ARROW_EVERY metres of line, pointing back toward the start.
		var along := ARROW_EVERY - _since_arrow
		while along < l:
			var at := a + seg / l * along
			_kit.cylinder(0.05, 0.0, 0.11, Transform3D(MeshKit.basis_y(-seg / l).scaled(Vector3(1.0, 1.0, 0.25)), at), Color(1.0, 0.55, 0.12), 3)
			along += ARROW_EVERY
		_since_arrow = l - (along - ARROW_EVERY)
	_knot(p, false)
	_rebuild()


func set_live(to: Vector3) -> void:
	var a := last_point()
	var d := to - a
	if d.length() < 0.02:
		_live.visible = false
		return
	_live.visible = true
	_live.global_transform = Transform3D(MeshKit.basis_y(d.normalized()).scaled(Vector3(1.0, d.length(), 1.0)), (a + to) * 0.5)


func finish() -> void:
	_live.visible = false


func _knot(p: Vector3, first: bool) -> void:
	_kit.sphere(0.05 if first else 0.03, Transform3D(Basis(), p), Color(1.0, 0.95, 0.5) if first else Color(0.9, 1.0, 0.35), 3, 5)


func _rebuild() -> void:
	_fixed.mesh = _kit.commit()


## Total laid length.
func length() -> float:
	var t := 0.0
	for i in range(1, points.size()):
		t += points[i - 1].distance_to(points[i])
	return t
