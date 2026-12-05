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
# co-op
var _tp: Player = null
var _spawn_args: Array = []


func setup(w: World, s: CaveSite, body_pos: Vector3, facing: Vector3) -> void:
	_spawn_args = [body_pos, facing]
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


const JAW_IDLE := -0.22     # always a little agape
const JAW_WIDE := -0.8
const JAW_SHUT := 0.03

var _fins: Array = []          # [Node3D, axis, phase, amplitude]


## A deep-sea anglerfish: a huge head that is nearly all mouth, a jutting lower jaw lined with
## long glassy fangs (more fangs hanging from the upper jaw), small dull eyes, a body that tapers
## to a fanned tail, spiny dorsal fins, fan-shaped pectoral fins with red-tipped rays. Brown and
## ochre, banded and wrinkled (Shaders.angler_skin). Faces -Z; about 3 m nose to tail.
func _build_fish() -> void:
	_fish = Node3D.new()
	add_child(_fish)
	var r := RandomNumberGenerator.new()
	r.seed = _rng.seed + 5
	var skin := Shaders.angler_skin()
	var skin_col := Color(0.74, 0.46, 0.22, 1.0)
	var dark := Color(0.42, 0.25, 0.12, 1.0)
	var belly := Color(0.84, 0.64, 0.4, 1.0)
	var tooth := Color(0.78, 0.76, 0.68, 0.0)
	var gullet := Color(0.14, 0.03, 0.03, 0.0)
	# --- Body: a loft of elliptical rings, nose (upper lip) to tail.
	# [z, half width, half height, centre y]
	var prof := [[-0.62, 0.62, 0.36, 0.30], [-0.45, 0.8, 0.55, 0.25], [-0.2, 0.9, 0.75, 0.18],
		[0.15, 0.88, 0.82, 0.12], [0.5, 0.75, 0.72, 0.08], [0.85, 0.56, 0.56, 0.06],
		[1.2, 0.38, 0.42, 0.05], [1.5, 0.24, 0.3, 0.05], [1.78, 0.13, 0.2, 0.05], [1.95, 0.07, 0.12, 0.05]]
	var k := MeshKit.new()
	var st := _loft(prof, 18, skin_col, belly)
	# Gullet: the open throat behind the lips (dark, so the mouth reads as a hole).
	k.sphere(0.6, Transform3D(Basis().scaled(Vector3(1.25, 0.55, 0.7)), Vector3(0, 0.02, -0.38)), gullet, 6, 10)
	# Upper jaw fangs: long, glassy, hanging and curving back in, longest at the front.
	for t in 10:
		var a := lerpf(-1.15, 1.15, (float(t) + r.randf_range(-0.3, 0.3)) / 9.0)
		var rim := Vector3(sin(a) * 0.6, 0.0, -0.6 + (1.0 - cos(a)) * 0.35)
		# A few long fangs among shorter ones, set at odd angles.
		var l := (0.12 + 0.3 * pow(maxf(1.0 - absf(a) / 1.2, 0.0), 1.5)) * (r.randf_range(1.3, 1.7) if t % 3 == 1 else r.randf_range(0.5, 0.9))
		var tilt := Vector3(r.randf_range(-0.25, 0.25), -1.0, r.randf_range(0.2, 0.55)).normalized()
		_fang(k, rim, tilt, l, tooth)
	# Eyes: small, dull, set high and back on the head.
	for sx in [-1.0, 1.0]:
		k.sphere(0.075, Transform3D(Basis(), Vector3(float(sx) * 0.58, 0.62, -0.28)), Color(0.5, 0.42, 0.3, 0.0), 5, 7)
		k.sphere(0.048, Transform3D(Basis(), Vector3(float(sx) * 0.62, 0.64, -0.31)), Color(0.04, 0.04, 0.05, 0.0), 4, 6)
	var mi := MeshInstance3D.new()
	mi.mesh = st
	mi.material_override = skin
	_fish.add_child(mi)
	var mi2 := MeshInstance3D.new()
	mi2.mesh = k.commit()
	mi2.material_override = skin
	_fish.add_child(mi2)
	# --- Lower jaw: a deep scoop that juts out past the upper jaw (an underbite), its rim lined
	# with the longest fangs, pointing up and back. Hinged under the eyes.
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.05, 0.05)
	_fish.add_child(_jaw)
	var kj := MeshKit.new()
	var sj := _scoop(r, skin_col, belly, gullet)
	for t in 12:
		var a2 := lerpf(-1.25, 1.25, (float(t) + r.randf_range(-0.3, 0.3)) / 11.0)
		var rim2 := Vector3(sin(a2) * 0.78, 0.04 + (1.0 - absf(a2) / 1.3) * 0.1, -1.0 + (1.0 - cos(a2)) * 0.55)
		var l2 := (0.14 + 0.36 * pow(maxf(1.0 - absf(a2) / 1.3, 0.0), 1.3)) * (r.randf_range(1.25, 1.6) if t % 3 == 0 else r.randf_range(0.5, 0.95))
		var tilt2 := Vector3(r.randf_range(-0.3, 0.3), 1.0, r.randf_range(0.1, 0.5)).normalized()
		_fang(kj, rim2, tilt2, l2, tooth)
	var jm := MeshInstance3D.new()
	jm.mesh = sj
	jm.material_override = skin
	_jaw.add_child(jm)
	var jm2 := MeshInstance3D.new()
	jm2.mesh = kj.commit()
	jm2.material_override = skin
	_jaw.add_child(jm2)
	_jaw.rotation.x = JAW_IDLE
	# --- Fins (each on its own node so they can wave).
	var fin_col := Color(0.7, 0.42, 0.2, 0.35)
	var fin_tip := Color(0.85, 0.3, 0.15, 0.35)
	# Tail: a broad fan.
	_add_fin(Vector3(0, 0.05, 1.92), Basis(Vector3.RIGHT, 0.0), 0.85, 1.5, 11, fin_col, fin_tip, r, Vector3.UP, 0.0, 0.35)
	# Spiny dorsal fins along the back.
	# (the fan lies in its local YZ plane, rays along +Z: tip it up so they rake up and back)
	_add_fin(Vector3(0, 0.6, 0.7), Basis(Vector3.RIGHT, -0.9), 0.55, 0.9, 9, fin_col, fin_tip, r, Vector3.UP, 1.0, 0.1)
	_add_fin(Vector3(0, 0.4, 1.3), Basis(Vector3.RIGHT, -0.6), 0.4, 0.8, 7, fin_col, fin_tip, r, Vector3.UP, 1.6, 0.1)
	# Pectoral fins: fans out to the sides, swept back.
	for sx in [-1.0, 1.0]:
		_add_fin(Vector3(float(sx) * 0.62, -0.15, 0.55), Basis(Vector3.UP, float(sx) * 0.9) * Basis(Vector3.FORWARD, float(sx) * 1.2), 0.55, 1.3, 9, fin_col, fin_tip, r, Vector3.UP, float(sx) * 0.8, 0.3)
		# Small pelvic fins underneath.
		_add_fin(Vector3(float(sx) * 0.3, -0.55, 0.35), Basis(Vector3.UP, float(sx) * 0.5) * Basis(Vector3.FORWARD, float(sx) * 2.4), 0.3, 1.0, 6, fin_col, fin_tip, r, Vector3.UP, 2.0, 0.2)
	_build_rod()


## Loft elliptical rings into a closed body (front ring is the upper lip; capped dark inside).
func _loft(prof: Array, segs: int, top: Color, under: Color) -> ArrayMesh:
	var stt := SurfaceTool.new()
	stt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	var gullet := Color(0.16, 0.04, 0.03, 0.0)
	for e in prof:
		var ring: Array = []
		var z := float(e[0])
		# Towards the front, the underside of the head is the roof of the open mouth: pulled up
		# into a dark palate, so from the front or below you look into a gaping maw.
		var f := clampf((0.25 - z) / 0.7, 0.0, 1.0)
		for sd in segs + 1:
			var a := TAU * float(sd) / segs
			var y := float(e[3]) + cos(a) * float(e[2])
			var x := sin(a) * float(e[1])
			var nrm := Vector3(sin(a) / float(e[1]), cos(a) / float(e[2]), 0.0).normalized()
			var c := top.lerp(under, smoothstep(0.2, -0.6, cos(a)))
			if cos(a) < -0.15 and f > 0.0:
				var k := f * smoothstep(-0.15, -0.6, cos(a))
				y = lerpf(y, float(e[3]) + float(e[2]) * 0.05, k)
				x *= lerpf(1.0, 0.9, k)
				nrm = nrm.lerp(Vector3.DOWN, k).normalized()
				c = c.lerp(gullet, k)
			ring.append([Vector3(x, y, z), nrm, c])
		rings.append(ring)
	for ri in rings.size() - 1:
		for sd in segs:
			var a0: Array = rings[ri][sd]
			var a1: Array = rings[ri][sd + 1]
			var b0: Array = rings[ri + 1][sd]
			var b1: Array = rings[ri + 1][sd + 1]
			for v in [a0, b0, a1, a1, b0, b1]:
				stt.set_color(v[2])
				stt.set_normal(v[1])
				stt.add_vertex(v[0])
	# Tail tip cap.
	var last: Array = rings[rings.size() - 1]
	var tip := Vector3(0, float(prof[prof.size() - 1][3]), float(prof[prof.size() - 1][0]) + 0.05)
	for sd in segs:
		for v in [last[sd], [tip, Vector3.BACK, top], last[sd + 1]]:
			stt.set_color(v[2])
			stt.set_normal(v[1])
			stt.add_vertex(v[0])
	return stt.commit()


## The lower jaw: a U-shaped scoop (open at the top), widest at the hinge, its front edge
## curling up past the upper lip.
func _scoop(_r: RandomNumberGenerator, outside: Color, under: Color, inside: Color) -> ArrayMesh:
	var stt := SurfaceTool.new()
	stt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_along := 9
	var n_round := 12
	var outer: Array = []
	var inner: Array = []
	for i in n_along + 1:
		var t := float(i) / n_along            # 0 hinge .. 1 chin
		var z := lerpf(0.05, -1.0, t)
		var hw := lerpf(0.9, 0.55, t * t)
		var dep := lerpf(0.55, 0.22, t)
		var lift := t * t * 0.18                # the chin curls up
		var ro: Array = []
		var rin: Array = []
		for j in n_round + 1:
			var a := lerpf(-PI * 0.5, PI * 0.5, float(j) / n_round)
			var po := Vector3(sin(a) * hw, -cos(a) * dep + lift, z)
			var pi_ := Vector3(sin(a) * hw * 0.88, -cos(a) * dep * 0.8 + lift + 0.03, z)
			var nrm := Vector3(sin(a) / hw, -cos(a) / dep, 0.0).normalized()
			ro.append([po, nrm, outside.lerp(under, 0.5 + 0.5 * cos(a))])
			rin.append([pi_, -nrm, inside])
		outer.append(ro)
		inner.append(rin)
	for grid in [outer, inner]:
		for i in n_along:
			for j in n_round:
				var a0: Array = grid[i][j]
				var a1: Array = grid[i][j + 1]
				var b0: Array = grid[i + 1][j]
				var b1: Array = grid[i + 1][j + 1]
				var order := [a0, b0, a1, a1, b0, b1] if grid == outer else [a0, a1, b0, a1, b1, b0]
				for v in order:
					stt.set_color(v[2])
					stt.set_normal(v[1])
					stt.add_vertex(v[0])
	# The lip joining outer and inner skin along the top edge.
	for i in n_along:
		for side in [0, n_round]:
			var o0: Array = outer[i][side]
			var o1: Array = outer[i + 1][side]
			var i0: Array = inner[i][side]
			var i1: Array = inner[i + 1][side]
			for v in [o0, i0, o1, o1, i0, i1]:
				stt.set_color(outside.darkened(0.2))
				stt.set_normal(Vector3.UP)
				stt.add_vertex(v[0])
	# The chin.
	var cl: Array = outer[n_along]
	var ci: Array = inner[n_along]
	for j in n_round:
		for v in [cl[j], ci[j], cl[j + 1], cl[j + 1], ci[j], ci[j + 1]]:
			stt.set_color(outside.darkened(0.15))
			stt.set_normal(Vector3.FORWARD)
			stt.add_vertex(v[0])
	return stt.commit()


## A long glassy fang growing from `root` along `dir`, curving back towards the throat.
func _fang(k: MeshKit, root: Vector3, dir: Vector3, l: float, c: Color) -> void:
	var curve := Vector3(0, 0, 0.35) * l
	var mid := root + dir * l * 0.55 + curve * 0.3
	var tip := root + dir * l + curve
	k.rod(root, mid, 0.022 + l * 0.03, 0.014 + l * 0.02, c, 5, false)
	k.rod(mid, tip, 0.014 + l * 0.02, 0.002, c, 5, false)


## A fan fin: bony rays spreading from a root, a thin membrane between them, the ray tips sticking
## out past it as spines; red towards the edge.
func _add_fin(at: Vector3, b: Basis, length: float, spread: float, rays: int, col: Color, tip: Color, r: RandomNumberGenerator, wave_axis: Vector3, phase: float, amp: float) -> void:
	var node := Node3D.new()
	node.position = at
	node.basis = b
	_fish.add_child(node)
	var stt := SurfaceTool.new()
	stt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ends: Array = []
	for i in rays:
		var a := lerpf(-spread * 0.5, spread * 0.5, float(i) / maxf(rays - 1, 1))
		var l := length * (0.75 + 0.25 * cos(a * 2.0 / maxf(spread, 0.01))) * r.randf_range(0.9, 1.1)
		ends.append(Vector3(0, sin(a) * l, cos(a) * l))
	# Membrane (a little short of the ray tips, with a scalloped edge).
	for i in rays - 1:
		var e0: Vector3 = ends[i] * 0.86
		var e1: Vector3 = ends[i + 1] * 0.86
		var dip := (e0 + e1) * 0.5 * 0.88
		for tri in [[Vector3.ZERO, e0, dip], [Vector3.ZERO, dip, e1]]:
			for v in tri:
				var vv: Vector3 = v
				stt.set_color(col.lerp(tip, clampf(vv.length() / length, 0.0, 1.0)))
				stt.set_normal(Vector3.RIGHT)
				stt.add_vertex(vv)
	var mi := MeshInstance3D.new()
	mi.mesh = stt.commit()
	mi.material_override = Shaders.angler_skin(true)
	node.add_child(mi)
	# Rays (spines).
	var k := MeshKit.new()
	for e in ends:
		k.rod(Vector3.ZERO, e, 0.012, 0.002, tip.darkened(0.2), 4, false)
	var rm := MeshInstance3D.new()
	rm.mesh = k.commit()
	rm.material_override = Shaders.angler_skin()
	node.add_child(rm)
	_fins.append([node, wave_axis, phase, amp, node.basis])



## The illicium: a long fleshy rod growing from the forehead (posed every frame, head to lure).
func _build_rod() -> void:
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.48, 0.3, 0.16)
	rm.roughness = 0.5
	var n := 12
	for i in n:
		var t := float(i) / n
		var cm := CylinderMesh.new()
		cm.bottom_radius = lerpf(0.04, 0.012, t)
		cm.top_radius = lerpf(0.04, 0.012, t + 1.0 / n)
		cm.height = 1.0
		cm.radial_segments = 6
		cm.rings = 1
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
		_strike(_p as Player)


func show_scan(seconds: float) -> void:
	if state == S.IDLE or state == S.TELEGRAPH:
		_tag_t = seconds
		_tag.visible = true


func lure_pos() -> Vector3:
	return _lure_base


func facing() -> Vector3:
	return face


func _mouth() -> Vector3:
	return _fish.global_transform * Vector3(0, 0.0, -0.95)


func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	_t += delta
	_state_t += delta
	if _tag_t > 0.0:
		_tag_t -= delta
		if _tag_t <= 0.0:
			_tag.visible = false
	var host := Net.is_host()
	if host:
		_tp = CreatureNet.pick_target(self, _tp, world, CreatureNet.in_water)
	var p := _tp if _tp != null else world.player
	var pp := p.global_position + Vector3(0, 0.9, 0)
	var lit := state == S.IDLE or state == S.TELEGRAPH
	match state:
		S.IDLE:
			_jaw.rotation.x = lerpf(_jaw.rotation.x, JAW_IDLE + sin(_t * 0.7) * 0.04, delta * 2.0)
			var to := pp - _mouth()
			if host and Dev.monsters and not p.dead and p.head_under and to.length() < Balance.ANGLER_STRIKE_RANGE and to.normalized().dot(face) > 0.1:
				_enter(S.TELEGRAPH)
		S.TELEGRAPH:
			_jaw.rotation.x = lerpf(_jaw.rotation.x, JAW_WIDE * 0.6, delta * 3.0)
			if host and _state_t >= Balance.ANGLER_TELEGRAPH:
				_strike(p)
		S.STRIKE:
			var k := clampf(_state_t / 0.22, 0.0, 1.0)
			# Gape wide on the way in, snap shut at the end.
			_jaw.rotation.x = lerpf(JAW_WIDE, JAW_SHUT, smoothstep(0.55, 1.0, k)) if k > 0.3 else lerpf(JAW_WIDE * 0.6, JAW_WIDE, k / 0.3)
			_fish.position = _lunge * sin(k * PI * 0.5)
			if host and not _strike_hit and k > 0.5:
				# Anyone in its jaws when they close gets it.
				for pl in (world.coop.all_players() if world.coop != null else [p]):
					var q := pl as Player
					var qp := q.global_position + Vector3(0, 0.9, 0)
					if not q.dead and _mouth().distance_to(qp) < 1.4:
						_strike_hit = true
						q.take_hit(Balance.ANGLER_BITE_DAMAGE, "Eaten by an anglerfish", _mouth())
						Sfx.play_at("chomp", world, qp, 8.0, 0.6)
			if host and _state_t > 0.35:
				_enter(S.RETURN)
		S.RETURN:
			var k2 := clampf(_state_t / 0.9, 0.0, 1.0)
			_fish.position = _lunge * (1.0 - k2)
			_jaw.rotation.x = lerpf(JAW_SHUT, JAW_IDLE, k2)
			if host and k2 >= 1.0:
				_enter(S.COOLDOWN)
		S.COOLDOWN:
			if host and _state_t > Balance.ANGLER_COOLDOWN:
				_enter(S.IDLE)
		S.HIDDEN:
			_fish.position = _fish.position.lerp(Vector3(0, 0, 1.4), delta * 2.0)
			if host and _state_t > 30.0:
				_fish.position = Vector3.ZERO
				_enter(S.IDLE)
		S.DEAD:
			_fish.rotation.z = lerpf(_fish.rotation.z, 2.6, delta * 0.8)
			_fish.position = _fish.position.lerp(Vector3(0, -0.6, -0.8), delta * 0.5)
	# Fins ripple; the fish hangs in the water, rising and falling a little.
	var fin_speed := 3.0 if state == S.STRIKE or state == S.RETURN else 1.0
	for f in _fins:
		var fn: Node3D = f[0]
		fn.basis = (f[4] as Basis) * Basis(f[1], sin(_t * 1.6 * fin_speed + float(f[2])) * float(f[3]))
	if state == S.IDLE or state == S.TELEGRAPH or state == S.COOLDOWN:
		_fish.position = _fish.position.lerp(Vector3(0, sin(_t * 0.6) * 0.06, 0), delta * 2.0)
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


func _strike(who: Player = null) -> void:
	# Lunge at where you are right now (it can reach about 3 m out of its hole).
	if who == null:
		who = _tp if _tp != null else world.player
	var pp := who.global_position + Vector3(0, 0.9, 0)
	var rest_mouth := Vector3(0, 0, -0.95)
	_lunge = (to_local(pp) - rest_mouth).limit_length(3.0)
	if _lunge.z > 0.0:
		_lunge.z = 0.0          # never backwards into the wall
	_enter(S.STRIKE)
	_strike_hit = false
	world.noise_event(_mouth(), 12.0)


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	match s:
		S.TELEGRAPH:
			Sfx.play_at("angler_creak", world, _mouth(), -4.0, _rng.randf_range(0.9, 1.1), 15.0)
		S.STRIKE:
			_strike_hit = false
		S.RETURN:
			Sfx.play_at("chomp", world, _mouth(), 2.0, 0.9)
		S.HIDDEN:
			_fish.position = Vector3.ZERO
		S.DEAD:
			remove_from_group("fake_scrap")


## The rod: from the top of the head, arching up and out, then down to the lure.
func _update_rod() -> void:
	var base := _fish.global_transform * Vector3(0, 0.86, -0.25)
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
	if world.coop != null:
		world.coop.creature_event(self, "hurt", [])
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


# ------------------------------------------------------------------ co-op
# The host decides when it strikes; every machine plays the same strike from the state.

func net_spawn_args() -> Array:
	return _spawn_args


func net_build(w: World, s: Location, a: Array) -> void:
	setup(w, s as CaveSite, a[0], a[1])
	(s as CaveSite).anglers.append(self)


func on_cid(cid: int) -> void:
	_interact.key = "lure:%d" % cid


func net_state() -> Array:
	return [int(state), _lunge, hits]


func net_apply(a: Array) -> void:
	_lunge = a[1]
	hits = int(a[2])
	var st := int(a[0]) as S
	if st != state:
		_enter(st)


func net_event(ev: String, _args: Array) -> void:
	if ev == "hurt":
		Sfx.play_at("angler_creak", world, global_position, 4.0, 1.6)
