class_name Hud
extends CanvasLayer
## In-game overlay: vitals, hotbar, bell status, prompts, toasts, banners, death screen,
## plus modal panels (merchant, terminal, confirm). Built entirely in code.

var world: World
var root: Control

var _stats: Label
var _depth: Label
var _o2_bar: ProgressBar
var _o2_label: Label
var _hp_bar: ProgressBar
var _hp_label: Label
var _carry: Label
var _bell_panel: PanelContainer
var _bell_label: Label
var _prompt: Label
var _toasts: VBoxContainer
var _banner: VBoxContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween
var _slot_panels: Array = []
var _slot_labels: Array = []
var _style_slot: StyleBoxFlat
var _style_slot_sel: StyleBoxFlat
var _drown: ColorRect
var _death: VBoxContainer
var _death_cause: Label
var _death_lost: Label
var _fade: ColorRect
var _inspector: Label
var _dev_flags: Label
var _zone_box: VBoxContainer
var _zone_label: Label
var _zone_tween: Tween
var _cross: ColorRect
var _o2_fill: StyleBoxFlat
var _t := 0.0

var _modal: Control = null
var _merchant_list: VBoxContainer
var _merchant_header: Label
var _merchant_total: Label
var _merchant_rows: Array = []


func setup(w: World) -> void:
	world = w
	name = "HUD"
	layer = 10
	root = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_style_slot = _box_style(Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.15))
	_style_slot_sel = _box_style(Color(0.1, 0.25, 0.3, 0.75), Color(0.5, 1.0, 0.9, 0.9))

	_build_top_left()
	_build_vitals()
	_build_hotbar()
	_build_bell_panel()
	_build_center()
	_build_overlays()

	GameState.toast_requested.connect(toast)
	GameState.banner_requested.connect(banner)


# ------------------------------------------------------------------ helpers

func _label(parent: Node, text: String, font_size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _box_style(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2 if border.a > 0.0 else 0)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(10)
	return sb


## Anchor a control to a point of the screen (0..1), offset in pixels, growing in the given directions.
func _anchor(c: Control, ax: float, ay: float, ox: float, oy: float,
		gh: Control.GrowDirection = Control.GROW_DIRECTION_END,
		gv: Control.GrowDirection = Control.GROW_DIRECTION_END) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ox
	c.offset_right = ox
	c.offset_top = oy
	c.offset_bottom = oy
	c.grow_horizontal = gh
	c.grow_vertical = gv


func _bar(parent: Node, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(280, 16)
	b.min_value = 0.0
	b.max_value = 1.0
	b.add_theme_stylebox_override("background", _box_style(Color(0, 0, 0, 0.5), Color(0, 0, 0, 0), 4))
	var fill := _box_style(color, Color(0, 0, 0, 0), 4)
	fill.set_content_margin_all(0)
	b.add_theme_stylebox_override("fill", fill)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	return b


# ------------------------------------------------------------------ build

func _build_top_left() -> void:
	_stats = _label(root, "", 20)
	_anchor(_stats, 0, 0, 24, 18)
	_dev_flags = _label(root, "", 16, Color(1.0, 0.55, 0.2))
	_anchor(_dev_flags, 0.5, 0, 0, 10, Control.GROW_DIRECTION_BOTH)
	_dev_flags.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector = _label(root, "", 15, Color(0.75, 1.0, 0.85))
	_anchor(_inspector, 0, 0, 24, 170)
	_inspector.visible = false


func _build_vitals() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(v)
	_anchor(v, 0, 1, 24, -24, Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BEGIN)
	_depth = _label(v, "", 20, Color(0.7, 0.9, 1.0))
	_o2_label = _label(v, "", 16, Color(0.6, 0.85, 1.0))
	_o2_bar = _bar(v, Color(0.3, 0.7, 1.0))
	_o2_fill = _o2_bar.get_theme_stylebox("fill") as StyleBoxFlat
	_hp_label = _label(v, "", 16, Color(1.0, 0.7, 0.7))
	_hp_bar = _bar(v, Color(0.9, 0.25, 0.25))
	_carry = _label(v, "", 16, Color(0.9, 0.9, 0.8))


func _build_hotbar() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(h)
	_anchor(h, 0.5, 1, 0, -24, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	for i in Balance.INVENTORY_SLOTS:
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(150, 52)
		p.add_theme_stylebox_override("panel", _style_slot)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(p)
		var l := _label(p, "", 15)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_slot_panels.append(p)
		_slot_labels.append(l)


func _build_bell_panel() -> void:
	_bell_panel = PanelContainer.new()
	_bell_panel.add_theme_stylebox_override("panel", _box_style(Color(0.05, 0.05, 0.0, 0.55), Color(0.95, 0.75, 0.1, 0.8)))
	_bell_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bell_panel)
	_anchor(_bell_panel, 1, 0, -24, 18, Control.GROW_DIRECTION_BEGIN)
	_bell_label = _label(_bell_panel, "", 18, Color(1.0, 0.9, 0.55))
	_bell_panel.visible = false


func _build_center() -> void:
	var cross := ColorRect.new()
	cross.color = Color(1, 1, 1, 0.8)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)
	cross.anchor_left = 0.5
	cross.anchor_right = 0.5
	cross.anchor_top = 0.5
	cross.anchor_bottom = 0.5
	cross.offset_left = -2
	cross.offset_right = 2
	cross.offset_top = -2
	cross.offset_bottom = 2
	_cross = cross

	_zone_box = VBoxContainer.new()
	_zone_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_zone_box)
	_anchor(_zone_box, 0.5, 0.78, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	var line := _label(_zone_box, "— — —", 14, Color(0.7, 0.9, 1.0, 0.8))
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label = _label(_zone_box, "", 30, Color(0.85, 0.97, 1.0))
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_box.modulate.a = 0.0

	_prompt = _label(root, "", 20, Color(1, 1, 0.85))
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_prompt, 0.5, 0.5, 0, 36, Control.GROW_DIRECTION_BOTH)

	_toasts = VBoxContainer.new()
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.add_theme_constant_override("separation", 6)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	_anchor(_toasts, 0.5, 0, 0, 60, Control.GROW_DIRECTION_BOTH)

	_banner = VBoxContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_banner)
	_anchor(_banner, 0.5, 0.3, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	_banner_title = _label(_banner, "", 52, Color(1.0, 0.92, 0.6))
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub = _label(_banner, "", 22, Color(0.9, 0.95, 1.0))
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0


func _build_overlays() -> void:
	_drown = ColorRect.new()
	_drown.color = Color(0.6, 0.0, 0.0, 0.0)
	_drown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drown.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_drown)
	root.move_child(_drown, 0)

	_death = VBoxContainer.new()
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_death)
	_anchor(_death, 0.5, 0.42, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	var t := _label(_death, "YOU DIED", 72, Color(0.9, 0.15, 0.1))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_cause = _label(_death, "", 26)
	_death_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_lost = _label(_death, "", 20, Color(1.0, 0.75, 0.6))
	_death_lost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.visible = false

	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_layer.add_child(_fade)


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if world == null or world.player == null or world.location == null:
		return
	_t += delta
	var p := world.player

	var cargo_n := world.boat.get_cargo_items().size() + world.boat.get_loose_items().size()
	_stats.text = "%s\nDive %d / %d   (%s)\nQuota  $%d / $%d\nWallet $%d\nCargo  %d item(s)" % [
		world.location.display_name.to_upper(),
		mini(GameState.dives_done + (1 if GameState.dive_active else 0), Balance.DIVES_PER_QUOTA), Balance.DIVES_PER_QUOTA,
		"QUOTA DUE" if GameState.is_quota_due() else "%d left" % GameState.dives_left(),
		GameState.sold_this_cycle, GameState.quota, GameState.money, cargo_n]

	var depth := maxf(Balance.WATER_Y - p.head.global_position.y, 0.0)
	_depth.text = "Depth  %.1f m" % depth if depth > 0.05 else "Surface"
	_o2_bar.value = p.oxygen / p.max_oxygen
	if _o2_fill != null:
		var low := p.oxygen < 60.0 and p.head_under
		var pulse := 0.5 + 0.5 * sin(_t * 8.0)
		_o2_fill.bg_color = Color(1.0, 0.3, 0.25).lerp(Color(1.0, 0.6, 0.2), pulse) if low else Color(0.3, 0.7, 1.0)
	var breathing := ""
	if p.in_air_pocket and not world.bell.is_docked():
		breathing = "   (bell air)"
	elif not p.head_under:
		breathing = "   (breathing air)"
	_o2_label.text = "O₂  %s%s" % [Balance.fmt_time(p.oxygen), breathing]
	_hp_bar.value = p.health / Balance.MAX_HEALTH
	_hp_label.text = "Health  %d" % int(ceilf(p.health))
	var w := p.total_weight()
	_carry.text = "Carrying %.0f lb  (speed %d%%)" % [w, int(p.speed_factor() * 100.0)] if w > 0.0 else ""

	for i in _slot_labels.size():
		var it := p.slots[i] as Item
		var l: Label = _slot_labels[i]
		var txt := "%d  —" % (i + 1)
		if it != null:
			txt = "%d  %s" % [i + 1, it.display_name]
			if it.two_handed:
				txt += " (2H)"
		l.text = txt
		var panel: PanelContainer = _slot_panels[i]
		panel.add_theme_stylebox_override("panel", _style_slot_sel if i == p.selected else _style_slot)

	var bell := world.bell
	_bell_panel.visible = not bell.is_docked()
	if _bell_panel.visible:
		var state_txt := "ON THE BOTTOM"
		match bell.bell_state:
			DivingBell.BellState.DESCENDING:
				state_txt = "▼ DESCENDING"
			DivingBell.BellState.ASCENDING:
				state_txt = "▲ ASCENDING"
		var dist := bell.global_position.distance_to(p.global_position)
		_bell_label.text = "DIVING BELL — %s\nAir  %s\nLoad  %d / %d\n%s" % [
			state_txt, Balance.fmt_time(bell.air), bell.used_volume, Balance.BELL_CAPACITY,
			"You're inside" if p.in_air_pocket else "Distance  %d m" % int(dist)]
		_bell_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3) if bell.air < 60.0 else Color(1.0, 0.9, 0.55))

	_prompt.text = "" if GameState.is_ui_locked() else p.get_prompt_text()
	var big := _prompt.text != ""
	_cross.offset_left = -4 if big else -2
	_cross.offset_right = 4 if big else 2
	_cross.offset_top = -4 if big else -2
	_cross.offset_bottom = 4 if big else 2
	_cross.color = Color(1.0, 0.95, 0.6, 0.95) if big else Color(1, 1, 1, 0.7)

	var drown_a := 0.0
	if p.oxygen <= 0.0 and p.head_under and not p.dead:
		drown_a = 0.15 + 0.25 * (1.0 - p.health / Balance.MAX_HEALTH)
	_drown.color.a = drown_a

	_inspector.visible = Dev.inspector
	if Dev.inspector:
		_inspector.text = world.dev_inspect_text()
	var flags: Array = []
	if Dev.god_mode:
		flags.append("GOD")
	if Dev.noclip:
		flags.append("NOCLIP")
	if Dev.infinite_bell_air:
		flags.append("∞ BELL AIR")
	if Dev.fast_bell:
		flags.append("FAST BELL")
	if Dev.fullbright:
		flags.append("FULLBRIGHT")
	if Engine.time_scale != 1.0:
		flags.append("TIME x%.2f" % Engine.time_scale)
	if GameState.sandbox:
		flags.push_front("SANDBOX")
	_dev_flags.text = "  •  ".join(PackedStringArray(flags))


# ------------------------------------------------------------------ messages

func toast(text: String, duration: float = 3.5) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box_style(Color(0, 0, 0, 0.6)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_label(p, text, 18)
	_toasts.add_child(p)
	while _toasts.get_child_count() > 5:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	var tw := p.create_tween()
	tw.tween_interval(duration)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)


func banner(title: String, subtitle: String = "", duration: float = 3.0) -> void:
	_banner_title.text = title
	_banner_sub.text = subtitle
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.3)
	_banner_tween.tween_interval(duration)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.8)


func show_zone(zone_name: String) -> void:
	_zone_label.text = zone_name.to_upper()
	if _zone_tween != null and _zone_tween.is_valid():
		_zone_tween.kill()
	_zone_tween = create_tween()
	_zone_tween.tween_property(_zone_box, "modulate:a", 1.0, 0.8)
	_zone_tween.tween_interval(2.2)
	_zone_tween.tween_property(_zone_box, "modulate:a", 0.0, 1.2)


func hit_flash() -> void:
	if world != null and world.fx != null:
		world.fx.hurt = 1.0


func flash_scan(count: int, total: int) -> void:
	if count == 0:
		toast("Scan: no scrap within %d m." % int(Balance.SCAN_RANGE), 2.0)
	else:
		toast("Scan: %d item(s) nearby, about $%d." % [count, total], 2.5)


func show_death(cause: String, lost: int) -> void:
	_death_cause.text = cause
	_death_lost.text = "Lost: everything you were carrying and this dive's bell loot  ($%d)" % lost if lost > 0 \
		else "Lost: everything you were carrying."
	_death.visible = true


func hide_death() -> void:
	_death.visible = false


func fade_out(t: float) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, t)
	await tw.finished


func fade_in(t: float) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 0.0, t)
	await tw.finished


# ------------------------------------------------------------------ modal panels

func has_modal() -> bool:
	return _modal != null


func close_modal() -> void:
	if _modal != null:
		_modal.queue_free()
		_modal = null
		GameState.pop_ui()


func _open_modal(c: Control) -> void:
	close_modal()
	_modal = c
	root.add_child(c)
	GameState.push_ui()


func _make_panel(min_size: Vector2) -> Array:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box_style(Color(0.04, 0.08, 0.1, 0.94), Color(0.4, 0.8, 0.85, 0.8), 10))
	p.custom_minimum_size = min_size
	_anchor(p, 0.5, 0.5, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	return [p, v]


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 40)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func show_info(title: String, text: String) -> void:
	var pv := _make_panel(Vector2(640, 0))
	var v: VBoxContainer = pv[1]
	_label(v, title, 28, Color(0.5, 1.0, 0.75))
	var body := _label(v, text, 18, Color(0.85, 1.0, 0.9))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(600, 0)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	_button(h, "Close  (Esc)", close_modal)
	_open_modal(pv[0])


func confirm(text: String, on_yes: Callable) -> void:
	var pv := _make_panel(Vector2(560, 0))
	var v: VBoxContainer = pv[1]
	var l := _label(v, text, 20)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(520, 0)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	_button(h, "Yes", _confirm_yes.bind(on_yes))
	_button(h, "No", close_modal)
	_open_modal(pv[0])


func _confirm_yes(on_yes: Callable) -> void:
	close_modal()
	on_yes.call()


func open_merchant(_p: Node = null) -> void:
	var pv := _make_panel(Vector2(620, 560))
	var v: VBoxContainer = pv[1]
	_label(v, "MARLOW'S SALVAGE", 30, Color(1.0, 0.85, 0.4))
	_label(v, "\"Whatcha dredge up this time?\"", 16, Color(0.85, 0.85, 0.8))
	_merchant_header = _label(v, "", 18)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(580, 330)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_merchant_list = VBoxContainer.new()
	_merchant_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_merchant_list)
	_merchant_total = _label(v, "", 18, Color(0.6, 1.0, 0.7))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	_button(h, "Sell selected", func() -> void: _merchant_sell(false))
	_button(h, "Sell everything", func() -> void: _merchant_sell(true))
	_button(h, "Close  (Esc)", close_modal)
	_open_modal(pv[0])
	_refresh_merchant()


func _refresh_merchant() -> void:
	for c in _merchant_list.get_children():
		c.queue_free()
	_merchant_rows.clear()
	var items := world.get_owned_scrap()
	items.sort_custom(func(a: Variant, b: Variant) -> bool: return (a as Item).value > (b as Item).value)
	for it in items:
		var item := it as Item
		var cb := CheckBox.new()
		cb.text = "%s   —   $%d" % [item.display_name, item.value]
		cb.button_pressed = true
		cb.add_theme_font_size_override("font_size", 17)
		cb.toggled.connect(func(_on: bool) -> void: _update_merchant_total())
		_merchant_list.add_child(cb)
		_merchant_rows.append([cb, item])
	if items.is_empty():
		_label(_merchant_list, "Nothing to sell. (Scrap on the cargo deck, in your hands, or on the pier counts.)", 16, Color(0.7, 0.7, 0.7))
	var status := "MET ✓" if GameState.is_quota_met() else "$%d to go" % (GameState.quota - GameState.sold_this_cycle)
	_merchant_header.text = "Quota  $%d / $%d   (%s)      Wallet  $%d" % [
		GameState.sold_this_cycle, GameState.quota, status, GameState.money]
	_update_merchant_total()


func _update_merchant_total() -> void:
	var total := 0
	for row in _merchant_rows:
		var cb: CheckBox = row[0]
		if cb.button_pressed:
			total += (row[1] as Item).value
	_merchant_total.text = "Selected: $%d" % total


func _merchant_sell(all: bool) -> void:
	var to_sell: Array = []
	for row in _merchant_rows:
		var cb: CheckBox = row[0]
		if all or cb.button_pressed:
			to_sell.append(row[1])
	var was_met := GameState.is_quota_met()
	var total := world.sell_items(to_sell)
	if total > 0:
		toast("Sold %d item(s) for $%d." % [to_sell.size(), total], 3.0)
		Sfx.play("sell", self, -4.0)
	if GameState.is_quota_met() and not was_met:
		banner("QUOTA MET", "Take the helm when you're ready to head back out.", 4.0)
	_refresh_merchant()
