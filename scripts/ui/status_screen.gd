class_name StatusScreen
extends Control
## Green-phosphor status read-outs that replace the old floating HUD stats:
##   "ship" — the big CRT hanging in the wheelhouse: quota, dives, wallet, cargo, site, live bell feed.
##   "bell" — the little CRT inside the diving bell: bell air, load, depth, status, tank refill.
## Rendered into a SubViewport and shown on a screen mesh with Shaders.crt_screen.

var world: World
var mode := "ship"
var _lines: Array = []      # Labels
var _bar_frac := 0.0
var _bar_rect := Rect2()
var _bar_col := Retro.PHOSPHOR
var _t := 0.0
var _tick := 0.0


func setup(w: World, which: String) -> void:
	world = w
	mode = which
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sizes := [30, 26, 26, 26, 26, 26, 22, 22] if mode == "ship" else ([26, 44, 24, 24, 24, 22] if mode == "bell" else [22, 22, 22, 22, 26])
	var y := 14.0
	for i in sizes.size():
		var l := Retro.label(self, "", sizes[i], Retro.PHOSPHOR)
		l.position = Vector2(20, y)
		y += float(sizes[i]) * 1.32 + (10.0 if i == 0 else 0.0)
		_lines.append(l)


func _process(delta: float) -> void:
	_t += delta
	_tick -= delta
	if world == null or _tick > 0.0 or world.boat == null or world.bell == null or world.location == null:
		return
	_tick = 0.2
	if mode == "ship":
		_ship()
	elif mode == "bell":
		_bell()
	else:
		_term()
	queue_redraw()


func _line(i: int, text: String, col: Color = Retro.PHOSPHOR) -> void:
	var l: Label = _lines[i]
	l.text = text
	l.add_theme_color_override("font_color", col)


func _ship() -> void:
	var blink := fmod(_t, 1.0) < 0.6
	_line(0, "MARLOW SALVAGE - %s" % world.location.display_name.to_upper())
	var due := GameState.is_quota_due()
	_line(1, "QUOTA #%d   $%d of $%d" % [GameState.quotas_met + 1, GameState.sold_this_cycle, GameState.quota])
	_bar_frac = clampf(float(GameState.sold_this_cycle + world.boat.cargo_value()) / maxf(float(GameState.quota), 1.0), 0.0, 1.0)
	_bar_col = Retro.PHOSPHOR if _bar_frac >= 1.0 else Retro.AMBER
	_line(2, "")
	if due:
		_line(3, ">> QUOTA DUE - SAIL TO SHORE <<" if blink else "", Retro.RED)
	else:
		_line(3, "DIVES   %d of %d used   %d left" % [GameState.dives_done, Balance.DIVES_PER_QUOTA, GameState.dives_left()])
	var cargo_n := world.boat.get_cargo_items().size() + world.boat.get_loose_items().size()
	_line(4, "CARGO   %d item%s   ~$%d" % [cargo_n, "" if cargo_n == 1 else "s", world.boat.cargo_value()])
	var drone := world.delivery.short_status() if world.delivery != null else "-"
	_line(5, "WALLET  $%-6d DRONE %s" % [GameState.money, drone], Retro.AMBER if drone != "-" else Retro.PHOSPHOR)
	var bell := world.bell
	var feed := "BELL    ON DECK - READY"
	match bell.bell_state:
		DivingBell.BellState.DESCENDING:
			feed = "BELL    v DESCENDING  %dm" % int(_bell_depth())
		DivingBell.BellState.ASCENDING:
			feed = "BELL    ^ ASCENDING   %dm" % int(_bell_depth())
		DivingBell.BellState.BOTTOM:
			feed = "BELL    ON BOTTOM  %dm" % int(_bell_depth())
	_line(6, feed, Retro.PHOSPHOR_DIM.lightened(0.3))
	if bell.bell_state != DivingBell.BellState.DOCKED:
		var low := bell.air < 60.0
		_line(7, "        AIR %s   LOAD %d/%d" % [Balance.fmt_time(bell.air), bell.used_volume, Balance.BELL_CAPACITY], Retro.RED if low and blink else Retro.PHOSPHOR_DIM.lightened(0.3))
	else:
		_line(7, "        LOAD %d/%d" % [bell.used_volume, Balance.BELL_CAPACITY], Retro.PHOSPHOR_DIM.lightened(0.3))


func _term() -> void:
	_line(0, "MARLOW TERMINAL v2.3")
	_line(1, "LINK: BELL OK")
	_line(2, "QUOTA $%d/$%d" % [GameState.sold_this_cycle, GameState.quota])
	var dr := world.delivery.short_status() if world.delivery != null else "-"
	_line(3, "DRONE %s" % dr if dr != "-" else "STORE ONLINE")
	_line(4, "> _" if fmod(_t, 1.0) < 0.5 else ">")


func _bell_depth() -> float:
	return maxf(Balance.WATER_Y - world.bell.global_position.y, 0.0)


func _bell() -> void:
	var bell := world.bell
	var blink := fmod(_t, 1.0) < 0.6
	var low := bell.air < 60.0 and bell.bell_state != DivingBell.BellState.DOCKED
	_line(0, "DIVE BELL 01   %s" % ["ON DECK", "DESCENDING", "ON BOTTOM", "ASCENDING"][clampi(int(bell.bell_state), 0, 3)])
	_line(1, ("AIR " + (Balance.fmt_time(bell.air) if bell.bell_state != DivingBell.BellState.DOCKED else "FULL")) if (not low or blink) else "", Retro.RED if low else Retro.PHOSPHOR)
	_bar_frac = clampf(bell.air / Balance.BELL_AIR_SECONDS, 0.0, 1.0)
	_bar_col = Retro.RED if low else Retro.PHOSPHOR
	_line(2, "")
	_line(3, "LOAD   %d / %d" % [bell.used_volume, Balance.BELL_CAPACITY])
	_line(4, "DEPTH  %dm" % int(_bell_depth()))
	var p := world.player
	if p != null and p.in_air_pocket and bell.bell_state != DivingBell.BellState.DOCKED:
		_line(5, "TANK REFILL %d%%" % int(p.oxygen / p.max_oxygen * 100.0), Retro.AMBER)
	else:
		_line(5, "")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Retro.CRT_BG)
	if mode == "term":
		return
	# Progress bar under the quota line (ship) / air line (bell).
	var y := 66.0 + 34.0 if mode == "ship" else 14.0 + 26.0 * 1.32 + 10.0 + 44.0 * 1.32
	var r := Rect2(22.0, y + 6.0, size.x - 44.0, 18.0)
	draw_rect(r, Color(Retro.PHOSPHOR, 0.25), false, 2.0)
	var segs := 24
	var lit := int(round(_bar_frac * segs))
	var w := (r.size.x - 8.0) / segs
	for i in segs:
		if i < lit:
			draw_rect(Rect2(r.position.x + 4.0 + i * w, r.position.y + 4.0, w - 3.0, r.size.y - 8.0), _bar_col)
	if mode == "ship":
		draw_line(Vector2(20, 54), Vector2(size.x - 20, 54), Color(Retro.PHOSPHOR, 0.4), 2.0)
		draw_line(Vector2(20, 229), Vector2(size.x - 20, 229), Color(Retro.PHOSPHOR, 0.25), 1.0)
