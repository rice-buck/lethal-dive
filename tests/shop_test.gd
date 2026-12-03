extends Node
## Phase 5 test: order at the terminal -> drone delivers a crate -> open it -> wear gear ->
## headlamp -> spear gun reels in scrap, hurts the shark, sends a moray into hiding.
## Run: godot --headless --path . res://tests/shop_test.tscn

var main: Node
var fails: Array = []
var w: World


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func aim_at(target: Vector3) -> void:
	var p := w.player
	var dir := (target - p.camera.global_position).normalized()
	p._yaw = atan2(-dir.x, -dir.z)
	p.rotation.y = p._yaw
	p._pitch = asin(clampf(dir.y, -0.99, 0.99))
	p.head.rotation.x = p._pitch


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	main.start_game(true)
	await wait(1.0)
	w = main.world
	Dev.fast_bell = true
	var p := w.player

	print("-- terminal order")
	var money0 := GameState.money
	w.open_terminal()
	await wait(0.2)
	var term := main.hud._modal as TerminalUI
	var txt := ""
	for c in ["buy flippers", "y", "buy spear gun", "y", "buy pro headlamp", "y", "buy tank-95", "y", "buy spears 2", "y", "buy tank-75", "n", "drone"]:
		term._on_submit(c)
		txt += term._queue
	check(GameState.money == money0 - (60 + 180 + 110 + 260 + 30), "charged for 5 orders, cancelled one ($%d -> $%d)" % [money0, GameState.money])
	check(txt.contains("ORDER CONFIRMED") and txt.contains("CANCELLED"), "terminal confirms and cancels")
	check(w.delivery.state != Delivery.S.IDLE, "drone dispatched (%s)" % w.delivery.status_text())
	term.closed.emit()

	print("-- drone delivery")
	var crate: SupplyCrate = null
	for i in 80:
		await wait(0.25)
		for c in w.boat.get_children():
			if c is SupplyCrate:
				crate = c
		if crate != null:
			break
	check(crate != null, "crate dropped on the pad")
	if crate == null:
		_finish()
		return
	await wait(1.0)
	check(crate.global_position.distance_to(w.boat.pad_position()) < 1.0, "crate sits on the pad")
	crate.open()
	await wait(1.0)
	var got := {}
	for it in w.boat.get_loose_items():
		got[(it as Item).item_id] = int(got.get((it as Item).item_id, 0)) + 1
	print("     crate contents: ", got)
	check(got.has("flippers") and got.has("spear_gun") and got.has("headlamp_pro") and got.has("tank_95") and int(got.get("spear_bundle", 0)) == 2, "all ordered items came out")

	print("-- wear gear")
	for id in ["flippers", "tank_95", "headlamp_pro"]:
		for it in w.boat.get_loose_items():
			if (it as Item).item_id == id:
				p.pick_up(it)
				p.held_item().call("use_item", p)
				break
	await wait(0.2)
	check(is_equal_approx(p.speed_bonus, Balance.FLIPPERS_SPEED_BONUS), "flippers: +20% speed")
	check(is_equal_approx(p.max_oxygen, Balance.TANK_BIG_SECONDS), "tank-95: 9.5 min of air")
	check(p.gear["headlamp"] != null and p.get_items().is_empty(), "gear worn, hands empty")
	p.toggle_lamp()
	check(p.lamp_on and p.headlamp.visible, "headlamp switches on (F)")

	print("-- spear gun: reel in scrap")
	var gun: SpearGun = null
	for it in w.boat.get_loose_items():
		if it is SpearGun:
			gun = it
	p.pick_up(gun)
	var bundles := 0
	for it in w.boat.get_loose_items():
		if (it as Item).item_id == "spear_bundle" and bundles == 0:
			p.pick_up(it)
			p.held_item().call("use_item", p)
			bundles += 1
	check(gun.spare == mini(Balance.SPEAR_START_SPARE + Balance.SPEAR_BUNDLE, Balance.SPEAR_MAX_SPARE), "spear bundle loads the quiver (%d spare)" % gun.spare)
	p.select_slot(p.slots.find(gun))
	# Go dive: reel a piece of scrap from 7 m away in open water.
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(p)
	for i in 60:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	var reef := w.location as ReefSite
	var spot := Vector3(0.0, reef.height_at(0.0, -2.0) + 5.0, -2.0)
	p.teleport(spot, 0.0)
	await wait(0.3)
	var duck := ItemDB.create_item("rubber_duck", GameState.rng)
	w.location.items_root.add_child(duck)
	duck.global_position = p.camera.global_position + Vector3(0, -0.3, -7.0)
	duck.freeze = true
	await wait(0.2)
	aim_at(duck.global_position)
	gun.use_item(p)
	var reeled := false
	for i in 30:
		await wait(0.2)
		if p.slots.has(duck):
			reeled = true
			break
	check(reeled, "speared duck reeled into your hands")
	check(not gun.loaded, "gun needs a reload after the shot")
	await wait(Balance.SPEAR_RELOAD + 0.3)
	check(gun.loaded, "reloads itself")

	print("-- spear gun: shark")
	p.select_slot(p.slots.find(gun))
	Dev.monsters = true
	var s := reef.spawn_shark(true)
	await wait(0.2)
	s.global_position = p.camera.global_position + Vector3(0, 0, -9.0)
	s.set_physics_process(false)
	await wait(0.1)
	aim_at(s.global_position)
	gun.use_item(p)
	await wait(1.0)
	check(s.health < 100.0, "spear hurts the shark (hp %d)" % int(s.health))
	s.set_physics_process(true)
	await wait(0.2)
	check(s.state == Shark.S.RETREAT or s.state == Shark.S.DEAD, "shark backs off after being speared")
	s.health = 10.0
	s.on_speared(Balance.SPEAR_DAMAGE, Vector3.FORWARD)
	check(s.state == Shark.S.DEAD, "enough spears kill it")
	w.dev_remove_monsters()

	print("-- spear gun: moray")
	var e := reef._eels[0] as Eel
	p.teleport(e.den_mouth + e.den_dir * 6.5 - Vector3(0, 1.4, 0), 0.0)
	Dev.god_mode = true
	await wait(2.0)
	await wait(Balance.SPEAR_RELOAD)
	print("     eel: ", e.get_inspect_text())
	aim_at(e._chain[0])
	gun.use_item(p)
	await wait(0.8)
	check(e._stun > 0.0, "speared moray hides (stun %.1f s)" % e._stun)
	_finish()


func _finish() -> void:
	print("\nSHOP TEST %s %s" % ["PASSED" if fails.is_empty() else "FAILED:", "" if fails.is_empty() else str(fails)])
	get_tree().quit()
