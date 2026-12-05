class_name HauntedDiver
extends CharacterBody3D
## A drowned hard-hat diver haunting the liner. Brass Mark V helmet with a skull behind the faceplate,
## inflated canvas suit, lead boots, bony hands, a severed air hose and a spear gun.
##
## Body: a procedural skeleton (hips, chest, neck, two-bone arms solved by IK onto the gun, legs by
## FK), rebuilt every frame. He WALKS the decks in his lead boots (heavy clanks you can hear), and
## SWIMS when he hunts you or has to go up or down a hatch: body tips forward, legs frog-kick, his free
## arm strokes. He stands still in doorways and turns his helmet slowly, looking.
##
## Moves only along the wreck's room graph (never leaves the ship) and wanders his own part of it
## (a territory). Sees you (FOV + line of sight, further if your lamp is on), hears you sprint or brush
## past him. When he spots you he freezes, snaps his head round, his eyes flare and you hear it, then
## he comes for you: aims (portholes and eyes go red, ratchet click) and fires a slow spear he leads
## onto where you're swimming, then charges in to club you while he reloads.
## Counter: break line of sight, change rooms, get out of his part of the ship. 3 spears banish him.

enum S { WANDER, INVESTIGATE, NOTICE, HUNT, AIM, SEARCH, STAGGER, BANISHED }

const SHOULDER := Vector3(0.27, 0.42, 0.02)
const HIP := Vector3(0.12, -0.08, 0.0)
const UPPER_ARM := 0.32
const FOREARM := 0.31
const THIGH := 0.45
const SHIN := 0.44

var world: World
var site: Location
var wreck: Wreck
var state: S = S.WANDER
var hits := 0
var territory := Vector2(-1e9, 1e9)   # local x range he patrols
var index := 0

var _state_t := 0.0
var _path: Array = []
var _goal := -1
var _loaded := true
var _reload_t := 0.0
var _last_seen := Vector3.ZERO
var _seen_t := 99.0
var _sees := false
var _aim_point := Vector3.ZERO
var _grab_cd := 0.0
var _repath_t := 0.0
var _search_left := 0.0
var _pause := 0.0
var _grace := 0.0
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _yaw := 0.0
var _move_dir := Vector3.ZERO
var _prev_pos := Vector3.ZERO
var _vel := Vector3.ZERO

# Animation
var _body: Node3D
var _head: Node3D
var _seg := {}                 # name -> MeshInstance3D
var _gun: MeshInstance3D
var _walk_ph := 0.0
var _swim_ph := 0.0
var _swim_w := 0.0
var _aim_w := 0.0
var _strike_t := 0.0
var _head_yaw := 0.0
var _head_pitch := 0.0
var _scan_target := 0.0
var _scan_t := 0.0
var _twitch := 0.0
var _last_step := 0.0
var _rags: Array = []
var _hose: Array = []
var _glow_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D
var _light: OmniLight3D
var _bubbles: GPUParticles3D
var _breath: AudioStreamPlayer3D
var _debug: Label3D
# co-op
var _tp: Player = null
var _look_body := Vector3.ZERO      # who he's facing / looking at (host: his target; clients: from the host)
var _look_eye := Vector3.ZERO
var _puppet := false
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_has := false


func setup(w: World, s: Location, wr: Wreck, terr: Vector2 = Vector2(-1e9, 1e9), idx := 0) -> void:
	_puppet = Net.is_client()
	world = w
	site = s
	wreck = wr
	territory = terr
	index = idx
	name = "HauntedDiver%d" % idx
	_rng.seed = GameState.rng.randi()
	collision_layer = Layers.CREATURES
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 2.0
	cs.shape = cap
	cs.position = Vector3(0, -0.05, 0)
	add_child(cs)
	_build_model()
	_build_fx()
	_grace = Balance.DIVER_SPAWN_DELAY
	global_position = wreck.node_global(_spawn_node())
	_prev_pos = global_position
	_yaw = _rng.randf() * TAU
	_enter(S.WANDER)
	_breath.play.call_deferred(_rng.randf() * 4.0)


func _in_territory_node(n: int) -> bool:
	var x: float = (wreck.nav_pos[n] as Vector3).x
	return x >= territory.x and x <= territory.y


## Deep in his territory, away from the bell.
func _spawn_node() -> int:
	var bell_p := Vector3(0, -50, 13)
	if world != null and world.bell != null:
		bell_p = world.bell.global_position
	var best := 0
	var bd := -1.0
	for i in wreck.nav_pos.size():
		if wreck.lookout_nodes.has(i) or not _in_territory_node(i) or not wreck.nav_alive(i):
			continue
		var d := wreck.node_global(i).distance_to(bell_p) * 0.3 + _rng.randf() * 30.0 - (wreck.nav_pos[i] as Vector3).y
		if d > bd:
			bd = d
			best = i
	return best


# ================================================================== model

func _vmat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.72
	m.metallic = 0.2
	return m


func _part(parent: Node3D, k: MeshKit, nm: String, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = k.commit()
	mi.material_override = mat
	parent.add_child(mi)
	_seg[nm] = mi
	return mi


func _build_model() -> void:
	var mat := _vmat()
	var brass := Color(0.6, 0.43, 0.18)
	var patina := Color(0.28, 0.44, 0.36)
	var canvas := Color(0.27, 0.23, 0.17)
	var canvas_d := Color(0.19, 0.16, 0.12)
	var leather := Color(0.17, 0.12, 0.08)
	var lead := Color(0.24, 0.25, 0.26)
	var bone := Color(0.74, 0.7, 0.58)
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	# --- torso: inflated canvas, brass corselet, chest + back weights, belt, crotch strap ---
	var k := MeshKit.new()
	k.lathe([Vector2(0.0, -0.2), Vector2(0.2, -0.18), Vector2(0.27, 0.0), Vector2(0.31, 0.22), Vector2(0.3, 0.38), Vector2(0.2, 0.5), Vector2(0.0, 0.52)], 16,
		Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.82)), Vector3.ZERO), canvas)
	for sx in [-1.0, 1.0]:
		k.sphere(0.13, Transform3D(Basis(), Vector3(float(sx) * 0.25, 0.4, 0.0)), canvas_d, 5, 8)    # shoulder bulge
		k.sphere(0.15, Transform3D(Basis().scaled(Vector3(1.0, 0.7, 1.0)), Vector3(float(sx) * 0.12, -0.12, 0.0)), canvas_d, 5, 8)
	k.lathe([Vector2(0.17, 0.56), Vector2(0.36, 0.44), Vector2(0.4, 0.36), Vector2(0.37, 0.32), Vector2(0.17, 0.48)], 18, Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.85)), Vector3.ZERO),
		brass, [brass, brass.lerp(patina, 0.5), brass, brass.lerp(patina, 0.7), brass])
	for i in 10:
		var a := TAU * float(i) / 10.0
		k.sphere(0.022, Transform3D(Basis(), Vector3(cos(a) * 0.37, 0.37, sin(a) * 0.37 * 0.85)), brass.darkened(0.35), 3, 5)
	k.box(Vector3(0.62, 0.1, 0.48), Transform3D(Basis(), Vector3(0, -0.2, 0)), leather)   # belt
	k.box(Vector3(0.08, 0.08, 0.06), Transform3D(Basis(), Vector3(0, -0.2, -0.25)), brass)
	for sx2 in [-1.0, 1.0]:
		# Heart-shaped lead chest weights hung from the corselet.
		k.box(Vector3(0.2, 0.24, 0.07), Transform3D(Basis(Vector3.BACK, float(sx2) * 0.25), Vector3(float(sx2) * 0.1, 0.18, -0.27)), lead)
		k.rod(Vector3(float(sx2) * 0.12, 0.33, -0.28), Vector3(float(sx2) * 0.2, 0.45, -0.22), 0.012, 0.012, leather, 4)
	k.box(Vector3(0.36, 0.3, 0.08), Transform3D(Basis(), Vector3(0, 0.15, 0.27)), lead.darkened(0.1))   # back weight
	k.box(Vector3(0.06, 0.32, 0.04), Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(0, -0.3, -0.18)), leather)   # crotch strap
	# Torn suit, hanging strips.
	for i in 5:
		var a2 := _rng.randf_range(-1.2, 1.2)
		k.box(Vector3(0.05, 0.22, 0.01), Transform3D(Basis(Vector3.UP, a2), Vector3(sin(a2) * 0.3, -0.3, -cos(a2) * 0.26)), canvas_d)
	_part(_body, k, "Torso", mat)
	# --- helmet (on a neck pivot), skull inside, glowing eyes ---
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0, 0.56, 0)
	_body.add_child(_head)
	var hk := MeshKit.new()
	var hc := Vector3(0, 0.22, 0)
	var shell := brass.lerp(patina, 0.18)
	hk.sphere(0.26, Transform3D(Basis().scaled(Vector3(1.0, 1.05, 1.0)), hc), shell, 10, 18)
	hk.torus(0.2, 0.035, Transform3D(Basis(), Vector3(0, 0.0, 0)), brass.darkened(0.2), 18, 6)   # neck ring
	hk.torus(0.255, 0.018, Transform3D(Basis(Vector3.RIGHT, 0.15), hc + Vector3(0, -0.04, 0)), brass.darkened(0.25), 20, 5)
	var ports := [[hc + Vector3(0, 0.0, -0.255), Vector3(90, 0, 0), 0.12], [hc + Vector3(-0.245, 0.02, -0.05), Vector3(0, 0, 90), 0.08],
		[hc + Vector3(0.245, 0.02, -0.05), Vector3(0, 0, 90), 0.08], [hc + Vector3(0, 0.22, -0.13), Vector3(-35, 0, 0), 0.065]]
	for pp in ports:
		var b := Basis.from_euler((pp[1] as Vector3) * (PI / 180.0))
		hk.torus(float(pp[2]), 0.024, Transform3D(b, pp[0]), brass.darkened(0.25), 16, 5)
		for i in 6:
			var a3 := TAU * float(i) / 6.0
			hk.sphere(0.012, Transform3D(Basis(), (pp[0] as Vector3) + b * (Vector3(cos(a3), 0, sin(a3)) * (float(pp[2]) + 0.025))), brass.darkened(0.4), 2, 4)
	for gx in [-0.06, 0.0, 0.06]:
		hk.box(Vector3(0.014, 0.24, 0.014), Transform3D(Basis(), hc + Vector3(float(gx), 0.0, -0.275)), brass.darkened(0.4))
	hk.box(Vector3(0.2, 0.014, 0.014), Transform3D(Basis(), hc + Vector3(0, 0.0, -0.275)), brass.darkened(0.4))
	hk.cylinder(0.05, 0.05, 0.12, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), hc + Vector3(0.27, -0.08, 0.04)), brass, 8)   # exhaust valve
	hk.cylinder(0.04, 0.04, 0.14, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), hc + Vector3(0.0, -0.02, 0.29)), brass, 8)      # air inlet
	hk.cylinder(0.035, 0.035, 0.08, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), hc + Vector3(-0.08, -0.12, -0.25)), brass, 8)  # spit cock
	for i in 9:
		var p := hc + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.3, 1), _rng.randf_range(-0.3, 1)).normalized() * 0.262
		hk.cylinder(0.02, 0.008, 0.02, Transform3D(MeshKit.basis_y((p - hc).normalized()), p), Color(0.7, 0.68, 0.6), 5)   # barnacles
	# Skull behind the faceplate.
	hk.sphere(0.115, Transform3D(Basis().scaled(Vector3(0.9, 1.0, 1.0)), hc + Vector3(0, 0.02, -0.03)), bone, 7, 10)
	hk.box(Vector3(0.11, 0.06, 0.09), Transform3D(Basis(), hc + Vector3(0, -0.09, -0.08)), bone.darkened(0.1))
	for ex in [-0.042, 0.042]:
		hk.sphere(0.032, Transform3D(Basis(), hc + Vector3(float(ex), 0.035, -0.125)), Color(0.02, 0.02, 0.02), 4, 6)
	hk.sphere(0.018, Transform3D(Basis(), hc + Vector3(0, -0.01, -0.135)), Color(0.03, 0.03, 0.03), 3, 5)
	for ti in 6:
		hk.box(Vector3(0.012, 0.02, 0.01), Transform3D(Basis(), hc + Vector3(-0.035 + ti * 0.014, -0.06, -0.128)), Color(0.8, 0.76, 0.62))
	_part(_head, hk, "Helmet", mat)
	var gk := MeshKit.new()
	for pp2 in ports:
		var b2 := Basis.from_euler((pp2[1] as Vector3) * (PI / 180.0))
		gk.cylinder(float(pp2[2]) - 0.008, float(pp2[2]) - 0.008, 0.008, Transform3D(b2, pp2[0]), Color.WHITE, 14)
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mat.albedo_color = Color(0.4, 1.0, 0.5, 0.35)
	_glow_mat.emission_enabled = true
	_glow_mat.emission = Color(0.4, 1.0, 0.5)
	_glow_mat.emission_energy_multiplier = 1.2
	_part(_head, gk, "Glass", _glow_mat)
	var ek := MeshKit.new()
	for ex2 in [-0.042, 0.042]:
		ek.sphere(0.011, Transform3D(Basis(), hc + Vector3(float(ex2), 0.035, -0.142)), Color.WHITE, 3, 5)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_eye_mat.albedo_color = Color(0.6, 1.0, 0.6)
	_part(_head, ek, "Eyes", _eye_mat)
	# --- limbs (each modelled along +Y from its joint; posed every frame) ---
	var ua := MeshKit.new()
	ua.rod(Vector3.ZERO, Vector3(0, UPPER_ARM, 0), 0.105, 0.095, canvas, 8)
	ua.torus(0.095, 0.02, Transform3D(Basis(), Vector3(0, UPPER_ARM * 0.55, 0)), canvas_d, 10, 4)
	var fa := MeshKit.new()
	fa.sphere(0.095, Transform3D(Basis(), Vector3.ZERO), canvas_d, 5, 8)
	fa.rod(Vector3.ZERO, Vector3(0, FOREARM, 0), 0.092, 0.075, canvas, 8)
	fa.torus(0.07, 0.022, Transform3D(Basis(), Vector3(0, FOREARM - 0.02, 0)), brass.darkened(0.2), 10, 4)   # wrist cuff ring
	var hd := MeshKit.new()
	hd.box(Vector3(0.075, 0.09, 0.03), Transform3D(Basis(), Vector3(0, 0.045, 0)), bone)
	for f in 4:
		var fx := -0.03 + f * 0.02
		hd.rod(Vector3(fx, 0.09, 0), Vector3(fx, 0.15, -0.025), 0.007, 0.006, bone, 4)
		hd.rod(Vector3(fx, 0.15, -0.025), Vector3(fx, 0.18, -0.06), 0.006, 0.004, bone.darkened(0.1), 4)
	hd.rod(Vector3(0.04, 0.03, 0), Vector3(0.06, 0.08, -0.04), 0.008, 0.006, bone, 4)
	var th := MeshKit.new()
	th.rod(Vector3.ZERO, Vector3(0, THIGH, 0), 0.14, 0.12, canvas, 8)
	th.torus(0.12, 0.022, Transform3D(Basis(), Vector3(0, THIGH * 0.6, 0)), canvas_d, 10, 4)
	var sh := MeshKit.new()
	sh.sphere(0.12, Transform3D(Basis(), Vector3.ZERO), leather, 5, 8)   # knee pad
	sh.rod(Vector3.ZERO, Vector3(0, SHIN, 0), 0.115, 0.1, canvas, 8)
	for i in 3:
		sh.torus(0.105, 0.012, Transform3D(Basis(), Vector3(0, SHIN * (0.45 + i * 0.18), 0)), leather, 10, 3)
	var bt := MeshKit.new()
	bt.box(Vector3(0.17, 0.14, 0.32), Transform3D(Basis(), Vector3(0, -0.06, -0.06)), lead)
	bt.box(Vector3(0.18, 0.04, 0.36), Transform3D(Basis(), Vector3(0, -0.14, -0.06)), Color(0.32, 0.24, 0.14))
	bt.box(Vector3(0.17, 0.08, 0.06), Transform3D(Basis(), Vector3(0, -0.08, -0.24)), brass)   # toe cap
	bt.box(Vector3(0.19, 0.03, 0.12), Transform3D(Basis(), Vector3(0, 0.02, 0.0)), leather)
	for sd in ["L", "R"]:
		_part(_body, ua, "UpperArm" + sd, mat)
		_part(_body, fa, "Forearm" + sd, mat)
		_part(_body, hd, "Hand" + sd, mat)
		_part(_body, th, "Thigh" + sd, mat)
		_part(_body, sh, "Shin" + sd, mat)
		_part(_body, bt, "Boot" + sd, mat)
	# --- spear gun: wooden stock, rubber bands, spear loaded (modelled along -Z) ---
	var gn := MeshKit.new()
	gn.box(Vector3(0.06, 0.08, 1.0), Transform3D(Basis(), Vector3(0, 0, -0.35)), Color(0.3, 0.2, 0.12))
	gn.box(Vector3(0.05, 0.16, 0.06), Transform3D(Basis(Vector3.RIGHT, -0.3), Vector3(0, -0.1, 0.05)), Color(0.27, 0.18, 0.1))   # grip
	gn.rod(Vector3(0, 0.055, -1.25), Vector3(0, 0.055, -0.25), 0.011, 0.011, Color(0.6, 0.6, 0.62), 5)
	gn.cylinder(0.022, 0.0, 0.09, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.055, -1.3)), Color(0.7, 0.7, 0.72), 6)
	for sx3 in [-1.0, 1.0]:
		gn.rod(Vector3(float(sx3) * 0.04, 0.02, -0.82), Vector3(float(sx3) * 0.015, 0.06, -0.4), 0.012, 0.012, Color(0.1, 0.08, 0.06), 4)
	_gun = _part(_body, gn, "Gun", mat)
	# --- rags of suit and kelp trailing from shoulders and belt ---
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.2, 0.22, 0.14)
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 5:
		var rag := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.06, _rng.randf_range(0.35, 0.7))
		qm.center_offset = Vector3(0, -qm.size.y * 0.5, 0)
		rag.mesh = qm
		rag.material_override = rm
		var a4 := _rng.randf_range(-PI, PI)
		rag.position = Vector3(sin(a4) * 0.28, _rng.randf_range(-0.2, 0.42), cos(a4) * 0.24)
		rag.rotation.y = a4
		_body.add_child(rag)
		_rags.append(rag)
	# --- severed air hose trailing from the back of the helmet ---
	var hm := CylinderMesh.new()
	hm.top_radius = 0.034
	hm.bottom_radius = 0.034
	hm.height = 0.3
	hm.radial_segments = 6
	hm.rings = 1
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.12, 0.1, 0.08)
	hmat.roughness = 0.7
	for i in 9:
		var seg := MeshInstance3D.new()
		seg.mesh = hm
		seg.material_override = hmat
		seg.top_level = true
		add_child(seg)
		_hose.append(seg)


func _build_fx() -> void:
	_light = OmniLight3D.new()
	_light.position = Vector3(0, 0.22, -0.1)
	_light.light_color = Color(0.4, 1.0, 0.5)
	_light.light_energy = 0.9
	_light.omni_range = 4.5
	_light.shadow_enabled = false
	_head.add_child(_light)
	_bubbles = GPUParticles3D.new()
	_bubbles.amount = 30
	_bubbles.lifetime = 2.6
	_bubbles.position = Vector3(0, 0.5, 0.1)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 1.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	_bubbles.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	sm.radial_segments = 6
	sm.rings = 3
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = bm
	_bubbles.draw_pass_1 = sm
	_bubbles.emitting = false
	_bubbles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 8, 4))
	_head.add_child(_bubbles)
	_breath = AudioStreamPlayer3D.new()
	_breath.stream = Sfx.stream("diver_breath")
	_breath.unit_size = 5.0
	_breath.max_distance = 34.0
	_breath.volume_db = 3.0
	_breath.position = Vector3(0, 0.8, 0)
	add_child(_breath)
	_debug = Label3D.new()
	_debug.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_debug.position = Vector3(0, 1.6, 0)
	_debug.font_size = 40
	_debug.pixel_size = 0.005
	_debug.no_depth_test = true
	_debug.visible = false
	add_child(_debug)


# ================================================================== brain

func _physics_process(delta: float) -> void:
	if world == null or world.player == null:
		return
	_t += delta
	_state_t += delta
	_grace = maxf(_grace - delta, 0.0)
	if _puppet:
		_net_puppet(delta)
		return
	_grab_cd = maxf(_grab_cd - delta, 0.0)
	if not _loaded:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_loaded = true
			Sfx.play_at("spear_reload", world, global_position, -2.0, 0.7, 25.0)
	_tp = CreatureNet.pick_target(self, _tp, world, _can_target)
	var p := _tp
	_look_body = p.global_position
	_look_eye = p.camera.global_position if p.is_local else p.global_position + Vector3(0, 1.55, 0)
	_perceive(p, delta)
	match state:
		S.WANDER:
			_do_wander(delta)
		S.INVESTIGATE:
			_do_investigate(delta)
		S.NOTICE:
			_move_dir = Vector3.ZERO
			_face(p.global_position, delta * 8.0)
			if _state_t > Balance.DIVER_NOTICE_TIME:
				_enter(S.HUNT)
		S.HUNT:
			_do_hunt(p, delta)
		S.AIM:
			_do_aim(p, delta)
		S.SEARCH:
			_do_search(delta)
		S.STAGGER:
			_move_dir = Vector3.ZERO
			if _state_t > 1.0:
				_last_seen = p.global_position
				_seen_t = 0.0
				_enter(S.HUNT)
		S.BANISHED:
			_do_banished(p, delta)
	_vel = (global_position - _prev_pos) / maxf(delta, 0.0001)
	_prev_pos = global_position
	_animate(delta)


func _can_target(p: Player) -> bool:
	return p != null and Dev.monsters and not p.dead and not p.in_air_pocket and p.head_under and state != S.BANISHED


func _head_pos() -> Vector3:
	return global_position + Vector3(0, 0.8, 0)


func _perceive(p: Player, delta: float) -> void:
	_sees = false
	if not _can_target(p) or _grace > 0.0:
		_seen_t += delta
		return
	var eye := p.camera.global_position if p.is_local else p.global_position + Vector3(0, 1.55, 0)
	var to := eye - _head_pos()
	var dist := to.length()
	var sight := Balance.DIVER_SIGHT_LAMP if p.lamp_on else Balance.DIVER_SIGHT
	var aware := state == S.HUNT or state == S.AIM or state == S.SEARCH or state == S.NOTICE
	if dist < sight:
		var look := Vector3(-sin(_yaw + _head_yaw), 0, -cos(_yaw + _head_yaw))
		var in_fov := aware or dist < 3.0 or look.dot(to.normalized()) > cos(deg_to_rad(Balance.DIVER_FOV_DEG * 0.5))
		if in_fov and _los(_head_pos(), eye):
			_sees = true
	if _sees:
		_seen_t = 0.0
		_last_seen = p.global_position
		if state == S.WANDER or state == S.INVESTIGATE or state == S.SEARCH:
			_enter(S.NOTICE)
		return
	_seen_t += delta
	# Hearing: sprint-kicking nearby, or swimming right past him.
	if state == S.WANDER or state == S.SEARCH:
		if (p.sprinting and dist < Balance.DIVER_HEAR) or (p.velocity.length() > 1.0 and dist < Balance.DIVER_HEAR_CLOSE):
			_last_seen = p.global_position
			_enter(S.INVESTIGATE)


func _los(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _enter(s: S) -> void:
	var was := state
	state = s
	_state_t = 0.0
	match s:
		S.WANDER:
			_path.clear()
			_pause = _rng.randf_range(1.0, 3.0)
		S.INVESTIGATE:
			_go_near(_last_seen)
		S.NOTICE:
			_path.clear()
			_twitch = 1.0
			if was != S.HUNT and was != S.AIM:
				Sfx.play_at("diver_spot", world, _head_pos(), 6.0, _rng.randf_range(0.9, 1.05), 45.0)
		S.SEARCH:
			_search_left = Balance.DIVER_SEARCH_TIME
			_go_near(_last_seen)
		S.AIM:
			_aim_point = _lead_point(_tp if _tp != null else world.player)
			Sfx.play_at("diver_aim", world, _head_pos(), 3.0, 1.0, 32.0)
		S.STAGGER:
			_path.clear()


func _do_wander(delta: float) -> void:
	if _pause > 0.0:
		_pause -= delta
		_move_dir = Vector3.ZERO
		return
	if _path.is_empty():
		var here := wreck.nearest_node(global_position)
		for tries in 12:
			var g := _rng.randi() % wreck.nav_pos.size()
			if g == here or wreck.lookout_nodes.has(g) or not _in_territory_node(g) or not wreck.nav_alive(g):
				continue
			if (wreck.nav_pos[g] as Vector3).distance_to(wreck.nav_pos[here]) > 45.0:
				continue
			_path = wreck.find_path(here, g)
			if not _path.is_empty():
				break
	if _follow(Balance.DIVER_WANDER_SPEED, delta):
		_pause = _rng.randf_range(3.0, 7.0)   # stands there, looking


func _do_investigate(delta: float) -> void:
	if _follow(Balance.DIVER_WANDER_SPEED * 1.7, delta) or _state_t > 15.0:
		_enter(S.SEARCH)


func _do_hunt(p: Player, delta: float) -> void:
	var dist := global_position.distance_to(p.global_position)
	if dist < Balance.DIVER_GRAB_RANGE and _grab_cd <= 0.0 and _sees:
		_grab_cd = 1.6
		_strike_t = 0.4
		Sfx.play_at("diver_strike", world, p.global_position, 4.0, _rng.randf_range(0.85, 1.0))
		if world.coop != null:
			world.coop.creature_event(self, "strike", [p.global_position])
		p.take_hit(Balance.DIVER_GRAB_DAMAGE, "Clubbed by the drowned diver", global_position)
	if _sees:
		if _loaded and dist < Balance.DIVER_SHOOT_RANGE and dist > 2.2 and _state_t > 0.35:
			_enter(S.AIM)
			return
		# Close in. Reloading? Charge in to club you.
		var speed := Balance.DIVER_HUNT_SPEED if _loaded else Balance.DIVER_CHARGE_SPEED
		var my_room := wreck.room_at(global_position)
		var your_room := wreck.room_at(p.global_position)
		if my_room != -1 and my_room == your_room and dist > 1.2:
			_steer_in_room(p.global_position, speed, my_room, delta)
			_path.clear()
		elif your_room == -1:
			_go_lookout(p, delta)
			_follow(speed, delta)
		else:
			_repath_t -= delta
			if _path.is_empty() or _repath_t <= 0.0:
				_repath_t = 0.6
				_go_near(p.global_position)
			_follow(speed, delta)
		return
	if _seen_t > 1.4:
		_enter(S.SEARCH)
		return
	_follow(Balance.DIVER_HUNT_SPEED, delta)


## Where to shoot: your head, plus part of where you're swimming to by the time the spear gets there.
func _lead_point(p: Player) -> Vector3:
	var eye := (p.camera.global_position if p.is_local else p.global_position + Vector3(0, 1.55, 0)) - Vector3(0, 0.25, 0)
	var tof := eye.distance_to(_head_pos()) / Balance.DIVER_SPEAR_SPEED
	return eye + p.velocity * tof * Balance.DIVER_LEAD


func _do_aim(p: Player, delta: float) -> void:
	_move_dir = Vector3.ZERO
	var lock := _state_t > Balance.DIVER_AIM_TIME - 0.25
	if not lock and _sees:
		_aim_point = _lead_point(p)
	if not _sees and not lock and _seen_t > 0.3:
		_enter(S.HUNT)    # you broke line of sight: he holds his shot
		return
	_face(_aim_point, delta * 4.0)
	if _state_t >= Balance.DIVER_AIM_TIME:
		_fire()
		_enter(S.HUNT)


func _fire() -> void:
	var muzzle := _gun.global_transform * Vector3(0, 0.055, -1.3)
	var dir := (_aim_point - muzzle).normalized()
	var sp := DiverSpear.new()
	world.add_child(sp)
	sp.launch(world, self, muzzle, dir)
	Sfx.play_at("diver_fire", world, muzzle, 4.0, 0.8, 38.0)
	if world.coop != null:
		world.coop.creature_event(self, "fire", [muzzle, dir])
	_loaded = false
	_reload_t = Balance.DIVER_RELOAD
	_twitch = 0.6


func _do_search(delta: float) -> void:
	_search_left -= delta
	if _search_left <= 0.0:
		_enter(S.WANDER)
		return
	if _follow(Balance.DIVER_WANDER_SPEED * 1.5, delta):
		var here := wreck.nearest_node(global_position)
		var nbs: Array = wreck.nav_edges[here]
		if not nbs.is_empty():
			_path = wreck.find_path(here, int(nbs[_rng.randi() % nbs.size()]))
		_pause = 0.0


func _do_banished(p: Player, _delta: float) -> void:
	_move_dir = Vector3.ZERO
	if _state_t > Balance.DIVER_BANISH_TIME:
		var best := 0
		var bd := -1.0
		for i in wreck.nav_pos.size():
			if wreck.lookout_nodes.has(i) or not _in_territory_node(i) or not wreck.nav_alive(i):
				continue
			var d := wreck.node_global(i).distance_to(p.global_position) + _rng.randf() * 6.0
			if d > bd:
				bd = d
				best = i
		global_position = wreck.node_global(best)
		_prev_pos = global_position
		hits = 0
		visible = true
		collision_layer = Layers.CREATURES
		_breath.play()
		_enter(S.WANDER)


func _go_near(target: Vector3) -> void:
	var here := wreck.nearest_node(global_position)
	var goal := wreck.nearest_node(target)
	_goal = goal
	_path = wreck.find_path(here, goal)


func _go_lookout(p: Player, delta: float) -> void:
	_repath_t -= delta
	if wreck.lookout_nodes.has(_goal) and _repath_t > 0.0:
		return
	_repath_t = 2.0
	var best := -1
	var bd := INF
	for n in wreck.lookout_nodes:
		var d := wreck.node_global(n).distance_to(p.global_position)
		if d < bd and d < Balance.DIVER_SHOOT_RANGE + 4.0:
			bd = d
			best = n
	if best == -1:
		return
	_goal = best
	_path = wreck.find_path(wreck.nearest_node(global_position), best)


## Move along _path. Returns true when the path is finished.
func _follow(speed: float, delta: float) -> bool:
	if _path.is_empty():
		_move_dir = Vector3.ZERO
		return true
	var target := wreck.node_global(int(_path[0]))
	var d := target - global_position
	var step := speed * delta
	if d.length() <= step + 0.05:
		global_position = target
		_path.pop_front()
		return _path.is_empty()
	_move_dir = d.normalized()
	global_position += _move_dir * step
	return false


func _steer_in_room(target: Vector3, speed: float, room: int, delta: float) -> void:
	var lp := wreck.to_local(global_position)
	var lt := wreck.to_local(target)
	var d := lt - lp
	if d.length() < 0.05:
		return
	var np := lp + d.normalized() * speed * delta
	var box: AABB = (wreck.rooms[room]["box"] as AABB).grow(-0.45)
	np = np.clamp(box.position, box.end)
	if not wreck.segment_clear(lp, np, room):
		return
	_move_dir = (wreck.to_global(np) - global_position)
	if _move_dir.length() > 0.0001:
		_move_dir = _move_dir.normalized()
	global_position = wreck.to_global(np)


func _face(target: Vector3, rate: float) -> void:
	var d := target - global_position
	if Vector2(d.x, d.z).length() < 0.05:
		return
	_yaw = lerp_angle(_yaw, atan2(-d.x, -d.z), clampf(rate, 0.0, 1.0))


# ================================================================== hits

func on_speared(_dmg: float, dir: Vector3) -> void:
	if state == S.BANISHED:
		return
	hits += 1
	Sfx.play_at("shark_hurt", world, global_position, 0.0, 0.55)
	if world.coop != null:
		world.coop.creature_event(self, "hurt", [])
	_bubbles.restart()
	_twitch = 1.0
	if hits >= Balance.DIVER_HITS_TO_BANISH:
		_banish()
		return
	var room := wreck.room_at(global_position)
	if room != -1:
		var lp := wreck.to_local(global_position + dir * 0.8)
		var box: AABB = (wreck.rooms[room]["box"] as AABB).grow(-0.45)
		global_position = wreck.to_global(lp.clamp(box.position, box.end))
	_enter(S.STAGGER)


func _banish() -> void:
	Sfx.play_at("diver_banish", world, _head_pos(), 4.0, 1.0, 40.0)
	if world.coop != null and Net.is_host():
		world.coop.creature_event(self, "banish", [])
		world.coop.announce("A diver comes apart in a cloud of silt and bubbles...", 3.0)
	elif Net.is_host():
		GameState.toast("The diver comes apart in a cloud of silt and bubbles...", 3.0)
	_breath.stop()
	collision_layer = 0
	for c in get_children():
		if c is Spear:
			(c as Spear).reparent(world)
			(c as Spear).state = Spear.S.SINKING
	for c2 in _body.get_children():
		if c2 is Spear:
			(c2 as Spear).reparent(world)
			(c2 as Spear).state = Spear.S.SINKING
	var burst := _bubbles.duplicate() as GPUParticles3D
	world.add_child(burst)
	burst.global_position = _head_pos()
	burst.amount = 90
	burst.one_shot = true
	burst.emitting = true
	get_tree().create_timer(4.0).timeout.connect(burst.queue_free)
	visible = false
	_enter(S.BANISHED)


# ================================================================== animation

## Solve a two-bone limb: shoulder s, target t, bone lengths a, b, elbow bending towards `pole`.
static func _ik(s: Vector3, t: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var d := t - s
	var dist := clampf(d.length(), 0.05, (a + b) * 0.995)
	var dir := d.normalized()
	var along := (a * a - b * b + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(a * a - along * along, 0.0))
	var pv := pole - s
	pv -= dir * pv.dot(dir)
	if pv.length() < 0.001:
		pv = Vector3.DOWN
	return s + dir * along + pv.normalized() * h


func _place(nm: String, from: Vector3, to: Vector3) -> void:
	var mi: MeshInstance3D = _seg[nm]
	var d := to - from
	if d.length() < 0.0001:
		return
	mi.transform = Transform3D(MeshKit.basis_y(d.normalized()), from)


func _animate(delta: float) -> void:
	var speed := _vel.length()
	var hsp := Vector2(_vel.x, _vel.z).length()
	var vert := absf(_vel.y) / maxf(speed, 0.001)
	# Yaw: face where he's going, or you when he's after you.
	if state != S.AIM and state != S.NOTICE and not _puppet:
		if (state == S.HUNT or state == S.STAGGER) and _sees:
			_face(_look_body, delta * 4.0)
		elif _move_dir.length() > 0.1 and Vector2(_move_dir.x, _move_dir.z).length() > 0.2:
			_face(global_position + _move_dir, delta * 3.0)
	rotation = Vector3(0, _yaw, 0)
	# Walk or swim?
	var swim_target := 0.0
	if speed > 0.2 and (vert > 0.45 or speed > Balance.DIVER_WANDER_SPEED * 1.8):
		swim_target = 1.0
	if state == S.AIM or state == S.NOTICE:
		swim_target = 0.0
	_swim_w = move_toward(_swim_w, swim_target, delta * 2.2)
	_aim_w = move_toward(_aim_w, 1.0 if state == S.AIM else 0.0, delta * (6.0 if state == S.AIM else 3.0))
	_strike_t = maxf(_strike_t - delta, 0.0)
	_twitch = maxf(_twitch - delta * 2.5, 0.0)
	var walk_amt := clampf(speed / Balance.DIVER_WANDER_SPEED, 0.0, 1.0) * (1.0 - _swim_w)
	_walk_ph += delta * speed * 3.4
	_swim_ph += delta * (2.2 + speed * 1.1)
	# Body attitude: upright when walking/aiming, tipped head-first when swimming horizontally.
	var swim_pitch := -1.25 * clampf(hsp / maxf(speed, 0.001), 0.0, 1.0)
	if _vel.y < -0.3:
		swim_pitch *= 0.35   # sinks feet first
	var pitch := lerpf(-0.06 - walk_amt * 0.12, swim_pitch, _swim_w)
	pitch = lerpf(pitch, -0.04, _aim_w)
	var bob := absf(sin(_walk_ph)) * 0.05 * walk_amt + sin(_swim_ph) * 0.04 * _swim_w + sin(_t * 0.9) * 0.03
	var tw := sin(_t * 47.0) * 0.12 * _twitch
	_body.transform = Transform3D(Basis.from_euler(Vector3(pitch + tw * 0.4, 0, sin(_t * 0.55) * 0.04 + sin(_walk_ph * 0.5) * 0.05 * walk_amt + tw)), Vector3(0, bob, 0))
	# Head: locked on you when he knows where you are; slow searching sweeps otherwise.
	var want_yaw := 0.0
	var want_pitch := -0.1
	var looking_at_you := (state in [S.NOTICE, S.HUNT, S.AIM, S.STAGGER]) and _sees
	if looking_at_you:
		var lp := _body.global_transform.affine_inverse() * _look_eye
		var lh := lp - _head.position
		want_yaw = clampf(atan2(-lh.x, -lh.z), -1.2, 1.2)
		want_pitch = clampf(atan2(lh.y, Vector2(lh.x, lh.z).length()), -0.8, 0.8)
	else:
		_scan_t -= delta
		if _scan_t <= 0.0:
			_scan_t = _rng.randf_range(1.5, 4.0)
			_scan_target = _rng.randf_range(-1.0, 1.0) if state != S.WANDER or _pause > 0.0 else _rng.randf_range(-0.4, 0.4)
		want_yaw = _scan_target
		want_pitch = -0.15 - pitch * 0.9 * _swim_w     # keeps looking ahead while swimming
	var hr := delta * (14.0 if state == S.NOTICE else 3.0)
	_head_yaw = lerpf(_head_yaw, want_yaw, minf(hr, 1.0))
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(hr, 1.0))
	_head.rotation = Vector3(_head_pitch, _head_yaw, tw * 2.0)
	# --- gun: carried low, raised beside the helmet while swimming, shouldered to aim ---
	var carry_p := Vector3(0.17, 0.02, -0.34)
	var carry_d := Vector3(0.04, -0.5, -1.0).normalized()
	var swim_p := Vector3(0.22, 0.38, -0.22)
	var swim_d := Vector3(0.03, 0.9, -0.45).normalized()
	var aim_p := Vector3(0.1, 0.44, -0.42)
	var aim_d := carry_d
	if _aim_w > 0.0:
		var ap := _body.global_transform.affine_inverse() * _aim_point
		aim_d = (ap - aim_p).normalized()
	var gp := carry_p.lerp(swim_p, _swim_w).lerp(aim_p, _aim_w)
	var gd := carry_d.lerp(swim_d, _swim_w).lerp(aim_d, _aim_w).normalized()
	var strike := sin(clampf(_strike_t / 0.4, 0.0, 1.0) * PI)
	gp += Vector3(0, 0.1, -0.35) * strike
	gd = gd.lerp(Vector3(0, 0.6, -1).normalized(), strike * 0.7).normalized()
	var gb := Basis.looking_at(gd, Vector3.UP if absf(gd.y) < 0.95 else Vector3.BACK)
	_gun.transform = Transform3D(gb, gp)
	# --- arms (IK onto the gun; the free hand strokes while swimming) ---
	var grip := gp + gb * Vector3(0, -0.1, 0.06)
	var fore := gp + gb * Vector3(0, -0.04, -0.42)
	var stroke := Vector3(-0.3 - 0.18 * (0.5 + 0.5 * sin(_swim_ph)), SHOULDER.y + 0.25 * cos(_swim_ph), -0.25 - 0.3 * sin(_swim_ph))
	var l_target := fore.lerp(stroke, _swim_w * (1.0 - _aim_w))
	for sd in [-1.0, 1.0]:
		var s := Vector3(SHOULDER.x * sd, SHOULDER.y, SHOULDER.z)
		var t: Vector3 = grip if sd > 0.0 else l_target
		var pole := s + Vector3(sd * 0.5, -0.55, 0.3)
		var e := _ik(s, t, UPPER_ARM, FOREARM, pole)
		var w := e + (t - e).normalized() * FOREARM
		var nm := "R" if sd > 0.0 else "L"
		_place("UpperArm" + nm, s, e)
		_place("Forearm" + nm, e, w)
		var hd: MeshInstance3D = _seg["Hand" + nm]
		hd.transform = Transform3D(MeshKit.basis_y((w - e).normalized()), w)
	# --- legs (FK): plodding walk, frog kick when swimming, a slow dangle when still ---
	for sd2 in [-1.0, 1.0]:
		var ph := _walk_ph + (0.0 if sd2 > 0.0 else PI)
		var w_hip := sin(ph) * 0.45
		var w_knee := maxf(0.0, sin(ph + 1.3)) * 0.75 + 0.08
		var kick := 0.5 + 0.5 * sin(_swim_ph)
		var s_hip := 0.2 + 0.55 * kick
		var s_knee := 0.25 + 1.25 * kick
		var i_hip := 0.05 + 0.05 * sin(_t * 0.8 + sd2)
		var i_knee := 0.12 + 0.05 * sin(_t * 0.7 + sd2)
		var hip := lerpf(lerpf(i_hip, w_hip, walk_amt), s_hip, _swim_w)
		var knee := lerpf(lerpf(i_knee, w_knee, walk_amt), s_knee, _swim_w)
		var spread := 0.0 + 0.2 * kick * _swim_w
		var h := Vector3(HIP.x * sd2, HIP.y, HIP.z)
		var td := Vector3(sd2 * spread, -cos(hip), -sin(hip)).normalized()
		var k := h + td * THIGH
		var sdir := Vector3(sd2 * spread * 0.5, -cos(hip - knee), -sin(hip - knee)).normalized()
		var ank := k + sdir * SHIN
		var nm2 := "R" if sd2 > 0.0 else "L"
		_place("Thigh" + nm2, h, k)
		_place("Shin" + nm2, k, ank)
		var boot: MeshInstance3D = _seg["Boot" + nm2]
		boot.transform = Transform3D(Basis(Vector3.RIGHT, (hip - knee) * 0.5 + 0.6 * _swim_w * kick), ank)
		# Footfall: a heavy clank when a boot comes down.
		if sd2 > 0.0 and walk_amt > 0.4 and _swim_w < 0.3:
			var phase := fposmod(_walk_ph, PI)
			if phase < _last_step:
				Sfx.play_at("boot_clank", world, global_position + Vector3(0, -1.0, 0), 0.0, _rng.randf_range(0.85, 1.1), 28.0)
			_last_step = phase
	for i in _rags.size():
		var rg: MeshInstance3D = _rags[i]
		rg.rotation.x = 0.3 * sin(_t * 1.3 + i) + _swim_w * 0.9 + speed * 0.15
		rg.rotation.z = 0.25 * sin(_t * 0.9 + i * 2.0)
	# --- glow: green searching, red aiming/hunting, flicker while reloading ---
	var col := Color(0.4, 1.0, 0.5)
	var energy := 1.2
	if state == S.AIM or state == S.NOTICE:
		col = Color(1.0, 0.12, 0.08)
		energy = 2.2 + sin(_t * 30.0) * 0.6
	elif state == S.HUNT:
		col = Color(1.0, 0.45, 0.15)
	if not _loaded:
		energy *= 0.5 + (0.6 if fmod(_t * 7.0, 1.0) < 0.5 else 0.0)
	_glow_mat.emission = col
	_glow_mat.albedo_color = Color(col.r, col.g, col.b, 0.35)
	_glow_mat.emission_energy_multiplier = energy
	_eye_mat.albedo_color = col.lightened(0.3)
	_light.light_color = col
	_light.light_energy = 0.9 if state != S.AIM else 1.8
	_breath.pitch_scale = 1.35 if state in [S.HUNT, S.AIM, S.NOTICE] else 1.0
	if _breath.playing:
		var bp := fmod(_breath.get_playback_position(), 4.2)
		_bubbles.emitting = bp > 1.7 and bp < 3.6
	else:
		_bubbles.emitting = false
	_update_hose()
	if _debug.visible != Dev.ai_debug:
		_debug.visible = Dev.ai_debug
	if Dev.ai_debug:
		_debug.text = "%s %.1f\nloaded %s sees %s hits %d" % [S.keys()[state], _state_t, _loaded, _sees, hits]


func _update_hose() -> void:
	var start := _head.global_transform * Vector3(0, 0.2, 0.36)
	var back := _body.global_transform.basis.z
	var prev := start
	for i in _hose.size():
		var seg: MeshInstance3D = _hose[i]
		var f := float(i + 1)
		var p := start + back * f * 0.26 + Vector3(sin(_t * 1.3 + f * 0.7) * 0.05 * f, -0.05 * f * f * 0.25 + sin(_t + f) * 0.04, cos(_t * 1.1 + f) * 0.04 * f)
		var mid := (prev + p) * 0.5
		var dir := p - prev
		if dir.length() > 0.001:
			seg.global_transform = Transform3D(MeshKit.basis_y(dir.normalized()).scaled(Vector3(1, dir.length() / 0.3, 1)), mid)
		seg.visible = visible
		prev = p


# ================================================================== audio / dev hooks

func threat_to(p: Player) -> float:
	if not Dev.monsters or p.dead or state == S.BANISHED:
		return 0.0
	var dist := global_position.distance_to(p.global_position)
	match state:
		S.AIM, S.NOTICE:
			return 1.0
		S.HUNT:
			return 0.9
		S.SEARCH, S.INVESTIGATE:
			return 0.5
	return clampf(0.4 * (1.0 - dist / 20.0), 0.0, 0.4)


func get_inspect_text() -> String:
	var room := wreck.room_at(global_position)
	return "Haunted diver %d — %s (%.1fs)\nroom %s   sees you %s   loaded %s (reload %.1fs)\nhits %d/%d   grace %.0fs   swim %.1f" % [
		index, S.keys()[state], _state_t, wreck.rooms[room]["name"] if room != -1 else "?", _sees, _loaded, maxf(_reload_t, 0.0),
		hits, Balance.DIVER_HITS_TO_BANISH, _grace, _swim_w]


func dev_force_hunt() -> void:
	_grace = 0.0
	_seen_t = 0.0
	_last_seen = world.player.global_position
	_enter(S.HUNT)


func dev_skip_grace() -> void:
	_grace = 0.0


func is_aiming() -> bool:
	return state == S.AIM


func is_loaded() -> bool:
	return _loaded


func is_swimming() -> bool:
	return _swim_w > 0.5


# ------------------------------------------------------------------ co-op

func net_spawn_args() -> Array:
	return [territory, index]


func net_build(w: World, s: Location, a: Array) -> void:
	setup(w, s, (s as WreckSite).wreck, a[0], int(a[1]))
	if s is WreckSite:
		(s as WreckSite).divers.append(self)


func net_state() -> Array:
	return [global_position, _yaw, int(state), _sees, _loaded, _aim_point, _look_body, _look_eye, _move_dir]


func net_apply(a: Array) -> void:
	_net_pos = a[0]
	_net_yaw = float(a[1])
	var st := int(a[2]) as S
	if st != state:
		var was := state
		state = st
		_state_t = 0.0
		if st == S.NOTICE and was != S.HUNT and was != S.AIM:
			_twitch = 1.0
			Sfx.play_at("diver_spot", world, _head_pos(), 6.0, _rng.randf_range(0.9, 1.05), 45.0)
		elif st == S.AIM:
			Sfx.play_at("diver_aim", world, _head_pos(), 3.0, 1.0, 32.0)
	_sees = bool(a[3])
	var loaded := bool(a[4])
	if loaded and not _loaded:
		Sfx.play_at("spear_reload", world, global_position, -2.0, 0.7, 25.0)
	_loaded = loaded
	_aim_point = a[5]
	_look_body = a[6]
	_look_eye = a[7]
	_move_dir = a[8]
	if not _net_has:
		_net_has = true
		global_position = _net_pos
		_prev_pos = _net_pos
		_yaw = _net_yaw


func net_event(ev: String, args: Array) -> void:
	match ev:
		"fire":
			var sp := DiverSpear.new()
			sp.cosmetic = true
			world.add_child(sp)
			sp.launch(world, self, args[0], args[1])
			Sfx.play_at("diver_fire", world, args[0], 4.0, 0.8, 38.0)
			_twitch = 0.6
		"hurt":
			Sfx.play_at("shark_hurt", world, global_position, 0.0, 0.55)
			_bubbles.restart()
			_twitch = 1.0
		"strike":
			_strike_t = 0.4
			Sfx.play_at("diver_strike", world, args[0], 4.0, _rng.randf_range(0.85, 1.0))
		"banish":
			_banish()


func _net_puppet(delta: float) -> void:
	if _net_has:
		var before := global_position
		if before.distance_to(_net_pos) > 6.0:
			global_position = _net_pos
		else:
			global_position = before.lerp(_net_pos, clampf(delta * 10.0, 0.0, 1.0))
		_yaw = lerp_angle(_yaw, _net_yaw, clampf(delta * 10.0, 0.0, 1.0))
	_vel = _vel.lerp((global_position - _prev_pos) / maxf(delta, 0.0001), clampf(delta * 8.0, 0.0, 1.0))
	_prev_pos = global_position
	_twitch = maxf(_twitch, 0.0)
	if visible:
		_animate(delta)
