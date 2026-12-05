extends Node
## Co-op test: two copies of the game talking over the network on one machine.
## Run the host and the client at the same time (two processes):
##   NET_ROLE=host   godot --headless --path . res://tests/net_test.tscn
##   NET_ROLE=client godot --headless --path . res://tests/net_test.tscn
## The host drives a full dive with the client aboard and checks what it sees of the client;
## the client checks it sees everything the host does.

const PORT := 24171

var main: Node
var fails: Array = []
var role := "host"


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   [%s] %s" % [role, what])
	else:
		print("  FAIL [%s] %s" % [role, what])
		fails.append(what)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


## Wait until cond() is true (or time runs out). Returns whether it became true.
func until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if bool(cond.call()):
			return true
		await wait(0.1)
		t += 0.1
	return false


func _ready() -> void:
	role = OS.get_environment("NET_ROLE")
	if role == "":
		role = "host"
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	Net.set_my_name("Hosty" if role == "host" else "Clienty")
	if role == "host":
		await _host()
	else:
		await _client()
	print("%s TEST %s" % [role.to_upper(), "PASSED" if fails.is_empty() else "FAILED: %s" % ", ".join(PackedStringArray(fails))])
	await wait(1.0)
	get_tree().quit(0 if fails.is_empty() else 1)


# ------------------------------------------------------------------ host

func _host() -> void:
	check(Net.host_ip(PORT), "hosting on port %d" % PORT)
	main.start_game(false)
	await wait(0.5)
	var w: World = main.world
	Dev.fast_bell = true
	Dev.god_mode = false
	check(await until(func() -> bool: return Net.peers.size() == 2, 90.0), "a client joined")
	var cid := 0
	for id in Net.peers:
		if int(id) != 1:
			cid = int(id)
	check(Net.peer_name(cid) == "Clienty", "client's name came through")
	var box := {}
	check(await until(func() -> bool:
		box["p"] = w.coop.puppets.get(cid, null)
		return box["p"] != null and (box["p"] as Player)._net_has, 30.0), "the client's diver shows up on the host")
	var pup: Player = box.get("p", null)
	if pup == null:
		return
	check(pup.global_position.distance_to(w.boat_spawn(cid)) < 3.0, "client stands at its own spot on deck")
	check(GameState.crew == 2 and GameState.quota > Balance.START_QUOTA, "quota scaled for 2 divers ($%d)" % GameState.quota)

	# An item for the client to pick up.
	var it := ItemDB.create_item("pocket_watch", GameState.rng)
	w.boat.loose_root.add_child(it)
	it.global_position = w.boat_spawn(cid) + Vector3(0, 0.6, -1.2)
	print("     host spawned %s uid %d" % [it.display_name, it.uid])
	check(await until(func() -> bool: return pup.has_item(it), 30.0), "client picked the item up (host's copy agrees)")
	check(await until(func() -> bool: return w.bell.stowed.has(it), 30.0), "client stowed it in the bell")

	# Both in the bell, then dive.
	check(await until(func() -> bool: return w.coop.who_is_loading() == "", 60.0), "client finished loading")
	w.dev_teleport("bell")
	check(await until(func() -> bool: return w.bell.is_point_inside(pup.global_position + Vector3(0, 0.9, 0)), 30.0), "client is in the bell")
	w.bell._lever_use(w.player)
	check(GameState.dive_active, "dive started")
	check(await until(func() -> bool: return w.bell.bell_state == DivingBell.BellState.BOTTOM, 60.0), "bell reached the bottom")
	# A monster for the client to see, and a hit for the client to feel.
	var shark := (w.location as ReefSite).spawn_shark(false)
	await wait(1.0)
	check(w.coop.cid_of(shark) != 0, "shark got a network id")
	w.coop.send_hit(cid, 12.0, "Test bite", pup.global_position + Vector3(1, 0, 0))
	check(await until(func() -> bool: return pup.health < Balance.MAX_HEALTH, 20.0), "client reports the damage back")
	await wait(1.5)
	w.bell.start_ascent()
	check(await until(func() -> bool: return w.bell.is_docked(), 60.0), "bell back on deck")
	await wait(0.5)
	check(w.boat.get_cargo_items().has(it), "the client's loot was unloaded to cargo")
	check(not pup.dead, "client survived (was inside the bell)")
	# The client dies on purpose: it should be revived on deck.
	check(await until(func() -> bool: return pup.dead, 40.0), "host saw the client die")
	check(await until(func() -> bool: return not pup.dead, 20.0), "host revived the client")
	await _host_phase2(w, cid, pup)
	# Wait for the client to finish its checks.
	await until(func() -> bool: return Net.peers.size() < 2, 60.0)


## Shopping from the client, then a shipwreck dive where the client dies and spectates.
func _host_phase2(w: World, cid: int, pup: Player) -> void:
	print("-- phase 2: shop, wreck, spectating")
	GameState.money = 500
	GameState.stats_changed.emit()
	check(await until(func() -> bool: return GameState.money == 480, 30.0), "the client's order was charged to the crew wallet")
	check(await until(func() -> bool: return not w.coop.crates.is_empty(), 60.0), "the drone dropped a crate")
	check(await until(func() -> bool:
		for c in w.coop.crates.values():
			if is_instance_valid(c) and (c as SupplyCrate).is_opened():
				return true
		return false, 40.0), "the client opened the crate")
	var box := {}
	check(await until(func() -> bool:
		for it in pup.get_items():
			if it is Flare and (it as Flare).lit:
				return true
		return false, 30.0), "the client lit a flare in its hand")
	await wait(2.0)
	w.dev_sail("wreck")
	check(await until(func() -> bool: return w.location is WreckSite and not w.is_busy(), 120.0), "sailed to the wreck")
	# Give the client time to build the ship, then wait for it to report in again.
	await wait(3.0)
	check(await until(func() -> bool: return w.coop.who_is_loading() == "", 300.0), "client finished loading the wreck")
	w.dev_teleport("bell")
	check(await until(func() -> bool: return pup.in_bell(), 60.0), "client is in the bell")
	w.bell._lever_use(w.player)
	check(await until(func() -> bool: return w.bell.bell_state == DivingBell.BellState.BOTTOM, 90.0), "bell at the bottom of the wreck site")
	var site := w.location as WreckSite
	check(site.divers.size() >= Balance.WRECK_DIVERS, "the haunted divers are out (%d)" % site.divers.size())
	check(site.mines.size() > 0, "the mines are moored (%d)" % site.mines.size())
	check(await until(func() -> bool: return is_instance_valid(pup) and pup.dead, 60.0), "the client died mid-dive")
	check(Net.peers.size() == 2, "client still connected")
	check(GameState.dive_active, "the dive goes on (the host is still alive)")
	await wait(8.0)
	w.bell.start_ascent()
	check(await until(func() -> bool: return w.bell.is_docked(), 90.0), "bell back on deck")
	check(await until(func() -> bool: return is_instance_valid(pup) and not pup.dead, 20.0), "the dead client woke up when the bell came home")
	box.clear()


# ------------------------------------------------------------------ client

func _client() -> void:
	await wait(3.0)    # let the host get going
	var joined := false
	Net.joined_game.connect(func(_s: Dictionary) -> void: joined = true)
	for attempt in 30:
		Net.join_ip("127.0.0.1:%d" % PORT)
		if await until(func() -> bool: return joined or Net.is_client() and Net.peers.size() > 0, 6.0):
			break
		await wait(1.0)
	check(await until(func() -> bool: return main.world != null, 120.0), "joined and built the host's world")
	var w: World = main.world
	if w == null:
		return
	await wait(1.0)
	check(w.location is ReefSite, "same dive site as the host")
	check(GameState.reef_seed != 0, "got the reef seed (%d)" % GameState.reef_seed)
	var host_pup: Player = w.coop.puppets.get(1, null)
	check(host_pup != null, "the host's diver is here")
	# Voice: a frame "from the host" should play from the host's diver.
	var pcm := PackedFloat32Array()
	pcm.resize(Voice.FRAME)
	for i in Voice.FRAME:
		pcm[i] = 0.3 * sin(TAU * 200.0 * float(i) / Voice.RATE)
	Voice._on_voice(1, [Voice._encode(pcm)])
	var sp: Dictionary = Voice._speakers.get(1, {})
	check(not sp.is_empty() and (sp["p3"] as Node).get_parent() == host_pup.head, "host's voice plays from the host's diver")
	check(Voice.is_speaking(1), "host shows as talking")
	Dev.god_mode = false
	# The item the host puts on deck.
	var box := {}
	check(await until(func() -> bool:
		for u in w.coop.items:
			var cand: Item = w.coop.items[u]
			if is_instance_valid(cand) and cand.is_scrap and cand.state == Item.State.WORLD and cand.get_parent() == w.boat.loose_root:
				box["it"] = cand
				return true
		return false, 40.0), "sees the item the host put on deck")
	var it: Item = box.get("it", null)
	if it == null:
		return
	print("     client sees %s uid %d value $%d" % [it.display_name, it.uid, it.value])
	w.coop.request("pick", [it.uid])
	check(await until(func() -> bool: return w.player.has_item(it), 10.0), "picked it up (host confirmed)")
	w.player.teleport(w.bell.global_position + Vector3(0.4, 0.15, 0.3), 0.0)
	await wait(0.5)
	w.player.drop_selected()
	check(await until(func() -> bool: return it.state == Item.State.STOWED and w.bell.stowed.has(it), 10.0), "dropped in the bell = stowed (mirrored)")
	check(await until(func() -> bool: return GameState.dive_active, 60.0), "the dive started here too")
	check(await until(func() -> bool: return w.bell.global_position.y < -5.0, 40.0), "the bell went down with me in it")
	check(w.bell.is_point_inside(w.player.global_position + Vector3(0, 0.9, 0)), "still inside the bell on the way down")
	check(await until(func() -> bool:
		for c in w.coop.creatures.values():
			if is_instance_valid(c) and c is Shark:
				return true
		return false, 20.0), "the host's shark appeared here")
	check(await until(func() -> bool: return w.player.health < Balance.MAX_HEALTH, 20.0), "felt the host's hit")
	check(await until(func() -> bool: return w.bell.is_docked() and not GameState.dive_active, 60.0), "dive over, bell home")
	check(await until(func() -> bool: return w.boat.get_cargo_items().has(it), 10.0), "loot shows on the cargo deck")
	check(await until(func() -> bool: return w.player.health >= Balance.MAX_HEALTH, 10.0), "patched up on deck")
	await wait(3.0)
	w.player.damage(999.0, "Test death")
	check(w.player.dead, "died")
	check(await until(func() -> bool: return not w.player.dead, 20.0), "woke up on deck")
	check(w.boat.contains_point(w.player.global_position), "back on the boat")
	await _client_phase2(w)
	main.quit_to_menu()


func _client_phase2(w: World) -> void:
	print("-- phase 2: shop, wreck, spectating")
	check(await until(func() -> bool: return GameState.money == 500, 20.0), "sees the crew wallet ($500)")
	w.coop.request("buy", [["flare", "flare", "flare"], 20])
	check(await until(func() -> bool: return GameState.money == 480, 10.0), "my order went through ($480 left)")
	var box := {}
	check(await until(func() -> bool:
		for c in w.coop.crates.values():
			if is_instance_valid(c):
				box["crate"] = c
				return true
		return false, 60.0), "the crate landed here too")
	if not box.has("crate"):
		return
	await wait(1.0)
	w.coop.request("ia", [(box["crate"] as SupplyCrate)._ia.net_key()])
	check(await until(func() -> bool:
		var n := 0
		for it in w.coop.items.values():
			if is_instance_valid(it) and it is Flare and (it as Item).state == Item.State.WORLD:
				n += 1
				box["flare"] = it
		return n >= 3, 20.0), "the crate spilled 3 flares here too")
	if not box.has("flare"):
		return
	var fl: Flare = box["flare"]
	w.coop.request("pick", [fl.uid])
	check(await until(func() -> bool: return w.player.has_item(fl), 10.0), "picked up a flare")
	w.player.selected = w.player.slots.find(fl)
	w.player._refresh_held()
	w.coop.request("sel", [w.player.selected])
	w.coop.request("use", [fl.uid, w.player.camera.global_transform])
	check(await until(func() -> bool: return fl.lit, 10.0), "lit it (host lit it, mirrored here)")
	check(await until(func() -> bool: return w.location is WreckSite and not w.is_busy(), 240.0), "sailed to the wreck with the host")
	await wait(2.0)
	w.player.teleport(w.bell.global_position + Vector3(0.4, 0.15, 0.3), 0.0)
	check(await until(func() -> bool: return GameState.dive_active, 90.0), "the wreck dive started")
	check(await until(func() -> bool:
		var nd := 0
		var nm := 0
		for c in w.coop.creatures.values():
			if not is_instance_valid(c):
				continue
			if c is HauntedDiver:
				nd += 1
			if c is SeaMine:
				nm += 1
		return nd >= Balance.WRECK_DIVERS and nm > 0, 60.0), "the host's haunted divers and mines are here too")
	check(await until(func() -> bool: return w.bell.global_position.y < w.bell.bottom_y + 1.0, 90.0), "bell at the bottom")
	w.player.damage(999.0, "Test death at the wreck")
	await wait(4.5)
	check(w.spectator.active, "spectating after dying mid-dive")
	check(w.spectator.target != null and w.spectator.target.peer_id == 1, "watching the host")
	check(await until(func() -> bool: return not w.player.dead, 120.0), "woke up on deck when the bell came home")
	check(not w.spectator.active, "spectating stopped")
