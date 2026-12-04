class_name Angler
extends Node3D
## An anglerfish the size of a car, sitting with its back to the wall of a quiet side room, dark
## and still. From the top of its head a thin rod arches out over the floor, and on the end hangs
## its lure: a little brass trinket that gives off exactly the same drifting motes as scrap, and
## even says "E: Pick up ..." when you look at it.
## Get close to the lure (or try to pick it up) and the fish lunges out of the dark with its jaw
## wide open: 80 damage.
## Tells, for the careful: the "scrap" floats a hand above the floor and bobs; a thread runs up from
## it into the dark (your lamp shows it); scanning it (right-click) shows "???"; and just before it
## strikes there's a creak and the lure twitches. Spear it and it hides in the wall for a while;
## three spears kill it.

enum S { IDLE, TELEGRAPH, STRIKE, RETURN, COOLDOWN, HIDDEN, DEAD }

const FAKE_NAMES := ["Pocket Watch", "Gold Nugget", "Brass Locket", "Ammonite Fossil", "Old Dive Light", "Geode", "Gold Tooth"]

var world: World
var site: CaveSite
var state: S = S.IDLE
var hits := 0
var face := Vector3.FORWARD
var home := Vector3.ZERO
var fake_name := "Pocket Watch"

var _fish: Node3D
var _jaw: Node3D
var _lure: Node3D
var _lure_base := Vector3.ZERO
var _esca: MeshInstance3D
var _motes: GPUParticles3D
var _rod: Array = []
var _interact: Interactable
var _tag: Label3D
var _state_t := 0.0
var _tag_t := 0.0
var _t := 0.0
var _strike_hit := false
var _lunge := Vector3(0, 0, -1.9)
var _rng := RandomNumberGenerator.new()


func setup(w: World, s: CaveSite, body_pos: Vector3, facing: Vector3) -> void:
	world = w
	site = s
	home = body_pos
	face = Vector3(facing.x, 0, facing.z).normalized()
	name = "Angler"
	add_to_group("monsters")
	add_to_group("fake_scrap")
	_rng.seed = int(body_pos.x * 97.0 + body_pos.z * 13.0)
	fake_name = FAKE_NAMES[_rng.randi() % FAKE_NAMES.size()]
	global_transform = Transform3D(Basis.looking_at(face, Vector3.UP), body_pos)
	_build_fish()
	# The lure hangs a hand above the floor, out in front.
	var lp := body_pos + face * 2.4
	var down := site.cave.trace(lp, Vector3.DOWN, 6.0)
	_lure_base = lp + Vector3.DOWN * maxf(down - 0.35, 0.0)
	_build_lure()


func _build_fish() -> void:
	# A goosefish-like ambusher: a wide, flat head that is nearly all mouth, an underbite lined with
	# needle teeth, warts and a fringe of skin flaps, mottled like the limestone it lies against.
	# Faces -Z; the tail end disappears into the wall.
	_fish = Node3D.new()
	add_child(_fish)
	var r := RandomNumberGenerator.new()
	r.seed = _rng.seed + 5
	var pale := Color(0.42, 0.39, 0.33)
	var dark := Color(0.2, 0.17, 0.13)
	var mott := func() -> Color: return pale.lerp(dark, r.randf() * 0.8)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.8
	var k := MeshKit.new()
	k.sphere(1.0, Transform3D(Basis().scaled(Vector3(1.2, 0.4, 0.95)), Vector3(0, 0.1, 0.05)), pale.lerp(dark, 0.45), 8, 14)   # head
	k.sphere(0.75, Transform3D(Basis().scaled(Vector3(1.0, 0.55, 1.5)), Vector3(0, 0.08, 1.05)), dark.lerp(pale, 0.3), 7, 12)  # body
	k.sphere(0.4, Transform3D(Basis().scaled(Vector3(0.8, 0.6, 1.2)), Vector3(0, 0.05, 2.0)), dark, 5, 8)                    # tail
	# Warts and lumps all over the top.
	for i in 34:
		var a := r.randf() * TAU
		var d := sqrt(r.randf())
		var lp := Vector3(cos(a) * d * 1.1, 0.0, sin(a) * d * 1.6 + 0.3)
		lp.y = 0.12 + 0.42 * sqrt(maxf(1.0 - (lp.x / 1.2) * (lp.x / 1.2) - ((lp.z - 0.3) / 1.6) * ((lp.z - 0.3) / 1.6), 0.0))
		k.rock(r.randf_range(0.05, 0.14), Transform3D(Basis(), lp), mott.call().darkened(r.randf() * 0.3), r.randi(), 3, 5, 0.45)
	# Upper lip: a fleshy rim around the front of the head, with down-pointing needle teeth.
	var prev_rim := Vector3.ZERO
	for i in 19:
		var a2 := lerpf(-1.25, 1.25, float(i) / 18.0)
		var rim := Vector3(sin(a2) * 1.12, 0.02, -0.12 - cos(a2) * 0.78)
		if i > 0:
			k.rod(prev_rim, rim, 0.065, 0.065, dark.lerp(Color(0.3, 0.12, 0.1), 0.3), 5, false)
		prev_rim = rim
		var l := 0.1 + 0.12 * (1.0 - absf(a2) / 1.25) + r.randf() * 0.06
		k.cylinder(0.02, 0.0, l, Transform3D(Basis(Vector3.RIGHT, PI - 0.35), rim + Vector3(0, -l * 0.5, 0.05)), Color(0.78, 0.75, 0.64), 4)
	# Skin flaps all along the sides of the head (they break up its outline against the rock).
	for i in 22:
		var side := -1.0 if i % 2 == 0 else 1.0
		var zz := lerpf(-0.6, 1.4, float(i / 2) / 10.0)
		var xx := side * (1.15 - maxf(zz - 0.4, 0.0) * 0.25)
		var fl2 := r.randf_range(0.1, 0.25)
		k.cylinder(0.05, 0.01, fl2, Transform3D(Basis(Vector3.FORWARD, side * 1.2), Vector3(xx, -0.05, zz)), mott.call(), 4)
	# Small dull eyes up top, set back.
	for sx in [-1.0, 1.0]:
		k.sphere(0.07, Transform3D(Basis(), Vector3(float(sx) * 0.35, 0.55, -0.15)), dark, 4, 6)
		k.sphere(0.035, Transform3D(Basis(), Vector3(float(sx) * 0.35, 0.6, -0.2)), Color(0.45, 0.42, 0.25), 3, 5)
		# Pectoral fins resting on the floor like arms.
		k.sphere(0.4, Transform3D(Basis(Vector3.UP, float(sx) * 0.5).scaled(Vector3(0.55, 0.12, 0.9)), Vector3(float(sx) * 1.15, -0.28, 0.45)), dark.lerp(pale, 0.2), 4, 8)
	# Dark gullet behind the lips.
	k.sphere(0.8, Transform3D(Basis().scaled(Vector3(1.2, 0.32, 0.6)), Vector3(0, -0.05, -0.35)), Color(0.08, 0.02, 0.02), 6, 10)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = mat
	_fish.add_child(mi)
	# Lower jaw: juts out past the upper one (an underbite), teeth up, a fringe of skin flaps.
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.12, 0.35)
	_fish.add_child(_jaw)
	var kj := MeshKit.new()
	kj.sphere(1.0, Transform3D(Basis().scaled(Vector3(1.22, 0.22, 0.95)), Vector3(0, -0.12, -0.55)), pale.lerp(dark, 0.25), 6, 14)
	for i in 17:
		var a3 := lerpf(-1.3, 1.3, float(i) / 16.0)
		var rim2 := Vector3(sin(a3) * 1.18, 0.0, -0.5 - cos(a3) * 0.98)
		var l2 := 0.14 + 0.13 * (1.0 - absf(a3) / 1.3) + r.randf() * 0.05
		kj.cylinder(0.024, 0.0, l2, Transform3D(Basis(Vector3.RIGHT, 0.3), rim2 + Vector3(0, l2 * 0.45, 0.04)), Color(0.9, 0.87, 0.76), 4)
		# Fringe: little flaps of skin hanging off the jaw edge (they break up its outline).
		var fl := r.randf_range(0.08, 0.2)
		kj.cylinder(0.035, 0.01, fl, Transform3D(Basis(), rim2 * 1.04 + Vector3(0, -0.12 - fl * 0.5, 0)), mott.call(), 4)
	var jmi := MeshInstance3D.new()
	jmi.mesh = kj.commit()
	jmi.material_override = mat
	_jaw.add_child(jmi)
	# Rod segments (posed every frame from the head to the lure).
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.2, 0.18, 0.15)
	rm.roughness = 0.6
	var cm := CylinderMesh.new()
	cm.top_radius = 0.012
	cm.bottom_radius = 0.016
	cm.height = 1.0
	cm.radial_segments = 5
	cm.rings = 1
	for i in 8:
		var seg := MeshInstance3D.new()
		seg.mesh = cm
		seg.material_override = rm
		seg.top_level = true
		add_child(seg)
		_rod.append(seg)


func _build_lure() -> void:
	_lure = Node3D.new()
	_lure.name = "Lure"
	_lure.top_level = true
	add_child(_lure)
	_lure.global_position = _lure_base
	# A brass trinket with a ring on top: reads as scrap at a glance.
	var k := MeshKit.new()
	k.sphere(0.1, Transform3D(Basis().scaled(Vector3(1.0, 1.1, 0.6)), Vector3.ZERO), Color(0.85, 0.66, 0.28), 6, 10)
	k.torus(0.035, 0.009, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 0.13, 0)), Color(0.8, 0.62, 0.26), 10, 4)
	k.sphere(0.03, Transform3D(Basis(), Vector3(0, 0, -0.055)), Color(0.95, 0.9, 0.7), 4, 6)
	_esca = MeshInstance3D.new()
	_esca.mesh = k.commit()
	_esca.material_override = Item.material_for("gold", false)
	_lure.add_child(_esca)
	_motes = Item.attention_fx(Vector3(0.25, 0.25, 0.25))
	_lure.add_child(_motes)
	_interact = Interactable.make(_lure, Vector3(0.5, 0.5, 0.5), Vector3.ZERO, "", _on_grab, _prompt, "Lure")
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.fixed_size = true
	_tag.pixel_size = 0.0015
	_tag.font_size = 28
	_tag.outline_size = 8
	_tag.modulate = Color(0.45, 1.0, 0.55)
	_tag.text = "???"
	_tag.position = Vector3(0, 0.35, 0)
	_tag.visible = false
	_lure.add_child(_tag)


func _prompt(_p: Node = null) -> String:
	if state == S.IDLE or state == S.TELEGRAPH:
		return "E: Pick up %s" % fake_name
	return ""


func _on_grab(_p: Node = null) -> void:
	if state == S.IDLE:
		_strike()


func show_scan(seconds: float) -> void:
	if state == S.IDLE or state == S.TELEGRAPH:
		_tag_t = seconds
		_tag.visible = true


func lure_pos() -> Vector3:
	return _lure_base


func facing() -> Vector3:
	return face


func _mouth() -> Vector3:
	return _fish.global_transform * Vector3(0, 0, -0.9)


func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	_t += delta
	_state_t += delta
	if _tag_t > 0.0:
		_tag_t -= delta
		if _tag_t <= 0.0:
			_tag.visible = false
	var p := world.player
	var pp := p.global_position + Vector3(0, 0.9, 0)
	var lit := state == S.IDLE or state == S.TELEGRAPH
	match state:
		S.IDLE:
			_jaw.rotation.x = lerpf(_jaw.rotation.x, 0.06 + sin(_t * 0.7) * 0.03, delta * 2.0)
			var to := pp - _mouth()
			if Dev.monsters and not p.dead and p.head_under and to.length() < Balance.ANGLER_STRIKE_RANGE and to.normalized().dot(face) > 0.1:
				_enter(S.TELEGRAPH)
				Sfx.play_at("angler_creak", world, _mouth(), -4.0, _rng.randf_range(0.9, 1.1), 15.0)
		S.TELEGRAPH:
			_jaw.rotation.x = lerpf(_jaw.rotation.x, 0.25, delta * 3.0)
			if _state_t >= Balance.ANGLER_TELEGRAPH:
				_strike()
		S.STRIKE:
			var k := clampf(_state_t / 0.22, 0.0, 1.0)
			_jaw.rotation.x = lerpf(0.25, 1.05, k)
			_fish.position = _lunge * sin(k * PI * 0.5)
			if not _strike_hit and k > 0.5 and _mouth().distance_to(pp) < 1.4 and not p.dead:
				_strike_hit = true
				p.take_hit(Balance.ANGLER_BITE_DAMAGE, "Eaten by an anglerfish", _mouth())
				Sfx.play_at("chomp", world, pp, 8.0, 0.6)
			if _state_t > 0.35:
				Sfx.play_at("chomp", world, _mouth(), 2.0, 0.9)
				_enter(S.RETURN)
		S.RETURN:
			var k2 := clampf(_state_t / 0.9, 0.0, 1.0)
			_fish.position = _lunge * (1.0 - k2)
			_jaw.rotation.x = lerpf(1.05, 0.06, k2)
			if k2 >= 1.0:
				_enter(S.COOLDOWN)
		S.COOLDOWN:
			if _state_t > Balance.ANGLER_COOLDOWN:
				_enter(S.IDLE)
		S.HIDDEN:
			_fish.position = _fish.position.lerp(Vector3(0, 0, 1.4), delta * 2.0)
			if _state_t > 30.0:
				_fish.position = Vector3.ZERO
				_enter(S.IDLE)
		S.DEAD:
			_fish.rotation.z = lerpf(_fish.rotation.z, 2.6, delta * 0.8)
			_fish.position = _fish.position.lerp(Vector3(0, -0.6, -0.8), delta * 0.5)
	# The lure: bobs a little, twitches before a strike, goes dark when the fish isn't fishing.
	var bob := Vector3(sin(_t * 1.1) * 0.03, sin(_t * 1.7) * 0.05, cos(_t * 0.9) * 0.03)
	if state == S.TELEGRAPH:
		bob += Vector3(sin(_t * 40.0) * 0.04, sin(_t * 33.0) * 0.03, 0)
	var lure_at := _lure_base + bob
	if state == S.STRIKE or state == S.RETURN:
		lure_at = lure_at.lerp(_mouth() + Vector3.UP * 0.6, 0.5)   # it whips the lure back in
	_lure.global_position = lure_at
	_esca.rotation.y += delta * 0.4
	_motes.emitting = lit
	_esca.visible = state != S.DEAD and state != S.HIDDEN
	_interact.collision_layer = Layers.INTERACT if lit else 0
	_update_rod()


func _strike() -> void:
	# Lunge at where you are right now (it can reach about 3 m out of its hole).
	var pp := world.player.global_position + Vector3(0, 0.9, 0)
	var rest_mouth := Vector3(0, 0, -0.9)
	_lunge = (to_local(pp) - rest_mouth).limit_length(3.0)
	if _lunge.z > 0.0:
		_lunge.z = 0.0          # never backwards into the wall
	_enter(S.STRIKE)
	_strike_hit = false
	world.noise_event(_mouth(), 12.0)


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0


## The rod: from the top of the head, arching up and out, then down to the lure.
func _update_rod() -> void:
	var base := _fish.global_transform * Vector3(0, 0.55, -0.45)
	var tip := _lure.global_position + Vector3(0, 0.16, 0)
	var ctrl := base.lerp(tip, 0.35) + Vector3.UP * 1.1
	var prev := base
	var n := _rod.size()
	for i in n:
		var t := float(i + 1) / n
		var q := base.lerp(ctrl, t).lerp(ctrl.lerp(tip, t), t)
		var seg: MeshInstance3D = _rod[i]
		var d := q - prev
		if d.length() > 0.001:
			seg.global_transform = Transform3D(MeshKit.basis_y(d.normalized()).scaled(Vector3(1.0, d.length(), 1.0)), (prev + q) * 0.5)
		seg.visible = state != S.HIDDEN
		prev = q


func spear_test(a: Vector3, b: Vector3) -> bool:
	if state == S.DEAD or state == S.HIDDEN:
		return false
	var c := _fish.global_transform * Vector3(0, 0.1, 0.1)
	return Geometry3D.get_closest_point_to_segment(c, a, b).distance_to(c) < 1.1


func on_speared(_dmg: float, _dir: Vector3) -> void:
	if state == S.DEAD:
		return
	hits += 1
	Sfx.play_at("angler_creak", world, global_position, 4.0, 1.6)
	if hits >= Balance.ANGLER_HITS:
		_enter(S.DEAD)
		remove_from_group("fake_scrap")
		return
	_fish.position = Vector3.ZERO
	_enter(S.HIDDEN)


func threat_to(p: Player) -> float:
	# Silent until it moves: no music cue to give it away.
	if state == S.TELEGRAPH or state == S.STRIKE:
		return clampf(1.0 - p.global_position.distance_to(global_position) / 10.0, 0.0, 1.0)
	return 0.0


func get_inspect_text() -> String:
	return "Anglerfish — %s (%.1fs)   lure: '%s'   hits %d/%d" % [S.keys()[state], _state_t, fake_name, hits, Balance.ANGLER_HITS]


func is_dead() -> bool:
	return state == S.DEAD
