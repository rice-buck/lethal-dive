class_name Eel
extends Node3D
## Giant moray living in a den in the reef wall. It never leaves home, but it can come a long way out.
##   HIDDEN  — tucked in the hole; now and then its head peeks out.
##   WATCH   — you came within ~8 m: head out, mouth working, eyes glow amber, hiss. Back off!
##             Hanging around close (or touching distance) PROVOKES it.
##   CHASE   — provoked: eyes go red, it surges out up to ~5 m from the hole after you and bites.
##   RETRACT — pulls back in, short cooldown, stays twitchy for a while.
## The body works like a rope fed out of a tunnel: the part outside the den is a FABRIK chain from
## the den mouth to the head, the rest runs straight back into the rock. The body mesh is bent on
## the GPU (Shaders.eel_body) from the chain points, so one eel is two draw calls and no mesh rebuilds.

enum S { HIDDEN, WATCH, CHASE, RETRACT }

const BODY_LEN := 9.0          # m of eel (most of it stays in the rock until it comes out)
const CHAIN := 12              # points of the outside chain (head .. den mouth)
const BODY_PTS := 25           # points sent to the body shader (head .. tail)

var world: World
var den_mouth := Vector3.ZERO
var den_dir := Vector3.FORWARD
var state: S = S.HIDDEN

var _chain: Array = []         # outside chain, [0] = head, [CHAIN-1] = den mouth
var _out_len := 0.3            # how much body is outside the den
var _head: Node3D
var _jaw: Node3D
var _body: MeshInstance3D
var _body_mat: ShaderMaterial
var _eye_mat: StandardMaterial3D
var _head_target := Vector3.ZERO
var _state_t := 0.0
var _cool := 0.0
var _anger := 0.0              # 0..1, provoked at 1
var _away_t := 0.0
var _peek_t := 0.0
var _bit := false
var _stun := 0.0               # speared: hides and won't come out
var _t := 0.0
var _rng := RandomNumberGenerator.new()
# co-op
var _tp: Player = null
var _gape := 0.0
var _net_head := Vector3.ZERO
var _net_has := false


func setup(w: World, mouth: Vector3, outward: Vector3, rng_seed: int) -> void:
	world = w
	den_mouth = mouth
	den_dir = outward.normalized()
	name = "Eel"
	add_to_group("monsters")
	_rng.seed = rng_seed
	_peek_t = _rng.randf_range(3.0, 9.0)
	for i in CHAIN:
		_chain.append(den_mouth - den_dir * 0.02 * float(CHAIN - 1 - i))
	_build()
	_head_target = den_mouth - den_dir * 0.3
	_update_visual(0.0, 1.0, true)


## How far from the den mouth its jaws can reach.
func reach() -> float:
	return Balance.EEL_CHASE_RANGE


# ------------------------------------------------------------------ build

func _build() -> void:
	# --- body: a straight tube along t = 0 (neck) .. 1 (tail tip); the shader bends it ---
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const RINGS := 56
	const SIDES := 18
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()
	noise.frequency = 0.9
	var ring_pts: Array = []
	for r in RINGS + 1:
		var t := float(r) / RINGS
		var hh := lerpf(0.2, 0.24, smoothstep(0.0, 0.12, t)) * (1.0 - smoothstep(0.35, 1.0, t) * 0.92)
		var hw := hh * 0.62
		var dorsal := 0.075 * smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(0.85, 1.0, t) * 0.5)
		var ventral := 0.06 * smoothstep(0.45, 0.7, t)
		var ring: Array = []
		for sd in SIDES:
			var a := TAU * float(sd) / SIDES
			var x := sin(a) * hw
			var y := cos(a) * hh
			if sd == 0:
				y += dorsal
			elif sd == SIDES / 2:
				y -= ventral
			# Mottled skin: dark olive with pale speckles and darker blotches; paler belly.
			var u := Vector2(t * BODY_LEN * 2.2, a * 0.9)
			var n := noise.get_noise_2d(u.x * 3.0, u.y * 3.0)
			var n2 := noise.get_noise_2d(u.x * 0.8 + 40.0, u.y * 0.8)
			# Base colour only (olive-brown, paler belly); the shader paints the mottling.
			var c := Color(0.27, 0.27, 0.12).lerp(Color(0.2, 0.22, 0.09), clampf(n2 * 1.5 + 0.5, 0.0, 1.0))
			c = c.lerp(Color(0.22, 0.2, 0.09), clampf(n * 0.5, 0.0, 0.4))
			if cos(a) < -0.55:
				c = c.lerp(Color(0.45, 0.43, 0.26), 0.6)
			if sd == 0 or sd == SIDES / 2:
				c = Color(0.06, 0.07, 0.03)
			ring.append([Vector2(x, y), Vector2(sin(a), cos(a)), c, t])
		ring_pts.append(ring)
	for r in RINGS:
		for sd in SIDES:
			var a0: Array = ring_pts[r][sd]
			var a1: Array = ring_pts[r][(sd + 1) % SIDES]
			var b0: Array = ring_pts[r + 1][sd]
			var b1: Array = ring_pts[r + 1][(sd + 1) % SIDES]
			for v in [a0, b0, a1, a1, b0, b1]:
				var vv: Array = v
				var xy: Vector2 = vv[0]
				var nn: Vector2 = vv[1]
				st.set_color(vv[2])
				st.set_normal(Vector3(nn.x, nn.y, 0.0))
				st.set_uv(Vector2(float(vv[3]), 0.0))
				st.add_vertex(Vector3(xy.x, xy.y, 0.0))
	_body = MeshInstance3D.new()
	_body.mesh = st.commit()
	_body.top_level = true
	_body_mat = Shaders.eel_body()
	_body.material_override = _body_mat
	add_child(_body)
	_body.global_transform = Transform3D.IDENTITY
	_body.custom_aabb = AABB(den_mouth - Vector3.ONE * 9.0, Vector3.ONE * 18.0)

	# --- head: blunt moray skull with the bulging neck, gaping jaw full of fangs (points along -Z) ---
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.42
	mat.metallic_specular = 0.55
	_head = Node3D.new()
	_head.top_level = true
	add_child(_head)
	var skin := Color(0.2, 0.2, 0.09)
	var pale := Color(0.58, 0.55, 0.28)
	var hk := MeshKit.new()
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.15, 0.25, 0.3)), Vector3(0, 0.03, 0.1)), skin, 7, 14)        # neck hump
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.135, 0.17, 0.26)), Vector3(0, 0.04, -0.13)), skin, 7, 14)     # skull
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.095, 0.075, 0.2)), Vector3(0, 0.03, -0.33)), skin, 6, 12)     # snout
	for i in 26:
		var a := _rng.randf() * PI - PI * 0.5
		var z := _rng.randf_range(-0.38, 0.2)
		hk.sphere(0.018, Transform3D(Basis(), Vector3(sin(a) * 0.13, 0.05 + cos(a) * 0.17, z)), pale, 3, 6)          # speckles
	hk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.08, 0.02, 0.16)), Vector3(0, -0.035, -0.3)), Color(0.45, 0.1, 0.14), 4, 10)  # palate
	for s in [-1.0, 1.0]:
		var sf: float = s
		hk.rod(Vector3(0.035 * sf, 0.06, -0.5), Vector3(0.045 * sf, 0.1, -0.53), 0.012, 0.006, skin.darkened(0.3), 5)   # nostril tubes
		hk.sphere(0.022, Transform3D(Basis(), Vector3(0.07 * sf, -0.0, 0.2)), Color(0.02, 0.02, 0.02), 3, 6)            # gill pore
		# Upper teeth: a row of hooked fangs pointing down + a big front fang.
		for i in 7:
			var z2 := -0.47 + i * 0.045
			var ln := 0.05 if i > 0 else 0.085
			hk.cylinder(0.011, 0.0, ln, Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0.055 * sf, -0.03 - ln * 0.5, z2)), Color(0.93, 0.92, 0.82), 4, false)
	var hm := MeshInstance3D.new()
	hm.mesh = hk.commit()
	hm.material_override = mat
	_head.add_child(hm)
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.06, -0.05)
	_head.add_child(_jaw)
	var jk := MeshKit.new()
	jk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.085, 0.05, 0.26)), Vector3(0, -0.02, -0.23)), skin, 5, 12)
	jk.sphere(1.0, Transform3D(Basis().scaled(Vector3(0.065, 0.02, 0.2)), Vector3(0, 0.02, -0.22)), Color(0.55, 0.12, 0.16), 4, 10)   # tongue/mouth
	for s in [-1.0, 1.0]:
		var sf2: float = s
		for i in 7:
			var z3 := -0.43 + i * 0.045
			var ln2 := 0.045 if i > 0 else 0.07
			jk.cylinder(0.01, 0.0, ln2, Transform3D(Basis(), Vector3(0.05 * sf2, 0.02 + ln2 * 0.5, z3)), Color(0.93, 0.92, 0.82), 4, false)
	var jm := MeshInstance3D.new()
	jm.mesh = jk.commit()
	jm.material_override = mat
	_jaw.add_child(jm)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(0.75, 0.6, 0.15)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Color(1.0, 0.7, 0.1)
	_eye_mat.emission_energy_multiplier = 0.0
	_eye_mat.roughness = 0.1
	for s in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.024
		em.height = 0.048
		em.radial_segments = 10
		em.rings = 6
		eye.mesh = em
		eye.material_override = _eye_mat
		eye.position = Vector3(0.075 * float(s), 0.12, -0.3)
		_head.add_child(eye)
		var pupil := MeshInstance3D.new()
		var pm := SphereMesh.new()
		pm.radius = 0.012
		pm.height = 0.024
		pupil.mesh = pm
		pupil.material_override = Geo.mat(Color(0.01, 0.01, 0.01))
		pupil.position = Vector3(0.09 * float(s), 0.125, -0.305)
		_head.add_child(pupil)


# ------------------------------------------------------------------ brain

func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	if Net.is_client():
		_net_puppet(delta)
		return
	_tp = CreatureNet.pick_target(self, _tp, world, CreatureNet.in_water)
	var p := _tp
	var target := p.global_position + Vector3(0, 1.0, 0)
	var dist := den_mouth.distance_to(target)
	if dist > 70.0 and state == S.HIDDEN:
		return   # nobody around: don't even animate
	_t += delta
	_state_t += delta
	_cool = maxf(_cool - delta, 0.0)
	_stun = maxf(_stun - delta, 0.0)
	var valid := Dev.monsters and not p.dead and p.head_under and not p.in_air_pocket
	var head := _chain[0] as Vector3
	var mouth_out := den_mouth + den_dir * 0.7
	var head_speed := 3.0
	var gape := 0.0

	match state:
		S.HIDDEN:
			_anger = maxf(_anger - delta * 0.1, 0.0)
			_head_target = den_mouth - den_dir * 0.3
			_peek_t -= delta
			if _peek_t < 0.0:
				_head_target = den_mouth + den_dir * 0.35
				gape = 0.2
				if _peek_t < -2.5:
					_peek_t = _rng.randf_range(4.0, 10.0)
			if _stun > 0.0:
				_head_target = den_mouth - den_dir * 0.6
				_peek_t = maxf(_peek_t, 2.0)
			elif valid and dist < Balance.EEL_WATCH_RANGE:
				_enter(S.WATCH)
		S.WATCH:
			if _stun > 0.0:
				_enter(S.HIDDEN)
			var look := (target - mouth_out).normalized()
			_head_target = mouth_out + look * 0.3 + Vector3(sin(_t * 2.1), sin(_t * 1.7) * 0.6, cos(_t * 1.3)) * 0.07
			gape = 0.3 + 0.25 * maxf(sin(_t * 2.6), 0.0)     # morays "breathe" by opening the mouth
			head_speed = 2.5
			# Provocation: hanging around inside its space makes it angrier and angrier.
			if valid and dist < Balance.EEL_PROVOKE_RANGE:
				_anger += delta * (Balance.EEL_PROVOKE_RANGE - dist) / Balance.EEL_PROVOKE_RANGE * Balance.EEL_PROVOKE_RATE
			else:
				_anger = maxf(_anger - delta * 0.15, 0.0)
			if not valid or dist > Balance.EEL_WATCH_RANGE + 1.5:
				_enter(S.HIDDEN)
			elif _cool <= 0.0 and (dist < Balance.EEL_STRIKE_RANGE or _anger >= 1.0):
				_bit = false
				_enter(S.CHASE)
		S.CHASE:
			# Surge out after you (very fast for the first moment), never more than its reach from home.
			head_speed = Balance.EEL_LUNGE_SPEED if _state_t < 0.45 else Balance.EEL_CHASE_SPEED
			gape = 1.0
			var aim := target + p.velocity * 0.25
			var to := aim - den_mouth
			if to.length() > reach():
				to = to.normalized() * reach()
			_head_target = _clip_to_world(den_mouth + den_dir * 0.4, den_mouth + to)
			if not _bit and valid and head.distance_to(target) < Balance.EEL_BITE_DISTANCE:
				_bit = true
				Sfx.play_at("bite", world, head, 0.0, 1.2)
				if world.coop != null:
					world.coop.creature_event(self, "bite", [head])
				p.take_hit(Balance.EEL_BITE_DAMAGE, "Bitten by a moray eel", den_mouth)
			if not valid or dist > reach() + 1.2:
				_away_t += delta
			else:
				_away_t = 0.0
			if _bit or _away_t > 1.0 or _state_t > Balance.EEL_CHASE_TIME:
				_enter(S.RETRACT)
		S.RETRACT:
			head_speed = 4.5
			gape = 0.25
			_head_target = mouth_out
			if head.distance_to(mouth_out) < 0.25 or _state_t > 2.0:
				_cool = Balance.EEL_COOLDOWN
				_anger = 0.0 if _stun > 0.0 else 0.45   # stays twitchy (unless it was speared)
				_enter(S.WATCH if (valid and dist < Balance.EEL_WATCH_RANGE and _stun <= 0.0) else S.HIDDEN)

	head = head.move_toward(_head_target, head_speed * delta)
	_chain[0] = head
	var want_out := clampf(den_mouth.distance_to(head) * 1.12 + 0.25, 0.3, reach() + 0.6)
	_out_len = move_toward(_out_len, want_out, delta * 14.0)
	_solve_chain()
	_gape = gape
	_update_visual(gape, delta)


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	_away_t = 0.0
	match s:
		S.WATCH:
			_eye_mat.emission = Color(1.0, 0.7, 0.1)
			_eye_mat.emission_energy_multiplier = 2.2
			Sfx.play_at("eel_hiss", world, den_mouth, -2.0, _rng.randf_range(0.9, 1.1))
		S.CHASE:
			_eye_mat.emission = Color(1.0, 0.12, 0.05)
			_eye_mat.emission_energy_multiplier = 4.0
			Sfx.play_at("eel_lunge", world, den_mouth, 2.0, _rng.randf_range(0.9, 1.05))
		S.HIDDEN:
			_eye_mat.emission_energy_multiplier = 0.0
		S.RETRACT:
			_eye_mat.emission = Color(1.0, 0.7, 0.1)
			_eye_mat.emission_energy_multiplier = 1.5


## Don't push the head through rock: stop just short of whatever is between the den and the target.
func _clip_to_world(from: Vector3, to: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return to
	var hp: Vector3 = hit["position"]
	return hp - (to - from).normalized() * 0.3


## FABRIK between the head and the den mouth, with segment length set by how much body is out.
func _solve_chain() -> void:
	var seg := _out_len / float(CHAIN - 1)
	var n := CHAIN
	for pass_i in 2:
		for i in range(1, n):
			var prev: Vector3 = _chain[i - 1]
			var cur: Vector3 = _chain[i]
			var d := cur - prev
			if d.length() < 0.0001:
				d = -den_dir * 0.01
			_chain[i] = prev + d.normalized() * seg
		_chain[n - 1] = den_mouth
		for i in range(n - 2, -1, -1):
			var nxt: Vector3 = _chain[i + 1]
			var cur2: Vector3 = _chain[i]
			var d2 := cur2 - nxt
			if d2.length() < 0.0001:
				d2 = den_dir * 0.01
			_chain[i] = nxt + d2.normalized() * seg
	# Keep the body leaving the hole straight out of it for the first bit.
	var j: Vector3 = _chain[n - 2]
	_chain[n - 2] = j.lerp(den_mouth + den_dir * seg, 0.6)


## Point at arc length s from the head: outside the den along the chain, then back into the hole
## and down into the reef (so a long eel never pokes out of the far side of a thin rock).
func _body_point(s: float) -> Vector3:
	if s >= _out_len:
		var inside := s - _out_len
		var back := minf(inside, 1.1)
		return den_mouth - den_dir * back - Vector3(0, maxf(inside - 1.1, 0.0), 0)
	var seg := _out_len / float(CHAIN - 1)
	var f := s / seg
	var i := mini(int(f), CHAIN - 2)
	return (_chain[i] as Vector3).lerp(_chain[i + 1], f - float(i))


func _update_visual(gape: float, delta: float, snap: bool = false) -> void:
	# Place the head first: the neck is built from the head's transform below.
	var h: Vector3 = _chain[0]
	var hdir := h - _body_point(0.35)
	if state == S.WATCH or state == S.CHASE:
		var look_at_p := _tp if _tp != null and is_instance_valid(_tp) else world.player
		hdir = hdir.normalized().lerp(((look_at_p.global_position + Vector3(0, 1.0, 0)) - h).normalized(), 0.35)
	if hdir.length() < 0.001 or absf(hdir.normalized().dot(Vector3.UP)) > 0.98:
		hdir = den_dir
	var want := Basis.looking_at(hdir.normalized(), Vector3.UP)
	var cur := _head.global_transform.basis.orthonormalized()
	var k := 1.0 if snap else clampf(delta * 10.0, 0.0, 1.0)
	_head.global_transform = Transform3D(cur.slerp(want, k), h)
	_jaw.rotation.x = lerpf(_jaw.rotation.x, -0.75 * gape, clampf(delta * 14.0, 0.0, 1.0))

	var neck := 0.32
	var pts := PackedVector3Array()
	pts.resize(BODY_PTS)
	var swim := 1.0 if state == S.CHASE else 0.35
	# The neck grows out of the back of the head (whatever way the head is turned) and blends into
	# the chain over the first metre, so the head can never look detached from the body.
	var hx := _head.global_transform
	var head_back := hx * Vector3(0, -0.01, 0.3)
	var head_z := hx.basis.z.normalized()
	for i in BODY_PTS:
		var s := neck + (BODY_LEN - neck) * float(i) / float(BODY_PTS - 1)
		var p := _body_point(s)
		var along := s - neck
		if along < 1.0:
			p = (head_back + head_z * along).lerp(p, smoothstep(0.0, 1.0, along))
		# A slow side-to-side undulation on the part that's outside.
		if s < _out_len:
			var dir := (_body_point(maxf(s - 0.1, 0.0)) - _body_point(s + 0.1))
			var side := dir.cross(Vector3.UP)
			if side.length() > 0.001:
				p += side.normalized() * sin(_t * 6.0 * swim - s * 2.4) * 0.06 * swim * minf(s, 1.0)
		pts[i] = p
	_body_mat.set_shader_parameter("pts", pts)


## Spear support: morays have no physics body, so spears ask whether their path crosses the eel.
func spear_test(a: Vector3, b: Vector3) -> bool:
	if _out_len < 0.5:
		return false   # tucked inside the rock
	var pts: Array = [_chain[0]]
	for i in range(2, CHAIN, 2):
		pts.append(_chain[i])
	for p in pts:
		var c := Geometry3D.get_closest_point_to_segment(p, a, b)
		if c.distance_to(p) < 0.3:
			return true
	return false


func on_speared(_dmg: float, _dir: Vector3) -> void:
	if world.coop != null:
		world.coop.creature_event(self, "speared", [])
	_stun = Balance.EEL_STUN_TIME
	_anger = 0.0
	Sfx.play_at("eel_hiss", world, den_mouth, 4.0, 0.7)
	_enter(S.RETRACT)


func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead:
		return 0.0
	match state:
		S.CHASE:
			return 1.0
		S.WATCH:
			return 0.35 + 0.4 * _anger
	return 0.0


func get_inspect_text() -> String:
	return "Eel — %s (%.1fs)  anger %.2f  cooldown %.1f  out %.1f m  reach %.1f m" % [S.keys()[state], _state_t, _anger, _cool, _out_len, reach()]


# ------------------------------------------------------------------ co-op
# Morays are built with the reef on every machine; the host's copy thinks, the others follow.

func net_state() -> Array:
	return [_chain[0], _out_len, int(state), _gape, _stun]


func net_apply(a: Array) -> void:
	_net_head = a[0]
	_out_len = float(a[1])
	var st := int(a[2]) as S
	if st != state:
		_enter(st)
	_gape = float(a[3])
	_stun = float(a[4])
	if not _net_has:
		_net_has = true
		_chain[0] = _net_head


func net_event(ev: String, args: Array) -> void:
	match ev:
		"bite":
			Sfx.play_at("bite", world, args[0], 0.0, 1.2)
		"speared":
			Sfx.play_at("eel_hiss", world, den_mouth, 4.0, 0.7)


func _net_puppet(delta: float) -> void:
	if world.player.global_position.distance_to(den_mouth) > 70.0 and state == S.HIDDEN:
		return
	_t += delta
	_state_t += delta
	if _net_has:
		var h: Vector3 = _chain[0]
		_chain[0] = h.lerp(_net_head, clampf(delta * 14.0, 0.0, 1.0)) if h.distance_to(_net_head) < 4.0 else _net_head
	_solve_chain()
	_update_visual(_gape, delta)
