extends Node
## Co-op puppet test for the Blue Hole: builds the cave, starts a dive, then makes a client-style
## copy of every monster/hazard (Location.net_build_creature) and drives it from the original's
## net_state() for a few seconds, plus the one-off events (mine blast, stalactite, roars, collapse).
## Catches script errors in the client paths without needing two processes and two caves.
## Run: godot --headless --path . res://tests/puppet_test.tscn

var main: Node
var fails: Array = []


func check(cond: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if cond else "FAIL", what])
	if not cond:
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	main.start_game(false)
	await wait(0.5)
	var w: World = main.world
	Dev.fast_bell = true
	Dev.god_mode = true
	w.dev_sail("cave")
	var t := 0.0
	while not (w.location is CaveSite and not w.is_busy()) and t < 900.0:
		await wait(0.5)
		t += 0.5
	check(w.location is CaveSite, "sailed to the Blue Hole (%.0fs)" % t)
	w.dev_teleport("bell")
	await wait(0.3)
	w.bell._lever_use(w.player)
	await wait(1.0)
	var site := w.location as CaveSite
	var originals: Array = []
	for c in site.creatures_root.get_children():
		if c.has_method("net_spawn_args") and not c.is_queued_for_deletion():
			originals.append(c)
	var kinds := {}
	for c in originals:
		kinds[c.get_script().get_global_name()] = true
	print("     creatures: %s" % ", ".join(PackedStringArray(kinds.keys())))
	check(kinds.has("Olm") and kinds.has("SeaMine") and kinds.has("FallingStalactite"), "olms, mines and stalactites are out")
	# Pretend to be a client from here on (only creatures look at this; keep the rest quiet).
	Voice.mic_enabled = false
	w.coop.set_physics_process(false)
	w.player.set_physics_process(false)
	Net.mode = Net.Mode.CLIENT
	var pairs: Array = []
	for c in originals:
		var clone := site.net_build_creature(c.get_script().get_global_name(), c.call("net_spawn_args"))
		if clone != null:
			pairs.append([c, clone])
	check(pairs.size() == originals.size(), "built a client copy of every one (%d)" % pairs.size())
	for f in 90:
		for pr in pairs:
			var o: Node = pr[0]
			var cl: Node = pr[1]
			if is_instance_valid(o) and is_instance_valid(cl) and o.has_method("net_state"):
				cl.call("net_apply", o.call("net_state"))
		await get_tree().physics_frame
	var far := 0
	for pr in pairs:
		var o3: Node3D = pr[0]
		var c3: Node3D = pr[1]
		if is_instance_valid(o3) and is_instance_valid(c3) and o3.has_method("net_state") and o3.global_position.distance_to(c3.global_position) > 1.0:
			far += 1
			print("     %s copy is %.1f m off" % [o3.name, o3.global_position.distance_to(c3.global_position)])
	check(far == 0, "copies sit where the originals are")
	# One-off events on the copies.
	for pr in pairs:
		var cl2: Node = pr[1]
		if not cl2.has_method("net_event"):
			continue
		match cl2.get_script().get_global_name():
			"Olm":
				cl2.call("net_event", "roar", [4.0, 1.3])
				cl2.call("net_event", "chomp", [(cl2 as Node3D).global_position])
			"Angler":
				cl2.call("net_event", "hurt", [])
			"FallingStalactite":
				cl2.call("net_event", "trigger", [])
	var mine_done := false
	for pr in pairs:
		if pr[1] is SeaMine and not mine_done:
			(pr[1] as SeaMine).net_event("boom", [])
			mine_done = true
	check(mine_done, "a copied mine went off")
	# A collapse as the clients see it.
	var pi := -1
	for i in site.cave.passages.size():
		var ps: Dictionary = site.cave.passages[i]
		if not ps["collapsed"] and float(ps["len"]) >= 6.0 and ps["kind"] != "shaft" and site.cave.connected_without(i):
			var spot := site.cave.plug_spot(i, 0.5)
			if not spot.is_empty():
				pi = i
				site.net_event("collapse", [i, 0.5, true, spot, 1234])
				break
	check(pi != -1 and site.cave.passages[pi]["collapsed"], "a mirrored collapse sealed passage %d" % pi)
	for f2 in 120:
		await get_tree().physics_frame
	Net.mode = Net.Mode.OFFLINE
	print("PUPPET TEST %s" % ("PASSED" if fails.is_empty() else "FAILED"))
	await wait(0.5)
	get_tree().quit(0 if fails.is_empty() else 1)
