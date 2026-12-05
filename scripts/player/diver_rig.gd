class_name DiverRig
extends Node
## The diver you can see: first-person arms (on the camera) and a body with legs + fins
## (on the player, visible when you look down, casts a shadow). All animation is procedural:
##   - swimming: breaststroke arms (stroke speed follows swim speed), flutter-kicking fins, body tilts
##   - walking: leg swing, arms lowered
##   - holding: right hand carries the item; two-handed items are carried with both arms
##   - interact: quick reach with the right arm

const SUIT := Color(0.09, 0.13, 0.2)
const SUIT_DARK := Color(0.05, 0.07, 0.11)
const ACCENT := Color(0.95, 0.72, 0.08)
const GLOVE := Color(0.06, 0.06, 0.07)
const FIN := Color(0.95, 0.72, 0.08)

var player: Player
var arms_root: Node3D
var _r_shoulder: Node3D
var _r_elbow: Node3D
var _r_hand: Node3D
var _l_shoulder: Node3D
var _l_elbow: Node3D
var _l_hand: Node3D
var _hold_r: Node3D
var _hold_two: Node3D

var body_pivot: Node3D
var _hips: Array = []    # [thigh pivot, knee pivot, ankle] x2
var _fins: Array = []
var _mat: StandardMaterial3D
var _torso: MeshInstance3D
var third_person := false

var _stroke := 0.0
var _kick := 0.0
var _walk := 0.0
var _reach_t := 0.0
var _tilt := 0.0
var _lag := Vector2.ZERO
var _watch_view: Node3D
var _watch_vp: SubViewport
var _watch_t := 0.0     # 0 = lowered, 1 = raised to your face
var _tread := 0.0
var _back := 0.0        # 0..1 how much you're swimming backwards
## What the player wants to look at this frame (set by Player from input).
var want_watch := false
var force_watch := false     # tests/screenshots


func setup(p: Player) -> void:
	player = p
	name = "DiverRig"
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.roughness = 0.6
	_build_arms()
	_build_body()


# ------------------------------------------------------------------ build

func _limb(parent: Node3D, length: float, r0: float, r1: float, color: Color, cuff: bool, shadows: bool) -> void:
	var k := MeshKit.new()
	var xf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -length * 0.5))
	k.cylinder(r0, r1, length, xf, color, 10)
	k.sphere(r0 * 1.02, Transform3D.IDENTITY, color, 4, 10)
	if cuff:
		k.cylinder(r1 * 1.15, r1 * 1.15, 0.035, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -length + 0.03)), ACCENT, 10)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = _mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## side: +1 right hand, -1 left hand. Glove space: fingers -Z, back of hand +Y, so a palm-down
## right hand has its thumb on the inside (-X) and a left hand on +X.
func _glove(parent: Node3D, side: float) -> MeshInstance3D:
	var mirror := -side
	var k := MeshKit.new()
	k.sphere(0.05, Transform3D(Basis().scaled(Vector3(1.0, 0.55, 1.25)), Vector3(0, 0, -0.04)), GLOVE, 5, 10)
	for f in 4:
		var fx := -0.03 + f * 0.02
		k.rod(Vector3(fx * mirror, 0.0, -0.08), Vector3(fx * mirror, -0.012, -0.13), 0.011, 0.009, GLOVE, 5)
	k.rod(Vector3(0.04 * mirror, -0.005, -0.03), Vector3(0.06 * mirror, -0.01, -0.08), 0.012, 0.01, GLOVE, 5)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _arm(side: float) -> Array:
	var shoulder := Node3D.new()
	shoulder.position = Vector3(0.24 * side, -0.4, 0.06)
	arms_root.add_child(shoulder)
	_limb(shoulder, 0.3, 0.06, 0.05, SUIT, false, false)
	var elbow := Node3D.new()
	elbow.position = Vector3(0, 0, -0.3)
	shoulder.add_child(elbow)
	_limb(elbow, 0.28, 0.05, 0.042, SUIT, true, false)
	var hand := Node3D.new()
	hand.position = Vector3(0, 0, -0.28)
	elbow.add_child(hand)
	_glove(hand, side)
	return [shoulder, elbow, hand]


func _build_arms() -> void:
	arms_root = Node3D.new()
	arms_root.name = "ViewArms"
	player.camera.add_child(arms_root)
	var r := _arm(1.0)
	_r_shoulder = r[0]
	_r_elbow = r[1]
	_r_hand = r[2]
	var l := _arm(-1.0)
	_l_shoulder = l[0]
	_l_elbow = l[1]
	_l_hand = l[2]
	_hold_r = Node3D.new()
	_hold_r.name = "HoldRight"
	_hold_r.position = Vector3(-0.02, 0.04, -0.12)
	_r_hand.add_child(_hold_r)
	_hold_two = Node3D.new()
	_hold_two.name = "HoldTwoHanded"
	_hold_two.position = Vector3(0, -0.58, -0.95)
	arms_root.add_child(_hold_two)
	# The dive watch, worn on the left forearm (always visible).
	var wk := MeshKit.new()
	wk.box(Vector3(0.095, 0.016, 0.04), Transform3D(Basis(), Vector3(0, 0.04, -0.25)), Color(0.08, 0.08, 0.09))
	wk.box(Vector3(0.045, 0.024, 0.045), Transform3D(Basis(), Vector3(0, 0.05, -0.25)), Color(0.15, 0.15, 0.16))
	wk.box(Vector3(0.032, 0.004, 0.032), Transform3D(Basis(), Vector3(0, 0.0625, -0.25)), Retro.LCD_BG)
	_gear(_l_elbow, wk)
	_build_gadget_views()


func _gear(parent: Node3D, k: MeshKit) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## The "look at your wrist" view: the left forearm brought up in front of the camera with the dive
## watch facing you (hold V). The screen is a live SubViewport.
func _build_gadget_views() -> void:
	# --- watch (left forearm comes in from the lower left, hand points right) ---
	_watch_view = Node3D.new()
	_watch_view.name = "WatchView"
	arms_root.add_child(_watch_view)
	_view_forearm(_watch_view, Vector3(-0.42, -0.12, 0.12), -1.0)
	var wk := MeshKit.new()
	wk.box(Vector3(0.13, 0.05, 0.03), Transform3D(Basis(), Vector3(-0.035, 0, 0.032)), Color(0.07, 0.07, 0.08))  # strap
	wk.cylinder(0.05, 0.05, 0.024, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.035, 0, 0.05)), Color(0.16, 0.16, 0.17), 16)
	wk.torus(0.05, 0.007, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.035, 0, 0.062)), Color(0.85, 0.55, 0.1), 16, 6)
	wk.box(Vector3(0.014, 0.012, 0.012), Transform3D(Basis(), Vector3(0.022, 0.0, 0.05)), Color(0.5, 0.5, 0.52))  # crown
	_gear(_watch_view, wk)
	var face := WatchFace.new()
	face.setup(player)
	var sc := Retro.screen(_watch_view, Vector2i(200, 200), face, 0.15)
	_watch_vp = sc[0]
	var q := Retro.quad(0.07, 0.07, sc[1])
	q.position = Vector3(-0.035, 0, 0.0625)
	_watch_view.add_child(q)
	_watch_view.visible = false
	_watch_vp.render_target_update_mode = SubViewport.UPDATE_ONCE   # warm up fonts now, not on first look


## A forearm from `elbow` to the wrist at the origin, plus a glove pointing on past the wrist.
## side +1 = right arm, -1 = left. The back of the wrist faces the camera (+Z).
func _view_forearm(parent: Node3D, elbow: Vector3, side: float) -> void:
	var k := MeshKit.new()
	k.rod(elbow, Vector3.ZERO, 0.052, 0.042, SUIT, 10)
	var dir := -elbow.normalized()
	k.cylinder(0.05, 0.05, 0.035, Transform3D(MeshKit.basis_y(dir), -dir * 0.03), ACCENT, 10)
	_gear(parent, k)
	var hand := Node3D.new()
	hand.transform = Transform3D(Basis.looking_at(dir, Vector3.BACK), dir * 0.02)
	parent.add_child(hand)
	_glove(hand, side)


## Short yellow starter fins, or the long blue shop flippers.
func _fin_mesh(pro: bool) -> ArrayMesh:
	var fk := MeshKit.new()
	fk.box(Vector3(0.1, 0.07, 0.2), Transform3D(Basis(), Vector3(0, 0.0, -0.04)), Color(0.1, 0.1, 0.1))   # boot
	var col := Color(0.08, 0.5, 0.7) if pro else FIN
	var edge := col.darkened(0.4)
	var ln := 0.8 if pro else 0.56
	fk.slab([Vector2(-0.07, 0.0), Vector2(0.07, 0.0), Vector2(0.15, ln - 0.06), Vector2(0.0, ln), Vector2(-0.15, ln - 0.06)], 0.015,
		Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, -0.02, -0.1)), col, edge)
	return fk.commit()


func set_pro_fins(pro: bool) -> void:
	for f in _fins:
		(f as MeshInstance3D).mesh = _fin_mesh(pro)


func _build_body() -> void:
	# Pivot at the head: when swimming the body swings out behind you (out of view), like a real diver.
	body_pivot = Node3D.new()
	body_pivot.name = "DiverBody"
	body_pivot.position = Vector3(0, 1.55, 0.0)
	player.add_child(body_pivot)
	var hang := Node3D.new()
	hang.position = Vector3(0, -0.2, 0.0)   # shoulder line ~20 cm under the eyes
	body_pivot.add_child(hang)
	var k := MeshKit.new()
	# Torso (slightly behind the camera so it never clips into view when looking forward).
	k.lathe([Vector2(0.17, -0.52), Vector2(0.2, -0.35), Vector2(0.22, -0.15), Vector2(0.22, -0.05), Vector2(0.12, 0.0), Vector2(0.0, 0.01)],
		14, Transform3D(Basis().scaled(Vector3(0.92, 1.0, 0.62)), Vector3(0, 0, 0.12)), SUIT,
		[SUIT_DARK, SUIT, SUIT, SUIT, SUIT, SUIT])
	# Harness, belt, chest stripe.
	k.cylinder(0.205, 0.205, 0.06, Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.75)), Vector3(0, -0.42, 0.12)), Color(0.12, 0.12, 0.12), 14)
	k.box(Vector3(0.09, 0.07, 0.03), Transform3D(Basis(), Vector3(0, -0.42, -0.04)), Color(0.7, 0.7, 0.72))
	for s in [-1.0, 1.0]:
		k.box(Vector3(0.05, 0.4, 0.02), Transform3D(Basis(Vector3.FORWARD, 0.15 * float(s)), Vector3(0.09 * float(s), -0.22, -0.03)), ACCENT)
	k.box(Vector3(0.18, 0.1, 0.05), Transform3D(Basis(), Vector3(0.0, -0.18, -0.04)), Color(0.15, 0.15, 0.17))   # gauge console pocket
	# Tank + valve on the back.
	k.cylinder(0.11, 0.11, 0.56, Transform3D(Basis(), Vector3(0, -0.24, 0.33)), Color(0.85, 0.85, 0.82), 12)
	k.sphere(0.11, Transform3D(Basis(), Vector3(0, 0.04, 0.33)), Color(0.85, 0.85, 0.82), 4, 12)
	k.cylinder(0.03, 0.03, 0.08, Transform3D(Basis(), Vector3(0, 0.18, 0.33)), Color(0.3, 0.3, 0.32), 8)
	k.rod(Vector3(0, 0.2, 0.31), Vector3(0.15, 0.08, 0.12), 0.015, 0.015, Color(0.1, 0.1, 0.1), 5)
	# Upper body: the local camera only sees its shadow (like Lethal Company, looking down shows your
	# waist, legs and fins instead of a chest filling the screen). A full third-person body for other
	# players comes with co-op.
	var torso := MeshInstance3D.new()
	_torso = torso
	torso.mesh = k.commit()
	torso.material_override = _mat
	torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	hang.add_child(torso)
	# Visible waist: belly, weight belt with buckle and lead weights.
	var wk := MeshKit.new()
	wk.lathe([Vector2(0.17, -0.55), Vector2(0.19, -0.42), Vector2(0.2, -0.3), Vector2(0.17, -0.26), Vector2(0.1, -0.22), Vector2(0.0, -0.21)], 14,
		Transform3D(Basis().scaled(Vector3(0.92, 1.0, 0.7)), Vector3(0, 0, 0.1)), SUIT, [SUIT_DARK, SUIT, SUIT, SUIT, SUIT, SUIT], true, false)
	wk.cylinder(0.2, 0.2, 0.06, Transform3D(Basis().scaled(Vector3(0.95, 1.0, 0.75)), Vector3(0, -0.42, 0.1)), Color(0.12, 0.12, 0.12), 14)
	wk.box(Vector3(0.09, 0.07, 0.03), Transform3D(Basis(), Vector3(0, -0.42, -0.05)), Color(0.7, 0.7, 0.72))
	for s2 in [-1.0, 1.0]:
		wk.box(Vector3(0.07, 0.06, 0.05), Transform3D(Basis(Vector3.UP, 0.5 * float(s2)), Vector3(0.14 * float(s2), -0.42, -0.02)), Color(0.35, 0.36, 0.4))
	var waist := MeshInstance3D.new()
	waist.mesh = wk.commit()
	waist.material_override = _mat
	hang.add_child(waist)
	# Legs.
	for side in [-1.0, 1.0]:
		var sd: float = side
		var thigh := Node3D.new()
		thigh.position = Vector3(0.1 * sd, -0.47, 0.08)
		hang.add_child(thigh)
		var tk := MeshKit.new()
		tk.cylinder(0.085, 0.07, 0.42, Transform3D(Basis(), Vector3(0, -0.21, 0)), SUIT, 10)
		tk.sphere(0.085, Transform3D.IDENTITY, SUIT, 4, 10)
		var tm := MeshInstance3D.new()
		tm.mesh = tk.commit()
		tm.material_override = _mat
		thigh.add_child(tm)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.42, 0)
		thigh.add_child(knee)
		var sk := MeshKit.new()
		sk.cylinder(0.068, 0.055, 0.4, Transform3D(Basis(), Vector3(0, -0.2, 0)), SUIT, 10)
		sk.sphere(0.07, Transform3D.IDENTITY, SUIT_DARK, 4, 10)
		var sm := MeshInstance3D.new()
		sm.mesh = sk.commit()
		sm.material_override = _mat
		knee.add_child(sm)
		var ankle := Node3D.new()
		ankle.position = Vector3(0, -0.42, 0)
		knee.add_child(ankle)
		var fm := MeshInstance3D.new()
		fm.mesh = _fin_mesh(false)
		fm.material_override = _mat
		ankle.add_child(fm)
		_fins.append(fm)
		_hips.append([thigh, knee, ankle])


# ------------------------------------------------------------------ API

func hold_point(two_handed: bool) -> Node3D:
	return _hold_two if two_handed else _hold_r


func reach() -> void:
	_reach_t = 0.28


func is_reaching() -> bool:
	return _reach_t > 0.0


## Another player's diver, seen from outside: full torso and a hooded head with a dive mask.
func make_third_person() -> void:
	third_person = true
	_torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var hk := MeshKit.new()
	# Neoprene hood.
	hk.sphere(0.135, Transform3D(Basis().scaled(Vector3(0.95, 1.08, 1.0)), Vector3(0, 0.02, 0.02)), SUIT_DARK, 6, 14)
	# Mask: dark glass in a yellow frame, strap round the back.
	hk.box(Vector3(0.19, 0.085, 0.05), Transform3D(Basis(), Vector3(0, 0.035, -0.12)), ACCENT)
	hk.box(Vector3(0.165, 0.065, 0.03), Transform3D(Basis(), Vector3(0, 0.035, -0.145)), Color(0.08, 0.14, 0.18))
	hk.cylinder(0.14, 0.14, 0.02, Transform3D(Basis().scaled(Vector3(1.0, 1.0, 1.05)), Vector3(0, 0.04, 0.015)), Color(0.1, 0.1, 0.1), 14)
	# Regulator in the mouth, hose to the tank.
	hk.cylinder(0.03, 0.026, 0.06, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -0.05, -0.14)), Color(0.12, 0.12, 0.13), 8)
	hk.rod(Vector3(0.03, -0.05, -0.12), Vector3(0.13, -0.12, 0.08), 0.012, 0.012, Color(0.1, 0.1, 0.1), 5)
	var head_mi := MeshInstance3D.new()
	head_mi.mesh = hk.commit()
	head_mi.material_override = _mat
	player.head.add_child(head_mi)
	for n in arms_root.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func add_look_lag(rel: Vector2) -> void:
	_lag = (_lag + rel * 0.00035).limit_length(0.05)


# ------------------------------------------------------------------ animation

func _process(delta: float) -> void:
	if player == null or player.world == null:
		return
	var vel := player.velocity
	var speed := vel.length()
	# How much of the movement is backwards (relative to where you face): drives the back-paddle.
	var local_v := player.global_transform.basis.inverse() * vel
	_back = lerpf(_back, clampf((local_v.z - 0.3) / 1.2, 0.0, 1.0), clampf(delta * 5.0, 0.0, 1.0))
	var swimming := player.mode == Player.Mode.SWIM or player.mode == Player.Mode.NOCLIP
	var it := player.held_item()
	var holding := it != null
	var two := holding and it.two_handed
	_reach_t = maxf(_reach_t - delta, 0.0)
	_lag = _lag.lerp(Vector2.ZERO, clampf(delta * 6.0, 0.0, 1.0))
	arms_root.position = Vector3(-_lag.x, _lag.y, 0.0)

	# --- arms ---  pose = [shoulder pitch, shoulder yaw-out, elbow pitch, elbow yaw-in]
	var k := clampf(delta * 12.0, 0.0, 1.0)
	if swimming:
		_stroke += delta * lerpf(1.2, 4.2, clampf(speed / 5.0, 0.0, 1.0))
	var stroke := _stroke_pose(_stroke)
	var lowered := [-1.3, 0.1, 0.25, 0.0]
	# Treading water: arms down by your sides, forearms sculling in and out.
	_tread += delta * 2.3
	var sc := sin(_tread)
	var tread := [-0.3 + 0.06 * sin(_tread * 2.0), 0.36, 1.0, 0.15 + 0.45 * sc]
	var move := clampf((speed - 0.5) / 1.3, 0.0, 1.0)
	if swimming:
		if _back > 0.01:
			stroke = _blend_pose(stroke, _back_pose(_stroke), _back)
		stroke = _blend_pose(tread, stroke, move)
	var idle_bob := sin(Time.get_ticks_msec() * 0.002) * 0.03
	var r_pose: Array = lowered
	var l_pose: Array = lowered
	if two:
		r_pose = [-0.2, -0.3, 0.3, 0.3]
		l_pose = [-0.2, -0.3, 0.3, 0.3]
	elif holding and it is SpearGun:
		r_pose = [-0.08 + idle_bob * 0.5, -0.12, 0.12, 0.12]    # arm out, aiming
		if swimming:
			l_pose = stroke
	elif holding:
		r_pose = [-0.2 + idle_bob, -0.02, 0.6, 0.12]
		if swimming:
			l_pose = stroke
	elif swimming:
		r_pose = stroke
		l_pose = stroke
	if _reach_t > 0.0 and not two:
		var rr := sin(_reach_t / 0.28 * PI)
		r_pose = [lerpf(float(r_pose[0]), 0.3, rr), lerpf(float(r_pose[1]), -0.15, rr), lerpf(float(r_pose[2]), 0.0, rr), lerpf(float(r_pose[3]), 0.0, rr)]
	_apply_arm(_r_shoulder, _r_elbow, r_pose, -1.0, k)
	_apply_arm(_l_shoulder, _l_elbow, l_pose, 1.0, k)
	_update_gadgets(delta)

	# --- body ---
	var tilt_target := 0.0
	if swimming:
		var fwd_speed := maxf(-local_v.z, 0.0) + Vector2(local_v.x, 0.0).length() * 0.5
		# Forward: body swings out flat behind you. Backward: stay upright and lean back a little.
		tilt_target = -1.5 * clampf(fwd_speed / 2.5, 0.0, 1.0) * (1.0 - _back) + 0.3 * _back
	_tilt = lerpf(_tilt, tilt_target, clampf(delta * 3.0, 0.0, 1.0))
	body_pivot.rotation.x = _tilt
	var legs := Vector2.ZERO
	if swimming:
		_kick += delta * lerpf(2.5, 9.0, clampf(speed / 5.0, 0.0, 1.0))
		legs = Vector2(sin(_kick) * 0.35, 0.25 + 0.2 * sin(_kick + 1.2))
	elif player.on_floor() and Vector2(vel.x, vel.z).length() > 0.4:
		_walk += delta * Vector2(vel.x, vel.z).length() * 2.0
		legs = Vector2(sin(_walk) * 0.45, maxf(-sin(_walk), 0.0) * 0.6)
	else:
		_walk = 0.0
	for i in _hips.size():
		var pair: Array = _hips[i]
		var thigh: Node3D = pair[0]
		var knee: Node3D = pair[1]
		var ankle: Node3D = pair[2]
		var sgn := 1.0 if i == 0 else -1.0
		var ph := legs.x * sgn
		var bend := legs.y if (i == 0) == (legs.x > 0.0) else legs.y * 0.3
		if swimming and _back > 0.01:
			# Back-finning: both knees drawn up, fins sculling in small alternating strokes.
			var bph := 0.55 + sin(_kick * 0.7) * 0.2 * sgn
			var bbend := 1.0 + 0.3 * sin(_kick * 0.7 + 0.8) * sgn
			ph = lerpf(ph, bph, _back)
			bend = lerpf(bend, bbend, _back)
		thigh.rotation.x = lerpf(thigh.rotation.x, ph, k)
		knee.rotation.x = lerpf(knee.rotation.x, -bend, k)
		# Fins point along the leg while swimming, forward when standing.
		var fin_angle := lerpf(-1.45, -0.7 + 0.25 * sin(_kick * 0.7 + float(i) * PI), _back)
		ankle.rotation.x = lerpf(ankle.rotation.x, fin_angle if swimming else 0.0, clampf(delta * 5.0, 0.0, 1.0))


## Back-paddle keyframes (swimming backwards): the reverse idea of the breaststroke, not a replay of it.
## Hands start low by the hips, sweep out and up, push the water forward in front of you with flat
## palms, then drop back down close to the body.
func _back_pose(phase: float) -> Array:
	var keys := [
		[-0.75, 0.4, 0.95, 0.15],
		[-0.15, 0.7, 0.55, -0.25],
		[0.35, 0.18, 0.05, 0.1],
		[-0.55, -0.05, 1.15, 0.55],
	]
	var f := fposmod(phase / TAU, 1.0) * keys.size()
	var i := int(f) % keys.size()
	var j := (i + 1) % keys.size()
	var t := f - floorf(f)
	t = t * t * (3.0 - 2.0 * t)
	var a: Array = keys[i]
	var b: Array = keys[j]
	return [lerpf(a[0], b[0], t), lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


## Breaststroke keyframes for one arm: glide → outsweep → pull in → recover.
func _stroke_pose(phase: float) -> Array:
	var keys := [
		[0.32, -0.1, 0.05, 0.0],
		[0.22, 0.55, 0.12, 0.35],
		[-0.2, 0.3, 0.15, 1.3],
		[0.05, -0.05, 0.5, 0.6],
	]
	var f := fposmod(phase / TAU, 1.0) * keys.size()
	var i := int(f) % keys.size()
	var j := (i + 1) % keys.size()
	var t := f - floorf(f)
	t = t * t * (3.0 - 2.0 * t)
	var a: Array = keys[i]
	var b: Array = keys[j]
	return [lerpf(a[0], b[0], t), lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


## side: +1 left arm, -1 right arm (yaw mirrors).
func _apply_arm(shoulder: Node3D, elbow: Node3D, pose: Array, side: float, k: float) -> void:
	var sh := Vector3(float(pose[0]), float(pose[1]) * side, 0.0)
	var el := Vector3(float(pose[2]), -float(pose[3]) * side, 0.0)
	shoulder.rotation = shoulder.rotation.lerp(sh, k)
	elbow.rotation = elbow.rotation.lerp(el, k)



func _blend_pose(a: Array, b: Array, t: float) -> Array:
	return [lerpf(a[0], b[0], t), lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


func _update_gadgets(delta: float) -> void:
	if third_person:
		# Other divers' watch screens aren't worth rendering; their arm just stays down.
		_watch_view.visible = false
		return
	_watch_t = move_toward(_watch_t, 1.0 if (want_watch or force_watch) else 0.0, delta * 5.0)
	_place_view(_watch_view, _watch_vp, _l_shoulder, _watch_t,
		Transform3D(Basis.from_euler(Vector3(0.3, 0.32, 0.1)), Vector3(-0.03, -0.075, -0.3)),
		Transform3D(Basis.from_euler(Vector3(-0.9, 0.3, 0.6)), Vector3(-0.3, -0.62, -0.18)))


## Blend a gadget view between its lowered (off-screen) and raised transforms, hiding the normal
## arm on that side while the view arm is up. Its screen only renders while visible.
func _place_view(view: Node3D, vp: SubViewport, arm: Node3D, t: float, up: Transform3D, down: Transform3D) -> void:
	var e := t * t * (3.0 - 2.0 * t)
	view.visible = t > 0.001
	arm.visible = t < 0.35
	if not view.visible:
		if vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
			vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if vp.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.transform = down.interpolate_with(up, e)


func gadget_raised() -> bool:
	return _watch_t > 0.5
