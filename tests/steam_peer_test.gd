extends Node
## SteamPeer without Steam: a fake link carries messages in memory. Two clients + a host; checks
## every packet is credited to the diver who actually sent it (the "two friends morph into each
## other" bug). Run: godot --headless --path . res://tests/steam_peer_test.tscn

class FakeLink extends SteamLink:
	var me := 0
	var net: Dictionary          # steam id -> Array of [from, payload]
	func send_to(steam_id: int, data: PackedByteArray, _reliable: bool) -> void:
		(net[steam_id] as Array).append([me, data])
	func receive() -> Array:
		var q: Array = net[me]
		var out := q.duplicate()
		q.clear()
		return out
	func leave_lobby() -> void:
		pass

var fails := 0


func _ready() -> void:
	var net := {100: [], 201: [], 202: []}
	var links := {}
	for sid in net:
		var l := FakeLink.new()
		l.me = sid
		l.net = net
		links[sid] = l
	var host := SteamPeer.new()
	host.start_host(links[100])
	var a := SteamPeer.new()
	a.start_client(links[201], 100)
	var b := SteamPeer.new()
	b.start_client(links[202], 100)
	for i in 5:
		for p in [host, a, b]:
			p._poll()
	print("ids: a=%d b=%d" % [a.my_id, b.my_id])
	# Interleave packets from both clients, then read them the way SceneMultiplayer does:
	# peer + channel first, then the packet.
	for i in 6:
		var who: SteamPeer = a if i % 2 == 0 else b
		who._set_target_peer(1)
		who._put_packet_script(PackedByteArray([who.my_id % 256, i]))
	host._poll()
	var n := 0
	while host._get_available_packet_count() > 0:
		var peer := host._get_packet_peer()
		var pkt := host._get_packet_script()
		var expect := a.my_id if pkt[1] % 2 == 0 else b.my_id
		if peer != expect:
			fails += 1
			print("  FAIL packet %d credited to %d, sent by %d" % [pkt[1], peer, expect])
		n += 1
	print("  %s %d packets credited to the right sender" % ["ok  " if fails == 0 and n == 6 else "FAIL", n])
	print("STEAM PEER TEST %s" % ("PASSED" if fails == 0 and n == 6 else "FAILED"))
	get_tree().quit()
