extends Node
## Eel test: far = hidden, ~6 m = watching (no bite), close = strikes and bites.


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.3)
	var t0 := Time.get_ticks_msec()
	main.start_game(true)
	print("reef built in %d ms" % (Time.get_ticks_msec() - t0))
	await wait(1.0)
	var w: World = main.world
	var reef := w.location as ReefSite
	print("eels: %d   shelters: %d   pits: %d   rocks: %d" % [reef._eels.size(), reef._shelters.size(), reef._pits.size(), reef._rocks.size()])
	Dev.god_mode = false
	var e := reef._eels[0] as Eel
	w.player.teleport(e.den_mouth + e.den_dir * 20.0, 0.0)
	await wait(0.5)
	print("20 m: ", e.get_inspect_text())
	w.player.teleport(e.den_mouth + e.den_dir * 6.0 - Vector3(0, 0.9, 0), 0.0)
	w.player.health = 100.0
	await wait(1.0)
	print("6 m:  ", e.get_inspect_text(), "  hp ", w.player.health)
	w.player.teleport(e.den_mouth + e.den_dir * 2.2 - Vector3(0, 1.0, 0), 0.0)
	await wait(1.2)
	print("2 m:  ", e.get_inspect_text(), "  hp ", w.player.health)
	var bit_close := w.player.health < 100.0
	# Provoked from outside strike range: hang around 3.6 m out and it should come out after you.
	var e2 := reef._eels[1] as Eel
	w.player.teleport(e2.den_mouth + e2.den_dir * 3.6 + Vector3(0, 0.3, 0), 0.0)
	w.player.health = 100.0
	var seen := {}
	var max_out := 0.0
	for i in 40:
		await wait(0.25)
		seen[e2.get_inspect_text().split(" (")[0]] = true
		max_out = maxf(max_out, e2._out_len)
		if w.player.health < 100.0:
			break
	print("3.6 m: states=%s max_out=%.1f hp=%.0f" % [seen.keys(), max_out, w.player.health])
	print("RESULT eel bit=%s  provoked-chase bit=%s" % [bit_close, w.player.health < 100.0])
	get_tree().quit()
