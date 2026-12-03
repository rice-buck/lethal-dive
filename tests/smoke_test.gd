extends Node
## Automated smoke test: drives a whole run through the real game code and prints a report.
## Run: godot --headless --path . res://tests/smoke_test.tscn

var main: Node
var fails: Array = []


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	var t0 := Time.get_ticks_msec()
	Sfx.preload_all()
	print("sfx generated in %d ms" % (Time.get_ticks_msec() - t0))

	print("-- start sandbox game")
	t0 = Time.get_ticks_msec()
	main.start_game(true)
	print("world built in %d ms" % (Time.get_ticks_msec() - t0))
	await wait(1.0)
	var w: World = main.world
	check(w != null and w.player != null, "world + player exist")
	check(w.location is ReefSite, "starts at the reef")
	check(w.boat.contains_point(w.player.global_position), "player spawns on the boat")
	Dev.god_mode = false
	Dev.fast_bell = true

	print("-- dive")
	w.dev_teleport("bell")
	await wait(0.3)
	check(w.bell.is_point_inside(w.player.global_position + Vector3(0, 0.9, 0)), "teleported inside bell")
	w.bell._lever_use(w.player)
	await wait(0.3)
	check(w.bell.bell_state == DivingBell.BellState.DESCENDING, "bell descending")
	var shut_seen := false
	var escaped := false
	for i in 40:
		await wait(0.25)
		if w.bell.door_closed():
			shut_seen = true
			# Try to swim out through the door while it's going down.
			if i < 8:
				var door_out := w.bell.global_transform * Vector3(0, 0.2, -2.6)
				var v := (door_out - w.player.global_position).normalized() * 5.0
				for f in 10:
					w.player.velocity = v
					w.player.move_and_slide()
				if not w.bell.is_point_inside(w.player.global_position + Vector3(0, 0.9, 0)):
					escaped = true
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	check(shut_seen and not escaped, "door shut on the way down (can't swim out)")
	check(w.bell.bell_state == DivingBell.BellState.BOTTOM, "bell reached bottom")
	await wait(1.2)
	check(not w.bell.door_closed(), "door opens on the seafloor")
	check(w.bell.is_point_inside(w.player.global_position + Vector3(0, 0.9, 0)), "player rode the bell down")
	check(w.location.get_items().size() >= Balance.REEF_SCRAP_MIN, "scrap spawned (%d)" % w.location.get_items().size())

	print("-- unstick")
	var rk: Array = (w.location as ReefSite)._rocks[5]
	var rock_c: Vector3 = rk[0]
	w.player.teleport(rock_c + Vector3(0, float(rk[1]) * 0.2, 0), 0.0)
	var stuck_from := w.player.global_position
	for i in 20:
		await wait(0.1)
		w.player._check_stuck(0.1, Vector3.FORWARD, w.player.global_position)
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.7
	q.shape = cap
	q.collision_mask = Layers.WORLD
	q.transform = Transform3D(Basis(), w.player.global_position + Vector3(0, 0.85, 0))
	var free := w.player.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
	check(free, "diver wedged in a rock gets popped free (moved %.1f m)" % w.player.global_position.distance_to(stuck_from))

	print("-- swim + pick up")
	w.dev_teleport("scrap")
	await wait(0.5)
	check(w.player.mode == Player.Mode.SWIM, "swimming underwater")
	var o2_before := w.player.oxygen
	await wait(1.0)
	check(w.player.oxygen < o2_before, "oxygen drains underwater")
	var nearest: Item = null
	for it in w.location.get_items():
		var item := it as Item
		if nearest == null or item.global_position.distance_to(w.player.global_position) < nearest.global_position.distance_to(w.player.global_position):
			nearest = item
	if nearest != null and nearest.two_handed:
		nearest = null
		for it in w.location.get_items():
			if not (it as Item).two_handed:
				nearest = it
				break
	check(nearest != null, "found a scrap item")
	if nearest != null:
		check(w.player.pick_up(nearest), "picked up %s" % nearest.display_name)
	w.player.scan()
	await wait(0.5)

	print("-- shark")
	var reef := w.location as ReefSite
	w.player.teleport(Vector3(-4.0, reef.height_at(-4.0, -2.0) + 6.0, -2.0), 0.0)
	await wait(0.3)
	w.dev_spawn_shark()
	await wait(0.5)
	var sharks := w.location.get_monsters()
	check(sharks.size() == 1, "shark spawned")
	var hp_before := w.player.health
	# A charge can glance off coral; give it a few tries like a real encounter would.
	for attempt in 3:
		if sharks.size() == 0 or w.player.health < hp_before:
			break
		(sharks[0] as Shark).force_charge()
		for i in 20:
			await wait(0.25)
			if w.player.health < hp_before:
				break
	print("     shark state: ", (sharks[0] as Shark).get_inspect_text().split("\n")[0] if sharks.size() > 0 else "-")
	check(w.player.health < hp_before, "shark bit the player (hp %.0f)" % w.player.health)

	print("-- stow + surface")
	w.dev_teleport("bell")
	await wait(0.3)
	var held := w.player.held_item()
	w.player.drop_selected()
	check(held == null or w.bell.stowed.has(held), "item stowed in bell")
	w.bell._lever_use(w.player)
	for i in 40:
		await wait(0.25)
		if w.bell.is_docked():
			break
	await wait(0.5)
	check(w.bell.is_docked(), "bell surfaced")
	check(GameState.dives_done == 1, "dive counted")
	check(w.boat.get_cargo_items().size() >= 1, "loot unloaded to cargo")
	check(w.location.get_monsters().is_empty(), "shark despawned after dive")

	print("-- flare")
	w.take_flare(w.player)
	w.player._use_selected()
	await wait(0.3)
	var f := w.player.held_item() as Flare
	check(f != null and f.lit, "flare lit")

	print("-- quota + shore")
	w.dev_skip_dive()
	w.dev_skip_dive()
	check(GameState.is_quota_due(), "quota due after 3 dives")
	w.dev_fill_cargo(8)
	w.helm_use(w.player)
	await wait(3.5)
	check(w.location is ShoreSite, "sailed to shore")
	var owned := w.get_owned_scrap()
	var total := w.sell_items(owned)
	check(total > 0 and GameState.is_quota_met(), "sold $%d, quota met" % total)
	w.helm_use(w.player)
	await wait(3.5)
	check(w.location is ReefSite, "back at reef for next quota")
	check(GameState.dives_done == 0 and GameState.quotas_met == 1, "new quota cycle ($%d)" % GameState.quota)

	print("-- death")
	w.player.damage(9999.0, "test")
	await wait(5.5)
	print("     dead=%s god=%s hp=%.0f busy=%s pos=%s" % [w.player.dead, Dev.god_mode, w.player.health, w._busy, w.player.global_position])
	check(not w.player.dead and w.boat.contains_point(w.player.global_position), "respawned on boat")

	print("-- terminal")
	w.open_terminal()
	await wait(0.2)
	var term := main.hud._modal as TerminalUI
	check(term != null, "terminal opened")
	if term != null:
		for c in ["help", "status", "store", "buy flip", "n", "sites", "bestiary moray", "nonsense"]:
			term._on_submit(c)
			await wait(0.3)
		var txt: String = term._out.text + term._queue
		check(txt.contains("CONFIRM") and txt.contains("CANCELLED") and txt.contains("GIANT MORAY") and txt.contains("UNKNOWN COMMAND"), "terminal commands answer")
		term.closed.emit()
		await wait(0.2)
		check(not main.hud.has_modal(), "terminal closed")

	print("-- dev panel + pause")
	main.dev_panel.set_open(true)
	await wait(0.2)
	main.dev_panel.set_open(false)
	main.pause()
	main.resume()
	for zn in w.location.dev_zones().keys():
		w.dev_teleport_zone(zn)
		await wait(0.3)
		print("     zone '%s' -> reads as '%s'" % [zn, w.location.zone_at(w.player.global_position)])

	print("-- quit to menu")
	main.quit_to_menu()
	await wait(0.5)

	print("")
	if fails.is_empty():
		print("SMOKE TEST PASSED")
	else:
		print("SMOKE TEST FAILED: ", fails)
	get_tree().quit()
