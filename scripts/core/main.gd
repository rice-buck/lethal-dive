extends Node
## Entry point (scenes/main.tscn). Shows menus, starts/ends runs, handles pause and dev hotkeys.

var world: World = null
var hud: Hud = null
var dev_panel: DevPanel = null
var menus: Menus
var screen_filter: ScreenFilter
var paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	screen_filter = ScreenFilter.new()
	add_child(screen_filter)
	menus = Menus.new()
	add_child(menus)
	menus.setup(self)
	menus.show_main()
	GameState.update_mouse()
	Net.joined_game.connect(_on_joined)
	Net.connection_failed.connect(_on_net_failed)
	Net.session_ended.connect(_on_session_ended)
	# With the Steam add-on, talk to Steam from the start: that's how an invite or a friend's
	# "Join Game" reaches us while we're sitting in the menu.
	if SteamLink.is_installed():
		SteamLink.get_or_create()
	# Synthesize all sound effects once (takes a moment) right after the menu appears.
	get_tree().create_timer(0.1).timeout.connect(_preload_sfx)


func _preload_sfx() -> void:
	Sfx.preload_all()


## Single player (offline) or hosting a co-op game: either way this machine runs the game.
func start_game(sandbox: bool) -> void:
	_teardown()
	GameState.new_game(sandbox)
	Dev.reset(sandbox)
	_build_game()
	world.begin()


## Host a co-op game over IP (friends join with your address).
func host_game(sandbox: bool) -> void:
	if not Net.host_ip():
		menus.show_message("Couldn't host", Net.last_error)
		return
	start_game(sandbox)


## Host through Steam: friends join from your Steam profile or an invite.
func host_steam(sandbox: bool) -> void:
	var link := SteamLink.get_or_create()
	if link == null or not link.available():
		menus.show_message("Steam isn't available", SteamLink.why_unavailable())
		return
	menus.show_connecting("Creating a Steam lobby...")
	link.host(func(ok: bool, err: String) -> void:
		if ok:
			start_game(sandbox)
		else:
			menus.show_message("Couldn't host on Steam", err))


func join_game(address: String) -> void:
	if not Net.join_ip(address):
		menus.show_message("Couldn't join", Net.last_error)
		return
	menus.show_connecting("Connecting to %s ..." % (address if address.strip_edges() != "" else "127.0.0.1"))


func _on_joined(state: Dictionary) -> void:
	_teardown()
	GameState.net_apply(state["gs"])
	GameState.in_game = true
	Dev.reset(false)
	_build_game()
	world.coop.apply_welcome(state)
	world.begin()


func _on_net_failed(reason: String) -> void:
	if GameState.in_game and world != null:
		quit_to_menu()
	menus.show_message("Couldn't join the crew", reason)


func _on_session_ended(reason: String) -> void:
	if GameState.in_game:
		quit_to_menu()
	menus.show_message("Session over", reason)


func _build_game() -> void:
	hud = Hud.new()
	add_child(hud)
	world = World.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	hud.setup(world)
	world.setup(hud)
	world.game_over.connect(_on_game_over)
	if Net.is_host():
		dev_panel = DevPanel.new()
		add_child(dev_panel)
		dev_panel.setup(world)
	menus.hide_all()
	GameState.update_mouse()


func _teardown() -> void:
	get_tree().paused = false
	paused = false
	Engine.time_scale = 1.0
	if dev_panel != null:
		dev_panel.queue_free()
		dev_panel = null
	if hud != null:
		hud.queue_free()
		hud = null
	if world != null:
		world.queue_free()
		world = null


func _unhandled_input(event: InputEvent) -> void:
	if not GameState.in_game:
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if hud != null and hud.has_modal():
			hud.close_modal()
		elif dev_panel != null and dev_panel.is_open():
			dev_panel.set_open(false)
		elif paused:
			resume()
		else:
			pause()
	elif paused:
		return
	elif event.is_action_pressed("dev_panel"):
		get_viewport().set_input_as_handled()
		if dev_panel != null and (hud == null or not hud.has_modal()):
			dev_panel.toggle()
	elif event.is_action_pressed("dev_god"):
		GameState.toast("God mode %s" % ("ON" if Dev.toggle("god_mode") else "OFF"), 1.5)
	elif event.is_action_pressed("dev_noclip"):
		GameState.toast("Noclip %s" % ("ON" if Dev.toggle("noclip") else "OFF"), 1.5)


func pause() -> void:
	if paused:
		return
	paused = true
	# A shared game can't stop for one player: the menu opens but the sea keeps going.
	if not Net.is_online():
		get_tree().paused = true
	menus.show_pause()
	GameState.push_ui()


func resume() -> void:
	if not paused:
		return
	paused = false
	get_tree().paused = false
	menus.hide_all()
	GameState.pop_ui()


func quit_to_menu() -> void:
	_teardown()
	Net.leave()
	GameState.end_game()
	menus.show_main()


func _on_game_over(summary: String) -> void:
	_teardown()
	Net.leave()
	GameState.end_game()
	menus.show_game_over(summary)
