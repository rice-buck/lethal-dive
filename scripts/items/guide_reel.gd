class_name GuideReel
extends Item
## Cave-diving guideline reel. Left-click to start laying line, left-click again to stop.
## While it's laying, the reel pays out a glowing line behind you as you swim: it ties off a new
## point whenever the line would cut through rock (around a corner) or every 9 m, and the line
## carries little arrows that all point back the way you came. Follow the arrows to get out.
## Keeps laying while it's in your inventory (swap to the spear gun if you need it); stops if you
## drop it or the reel runs out. 400 m of line; the line is reeled back in between dives.

const MAX_SEGMENT := 9.0
const TIE_MIN := 1.2

var line_left := Balance.REEL_LENGTH
var laying := false
var _player: Player
var _line: GuideLine
var _last_ok := Vector3.ZERO
var _spool: MeshInstance3D
var _click_t := 0.0


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	super.setup(id, def, rng)
	value = 0
	add_to_group("guide_reels")
	# The spool of bright line (shrinks as you pay it out).
	var k := MeshKit.new()
	k.cylinder(0.055, 0.055, 0.05, Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3.ZERO), Color(0.95, 0.92, 0.35), 14)
	_spool = MeshInstance3D.new()
	_spool.mesh = k.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.92, 0.35)
	m.emission_enabled = true
	m.emission = Color(0.7, 0.75, 0.2)
	m.emission_energy_multiplier = 0.6
	_spool.material_override = m
	_visual.add_child(_spool)
	_refresh_spool()


func hand_pose() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.02, 0.0, -0.2))


func hold_hint(_p: Node) -> String:
	if line_left <= 0.5:
		return "Reel empty (it's reeled back in after the dive)"
	if laying:
		return "Laying line: %d m left   (click to tie off and stop)" % int(line_left)
	return "Click to start laying guideline (%d m)" % int(line_left)


func use_item(player: Node) -> void:
	if laying:
		_stop(true)
		return
	var p := player as Player
	if line_left <= 0.5:
		p._tell("The reel is empty.", 1.5)
		return
	if p == null or p.world == null or p.world.location == null:
		return
	_player = p
	laying = true
	_line = GuideLine.new()
	var parent: Node = p.world.location
	var gl = p.world.location.get("guide_lines")
	if gl is Node3D:
		parent = gl
	parent.add_child(_line)
	var start := _anchor_point()
	_line.begin(start, (p.world.location as CaveSite).cave if p.world.location is CaveSite else null)
	_last_ok = start
	Sfx.play_at("reel_tie", self, start, -4.0)
	p._tell("Tied off. Laying line.", 1.5)
	_net_line("begin", [start])
	net_touch()


## Called at the start of each dive: yesterday's line is gone, the reel is full again.
func rewind() -> void:
	laying = false
	_line = null
	line_left = Balance.REEL_LENGTH
	_refresh_spool()
	net_touch()


func _anchor_point() -> Vector3:
	return _player.global_position + Vector3(0, 0.55, 0)


func _process(delta: float) -> void:
	super._process(delta)
	if Net.is_client():
		_client_live(delta)
		return
	if not laying:
		return
	if _line == null or not is_instance_valid(_line) or _player == null or not is_instance_valid(_player):
		laying = false
		return
	if state != State.HELD:
		_stop(false)        # dropped: the line ends where the reel lies
		return
	var here := _anchor_point()
	var tail := _line.last_point()
	var d := tail.distance_to(here)
	# Only commit a tie-off when the straight line would go through rock; commit the last spot
	# that could still see the previous tie-off (so the line hugs corners instead of cutting them).
	if d > TIE_MIN and (not _clear(tail, here) or d > MAX_SEGMENT):
		var pt := _last_ok if _last_ok.distance_to(tail) > 0.4 and _clear(tail, _last_ok) else here
		_commit(pt)
		tail = _line.last_point()
	if _clear(tail, here):
		_last_ok = here
	var live := tail.distance_to(here)
	_line.set_live(here, delta)
	_live_t -= delta
	if _live_t <= 0.0:
		_live_t = 0.1
		_net_line("live", [here])
	if live > line_left:
		_commit(tail + (here - tail).normalized() * line_left)
		_stop(false)
		_player._tell("The reel is out of line.", 2.0)
		return
	# Reel ticking as line pays out.
	_click_t -= delta * clampf(_player.velocity.length(), 0.0, 4.0)
	if _click_t <= 0.0:
		_click_t = 0.6
		Sfx.play_at("reel_click", self, here, -16.0, randf_range(0.95, 1.1), 10.0)


func _commit(pt: Vector3) -> void:
	var seg := _line.last_point().distance_to(pt)
	line_left = maxf(line_left - seg, 0.0)
	_line.add_point(pt)
	_last_ok = pt
	_refresh_spool()
	_net_line("pt", [pt])
	net_touch()


func _stop(tie: bool) -> void:
	if _line != null and is_instance_valid(_line):
		var end := _anchor_point() if state == State.HELD and _player != null else global_position
		if _line.last_point().distance_to(end) > 0.3:
			_commit(end)
		_line.finish()
		_net_line("end", [])
		if tie:
			Sfx.play_at("reel_tie", self, end, -4.0)
			if _player != null and is_instance_valid(_player):
				_player._tell("Line tied off.", 1.2)
	laying = false
	_line = null
	net_touch()


func _clear(a: Vector3, b: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD)
	return space.intersect_ray(q).is_empty()


func _refresh_spool() -> void:
	if _spool != null:
		var f := clampf(line_left / Balance.REEL_LENGTH, 0.0, 1.0)
		_spool.scale = Vector3(1.0, 0.35 + 0.65 * f, 0.35 + 0.65 * f)


# ------------------------------------------------------------------ co-op
# The host lays the line (it knows where everyone's diver is); clients draw the same line from
# its tie-offs, plus the live stretch to the reel.

var _live_t := 0.0
var _live_to := Vector3.ZERO
var _live_on := false


func _net_line(ev: String, args: Array) -> void:
	var w: World = _player.world if _player != null and is_instance_valid(_player) else null
	if w != null and w.coop != null:
		w.coop.line_event(self, ev, args)


func net_line(ev: String, args: Array) -> void:
	var w: World = Coop.inst.world if Coop.inst != null else null
	if w == null or w.location == null:
		return
	match ev:
		"begin":
			_line = GuideLine.new()
			var parent: Node = w.location
			var gl = w.location.get("guide_lines")
			if gl is Node3D:
				parent = gl
			parent.add_child(_line)
			_line.begin(args[0], (w.location as CaveSite).cave if w.location is CaveSite else null)
			Sfx.play_at("reel_tie", self, args[0], -4.0)
			_live_on = false
		"pt":
			if _line != null and is_instance_valid(_line):
				_line.add_point(args[0])
		"live":
			_live_to = args[0]
			_live_on = true
		"end":
			if _line != null and is_instance_valid(_line):
				_line.finish()
			_line = null
			_live_on = false


func _client_live(delta: float) -> void:
	if _live_on and _line != null and is_instance_valid(_line):
		_line.set_live(_live_to, delta)


func net_extra() -> Dictionary:
	return {"left": line_left, "laying": laying}


func net_apply_extra(d: Dictionary) -> void:
	line_left = float(d.get("left", line_left))
	laying = bool(d.get("laying", laying))
	_refresh_spool()


func get_inspect_text() -> String:
	return super.get_inspect_text() + "\nLine left: %.0f m   laying: %s   points: %d" % [line_left, laying, _line.points.size() if _line != null else 0]
