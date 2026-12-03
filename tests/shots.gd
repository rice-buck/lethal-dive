extends Node
## Renders screenshots of key views (needs a real renderer, not --headless).
## SHOT_SET env: "all" (default), "reef", "diver".

var main: Node
var out_dir := ""
var w: World


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir + "/" + name + ".png")
	print("shot ", name)


func look(pos: Vector3, target: Vector3) -> void:
	var p := w.player
	var dir := (target - pos - Vector3(0, 1.55, 0)).normalized()
	p.teleport(pos, atan2(-dir.x, -dir.z))
	p.head.rotation.x = asin(clampf(dir.y, -0.99, 0.99))
	p._pitch = p.head.rotation.x


func _ready() -> void:
	out_dir = OS.get_environment("SHOT_DIR")
	if out_dir == "":
		out_dir = "/tmp/shots"
	var set_name := OS.get_environment("SHOT_SET")
	if set_name == "":
		set_name = "all"
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	main.start_game(true)
	Dev.inspector = false
	await wait(2.5)
	w = main.world
	Dev.god_mode = true
	Dev.monsters = false
	main.hud.visible = false

	if set_name == "debug":
		w.player.head.rotation.x = -1.35
		w.player._pitch = -1.35
		await wait(0.5)
		await shot("90_both")
		w.player.rig.arms_root.visible = false
		await wait(0.2)
		await shot("91_no_arms")
		w.player.rig.arms_root.visible = true
		w.player.rig.body_pivot.visible = false
		await wait(0.2)
		await shot("92_no_body")
		get_tree().quit()
		return

	if set_name == "ov":
		Dev.fast_bell = true
		w.dev_teleport("bell")
		await frames(2)
		w.bell._lever_use(w.player)
		while w.bell.bell_state != DivingBell.BellState.BOTTOM:
			await frames(4)
		for sd in [20261202, 4242]:
			GameState.reef_seed = sd
			w._load_location("reef")
			await frames(3)
			var ro := w.location as ReefSite
			var ep := Vector3(10.0, -12.0, -8.0)
			look(ep - Vector3(0, 1.55, 0), Vector3(14.0, ro.height_at(14.0, -30.0), -30.0))
			await frames(12)
			await shot("90_ov_%d" % sd)
			var dz: Vector3 = ro.dev_zones()["Coral Maze"]
			look(dz - Vector3(0, 1.55, 0) + Vector3(0, -2.0, 0), dz + Vector3(8, -4, -8))
			await frames(12)
			await shot("91_maze_%d" % sd)
		get_tree().quit()
		return

	if set_name == "under":
		Dev.fast_bell = true
		w.dev_teleport("bell")
		await frames(2)
		w.bell._lever_use(w.player)
		while w.bell.bell_state != DivingBell.BellState.BOTTOM:
			await frames(4)
		var ru := w.location as ReefSite
		var lp := Vector3(ru.BELL_XZ.x + 6.0, ReefSite.LANDING_Y + 3.0, ru.BELL_XZ.y + 14.0)
		look(lp, Vector3(0, -2.0, 0))
		await frames(20)
		await shot("80_boat_from_below")
		get_tree().quit()
		return

	if set_name == "p6swim":
		Dev.fast_bell = true
		w.dev_teleport("bell")
		await frames(2)
		w.bell._lever_use(w.player)
		while w.bell.bell_state != DivingBell.BellState.BOTTOM:
			await frames(4)
		var r7 := w.location as ReefSite
		var sp7: Vector3 = r7.dev_zones()["Coral Maze"]
		look(sp7 - Vector3(0, 1.55, 0), sp7 + Vector3(0, -0.5, -6.0))
		await frames(3)
		w.player.set_physics_process(false)
		w.player.mode = Player.Mode.SWIM
		for ph in [0.0, 1.6, 3.2, 4.7]:
			for i in 25:
				w.player.velocity = w.player.global_transform.basis.z * 3.0
				await frames(1)
			w.player.rig._stroke = ph
			await frames(2)
			await shot("74_back_%d" % int(ph * 10))
		get_tree().quit()
		return

	if set_name == "p6":
		# Bell door open on deck, shut on the way down (from inside), back-swim arms, a moray coming out.
		var bz := w.bell.global_position
		look(bz + Vector3(1.6, -0.2, -5.5) , bz + Vector3(0, 1.3, -1.8))
		await frames(8)
		await shot("70_bell_door_open")
		w.dev_teleport("bell")
		await frames(2)
		w.bell._lever_use(w.player)
		await frames(20)
		var bz2 := w.bell.global_position
		look(bz2 + Vector3(-0.2, 0.0, 0.9), bz2 + Vector3(0.0, 1.5, -1.8))
		while w.bell.global_position.y > Balance.WATER_Y - 8.0 and w.bell.bell_state == DivingBell.BellState.DESCENDING:
			await frames(2)
		bz2 = w.bell.global_position
		look(bz2 + Vector3(-0.2, 0.0, 0.9), bz2 + Vector3(0.0, 1.5, -1.8))
		await frames(4)
		await shot("71_door_shut_descending")
		while w.bell.bell_state != DivingBell.BellState.BOTTOM:
			await frames(4)
		await frames(20)
		var r6 := w.location as ReefSite
		var sp6: Vector3 = r6.dev_zones()["Coral Maze"]
		look(sp6 - Vector3(0, 1.55, 0), sp6 + Vector3(0, -0.5, -6.0))
		await frames(3)
		w.player.set_physics_process(false)
		w.player.mode = Player.Mode.SWIM
		for i in 30:
			w.player.velocity = w.player.global_transform.basis.z * 3.0
			await frames(1)
		await shot("72_swim_backward")
		for i in 30:
			w.player.velocity = -w.player.global_transform.basis.z * 3.0
			await frames(1)
		await shot("73_swim_forward")
		w.player.velocity = Vector3.ZERO
		w.player.set_physics_process(true)
		Dev.monsters = true
		await _eel_shots(r6)
		get_tree().quit()
		return

	if set_name == "scrapfilter":
		await _scrapfilter_shots()
		get_tree().quit()
		return

	if set_name == "filter":
		await _filter_shots()
		get_tree().quit()
		return

	if set_name == "wreck":
		await _wreck_shots()
		get_tree().quit()
		return

	if set_name == "shop":
		# Phase 5: drone bringing a crate, the crate on the pad, gear in hand, headlamp in the dark.
		Dev.fast_bell = false
		w.delivery.order(["spear_gun", "flippers", "headlamp_pro", "tank_95"])
		w.delivery._t = Balance.DRONE_LAUNCH_DELAY
		var pad := w.boat.pad_position()
		look(pad + Vector3(4.5, 0.0, 6.0), pad + Vector3(0, 3.0, 0))
		while w.delivery.state != Delivery.S.LANDING:
			await frames(2)
		await frames(4)
		await shot("60_drone_landing")
		while w.delivery.state == Delivery.S.LANDING:
			await frames(2)
		await frames(12)
		look(pad + Vector3(2.2, 0.0, 2.6), pad + Vector3(0, 0.3, 0))
		await frames(6)
		main.hud.visible = true
		await shot("61_crate_on_pad")
		for c in w.boat.get_children():
			if c is SupplyCrate:
				(c as SupplyCrate).open()
		await frames(30)
		await shot("62_crate_opened")
		main.hud.visible = false
		for id in ["flippers", "tank_95", "headlamp_pro"]:
			var g := ItemDB.create_item(id, GameState.rng)
			w.player.give_item(g)
			w.player.equip(g as Gear)
		w.dev_give("spear_gun")
		look(Vector3(0, Boat.DECK_Y, 6.0), Vector3(0, Boat.DECK_Y + 1.4, -6.0))
		await frames(10)
		await shot("63_spear_gun_held")
		w.player.head.rotation.x = -1.3
		w.player._pitch = -1.3
		await frames(6)
		await shot("64_pro_fins")
		Dev.fast_bell = true
		w.dev_teleport("bell")
		await frames(2)
		w.bell._lever_use(w.player)
		while w.bell.bell_state != DivingBell.BellState.BOTTOM:
			await frames(4)
		var r := w.location as ReefSite
		var dz: Vector3 = r.dev_zones()["The Drop-off"]
		look(dz - Vector3(0, 1.55, 0) + Vector3(-6, -14, 0), dz + Vector3(-30, -24, 0))
		w.player.toggle_lamp()
		await frames(10)
		await shot("65_headlamp_dropoff")
		var duck := ItemDB.create_item("rubber_duck", GameState.rng)
		w.location.items_root.add_child(duck)
		duck.global_position = w.player.camera.global_position - w.player.camera.global_transform.basis.z * 9.0
		duck.freeze = true
		w.player.select_slot(0)
		(w.player.held_item() as SpearGun).use_item(w.player)
		await frames(3)
		await shot("66_spear_shot")
		get_tree().quit()
		return

	if set_name == "all" or set_name == "screens":
		# Wheelhouse status CRT, the terminal computer, the terminal UI, the bell's little screen.
		look(Vector3(0.3, Boat.DECK_Y, -6.0), Vector3(0, Boat.DECK_Y + 2.0, -10.0))
		await frames(25)
		await shot("20_wheelhouse_screen")
		look(Vector3(-1.2, Boat.DECK_Y, -7.3), Vector3(-2.5, Boat.DECK_Y + 1.35, -7.5))
		await frames(25)
		await shot("21_terminal_computer")
		main.hud.visible = true
		w.open_terminal()
		await frames(5)
		var term := main.hud._modal as TerminalUI
		term._on_submit("store")
		await frames(30)
		await shot("22_terminal_ui")
		term.closed.emit()
		main.hud.visible = false
		w.dev_teleport("bell")
		var bz := w.bell.global_position
		look(bz + Vector3(0, 0.0, -0.6), bz + Vector3(0, 2.2, 1.75))
		await frames(25)
		await shot("23_bell_screen")
		if set_name == "screens":
			get_tree().quit()
			return

	if set_name == "all" or set_name == "diver":
		w.dev_give("dad_mug")
		look(Vector3(-1.5, 1.6, 4.0), Vector3(0, 2.5, 12.9))
		await wait(1.0)
		await shot("30_hold_item_deck")
		w.player.drop_selected()
		w.dev_give("toilet")
		await wait(0.6)
		await shot("31_two_handed")
		w.player.drop_selected()
		w.player.head.rotation.x = -1.35
		w.player._pitch = -1.35
		await wait(0.5)
		await shot("32_look_down_deck")

	Dev.fast_bell = true
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 40:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	var reef := w.location as ReefSite

	if set_name == "eel":
		Dev.monsters = true
		await _eel_shots(reef)
		get_tree().quit()
		return

	if set_name == "all" or set_name == "diver":
		var sp: Vector3 = reef.dev_zones()["Coral Maze"]
		look(sp, sp + Vector3(0, -1.5, -10))
		w.player.set_physics_process(false)
		w.player.mode = Player.Mode.SWIM
		w.player.velocity = -w.player.global_transform.basis.z * 4.0
		await wait(0.9)
		await shot("33_swim_arms")
		w.player.head.rotation.x = -1.3
		await wait(0.6)
		await shot("34_swim_look_down")
		w.player.velocity = Vector3.ZERO
		w.player.head.rotation.x = -0.15
		w.player._pitch = -0.15
		await wait(1.2)
		await shot("36_treading_water")
		w.player.rig.force_watch = true
		await frames(40)
		await shot("37_watch")
		w.player.rig.force_watch = false
		w.player.set_physics_process(true)
		main.hud.visible = true
		Dev.god_mode = false
		w.player.health = 12.0
		w.player.stamina = 0.45
		w.player._stam_delay = 5.0
		await wait(0.6)
		await shot("39_hud_hurt_stamina")
		w.player.health = 100.0
		Dev.god_mode = true
		main.hud.visible = false
		Dev.monsters = true
		await _eel_shots(reef)
		Dev.monsters = false

	if set_name == "all" or set_name == "reef":
		var views := [
			["40_maze_overview", Vector3(0, -9.0, -18.0), Vector3(10, -22.0, -50.0)],
			["41_maze_channel", Vector3(-20, 0, -30), Vector3(-20, 0, -45)],
			["42_maze_top", Vector3(30, 0, -20), Vector3(40, 0, -35)],
			["43_landing_from_bell", Vector3(0, -21.5, 5.0), Vector3(0, -24.0, -15.0)],
		]
		for v in views:
			var a: Vector3 = v[1]
			var b: Vector3 = v[2]
			if a.y == 0.0:
				a.y = reef.height_at(a.x, a.z) + 2.2
				b.y = reef.height_at(b.x, b.z) + 1.0
			look(a, b)
			await wait(1.0)
			await shot(str(v[0]))
		var zones := reef.dev_zones()
		var i := 50
		for zn in zones.keys():
			var zp: Vector3 = zones[zn]
			var fwd := Vector3(0, -0.3, -1)
			match str(zn):
				"The Drop-off":
					fwd = Vector3(-1, -0.45, 0)
				"Kelp Forest":
					fwd = Vector3(0.2, 0.25, 1)
				"The Sunken Sloop":
					var sl := Vector3(reef.SLOOP.x, reef.height_at(reef.SLOOP.x, reef.SLOOP.y) + 1.0, reef.SLOOP.y)
					zp = sl + Vector3(9, 4.5, 6)
					fwd = (sl - zp + Vector3(0, 1.55, 0)).normalized()
				"The Great Arch":
					fwd = Vector3(0, 0.15, -1)
				"The Sinkholes":
					fwd = Vector3(0.3, -0.8, -0.5)
				"Eel den":
					var ed := reef._eels[0] as Eel
					zp = ed.den_mouth + ed.den_dir * 5.0 + Vector3(0, 2.5, 0)
					fwd = (ed.den_mouth - zp).normalized()
			look(zp - Vector3(0, 1.55, 0), zp - Vector3(0, 1.55, 0) + fwd * 10.0)
			await wait(0.9)
			await shot("%02d_%s" % [i, str(zn).to_lower().replace(" ", "_").replace("(", "").replace(")", "")])
			i += 1
	print("SHOTS DONE")
	get_tree().quit()


## Side-on view of a moray den down the channel, then provoke it.
func _eel_shots(reef: ReefSite) -> void:
	var best: Eel = reef._eels[0]
	var best_pos := Vector3.ZERO
	var best_clear := -1.0
	var space := w.get_world_3d().direct_space_state
	for ee in reef._eels:
		var e := ee as Eel
		var side := e.den_dir.cross(Vector3.UP).normalized()
		for sgn in [-1.0, 1.0]:
			var cam := e.den_mouth + e.den_dir * 3.3 + side * 1.9 * float(sgn) + Vector3(0, 0.4, 0)
			var q := PhysicsRayQueryParameters3D.create(cam, e.den_mouth + e.den_dir * 0.6, Layers.WORLD)
			var hit := space.intersect_ray(q)
			var clear := 1.0 if hit.is_empty() else (hit["position"] as Vector3).distance_to(cam) / 4.0
			if clear > best_clear:
				best_clear = clear
				best = e
				best_pos = cam
	look(best_pos - Vector3(0, 1.55, 0), best.den_mouth + best.den_dir * 0.8 - Vector3(0, 1.45, 0))
	await frames(14)
	await shot("35_eel_watching")
	best._anger = 1.0
	best._cool = 0.0
	await frames(3)
	await shot("35b_eel_lunge")


func _wreck_shots() -> void:
	Dev.fast_bell = true
	ScreenFilter.set_enabled(OS.get_environment("SHOT_FILTER") != "")
	GameState.next_site = "wreck"
	w.dev_sail("wreck")
	await wait(1.0)
	while w._busy or not (w.location is WreckSite):
		await frames(5)
	await frames(10)
	w.dev_teleport("bell")
	await frames(2)
	w.bell._lever_use(w.player)
	while w.bell.bell_state != DivingBell.BellState.BOTTOM:
		await frames(4)
	await frames(10)
	for id in ["flippers", "tank_95", "headlamp_pro"]:
		var g := ItemDB.create_item(id, GameState.rng)
		if w.player.give_item(g):
			w.player.equip(g as Gear)
	var site := w.location as WreckSite
	var wr := site.wreck
	for dv in site.divers:
		(dv as HauntedDiver).set_physics_process(false)
		(dv as HauntedDiver).visible = false
	var d: HauntedDiver = site.divers[0]
	var G := func(lp: Vector3) -> Vector3: return wr.to_global(lp)
	print("ship: ", wr.ship_name, " rooms ", wr.rooms.size())
	# From the landing: the hull towering over the bell.
	var bz := w.bell.global_position
	look(bz + Vector3(4.0, 0.5, -4.0), bz + Vector3(-6.0, 12.0, -24.0) - Vector3(0, 1.55, 0))
	await frames(16)
	await shot("80_liner_from_landing")
	# Her bow, with the name.
	look(G.call(Vector3(Wreck.X0 + 2.0, 12.0, Wreck.HB + 16.0)), G.call(Vector3(Wreck.X0 + 6.0, 12.5, Wreck.HB)) - Vector3(0, 1.55, 0))
	await frames(16)
	await shot("81_bow_name")
	look(G.call(Vector3(Wreck.X0 - 30.0, 22.0, 30.0)), G.call(Vector3(Wreck.X0 + 30.0, 10.0, 0.0)) - Vector3(0, 1.55, 0))
	await frames(16)
	await shot("81b_bow_overview")
	# Along the boat deck, funnels and davits.
	var mx := (wr.deckhouse.x + wr.deckhouse.y) * 0.5
	look(G.call(Vector3(wr.deckhouse.x - 14.0, Wreck.S2_TOP + 6.0, 16.0)), G.call(Vector3(mx, Wreck.S1_TOP, 0.0)) - Vector3(0, 1.55, 0))
	await frames(16)
	await shot("82_boat_deck")
	# Stern with name + port.
	look(G.call(Vector3(Wreck.X1 - 6.0, 11.0, Wreck.HB + 15.0)), G.call(Vector3(Wreck.X1 - 12.0, 11.5, Wreck.HB)) - Vector3(0, 1.55, 0))
	await frames(16)
	await shot("83_stern_name")
	w.player.toggle_lamp()
	# Inside: find rooms by kind.
	var want := ["corridor", "cabin", "atrium", "boiler", "engine", "dining", "cargo"]
	var n := 84
	for kind in want:
		var ri := -1
		for i in wr.rooms.size():
			if wr.rooms[i]["kind"] == kind and not (wr.room_nodes[i] as Array).is_empty():
				ri = i
				break
		if ri == -1:
			continue
		var b: AABB = wr.rooms[ri]["box"]
		var a := Vector3(b.position.x + 0.9, b.position.y + 0.4, b.get_center().z)
		var t := Vector3(b.end.x - 0.5, b.position.y + 1.2, b.get_center().z + (0.0 if b.size.z < 3.0 else 1.0))
		if kind == "cabin":
			a = Vector3(b.get_center().x, b.position.y + 0.4, b.get_center().z - signf(b.get_center().z) * (b.size.z * 0.5 - 0.6))
			t = Vector3(b.get_center().x, b.position.y + 1.4, b.get_center().z + signf(b.get_center().z) * b.size.z * 0.5)
		elif kind == "atrium":
			a = Vector3(b.position.x + 1.0, b.position.y + 0.6, -6.5)
			t = Vector3(b.end.x - 1.0, b.position.y + 3.5, 1.0)
		look(G.call(a), G.call(t) - Vector3(0, 1.55, 0))
		await frames(14)
		await shot("%d_%s" % [n, kind])
		n += 1
	# The diver: walking (side), swimming, and aiming at you, in a corridor.
	var cr := -1
	for i in wr.rooms.size():
		if wr.rooms[i]["kind"] == "corridor":
			cr = i
			break
	var cb: AABB = wr.rooms[cr]["box"]
	d.visible = true
	var dpos: Vector3 = G.call(Vector3(cb.position.x + 6.0, cb.position.y + 1.1, cb.get_center().z))
	d.global_position = dpos
	d._yaw = wr.global_rotation.y + PI * 0.5
	d._vel = wr.global_transform.basis.x * -1.3
	d._t = 0.5
	for i in 40:
		d._walk_ph += 0.12
		d._animate(0.02)
		d._vel = wr.global_transform.basis.x * -1.3
	look(G.call(Vector3(cb.position.x + 1.0, cb.position.y + 0.3, cb.get_center().z)), dpos + Vector3(0, -1.1, 0))
	await frames(12)
	await shot("91_diver_walking")
	d.state = HauntedDiver.S.HUNT
	for i in 60:
		d._vel = wr.global_transform.basis.x * -3.5
		d._move_dir = d._vel.normalized()
		d._animate(0.03)
	await frames(6)
	await shot("92_diver_swimming")
	d.state = HauntedDiver.S.AIM
	d._aim_point = w.player.camera.global_position
	d._vel = Vector3.ZERO
	d._sees = true
	for i in 40:
		d._vel = Vector3.ZERO
		d._animate(0.05)
	await frames(6)
	await shot("93_diver_aiming")
	look(dpos + (d.global_transform.basis * Vector3(0.3, 0, -2.0)) - Vector3(0, 1.3, 0), dpos + Vector3(0, -0.5, 0))
	d._aim_point = w.player.camera.global_position
	for i in 20:
		d._animate(0.05)
	await frames(10)
	await shot("94_diver_close")
	# Scrap glinting in a dark room.
	var it := ItemDB.create_item("pocket_watch", GameState.rng)
	site.items_root.add_child(it)
	it.global_position = G.call(Vector3(cb.get_center().x + 4.0, cb.position.y + 0.5, cb.get_center().z))
	var it2 := ItemDB.create_item("brass_porthole", GameState.rng)
	site.items_root.add_child(it2)
	it2.global_position = G.call(Vector3(cb.get_center().x + 9.0, cb.position.y + 0.5, cb.get_center().z))
	d.visible = false
	w.player.toggle_lamp()
	look(G.call(Vector3(cb.get_center().x - 2.0, cb.position.y + 0.4, cb.get_center().z)), G.call(Vector3(cb.get_center().x + 8.0, cb.position.y + 1.0, cb.get_center().z)) - Vector3(0, 1.55, 0))
	await frames(30)
	await shot("95_scrap_glint")


func _filter_pair(name: String) -> void:
	ScreenFilter.set_enabled(true)
	await frames(6)
	await shot(name + "_filter")
	ScreenFilter.set_enabled(false)
	await frames(4)
	await shot(name + "_plain")
	ScreenFilter.set_enabled(true)


func _filter_shots() -> void:
	main.hud.visible = true
	# Boat deck.
	var bz := w.bell.global_position
	look(bz + Vector3(-3.0, 0.0, -6.0), bz + Vector3(0, 0.5, 0))
	await frames(20)
	await _filter_pair("95_deck")
	if OS.get_environment("SHOT_DECK_ONLY") != "":
		return
	# Reef.
	Dev.fast_bell = true
	w.dev_teleport("bell")
	await frames(2)
	w.bell._lever_use(w.player)
	while w.bell.bell_state != DivingBell.BellState.BOTTOM:
		await frames(4)
	await frames(10)
	var r := w.location as ReefSite
	var sp: Vector3 = r.dev_zones()["Coral Maze"]
	look(sp - Vector3(0, 1.55, 0), sp + Vector3(6, -2.0, -8.0))
	await frames(16)
	await _filter_pair("96_reef")
	if OS.get_environment("SHOT_QUICK") == "":
		w.player.rig.force_watch = true
		await frames(20)
		await _filter_pair("97_watch")
		w.player.rig.force_watch = false


## Scrap in the dark wreck, with and without the filter, plus the deck at 1080p for sharpness.
func _scrapfilter_shots() -> void:
	main.hud.visible = true
	var bz := w.bell.global_position
	look(bz + Vector3(-3.0, 0.0, -6.0), bz + Vector3(0, 0.5, 0))
	await frames(20)
	await _filter_pair("97_deck")
	Dev.fast_bell = true
	GameState.next_site = "wreck"
	w.dev_sail("wreck")
	await wait(1.0)
	while w._busy or not (w.location is WreckSite):
		await frames(5)
	await frames(10)
	w.dev_teleport("bell")
	await frames(2)
	w.bell._lever_use(w.player)
	while w.bell.bell_state != DivingBell.BellState.BOTTOM:
		await frames(4)
	await frames(10)
	var site := w.location as WreckSite
	var wr := site.wreck
	for dv in site.divers:
		(dv as HauntedDiver).set_physics_process(false)
		(dv as HauntedDiver).visible = false
	var cr := -1
	for i in wr.rooms.size():
		if wr.rooms[i]["kind"] == "corridor":
			cr = i
			break
	var cb: AABB = wr.rooms[cr]["box"]
	for k in 3:
		var it := ItemDB.create_item(["pocket_watch", "brass_porthole", "porcelain_doll"][k], GameState.rng)
		site.items_root.add_child(it)
		it.freeze = true
		it.global_position = wr.to_global(Vector3(cb.position.x + 6.0 + k * 4.0, cb.position.y + 0.5, cb.get_center().z + (k - 1) * 0.5))
	look(wr.to_global(Vector3(cb.position.x + 1.0, cb.position.y + 0.4, cb.get_center().z)), wr.to_global(Vector3(cb.position.x + 12.0, cb.position.y + 0.8, cb.get_center().z)) - Vector3(0, 1.55, 0))
	await frames(30)
	await _filter_pair("98_scrap_dark")
