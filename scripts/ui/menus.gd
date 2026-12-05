class_name Menus
extends CanvasLayer
## Main menu, pause menu, controls screen and game-over screen.

const CONTROLS_TEXT := """MOVE            W A S D
LOOK            Mouse
JUMP / SWIM UP  Space
SWIM DOWN       C  or  Ctrl
SPRINT          Shift   (limited stamina, burns air faster underwater)
INTERACT        E   (pick up, lever, helm, terminal, merchant)
DROP            G   (inside the bell = stow it on the racks)
USE ITEM        Left click   (flare, gear, spear gun, lay guideline)
HEADLAMP        F   (when you're wearing one)
HOLD BREATH     Hold Q   (no bubbles, no noise: hide from things that hear)
DIVE WATCH      Hold V   (depth + air left in your tank)
SCAN            Right click   (name + value of scrap right next to you)
SLOTS           1-4 or mouse wheel
PUSH TO TALK    T   (co-op, if you switched voice to push-to-talk)
PAUSE           Esc
DEV PANEL       `  (backtick)  or  F1
GOD / NOCLIP    F2 / F3      (Mac: you may need to hold fn)"""

var main   # the Main node (scripts/core/main.gd); untyped so its methods are called dynamically
var _bg: ColorRect
var _main_panel: Control
var _pause_panel: Control
var _controls_panel: Control
var _over_panel: Control
var _over_text: Label
var _controls_back: Callable
var _coop_panel: Control
var _name_edit: LineEdit
var _addr_edit: LineEdit
var _steam_btn: Button
var _voice_btn: Button
var _mic_btn: Button
var _connect_panel: Control
var _connect_label: Label
var _msg_panel: Control
var _msg_title: Label
var _msg_text: Label
var _pause_info: Label
var _invite_btn: Button
var _steam_status: Label
var _friends_panel: Control
var _friends_list: VBoxContainer


func setup(main_node) -> void:
	main = main_node
	name = "Menus"
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS

	_bg = ColorRect.new()
	_bg.color = Color(0.02, 0.09, 0.13)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)

	_main_panel = _panel()
	var v := _main_panel.get_child(0)
	_title(v, "LETHAL DIVE", 64, Color(1.0, 0.82, 0.2))
	_title(v, "prototype — phase 8: co-op", 18, Color(0.6, 0.8, 0.85))
	_spacer(v)
	_button(v, "New Game", func() -> void: main.start_game(false))
	_button(v, "Co-op (up to 4 divers)", show_coop)
	_button(v, "Sandbox Mode", func() -> void: main.start_game(true))
	_small(v, "Sandbox: god mode + inspector on, unlimited flares, $9999.\nThe dev panel ( ` or F1 ) works in both modes.")
	_button(v, "Controls", func() -> void: show_controls(show_main))
	_filter_button(v)
	_button(v, "Quit", func() -> void: get_tree().quit())

	_pause_panel = _panel()
	var pv := _pause_panel.get_child(0)
	_title(pv, "PAUSED", 48, Color(1.0, 0.82, 0.2))
	_spacer(pv)
	_pause_info = _small(pv, "")
	_pause_info.add_theme_font_size_override("font_size", 16)
	_button(pv, "Resume", func() -> void: main.resume())
	_invite_btn = Button.new()
	_invite_btn.text = "Invite Steam friends"
	_invite_btn.custom_minimum_size = Vector2(300, 48)
	_invite_btn.add_theme_font_size_override("font_size", 20)
	_invite_btn.pressed.connect(func() -> void:
		var l := SteamLink.get_or_create()
		if l != null:
			l.invite())
	pv.add_child(_invite_btn)
	_button(pv, "Controls", func() -> void: show_controls(show_pause))
	_filter_button(pv)
	_button(pv, "Quit to Main Menu", func() -> void: main.quit_to_menu())

	_controls_panel = _panel()
	var cv := _controls_panel.get_child(0)
	_title(cv, "CONTROLS", 40, Color(1.0, 0.82, 0.2))
	var mono := _small(cv, CONTROLS_TEXT)
	mono.add_theme_font_size_override("font_size", 17)
	mono.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button(cv, "Back", func() -> void: _controls_back.call())

	_over_panel = _panel()
	var ov := _over_panel.get_child(0)
	_title(ov, "FIRED.", 64, Color(0.9, 0.2, 0.15))
	_title(ov, "The company has no use for divers who miss quota.", 18, Color(0.85, 0.85, 0.85))
	_over_text = _small(ov, "")
	_over_text.add_theme_font_size_override("font_size", 20)
	_spacer(ov)
	_button(ov, "Main Menu", func() -> void: show_main())

	_build_coop()

	hide_all()


func _build_coop() -> void:
	_coop_panel = _panel()
	var v := _coop_panel.get_child(0)
	_title(v, "CO-OP", 48, Color(1.0, 0.82, 0.2))
	_small(v, "Up to 4 divers. Mac and Windows play together. Everyone needs the same version of the game.")
	_spacer(v)
	var nh := HBoxContainer.new()
	nh.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(nh)
	var nl := Label.new()
	nl.text = "Your name  "
	nl.add_theme_font_size_override("font_size", 18)
	nh.add_child(nl)
	_name_edit = LineEdit.new()
	_name_edit.text = Net.my_name
	_name_edit.max_length = 20
	_name_edit.custom_minimum_size = Vector2(220, 40)
	_name_edit.text_changed.connect(func(t: String) -> void: Net.set_my_name(t))
	nh.add_child(_name_edit)
	_spacer(v)
	_button(v, "Host a game (same Wi-Fi / IP)", func() -> void: main.host_game(false))
	_button(v, "Host a game on Steam", func() -> void: main.host_steam(false))
	_steam_btn = v.get_child(v.get_child_count() - 1)
	_button(v, "Join a Steam friend", show_friends)
	_steam_status = _small(v, "")
	_spacer(v)
	var jh := HBoxContainer.new()
	jh.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(jh)
	_addr_edit = LineEdit.new()
	_addr_edit.placeholder_text = "host's address, e.g. 192.168.1.20"
	_addr_edit.text = str(Net.get_setting("coop", "last_address", ""))
	_addr_edit.custom_minimum_size = Vector2(300, 44)
	jh.add_child(_addr_edit)
	var jb := Button.new()
	jb.text = "Join"
	jb.custom_minimum_size = Vector2(110, 44)
	jb.add_theme_font_size_override("font_size", 20)
	jb.pressed.connect(func() -> void:
		Net.set_setting("coop", "last_address", _addr_edit.text.strip_edges())
		main.join_game(_addr_edit.text))
	jh.add_child(jb)
	_small(v, "Steam: accept your friend's invite (or Join Game on their Steam profile) and you're in.
Same Wi-Fi: type the address shown in the host's pause menu.
Over the internet without Steam: the host forwards UDP port %d on their router." % Net.PORT)
	_spacer(v)
	_button(v, "", func() -> void:
		Voice.set_push_to_talk(not Voice.push_to_talk)
		_sync_voice_buttons())
	_voice_btn = v.get_child(v.get_child_count() - 1)
	_button(v, "", func() -> void:
		Voice.set_mic_enabled(not Voice.mic_enabled)
		_sync_voice_buttons())
	_mic_btn = v.get_child(v.get_child_count() - 1)
	_button(v, "Back", show_main)

	_connect_panel = _panel()
	var cv := _connect_panel.get_child(0)
	_connect_label = _title(cv, "Connecting...", 26, Color(0.85, 0.92, 0.95))
	_button(cv, "Cancel", func() -> void:
		Net.leave()
		show_coop())

	_friends_panel = _panel()
	var fv := _friends_panel.get_child(0)
	_title(fv, "JOIN A STEAM FRIEND", 36, Color(1.0, 0.82, 0.2))
	_small(fv, "Friends hosting Lethal Dive on Steam right now (Steam shows them playing \"Spacewar\").")
	_friends_list = VBoxContainer.new()
	_friends_list.add_theme_constant_override("separation", 8)
	fv.add_child(_friends_list)
	_button(fv, "Refresh", show_friends)
	_button(fv, "Back", show_coop)

	_msg_panel = _panel()
	var mv := _msg_panel.get_child(0)
	_msg_title = _title(mv, "", 36, Color(1.0, 0.82, 0.2))
	_msg_text = _small(mv, "")
	_msg_text.add_theme_font_size_override("font_size", 18)
	_msg_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg_text.custom_minimum_size = Vector2(640, 0)
	_button(mv, "OK", show_main)


func _sync_voice_buttons() -> void:
	_voice_btn.text = "Voice: %s" % ("push-to-talk (hold T)" if Voice.push_to_talk else "open mic (talks when you talk)")
	_mic_btn.text = "Microphone: %s" % ("ON" if Voice.mic_enabled else "OFF (muted)")


func show_coop() -> void:
	hide_all()
	_bg.visible = true
	_name_edit.text = Net.my_name
	var steam_ok := SteamLink.is_installed()
	_steam_btn.disabled = not steam_ok
	_steam_btn.text = "Host a game on Steam" if steam_ok else "Host on Steam (needs the GodotSteam add-on)"
	_steam_status.text = SteamLink.status_line()
	_sync_voice_buttons()
	_coop_panel.visible = true


func show_friends() -> void:
	hide_all()
	_bg.visible = true
	for c in _friends_list.get_children():
		c.queue_free()
	var link := SteamLink.get_or_create()
	if link == null or not link.available():
		_small(_friends_list, SteamLink.status_line())
	else:
		var found := link.hosting_friends()
		if found.is_empty():
			_small(_friends_list, "Nobody hosting yet. Ask your friend to Host a game on Steam, then press Refresh.")
		for f in found:
			var lobby := int(f[1])
			_button(_friends_list, "Join %s's crew" % str(f[0]), func() -> void: link.join_lobby(lobby))
	_friends_panel.visible = true


func show_connecting(text: String) -> void:
	hide_all()
	_bg.visible = true
	_connect_label.text = text
	_connect_panel.visible = true


func show_message(title: String, text: String) -> void:
	hide_all()
	_bg.visible = true
	_msg_title.text = title
	_msg_text.text = text
	_msg_panel.visible = true


var _filter_buttons: Array = []


## "Screen filter: ON/OFF" (the retro posterized CRT look). Saved between sessions.
func _filter_button(parent: Node) -> void:
	ScreenFilter.load_settings()
	_button(parent, "", func() -> void:
		ScreenFilter.set_enabled(not ScreenFilter.enabled)
		_sync_filter_buttons())
	var b: Button = parent.get_child(parent.get_child_count() - 1)
	_filter_buttons.append(b)
	_sync_filter_buttons()


func _sync_filter_buttons() -> void:
	for b in _filter_buttons:
		(b as Button).text = "Retro screen filter: %s" % ("ON" if ScreenFilter.enabled else "OFF")


func _panel() -> Control:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	c.add_child(v)
	# CenterContainer's first child is the VBox; callers grab it with get_child(0).
	return c


func _title(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _small(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.7, 0.8, 0.82))
	parent.add_child(l)
	return l


func _spacer(parent: Node) -> void:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, 16)
	parent.add_child(s)


func _button(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 48)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	parent.add_child(b)


func hide_all() -> void:
	_bg.visible = false
	_main_panel.visible = false
	_pause_panel.visible = false
	_controls_panel.visible = false
	_over_panel.visible = false
	if _coop_panel != null:
		_coop_panel.visible = false
		_friends_panel.visible = false
		_connect_panel.visible = false
		_msg_panel.visible = false


func show_main() -> void:
	hide_all()
	_bg.visible = true
	_main_panel.visible = true


func show_pause() -> void:
	hide_all()
	_pause_info.visible = Net.is_online()
	_invite_btn.visible = Net.is_online() and Net.transport == "steam"
	if Net.is_online():
		var names: Array = []
		for id in Net.peers:
			names.append(Net.peer_name(int(id)))
		var t := "Crew: %s\n" % ", ".join(PackedStringArray(names))
		if Net.is_host():
			if Net.transport == "steam":
				t += "Hosting on Steam: friends join from your Steam profile or an invite."
			else:
				t += "Hosting. Same Wi-Fi: friends join with  %s\n(Over the internet: forward UDP port %d to this computer.)" % [_local_address(), Net.PORT]
			t += "\nThe game keeps running while this menu is open."
		else:
			t += "Diving with %s's crew. The game keeps running while this menu is open." % Net.peer_name(1)
		_pause_info.text = t
	_pause_panel.visible = true


static func _local_address() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		var s := str(a)
		if s.count(".") != 3 or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			return s
		if best == "":
			best = s
	return best if best != "" else "(no network found)"


func show_controls(back: Callable) -> void:
	_controls_back = back
	var was_bg := _bg.visible
	hide_all()
	_bg.visible = was_bg
	_controls_panel.visible = true


func show_game_over(summary: String) -> void:
	hide_all()
	_bg.visible = true
	_over_text.text = summary
	_over_panel.visible = true
