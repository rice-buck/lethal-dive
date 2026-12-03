extends Node
## Phase 6: route to the shipwreck, the ship's rooms/doors/nav graph, scrap inside, and the haunted
## diver (stays aboard, hunts on sight, aims + fires, loses you when you break line of sight, shoots
## out of the hull, banished by 3 spears). Run: godot --headless --path . res://tests/wreck_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func free_at(w: World, p: Vector3, r: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var sp := SphereShape3D.new()
	sp.radius = r
	q.shape = sp
	q.transform = Transform3D(Basis(), p)
	q.collision_mask = Layers.WORLD
	return w.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	main.start_game(true)
	await wait(1.0)
	var w: World = main.world
	Dev.fast_bell = true
	Dev.god_mode = true
	Dev.monsters = true

	print("-- route")
	w.open_terminal()
	await wait(0.2)
	var term := main.hud._modal as TerminalUI
	for c in ["sites", "route depths", "route wreck", "status", "bestiary diver"]:
		term._on_submit(c)
		await wait(0.3)
	var txt: String = term._out.text + term._queue
	check(GameState.next_site == "wreck", "ROUTE WRECK sets the course")
	check(txt.contains("NOT CHARTED") and txt.contains("COURSE SET") and txt.contains("DROWNED DIVER"), "terminal answers SITES / ROUTE / BESTIARY DIVER")
	term.closed.emit()
	await wait(0.2)
	check(w.helm_prompt(w.player).contains("Shipwreck"), "helm offers to sail to the shipwreck")
	w.helm_use(w.player)
	for i in 40:
		await wait(0.25)
		if w.location is WreckSite and not w._busy:
			break
	check(w.location is WreckSite, "sailed to the shipwreck")
	var site := w.location as WreckSite
	var wr := site.wreck

	print("-- ship")
	check(wr.rooms.size() == 14, "14 rooms (%d)" % wr.rooms.size())
	# Every node of the nav graph reachable from every other.
	var seen := {0: true}
	var stack: Array = [0]
	while not stack.is_empty():
		var n: int = stack.pop_back()
		for nb in wr.nav_edges[n]:
			if not seen.has(nb):
				seen[nb] = true
				stack.append(nb)
	check(seen.size() == wr.nav_pos.size(), "nav graph connected (%d/%d nodes)" % [seen.size(), wr.nav_pos.size()])
	var rooms_with_nodes := {}
	for i in wr.nav_pos.size():
		rooms_with_nodes[wr.nav_room[i]] = true
	check(rooms_with_nodes.size() == wr.rooms.size(), "every room has nav nodes")
	check(wr.lookout_nodes.size() >= 6, "lookouts at the openings (%d)" % wr.lookout_nodes.size())
	var blocked: Array = []
	for i in wr.nav_pos.size():
		if not free_at(w, wr.node_global(i), 0.3):
			blocked.append("%s@%s" % [wr.rooms[wr.nav_room[i]]["name"], wr.nav_pos[i]])
	check(blocked.is_empty(), "nav nodes are in open water %s" % [blocked])
	var shut: Array = []
	for pt in wr.portals:
		var p: Dictionary = pt
		if p["kind"] == "porthole":
			continue
		var axis: int = p["axis"]
		var uv := wr._uv_axes(axis)
		var mid := Vector3.ZERO
		mid[axis] = float(p["at"])
		mid[uv[0]] = ((p["min"] as Vector2).x + (p["max"] as Vector2).x) * 0.5
		mid[uv[1]] = ((p["min"] as Vector2).y + (p["max"] as Vector2).y) * 0.5
		if not free_at(w, wr.to_global(mid), 0.42):
			shut.append("%s %s" % [wr.rooms[p["a"]]["name"], p["kind"]])
	check(shut.is_empty(), "every door, hatch and opening is passable %s" % [shut])
	# Every wall/floor/ceiling is solid except where a portal is: probe each face on a 0.6 m grid.
	var holes_found: Array = []
	var space := w.get_world_3d().direct_space_state
	for ri in wr.rooms.size():
		var bx: AABB = wr.rooms[ri]["box"]
		for axis in 3:
			var uv := wr._uv_axes(axis)
			for side in [0, 1]:
				var at: float = bx.position[axis] if side == 0 else bx.end[axis]
				var inward := 1.0 if side == 0 else -1.0
				var u: float = bx.position[uv[0]] + 0.3
				while u < bx.end[uv[0]] - 0.2:
					var v: float = bx.position[uv[1]] + 0.3
					while v < bx.end[uv[1]] - 0.2:
						var in_portal := false
						for pt in wr.portals:
							var p: Dictionary = pt
							if int(p["axis"]) == axis and absf(float(p["at"]) - at) < 0.01 and Rect2(p["min"], p["max"] - p["min"]).grow(0.15).has_point(Vector2(u, v)):
								in_portal = true
						if not in_portal:
							var a := Vector3.ZERO
							a[axis] = at + inward * 0.6
							a[uv[0]] = u
							a[uv[1]] = v
							var b := a
							b[axis] = at - inward * 0.4
							var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(wr.to_global(a), wr.to_global(b), Layers.WORLD))
							if h.is_empty():
								holes_found.append("%s axis%d side%d (%.1f,%.1f)" % [wr.rooms[ri]["name"], axis, side, u, v])
						v += 0.6
					u += 0.6
	check(holes_found.is_empty(), "walls, floors and ceilings are solid (%d gaps) %s" % [holes_found.size(), holes_found.slice(0, 6)])
	var bell_y := site.get_bell_landing_y()
	check(absf(bell_y - (WreckSite.FLOOR_Y + 0.5)) < 1.0, "bell lands on the flat landing (%.1f)" % bell_y)
	check(site.zone_at(wr.to_global(Vector3(17.5, 1.0, 4.0))) == "Engine Room", "zones name the rooms")
	var hull_in := true
	for i in 40:
		var x := randf_range(-40.0, 35.0)
		var lp := Vector3(x, 0, randf_range(-6.0, 6.0))
		var g := wr.to_global(lp)
		if site.height_at(g.x, g.z) > wr.to_global(Vector3(x, 0, 0)).y + 0.1 and x > -20.0 and x < 25.0:
			hull_in = false
	check(hull_in, "seabed never pokes into the holds")

	print("-- dive")
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 80:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	check(w.bell.bell_state == DivingBell.BellState.BOTTOM, "bell reached the bottom")
	var inside := 0
	var items := site.get_items()
	for it in items:
		if wr.room_at((it as Node3D).global_position) != -1:
			inside += 1
	check(items.size() >= Balance.WRECK_SCRAP_MIN - 2, "scrap spawned (%d)" % items.size())
	check(inside * 2 >= items.size(), "most scrap is inside the ship (%d/%d)" % [inside, items.size()])
	var d := site.diver
	check(d != null, "the diver is aboard")
	check(wr.room_at(d.global_position) != -1, "he starts inside the ship")

	print("-- diver hunts")
	d.dev_skip_grace()
	# Stand in his room, in front of him, lamp on.
	var my_room := wr.room_at(d.global_position)
	var box: AABB = (wr.rooms[my_room]["box"] as AABB).grow(-0.8)
	var spot := d.global_position
	var best := 0.0
	for k in 48:
		var a := TAU * float(k % 16) / 16.0
		var r := 2.6 + float(k / 16) * 1.5
		var cand := d.global_position + Vector3(sin(a), 0, cos(a)) * r
		if box.has_point(wr.to_local(cand)) and free_at(w, cand, 0.45) and d._los(d._head(), cand + Vector3(0, 0.5, 0)) and r > best:
			spot = cand
			best = r
	d._yaw = atan2(-(spot - d.global_position).x, -(spot - d.global_position).z)   # facing you
	print("     diver in %s, you %.1f m in front" % [wr.rooms[my_room]["name"], spot.distance_to(d.global_position)])
	w.player.teleport(spot - Vector3(0, 0.5, 0), d._yaw + PI)
	w.player.lamp_on = true
	var hunted := false
	var aimed := false
	var fired := false
	var outside := false
	for i in 60:
		await wait(0.1)
		if d.state == HauntedDiver.S.HUNT or d.state == HauntedDiver.S.AIM:
			hunted = true
		if d.is_aiming():
			aimed = true
		if not d.is_loaded():
			fired = true
		if wr.room_at(d.global_position) == -1:
			outside = true
		if fired:
			break
	print("     ", d.get_inspect_text().replace("\n", " | "))
	check(hunted, "he hunts you on sight")
	check(aimed, "he aims (red telegraph) before firing")
	check(fired, "he fires, then has to reload")

	print("-- break line of sight")
	# Hide in a room far away.
	var far := 0
	var fd := 0.0
	for i in wr.nav_pos.size():
		if wr.lookout_nodes.has(i):
			continue
		var dd := wr.node_global(i).distance_to(d.global_position)
		if dd > fd:
			fd = dd
			far = i
	w.player.teleport(wr.node_global(far) - Vector3(0, 0.8, 0), 0.0)
	w.player.lamp_on = false
	var searched := false
	for i in 40:
		await wait(0.1)
		if d.state == HauntedDiver.S.SEARCH:
			searched = true
			break
	check(searched, "he loses you and starts searching")
	for i in 100:
		await wait(0.1)
		if wr.room_at(d.global_position) == -1:
			outside = true
	check(not outside, "he never leaves the ship")

	print("-- shoots out of the hull")
	var breach: Vector3 = site.dev_zones()["Hull breach (outside)"]
	w.player.teleport(breach + wr.global_transform.basis.z * 3.0, PI)
	w.player.lamp_on = true
	await wait(5.5)   # reload
	# He's back in hold 2 and saw you through the breach.
	for i in wr.nav_pos.size():
		if wr.rooms[wr.nav_room[i]]["name"] == "Cargo Hold 2" and not wr.lookout_nodes.has(i):
			d.global_position = wr.node_global(i)
			break
	d.dev_force_hunt()
	var aimed_out := false
	for i in 200:
		await wait(0.1)
		if wr.room_at(d.global_position) == -1:
			outside = true
		if d.is_aiming() or not d.is_loaded():
			aimed_out = true
			break
	print("     ", d.get_inspect_text().replace("\n", " | "))
	check(aimed_out, "he comes to an opening and shoots at you outside")
	check(not outside, "... without leaving the ship")

	print("-- banish")
	for i in Balance.DIVER_HITS_TO_BANISH:
		d.on_speared(Balance.SPEAR_DAMAGE, Vector3.FORWARD)
		await wait(0.2)
	check(d.state == HauntedDiver.S.BANISHED and not d.visible, "three spears drive him off")
	check(d.threat_to(w.player) == 0.0, "no threat while banished")

	print("-- end dive")
	w.bell.start_ascent()
	for i in 80:
		await wait(0.25)
		if w.bell.is_docked():
			break
	check(site.diver == null, "diver cleared after the dive")

	print("\n%s (%d failed)" % ["PASS" if fails.is_empty() else "FAIL", fails.size()])
	get_tree().quit(1 if not fails.is_empty() else 0)
