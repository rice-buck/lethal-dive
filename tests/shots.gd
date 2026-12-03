extends Node
## Renders screenshots of key views (needs a real renderer, not --headless).
## SHOT_SET env: "all" (default), "reef", "diver".

var main: Node
var out_dir := ""
var w: World


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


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
		w.player.set_physics_process(true)
		Dev.monsters = true
		var e := reef._eels[0] as Eel
		look(e.den_mouth + e.den_dir * 4.0 + Vector3(0, 0.6, 0), e.den_mouth - Vector3(0, 0.5, 0))
		await wait(1.5)
		await shot("35_eel_watching")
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
					var sl := Vector3(ReefSite.SLOOP.x, reef.height_at(ReefSite.SLOOP.x, ReefSite.SLOOP.y) + 1.0, ReefSite.SLOOP.y)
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
