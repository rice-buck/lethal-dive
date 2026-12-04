extends Node
## The bell: you're healed when you come back up with it, and the lever sits where you put it
## (up while docked/rising, pulled down towards you while diving).
## Run: godot --headless --path . res://tests/bell_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	main.start_game(true)
	await wait(1.0)
	var w: World = main.world
	Dev.fast_bell = true
	Dev.monsters = false
	GameState.next_site = "reef"
	w.dev_sail("reef")
	await wait(1.0)
	while w._busy or w.location == null or w.location.location_id != "reef":
		await wait(0.2)
	var bell := w.bell
	await wait(0.5)
	var up := deg_to_rad(DivingBell.LEVER_UP)
	var down := deg_to_rad(DivingBell.LEVER_DOWN)
	check(absf(bell._lever.rotation.x - up) < 0.05, "docked: lever pushed up, away from you")
	w.dev_teleport("bell")
	await wait(0.3)
	bell._lever_use(w.player)
	await wait(0.4)
	check(absf(bell._lever.rotation.x - down) < 0.05, "lowering: lever pulled down towards you, and it stays there")
	for i in 200:
		await wait(0.2)
		if bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	check(absf(bell._lever.rotation.x - down) < 0.05, "on the bottom: still down")
	w.player.health = 35.0
	w.player.stamina = 0.2
	bell._lever_use(w.player)
	await wait(0.4)
	check(absf(bell._lever.rotation.x - up) < 0.05, "raising: lever pushed back up")
	for i in 300:
		await wait(0.2)
		if bell.bell_state == DivingBell.BellState.DOCKED:
			break
	await wait(0.3)
	check(bell.bell_state == DivingBell.BellState.DOCKED, "bell back on the boat")
	check(w.player.health == Balance.MAX_HEALTH, "healed to full on surfacing (%.0f)" % w.player.health)
	print("")
	print("BELL TEST: ALL PASSED" if fails.is_empty() else "BELL TEST: %d FAILED" % fails.size())
	get_tree().quit(1 if not fails.is_empty() else 0)
