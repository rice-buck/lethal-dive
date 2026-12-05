class_name TerminalUI
extends Control
## The ship terminal: a full-screen green-phosphor command line, Lethal Company style. You type
## commands (HELP, STATUS, STORE, BUY <item> [qty], SITES, ROUTE <site>, BESTIARY [name], CLEAR, EXIT).
## Orders are paid on confirmation (Y/N) and delivered by drone to the pad on deck (see Delivery).

signal closed


var world: World
var _out: Label
var _cmd: LineEdit
var _queue := ""          # text still being "typed" onto the screen
var _type_t := 0.0
var _scroll: ScrollContainer
var _overlay_mat: ShaderMaterial
var _pending: Array = []   # [store row, qty] waiting for Y/N


func setup(w: World) -> void:
	world = w
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	# Beige monitor bezel.
	var bezel := PanelContainer.new()
	bezel.add_theme_stylebox_override("panel", _bezel_style())
	bezel.anchor_left = 0.5
	bezel.anchor_right = 0.5
	bezel.anchor_top = 0.5
	bezel.anchor_bottom = 0.5
	bezel.offset_left = -560
	bezel.offset_right = 560
	bezel.offset_top = -360
	bezel.offset_bottom = 360
	add_child(bezel)
	var screen := PanelContainer.new()
	screen.add_theme_stylebox_override("panel", Retro.box(Retro.CRT_BG, Color(0.02, 0.02, 0.02), 6, 18))
	screen.clip_contents = true
	bezel.add_child(screen)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	screen.add_child(v)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	v.add_child(_scroll)
	_out = Retro.label(_scroll, "", 22, Retro.PHOSPHOR)
	_out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_out.custom_minimum_size = Vector2(1040, 0)
	var h := HBoxContainer.new()
	v.add_child(h)
	Retro.label(h, ">", 24, Retro.PHOSPHOR)
	_cmd = LineEdit.new()
	_cmd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cmd.add_theme_font_override("font", Retro.font())
	_cmd.add_theme_font_size_override("font_size", 24)
	_cmd.add_theme_color_override("font_color", Retro.PHOSPHOR)
	_cmd.add_theme_color_override("caret_color", Retro.PHOSPHOR)
	_cmd.add_theme_color_override("font_placeholder_color", Retro.PHOSPHOR_DIM)
	var empty := StyleBoxEmpty.new()
	_cmd.add_theme_stylebox_override("normal", empty)
	_cmd.add_theme_stylebox_override("focus", empty)
	_cmd.caret_blink = true
	_cmd.placeholder_text = "type a command (HELP)"
	_cmd.text_submitted.connect(_on_submit)
	# Stay in the input after Enter so you can type the next command straight away.
	_cmd.keep_editing_on_text_submit = true
	_cmd.text_changed.connect(func(_t: String) -> void: Sfx.play("key_click", self, -10.0, randf_range(0.9, 1.15)))
	h.add_child(_cmd)
	# Scanlines + vignette over the whole screen area.
	var over := ColorRect.new()
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	float sl = 0.5 + 0.5 * sin(SCREEN_UV.y * 900.0);
	vec2 e = UV * (1.0 - UV);
	float vig = clamp(pow(e.x * e.y * 20.0, 0.3), 0.0, 1.0);
	COLOR = vec4(0.0, 0.02, 0.0, (1.0 - sl) * 0.22 + (1.0 - vig) * 0.55);
}
"""
	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = sh
	over.material = _overlay_mat
	screen.add_child(over)
	_print("MARLOW SALVAGE CO. - SHIPBOARD TERMINAL v2.3\n(C) 1987 MARLOW MARINE SYSTEMS\n\nMEMORY TEST ... 640K OK\nLINK TO DIVE BELL ... OK\n\n" + _status_text() + "\nType HELP for a list of commands.\n")


func _ready() -> void:
	Sfx.play("crt_on", self, -4.0)
	_refocus.call_deferred()


func _bezel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.74, 0.71, 0.62)
	s.set_corner_radius_all(26)
	s.content_margin_left = 34
	s.content_margin_right = 34
	s.content_margin_top = 30
	s.content_margin_bottom = 46
	s.border_color = Color(0.6, 0.57, 0.5)
	s.set_border_width_all(4)
	return s


func _print(text: String) -> void:
	_queue += text


func _process(delta: float) -> void:
	if _queue.is_empty():
		return
	# Teletype: a few characters per frame.
	_type_t += delta
	var n := mini(_queue.length(), maxi(1, int(_type_t * 900.0)))
	_type_t = 0.0
	_out.text += _queue.substr(0, n)
	_queue = _queue.substr(n)
	_scroll.set_deferred("scroll_vertical", 1000000)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _on_submit(raw: String) -> void:
	_cmd.text = ""
	_refocus.call_deferred()
	var cmd := raw.strip_edges().to_upper()
	_queue = ""
	_out.text += "\n> %s\n" % cmd
	if cmd.is_empty():
		return
	var parts := cmd.split(" ", false)
	var head := parts[0]
	var rest := " ".join(parts.slice(1))
	if not _pending.is_empty():
		_confirm(head)
		return
	match head:
		"HELP", "?":
			_print("COMMANDS\n  STATUS          quota, dives, wallet, cargo\n  STORE           equipment for sale\n  BUY <ITEM> [N]  order by drone, e.g. BUY FLARES 2\n  DRONE           delivery status\n  SITES           dive sites\n  ROUTE <SITE>    set course, e.g. ROUTE WRECK\n  BESTIARY [NAME] what's down there\n  CLEAR           clear the screen\n  EXIT            log off (or Esc)\n")
		"STATUS":
			_print(_status_text())
		"STORE":
			var t := "EQUIPMENT CATALOGUE              WALLET $%d\n" % GameState.money
			for it in Balance.STORE:
				var row: Array = it
				t += "  %-13s $%-5d %s\n" % [row[1], row[2], row[4]]
			t += "\nType BUY <ITEM> [QTY]. Delivered by drone to the pad on deck.\n"
			_print(t)
		"BUY", "ORDER":
			_buy(rest)
		"DRONE", "DELIVERY":
			var d := world.delivery
			_print("DRONE  %s\n%s" % [d.status_text(), ("QUEUED: %d item(s) for the next trip\n" % d.queue.size()) if not d.queue.is_empty() else ""])
		"SITES", "MOONS", "NAV":
			_print(_sites_text())
		"ROUTE", "GOTO", "SAIL":
			_route(rest)
		"BESTIARY":
			_print(_bestiary(rest))
		"CLEAR", "CLS":
			_out.text = ""
		"EXIT", "QUIT", "LOGOFF", "BYE":
			closed.emit()
		_:
			Sfx.play("warn", self, -14.0)
			_print("UNKNOWN COMMAND: %s   (type HELP)\n" % head)


func _buy(rest: String) -> void:
	if rest.is_empty():
		_print("BUY WHAT? Try STORE.\n")
		return
	var words := rest.split(" ", false)
	var qty := 1
	if words.size() > 1 and words[-1].is_valid_int():
		qty = clampi(int(words[-1]), 1, Balance.MAX_ORDER_QTY)
		words.remove_at(words.size() - 1)
	var want := " ".join(words).replace("-", "").replace(" ", "")
	var found: Array = []
	for it in Balance.STORE:
		var row: Array = it
		var key := str(row[1]).replace("-", "").replace(" ", "")
		if key.begins_with(want) or (want.length() >= 4 and key.contains(want)):
			found = row
			break
	if found.is_empty():
		Sfx.play("warn", self, -14.0)
		_print("NO SUCH ITEM: %s   (type STORE)\n" % rest)
		return
	var cost := int(found[2]) * qty
	_pending = [found, qty]
	_print("ORDER %dx %s FOR $%d?  WALLET $%d\nCONFIRM (Y) OR CANCEL (N)\n" % [qty, found[1], cost, GameState.money])


func _confirm(answer: String) -> void:
	var row: Array = _pending[0]
	var qty: int = _pending[1]
	_pending = []
	if not (answer == "Y" or answer == "YES" or answer == "CONFIRM"):
		_print("ORDER CANCELLED.\n")
		return
	var cost := int(row[2]) * qty
	if GameState.money < cost:
		Sfx.play("warn", self, -10.0)
		_print("INSUFFICIENT FUNDS. NEED $%d, HAVE $%d.\n" % [cost, GameState.money])
		return
	var ids: Array = []
	for i in qty:
		ids.append_array(row[3])
	if Net.is_client():
		# The host keeps the wallet: it charges the crew's money and calls the drone.
		world.coop.request("buy", [ids, cost])
		Sfx.play("sell", self, -8.0, 0.8)
		_print("ORDER SENT TO THE SHIP'S ACCOUNT ($%d).\nYour crate lands on the pad on deck.\n" % cost)
		return
	GameState.money -= cost
	GameState.stats_changed.emit()
	world.delivery.order(ids)
	Sfx.play("sell", self, -8.0, 0.8)
	_print("ORDER CONFIRMED. $%d CHARGED, WALLET $%d.\nDRONE %s. Your crate lands on the pad on deck.\n" % [cost, GameState.money, world.delivery.status_text()])


func _sites_text() -> String:
	var t := "DIVE SITES                DEPTH     DANGER        COST\n"
	for row in Balance.SITES:
		var r: Array = row
		var tag := ""
		if r[0] == world.location.location_id:
			tag = "<- HERE"
		elif r[0] == GameState.next_site:
			tag = "<- COURSE"
		t += "  %-22s %-9s %-13s %s  %s\n" % [r[1], r[2], r[3], ("FREE" if int(r[4]) == 0 else "$%d" % int(r[4])) if r[5] else "LOCKED", tag]
	t += "\nType ROUTE <SITE> to set course, then use the helm.\n"
	return t


func _route(rest: String) -> void:
	var want := rest.replace(" ", "")
	if want.is_empty():
		_print("ROUTE WHERE? Try SITES.\n")
		return
	for row in Balance.SITES:
		var r: Array = row
		var key := str(r[1]).replace(" ", "")
		if key.begins_with(want) or key.contains(want) or str(r[0]).to_upper().begins_with(want):
			if not r[5]:
				Sfx.play("warn", self, -14.0)
				_print("%s IS NOT CHARTED YET.\n" % r[1])
				return
			if Net.is_client():
				world.coop.request("route", [str(r[0])])
			else:
				GameState.next_site = str(r[0])
				GameState.stats_changed.emit()
			Sfx.play("sell", self, -10.0, 1.2)
			if world.location.location_id == r[0]:
				_print("COURSE SET: %s. You're already here.\n" % r[1])
			elif world.location.is_dive_site and GameState.is_quota_due():
				_print("COURSE SET: %s.\nQuota is due: sail to shore and sell first, then the helm\ntakes you there.\n" % r[1])
			elif world.location.is_dive_site:
				_print("COURSE SET: %s.\nUse the helm to sail there. Your remaining dives carry over.\n" % r[1])
			else:
				_print("COURSE SET: %s.\nThe helm sails there once your quota is met.\n" % r[1])
			return
	Sfx.play("warn", self, -14.0)
	_print("NO SUCH SITE: %s   (type SITES)\n" % rest)


func _status_text() -> String:
	var cargo_n := world.boat.get_cargo_items().size() + world.boat.get_loose_items().size()
	return "QUOTA #%d      $%d / $%d%s\nDIVES          %d of %d used\nWALLET         $%d\nCARGO          %d item(s), about $%d\nSITE           %s\nCOURSE         %s\n" % [
		GameState.quotas_met + 1, GameState.sold_this_cycle, GameState.quota, "   ** DUE **" if GameState.is_quota_due() else "",
		GameState.dives_done, Balance.DIVES_PER_QUOTA, GameState.money, cargo_n, world.boat.cargo_value(),
		world.location.display_name.to_upper(), GameState.site_name(GameState.next_site).to_upper()]


func _bestiary(which: String) -> String:
	if which.begins_with("SHARK"):
		return "REEF SHARK  (Carcharhinus sp.)\nPatrols the reef. Circles before it charges: when it stops,\nfaces you and thrashes its tail, it is coming. It will chase\na fleeing diver and it is faster than you.\nCOUNTER: get somewhere it cannot fit. Shelters, tight arches,\nthe bell. It smells blood from far away.\n"
	if which.begins_with("EEL") or which.begins_with("MORAY"):
		return "GIANT MORAY  (Gymnothorax sp.)\nLives in holes in the reef walls and never leaves them.\nGlowing eyes and a hiss mean you are too close. Linger and\nit WILL come out - up to 5 m - to bite.\nCOUNTER: keep your distance. Take another channel.\n"
	if which.begins_with("DIVER") or which.begins_with("HAUNT") or which.begins_with("DROWN"):
		return "THE DROWNED DIVERS\nA salvage crew lost on the liner. Three of them still walk her\ndecks, each in his own part of the ship. You will HEAR them\nfirst: regulator breathing, lead boots on the deck plates.\nWhen one sees you he stops and stares. Then he swims at you.\nGreen: searching. Orange: hunting. RED: aiming. Move.\nHe reloads slowly and comes in swinging while he does.\nThey never leave the ship, but will shoot out of windows,\nhatches and breaches.\nCOUNTER: break line of sight, change rooms, get out of his\npart of the ship. Lamp off and he sees less. 3 spears drive\none off for a while.\n"
	if which.begins_with("OLM") or which.begins_with("PROTEUS") or which.begins_with("SALAM"):
		return "CAVE OLM  (Proteus giganteus?)\nA blind white salamander seven metres long that lives in the\nBlue Hole's deep passages. It has no eyes. It HEARS you:\nfinning hard, sprinting, your exhaled bubbles, gunfire,\ndropped scrap. Listen for its clicking. A roar means it has\nyou. It is fast in open water.\nCOUNTER: stop moving and HOLD YOUR BREATH (Q) until it loses\nyou. It cannot follow you into squeezes. Spears drive it off.\n"
	if which.begins_with("MINE") or which.begins_with("SEA MINE"):
		return "SEA MINES\nOld contact mines, still moored on their chains around the\nwreck and in the bigger cave rooms. Touch one and it goes off.\nNothing within 4 m survives. Hurts out to 9 m. Very loud.\nTELLS: the chain clinks when you're near. Use your lamp.\nA spear sets one off from a safe distance.\n"
	if which.begins_with("ANGLER") or which.begins_with("LURE"):
		return "ANGLERFISH\nHangs in the dark at the back of quiet side rooms with a\nlure dangling out over the floor. The lure looks like scrap.\nIt even glitters like scrap.\nTELLS: it floats a hand above the floor and bobs. A thin\nthread runs from it up into the dark. Scanning it says ???.\nA creak, and the lure twitches, just before it strikes.\nIt bites very hard. 3 spears kill one.\n"
	if which.begins_with("STALA") or which.begins_with("ROCK"):
		return "LOOSE STALACTITES\nSome of the big ones hang by a thread of rock. Listen for\ngrit trickling down and watch for falling sand.\nCOUNTER: if you hear it, don't swim under it. If it cracks,\nmove sideways, fast.\n"
	return "BESTIARY - known species\n  SHARK\n  MORAY\n  DIVER\n  OLM\n  ANGLER\n  STALACTITE\n  MINE\nType BESTIARY <NAME>.\n"


func _refocus() -> void:
	if not is_inside_tree():
		return
	_cmd.grab_focus()
	_cmd.edit()


## Clicking anywhere on the terminal puts you back in the input line.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_refocus()
