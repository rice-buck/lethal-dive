extends Node
## Three sharks: each stays in its own territory, only one hunts you at a time, and a shark gives
## up when you leave its territory. Run: godot --headless --path . res://tests/sharks_test.tscn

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
	Dev.god_mode = true
	Dev.monsters = true
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 60:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	var r := w.location as ReefSite
	check(r.shark_homes.size() == 3, "three shark territories")
	var sharks: Array = []
	for i in 3:
		sharks.append(r.spawn_territory_shark(i))
	await wait(0.5)
	# Territories don't overlap.
	var apart := true
	for i in 3:
		for j in range(i + 1, 3):
			var a: Vector3 = r.shark_homes[i]
			var b: Vector3 = r.shark_homes[j]
			if Vector2(a.x - b.x, a.z - b.z).length() < Balance.SHARK_TERRITORY_R * 2.0:
				apart = false
	check(apart, "territories don't overlap")

	# Patrol for a while (diver parked safely in the bell): each shark stays home.
	var max_out := [0.0, 0.0, 0.0]
	for t in 60:
		await wait(0.25)
		for i in 3:
			var s := sharks[i] as Shark
			var d := Vector2(s.global_position.x - s.home.x, s.global_position.z - s.home.z).length()
			max_out[i] = maxf(max_out[i], d)
	print("     furthest from home while patrolling: ", max_out)
	check(max_out.max() < Balance.SHARK_TERRITORY_R + 8.0, "patrolling sharks stay in their territory")

	# Swim into territory 1 (open water): only one shark should hunt.
	var h0: Vector3 = r.shark_homes[0]
	var spot := Vector3(h0.x, r.height_at(h0.x, h0.z) + 7.0, h0.z)
	var s0 := sharks[0] as Shark
	s0.global_position = spot + Vector3(14, 0, 0)
	w.player.teleport(spot, 0.0)
	var hunters_max := 0
	var s0_hunted := false
	for t in 40:
		await wait(0.25)
		w.player.health = 100.0
		var n := 0
		for s in sharks:
			var sh := s as Shark
			if sh.state in [Shark.S.CIRCLE, Shark.S.CHASE, Shark.S.TELEGRAPH, Shark.S.CHARGE]:
				n += 1
		hunters_max = maxi(hunters_max, n)
		if s0.state != Shark.S.PATROL:
			s0_hunted = true
	check(s0_hunted, "the territory's shark comes for you")
	check(hunters_max <= 1, "never more than one shark hunting at once (max %d)" % hunters_max)
	# Leave its territory: it should give up and head home.
	var h1: Vector3 = r.shark_homes[1]
	w.player.teleport(Vector3(h1.x, r.height_at(h1.x, h1.z) + 7.0, h1.z), 0.0)
	s0._enter(Shark.S.CHASE)
	await wait(1.0)
	check(s0.state == Shark.S.RETREAT or s0.state == Shark.S.PATROL, "shark 1 gives up when you leave its territory (%s)" % Shark.S.keys()[s0.state])
	print("\nSHARKS TEST %s %s" % ["PASSED" if fails.is_empty() else "FAILED:", "" if fails.is_empty() else str(fails)])
	get_tree().quit()
