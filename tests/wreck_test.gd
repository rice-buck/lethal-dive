extends Node
## Phase 6: route to the wreck, the generated liner (rooms, doors, hatches, nav graph, solid walls,
## ways in), scrap inside, and the haunted divers (stay aboard, notice + hunt on sight, aim + fire,
## lose you when you break line of sight, shoot out of the hull, banished by 3 spears).
## Run: godot --headless --path . res://tests/wreck_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func what_at(w: World, p: Vector3, r: float) -> String:
	var q := PhysicsShapeQueryParameters3D.new()
	var sp := SphereShape3D.new()
	sp.radius = r
	q.shape = sp
	q.transform = Transform3D(Basis(), p)
	q.collision_mask = Layers.WORLD
	var res := w.get_world_3d().direct_space_state.intersect_shape(q, 1)
	if res.is_empty():
		return ""
	var col: Object = res[0]["collider"]
	var sid: int = res[0]["shape"]
	var owner_id := (col as CollisionObject3D).shape_find_owner(sid)
	var cs := (col as CollisionObject3D).shape_owner_get_owner(owner_id) as Node3D
	return "%s/%s at %s" % [(col as Node).name, cs.name if cs else "?", cs.position if cs else Vector3.ZERO]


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
	var t0 := Time.get_ticks_msec()
	w.helm_use(w.player)
	for i in 80:
		await wait(0.25)
		if w.location is WreckSite and not w._busy:
			break
	print("     travel + build took %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	check(w.location is WreckSite, "sailed to the shipwreck")
	var site := w.location as WreckSite
	var wr := site.wreck
	await _check_ship(w, site, wr)

	print("-- a different ship every visit")
	var first_name := wr.ship_name
	var first_rooms := wr.rooms.size()
	var first_comps := wr.comps.size()
	var sig := ""
	for i in mini(8, wr.rooms.size()):
		sig += str(wr.rooms[i]["box"])
	w.dev_sail("wreck")
	for i in 80:
		await wait(0.25)
		if not w._busy and w.location is WreckSite and (w.location as WreckSite).wreck != wr:
			break
	site = w.location as WreckSite
	wr = site.wreck
	var sig2 := ""
	for i in mini(8, wr.rooms.size()):
		sig2 += str(wr.rooms[i]["box"])
	print("     %s (%d rooms, %d compartments) -> %s (%d rooms, %d compartments)" % [first_name, first_rooms, first_comps, wr.ship_name, wr.rooms.size(), wr.comps.size()])
	check(sig != sig2, "the second visit generated a different layout")
	await _check_ship(w, site, wr)

	print("-- dive")
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 80:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	check(w.bell.bell_state == DivingBell.BellState.BOTTOM, "bell reached the bottom")
	var hull_near: float = INF
	for i in 40:
		var lp := Vector3(randf_range(Wreck.X0, Wreck.X1), 5.0, Wreck.HB)
		hull_near = minf(hull_near, Vector2(wr.to_global(lp).x, wr.to_global(lp).z).distance_to(Vector2(w.bell.global_position.x, w.bell.global_position.z)))
	check(hull_near < 25.0, "the bell lands beside the hull (%.0f m)" % hull_near)
	var inside := 0
	var items := site.get_items()
	for it in items:
		if wr.room_at((it as Node3D).global_position) != -1:
			inside += 1
	check(items.size() >= Balance.WRECK_SCRAP_MIN - 3, "scrap spawned (%d)" % items.size())
	check(inside * 10 >= items.size() * 6, "most scrap is inside the ship (%d/%d)" % [inside, items.size()])
	var glowing := 0
	for it in items:
		if (it as Item)._motes != null and (it as Item)._motes.emitting:
			glowing += 1
	check(glowing == items.size(), "every piece of loose scrap gives off motes (%d/%d)" % [glowing, items.size()])
	check(site.divers.size() == Balance.WRECK_DIVERS, "%d divers aboard" % site.divers.size())
	check(site.mines.size() >= 8, "sea mines moored around her (%d)" % site.mines.size())
	var mine_bad := 0
	for m in site.mines:
		var mc: Vector3 = (m as SeaMine).center
		var ml := wr.to_local(mc)
		if Vector2(mc.x, mc.z).distance_to(Vector2(w.bell.global_position.x, w.bell.global_position.z)) < 18.0:
			mine_bad += 1
		if ml.x > Wreck.BOW_TIP - 8.0 and ml.x < Wreck.STERN_TIP + 8.0 and absf(ml.z) < Wreck.HB + 7.0:
			mine_bad += 1
	check(mine_bad == 0, "none near the bell or alongside the hull")
	var all_in := true
	for dv in site.divers:
		if wr.room_at((dv as Node3D).global_position) == -1:
			all_in = false
	check(all_in, "they start inside the ship")
	var d := site.diver

	print("-- diver notices and hunts")
	d.dev_skip_grace()
	var my_room := wr.room_at(d.global_position)
	var box: AABB = (wr.rooms[my_room]["box"] as AABB).grow(-0.8)
	var spot := d.global_position
	var best := 0.0
	for k in 64:
		var a := TAU * float(k % 16) / 16.0
		var r := 2.8 + float(k / 16) * 1.5
		var cand := d.global_position + wr.global_transform.basis * Vector3(sin(a), 0, cos(a)) * r
		if box.has_point(wr.to_local(cand)) and free_at(w, cand, 0.45) and d._los(d._head_pos(), cand + Vector3(0, 0.5, 0)) and r > best:
			spot = cand
			best = r
	d._yaw = atan2(-(spot - d.global_position).x, -(spot - d.global_position).z)
	print("     diver in %s, you %.1f m in front" % [wr.rooms[my_room]["name"], spot.distance_to(d.global_position)])
	w.player.teleport(spot - Vector3(0, 0.5, 0), d._yaw + PI)
	w.player.lamp_on = true
	var noticed := false
	var hunted := false
	var aimed := false
	var fired := false
	var outside := false
	for i in 80:
		await wait(0.1)
		if d.state == HauntedDiver.S.NOTICE:
			noticed = true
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
	check(noticed, "he freezes and stares when he spots you")
	check(hunted, "then hunts you")
	check(aimed, "he aims (red telegraph) before firing")
	check(fired, "he fires, then has to reload")

	print("-- he swims after you")
	var swam := false
	var far := 0
	var fd := 0.0
	for i in wr.nav_pos.size():
		if not wr.nav_alive(i):
			continue
		var dd := (wr.nav_pos[i] as Vector3).distance_to(wr.to_local(d.global_position))
		if dd > 10.0 and dd < 16.0 and wr.nav_room[i] != wr.room_at(d.global_position) and not wr.lookout_nodes.has(i):
			if dd > fd:
				fd = dd
				far = i
	# Step out of his sight first, then let him chase the spot he last saw you.
	w.player.teleport(wr.node_global(far) + Vector3(0, 30.0, 0), 0.0)
	await wait(0.3)
	d.dev_force_hunt()
	d._last_seen = wr.node_global(far)
	d._go_near(wr.node_global(far))
	for i in 12:
		await wait(0.1)
		if d.is_swimming():
			swam = true
	check(swam, "he swims when he chases")

	print("-- break line of sight")
	var hide := 0
	fd = 0.0
	for i in wr.nav_pos.size():
		if wr.lookout_nodes.has(i) or not wr.nav_alive(i):
			continue
		var dd2 := wr.node_global(i).distance_to(d.global_position)
		if dd2 > fd and dd2 < 60.0:
			fd = dd2
			hide = i
	w.player.teleport(wr.node_global(hide) - Vector3(0, 0.8, 0), 0.0)
	w.player.lamp_on = false
	var searched := false
	for i in 50:
		await wait(0.1)
		if d.state == HauntedDiver.S.SEARCH:
			searched = true
			break
	check(searched, "he loses you and starts searching")
	for i in 80:
		await wait(0.1)
		for dv in site.divers:
			if wr.room_at((dv as Node3D).global_position) == -1:
				outside = true
	check(not outside, "the divers never leave the ship")

	print("-- shoots out of the hull")
	var shot_out := false
	for e in wr.lookout_nodes:
		var ri: int = wr.nav_room[e]
		var lpe: Vector3 = wr.nav_pos[e]
		if lpe.y > Wreck.MAIN_DECK or absf(lpe.z) < Wreck.HB - 3.0:
			continue
		# Stand outside that opening, a few metres off the hull.
		var outp := wr.to_global(Vector3(lpe.x, lpe.y, signf(lpe.z) * (Wreck.HB + 4.0)))
		if not free_at(w, outp, 0.5):
			continue
		w.player.teleport(outp - Vector3(0, 0.8, 0), 0.0)
		w.player.lamp_on = true
		d.global_position = wr.node_global(e)
		d._prev_pos = d.global_position
		d._loaded = true
		await wait(0.2)
		d.dev_force_hunt()
		for i in 60:
			await wait(0.1)
			if wr.room_at(d.global_position) == -1:
				outside = true
			if d.is_aiming() or not d.is_loaded():
				shot_out = true
				break
		print("     at the %s of %s: " % [wr.portals[wr.room_portals[ri][0]]["kind"], wr.rooms[ri]["name"]], d.get_inspect_text().replace("\n", " | "))
		break
	check(shot_out, "he shoots at you through an opening in the hull")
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
	check(site.divers.is_empty() and site.diver == null, "divers cleared after the dive")

	print("\n%s (%d failed)" % ["PASS" if fails.is_empty() else "FAIL", fails.size()])
	get_tree().quit(1 if not fails.is_empty() else 0)


func _check_ship(w: World, site: WreckSite, wr: Wreck) -> void:
	print("-- ship: the %s of %s" % [wr.ship_name, wr.home_port])
	var kinds := {}
	for r in wr.rooms:
		kinds[r["kind"]] = kinds.get(r["kind"], 0) + 1
	print("     %d rooms, %d portals, %d nav nodes, %d compartments, %d ways in" % [wr.rooms.size(), wr.portals.size(), wr.nav_pos.size(), wr.comps.size(), wr.entrances.size()])
	print("     ", kinds)
	check(wr.rooms.size() >= 200, "a big ship (%d rooms)" % wr.rooms.size())
	check(wr.ship_name != "", "she has a name")
	check(kinds.has("boiler") and kinds.has("engine") and kinds.has("cargo") and kinds.has("atrium") and kinds.has("bridge"), "boiler rooms, engine room, holds, Grand Staircase and bridge")
	check(wr.entrances.size() >= 3, "several ways in from outside")
	var root := 0
	while not wr.nav_alive(root):
		root += 1
	var seen := {root: true}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: int = stack.pop_back()
		for nb in wr.nav_edges[n]:
			if not seen.has(nb):
				seen[nb] = true
				stack.append(nb)
	if seen.size() != wr.nav_pos.size():
		var lost: Array = []
		for i in wr.nav_pos.size():
			if not seen.has(i) and wr.nav_alive(i) and lost.size() < 8:
				lost.append("%s@%s e%d%s" % [wr.rooms[wr.nav_room[i]]["name"], (wr.nav_pos[i] as Vector3).snapped(Vector3.ONE * 0.1), (wr.nav_edges[i] as Array).size(), " L" if wr.lookout_nodes.has(i) else ""])
		print("     unreachable: ", lost)
	check(seen.size() == wr.nav_pos.size() - wr.nav_dead.size(), "nav graph connected (%d/%d nodes, %d boxed-in dropped)" % [seen.size(), wr.nav_pos.size() - wr.nav_dead.size(), wr.nav_dead.size()])
	var empty_rooms := 0
	for ri in wr.rooms.size():
		if (wr.room_nodes[ri] as Array).is_empty():
			empty_rooms += 1
	check(empty_rooms == 0, "every room has nav nodes (%d without)" % empty_rooms)
	var t0 := Time.get_ticks_msec()
	var last := wr.nav_pos.size() - 1
	while not wr.nav_alive(last):
		last -= 1
	var p := wr.find_path(root, last)
	print("     A* across the ship: %d nodes in %d ms" % [p.size(), Time.get_ticks_msec() - t0])
	check(not p.is_empty(), "a path runs from one end of the ship to the other")
	var blocked: Array = []
	for i in wr.nav_pos.size():
		if wr.nav_alive(i) and not free_at(w, wr.node_global(i), 0.3):
			blocked.append("%s@%s by %s" % [wr.rooms[wr.nav_room[i]]["name"], wr.nav_pos[i], what_at(w, wr.node_global(i), 0.3)])
	check(blocked.is_empty(), "nav nodes are in open water (%d blocked) %s" % [blocked.size(), blocked.slice(0, 4)])
	var shut: Array = []
	for pt in wr.portals:
		var pd: Dictionary = pt
		if pd["kind"] == "window" or pd["kind"] == "broken window":
			continue
		var axis: int = pd["axis"]
		var uv := Wreck._uv_axes(axis)
		var mid := Vector3.ZERO
		mid[axis] = float(pd["at"])
		mid[uv[0]] = ((pd["min"] as Vector2).x + (pd["max"] as Vector2).x) * 0.5
		mid[uv[1]] = ((pd["min"] as Vector2).y + (pd["max"] as Vector2).y) * 0.5
		if not free_at(w, wr.to_global(mid), 0.42):
			shut.append("%s %s by %s" % [wr.rooms[pd["a"]]["name"], pd["kind"], what_at(w, wr.to_global(mid), 0.42)])
	check(shut.is_empty(), "every door, hatch and opening is passable (%d shut) %s" % [shut.size(), shut.slice(0, 5)])
	# Walls solid except at portals (sampled on a 0.9 m grid).
	var gaps: Array = []
	var space := w.get_world_3d().direct_space_state
	for ri in wr.rooms.size():
		var bx: AABB = wr.rooms[ri]["box"]
		for axis in 3:
			var uv := Wreck._uv_axes(axis)
			for side in [0, 1]:
				var at: float = bx.position[axis] if side == 0 else bx.end[axis]
				var inward := 1.0 if side == 0 else -1.0
				var u: float = bx.position[uv[0]] + 0.3
				while u < bx.end[uv[0]] - 0.2:
					var v: float = bx.position[uv[1]] + 0.3
					while v < bx.end[uv[1]] - 0.2:
						var in_portal := false
						for pidx in wr.room_portals[ri]:
							var pd: Dictionary = wr.portals[pidx]
							if int(pd["axis"]) == axis and absf(float(pd["at"]) - at) < 0.01 and Rect2(pd["min"], pd["max"] - pd["min"]).grow(0.15).has_point(Vector2(u, v)):
								in_portal = true
						if not in_portal:
							var a := Vector3.ZERO
							a[axis] = at + inward * 0.6
							a[uv[0]] = u
							a[uv[1]] = v
							var b := a
							b[axis] = at - inward * 0.4
							if space.intersect_ray(PhysicsRayQueryParameters3D.create(wr.to_global(a), wr.to_global(b), Layers.WORLD)).is_empty():
								gaps.append("%s axis%d side%d (%.1f,%.1f)" % [wr.rooms[ri]["name"], axis, side, u, v])
						v += 0.9
					u += 0.9
	check(gaps.is_empty(), "walls, floors and ceilings are solid (%d gaps) %s" % [gaps.size(), gaps.slice(0, 5)])
	# The seabed mesh itself (not just the formula) stays below the hull floor, along both sides.
	var poke: Array = []
	var floor_body: Node = site.get_node("Seafloor")
	for i in 200:
		var lx := randf_range(Wreck.X0 + 0.3, Wreck.X1 - 0.3)
		var lz := (Wreck.HB - randf_range(0.05, 1.5)) * (1.0 if i % 2 == 0 else -1.0)
		var top := wr.to_global(Vector3(lx, 3.0, lz))
		var bot := wr.to_global(Vector3(lx, Wreck.WALL + 0.02, lz))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, bot, Layers.WORLD, wr.get_children().filter(func(c): return c is StaticBody3D).map(func(c): return (c as StaticBody3D).get_rid())))
		if not hit.is_empty() and hit["collider"] == floor_body:
			poke.append(Vector2(lx, lz))
	check(poke.is_empty(), "seabed never pokes into the hull (%d spots) %s" % [poke.size(), poke.slice(0, 4)])
	await wait(0.1)
