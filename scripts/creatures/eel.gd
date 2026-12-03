class_name Eel
extends Node3D
## Moray-style eel living in a rock den on the reef.
##   HIDDEN  — tucked inside; now and then its head peeks out.
##   WATCH   — you came within ~8 m: head out, eyes glowing, hiss. Back off!
##   STRIKE  — you came within reach: it lunges and bites, then pulls back.
##   RETRACT — returns to the den, short cooldown.
## Its body is a chain anchored inside the den, so it can never leave home (reach ~3.5 m).

enum S { HIDDEN, WATCH, STRIKE, RETRACT }

const SEGMENTS := 16
const SEG_LEN := 0.27
const ANCHOR_DEPTH := 0.9

var world: World
var den_mouth := Vector3.ZERO
var den_dir := Vector3.FORWARD
var state: S = S.HIDDEN

var _points: Array = []
var _segs: Array = []
var _head: Node3D
var _jaw: Node3D
var _eye_mat: StandardMaterial3D
var _head_target := Vector3.ZERO
var _state_t := 0.0
var _cool := 0.0
var _peek_t := 0.0
var _bit := false
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(w: World, mouth: Vector3, outward: Vector3, rng_seed: int) -> void:
	world = w
	den_mouth = mouth
	den_dir = outward.normalized()
	name = "Eel"
	add_to_group("monsters")
	_rng.seed = rng_seed
	_peek_t = _rng.randf_range(3.0, 9.0)
	var anchor := _anchor()
	for i in SEGMENTS + 1:
		_points.append(anchor + den_dir * 0.01 * float(SEGMENTS - i))
	_build_mesh()
	_head_target = den_mouth - den_dir * 0.25


func _anchor() -> Vector3:
	return den_mouth - den_dir * ANCHOR_DEPTH


func reach() -> float:
	return SEGMENTS * SEG_LEN - ANCHOR_DEPTH - 0.3


# ------------------------------------------------------------------ build

func _build_mesh() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.35
	for i in SEGMENTS:
		var t := float(i) / float(SEGMENTS - 1)
		var r := lerpf(0.13, 0.05, pow(t, 1.3))
		var k := MeshKit.new()
		var base := Color(0.32, 0.36, 0.16).lerp(Color(0.24, 0.26, 0.12), t)
		k.sphere(1.0, Transform3D(Basis().scaled(Vector3(r, r * 1.15, SEG_LEN * 0.75)), Vector3.ZERO), base, 5, 10)
		var spots := RandomNumberGenerator.new()
		spots.seed = i * 13
		for sidx in 3:
			var a := spots.randf() * TAU
			k.sphere(r * 0.25, Transform3D(Basis(), Vector3(cos(a) * r * 0.85, sin(a) * r * 0.95, spots.randf_range(-0.08, 0.08))), Color(0.75, 0.72, 0.4), 3, 6)
		if i == SEGMENTS - 1:
			k.slab([Vector2(0.0, -0.05), Vector2(0.0, 0.18), Vector2(0.35, 0.05)], 0.015, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0, 0.05)), base.darkened(0.2))
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit()
		mi.material_override = mat
		add_child(mi)
		_segs.append(mi)
	# Head: points along -Z.
	_head = Node3D.new()
	add_child(_head)
	var hk := MeshKit.new()
	var skin := Color(0.34, 0.38, 0.17)
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.12, 0.15, 0.24)), Vector3(0, 0.02, -0.08)), skin, 6, 12)
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.09, 0.06, 0.14)), Vector3(0, 0.05, -0.27)), skin, 5, 10)
	for s in [-1.0, 1.0]:
		hk.rod(Vector3(0.05 * float(s), 0.08, -0.36), Vector3(0.06 * float(s), 0.13, -0.38), 0.012, 0.004, skin.darkened(0.3), 4)   # nostrils
	var hm := MeshInstance3D.new()
	hm.mesh = hk.commit()
	hm.material_override = mat
	_head.add_child(hm)
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.02, -0.05)
	_head.add_child(_jaw)
	var jk := MeshKit.new()
	jk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.08, 0.04, 0.22)), Vector3(0, -0.03, -0.18)), Color(0.55, 0.55, 0.35), 4, 10)
	for i in 6:
		for s in [-1.0, 1.0]:
			var z := -0.1 - i * 0.045
			jk.cylinder(0.008, 0.0, 0.04, Transform3D(Basis(), Vector3(0.055 * float(s), 0.01, z)), Color(0.95, 0.95, 0.88), 4, false)
	var jm := MeshInstance3D.new()
	jm.mesh = jk.commit()
	jm.material_override = mat
	_jaw.add_child(jm)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(0.9, 0.85, 0.2)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Color(1.0, 0.8, 0.1)
	_eye_mat.emission_energy_multiplier = 0.0
	for s in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.028
		em.height = 0.056
		eye.mesh = em
		eye.material_override = _eye_mat
		eye.position = Vector3(0.085 * float(s), 0.1, -0.2)
		_head.add_child(eye)


# ------------------------------------------------------------------ brain

func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	_t += delta
	_state_t += delta
	_cool = maxf(_cool - delta, 0.0)
	var p := world.player
	var target := p.global_position + Vector3(0, 0.9, 0)
	var valid := Dev.monsters and not p.dead and p.head_under and not p.in_air_pocket
	var dist := den_mouth.distance_to(target)
	var head := _points[0] as Vector3
	var mouth_out := den_mouth + den_dir * 0.55
	var head_speed := 3.0
	var gape := 0.0

	match state:
		S.HIDDEN:
			_head_target = den_mouth - den_dir * 0.25
			_peek_t -= delta
			if _peek_t < 0.0:
				_head_target = den_mouth + den_dir * 0.15
				if _peek_t < -2.0:
					_peek_t = _rng.randf_range(4.0, 10.0)
			if valid and dist < 8.0:
				_enter(S.WATCH)
		S.WATCH:
			var look := (target - mouth_out).normalized()
			_head_target = mouth_out + look * 0.2 + Vector3(sin(_t * 2.1), sin(_t * 1.7), 0) * 0.05
			gape = 0.25 + 0.15 * sin(_t * 3.0)
			if not valid or dist > 9.5:
				_enter(S.HIDDEN)
			elif dist < reach() + 0.3 and _cool <= 0.0:
				_bit = false
				_enter(S.STRIKE)
		S.STRIKE:
			head_speed = 11.0
			gape = 1.0
			var to := target - den_mouth
			if to.length() > reach():
				to = to.normalized() * reach()
			_head_target = den_mouth + to
			if not _bit and valid and head.distance_to(target) < 0.95:
				_bit = true
				Sfx.play_at("bite", world, head, 0.0, 1.25)
				p.take_hit(Balance.EEL_BITE_DAMAGE, "Bitten by an eel", den_mouth)
			if _bit or _state_t > 0.7:
				_enter(S.RETRACT)
		S.RETRACT:
			head_speed = 4.0
			gape = 0.1
			_head_target = mouth_out
			if head.distance_to(mouth_out) < 0.2 or _state_t > 1.5:
				_cool = Balance.EEL_COOLDOWN
				_enter(S.WATCH if (valid and dist < 8.0) else S.HIDDEN)

	head = head.move_toward(_head_target, head_speed * delta)
	_points[0] = head
	_solve_chain()
	_update_visual(gape, delta)


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	if s == S.WATCH:
		_eye_mat.emission_energy_multiplier = 2.5
		Sfx.play_at("eel_hiss", world, den_mouth, -2.0, _rng.randf_range(0.9, 1.1))
	elif s == S.HIDDEN:
		_eye_mat.emission_energy_multiplier = 0.0


## FABRIK-style: chain follows the head, then is pulled back so the tail stays anchored in the den.
func _solve_chain() -> void:
	var anchor := _anchor()
	var n := _points.size()
	for pass_i in 2:
		for i in range(1, n):
			var prev: Vector3 = _points[i - 1]
			var cur: Vector3 = _points[i]
			var d := cur - prev
			if d.length() < 0.0001:
				d = -den_dir * 0.01
			_points[i] = prev + d.normalized() * SEG_LEN
		_points[n - 1] = anchor
		for i in range(n - 2, -1, -1):
			var nxt: Vector3 = _points[i + 1]
			var cur2: Vector3 = _points[i]
			var d2 := cur2 - nxt
			if d2.length() < 0.0001:
				d2 = den_dir * 0.01
			_points[i] = nxt + d2.normalized() * SEG_LEN


func _update_visual(gape: float, delta: float) -> void:
	var n := _points.size()
	for i in _segs.size():
		var a: Vector3 = _points[i]
		var b: Vector3 = _points[mini(i + 1, n - 1)]
		var mid := (a + b) * 0.5
		var dir := a - b
		var wig := Vector3.ZERO
		if dir.length() > 0.001:
			var side := dir.cross(Vector3.UP)
			if side.length() > 0.001:
				wig = side.normalized() * sin(_t * 5.0 - i * 0.7) * 0.03 * (float(i) / SEGMENTS)
		var mi: MeshInstance3D = _segs[i]
		if dir.length() > 0.001 and absf(dir.normalized().dot(Vector3.UP)) < 0.99:
			mi.global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), mid + wig)
		else:
			mi.global_position = mid + wig
	var h: Vector3 = _points[0]
	var hdir := h - (_points[1] as Vector3)
	if state == S.WATCH or state == S.STRIKE:
		hdir = (world.player.global_position + Vector3(0, 0.9, 0)) - h
	if hdir.length() > 0.001 and absf(hdir.normalized().dot(Vector3.UP)) < 0.99:
		var cur := _head.global_transform.basis.orthonormalized()
		var want := Basis.looking_at(hdir.normalized(), Vector3.UP)
		_head.global_transform = Transform3D(cur.slerp(want, clampf(delta * 10.0, 0.0, 1.0)), h)
	else:
		_head.global_position = h
	_jaw.rotation.x = lerpf(_jaw.rotation.x, -0.55 * gape, clampf(delta * 14.0, 0.0, 1.0))


func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead:
		return 0.0
	match state:
		S.STRIKE:
			return 1.0
		S.WATCH:
			return 0.45
	return 0.0


func get_inspect_text() -> String:
	return "Eel — %s (%.1fs)  cooldown %.1f  reach %.1f m" % [S.keys()[state], _state_t, _cool, reach()]
