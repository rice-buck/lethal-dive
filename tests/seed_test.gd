extends Node
## Builds the reef from several random seeds and checks each one is playable.
## Run: godot --headless --path . res://tests/seed_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails.append(what)


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	main.start_game(true)
	await get_tree().create_timer(1.0).timeout
	var w: World = main.world
	for sd in [11, 4242, 90210, 777777, 31337, 2024]:
		GameState.reef_seed = sd
		var t0 := Time.get_ticks_msec()
		w._load_location("reef")
		await get_tree().process_frame
		var r := w.location as ReefSite
		var ms := Time.get_ticks_msec() - t0
		var land := r.height_at(r.BELL_XZ.x, r.BELL_XZ.y)
		var sl := r.height_at(r.SLOOP.x, r.SLOOP.y)
		var zones := r.dev_zones()
		print("seed %d: built %d ms, kelp %s sloop %s arch %s, eels %d, landing y %.1f, sloop floor %.1f" % [sd, ms, r.KELP, r.SLOOP, r.ARCH, r._eels.size(), land, sl])
		check(r._eels.size() >= 8, "seed %d: enough moray dens (%d)" % [sd, r._eels.size()])
		check(absf(land - ReefSite.LANDING_Y) < 1.5, "seed %d: landing plateau under the bell" % sd)
		check(sl < -24.0, "seed %d: sloop sits in its hollow" % sd)
		check(r.KELP.distance_to(r.SLOOP) > 20.0 and r.KELP.distance_to(r.ARCH) > 40.0, "seed %d: landmarks apart" % sd)
		var bxz := Vector2(r.BELL_XZ.x, r.BELL_XZ.y)
		check(r.SLOOP.distance_to(bxz) >= 45.0, "seed %d: wreck hollow is away from the landing (%.0f m)" % [sd, r.SLOOP.distance_to(bxz)])
		# Reef density around the start: share of solid reef (tops + walls) within 40 m of the bell.
		var solid := 0
		var tot := 0
		for gx in range(-40, 41, 2):
			for gz in range(-40, 41, 2):
				var px := r.BELL_XZ.x + float(gx)
				var pz := r.BELL_XZ.y + float(gz)
				var dd := Vector2(gx, gz).length()
				if dd < 18.0 or dd > 40.0:
					continue
				tot += 1
				var sf: int = r.surface_at(px, pz)
				if sf == ReefSite.Surf.TOP or sf == ReefSite.Surf.WALL_S:
					solid += 1
		print("     solid reef 18-40 m from the bell: %d%%" % int(100.0 * solid / tot))
		check(float(solid) / tot > 0.35, "seed %d: dense reef around the landing" % sd)
		check(zones.size() >= 7, "seed %d: dev zones" % sd)
		# Every moray's body stays at its den (regression: bodies stretched to the world origin).
		var worst := 0.0
		for ee in r._eels:
			var e := ee as Eel
			var pts: PackedVector3Array = e._body_mat.get_shader_parameter("pts")
			for pt in pts:
				worst = maxf(worst, pt.distance_to(e.den_mouth))
		check(worst < Eel.BODY_LEN + 1.0, "seed %d: eel bodies stay at their dens (max %.1f m)" % [sd, worst])
	print("\nSEED TEST %s %s" % ["PASSED" if fails.is_empty() else "FAILED:", "" if fails.is_empty() else str(fails)])
	get_tree().quit()
