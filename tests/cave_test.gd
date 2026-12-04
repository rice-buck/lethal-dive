extends Node
## Phase 7: the Blue Hole. Route + sail, generation (size, timing, connectivity, mostly small
## rooms, deep), passages passable by a diver, the bell landing in the entrance cavern, scrap down
## in the cave with motes, air bells, collapses (block a passage, never cut you off), falling
## stalactites, the olm (hears, hunts, loses you when you go still and hold your breath, can't
## follow into squeezes), the anglerfish (lure looks + prompts like scrap, strikes), the guideline
## reel. Run: godot --headless --path . res://tests/cave_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func blocked(w: World, p: Vector3, r: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var sp := SphereShape3D.new()
	sp.radius = r
	q.shape = sp
	q.transform = Transform3D(Basis(), p)
	q.collision_mask = Layers.WORLD
	return not w.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Is there a swimmable route (0.33 m clearance) from one side of a plug to the other, within a
## ball around it? Flood fill on a 0.5 m grid through the distance field.
func leaks(w: World, cave: Cave, spot: Dictionary) -> bool:
	var c: Vector3 = spot["center"]
	var dir: Vector3 = spot["dir"]
	var half: float = spot["half"]
	var r: float = spot["r"]
	var R := r + 4.0
	var start := c + dir * (half + 1.2)
	var goal := c - dir * (half + 1.2)
	# Nudge the ends into open water.
	for k in 6:
		if cave.field(start) < -0.33:
			break
		start += dir * 0.5
	for k in 6:
		if cave.field(goal) < -0.33:
			break
		goal -= dir * 0.5
	if cave.field(start) > -0.33 or cave.field(goal) > -0.33:
		return false
	var step := 0.5
	var key := func(q: Vector3) -> Vector3i: return Vector3i(roundi((q.x - c.x) / step), roundi((q.y - c.y) / step), roundi((q.z - c.z) / step))
	var seen := {key.call(start): true}
	var q: Array = [start]
	var gk: Vector3i = key.call(goal)
	while not q.is_empty():
		var p: Vector3 = q.pop_back()
		for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
			var nq: Vector3 = p + d * step
			if nq.distance_to(c) > R:
				continue
			var kk: Vector3i = key.call(nq)
			if seen.has(kk):
				continue
			seen[kk] = true
			if cave.field(nq) > -0.33:
				continue
			if (kk - gk).length_squared() <= 1:
				return true
			q.append(nq)
	return false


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
	for c in ["sites", "route blue hole", "bestiary olm", "bestiary angler", "store"]:
		term._on_submit(c)
		await wait(0.3)
	var txt: String = term._out.text + term._queue
	check(GameState.next_site == "cave", "ROUTE BLUE HOLE sets the course")
	check(txt.contains("BLUE HOLE") and txt.contains("CAVE OLM") and txt.contains("ANGLERFISH") and txt.contains("GUIDELINE REEL"), "terminal lists the site, the olm, the angler and the reel")
	term.closed.emit()
	await wait(0.2)
	var t0 := Time.get_ticks_msec()
	w.helm_use(w.player)
	for i in 120:
		await wait(0.25)
		if w.location is CaveSite and not w._busy:
			break
	print("     travel + build took %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	check(w.location is CaveSite, "sailed to the Blue Hole")
	var site := w.location as CaveSite
	var cave := site.cave
	print("     build: %s" % str(cave.build_ms))

	print("-- the cave")
	var n := cave.chambers.size()
	var sizes := {}
	var minp := Vector3.INF
	var maxp := -Vector3.INF
	var deepest := 0.0
	for c in cave.chambers:
		sizes[c["size"]] = int(sizes.get(c["size"], 0)) + 1
		var p: Vector3 = c["pos"]
		minp = minp.min(p)
		maxp = maxp.max(p)
		deepest = minf(deepest, float(c["floor"]))
	print("     %d chambers %s, %d passages, span %.0f x %.0f m, floor down to %.0f m" % [n, str(sizes), cave.passages.size(), maxp.x - minp.x, maxp.z - minp.z, deepest])
	check(n >= 180, "a big maze (%d chambers)" % n)
	check(maxp.x - minp.x > 180.0 and maxp.z - minp.z > 180.0, "about as big as the liner (%.0f x %.0f m)" % [maxp.x - minp.x, maxp.z - minp.z])
	check(int(sizes.get("small", 0)) > n * 0.5 and int(sizes.get("big", 0)) + int(sizes.get("huge", 0)) < n * 0.15, "mostly small rooms, few big ones")
	check(deepest < -110.0, "goes deep (%.0f m)" % deepest)
	var seen := {0: true}
	var stack := [0]
	while not stack.is_empty():
		var c: int = stack.pop_back()
		for e in cave.adj[c]:
			if not seen.has(e[0]):
				seen[e[0]] = true
				stack.append(e[0])
	check(seen.size() == n, "every chamber is reachable (%d/%d)" % [seen.size(), n])
	var loops := cave.passages.size() - (n - 1)
	check(loops > n / 8, "loops, so it's a maze not a tree (%d extra passages)" % loops)
	var dead := 0
	for i in n:
		if (cave.adj[i] as Array).size() == 1:
			dead += 1
	check(dead > n / 10, "plenty of dead ends (%d)" % dead)
	var kinds := {}
	for ps in cave.passages:
		kinds[ps["kind"]] = int(kinds.get(ps["kind"], 0)) + 1
	print("     passage kinds %s" % str(kinds))
	check(kinds.has("squeeze") and kinds.has("rift") and kinds.has("low") and kinds.has("big") and kinds.has("shaft"), "all passage kinds appear")
	# Every passage open enough for a diver along its centre line.
	var tight := 0
	var worst := -INF
	for ps in cave.passages:
		var pts: Array = ps["pts"]
		for s in pts.size() - 1:
			for k in 6:
				var q: Vector3 = (pts[s] as Vector3).lerp(pts[s + 1], float(k) / 6.0)
				var f := cave.field(q)
				worst = maxf(worst, f)
				if f > -0.4:
					tight += 1
					if tight <= 4:
						print("     tight: %s seg %d/%d f=%.2f w=%.2f h=%.2f" % [ps["kind"], s, pts.size() - 1, f, ps["w"], ps["h"]])
	print("     narrowest passage centre: field %.2f (%d samples tighter than -0.4)" % [worst, tight])
	# The real test: the diver's own capsule fits along every passage.
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.6
	var stuck := 0
	for pi in cave.passages.size():
		var ps: Dictionary = cave.passages[pi]
		var pts: Array = ps["pts"]
		for s in pts.size() - 1:
			for k in 4:
				var q: Vector3 = (pts[s] as Vector3).lerp(pts[s + 1], float(k) / 4.0)
				var qp := PhysicsShapeQueryParameters3D.new()
				qp.shape = cap
				qp.transform = Transform3D(Basis(), q)
				qp.collision_mask = Layers.WORLD
				if not w.get_world_3d().direct_space_state.intersect_shape(qp, 1).is_empty():
					var ok_near := false
					for dy in [-0.3, 0.3, -0.6, 0.6]:
						qp.transform = Transform3D(Basis(), q + Vector3(0, dy, 0))
						if w.get_world_3d().direct_space_state.intersect_shape(qp, 1).is_empty():
							ok_near = true
							break
					if not ok_near:
						stuck += 1
						if stuck <= 8:
							qp.transform = Transform3D(Basis(), q)
							var hits := w.get_world_3d().direct_space_state.intersect_shape(qp, 4)
							var names := []
							for h in hits:
								var co := h["collider"] as CollisionObject3D
								var own := co.shape_find_owner(h["shape"])
								var csn := co.shape_owner_get_owner(own) as CollisionShape3D
								names.append("%s:%s@%s" % [co.name, csn.shape.get_class() if csn else "?", csn.global_position if csn else Vector3.ZERO])
							print("     diver stuck: passage %d (%s) seg %d/%d at %s field %.2f by %s" % [pi, ps["kind"], s, pts.size() - 1, q, cave.field(q), names])
	check(stuck == 0, "a diver fits through every passage (%d stuck samples)" % stuck)
	var named := {}
	for c in cave.chambers:
		named[c["name"]] = true
	print("     names: %s" % ", ".join(PackedStringArray(named.keys().slice(0, 14))))
	check(site.air_pockets.size() >= 3, "air bells (%d)" % site.air_pockets.size())
	check(site.decor.formation_count > 400, "formations (%d)" % site.decor.formation_count)
	check(site.decor.lines.size() >= 3 and site.decor.skeleton_spots.size() >= 2, "old guidelines (%d) and lost divers (%d)" % [site.decor.lines.size(), site.decor.skeleton_spots.size()])

	print("-- dive")
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 120:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	check(w.bell.bell_state == DivingBell.BellState.BOTTOM, "bell reached the bottom")
	var by := w.bell.global_position.y
	check(by < -44.0 and by > -50.0 and cave.chamber_at(w.bell.global_position + Vector3(0, 2, 0)) == 0, "it lands in the entrance cavern (%.1f m)" % by)
	# Nothing pokes up through the bell's floor: clear water all over its footprint.
	var poke := 0
	for k in 40:
		var a := TAU * float(k) / 40.0
		for rr in [0.0, 1.0, 1.8, 2.4]:
			for hy in [0.15, 0.6, 1.5, 2.6]:
				var q := Vector3(Cave.HOLE.x + cos(a) * float(rr), by + float(hy), Cave.HOLE.y + sin(a) * float(rr))
				if cave.field(q) > -0.05:
					poke += 1
	check(poke == 0, "the bell sits on a clear, level pad (%d samples in rock)" % poke)
	var lines_near := 0
	for ln in site.decor.lines:
		for tp in ln:
			if Vector2((tp as Vector3).x - Cave.HOLE.x, (tp as Vector3).z - Cave.HOLE.y).length() < 3.0:
				lines_near += 1
	check(lines_near == 0, "no old lines tied under the bell")
	check(site.mines.size() >= 6, "sea mines moored in the bigger rooms (%d)" % site.mines.size())
	var mine_bad := 0
	for m in site.mines:
		var mc: Vector3 = (m as SeaMine).center
		if Vector2(mc.x - Cave.HOLE.x, mc.z - Cave.HOLE.y).length() < 16.0 or site.decor._blocks_route(mc, 1.5, mc.y - 1.0, mc.y + 1.0) or cave.chamber_at(mc) == -1:
			mine_bad += 1
	check(mine_bad == 0, "mines stay out of passages, routes and the bell area")
	var items := site.get_items()
	var below := 0
	var lit := 0
	for it in items:
		if (it as Node3D).global_position.y < Cave.SEABED_Y - 4.0:
			below += 1
		if (it as Item)._motes != null and (it as Item)._motes.emitting:
			lit += 1
	check(items.size() >= Balance.CAVE_SCRAP_MIN - 4, "scrap spawned (%d)" % items.size())
	check(below == items.size(), "all of it down in the cave (%d/%d)" % [below, items.size()])
	check(lit == items.size(), "every piece gives off motes (%d/%d)" % [lit, items.size()])
	check(site.olms.size() == Balance.OLM_COUNT and site.anglers.size() >= 3 and site.traps.size() >= 6, "monsters: %d olms, %d anglers, %d loose stalactites" % [site.olms.size(), site.anglers.size(), site.traps.size()])
	await wait(1.0)
	var settled := 0
	for it in items:
		if is_instance_valid(it) and cave.field((it as Node3D).global_position) < 0.25:
			settled += 1
		elif is_instance_valid(it):
			print("     in rock: %s at %s field %.2f" % [(it as Item).display_name, (it as Node3D).global_position, cave.field((it as Node3D).global_position)])
	check(settled == items.size(), "scrap rests in open water, not in rock (%d/%d)" % [settled, items.size()])

	print("-- olms stay out of the tight stuff")
	var g := cave.big_graph(Balance.OLM_MIN_PASSAGE * 1.4)
	var bad_edges := 0
	for i in (g[1] as Array).size():
		for e in g[1][i]:
			if cave.passages[e[1]]["kind"] == "squeeze" or cave.passages[e[1]]["kind"] == "rift":
				bad_edges += 1
	check(bad_edges == 0, "their graph has no squeezes or rifts")

	print("-- air bell")
	var ap: Dictionary = site.air_pockets[0]
	var c0: Vector3 = ap["center"]
	w.player.teleport(c0 + Vector3(0, -2.2, 0), 0.0)
	Input.action_press("move_up")
	Dev.god_mode = false
	w.player.oxygen = 30.0
	print("     dome %s r %s, field at +0.3 %.2f +1 %.2f +2 %.2f, chamber %s" % [c0, ap["r"], cave.field(c0 + Vector3(0, 0.3, 0)), cave.field(c0 + Vector3(0, 1, 0)), cave.field(c0 + Vector3(0, 2, 0)), cave.chambers[ap["chamber"]]["r"]])
	await wait(1.5)
	Input.action_release("move_up")
	await wait(1.5)
	print("     head at %s, mode %s" % [w.player.head.global_position, w.player.mode])
	check(not w.player.camera_in_air() or w.player.cave_pocket != -1, "camera in the air bell counts as out of the water")
	Dev.god_mode = true
	print("     pocket %d, oxygen %.0f / %.0f" % [w.player.cave_pocket, w.player.oxygen, w.player.max_oxygen])
	check(w.player.cave_pocket != -1 or w.player.in_air_pocket, "head up in the air bell")
	check(w.player.oxygen > 40.0, "it tops your tank up (%.0f)" % w.player.oxygen)

	print("-- collapse")
	# Stand in the entrance cavern and bring something down.
	var ent := site._floor_spot(0)
	w.player.teleport(ent, 0.0)
	await wait(0.3)
	var before := 0
	for ps in cave.passages:
		if ps["collapsed"]:
			before += 1
	site.dev_collapse_near()
	await wait(3.0)
	cave.flush_remesh()
	var rub: Rubble = null
	for r0 in site.rubble_root.get_children():
		rub = r0 as Rubble
	check(rub != null and rub.sealed, "a passage collapsed and was filled with rock")
	if rub != null:
		var spot: Dictionary = rub.spot
		check(not leaks(w, cave, spot), "no way through or round the plug (r %.1f m)" % float(spot["r"]))
		var seen2 := {0: true}
		var st2 := [0]
		while not st2.is_empty():
			var c: int = st2.pop_back()
			for e in cave.adj[c]:
				if not cave.passages[e[1]]["collapsed"] and not seen2.has(e[0]):
					seen2[e[0]] = true
					st2.append(e[0])
		check(seen2.size() == n, "every chamber is still reachable another way (%d/%d)" % [seen2.size(), n])
	# Force many collapses: never strands anything, every one seals.
	var forced := 0
	var leaky := 0
	for pi in cave.passages.size():
		if forced >= 20:
			break
		if not cave.passages[pi]["collapsed"] and site._try_collapse(pi, 0.5, false):
			var sp: Dictionary = site._pending_collapse["spot"]
			site._collapse(pi, 0.5, false, sp)
			site._pending_collapse = {}
			site._collapse_cd = 0.0
			var rr: Rubble = site.rubble_root.get_child(site.rubble_root.get_child_count() - 1)
			rr.seal_now()
			if leaks(w, cave, sp):
				leaky += 1
			forced += 1
	check(leaky == 0, "all %d forced collapses seal their passage (%d leak)" % [forced, leaky])
	var seen3 := {0: true}
	var st3 := [0]
	while not st3.is_empty():
		var c: int = st3.pop_back()
		for e in cave.adj[c]:
			if not cave.passages[e[1]]["collapsed"] and not seen3.has(e[0]):
				seen3[e[0]] = true
				st3.append(e[0])
	check(seen3.size() == n, "after %d more collapses everything is still reachable (%d/%d)" % [forced, seen3.size(), n])
	# The next dive the cave has "settled": plugs gone.
	var sp0: Dictionary = rub.spot if rub != null else {}
	for ps in cave.passages:
		ps["collapsed"] = false
	for rb0 in site.rubble_root.get_children():
		rb0.queue_free()
	cave.clear_plugs()
	if not sp0.is_empty():
		check(cave.field(sp0["center"]) < -0.2, "plugs are cleared for the next dive")

	print("-- falling stalactite")
	Dev.god_mode = false
	w.player.health = Balance.MAX_HEALTH
	var trap: FallingStalactite = null
	for t in site.traps:
		if (t as FallingStalactite).is_hanging():
			trap = t
			break
	var under := Vector3(trap.top.x, trap._floor_y + 0.2, trap.top.z)
	w.player.teleport(under, 0.0)
	var hp0 := w.player.health
	for i in 30:
		await wait(0.1)
		if trap.state != FallingStalactite.S.HANGING:
			break
	check(trap.state != FallingStalactite.S.HANGING, "it lets go when you swim under it")
	for i in 60:
		await wait(0.1)
		if trap.state == FallingStalactite.S.FALLEN:
			break
	check(w.player.health < hp0 or w.player.dead, "and it hits you if you stay put (%.0f -> %.0f)" % [hp0, w.player.health])
	check(trap.state == FallingStalactite.S.FALLEN, "then it shatters on the floor")
	w.player.health = Balance.MAX_HEALTH
	Dev.god_mode = true

	print("-- angler")
	var an: Angler = site.anglers[0]
	var lure := an.lure_pos()
	var watch_from := lure + an.facing() * 4.5 + Vector3(0, -0.6, 0)
	if not cave.is_open(watch_from + Vector3(0, 0.9, 0), 0.4):
		watch_from = lure + an.facing() * 3.2 + Vector3(0, -0.6, 0)
	w.player.teleport(watch_from, 0.0)
	w.player.camera.look_at(lure)
	await wait(0.4)
	var prompt := an._prompt()
	check(prompt.begins_with("E: Pick up ") and not prompt.contains("Angler"), "its lure prompts like scrap (\"%s\")" % prompt)
	check(an._motes.emitting, "and gives off the same motes as scrap")
	an.show_scan(2.0)
	check(an._tag.visible and an._tag.text == "???", "a scan shows ???")
	Dev.god_mode = false
	w.player.health = Balance.MAX_HEALTH
	hp0 = w.player.health
	w.player.teleport(lure + Vector3(0, -0.9, 0) + an.facing() * 0.3, 0.0)
	var struck := false
	for i in 30:
		await wait(0.1)
		if an.state == Angler.S.STRIKE or an.state == Angler.S.RETURN:
			struck = true
	check(struck, "it strikes when you go for the lure")
	check(w.player.health < hp0 or w.player.dead, "and bites hard (%.0f -> %.0f)" % [hp0, w.player.health])
	if w.player.dead:
		await wait(6.0)
	w.player.health = Balance.MAX_HEALTH
	Dev.god_mode = true
	an.on_speared(10, Vector3.ZERO)
	check(an.state == Angler.S.HIDDEN, "a spear sends it back into the wall")

	print("-- olm hears, hunts, loses you")
	# Back down if we died.
	if w.bell.is_docked():
		w.dev_teleport("bell")
		await wait(0.2)
		w.bell._lever_use(w.player)
		for i in 120:
			await wait(0.25)
			if w.bell.bell_state == DivingBell.BellState.BOTTOM:
				break
		site = w.location as CaveSite
	print("-- olms keep moving (never wedged)")
	w.player.teleport(site._floor_spot(0), 0.0)
	Engine.time_scale = 4.0
	var last_pos: Array = []
	var still: Array = []
	var worst_still: Array = []
	var travelled: Array = []
	for ol in site.olms:
		(ol as Olm).dev_skip_grace()
		(ol as Olm).state = Olm.S.ROAM
		last_pos.append((ol as Olm).global_position)
		still.append(0.0)
		worst_still.append(0.0)
		travelled.append(0.0)
	for tick in 120:            # 120 game seconds
		await wait(1.0)
		for k in site.olms.size():
			var ol2: Olm = site.olms[k]
			var d := ol2.global_position.distance_to(last_pos[k])
			travelled[k] = float(travelled[k]) + d
			if d < 0.3 and ol2.state != Olm.S.LISTEN:
				still[k] = float(still[k]) + 1.0
				worst_still[k] = maxf(float(worst_still[k]), float(still[k]))
			else:
				still[k] = 0.0
			last_pos[k] = ol2.global_position
	Engine.time_scale = 1.0
	for k in site.olms.size():
		print("     olm %d: travelled %.0f m in 120 s, longest still %.0f s, now %s" % [k, travelled[k], worst_still[k], Olm.S.keys()[(site.olms[k] as Olm).state]])
		check(float(worst_still[k]) <= 8.0 and float(travelled[k]) > 60.0, "olm %d roams without getting stuck" % k)

	var o: Olm = site.olms[0]
	o.dev_skip_grace()
	# Put the player in a big open chamber near the olm.
	var spot := o.global_position
	var bestc := -1
	for i in cave.chambers.size():
		var c: Dictionary = cave.chambers[i]
		if c["size"] != "small" and (c["pos"] as Vector3).distance_to(o.global_position) < 60.0:
			bestc = i
			break
	if bestc != -1:
		spot = site._floor_spot(bestc)
	w.player.teleport(spot, 0.0)
	o.global_position = spot + Vector3(0, 1.5, 0) + (cave.gradient(spot) * -1.0)
	o.state = Olm.S.ROAM
	await wait(0.3)
	w.noise_event(w.player.global_position + Vector3(0, 0.9, 0), 30.0)
	await wait(0.5)
	check(o.state == Olm.S.HUNT or o.state == Olm.S.LUNGE or o.state == Olm.S.RECOVER, "a loud noise nearby: it hunts (%s)" % Olm.S.keys()[o.state])
	# Now go still and hold your breath, away from it.
	w.player.teleport(spot + Vector3(0, 0.2, 0), 0.0)
	Input.action_press("hold_breath")
	var lost := false
	for i in 60:
		await wait(0.25)
		w.player.stamina = 1.0
		if o.state == Olm.S.SEARCH or o.state == Olm.S.ROAM:
			lost = true
			break
	Input.action_release("hold_breath")
	check(lost, "still + holding your breath: it loses you (%s)" % Olm.S.keys()[o.state])

	print("-- olm can't follow into a squeeze")
	var sq := -1
	for pi in cave.passages.size():
		if cave.passages[pi]["kind"] == "squeeze" and not cave.passages[pi]["collapsed"]:
			sq = pi
			break
	if sq != -1:
		var mid := cave.passage_point(sq, 0.5)
		w.player.teleport(mid - Vector3(0, 0.8, 0), 0.0)
		var mouth := cave.passage_point(sq, 0.0)
		o.global_position = mouth + (mouth - mid).normalized() * 2.0
		if cave.field(o.global_position) > -1.0:
			o.global_position = cave.chambers[cave.passages[sq]["a"]]["pos"]
		o.dev_hunt()
		var closest := INF
		for i in 60:
			await wait(0.1)
			w.noise_event(mid, 20.0)
			closest = minf(closest, o.global_position.distance_to(mid))
		var fmax := -INF
		for k in 7:
			fmax = maxf(fmax, cave.field(o.global_position))
		print("     olm got within %.1f m of the middle of the squeeze; field at its head %.2f" % [closest, cave.field(o.global_position)])
		check(o.global_position.distance_to(mid) > 3.0, "it stays out of the squeeze")
		check(closest > 1.5, "it can't reach you in the middle of the squeeze")

	print("-- guideline reel")
	var reel := ItemDB.create_item("guide_reel", GameState.rng) as GuideReel
	site.items_root.add_child(reel)
	var route_pi := -1
	for e in cave.adj[0]:
		if not cave.passages[e[1]]["collapsed"] and cave.passages[e[1]]["kind"] != "shaft":
			route_pi = e[1]
			break
	var route_ps: Dictionary = cave.passages[route_pi]
	var e0: Vector3 = cave.passage_point(route_pi, 0.3 if route_ps["a"] == 0 else 0.7)   # clear of the bell
	w.player.teleport(e0 - Vector3(0, 0.55, 0), 0.0)
	await wait(0.2)
	w.player.give_item(reel)
	await wait(0.2)
	reel.use_item(w.player)
	check(reel.laying, "click: it starts laying line")
	# Swim out along a passage from the entrance.
	var pts: Array = route_ps["pts"].duplicate()
	if route_ps["b"] == 0:
		pts.reverse()
	for s in pts.size() - 1:
		for k in 10:
			var q: Vector3 = (pts[s] as Vector3).lerp(pts[s + 1], float(k) / 10.0)
			if Vector2(q.x - Cave.HOLE.x, q.z - Cave.HOLE.y).length() < 4.0:
				continue      # (don't swim through the bell)
			w.player.global_position = q - Vector3(0, 0.55, 0)
			await get_tree().physics_frame
			await get_tree().process_frame
	reel.use_item(w.player)
	await wait(0.1)
	var gl: GuideLine = site.guide_lines.get_child(site.guide_lines.get_child_count() - 1)
	print("     laid %.1f m in %d points, %.0f m left" % [gl.length(), gl.points.size(), reel.line_left])
	check(not reel.laying and gl.points.size() >= 3, "it ties off points as it goes")
	check(absf(Balance.REEL_LENGTH - reel.line_left - gl.length()) < 0.5, "line used matches line laid")
	var clear_all := true
	for i in range(1, gl.points.size()):
		var q := PhysicsRayQueryParameters3D.create(gl.points[i - 1], gl.points[i], Layers.WORLD)
		var hit := w.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			clear_all = false
			print("     seg %d %s -> %s hits %s at %s" % [i, gl.points[i - 1], gl.points[i], (hit["collider"] as Node).name, hit["position"]])
	check(clear_all, "no segment cuts through rock")
	reel.rewind()
	check(reel.line_left == Balance.REEL_LENGTH, "reeled back in for the next dive")

	print("-- sea mine")
	# A spear sets one off (and it's loud).
	var m0: SeaMine = null
	for m in site.mines:
		if not (m as SeaMine).exploded:
			m0 = m
			break
	var far: Vector3 = m0.ball_pos() + Vector3(12, 0, 0)
	m0.on_speared(10, Vector3.ZERO)
	check(m0.exploded, "a spear sets a mine off")
	await wait(0.5)
	# Touching one kills you outright.
	var m1: SeaMine = null
	for m in site.mines:
		if not (m as SeaMine).exploded:
			m1 = m
			break
	Dev.god_mode = false
	w.player.health = Balance.MAX_HEALTH
	w.player.teleport(m1.ball_pos() + Vector3(0.0, -1.0, 0.6), 0.0)
	var blew := false
	for i in 20:
		await wait(0.1)
		if not is_instance_valid(m1) or m1.exploded:
			blew = true
			break
	check(blew, "swimming into one sets it off")
	check(w.player.dead or w.player.health <= 0.0, "and it kills you")
	Dev.god_mode = true

	print("")
	if fails.is_empty():
		print("CAVE TEST: ALL PASSED")
	else:
		print("CAVE TEST: %d FAILED" % fails.size())
		for f in fails:
			print("   - " + f)
	get_tree().quit(1 if not fails.is_empty() else 0)
