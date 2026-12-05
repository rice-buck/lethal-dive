class_name Olm
extends Node3D
## The olm: a blind, 7 m long, pale pink cave salamander. It has no eyes and doesn't care about
## light. It hunts by SOUND: your fins (the faster you swim the further it hears), sprinting, every
## exhale's burst of bubbles, a spear shot, a falling rock. Hold your breath (Q) and keep still and
## it will glide right past you. It's too big for squeezes and rifts: those are safe.
##
## States: ROAM (glides along its half of the cave, pauses), LISTEN (a faint sound: stops, lifts
## its head, clicks), STALK (slides towards where the sound came from), HUNT (heard you clearly:
## fast, clicking), LUNGE (a burst at you, 45 damage bite), RECOVER (backs off), SEARCH (circles
## where it last heard you, head sweeping), FLEE (speared enough: leaves for a while).
## Body: a chain that follows the head's trail with a swimming wave down it, bent on the GPU.

enum S { ROAM, LISTEN, STALK, HUNT, LUNGE, RECOVER, SEARCH, FLEE }

const PTS := 25
const LENGTH := 7.0
const SEG := LENGTH / float(PTS - 1)

var world: World
var site: CaveSite
var cave: Cave
var state: S = S.ROAM
var index := 0
var side_dir := Vector2.RIGHT     # which half of the cave it roams
var hits := 0

var _graph: Array
var _path: Array = []
var _state_t := 0.0
var _pause := 0.0
var _target := Vector3.ZERO
var _heard_pos := Vector3.ZERO
var _heard_t := -99.0
var _last_event_t := 0.0
var _grace := 25.0
var _speed := 0.0
var _heading := Vector3.FORWARD
var _phase := 0.0
var _head_lift := 0.0
var _head_sweep := 0.0
var _jaw := 0.0
var _click_t := 0.0
var _bite_done := false
var _rng := RandomNumberGenerator.new()
var _trail: Array = []            # head positions, newest first, ~0.1 m apart
var _pts := PackedVector3Array()
var _body: MeshInstance3D
var _mat: ShaderMaterial
var _gills: Array = []
var _legs: Array = []
var _jaw_mi: MeshInstance3D
var _debug: Label3D
var _on_graph := false            # steering along a checked graph leg (no squeeze test needed)
var _stuck_t := 0.0
var _stuck_ref := Vector3.ZERO
var _blocked_t := 0.0             # pressing at a mouth it can't fit through
# co-op
var _net_pos := Vector3.ZERO
var _net_has := false


func setup(w: World, s: CaveSite, c: Cave, half: Vector2, idx: int) -> void:
	world = w
	site = s
	cave = c
	side_dir = half
	index = idx
	name = "Olm%d" % idx
	add_to_group("monsters")
	_rng.seed = GameState.rng.randi()
	_graph = cave.big_graph(Balance.OLM_MIN_PASSAGE * 1.4)
	global_position = _graph[0][_spawn_node()]
	_heading = Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized()
	for i in int(LENGTH / 0.1) + 4:
		_trail.append(global_position - _heading * 0.1 * i)
	_pts.resize(PTS)
	_build_model()
	_update_body(0.0)


## Each olm has its own sector of the cave (they overlap a little), plus the middle around the hole.
func _in_half(p: Vector3) -> bool:
	var off := Vector2(p.x - Cave.HOLE.x, p.z - Cave.HOLE.y)
	if off.length() < 20.0:
		return true
	return off.normalized().dot(side_dir) > cos(deg_to_rad(80.0))


func _spawn_node() -> int:
	var best := 0
	var bd := -INF
	for i in (_graph[0] as Array).size():
		var p: Vector3 = _graph[0][i]
		if not _in_half(p) or _graph[2][i] == -1 or not cave.big_main(i):
			continue
		# Out in the middle reaches of its sector (not right by the bell, not off in a far corner).
		var hd := Vector2(p.x, p.z).distance_to(Cave.HOLE)
		var score := -absf(hd - 55.0) + _rng.randf() * 25.0
		if score > bd:
			bd = score
			best = i
	return best


# ================================================================== model

func _build_model() -> void:
	# Body: rings along the length, cross-section in XY, UV.x = 0 (snout) .. 1 (tail tip).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 48
	var sides := 12
	var ring_pts: Array = []
	for r in rings + 1:
		var t := float(r) / rings
		var w := _profile_w(t)
		var h := _profile_h(t)
		var ring: Array = []
		for sd in sides:
			var a := TAU * float(sd) / sides
			var x := sin(a) * w
			var y := cos(a) * h
			# Flattened belly, a dorsal ridge on the tail.
			if y < 0.0:
				y *= 0.75
			if t > 0.55 and absf(sin(a)) < 0.25 and y > 0.0:
				y += 0.12 * smoothstep(0.55, 0.75, t) * (1.0 - smoothstep(0.9, 1.0, t))
			var n := Vector2(sin(a) / maxf(w, 0.01), cos(a) / maxf(h, 0.01)).normalized()
			ring.append([Vector2(x, y), n, t])
		ring_pts.append(ring)
	for r in rings:
		for sd in sides:
			var a0: Array = ring_pts[r][sd]
			var a1: Array = ring_pts[r][(sd + 1) % sides]
			var b0: Array = ring_pts[r + 1][sd]
			var b1: Array = ring_pts[r + 1][(sd + 1) % sides]
			for v in [a0, b0, a1, a1, b0, b1]:     # (clockwise = front face in Godot)
				var vv: Array = v
				var xy: Vector2 = vv[0]
				var nn: Vector2 = vv[1]
				st.set_normal(Vector3(nn.x, nn.y, 0.0))
				st.set_uv(Vector2(float(vv[2]), 0.0))
				st.add_vertex(Vector3(xy.x, xy.y, 0.0))
	_body = MeshInstance3D.new()
	_body.mesh = st.commit()
	_body.top_level = true
	_mat = Shaders.olm_body().duplicate() as ShaderMaterial   # own copy: each olm bends its own body
	_body.material_override = _mat
	add_child(_body)
	_body.global_transform = Transform3D.IDENTITY
	_body.extra_cull_margin = 16384.0
	# External gills: three feathery blood-red tufts each side behind the head.
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.75, 0.12, 0.12)
	gm.emission_enabled = true
	gm.emission = Color(0.35, 0.02, 0.02)
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	gm.roughness = 0.6
	for sd2 in [-1.0, 1.0]:
		for g in 3:
			var k := MeshKit.new()
			k.rod(Vector3.ZERO, Vector3(0, 0, 0.28), 0.018, 0.01, Color.WHITE, 4)
			for f in 7:
				var z := 0.04 + f * 0.035
				k.box(Vector3(0.12 - f * 0.012, 0.006, 0.012), Transform3D(Basis(), Vector3(0, 0, z)), Color.WHITE)
				k.box(Vector3(0.006, 0.1 - f * 0.01, 0.012), Transform3D(Basis(), Vector3(0, 0, z)), Color.WHITE)
			var mi := MeshInstance3D.new()
			mi.mesh = k.commit()
			mi.material_override = gm
			mi.top_level = true
			add_child(mi)
			_gills.append([mi, float(sd2), g])
	# Four small legs with three toes (front pair at 20%, hind pair at 52%).
	var lm := Shaders.olm_body_static()
	for li in 4:
		var k2 := MeshKit.new()
		k2.rod(Vector3.ZERO, Vector3(0, -0.22, 0), 0.05, 0.035, Color.WHITE, 6)
		k2.rod(Vector3(0, -0.22, 0), Vector3(0, -0.34, -0.06), 0.035, 0.03, Color.WHITE, 6)
		for t2 in 3:
			k2.rod(Vector3(0, -0.34, -0.06), Vector3((t2 - 1) * 0.04, -0.38, -0.14), 0.014, 0.008, Color.WHITE, 4)
		var mi2 := MeshInstance3D.new()
		mi2.mesh = k2.commit()
		mi2.material_override = lm
		mi2.top_level = true
		add_child(mi2)
		_legs.append([mi2, 0.2 if li < 2 else 0.52, 1.0 if li % 2 == 0 else -1.0])
	# Lower jaw.
	var kj := MeshKit.new()
	kj.lathe([Vector2(0.0, -0.32), Vector2(0.16, -0.25), Vector2(0.24, -0.05), Vector2(0.25, 0.0)], 10, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1.0, 1.0, 0.25)), Vector3.ZERO), Color.WHITE)
	_jaw_mi = MeshInstance3D.new()
	_jaw_mi.mesh = kj.commit()
	_jaw_mi.material_override = lm
	_jaw_mi.top_level = true
	add_child(_jaw_mi)
	_debug = Label3D.new()
	_debug.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_debug.font_size = 40
	_debug.pixel_size = 0.005
	_debug.no_depth_test = true
	_debug.visible = false
	_debug.top_level = true
	add_child(_debug)


static func _profile_w(t: float) -> float:
	if t < 0.02:
		return lerpf(0.05, 0.2, t / 0.02)
	if t < 0.08:
		return lerpf(0.2, 0.34, (t - 0.02) / 0.06)      # wide flat head
	if t < 0.13:
		return lerpf(0.34, 0.24, (t - 0.08) / 0.05)     # neck
	if t < 0.55:
		return 0.26 + sin((t - 0.13) / 0.42 * PI) * 0.05
	return lerpf(0.26, 0.015, pow((t - 0.55) / 0.45, 0.8))   # tail, flattened sideways


static func _profile_h(t: float) -> float:
	if t < 0.02:
		return lerpf(0.04, 0.1, t / 0.02)
	if t < 0.08:
		return lerpf(0.1, 0.17, (t - 0.02) / 0.06)
	if t < 0.13:
		return 0.19
	if t < 0.55:
		return 0.24 + sin((t - 0.13) / 0.42 * PI) * 0.04
	return lerpf(0.24, 0.05, pow((t - 0.55) / 0.45, 1.3))


# ================================================================== brain

func _physics_process(delta: float) -> void:
	if world == null or world.player == null:
		return
	if Net.is_client():
		_net_puppet(delta)
		return
	_state_t += delta
	_grace = maxf(_grace - delta, 0.0)
	# Whoever is nearest to what it heard (or to it) is the diver it's dealing with.
	var p := _nearest_player(_heard_pos if state in [S.HUNT, S.LUNGE, S.RECOVER] else global_position)
	_listen_all()
	var now := Time.get_ticks_msec() * 0.001
	match state:
		S.ROAM:
			_head_lift = move_toward(_head_lift, 0.0, delta)
			if _pause > 0.0:
				_pause -= delta
				_speed = move_toward(_speed, 0.0, delta * 2.0)
			else:
				if _path.is_empty():
					_pick_roam()
				if _follow(Balance.OLM_ROAM_SPEED, delta):
					_pause = _rng.randf_range(1.0, 4.0)
		S.LISTEN:
			_speed = move_toward(_speed, 0.0, delta * 3.0)
			_head_lift = move_toward(_head_lift, 1.0, delta * 2.0)
			_head_sweep = sin(_state_t * 1.7) * 0.6
			_clicks(delta, 0.5)
			if _state_t > 1.8:
				_go_to(_heard_pos)
				_enter(S.STALK)
		S.STALK:
			_head_lift = move_toward(_head_lift, 0.4, delta)
			_clicks(delta, 1.2)
			if _follow(Balance.OLM_STALK_SPEED, delta) or _state_t > 20.0:
				_enter(S.SEARCH)
		S.HUNT:
			_head_lift = move_toward(_head_lift, 0.2, delta * 2.0)
			_clicks(delta, 3.0)
			if now - _heard_t > Balance.OLM_LOSE_TIME:
				_enter(S.SEARCH)
			else:
				var d := global_position.distance_to(_heard_pos)
				if d < 4.5 and now - _heard_t < 0.8 and _heard_pos.distance_to(p.global_position + Vector3(0, 0.9, 0)) < 3.0:
					_target = p.global_position + Vector3(0, 0.9, 0)
					_enter(S.LUNGE)
					Sfx.play_at("olm_roar", world, global_position, 6.0, _rng.randf_range(0.9, 1.05), 45.0)
					if world.coop != null:
						world.coop.creature_event(self, "roar", [6.0, 1.0])
				elif _direct_ok(_heard_pos):
					_steer(_heard_pos, Balance.OLM_HUNT_SPEED, delta)
				else:
					if _path.is_empty() or _state_t > 1.0:
						_state_t = 0.0
						_go_to(_heard_pos)
					_follow(Balance.OLM_HUNT_SPEED, delta)
		S.LUNGE:
			_jaw = move_toward(_jaw, 1.0, delta * 6.0)
			_steer(_target, Balance.OLM_LUNGE_SPEED, delta)
			var pp := p.global_position + Vector3(0, 0.9, 0)
			if not _bite_done and global_position.distance_to(pp) < Balance.OLM_BITE_RANGE and not p.dead:
				_bite_done = true
				p.take_hit(Balance.OLM_BITE_DAMAGE, "Swallowed by the olm", global_position)
				Sfx.play_at("chomp", world, pp, 6.0, 0.7)
				if world.coop != null:
					world.coop.creature_event(self, "chomp", [pp])
			if _state_t > 0.7 or global_position.distance_to(_target) < 0.6:
				_enter(S.RECOVER)
		S.RECOVER:
			_jaw = move_toward(_jaw, 0.0, delta * 3.0)
			_speed = move_toward(_speed, 0.6, delta * 4.0)
			global_position -= _heading * _speed * delta * 0.6
			_clamp_to_water()
			if _state_t > 2.4:
				_enter(S.HUNT if now - _heard_t < 1.5 else S.SEARCH)
		S.SEARCH:
			_head_lift = move_toward(_head_lift, 0.7, delta)
			_head_sweep = sin(_state_t * 1.2) * 0.8
			_clicks(delta, 0.8)
			if _path.is_empty():
				var around := _heard_pos + Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-1.5, 1.5), _rng.randf_range(-6, 6))
				if cave.is_open(around, 1.0) and _direct_ok(around):
					_path = [around]
				else:
					_pause = 1.0
			if not _path.is_empty() and _path[0] is Vector3:
				var tgt: Vector3 = _path[0]
				_steer(tgt, Balance.OLM_ROAM_SPEED, delta)
				if global_position.distance_to(tgt) < 1.0:
					_path.clear()
			elif _follow(Balance.OLM_ROAM_SPEED, delta):
				_path.clear()
			if _state_t > Balance.OLM_SEARCH_TIME:
				_enter(S.ROAM)
		S.FLEE:
			if _follow(Balance.OLM_HUNT_SPEED, delta) and _state_t > 40.0:
				hits = 0
				_enter(S.ROAM)
	if state != S.LUNGE:
		_jaw = move_toward(_jaw, 0.0, delta * 2.0)
	_watchdog(delta)
	if state != S.LISTEN and state != S.SEARCH:
		_head_sweep = move_toward(_head_sweep, 0.0, delta)
	_update_body(delta)


func _nearest_player(to: Vector3) -> Player:
	var best: Player = world.player
	var bd := INF
	for pl in (world.coop.all_players() if world.coop != null else [world.player]):
		var q := pl as Player
		if q.dead:
			continue
		var d := q.global_position.distance_to(to)
		if d < bd:
			bd = d
			best = q
	return best


## Every diver's swimming counts; it goes for whatever it hears best (see _listen).
func _listen_all() -> void:
	var players: Array = world.coop.all_players() if world.coop != null else [world.player]
	var loudest: Player = null
	var lv := 0.0
	for pl in players:
		var q := pl as Player
		if q.dead or not q.head_under:
			continue
		var r := q.noise_radius()
		var d := global_position.distance_to(q.global_position + Vector3(0, 0.9, 0))
		var v := (r - d) / maxf(r, 0.001) if r > 0.0 else -d
		if loudest == null or v > lv:
			loudest = q
			lv = v
	_listen(loudest if loudest != null else world.player)


## What can it hear? Your swimming (continuously) and every sound event (breath, spear, rocks).
func _listen(p: Player) -> void:
	if _grace > 0.0 or not Dev.monsters or state == S.FLEE or state == S.LUNGE:
		_last_event_t = Time.get_ticks_msec() * 0.001
		return
	var now := Time.get_ticks_msec() * 0.001
	var best := 0.0
	var best_pos := Vector3.ZERO
	var pp := p.global_position + Vector3(0, 0.9, 0)
	if not p.dead and p.head_under:
		var r := p.noise_radius()
		var d := global_position.distance_to(pp)
		# Brushing against its body gives you away whatever you do.
		if d < 1.2 or _touching(pp):
			r = maxf(r, 6.0)
		if r > 0.0 and d < r:
			if not _los(pp):
				r *= 0.65
			if d < r:
				best = 1.0 - d / r
				best_pos = pp
	for e in world.noise_events:
		var t: float = e[2]
		if t <= _last_event_t:
			continue
		var ep: Vector3 = e[0]
		var er: float = e[1]
		var d2 := global_position.distance_to(ep)
		if not _los(ep):
			er *= 0.65
		if d2 < er and 1.0 - d2 / er > best:
			best = 1.0 - d2 / er
			best_pos = ep
	_last_event_t = now
	if best <= 0.0:
		return
	_heard_pos = best_pos
	_heard_t = now
	var close := global_position.distance_to(best_pos) < 9.0
	match state:
		S.ROAM:
			if best > 0.35 or close:
				_hunt()
			else:
				_enter(S.LISTEN)
		S.LISTEN, S.STALK, S.SEARCH:
			if best > 0.25 or close:
				_hunt()
			elif state == S.STALK and _state_t > 1.5:
				_go_to(best_pos)


func _hunt() -> void:
	if state != S.HUNT:
		Sfx.play_at("olm_click", world, global_position, 4.0, 1.25, 40.0)
		if world.coop != null:
			world.coop.creature_event(self, "click", [4.0, 1.25])
	_enter(S.HUNT)
	_go_to(_heard_pos)


func _touching(pp: Vector3) -> bool:
	for i in range(0, PTS, 3):
		if _pts[i].distance_to(pp) < 0.9:
			return true
	return false


func _los(to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position, to, Layers.WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _enter(s: S) -> void:
	state = s
	_state_t = 0.0
	match s:
		S.LUNGE:
			_bite_done = false
		S.SEARCH:
			_path.clear()
		S.ROAM:
			_path.clear()
			_pause = _rng.randf_range(0.5, 2.0)


func _clicks(delta: float, rate: float) -> void:
	_click_t -= delta * rate
	if _click_t <= 0.0:
		_click_t = _rng.randf_range(1.2, 2.4)
		Sfx.play_at("olm_click", world, global_position, -2.0 + rate * 2.0, _rng.randf_range(0.85, 1.15), 35.0)


func _pick_roam() -> void:
	var nodes: Array = _graph[0]
	var edges: Array = _graph[1]
	var here := cave.big_nearest(global_position)
	if here == -1:
		return
	# Everything reachable from here (collapsed passages don't count).
	var seen := {here: true}
	var q: Array = [here]
	while not q.is_empty():
		var c: int = q.pop_back()
		for e in edges[c]:
			if not seen.has(e[0]) and not cave.passages[e[1]]["collapsed"]:
				seen[e[0]] = true
				q.append(e[0])
	var reach: Array = seen.keys()
	# It feels divers in the water (fins, bubbles, the bell's clank) and often prowls towards
	# where they are, roughly. That's what brings it to you.
	var p: Player = null
	var cands: Array = []
	for pl in (world.coop.all_players() if world != null and world.coop != null else [world.player]):
		if not (pl as Player).dead and (pl as Player).head_under:
			cands.append(pl)
	if not cands.is_empty():
		p = cands[_rng.randi() % cands.size()]
	if p != null and not p.dead and p.head_under and _rng.randf() < Balance.OLM_PROWL_CHANCE:
		var aim := p.global_position + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * Balance.OLM_PROWL_SLOP
		var bestg := -1
		var bd := INF
		for g in reach:
			var d0 := (nodes[g] as Vector3).distance_to(aim)
			if d0 < bd and g != here:
				bd = d0
				bestg = g
		if bestg != -1:
			_path = cave.big_path(here, bestg)
			if not _path.is_empty():
				return
	var good: Array = []
	var ok: Array = []
	for g in reach:
		var gp: Vector3 = nodes[g]
		var d := gp.distance_to(global_position)
		if g == here or d < 6.0 or d > 70.0:
			continue
		ok.append(g)
		if _in_half(gp):
			good.append(g)
	var pick: Array = good if not good.is_empty() else ok
	if pick.is_empty() or not cave.big_main(here):
		# Marooned on a scrap of graph: make for the nearest node of the main network directly
		# (the watchdog slips it through if the way is tight).
		var bestm := -1
		var bdm := INF
		for i in nodes.size():
			if cave.big_main(i):
				var dm := (nodes[i] as Vector3).distance_squared_to(global_position)
				if dm < bdm and dm > 1.0:
					bdm = dm
					bestm = i
		_path = [bestm] if bestm != -1 else []
		return
	var goal: int = pick[_rng.randi() % pick.size()]
	_path = cave.big_path(here, goal)
	if _path.is_empty():
		_path = [here]


func _go_to(p: Vector3) -> void:
	var here := cave.big_nearest(global_position)
	var goal := cave.big_nearest(p)
	_path = cave.big_path(here, goal)
	if not _path.is_empty():
		_path.append(p)    # last leg: straight at the sound (if it can)


## Follow _path (node ids, maybe a final Vector3). True when finished.
func _follow(speed: float, delta: float) -> bool:
	while not _path.is_empty():
		var tgt: Vector3 = _graph[0][_path[0]] if _path[0] is int else _path[0]
		if global_position.distance_to(tgt) < 1.2:
			_path.pop_front()
			continue
		if _path[0] is Vector3 and not _direct_ok(tgt):
			_path.pop_front()
			continue
		_on_graph = _path[0] is int
		_steer(tgt, speed, delta)
		_on_graph = false
		return false
	_speed = move_toward(_speed, 0.0, delta * 2.0)
	return true


## Is a straight swim from here to `to` clear for its body?
func _direct_ok(to: Vector3) -> bool:
	var d := global_position.distance_to(to)
	if d > 25.0:
		return false
	var n := int(d / 0.8) + 1
	for i in range(1, n + 1):
		if cave.field(global_position.lerp(to, float(i) / n)) > -Balance.OLM_MIN_PASSAGE * 0.95:
			return false
	return true


## Turn towards a target (with a limited turn rate) and swim forward, sliding off walls.
func _steer(tgt: Vector3, speed: float, delta: float) -> void:
	var to := tgt - global_position
	if to.length() < 0.05:
		return
	var want := to.normalized()
	var turn := 2.4 if speed < 3.0 else 3.4
	_heading = _heading.slerp(want, clampf(turn * delta, 0.0, 1.0)).normalized()
	_speed = move_toward(_speed, speed, delta * (6.0 if state == S.LUNGE else 2.5))
	var old := global_position
	var f0 := cave.field(old)
	global_position += _heading * _speed * delta
	# Too big for tight spots: it won't push into anything narrower than its body (squeezes,
	# rifts, low crawls). It slides along the narrowing instead, or stops at the mouth.
	# (Graph legs are already checked wide enough, so this only applies off the graph.)
	var tight := -Balance.OLM_MIN_PASSAGE * 0.95
	var f1 := cave.field(global_position)
	if not _on_graph and cave.in_tight(global_position) and not cave.in_tight(old):
		# The mouth of a squeeze or rift: it can't go in, however wide this one happens to be.
		global_position = old
		_blocked_t += delta
	elif not _on_graph and f1 > tight and f1 > f0:
		var g := cave.gradient(global_position)
		var step := global_position - old
		global_position = old + (step - g * step.dot(g))
		if cave.field(global_position) > maxf(f0, tight):
			global_position = old
			_blocked_t += delta
	_clamp_to_water()


func _clamp_to_water() -> void:
	var f := cave.field(global_position)
	if f > -0.45:
		var g := cave.gradient(global_position)
		global_position -= g * (f + 0.45)


# ================================================================== body

func _update_body(delta: float) -> void:
	# Trail of head positions.
	if _trail.is_empty() or global_position.distance_to(_trail[0]) > 0.1:
		_trail.push_front(global_position)
		if _trail.size() > int(LENGTH / 0.1) + 6:
			_trail.pop_back()
	_phase += delta * (1.4 + _speed * 1.6)
	# Points along the trail, with a swimming wave travelling down the body.
	var acc := 0.0
	var ti := 0
	var head_dir := _heading
	for i in PTS:
		var want := float(i) * SEG
		while ti < _trail.size() - 2 and acc + (_trail[ti] as Vector3).distance_to(_trail[ti + 1]) < want:
			acc += (_trail[ti] as Vector3).distance_to(_trail[ti + 1])
			ti += 1
		var a: Vector3 = _trail[ti]
		var b: Vector3 = _trail[mini(ti + 1, _trail.size() - 1)]
		var l := a.distance_to(b)
		var p := a.lerp(b, clampf((want - acc) / maxf(l, 0.001), 0.0, 1.0)) if l > 0.001 else a - head_dir * (want - acc)
		var t := float(i) / (PTS - 1)
		var tan := (a - b).normalized() if l > 0.001 else head_dir
		var side := tan.cross(Vector3.UP).normalized()
		var amp := (0.06 + 0.32 * t * t) * clampf(0.35 + _speed * 0.25, 0.35, 1.2)
		p += side * sin(_phase - t * 7.0) * amp
		if i < 3:
			# Head lifts when listening and sweeps from side to side.
			p += Vector3.UP * _head_lift * 0.25 * (1.0 - float(i) / 3.0)
			p += side * _head_sweep * 0.3 * (1.0 - float(i) / 3.0)
		_pts[i] = p
	_mat.set_shader_parameter("pts", _pts)
	# Head frame for the gills, jaw and legs.
	for g in _gills:
		var mi: MeshInstance3D = g[0]
		var sd: float = g[1]
		var gi: int = g[2]
		var f := _frame_at(0.11)
		var base: Vector3 = f[0] + (f[2] as Vector3) * sd * 0.2 + (f[3] as Vector3) * (0.08 - gi * 0.07)
		var out := ((f[2] as Vector3) * sd * 0.8 - (f[1] as Vector3) * 0.6 + (f[3] as Vector3) * (0.35 - gi * 0.3)).normalized()
		out = out.rotated(f[1], sin(_phase * 0.7 + gi) * 0.15 * sd)
		mi.global_transform = Transform3D(Basis.looking_at(-out, f[3]), base)
	for lg in _legs:
		var mi2: MeshInstance3D = lg[0]
		var t2: float = lg[1]
		var sd2: float = lg[2]
		var f2 := _frame_at(t2)
		var base2: Vector3 = f2[0] + (f2[2] as Vector3) * sd2 * 0.24 - (f2[3] as Vector3) * 0.08
		var swing := sin(_phase * 1.2 + t2 * 6.0 + (0.0 if sd2 > 0.0 else PI)) * 0.6 * clampf(_speed, 0.2, 1.0)
		var b2 := Basis.looking_at(-(f2[1] as Vector3), f2[3]) * Basis(Vector3.RIGHT, swing) * Basis(Vector3.FORWARD, sd2 * 0.5)
		mi2.global_transform = Transform3D(b2, base2)
	var fj := _frame_at(0.03)
	_jaw_mi.global_transform = Transform3D(Basis.looking_at(-(fj[1] as Vector3), fj[3]) * Basis(Vector3.RIGHT, -_jaw * 0.6), (fj[0] as Vector3) - (fj[3] as Vector3) * 0.06 + (fj[1] as Vector3) * 0.08)
	if _debug.visible != Dev.ai_debug:
		_debug.visible = Dev.ai_debug
	if Dev.ai_debug:
		_debug.global_position = global_position + Vector3.UP * 1.0
		_debug.text = "OLM %s %.1f" % [S.keys()[state], _state_t]


## [position, forward (towards the head), side, up] at fraction t along the body.
func _frame_at(t: float) -> Array:
	var f := clampf(t, 0.0, 0.999) * (PTS - 1)
	var i := int(f)
	var u := f - i
	var p := _pts[i].lerp(_pts[mini(i + 1, PTS - 1)], u)
	var fwd := (_pts[maxi(i - 1, 0)] - _pts[mini(i + 1, PTS - 1)]).normalized()
	if fwd.length() < 0.5:
		fwd = _heading
	var side := fwd.cross(Vector3.UP).normalized()
	var up := side.cross(fwd).normalized()
	return [p, fwd, side, up]


# ================================================================== hits & hooks

func spear_test(a: Vector3, b: Vector3) -> bool:
	for i in PTS:
		var t := float(i) / (PTS - 1)
		var r := maxf(_profile_w(t), _profile_h(t)) + 0.1
		var c := Geometry3D.get_closest_point_to_segment(_pts[i], a, b)
		if c.distance_to(_pts[i]) < r:
			return true
	return false


func on_speared(_dmg: float, _dir: Vector3) -> void:
	hits += 1
	Sfx.play_at("olm_roar", world, global_position, 4.0, 1.3, 40.0)
	if world.coop != null:
		world.coop.creature_event(self, "roar", [4.0, 1.3])
	if hits >= 3:
		# Had enough: off to the far end of its half for a while.
		var far := 0
		var fd := -1.0
		for i in (_graph[0] as Array).size():
			var gp: Vector3 = _graph[0][i]
			if _in_half(gp) and gp.distance_to(global_position) > fd and gp.distance_to(global_position) < 90.0:
				fd = gp.distance_to(global_position)
				far = i
		_path = cave.big_path(cave.big_nearest(global_position), far)
		_enter(S.FLEE)
		return
	_heard_pos = _nearest_player(global_position).global_position + Vector3(0, 0.9, 0)
	_heard_t = Time.get_ticks_msec() * 0.001
	_enter(S.RECOVER)


func passage_closed(_pi: int) -> void:
	_path.clear()


## Never let it get wedged. If it's trying to move but hasn't got anywhere for a couple of
## seconds, re-plan from the nearest node it can reach; if that keeps failing, slip it back
## onto the graph. If it's been nosing at a gap it can't fit through, it gives up and searches.
func _watchdog(delta: float) -> void:
	var trying := _speed > 0.3 or not _path.is_empty() or state == S.ROAM
	if state == S.LISTEN or state == S.RECOVER or _pause > 0.0 or not trying:
		_stuck_t = 0.0
		_stuck_ref = global_position
		return
	if global_position.distance_to(_stuck_ref) > 0.8:
		_stuck_t = 0.0
		_blocked_t = 0.0
		_stuck_ref = global_position
		return
	_stuck_t += delta
	if _blocked_t > 3.0 and state == S.HUNT:
		# It can't get at you. Let it linger at the gap for a moment, then go hunting elsewhere.
		_blocked_t = 0.0
		_enter(S.SEARCH)
		_path.clear()
		return
	if _stuck_t > 2.5 and _stuck_t - delta <= 2.5:
		_path.clear()
		var n := cave.big_nearest(global_position)
		if n != -1:
			_path = [n]
	elif _stuck_t > 6.0:
		var n2 := cave.big_nearest(global_position)
		if n2 != -1:
			var to: Vector3 = _graph[0][n2]
			global_position = global_position.move_toward(to, delta * 2.0)
			_heading = _heading.slerp((to - global_position).normalized(), delta * 2.0).normalized()
			if global_position.distance_to(to) < 0.5:
				_stuck_t = 0.0
				_path.clear()


## How long has it been stuck (tests, inspector)?
func stuck_time() -> float:
	return _stuck_t


func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead:
		return 0.0
	var d := global_position.distance_to(p.global_position)
	match state:
		S.HUNT, S.LUNGE:
			return 1.0
		S.STALK, S.LISTEN:
			return 0.7
		S.SEARCH, S.RECOVER:
			return 0.55
	return clampf(0.45 * (1.0 - d / 25.0), 0.0, 0.45)


func get_inspect_text() -> String:
	return "Olm %d — %s (%.1fs)\nheard you %.1fs ago at %.0f m   speed %.1f   hits %d" % [index, S.keys()[state], _state_t,
		Time.get_ticks_msec() * 0.001 - _heard_t, global_position.distance_to(_heard_pos), _speed, hits]


func dev_hunt() -> void:
	_grace = 0.0
	_heard_pos = world.player.global_position + Vector3(0, 0.9, 0)
	_heard_t = Time.get_ticks_msec() * 0.001
	_hunt()


func dev_skip_grace() -> void:
	_grace = 0.0


func body_points() -> PackedVector3Array:
	return _pts


# ------------------------------------------------------------------ co-op

func net_spawn_args() -> Array:
	return [side_dir, index]


func net_build(w: World, s: Location, a: Array) -> void:
	var cs := s as CaveSite
	setup(w, cs, cs.cave, a[0], int(a[1]))
	cs.olms.append(self)


func net_state() -> Array:
	return [global_position, _heading, _speed, int(state), _head_lift, _head_sweep, _jaw]


func net_apply(a: Array) -> void:
	_net_pos = a[0]
	_heading = a[1]
	_speed = float(a[2])
	var st := int(a[3]) as S
	if st != state:
		state = st
		_state_t = 0.0
	_head_lift = float(a[4])
	_head_sweep = float(a[5])
	_jaw = float(a[6])
	if not _net_has:
		_net_has = true
		global_position = _net_pos
		_trail.clear()
		for i in int(LENGTH / 0.1) + 4:
			_trail.append(global_position - _heading * 0.1 * i)


func net_event(ev: String, args: Array) -> void:
	match ev:
		"roar":
			Sfx.play_at("olm_roar", world, global_position, float(args[0]), float(args[1]), 45.0)
		"click":
			Sfx.play_at("olm_click", world, global_position, float(args[0]), float(args[1]), 40.0)
		"chomp":
			Sfx.play_at("chomp", world, args[0], 6.0, 0.7)


func _net_puppet(delta: float) -> void:
	_state_t += delta
	if _net_has:
		if global_position.distance_to(_net_pos) > 6.0:
			global_position = _net_pos
		else:
			global_position = global_position.lerp(_net_pos, clampf(delta * 10.0, 0.0, 1.0))
	# Ambient clicking is local (it's just a sound): roughly how the host's olm clicks.
	match state:
		S.LISTEN:
			_clicks(delta, 0.5)
		S.STALK:
			_clicks(delta, 1.2)
		S.HUNT:
			_clicks(delta, 3.0)
		S.SEARCH:
			_clicks(delta, 0.8)
	_update_body(delta)
