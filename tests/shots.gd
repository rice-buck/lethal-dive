extends Node
## Renders screenshots of key views to user://shots (needs a real renderer, not --headless).

var main: Node
var out_dir := ""


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir + "/" + name + ".png")
	print("shot ", name)


func look(w: World, pos: Vector3, target: Vector3) -> void:
	var p := w.player
	p.teleport(pos, 0.0)
	var dir := (target - p.camera.global_position).normalized()
	p.teleport(pos, atan2(-dir.x, -dir.z))
	p.head.rotation.x = asin(clampf(dir.y, -0.99, 0.99))
	p._pitch = p.head.rotation.x


func _ready() -> void:
	out_dir = OS.get_environment("SHOT_DIR")
	if out_dir == "":
		out_dir = "/tmp/shots"
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(1.0)
	await shot("00_menu")
	main.start_game(true)
	Dev.inspector = false
	await wait(2.5)
	var w: World = main.world
	Dev.god_mode = true
	Dev.monsters = false

	look(w, Vector3(-1.5, 1.6, 5.0), Vector3(0, 3.0, 12.9))
	await wait(1.0)
	await shot("01_deck_to_bell")
	look(w, Vector3(0, 1.6, -5.5), Vector3(0, 2.4, -10.5))
	await wait(0.6)
	await shot("02_wheelhouse")
	look(w, Vector3(14.0, 6.0, 22.0), Vector3(0, 1.0, 0))
	await wait(0.6)
	await shot("03_boat_exterior")
	look(w, Vector3(0, 1.6, 12.4), Vector3(0, 1.5, 14.5))
	await wait(0.6)
	await shot("04_bell_interior")

	Dev.fast_bell = true
	w.dev_teleport("bell")
	await wait(0.2)
	w.bell._lever_use(w.player)
	for i in 40:
		await wait(0.25)
		if w.bell.bell_state == DivingBell.BellState.BOTTOM:
			break
	var reef := w.location as ReefSite
	var bell_p := w.bell.global_position
	look(w, bell_p + Vector3(5, 2.5, -9), bell_p + Vector3(0, 1.5, 0))
	await wait(1.0)
	await shot("05_bell_on_seafloor")
	var zones := reef.dev_zones()
	var i := 6
	for zn in zones.keys():
		var zp: Vector3 = zones[zn]
		var fwd := Vector3(0, 0, -1)
		match str(zn):
			"Coral Gardens":
				fwd = Vector3(0.3, -0.25, -1)
			"The Spine (tunnel)":
				fwd = Vector3(1, -0.05, 0)
			"The Drop-off":
				fwd = Vector3(-1, -0.4, 0)
			"Kelp Forest":
				fwd = Vector3(0.2, 0.15, 1)
			"The Sunken Sloop":
				fwd = Vector3(-1, -0.2, 0)
			"The Great Arch":
				fwd = Vector3(0, 0.1, -1)
		look(w, zp, zp + fwd * 10.0)
		await wait(0.8)
		await shot("%02d_%s" % [i, str(zn).to_lower().replace(" ", "_").replace("(", "").replace(")", "")])
		i += 1
	# Shark close-up.
	Dev.monsters = true
	var sp := zones["The Landing"] as Vector3
	look(w, sp, sp + Vector3(0, 0, -6))
	var s := reef.spawn_shark(true)
	s.global_position = sp + Vector3(1.5, 0.3, -5.0)
	s.set_physics_process(false)
	s.look_at(sp + Vector3(8, 0.3, -5.0), Vector3.UP)
	await wait(0.6)
	await shot("20_shark")
	s.queue_free()
	# Items line-up on the seafloor.
	var base := sp + Vector3(0, -1.0, -3.0)
	var ids := ItemDB.all_ids()
	for k in ids.size():
		var it := ItemDB.create_item(ids[k], GameState.rng)
		w.location.items_root.add_child(it)
		it.freeze = true
		it.global_position = base + Vector3(-2.6 + (k % 6) * 1.05, (k / 6) * 0.8, 0)
	look(w, base + Vector3(0, 1.2, 2.8), base + Vector3(0, 0.3, 0))
	await wait(0.6)
	await shot("21_items")
	# Shore.
	w.dev_skip_dive()
	w.dev_teleport("deck")
	w.travel_to("shore")
	for k2 in 60:
		await wait(0.25)
		if w.location is ShoreSite and not w._busy:
			break
	await wait(0.5)
	look(w, Vector3(5.5, 1.6, -1.5), Vector3(9.0, 2.5, -9.0))
	await wait(0.6)
	await shot("22_shore_merchant")
	look(w, Vector3(-6, 6, -16), Vector3(30, 2, 0))
	await wait(0.6)
	await shot("23_shore_wide")
	print("SHOTS DONE")
	get_tree().quit()
