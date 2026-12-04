class_name DevPanel
extends CanvasLayer
## Developer / sandbox panel. Open with ` (backtick) or F1. Esc closes it.
## Lets you inspect and poke every system without worrying about oxygen, health or the clock.

var world: World
var panel: PanelContainer
var _open := false
var _checks: Dictionary = {}
var _item_select: OptionButton
var _item_ids: Array = []
var _info: Label
var _zone_select: OptionButton
var _time_label: Label
var _noclip_label: Label


func setup(w: World) -> void:
	world = w
	name = "DevPanel"
	layer = 40
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.07, 0.93)
	sb.border_color = Color(1.0, 0.55, 0.2, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -400
	panel.offset_right = -10
	panel.offset_top = 10
	panel.offset_bottom = -10
	add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	scroll.add_child(v)

	_title(v, "DEV / SANDBOX   ( ` or F1 )")
	_info = _small(v, "")

	_title(v, "Cheats & view")
	_check(v, "God mode — no O2 / damage  (F2)", "god_mode")
	_check(v, "Noclip fly  (F3)", "noclip")
	_check(v, "Infinite bell air", "infinite_bell_air")
	_check(v, "Fast bell + fast drone", "fast_bell")
	_check(v, "Fullbright (no fog / dark)", "fullbright")
	_check(v, "Inspector readout", "inspector")
	_check(v, "Show all scrap markers", "show_markers")
	_check(v, "Monsters active", "monsters")
	_check(v, "AI debug labels", "ai_debug")
	_noclip_label = _small(v, "")
	var ns := HSlider.new()
	ns.min_value = 0.25
	ns.max_value = 5.0
	ns.step = 0.25
	ns.value = Dev.noclip_speed
	ns.value_changed.connect(_on_noclip_speed)
	v.add_child(ns)
	var fc := CheckButton.new()
	fc.text = "Retro screen filter (posterize + CRT/VHS)"
	fc.add_theme_font_size_override("font_size", 14)
	fc.button_pressed = ScreenFilter.enabled
	fc.toggled.connect(func(on: bool) -> void: ScreenFilter.set_enabled(on))
	v.add_child(fc)
	var fl := _small(v, "Filter resolution: %d lines" % int(ScreenFilter.v_res))
	var fs := HSlider.new()
	fs.min_value = 240
	fs.max_value = 720
	fs.step = 40
	fs.value = ScreenFilter.v_res
	fs.value_changed.connect(func(val: float) -> void:
		ScreenFilter.set_resolution(val)
		fl.text = "Filter resolution: %d lines" % int(val))
	v.add_child(fs)
	_time_label = _small(v, "")
	var ts := HSlider.new()
	ts.min_value = 0.1
	ts.max_value = 4.0
	ts.step = 0.1
	ts.value = 1.0
	ts.value_changed.connect(_on_time_scale)
	v.add_child(ts)

	_title(v, "Player")
	var g1 := _grid(v)
	_btn(g1, "Refill O2 + HP", _refill)
	_btn(g1, "Set O2 to 15 s", _low_o2)
	_btn(g1, "Damage 25", _damage25)
	_btn(g1, "Kill (test death)", _kill)

	_title(v, "Teleport")
	var g2 := _grid(v)
	_btn(g2, "Boat deck", func() -> void: world.dev_teleport("deck"))
	_btn(g2, "Inside bell", func() -> void: world.dev_teleport("bell"))
	_btn(g2, "Seafloor", func() -> void: world.dev_teleport("seafloor"))
	_btn(g2, "Nearest scrap", func() -> void: world.dev_teleport("scrap"))
	_btn(g2, "Merchant", func() -> void: world.dev_teleport("merchant"))

	_title(v, "Zones (this map)")
	_zone_select = OptionButton.new()
	for zn in world.location.dev_zones().keys():
		_zone_select.add_item(str(zn))
	v.add_child(_zone_select)
	_btn(v, "Teleport to zone", _go_zone)

	_title(v, "Monsters")
	var gm := _grid(v)
	_btn(gm, "Spawn shark here", func() -> void: world.dev_spawn_shark())
	_btn(gm, "Shark: charge me", func() -> void: world.dev_shark_charge())
	_btn(gm, "Remove monsters", func() -> void: world.dev_remove_monsters())
	_btn(gm, "Diver: hunt me", func() -> void: world.dev_diver_hunt())
	_btn(gm, "Olm: hear me", func() -> void: world.dev_olm_hunt())
	_btn(gm, "Cave: collapse nearby", func() -> void: world.dev_cave_collapse())
	_btn(gm, "Cave: drop stalactite", func() -> void: world.dev_drop_stalactite())

	_title(v, "Shop / drone")
	var gd := _grid(v)
	_btn(gd, "Drone: all gear (free)", func() -> void: world.delivery.order(["flippers", "tank_95", "headlamp_pro", "spear_gun", "spear_bundle", "flare", "flare"]))
	_btn(gd, "Wear flippers+tank+lamp", _wear_all)

	_title(v, "Items")
	_item_select = OptionButton.new()
	_item_ids = ItemDB.all_ids()
	for id in _item_ids:
		_item_select.add_item("%s  ($%d–%d)" % [ItemDB.get_def(id)["name"], ItemDB.get_def(id)["min"], ItemDB.get_def(id)["max"]])
	v.add_child(_item_select)
	var g3 := _grid(v)
	_btn(g3, "Spawn in front", func() -> void: world.dev_spawn(_selected_item(), 1))
	_btn(g3, "Spawn x5", func() -> void: world.dev_spawn(_selected_item(), 5))
	_btn(g3, "Put in hand", func() -> void: world.dev_give(_selected_item()))
	_btn(g3, "Reroll dive scrap", func() -> void: world.dev_reroll())
	_btn(g3, "New random reef", func() -> void: world.dev_new_reef())
	_btn(g3, "Sail: shipwreck", func() -> void: world.dev_sail("wreck"))
	_btn(g3, "Sail: caves", func() -> void: world.dev_sail("cave"))
	_btn(g3, "Sail: reef", func() -> void: world.dev_sail("reef"))
	_btn(g3, "Sail: shore", func() -> void: world.dev_sail("shore"))
	_btn(g3, "+10 scrap to cargo", func() -> void: world.dev_fill_cargo(10))
	_btn(g3, "Drop all carried", _drop_all)

	_title(v, "Bell")
	var g4 := _grid(v)
	_btn(g4, "Force lower", _force_lower)
	_btn(g4, "Force raise", func() -> void: world.bell.start_ascent())
	_btn(g4, "Bell air → 30 s", func() -> void: world.bell.air = 30.0)
	_btn(g4, "Bell air → full", func() -> void: world.bell.air = Balance.BELL_AIR_SECONDS)

	_title(v, "Run / quota")
	var g5 := _grid(v)
	_btn(g5, "+$100", func() -> void: GameState.add_money(100))
	_btn(g5, "+$1000", func() -> void: GameState.add_money(1000))
	_btn(g5, "Skip dive", func() -> void: world.dev_skip_dive())
	_btn(g5, "Make quota due", _quota_due)
	_btn(g5, "Count quota as met", _quota_met)
	_btn(g5, "Sail to shore", func() -> void: world.travel_to("shore"))
	_btn(g5, "Sail to reef", func() -> void: world.travel_to("reef"))
	_btn(g5, "Trigger game over", func() -> void: world.trigger_game_over())

	_small(v, "\nEsc closes this panel. The inspector stays on screen\nwhile you play if it's ticked.")

	panel.visible = false
	Dev.changed.connect(_sync)
	_sync()


# ------------------------------------------------------------------ actions

func _on_noclip_speed(val: float) -> void:
	Dev.noclip_speed = val


func _on_time_scale(val: float) -> void:
	Engine.time_scale = val


func _refill() -> void:
	world.player.oxygen = world.player.max_oxygen
	world.player.health = Balance.MAX_HEALTH


func _low_o2() -> void:
	world.player.oxygen = 15.0


func _damage25() -> void:
	var was := Dev.god_mode
	Dev.god_mode = false
	world.player.damage(25.0, "Dev damage")
	Dev.god_mode = was


func _kill() -> void:
	Dev.god_mode = false
	Dev.changed.emit()
	world.player.damage(9999.0, "Killed from the dev panel")
	set_open(false)


func _drop_all() -> void:
	var p := world.player
	for i in p.slots.size():
		if p.slots[i] != null:
			p.selected = i
			p.drop_selected()
	p.selected = 0


func _force_lower() -> void:
	if world.location.is_dive_site:
		world.bell.start_descent(world.location.get_bell_landing_y())
	else:
		GameState.toast("Not a dive site.", 1.5)


func _quota_due() -> void:
	GameState.dives_done = Balance.DIVES_PER_QUOTA
	GameState.stats_changed.emit()


func _go_zone() -> void:
	_refresh_zones()
	if _zone_select.item_count == 0:
		GameState.toast("No zones at this location.", 1.5)
		return
	world.dev_teleport_zone(_zone_select.get_item_text(maxi(_zone_select.selected, 0)))


func _refresh_zones() -> void:
	var names := world.location.dev_zones().keys()
	if names.size() == _zone_select.item_count:
		return
	_zone_select.clear()
	for zn in names:
		_zone_select.add_item(str(zn))


func _quota_met() -> void:
	GameState.sold_this_cycle = maxi(GameState.sold_this_cycle, GameState.quota)
	GameState.stats_changed.emit()


# ------------------------------------------------------------------ widgets

func _title(parent: Node, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", Color(1.0, 0.6, 0.25))
	parent.add_child(l)


func _small(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	parent.add_child(l)
	return l


func _grid(parent: Node) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	parent.add_child(g)
	return g


func _btn(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(176, 32)
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(cb)
	parent.add_child(b)


func _check(parent: Node, text: String, flag: String) -> void:
	var c := CheckButton.new()
	c.text = text
	c.add_theme_font_size_override("font_size", 14)
	c.toggled.connect(func(on: bool) -> void: Dev.set_flag(flag, on))
	parent.add_child(c)
	_checks[flag] = c


func _sync() -> void:
	for flag in _checks:
		var c: CheckButton = _checks[flag]
		c.set_pressed_no_signal(bool(Dev.get(flag)))


func _selected_item() -> String:
	var i := _item_select.selected
	if i < 0 or i >= _item_ids.size():
		return "rubber_duck"
	return str(_item_ids[i])


func _process(_delta: float) -> void:
	if not _open:
		return
	_time_label.text = "Time scale  x%.1f" % Engine.time_scale
	_noclip_label.text = "Noclip speed  x%.2f" % Dev.noclip_speed
	_info.text = "Location: %s   Bell: %s\nQuota $%d/$%d   Dives %d/%d   Wallet $%d" % [
		world.location.display_name, DivingBell.BellState.keys()[world.bell.bell_state],
		GameState.sold_this_cycle, GameState.quota, GameState.dives_done, Balance.DIVES_PER_QUOTA, GameState.money]


func toggle() -> void:
	set_open(not _open)


func is_open() -> bool:
	return _open


func set_open(o: bool) -> void:
	if o == _open:
		return
	_open = o
	if o:
		_refresh_zones()
	panel.visible = o
	if o:
		GameState.push_ui()
	else:
		GameState.pop_ui()


func _wear_all() -> void:
	for id in ["flippers", "tank_95", "headlamp_pro"]:
		var g := ItemDB.create_item(id, GameState.rng)
		if world.player.give_item(g):
			world.player.equip(g as Gear)
		else:
			g.queue_free()
