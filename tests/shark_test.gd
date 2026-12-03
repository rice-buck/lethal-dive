extends Node
## Shark behaviour test: open water (should bite) vs inside a Spine tunnel (should give up).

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

	# Inside a tunnel.
	var zones := reef.dev_zones()
	var entrance: Vector3 = zones["The Spine (tunnel)"]
	var inside := entrance + Vector3(8.0, 0.0, 0.0)
	w.player.teleport(inside, 0.0)
	await wait(0.5)
	print("tunnel: player zone=%s pos=%s" % [reef.zone_at(w.player.global_position), w.player.global_position])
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
	print("tunnel: hp=%.0f  states seen=%s  final=%s" % [w.player.health, seen.keys(), s2.get_inspect_text().replace("\n", " | ")])
	print("RESULT open-water bites %d/4, tunnel safe=%s" % [open_bites, w.player.health >= 100.0])
	get_tree().quit()
