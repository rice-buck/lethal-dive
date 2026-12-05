class_name Delivery
extends Node3D
## Drone deliveries for terminal orders. Orders made while the drone is out go on the next trip.
##   WAIT     — order placed, drone getting ready (DRONE_LAUNCH_DELAY)
##   INBOUND  — flying in from the horizon to above the pad
##   LANDING  — lowers the supply crate onto the pad and lets go
##   OUTBOUND — flies away; then the next trip starts if more is queued
## The crate stays on the pad until you open it (E); the items pop out onto the deck.
## Works anywhere the boat is (the boat never moves in world space), even while you're diving.

enum S { IDLE, WAIT, INBOUND, LANDING, OUTBOUND }

var world: World
var state: S = S.IDLE
var queue: Array = []          # item ids waiting for the next trip
var _cargo: Array = []         # item ids on the drone right now
var _t := 0.0
var _drone: Node3D
var _rotors: Array = []
var _hanging: Node3D
var _buzz: AudioStreamPlayer3D
var _from := Vector3.ZERO
var _to := Vector3.ZERO


func setup(w: World) -> void:
	world = w
	name = "Delivery"
	_build_drone()


## Pay first (the terminal does that), then call this with the crate's contents.
func order(ids: Array) -> void:
	queue.append_array(ids)
	if state == S.IDLE:
		_enter(S.WAIT)


## Seconds until the next crate lands (-1 = nothing coming).
func eta() -> float:
	var fast := 0.25 if Dev.fast_bell else 1.0
	match state:
		S.WAIT:
			return maxf(Balance.DRONE_LAUNCH_DELAY * fast - _t, 0.0) + Balance.DRONE_FLIGHT_TIME * fast + 3.0
		S.INBOUND:
			return maxf(Balance.DRONE_FLIGHT_TIME * fast - _t, 0.0) + 3.0
		S.LANDING:
			return maxf(3.0 - _t, 0.0)
	if not queue.is_empty():
		return 99.0
	return -1.0


func status_text() -> String:
	match state:
		S.WAIT:
			return "PREPARING  ETA %s" % Balance.fmt_time(eta())
		S.INBOUND:
			return "EN ROUTE   ETA %s" % Balance.fmt_time(eta())
		S.LANDING:
			return "LANDING"
		S.OUTBOUND:
			return "RETURNING" + ("  +1 QUEUED" if not queue.is_empty() else "")
	return "IDLE"


## Short form for the CRT screens.
func short_status() -> String:
	match state:
		S.WAIT, S.INBOUND:
			return "ETA " + Balance.fmt_time(eta())
		S.LANDING:
			return "LANDING"
		S.OUTBOUND:
			return "RETURNING"
	return "-"


## Co-op: the drone as the host sees it.
func net_state() -> Array:
	return [int(state), _t, _cargo.duplicate(), queue.duplicate()]


func net_apply(a: Array) -> void:
	var s := int(a[0]) as S
	if s != state:
		_enter(s)
	_t = float(a[1])
	_cargo = (a[2] as Array).duplicate()
	queue = (a[3] as Array).duplicate()


func _pad() -> Vector3:
	return world.boat.pad_position()


func _enter(s: S) -> void:
	state = s
	_t = 0.0
	if world != null and world.coop != null and Net.is_host():
		world.coop.drone_state(int(s), 0.0, [] if s != S.INBOUND else queue.duplicate(), queue if s != S.INBOUND else [])
	var pad := _pad()
	match s:
		S.WAIT:
			pass
		S.INBOUND:
			_cargo = queue.duplicate()
			queue.clear()
			_from = pad + Vector3(-90.0, 38.0, -140.0)
			_to = pad + Vector3(0, 7.0, 0)
			_drone.global_position = _from
			_drone.visible = true
			_hanging.visible = true
			_buzz.play()
		S.LANDING:
			pass
		S.OUTBOUND:
			_hanging.visible = false
			_from = _drone.global_position
			_to = pad + Vector3(110.0, 45.0, -130.0)
		S.IDLE:
			_drone.visible = false
			_buzz.stop()


func _process(delta: float) -> void:
	if world == null:
		return
	_t += delta
	var fast := 0.25 if Dev.fast_bell else 1.0
	for r in _rotors:
		(r as Node3D).rotate_y(delta * 60.0)
	var pad := _pad()
	match state:
		S.WAIT:
			if _t >= Balance.DRONE_LAUNCH_DELAY * fast and Net.is_host():
				_enter(S.INBOUND)
		S.INBOUND:
			var k := clampf(_t / (Balance.DRONE_FLIGHT_TIME * fast), 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 2.2)
			var p := _from.lerp(_to, e) + Vector3(0, sin(_t * 2.0) * 0.3, 0)
			_face(p - _drone.global_position, delta)
			_drone.global_position = p
			if k >= 1.0 and Net.is_host():
				_enter(S.LANDING)
		S.LANDING:
			var k2 := clampf(_t / 2.2, 0.0, 1.0)
			var y := lerpf(7.0, 2.4, k2 * k2 * (3.0 - 2.0 * k2))
			_drone.global_position = pad + Vector3(sin(_t * 3.0) * 0.05, y, 0)
			_drone.rotation.x = lerpf(_drone.rotation.x, 0.0, clampf(delta * 3.0, 0.0, 1.0))
			if _t >= 2.6 and Net.is_host():
				_drop_crate()
				_enter(S.OUTBOUND)
		S.OUTBOUND:
			var k3 := clampf(_t / (10.0 * fast), 0.0, 1.0)
			var p3 := _from.lerp(_to, k3 * k3)
			_face(p3 - _drone.global_position, delta)
			_drone.global_position = p3
			if k3 >= 1.0 and Net.is_host():
				if queue.is_empty():
					_enter(S.IDLE)
				else:
					_enter(S.WAIT)


func _face(move: Vector3, delta: float) -> void:
	var flat := Vector3(move.x, 0, move.z)
	if flat.length() < 0.001:
		return
	var want := atan2(-flat.x, -flat.z)
	_drone.rotation.y = lerp_angle(_drone.rotation.y, want, clampf(delta * 3.0, 0.0, 1.0))
	_drone.rotation.x = lerpf(_drone.rotation.x, -0.18, clampf(delta * 2.0, 0.0, 1.0))   # nose down while flying


func _drop_crate() -> void:
	var crate := SupplyCrate.new()
	world.boat.add_child(crate)
	crate.setup(world, _cargo.duplicate())
	crate.global_position = _drone.global_position - Vector3(0, 0.9, 0)
	crate.target = _pad() + Vector3(0, 0.3, 0)
	world.coop.crate_new(crate)
	crate.drop_to(crate.target)
	_cargo.clear()
	Sfx.play_at("drop", world, crate.global_position, 0.0, 0.7)


# ------------------------------------------------------------------ model

func _build_drone() -> void:
	_drone = Node3D.new()
	_drone.name = "Drone"
	_drone.top_level = true
	add_child(_drone)
	var k := MeshKit.new()
	var body := Color(0.92, 0.92, 0.9)
	var accent := Color(0.95, 0.72, 0.08)
	k.box(Vector3(0.7, 0.18, 0.9), Transform3D.IDENTITY, body)
	k.box(Vector3(0.5, 0.12, 0.5), Transform3D(Basis(), Vector3(0, 0.14, 0.05)), body.darkened(0.08))
	k.box(Vector3(0.72, 0.04, 0.2), Transform3D(Basis(), Vector3(0, 0.0, -0.3)), accent)
	k.sphere(0.07, Transform3D(Basis(), Vector3(0, -0.06, -0.45)), Color(0.1, 0.1, 0.12), 4, 8)   # camera
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var arm_end := Vector3(0.75 * float(sx), 0.05, 0.75 * float(sz))
			k.rod(Vector3(0.2 * float(sx), 0.0, 0.2 * float(sz)), arm_end, 0.035, 0.03, Color(0.2, 0.2, 0.22), 6)
			k.cylinder(0.07, 0.07, 0.12, Transform3D(Basis(), arm_end + Vector3(0, 0.04, 0)), Color(0.15, 0.15, 0.16), 8)
			k.rod(arm_end, arm_end + Vector3(0, -0.35, 0), 0.015, 0.015, Color(0.2, 0.2, 0.22), 4)     # landing legs
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	mi.material_override = mat
	_drone.add_child(mi)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var rotor := Node3D.new()
			rotor.position = Vector3(0.75 * float(sx), 0.12, 0.75 * float(sz))
			_drone.add_child(rotor)
			var rk := MeshKit.new()
			rk.box(Vector3(0.7, 0.012, 0.06), Transform3D.IDENTITY, Color(0.1, 0.1, 0.1))
			rk.box(Vector3(0.06, 0.012, 0.7), Transform3D.IDENTITY, Color(0.1, 0.1, 0.1))
			var rm := MeshInstance3D.new()
			rm.mesh = rk.commit()
			rm.material_override = mat
			rotor.add_child(rm)
			_rotors.append(rotor)
	# Blinking nav lights.
	Geo.sphere(_drone, 0.05, Vector3(-0.38, 0.0, 0.0), Color(1.0, 0.1, 0.1), false, -1.0, false, 4.0)
	Geo.sphere(_drone, 0.05, Vector3(0.38, 0.0, 0.0), Color(0.1, 1.0, 0.2), false, -1.0, false, 4.0)
	# The crate it carries (a visual only; the real one is spawned on release) + cables.
	_hanging = Node3D.new()
	_drone.add_child(_hanging)
	var ck := MeshKit.new()
	SupplyCrate.crate_mesh(ck, Vector3(0, -0.95, 0))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			ck.rod(Vector3(0.15 * float(sx), -0.05, 0.15 * float(sz)), Vector3(0.3 * float(sx), -0.62, 0.22 * float(sz)), 0.008, 0.008, Color(0.1, 0.1, 0.1), 4)
	var cm := MeshInstance3D.new()
	cm.mesh = ck.commit()
	cm.material_override = mat
	_hanging.add_child(cm)
	_buzz = AudioStreamPlayer3D.new()
	_buzz.stream = Sfx.stream("drone_buzz")
	_buzz.volume_db = -2.0
	_buzz.max_distance = 120.0
	_buzz.unit_size = 14.0
	_drone.add_child(_buzz)
	_drone.visible = false
