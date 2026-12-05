extends Node
## Co-op networking (up to 4 divers). Listen-server model: the host runs the game for real
## (monsters, items, the bell, money) and everyone else mirrors it. Each player moves their own
## diver and reports where it is; the host relays that to the others.
##
## Everything goes through this one node (fixed path /root/Net), so nothing depends on the
## procedurally built scene having identical node names on every machine:
##   send(kind, args)        reliable message to everyone (host -> clients, or client -> all via relay)
##   send_to(peer, kind, args)
##   to_host(kind, args)     a request for the host (runs locally when you are the host)
##   send_u(kind, args)      unreliable, for snapshots that are resent constantly anyway
## Receivers register with on(kind, callable(sender: int, args: Array)).
##
## Transports: plain IP (ENet, LAN or port-forwarded) and Steam (when the GodotSteam add-on is
## installed, see SteamLink). Mac and Windows talk to each other on both.

signal lobby_changed
signal joined_game(state: Dictionary)
signal connection_failed(reason: String)
signal session_ended(reason: String)

const PORT := 24070
const MAX_PLAYERS := 4
## Bump whenever messages change so mismatched builds refuse each other instead of desyncing.
const PROTOCOL := "lethal-dive-coop-1"
const SNAPSHOT_HZ := 20.0

enum Mode { OFFLINE, HOST, CLIENT }

var mode: Mode = Mode.OFFLINE
var transport := "ip"            # "ip" or "steam"
var my_name := "Diver"
var peers: Dictionary = {}       # peer id -> {"name": String, "platform": String}
var last_error := ""
var steam: Node = null           # SteamLink, created on demand

var _handlers: Dictionary = {}   # kind -> Array[Callable]
var _pending_hello := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	my_name = _load_name()


# ------------------------------------------------------------------ state

func is_online() -> bool:
	return mode != Mode.OFFLINE


## True on the machine that owns the game (offline single player counts as host).
func is_host() -> bool:
	return mode != Mode.CLIENT


func is_client() -> bool:
	return mode == Mode.CLIENT


func my_id() -> int:
	return multiplayer.get_unique_id() if is_online() else 1


func player_count() -> int:
	return maxi(peers.size(), 1)


func peer_name(id: int) -> String:
	if peers.has(id):
		return str(peers[id]["name"])
	return "Diver %d" % id


# ------------------------------------------------------------------ hosting / joining

func host_ip(port: int = PORT) -> bool:
	leave()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		last_error = "Couldn't open port %d (is another game already hosting?)" % port
		return false
	p.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = p
	transport = "ip"
	_become_host()
	return true


func join_ip(address: String, port: int = PORT) -> bool:
	leave()
	address = address.strip_edges()
	if address == "":
		address = "127.0.0.1"
	if ":" in address and address.count(":") == 1:
		var parts := address.split(":")
		address = parts[0]
		port = int(parts[1])
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(address, port)
	if err != OK:
		last_error = "Couldn't start connecting to %s" % address
		return false
	p.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = p
	transport = "ip"
	mode = Mode.CLIENT
	_pending_hello = true
	return true


## Used by SteamLink once its MultiplayerPeer is ready.
func use_peer(p: MultiplayerPeer, as_host: bool, via: String) -> void:
	multiplayer.multiplayer_peer = p
	transport = via
	if as_host:
		_become_host()
	else:
		mode = Mode.CLIENT
		_pending_hello = true


func _become_host() -> void:
	mode = Mode.HOST
	peers = {1: {"name": my_name, "platform": OS.get_name()}}
	lobby_changed.emit()


func leave() -> void:
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if steam != null:
		steam.call("leave_lobby")
	mode = Mode.OFFLINE
	peers.clear()
	_pending_hello = false
	lobby_changed.emit()


func kick(id: int, reason: String) -> void:
	if not is_host() or id == 1:
		return
	send_to(id, "kicked", [reason])
	get_tree().create_timer(0.3).timeout.connect(func() -> void:
		if multiplayer.multiplayer_peer != null and id in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(id))


# ------------------------------------------------------------------ connection events

## Building a dive site can freeze a machine for a while (the cave especially). Don't let the
## connection give up on it: allow up to 3 minutes of silence before calling a peer gone.
func _relax_timeouts(id: int) -> void:
	var mp := multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer:
		var pp := (mp as ENetMultiplayerPeer).get_peer(id)
		if pp != null:
			pp.set_timeout(256, 60000, 180000)


func _on_connected() -> void:
	_relax_timeouts(1)
	if _pending_hello:
		_pending_hello = false
		rpc_id(1, "_r", "hello", [PROTOCOL, my_name, OS.get_name()])


func _on_connect_failed() -> void:
	var reason := "Couldn't reach the host. Check the address, and that the host's port %d is open." % PORT
	leave()
	connection_failed.emit(reason)


func _on_server_gone() -> void:
	leave()
	session_ended.emit("The host ended the session.")


func _on_peer_connected(id: int) -> void:
	_relax_timeouts(id)    # then wait for its hello


func _on_peer_disconnected(id: int) -> void:
	if not peers.has(id):
		return
	var who := peer_name(id)
	peers.erase(id)
	lobby_changed.emit()
	_dispatch("peer_left", id, [id, who])
	if is_host():
		send("peers", [peers])
		send("peer_left", [id, who])


## Host: a client said hello. Accept it (and hand it the whole game) or turn it away.
func _host_hello(sender: int, args: Array) -> void:
	var proto := str(args[0])
	if proto != PROTOCOL:
		kick(sender, "Version mismatch: the host runs %s, you run %s. Update both copies." % [PROTOCOL, proto])
		return
	if peers.size() >= MAX_PLAYERS:
		kick(sender, "The crew is full (%d divers)." % MAX_PLAYERS)
		return
	var block := ""
	var handlers: Array = _handlers.get("can_join", [])
	for h in handlers:
		block = str((h as Callable).call(sender, []))
	if block != "":
		kick(sender, block)
		return
	var nm := str(args[1]).strip_edges().left(20)
	if nm == "":
		nm = "Diver"
	# Same name twice is confusing over voice: number the newcomer.
	var base := nm
	var n := 2
	while _name_taken(nm):
		nm = "%s %d" % [base, n]
		n += 1
	peers[sender] = {"name": nm, "platform": str(args[2])}
	lobby_changed.emit()
	send("peers", [peers])
	_dispatch("peer_joined", sender, [sender])


func _name_taken(nm: String) -> bool:
	for id in peers:
		if str(peers[id]["name"]) == nm:
			return true
	return false


# ------------------------------------------------------------------ messaging

func on(kind: String, cb: Callable) -> void:
	if not _handlers.has(kind):
		_handlers[kind] = []
	(_handlers[kind] as Array).append(cb)


## Drop every handler bound to `owner` (a World being torn down).
func off_owner(owner: Object) -> void:
	for kind in _handlers.keys():
		var keep: Array = []
		for cb in _handlers[kind]:
			var c := cb as Callable
			if c.is_valid() and c.get_object() != owner:
				keep.append(c)
		_handlers[kind] = keep


func send(kind: String, args: Array = []) -> void:
	if is_online():
		rpc("_r", kind, args)


func send_to(peer: int, kind: String, args: Array = []) -> void:
	if not is_online():
		return
	if peer == my_id():
		_dispatch(kind, peer, args)
	else:
		rpc_id(peer, "_r", kind, args)


func to_host(kind: String, args: Array = []) -> void:
	if is_host():
		_dispatch(kind, my_id(), args)
	else:
		rpc_id(1, "_r", kind, args)


func send_u(kind: String, args: Array = []) -> void:
	if is_online():
		rpc("_u", kind, args)


func send_u_to(peer: int, kind: String, args: Array = []) -> void:
	if is_online() and peer != my_id():
		rpc_id(peer, "_u", kind, args)


func send_voice(frame: PackedByteArray) -> void:
	if is_online():
		rpc("_v", frame)


@rpc("any_peer", "call_remote", "reliable", 0)
func _r(kind: String, args: Array) -> void:
	var sender := multiplayer.get_remote_sender_id()
	# Only the host may say how the world is; clients may only ask (or report their own diver).
	if sender != 1 and not _client_may_send(kind):
		return
	match kind:
		"hello":
			if is_host():
				_host_hello(sender, args)
			return
		"peers":
			if sender == 1:
				peers = args[0]
				lobby_changed.emit()
			return
		"kicked":
			var reason := str(args[0])
			leave()
			connection_failed.emit(reason)
			return
		"welcome":
			if sender == 1:
				joined_game.emit(args[0])
			return
	_dispatch(kind, sender, args)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _u(kind: String, args: Array) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 1 and not _client_may_send(kind):
		return
	_dispatch(kind, sender, args)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _v(frame: PackedByteArray) -> void:
	_dispatch("voice", multiplayer.get_remote_sender_id(), [frame])


## Messages a client is allowed to originate: requests to the host and its own diver's state.
const CLIENT_KINDS := ["hello", "ps", "req", "died", "noise", "air", "chat"]


func _client_may_send(kind: String) -> bool:
	return kind in CLIENT_KINDS


func _dispatch(kind: String, sender: int, args: Array) -> void:
	var handlers: Array = _handlers.get(kind, [])
	for h in handlers:
		var c := h as Callable
		if c.is_valid():
			c.call(sender, args)


# ------------------------------------------------------------------ name

func set_my_name(n: String) -> void:
	n = n.strip_edges().left(20)
	if n == "":
		n = "Diver"
	my_name = n
	var cf := ConfigFile.new()
	cf.load("user://settings.cfg")
	cf.set_value("coop", "name", n)
	cf.save("user://settings.cfg")


func _load_name() -> String:
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") == OK:
		return str(cf.get_value("coop", "name", _default_name()))
	return _default_name()


func _default_name() -> String:
	var u := OS.get_environment("USERNAME")
	if u == "":
		u = OS.get_environment("USER")
	return u.capitalize().left(20) if u != "" else "Diver"


func get_setting(section: String, key: String, default: Variant) -> Variant:
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") == OK:
		return cf.get_value(section, key, default)
	return default


func set_setting(section: String, key: String, value: Variant) -> void:
	var cf := ConfigFile.new()
	cf.load("user://settings.cfg")
	cf.set_value(section, key, value)
	cf.save("user://settings.cfg")
