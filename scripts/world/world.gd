class_name World
extends Node3D
## Owns the 3D game: environment, water, boat (+bell), the current location and the player.
## Runs the game flow: dives, death, travel to shore, selling, quota checks.

signal game_over(summary: String)

var hud: Hud
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var water: MeshInstance3D
var boat: Boat
var bell: DivingBell
var location: Location
var location_root: Node3D
var player: Player
var fx: UnderwaterFX
var audio: AudioDirector

var delivery: Delivery
var _dying := false
var _busy := false
var _zone := ""
var _zone_t := 0.0


func setup(hud_ref: Hud) -> void:
	name = "World"
	hud = hud_ref
	_build_environment()
	_build_water()

	boat = Boat.new()
	boat.world = self
	add_child(boat)
	boat.build()
	bell = boat.bell
	bell.departed.connect(_on_bell_departed)
	bell.surfaced.connect(_on_bell_surfaced)

	location_root = Node3D.new()
	location_root.name = "Location"
	add_child(location_root)
	_load_location(GameState.location_id)

	player = Player.new()
	player.world = self
	add_child(player)
	player.build()
	player.died.connect(_on_player_died)
	_spawn_on_boat()

	delivery = Delivery.new()
	add_child(delivery)
	delivery.setup(self)

	fx = UnderwaterFX.new()
	add_child(fx)
	fx.setup(self)

	audio = AudioDirector.new()
	add_child(audio)
	audio.setup(self)


func begin() -> void:
	hud.banner(location.display_name, "Quota: $%d  •  %d dives" % [GameState.quota, Balance.DIVES_PER_QUOTA], 4.0)
	await get_tree().create_timer(2.0).timeout
	GameState.toast("Walk into the yellow diving bell at the stern and pull its lever to dive.", 6.0)
	await get_tree().create_timer(2.5).timeout
	GameState.toast("Drop loot (G) inside the bell to stow it. Get back before the bell's air runs out.", 6.0)
	await get_tree().create_timer(2.5).timeout
	GameState.toast("Hold V to check your dive watch (air, depth). Scrap glints in the dark: right-click next to it to see its value.", 7.0)
	await get_tree().create_timer(2.5).timeout
	GameState.toast("Quota and cargo are on the screen in the wheelhouse. Flares are in the red crate on deck.", 6.0)


# ------------------------------------------------------------------ build

func _build_environment() -> void:
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 0.9
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	env.fog_enabled = true
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_blur = 1.5
	add_child(sun)


func _build_water() -> void:
	water = MeshInstance3D.new()
	water.name = "WaterSurface"
	var pm := PlaneMesh.new()
	pm.size = Vector2(700, 700)
	pm.subdivide_width = 160
	pm.subdivide_depth = 160
	water.mesh = pm
	var mat := Shaders.water()
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


func _apply_location_lighting() -> void:
	sky_mat.sky_top_color = location.sky_top
	sky_mat.sky_horizon_color = location.sky_horizon
	sky_mat.ground_horizon_color = location.sky_horizon.darkened(0.3)
	sky_mat.ground_bottom_color = Color(0.05, 0.15, 0.2)
	sun.light_color = location.sun_color
	sun.light_energy = location.sun_energy
	sun.rotation_degrees = location.sun_rotation
	(water.material_override as ShaderMaterial).set_shader_parameter("clarity", location.surface_clarity)


func _load_location(id: String) -> void:
	if location != null:
		location.queue_free()
		location = null
	match id:
		"shore":
			location = ShoreSite.new()
		"wreck":
			location = WreckSite.new()
		"cave":
			location = CaveSite.new()
		_:
			location = ReefSite.new()
	location_root.add_child(location)
	location.build(self)
	boat.set_at_shore(not location.is_dive_site)
	_apply_location_lighting()


func _spawn_on_boat() -> void:
	player.teleport(boat.to_global(boat.spawn_point()), PI)


func get_drop_parent(p: Vector3) -> Node3D:
	if boat.contains_point(p):
		return boat.loose_root
	return location.items_root


# ------------------------------------------------------------------ dive flow

## Empty string = OK to dive. Otherwise the reason shown on the bell lever.
func dive_block_reason() -> String:
	if location == null or not location.is_dive_site:
		return "The bell stays locked while docked at shore."
	if GameState.is_quota_due():
		return "Quota is due — take the helm (wheelhouse) and sail to shore."
	return ""


func _on_bell_departed() -> void:
	boat.set_bell_docked(false)
	location.reroll_scrap()
	location.start_dive()
	get_tree().call_group("guide_reels", "rewind")
	noise_events.clear()
	GameState.dive_active = true
	hud.banner("DIVE %d / %d" % [GameState.dives_done + 1, Balance.DIVES_PER_QUOTA],
		"%s  •  Bell air %s" % [location.display_name, Balance.fmt_time(Balance.BELL_AIR_SECONDS)], 3.5)


func _on_bell_surfaced(aboard: bool) -> void:
	boat.set_bell_docked(true)
	GameState.dive_active = false
	location.end_dive()
	if aboard:
		# Back on the boat: patched up, rested and breathing easy again.
		player.health = Balance.MAX_HEALTH
		player.stamina = 1.0
		player.oxygen = player.max_oxygen
		var items := bell.take_all()
		var total := 0
		for it in items:
			var item := it as Item
			if item.is_scrap:
				total += item.value
			boat.cargo_add(item)
		GameState.complete_dive()
		hud.banner("DIVE COMPLETE", "Unloaded %d item(s) worth $%d to the cargo deck" % [items.size(), total], 4.0)
		_after_dive_hint()
	else:
		var lost := bell.discard_all()
		GameState.complete_dive()
		_handle_death("Left behind — the bell surfaced without you.", lost)


func _after_dive_hint() -> void:
	if GameState.is_quota_due():
		GameState.toast("Quota due! Take the helm in the wheelhouse and sail to shore to sell.", 6.0)
	else:
		GameState.toast("%d dive(s) left before the quota is due." % GameState.dives_left(), 4.0)


func _on_player_died(cause: String) -> void:
	_handle_death(cause, 0)


func _handle_death(cause: String, already_lost: int) -> void:
	if _dying:
		return
	_dying = true
	# Never drop a death on the floor: if a travel/fade is mid-flight, wait for it to finish.
	while _busy:
		await get_tree().process_frame
	_busy = true
	player.dead = true
	var lost := already_lost + player.clear_inventory()
	Sfx.play("death", self, -2.0)
	location.end_dive()
	if not bell.is_docked():
		# Whole crew dead (solo) = this dive's bell loot is lost too.
		lost += bell.discard_all()
		bell.dock_instantly()
		boat.set_bell_docked(true)
		GameState.dive_active = false
		GameState.complete_dive()
	hud.show_death(cause, lost)
	await get_tree().create_timer(3.5).timeout
	await hud.fade_out(0.6)
	hud.hide_death()
	player.revive()
	_spawn_on_boat()
	await hud.fade_in(0.6)
	_busy = false
	_dying = false
	_after_dive_hint()


# ------------------------------------------------------------------ helm / travel

func helm_prompt(_p: Node) -> String:
	if not bell.is_docked():
		return "Can't sail while the bell is down."
	if location.is_dive_site:
		if GameState.is_quota_due():
			return "E: Sail to shore — quota is due"
		if GameState.next_site != location.location_id:
			return "E: Sail to the %s  (%d dive(s) left this quota)" % [GameState.site_name(GameState.next_site), GameState.dives_left()]
		return "Helm  (%d dive(s) left here. ROUTE on the terminal to change site)" % GameState.dives_left()
	if GameState.is_quota_met():
		return "E: Depart for the %s  (quota met!)" % GameState.site_name(GameState.next_site)
	return "E: Depart  (quota NOT met — ends your run)"


func helm_use(_p: Node) -> void:
	if not bell.is_docked() or _busy:
		return
	if location.is_dive_site:
		if GameState.is_quota_due():
			travel_to("shore")
		elif GameState.next_site != location.location_id:
			travel_to(GameState.next_site)
		else:
			GameState.toast("Finish your dives first: %d left. You sell when the quota is due. (ROUTE on the terminal picks another site.)" % GameState.dives_left(), 4.0)
		return
	if GameState.is_quota_met():
		GameState.start_next_cycle()
		travel_to(GameState.next_site, "New quota: $%d  •  %d dives" % [GameState.quota, Balance.DIVES_PER_QUOTA])
	else:
		hud.confirm("You've sold $%d of your $%d quota.\n\nLeaving now ends your run. Leave anyway?" % [
			GameState.sold_this_cycle, GameState.quota], trigger_game_over)


func travel_to(id: String, subtitle_override: String = "") -> void:
	if _busy:
		return
	_busy = true
	player.input_enabled = false
	boat.sailing = true
	Sfx.play("creak", self, -6.0)
	await hud.fade_out(1.0)
	GameState.location_id = id
	if id == "reef":
		GameState.reef_seed = randi() % 1000000 + 1   # a fresh reef every visit
	if id == "wreck":
		GameState.wreck_seed = randi() % 1000000 + 1  # and a fresh ship
	if id == "cave":
		GameState.cave_seed = randi() % 1000000 + 1   # and a fresh cave
	_load_location(id)
	if id == "reef" and subtitle_override.begins_with("New reef"):
		subtitle_override = "New reef layout (seed %d)" % GameState.reef_seed
	_spawn_on_boat()
	GameState.stats_changed.emit()
	await get_tree().create_timer(0.5).timeout
	await hud.fade_in(1.0)
	boat.sailing = false
	player.input_enabled = true
	_busy = false
	_zone = ""
	hud.banner(location.display_name, subtitle_override if subtitle_override != "" else location.subtitle, 4.0)
	if not location.is_dive_site:
		GameState.toast("Walk off the boat (starboard gangway) and talk to Marlow at the shack to sell.", 6.0)


func trigger_game_over() -> void:
	var summary := "Quota missed: sold $%d of $%d.\n\nQuotas met: %d\nTotal earned: $%d" % [
		GameState.sold_this_cycle, GameState.quota, GameState.quotas_met, GameState.total_earned]
	game_over.emit(summary)


# ------------------------------------------------------------------ boat stations

func open_terminal(_p: Node = null) -> void:
	hud.open_terminal(self)


func flare_prompt(_p: Node = null) -> String:
	if GameState.sandbox:
		return "E: Take a flare  (sandbox: unlimited)"
	if GameState.flare_stock <= 0:
		return "Flare crate is empty (order FLARES at the ship terminal)"
	return "E: Take a flare  (%d left)" % GameState.flare_stock


func take_flare(p: Node) -> void:
	if not GameState.sandbox and GameState.flare_stock <= 0:
		GameState.toast("The flare crate is empty.", 2.0)
		return
	var f := ItemDB.create_item("flare", GameState.rng)
	var pl := p as Player
	if pl.give_item(f):
		if not GameState.sandbox:
			GameState.flare_stock -= 1
		GameState.toast("Took a flare. Left-click to light it — it burns forever. Drop it (G) to mark your path.", 4.0)
	else:
		f.queue_free()
		GameState.toast("No free hand slot.", 2.0)


# ------------------------------------------------------------------ selling

## Everything sellable you own: cargo deck, loose on the boat, carried, in the docked bell, dropped at the shore.
func get_owned_scrap() -> Array:
	var out: Array = []
	var pools: Array = [boat.get_cargo_items(), boat.get_loose_items(), player.get_items()]
	if bell.is_docked():
		pools.append(bell.stowed.duplicate())
	if not location.is_dive_site:
		pools.append(location.get_items())
	for pool in pools:
		for it in pool:
			var item := it as Item
			if item != null and item.is_scrap and not out.has(item):
				out.append(item)
	return out


func sell_items(items: Array) -> int:
	var total := 0
	for it in items:
		var item := it as Item
		if item == null or not is_instance_valid(item):
			continue
		total += item.value
		if player.has_item(item):
			player.remove_item(item)
		item.detach()
		item.queue_free()
	if total > 0:
		GameState.add_sale(total)
	return total


# ------------------------------------------------------------------ zones

func _process(delta: float) -> void:
	if player == null or location == null:
		return
	_zone_t -= delta
	if _zone_t > 0.0:
		return
	_zone_t = 0.4
	if not player.head_under:
		return
	var z := location.zone_at(player.global_position)
	if z != "" and z != _zone:
		_zone = z
		hud.show_zone(z)


# ------------------------------------------------------------------ dev tools

func dev_spawn_shark() -> void:
	if location is ReefSite:
		(location as ReefSite).spawn_shark(true)
		GameState.toast("Shark spawned in front of you.", 2.0)
	else:
		GameState.toast("Sharks live at the reef.", 2.0)


func dev_shark_charge() -> void:
	var sharks := location.get_monsters()
	if sharks.is_empty():
		GameState.toast("No shark here. Spawn one first.", 2.0)
		return
	for s in sharks:
		if s is Shark:
			(s as Shark).force_charge()


## A sound somewhere in the water (exhale, spear, collapse, a dropped item...). Monsters that
## hunt by sound read the recent ones.
var noise_events: Array = []     # [position, radius, time]


func noise_event(pos: Vector3, radius: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	noise_events.append([pos, radius, now])
	while not noise_events.is_empty() and now - float(noise_events[0][2]) > 1.5:
		noise_events.pop_front()


func dev_olm_hunt() -> void:
	if location is CaveSite and not (location as CaveSite).olms.is_empty():
		var best: Olm = null
		for o in (location as CaveSite).olms:
			if is_instance_valid(o) and (best == null or (o as Node3D).global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
				best = o
		if best != null:
			best.dev_hunt()
			GameState.toast("The nearest olm heard you.", 2.0)
	else:
		GameState.toast("Olms live in the Blue Hole caves (start a dive there).", 2.5)


func dev_cave_collapse() -> void:
	if location is CaveSite:
		(location as CaveSite).dev_collapse_near()


func dev_drop_stalactite() -> void:
	if location is CaveSite:
		var best: FallingStalactite = null
		for t in (location as CaveSite).traps:
			if is_instance_valid(t) and (best == null or (t as Node3D).global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
				best = t
		if best != null:
			best.trigger()


func dev_diver_hunt() -> void:
	if location is WreckSite and not (location as WreckSite).divers.is_empty():
		var site := location as WreckSite
		var best: HauntedDiver = null
		for d in site.divers:
			if is_instance_valid(d) and (best == null or (d as Node3D).global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
				best = d
		if best != null:
			best.dev_force_hunt()
			GameState.toast("The nearest diver knows where you are.", 2.0)
	else:
		GameState.toast("The divers live in the shipwreck (start a dive there).", 2.5)


func dev_remove_monsters() -> void:
	for s in location.get_monsters():
		(s as Node).queue_free()


func dev_teleport_zone(zone_name: String) -> void:
	var zones := location.dev_zones()
	if zones.has(zone_name):
		player.teleport(zones[zone_name], player.rotation.y)

func dev_spawn(id: String, count: int = 1) -> void:
	var fwd := -player.camera.global_transform.basis.z
	for i in count:
		var it := ItemDB.create_item(id, GameState.rng)
		var pos := player.camera.global_position + fwd * 2.0 + Vector3(randf_range(-0.4, 0.4), 0.3 * i, randf_range(-0.4, 0.4))
		var parent := get_drop_parent(pos)
		parent.add_child(it)
		it.global_position = pos


func dev_give(id: String) -> void:
	var it := ItemDB.create_item(id, GameState.rng)
	if not player.give_item(it):
		it.queue_free()
		GameState.toast("No free slot.", 2.0)


func dev_teleport(where: String) -> void:
	match where:
		"deck":
			_spawn_on_boat()
		"bell":
			player.teleport(bell.global_position + Vector3(0, 0.1, 0.5), 0.0)
		"seafloor":
			player.teleport(location.dev_seafloor_point(), PI)
		"merchant":
			if location.is_dive_site:
				GameState.toast("The merchant is at the shore.", 2.0)
			else:
				player.teleport(Vector3(6.5, 1.6, -9.25), -PI * 0.5)
		"scrap":
			var best: Item = null
			var best_d := INF
			for it in location.get_items():
				var item := it as Item
				var d := item.global_position.distance_to(player.global_position)
				if item.is_scrap and d < best_d:
					best_d = d
					best = item
			if best == null:
				GameState.toast("No scrap in this location (start a dive or press Reroll).", 2.5)
			else:
				player.teleport(best.global_position + Vector3(0, 1.0, 1.5), 0.0)


## A brand-new random reef (sails there again). Only while the bell is on deck.
func dev_new_reef() -> void:
	if bell.bell_state != DivingBell.BellState.DOCKED:
		GameState.toast("Bring the bell up first.", 2.0)
		return
	travel_to("reef", "New reef layout")


func dev_sail(id: String) -> void:
	if bell.bell_state != DivingBell.BellState.DOCKED:
		GameState.toast("Bring the bell up first.", 2.0)
		return
	GameState.next_site = id if id != "shore" else GameState.next_site
	travel_to(id)


func dev_reroll() -> void:
	if location.is_dive_site:
		location.reroll_scrap()
		GameState.toast("Scrap rerolled.", 1.5)


func dev_fill_cargo(n: int) -> void:
	for i in n:
		var it := ItemDB.create_item(ItemDB.pick_from_pool("reef", GameState.rng), GameState.rng)
		boat.cargo_add(it)
	GameState.toast("Added %d scrap to the cargo deck." % n, 2.0)


func dev_skip_dive() -> void:
	if not bell.is_docked():
		bell.dock_instantly()
		_spawn_on_boat()
		_on_bell_surfaced(true)
	else:
		GameState.complete_dive()
		_after_dive_hint()


func dev_inspect_text() -> String:
	var lines: Array = []
	var p := player
	lines.append("FPS %d   pos (%.1f, %.1f, %.1f)   depth %.1f m" % [
		Engine.get_frames_per_second(), p.global_position.x, p.global_position.y, p.global_position.z,
		maxf(Balance.WATER_Y - p.head.global_position.y, 0.0)])
	lines.append("mode %s   O2 %.0fs   HP %.0f   carry %.0f lb   air pocket %s" % [
		Player.Mode.keys()[p.mode], p.oxygen, p.health, p.total_weight(), p.in_air_pocket])
	lines.append("reef seed %d   wreck seed %d   cave seed %d" % [GameState.reef_seed, GameState.wreck_seed, GameState.cave_seed])
	lines.append("location %s   dives %d/%d   quota $%d/$%d   wallet $%d   busy %s" % [
		location.location_id, GameState.dives_done, Balance.DIVES_PER_QUOTA, GameState.sold_this_cycle,
		GameState.quota, GameState.money, _busy])
	lines.append("bell %s   air %s   load %d/%d" % [DivingBell.BellState.keys()[bell.bell_state],
		Balance.fmt_time(bell.air), bell.used_volume, Balance.BELL_CAPACITY])
	var scrap_here := 0
	var value_here := 0
	for it in location.get_items():
		var item := it as Item
		if item.is_scrap:
			scrap_here += 1
			value_here += item.value
	lines.append("scrap in location: %d ($%d)   cargo $%d" % [scrap_here, value_here, boat.cargo_value()])
	lines.append("")
	var from := p.camera.global_position
	var to := from - p.camera.global_transform.basis.z * 60.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, [p.get_rid()])
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty():
		lines.append("[aim] nothing within 60 m")
	else:
		var col: Object = res["collider"]
		var hit_pos: Vector3 = res["position"]
		lines.append("[aim] %.1f m away" % from.distance_to(hit_pos))
		var target: Object = col
		# Bell walls belong to the bell body itself.
		if target.has_method("get_inspect_text"):
			lines.append(str(target.call("get_inspect_text")))
		elif target is Node:
			var n := target as Node
			lines.append("%s  (%s)" % [n.name, n.get_class()])
			if n.get_parent() != null:
				lines.append("parent: %s" % n.get_parent().name)
	return "\n".join(PackedStringArray(lines))
