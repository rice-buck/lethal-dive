class_name RadarScreen
extends Control
## The scanner tablet on your right forearm (hold Q): a green sweep radar. Every time the sweep
## passes something it pings and the blip glows, then fades. It shows WHERE scrap is, never what
## it is or what it's worth (right-click near an item for that). The bell shows as a square.
## Up on the screen = the way you're facing. Hollow blips are well above or below you.

var player: Player
var active := false          # only pings (audibly) while the tablet is raised
var _sweep := 0.0
var _glow: Dictionary = {}   # item instance id -> glow 0..1
var _blips: Array = []       # [Vector2 screen pos, glow, hollow, is_bell]
var _range_l: Label

const RANGE := Balance.RADAR_RANGE
const SWEEP_SPEED := 2.4     # radians per second


func setup(p: Player) -> void:
	player = p
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hdr := Retro.label(self, "SCRAP-SCAN", 15, Retro.PHOSPHOR)
	hdr.position = Vector2(10, 6)
	_range_l = Retro.label(self, "%dM" % int(RANGE), 15, Retro.PHOSPHOR_DIM)
	_range_l.position = Vector2(size.x - 50.0 if size.x > 100.0 else 200.0, 6)


func _process(delta: float) -> void:
	if player == null or player.world == null:
		return
	var prev := _sweep
	_sweep = fposmod(_sweep + SWEEP_SPEED * delta, TAU)
	var cam := player.camera.global_transform
	var fwd := -cam.basis.z
	var yaw := atan2(fwd.x, fwd.z)
	var center := Vector2(size.x * 0.5, size.y * 0.56)
	var radius := minf(size.x, size.y) * 0.4
	_blips.clear()
	var pinged := false
	var me := player.global_position
	var targets: Array = []
	for node in get_tree().get_nodes_in_group("items"):
		var it := node as Item
		if it == null or not it.is_scrap or it.state != Item.State.WORLD:
			continue
		targets.append([it.get_instance_id(), it.global_position, false])
	if player.world.bell != null and not player.world.bell.is_docked():
		targets.append([-1, player.world.bell.global_position, true])
	for tgt in targets:
		var id: int = tgt[0]
		var wp: Vector3 = tgt[1]
		var rel := wp - me
		var flat := Vector2(rel.x, rel.z)
		var dist := flat.length()
		if dist > RANGE:
			_glow.erase(id)
			continue
		# Rotate into the player's view: up on screen = forward.
		var ang := atan2(rel.x, rel.z) - yaw
		var sp := center + Vector2(-sin(ang), -cos(ang)) * (dist / RANGE) * radius
		# Did the sweep just pass this blip? (sweep angle measured clockwise from up)
		var bang := fposmod(atan2(sp.x - center.x, -(sp.y - center.y)), TAU)
		var g: float = _glow.get(id, 0.0)
		var passed := (prev <= bang and bang < _sweep) or (prev > _sweep and (bang >= prev or bang < _sweep))
		if passed:
			g = 1.0
			if id != -1:
				pinged = true
		else:
			g = maxf(g - delta * 0.45, 0.0)
		_glow[id] = g
		_blips.append([sp, g, absf(rel.y) > 4.0, id == -1])
	if pinged and active:
		Sfx.play("radar_ping", player, -14.0, randf_range(0.97, 1.03))
	queue_redraw()


func _draw() -> void:
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Retro.CRT_BG)
	var center := Vector2(sz.x * 0.5, sz.y * 0.56)
	var radius := minf(sz.x, sz.y) * 0.4
	for i in range(1, 4):
		draw_arc(center, radius * i / 3.0, 0.0, TAU, 48, Color(Retro.PHOSPHOR, 0.22), 1.5)
	draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(Retro.PHOSPHOR, 0.12), 1.0)
	draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(Retro.PHOSPHOR, 0.12), 1.0)
	# Sweep with a fading trail.
	for k in 18:
		var a := _sweep - k * 0.045
		var tip := center + Vector2(sin(a), -cos(a)) * radius
		draw_line(center, tip, Color(Retro.PHOSPHOR, 0.55 * (1.0 - k / 18.0)), 2.0 if k == 0 else 3.0)
	# You.
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -6), center + Vector2(4, 4), center + Vector2(-4, 4)]), Retro.PHOSPHOR)
	for b in _blips:
		var p: Vector2 = b[0]
		var g: float = b[1]
		var hollow: bool = b[2]
		var bell: bool = b[3]
		if bell:
			var c := Color(Retro.AMBER, 0.45 + 0.55 * g)
			draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), c, false, 2.0)
			continue
		if g <= 0.02:
			continue
		var col := Color(Retro.PHOSPHOR, g)
		if g > 0.8:
			draw_circle(p, 9.0 * g, Color(Retro.PHOSPHOR, 0.18 * g))
		if hollow:
			draw_arc(p, 4.5, 0.0, TAU, 12, col, 2.0)
		else:
			draw_circle(p, 4.0, col)
