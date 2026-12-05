class_name SteamPeer
extends MultiplayerPeerExtension
## Godot's multiplayer over Steam Networking Messages (see SteamLink). Star topology like ENet:
## clients only talk to the host, which relays (SceneMultiplayer's server relay).
##
## Every Steam message: [type u8][godot peer id u32][channel u8][transfer mode u8] payload
##   type 0 = data, 1 = hello (client -> host), 2 = welcome (host -> client), 3 = bye

const T_DATA := 0
const T_HELLO := 1
const T_WELCOME := 2
const T_BYE := 3

var link: SteamLink
var is_host := false
var my_id := 1
var host_steam := 0
var _status := MultiplayerPeer.CONNECTION_DISCONNECTED
var _by_steam: Dictionary = {}     # steam id -> peer id
var _by_peer: Dictionary = {}      # peer id -> steam id
var _inbox: Array = []             # [from peer, channel, mode, payload]
var _target := 0
var _channel := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse := false
var _hello_t := 0.0
var _hello_tries := 0


func start_host(l: SteamLink) -> void:
	link = l
	is_host = true
	my_id = 1
	_status = MultiplayerPeer.CONNECTION_CONNECTED


func start_client(l: SteamLink, host_id: int) -> void:
	link = l
	is_host = false
	host_steam = host_id
	my_id = randi_range(2, 2147483646)
	_by_steam[host_id] = 1
	_by_peer[1] = host_id
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	_send_ctrl(host_id, T_HELLO)


func _header(type: int, ch: int, mode: int) -> PackedByteArray:
	var h := PackedByteArray()
	h.resize(7)
	h[0] = type
	h.encode_u32(1, my_id)
	h[5] = ch
	h[6] = mode
	return h


func _send_ctrl(steam_id: int, type: int) -> void:
	link.send_to(steam_id, _header(type, 0, 0), true)


func _poll() -> void:
	if link == null:
		return
	if _status == MultiplayerPeer.CONNECTION_CONNECTING:
		_hello_t -= 0.016
		if _hello_t <= 0.0:
			_hello_t = 1.0
			_hello_tries += 1
			_send_ctrl(host_steam, T_HELLO)
			if _hello_tries > 15:
				_status = MultiplayerPeer.CONNECTION_DISCONNECTED
				emit_signal("peer_disconnected", 1)
	for m in link.receive():
		var from_steam: int = m[0]
		var data: PackedByteArray = m[1]
		if data.size() < 7:
			continue
		var type := data[0]
		var pid := data.decode_u32(1)
		match type:
			T_HELLO:
				if is_host and not _refuse:
					if not _by_steam.has(from_steam):
						_by_steam[from_steam] = pid
						_by_peer[pid] = from_steam
						emit_signal("peer_connected", pid)
					_send_ctrl(from_steam, T_WELCOME)
			T_WELCOME:
				if not is_host and _status == MultiplayerPeer.CONNECTION_CONNECTING:
					_status = MultiplayerPeer.CONNECTION_CONNECTED
					emit_signal("peer_connected", 1)
			T_BYE:
				_drop(from_steam)
			T_DATA:
				if not _by_steam.has(from_steam):
					continue
				_inbox.append([int(_by_steam[from_steam]), data[5], data[6], data.slice(7)])


func _drop(steam_id: int) -> void:
	if not _by_steam.has(steam_id):
		return
	var pid: int = _by_steam[steam_id]
	_by_steam.erase(steam_id)
	_by_peer.erase(pid)
	emit_signal("peer_disconnected", pid)
	if not is_host and pid == 1:
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _get_available_packet_count() -> int:
	return _inbox.size()


## Godot asks who sent the next packet (and on which channel) BEFORE it reads it, so these look
## at the front of the queue; _get_packet_script then takes it off.
func _get_packet_script() -> PackedByteArray:
	if _inbox.is_empty():
		return PackedByteArray()
	var p: Array = _inbox.pop_front()
	return p[3]


func _front() -> Array:
	return _inbox[0] if not _inbox.is_empty() else [1, 0, 0, PackedByteArray()]


func _get_packet_peer() -> int:
	return int(_front()[0])


func _get_packet_channel() -> int:
	return int(_front()[1])


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return int(_front()[2]) as MultiplayerPeer.TransferMode


func _put_packet_script(buf: PackedByteArray) -> Error:
	var msg := _header(T_DATA, _channel, _mode)
	msg.append_array(buf)
	var reliable := _mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE
	if not is_host:
		link.send_to(host_steam, msg, reliable)
		return OK
	if _target > 0:
		if _by_peer.has(_target):
			link.send_to(int(_by_peer[_target]), msg, reliable)
	else:
		for pid in _by_peer:
			if _target < 0 and int(pid) == -_target:
				continue
			link.send_to(int(_by_peer[pid]), msg, reliable)
	return OK


func _get_max_packet_size() -> int:
	return 512 * 1024


func _set_transfer_channel(ch: int) -> void:
	_channel = ch


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_target_peer(p: int) -> void:
	_target = p


func _is_server() -> bool:
	return is_host


func _is_server_relay_supported() -> bool:
	return true


func _get_unique_id() -> int:
	return my_id


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse = enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _disconnect_peer(p: int, _force: bool) -> void:
	if _by_peer.has(p):
		var sid: int = _by_peer[p]
		_send_ctrl(sid, T_BYE)
		_drop(sid)


func _close() -> void:
	for pid in _by_peer.keys():
		_send_ctrl(int(_by_peer[pid]), T_BYE)
	_by_peer.clear()
	_by_steam.clear()
	_inbox.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	if link != null:
		link.leave_lobby()
