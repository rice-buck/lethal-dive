class_name SteamLink
extends Node
## Steam co-op: lobbies (host, invite, join from a friend's profile) and a MultiplayerPeer that
## carries the game's messages over Steam's relay network, so nobody has to open router ports.
##
## Needs the GodotSteam GDExtension add-on (addons/godotsteam) and the Steam client running and
## logged in. Without the add-on the game still runs: the Steam buttons just say what's missing.
## Until Lethal Dive has its own Steam app id it uses Valve's public test app (480, "Spacewar"),
## so friends see you "playing Spacewar". Both of you need your own Steam accounts.

const APP_ID := 480
const LOBBY_TYPE_FRIENDS_ONLY := 1

static var _inst: SteamLink = null

var steam: Object = null
var lobby_id := 0
var peer: SteamPeer = null
var _host_cb: Callable
var _ready_ok := false
var _init_error := ""


static func is_installed() -> bool:
	return Engine.has_singleton("Steam") or ClassDB.class_exists("Steam")


static func why_unavailable() -> String:
	if not is_installed():
		return "The GodotSteam add-on isn't in this copy of the game yet. Hosting over IP works without it."
	if _inst != null and _inst._init_error != "":
		return _inst._init_error
	return "Steam didn't start. Make sure the Steam app is running and you're logged in."


static func get_or_create() -> SteamLink:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	if not is_installed():
		return null
	_inst = SteamLink.new()
	_inst.name = "SteamLink"
	Net.steam = _inst
	# Deferred: we may be called while the main scene is still being set up, and a node added to
	# the root then is silently dropped (no _process = Steam's replies never get read).
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_inst)
	_inst._init_steam()
	return _inst


func available() -> bool:
	return _ready_ok


func _init_steam() -> void:
	steam = Engine.get_singleton("Steam") if Engine.has_singleton("Steam") else null
	if steam == null:
		_init_error = "GodotSteam is installed but its Steam singleton is missing (restart the editor once)."
		return
	OS.set_environment("SteamAppId", str(APP_ID))
	OS.set_environment("SteamGameId", str(APP_ID))
	var res: Variant = null
	if steam.has_method("steamInitEx"):
		res = steam.call("steamInitEx")
	elif steam.has_method("steamInit"):
		res = steam.call("steamInit")
	var ok := false
	if res is Dictionary:
		var d := res as Dictionary
		var vb := str(d.get("verbal", "")).to_lower()
		ok = int(d.get("status", -1)) == 0 or vb.contains("ok") or vb.contains("success") or vb.contains("active")
		if not ok:
			_init_error = "Steam said: %s" % str(d.get("verbal", d))
	elif res is bool:
		ok = res
	elif res is int:
		ok = int(res) == 0
	if not ok and steam.has_method("loggedOn"):
		ok = bool(steam.call("loggedOn"))
	_ready_ok = ok
	if not ok:
		if _init_error == "":
			_init_error = "Steam didn't start. Make sure the Steam app is running and you're logged in."
		return
	_connect_sig("lobby_created", _on_lobby_created)
	_connect_sig("lobby_joined", _on_lobby_joined)
	_connect_sig("join_requested", _on_join_requested)
	_connect_sig("join_game_requested", _on_join_game_requested)
	_connect_sig("network_messages_session_request", _on_session_request)
	_connect_sig("network_messages_session_failed", _on_session_failed)
	# Launched from a friend's invite while the game wasn't running: "+connect_lobby <id>".
	var args := OS.get_cmdline_args()
	for i in args.size():
		if args[i] == "+connect_lobby" and i + 1 < args.size():
			call_deferred("join_lobby", int(args[i + 1]))


func _connect_sig(sig: String, cb: Callable) -> void:
	if steam.has_signal(sig) and not steam.is_connected(sig, cb):
		steam.connect(sig, cb)


func _process(_d: float) -> void:
	pump()


## Let Steam deliver its replies (lobby made, invite accepted, messages...). Every frame.
func pump() -> void:
	if _ready_ok and steam.has_method("run_callbacks"):
		steam.call("run_callbacks")


func my_steam_id() -> int:
	return int(steam.call("getSteamID"))


func persona_name() -> String:
	return str(steam.call("getPersonaName"))


# ------------------------------------------------------------------ hosting

func host(done: Callable) -> void:
	_host_cb = done
	steam.call("createLobby", LOBBY_TYPE_FRIENDS_ONLY, Net.MAX_PLAYERS)
	# Never leave the player staring at "Creating a Steam lobby..." forever.
	(Engine.get_main_loop() as SceneTree).create_timer(15.0).timeout.connect(func() -> void:
		if _host_cb.is_valid():
			var cb := _host_cb
			_host_cb = Callable()
			cb.call(false, "Steam didn't answer within 15 seconds. Check the Steam app is running and logged in, then try again."))


func _on_lobby_created(result: int, new_lobby: int) -> void:
	if result != 1:
		if _host_cb.is_valid():
			var cb0 := _host_cb
			_host_cb = Callable()
			cb0.call(false, "Steam couldn't create a lobby (error %d)." % result)
		return
	if not _host_cb.is_valid():
		return    # we already gave up waiting
	lobby_id = new_lobby
	steam.call("setLobbyJoinable", lobby_id, true)
	steam.call("setLobbyData", lobby_id, "game", "lethal-dive")
	steam.call("setLobbyData", lobby_id, "protocol", Net.PROTOCOL)
	steam.call("setLobbyData", lobby_id, "name", "%s's crew" % persona_name())
	if steam.has_method("setRichPresence"):
		steam.call("setRichPresence", "connect", "+connect_lobby %d" % lobby_id)
		steam.call("setRichPresence", "status", "Diving (crew of up to %d)" % Net.MAX_PLAYERS)
	peer = SteamPeer.new()
	peer.start_host(self)
	if Net.my_name == "Diver" or Net.my_name == "":
		Net.set_my_name(persona_name())
	Net.use_peer(peer, true, "steam")
	var cb := _host_cb
	_host_cb = Callable()
	cb.call(true, "")


func invite() -> void:
	if lobby_id != 0:
		steam.call("activateGameOverlayInviteDialog", lobby_id)


# ------------------------------------------------------------------ joining

## Steam friends who are in a Lethal Dive (Spacewar 480) lobby right now: [[name, lobby id], ...]
func hosting_friends() -> Array:
	var out: Array = []
	if not _ready_ok:
		return out
	var flags := 4    # k_EFriendFlagImmediate: actual friends
	var n := int(steam.call("getFriendCount", flags))
	for i in n:
		var fid := int(steam.call("getFriendByIndex", i, flags))
		var g: Variant = steam.call("getFriendGamePlayed", fid)
		if not (g is Dictionary) or (g as Dictionary).is_empty():
			continue
		var d := g as Dictionary
		var app := int(d.get("id", d.get("game_id", 0)))
		var lobby := int(d.get("lobby", d.get("steam_id_lobby", 0)))
		if app == APP_ID and lobby != 0:
			out.append([str(steam.call("getFriendPersonaName", fid)), lobby])
	return out


## One line for the menu: is Steam working on this machine?
static func status_line() -> String:
	if not is_installed():
		return "Steam: add-on not installed (Godot editor → AssetLib → GodotSteam GDExtension 4.4+)"
	var l := get_or_create()
	if l == null or not l.available():
		return "Steam: NOT connected. " + why_unavailable()
	return "Steam: connected as %s" % l.persona_name()

func _on_join_requested(lobby: int, _friend: int) -> void:
	join_lobby(lobby)


func _on_join_game_requested(_friend: int, connect_string: String) -> void:
	var parts := connect_string.split(" ")
	for i in parts.size():
		if parts[i] == "+connect_lobby" and i + 1 < parts.size():
			join_lobby(int(parts[i + 1]))


func join_lobby(lobby: int) -> void:
	if lobby == 0:
		return
	if GameState.in_game:
		GameState.toast("Leave your current game first (pause menu), then accept the invite again.", 5.0)
		return
	Net.leave()
	var m := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Main")
	if m != null and m.get("menus") != null:
		m.menus.show_connecting("Joining your friend's crew on Steam...")
	steam.call("joinLobby", lobby)


func _on_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		Net.connection_failed.emit("Steam couldn't put you in that lobby (it may be full or closed).")
		return
	lobby_id = lobby
	var owner := int(steam.call("getLobbyOwner", lobby))
	if owner == my_steam_id():
		return    # our own lobby (the host joins it automatically)
	var proto := str(steam.call("getLobbyData", lobby, "protocol"))
	if proto != "" and proto != Net.PROTOCOL:
		leave_lobby()
		Net.connection_failed.emit("Version mismatch: the host runs %s, you run %s. Update both copies." % [proto, Net.PROTOCOL])
		return
	if Net.my_name == "Diver" or Net.my_name == "":
		Net.set_my_name(persona_name())
	peer = SteamPeer.new()
	peer.start_client(self, owner)
	Net.use_peer(peer, false, "steam")


func leave_lobby() -> void:
	if lobby_id != 0 and _ready_ok:
		steam.call("leaveLobby", lobby_id)
		if steam.has_method("clearRichPresence"):
			steam.call("clearRichPresence")
	lobby_id = 0


func _on_session_request(remote: Variant) -> void:
	steam.call("acceptSessionWithUser", _to_id(remote))


func _on_session_failed(_info: Variant) -> void:
	pass


static func _to_id(v: Variant) -> int:
	if v is int:
		return v
	if v is String:
		var s := v as String
		if s.contains(":"):
			s = s.get_slice(":", 1)
		return int(s)
	if v is Dictionary:
		var d := v as Dictionary
		for k in ["remote_steam_id", "steam_id", "identity"]:
			if d.has(k):
				return _to_id(d[k])
	return int(str(v))


# ------------------------------------------------------------------ raw messages (used by SteamPeer)

func send_to(steam_id: int, data: PackedByteArray, reliable: bool) -> void:
	# k_nSteamNetworkingSend_Reliable = 8, AutoRestartBrokenSession = 32
	var flags := (8 if reliable else 0) | 32
	steam.call("sendMessageToUser", steam_id, data, flags, 0)


func receive() -> Array:
	var out: Array = []
	var msgs: Variant = steam.call("receiveMessagesOnChannel", 0, 128)
	if msgs is Array:
		for m in msgs:
			if m is Dictionary:
				var d := m as Dictionary
				var from := 0
				for k in ["remote_steam_id", "identity", "steam_id", "sender"]:
					if d.has(k):
						from = _to_id(d[k])
						break
				var payload: Variant = d.get("payload", d.get("data", PackedByteArray()))
				if payload is String:
					payload = (payload as String).to_utf8_buffer()
				out.append([from, payload])
	return out
