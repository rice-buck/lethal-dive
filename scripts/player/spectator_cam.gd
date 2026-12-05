class_name SpectatorCam
extends Node
## Dead in co-op: watch a living crewmate from just behind them until the bell comes home.
## It drives your own (dead) diver's camera, so the underwater look, fog and sound all keep working
## from wherever you're watching. Mouse to look around them, left click for the next diver.

var world: World
var active := false
var target: Player = null
var _yaw := 0.0
var _pitch := -0.25
var _dist := Balance.COOP_SPECTATE_DIST


func setup(w: World) -> void:
	world = w
	name = "Spectator"
	process_priority = 100     # after the diver's own camera code this frame


func start() -> void:
	if active:
		return
	active = true
	var p := world.player
	p.rig.arms_root.visible = false
	p.rig.body_pivot.visible = false
	p.headlamp.visible = false
	_yaw = p.rotation.y
	_pick(0)


func stop() -> void:
	if not active:
		return
	active = false
	target = null
	var p := world.player
	p.rig.arms_root.visible = true
	p.rig.body_pivot.visible = true
	p.camera.position = Vector3.ZERO
	p.camera.rotation = Vector3.ZERO
	world.hud.set_spectating("")


func _alive_others() -> Array:
	var out: Array = []
	for p in world.coop.all_players():
		var pl := p as Player
		if not pl.is_local and not pl.dead:
			out.append(pl)
	return out


func _pick(step: int) -> void:
	var list := _alive_others()
	if list.is_empty():
		target = null
		world.hud.set_spectating("")
		return
	var i := list.find(target)
	i = 0 if i == -1 else wrapi(i + step, 0, list.size())
	target = list[i]
	world.hud.set_spectating(Net.peer_name(target.peer_id))


func _unhandled_input(event: InputEvent) -> void:
	if not active or GameState.is_ui_locked():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * Balance.MOUSE_SENSITIVITY
		_pitch = clampf(_pitch - mm.relative.y * Balance.MOUSE_SENSITIVITY, -1.3, 1.0)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_pick(1)


func _process(_delta: float) -> void:
	if not active:
		return
	if target == null or not is_instance_valid(target) or target.dead:
		_pick(1)
		if target == null:
			return
	var c := target.global_position + Vector3(0, 1.5, 0)
	var dir := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Vector3(0, 0, 1)
	var want := c + dir * _dist
	var q := PhysicsRayQueryParameters3D.create(c, want, Layers.WORLD)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		want = (hit["position"] as Vector3) - dir * 0.3
	var cam := world.player.camera
	var look := c - want
	if look.length() < 0.05:
		return
	cam.global_transform = Transform3D(Basis.looking_at(look.normalized(), Vector3.UP), want)
