extends Node
## Shark behaviour test: open water (should bite), fleeing in the open (should get caught), inside a shelter cave (should give up).

var main: Node


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.3)
	main.start_game(true)
	await wait(1.0)
	var w: World = main.world
	Dev.god_mode = true
	Dev.fast_bell = true
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 40:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	var reef := w.location as ReefSite

	var open_bites := 0
	for trial in 4:
		var spot := Vector3(-8.0 + trial * 5.0, reef.height_at(-8.0 + trial * 5.0, -2.0) + 4.0, -2.0)
		w.player.teleport(spot, 0.0)
		await wait(0.3)
		var s := reef.spawn_shark(true)
		await wait(0.5)
		var hp := w.player.health
		Dev.god_mode = false
		w.player.health = 100.0
		s.force_charge()
		var bit := false
		for i in 30:
			await wait(0.2)
			if w.player.health < 100.0:
				bit = true
				break
		print("open water trial %d: bite=%s  state=%s" % [trial, bit, s.get_inspect_text().replace("\n", " | ")])
		if bit:
			open_bites += 1
		Dev.god_mode = true
		w.player.health = 100.0
		w.dev_remove_monsters()
		await wait(0.3)

	# Fleeing: swim in a straight line above the maze at normal and sprint swim speed.
	for speed in [Balance.SWIM_SPEED, Balance.SWIM_SPEED * Balance.SWIM_SPRINT_MULT]:
		var start := Vector3(-20.0, reef.height_at(-20.0, -60.0) + 9.0, -60.0)
		w.player.teleport(start, 0.0)
		await wait(0.3)
		var sf := reef.spawn_shark(true)
		await wait(0.5)
		Dev.god_mode = false
		w.player.health = 100.0
		var t := 0.0
		var caught_at := -1.0
		while t < 22.0:
			await get_tree().physics_frame
			var dt := get_physics_process_delta_time()
			t += dt
			var p := w.player.global_position + Vector3(0.0, 0.0, speed * dt)
			p.y = maxf(p.y, reef.height_at(p.x, p.z) + 7.0)
			w.player.global_position = p
			w.player.velocity = Vector3.ZERO
			if int(t * 60.0) % 120 == 0:
				print("   t=%.0f d=%.1f %s" % [t, sf.global_position.distance_to(w.player.global_position), sf.get_inspect_text().split("\n")[0]])
			if w.player.health < 100.0:
				caught_at = t
				break
		print("flee %.1f m/s: caught=%s after %.1fs  final=%s" % [speed, caught_at >= 0.0, caught_at, sf.get_inspect_text().split("\n")[0]])
		Dev.god_mode = true
		w.player.health = 100.0
		w.dev_remove_monsters()
		await wait(0.3)

	# Inside a shelter cave.
	var zones := reef.dev_zones()
	var inside: Vector3 = zones["Shelter (cave)"]
	w.player.teleport(inside, 0.0)
	await wait(0.5)
	print("cave: player zone=%s pos=%s" % [reef.zone_at(w.player.global_position), w.player.global_position])
	var s2 := reef.spawn_shark(false)
	s2.global_position = inside + Vector3(0, 6.0, 10.0)
	await wait(0.3)
	Dev.god_mode = false
	w.player.health = 100.0
	s2.force_charge()
	var seen: Dictionary = {}
	for i in 60:
		await wait(0.25)
		seen[s2.get_inspect_text().split("\n")[0].split(" (")[0]] = true
	print("cave: hp=%.0f  states seen=%s  final=%s" % [w.player.health, seen.keys(), s2.get_inspect_text().replace("\n", " | ")])
	print("RESULT open-water bites %d/4, cave safe=%s" % [open_bites, w.player.health >= 100.0])
	get_tree().quit()
