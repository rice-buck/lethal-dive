class_name Hud
extends CanvasLayer
## In-game overlay: vitals, hotbar, bell status, prompts, toasts, banners, death screen,
## plus modal panels (merchant, terminal, confirm). Built entirely in code.

var world: World
var root: Control

var _stam_back: ColorRect
var _stam_fill: ColorRect
var _hurt: ColorRect
var _hurt_mat: ShaderMaterial
const STAM_W := 520.0
var _prompt: Label
var _toasts: VBoxContainer
var _banner: VBoxContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween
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

	# Deliberately minimal (Lethal Company style): no health bar, no air bar, no hotbar. Air and depth
	# live on your dive watch (hold V), run stats on the retro
	# screens in the wheelhouse and the bell. On screen: crosshair, prompts, a stamina line, and the
	# screen edges going red when you're badly hurt.
	_build_top_left()
	_build_stamina()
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
	_dev_flags = _label(root, "", 16, Color(1.0, 0.55, 0.2))
	_anchor(_dev_flags, 0.5, 0, 0, 10, Control.GROW_DIRECTION_BOTH)
	_dev_flags.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector = _label(root, "", 15, Color(0.75, 1.0, 0.85))
	_anchor(_inspector, 0, 0, 24, 170)
	_inspector.visible = false


func _build_stamina() -> void:
	# A long, thin line at the bottom middle. Hidden while full, fades in when you sprint.
	_stam_back = ColorRect.new()
	_stam_back.color = Color(1, 1, 1, 0.14)
	_stam_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_stam_back)
	_stam_back.anchor_left = 0.5
	_stam_back.anchor_right = 0.5
	_stam_back.anchor_top = 1.0
	_stam_back.anchor_bottom = 1.0
	_stam_back.offset_left = -STAM_W * 0.5
	_stam_back.offset_right = STAM_W * 0.5
	_stam_back.offset_top = -34
	_stam_back.offset_bottom = -31
	_stam_fill = ColorRect.new()
	_stam_fill.color = Color(0.92, 0.97, 1.0, 0.9)
	_stam_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stam_back.add_child(_stam_fill)
	_stam_fill.anchor_left = 0.5
	_stam_fill.anchor_right = 0.5
	_stam_fill.anchor_bottom = 1.0
	_stam_back.modulate.a = 0.0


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
	_anchor(_banner, 0.5, 0.4, 0, 0, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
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
	_hurt = ColorRect.new()
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	vec2 d = UV - 0.5;
	float v = smoothstep(0.25, 0.75, length(d * vec2(1.25, 1.0)));
	COLOR = vec4(0.55, 0.0, 0.02, v * amount);
}
"""
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = sh
	_hurt.material = _hurt_mat
	root.add_child(_hurt)
	root.move_child(_hurt, 0)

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
	_update_roster(delta)

	# Stamina line.
	var st := clampf(p.stamina, 0.0, 1.0)
	var show := st < 0.999
	_stam_back.modulate.a = move_toward(_stam_back.modulate.a, 1.0 if show else 0.0, delta * (4.0 if show else 1.5))
	_stam_fill.offset_left = -STAM_W * 0.5 * st
	_stam_fill.offset_right = STAM_W * 0.5 * st
	_stam_fill.color = Color(1.0, 0.45, 0.35, 0.9) if p.is_exhausted() else (Color(0.55, 0.8, 1.0, 0.95) if p.holding_breath else Color(0.92, 0.97, 1.0, 0.9))

	# Badly hurt: red creeping in from the edges, with a slow pulse. No numbers anywhere.
	var hurt := 0.0
	if p.health < Balance.LOW_HEALTH and not p.dead:
		hurt = lerpf(0.45, 0.8, 1.0 - p.health / Balance.LOW_HEALTH) * (0.85 + 0.15 * sin(_t * 3.0))
	_hurt_mat.set_shader_parameter("amount", hurt)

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
	ScreenFilter.kick(1.0)


func flash_scan(count: int, total: int) -> void:
	if count == 0:
		toast("Scan: no scrap within %d m." % int(Balance.SCAN_RANGE), 2.0)
	else:
		toast("Scan: %d item(s) nearby, about $%d." % [count, total], 2.5)


func show_death(cause: String, lost: int) -> void:
	_death_cause.text = cause
	if Net.is_online():
		_death_lost.text = ("You dropped $%d of scrap where you died. A crewmate can still bring it back." % lost) if lost > 0 \
			else "If the crew makes it back to the bell, you wake up on deck."
	else:
		_death_lost.text = "Lost: everything you were carrying and this dive's bell loot  ($%d)" % lost if lost > 0 \
			else "Lost: everything you were carrying."
	_death.visible = true


## Dead and watching a crewmate: "SPECTATING <name>" along the bottom of the screen.
var _spectate: Label
var _roster: Label
var _roster_t := 0.0


func set_spectating(who: String) -> void:
	if _spectate == null:
		_spectate = _label(self, "", 22, Color(0.85, 0.92, 0.95))
		_spectate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_rect(_spectate, 0.5, 1.0, -400, -110, 800, 60)
	_spectate.visible = who != ""
	_spectate.text = "SPECTATING  %s\nLeft click: next diver   •   You wake up on deck when the bell comes home" % who.to_upper()


func _rect(c: Control, ax: float, ay: float, x: float, y: float, w: float, h: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h


## Co-op: who's aboard, top right.
func _update_roster(delta: float) -> void:
	_roster_t -= delta
	if _roster_t > 0.0:
		return
	_roster_t = 0.5
	if not Net.is_online():
		if _roster != null:
			_roster.visible = false
		return
	if _roster == null:
		_roster = _label(self, "", 15, Color(0.8, 0.9, 0.95, 0.85))
		_roster.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_rect(_roster, 1.0, 0.0, -320, 14, 300, 120)
	var lines: Array = []
	for p in world.coop.all_players():
		var pl := p as Player
		var nm := Net.my_name if pl.is_local else Net.peer_name(pl.peer_id)
		var talk := Voice.talking if pl.is_local else Voice.is_speaking(pl.peer_id)
		lines.append(("✝ " if pl.dead else "") + nm + ("  (you)" if pl.is_local else "") + ("  [host]" if pl.peer_id == 1 else "") + ("  ((talking))" if talk else ""))
	_roster.text = "\n".join(PackedStringArray(lines))
	_roster.visible = true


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


func open_terminal(w: World) -> void:
	var t := TerminalUI.new()
	t.setup(w)
	t.closed.connect(close_modal)
	_open_modal(t)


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
	if Net.is_client():
		var uids: Array = []
		for it in to_sell:
			uids.append((it as Item).uid)
		if not uids.is_empty():
			world.coop.request("sell", [uids])
			Sfx.play("sell", self, -4.0)
		close_modal()
		return
	var total := world.sell_items(to_sell)
	if total > 0:
		toast("Sold %d item(s) for $%d." % [to_sell.size(), total], 3.0)
		Sfx.play("sell", self, -4.0)
	if GameState.is_quota_met() and not was_met:
		if world.coop != null:
			world.coop.announce_banner("QUOTA MET", "Take the helm when you're ready to head back out.", 4.0)
		else:
			banner("QUOTA MET", "Take the helm when you're ready to head back out.", 4.0)
	_refresh_merchant()
