class_name Coop
extends Node
## The co-op glue for one World: keeps every machine's copy of the game in step.
##
## Authority:
##   host   - items (where they are, who holds what), the bell, monsters, hazards, money, the dive.
##   owner  - each player moves their own diver, breathes their own air and decides when they die.
## Clients never change the game directly: they send requests ("req") that the host carries out
## and then broadcasts. Items and creatures are made on the host and mirrored on the clients from
## the same seeds, so every copy looks identical.

static var inst: Coop = null

const ITEM_MOVE_HZ := 15.0

var world: World
var puppets: Dictionary = {}       # peer id -> Player (other divers)
var items: Dictionary = {}         # uid -> Item (every item in the game, all machines)
var creatures: Dictionary = {}     # cid -> Node (monsters + hazards, all machines)
var crates: Dictionary = {}        # crate id -> SupplyCrate
var spears: Dictionary = {}        # spear id -> Spear (the player's spear-gun spears)

var _new_items: Array = []
var _gone_items: Array = []
var _item_last: Dictionary = {}    # uid -> Vector3 last position sent
var _new_creatures: Array = []
var _next_cid := 1
var _next_crate := 1
var _snap_t := 0.0
var _move_t := 0.0
var _gs_dirty := false
var _air_used := 0.0               # client: bell air breathed since last report
var _air_t := 0.0
var loading: Dictionary = {}       # host: peers still building the current site (peer -> true)


func setup(w: World) -> void:
	world = w
	name = "Coop"
	inst = self
	process_physics_priority = 100      # after everything else moved this frame
	if not Net.is_online():
		return
	Net.on("peer_joined", _on_peer_joined)
	Net.on("peer_left", _on_peer_left)
	Net.on("can_join", _can_join)
	Net.on("peers", _on_peers)
	Net.on("ps", _on_ps)
	Net.on("req", _on_req)
	Net.on("inv", _on_inv)
	Net.on("ispawn", _on_ispawn)
	Net.on("iplace", _on_iplace)
	Net.on("idel", _on_idel)
	Net.on("imove", _on_imove)
	Net.on("ws", _on_ws)
	Net.on("gs", _on_gs)
	Net.on("toast", _on_toast)
	Net.on("banner", _on_banner)
	Net.on("hit", _on_hit)
	Net.on("died", _on_died)
	Net.on("revive", _on_revive)
	Net.on("heal", _on_heal)
	Net.on("dive", _on_dive)
	Net.on("dive_end", _on_dive_end)
	Net.on("travel", _on_travel)
	Net.on("game_over", _on_game_over)
	Net.on("noise", _on_noise)
	Net.on("air", _on_air)
	Net.on("cspawn", _on_cspawn)
	Net.on("cdel", _on_cdel)
	Net.on("cev", _on_cev)
	Net.on("drone", _on_drone)
	Net.on("crate", _on_crate)
	Net.on("crate_open", _on_crate_open)
	Net.on("confirm", _on_confirm)
	Net.on("fx", _on_fx)
	Net.on("line", _on_line)
	if Net.is_host():
		GameState.stats_changed.connect(func() -> void: _gs_dirty = true)


func _exit_tree() -> void:
	Net.off_owner(self)
	if inst == self:
		inst = null


## A dictionary lookup that gives null instead of an already-freed object (a typed variable
## can't even hold a freed object without an error).
static func _live(v: Variant) -> Variant:
	if typeof(v) == TYPE_OBJECT and not is_instance_valid(v):
		return null
	return v


# ------------------------------------------------------------------ players

## Every diver in the game (yours + the others), alive or not.
func all_players() -> Array:
	var out: Array = []
	if world.player != null:
		out.append(world.player)
	for id in puppets:
		var p: Player = puppets[id]
		if is_instance_valid(p):
			out.append(p)
	return out


func player_by_peer(id: int) -> Player:
	if world.player != null and world.player.peer_id == id:
		return world.player
	return _live(puppets.get(id, null))


func _spawn_puppet(id: int) -> Player:
	if puppets.has(id) or id == Net.my_id():
		return _live(puppets.get(id, null))
	var p := Player.new()
	p.world = world
	p.peer_id = id
	p.is_local = false
	p.display_name = Net.peer_name(id)
	world.add_child(p)
	p.build()
	p.name = "Diver_%d" % id
	puppets[id] = p
	p.global_position = world.boat_spawn(id)
	return p


func _remove_puppet(id: int) -> void:
	var p: Player = _live(puppets.get(id, null))
	puppets.erase(id)
	loading.erase(id)
	if p == null or not is_instance_valid(p):
		return
	# Whatever they carried falls where they were.
	if Net.is_host():
		for it in p.get_items():
			p.drop_item(it as Item, Transform3D(Basis(), p.global_position + Vector3(0, 0.8, 0)), Vector3.ZERO)
	p.queue_free()


func _on_peers(_s: int, _a: Array) -> void:
	for id in Net.peers:
		if int(id) != Net.my_id() and not puppets.has(int(id)):
			_spawn_puppet(int(id))
		elif puppets.has(int(id)):
			(puppets[int(id)] as Player).set_display_name(Net.peer_name(int(id)))
	for id in puppets.keys():
		if not Net.peers.has(id):
			_remove_puppet(int(id))


## Host: may this player come aboard right now?
func _can_join(_s: int, _a: Array) -> String:
	if world.is_busy() or not world.bell.is_docked():
		return "The crew is on a dive right now. Try again once the bell is back on deck."
	return ""


func _on_peer_joined(_s: int, a: Array) -> void:
	var id := int(a[0])
	loading[id] = true
	var p := _spawn_puppet(id)
	Net.send_to(id, "welcome", [build_welcome(id)])
	# Quota scales with the crew size (until the first sale of the cycle).
	GameState.rescale_quota(Net.player_count())
	announce("%s came aboard." % Net.peer_name(id), 3.0)
	if p != null:
		send_inv(p)


func _on_peer_left(_s: int, a: Array) -> void:
	var id := int(a[0])
	var who := str(a[1])
	_remove_puppet(id)
	GameState.toast("%s left the crew." % who, 3.0)
	if Net.is_host():
		GameState.rescale_quota(Net.player_count())
		world.check_all_dead()


func _on_ps(sender: int, a: Array) -> void:
	var p: Player = _live(puppets.get(sender, null))
	if p == null and Net.peers.has(sender):
		p = _spawn_puppet(sender)
	if p != null:
		p.apply_state(a)


## Where a diver stands on deck when they come aboard or wake up after a dive.
func boat_slot(id: int) -> int:
	var ids: Array = Net.peers.keys() if Net.is_online() else [1]
	ids.sort()
	return maxi(ids.find(id), 0)


# ------------------------------------------------------------------ requests (client -> host)

func request(kind: String, args: Array) -> void:
	Net.to_host("req", [kind, args])


func _on_req(sender: int, a: Array) -> void:
	if not Net.is_host():
		return
	var kind := str(a[0])
	var args: Array = a[1]
	var p := player_by_peer(sender)
	if p == null:
		return
	match kind:
		"pick":
			var it: Item = _live(items.get(int(args[0]), null))
			if it != null and is_instance_valid(it) and it.state != Item.State.HELD and not p.dead:
				p.pick_up(it)
		"drop":
			var it2: Item = _live(items.get(int(args[0]), null))
			if it2 != null and p.has_item(it2):
				p.drop_item(it2, args[1], args[2])
		"sel":
			var i := int(args[0])
			if i >= 0 and i < p.slots.size():
				p.selected = i
				p._refresh_held()
		"use":
			var it3: Item = _live(items.get(int(args[0]), null))
			if it3 != null and p.has_item(it3) and it3.has_method("use_item"):
				p.net_aim = args[1]
				it3.call("use_item", p)
		"ia":
			var ia := find_interactable(str(args[0]))
			if ia != null:
				ia.interact(p)
		"buy":
			world.net_buy(p, args[0], int(args[1]))
		"route":
			world.net_route(p, str(args[0]))
		"sell":
			var list: Array = []
			for u in args[0]:
				var it4: Item = _live(items.get(int(u), null))
				if it4 != null:
					list.append(it4)
			var total := world.sell_items(list)
			if total > 0:
				announce("%s sold %d item(s) for $%d." % [p.display_name if p.display_name != "" else Net.peer_name(sender), list.size(), total], 3.0)
		"helm_force":
			world.helm_force(p)
		"loaded":
			loading.erase(sender)
		"take_flare":
			world.take_flare(p)


## Host: everyone is going to build a new site now (we sailed): wait for them before diving.
func mark_all_loading() -> void:
	for id in Net.peers:
		if int(id) != Net.my_id():
			loading[int(id)] = true


## Host: who is still loading (for the bell lever), "" if nobody.
func who_is_loading() -> String:
	for id in loading.keys():
		if not Net.peers.has(id):
			loading.erase(id)
	if loading.is_empty():
		return ""
	var names: Array = []
	for id in loading:
		names.append(Net.peer_name(int(id)))
	return ", ".join(PackedStringArray(names))


func find_interactable(key: String) -> Interactable:
	for n in get_tree().get_nodes_in_group("interactables"):
		var ia := n as Interactable
		if ia != null and ia.net_key() == key and ia.is_inside_tree():
			return ia
	return null


# ------------------------------------------------------------------ messages to players

func toast_to(peer: int, text: String, dur: float) -> void:
	if peer == Net.my_id():
		GameState.toast(text, dur)
	else:
		Net.send_to(peer, "toast", [text, dur])


## A message every diver should see (host).
func announce(text: String, dur: float = 3.5) -> void:
	GameState.toast(text, dur)
	Net.send("toast", [text, dur])


func announce_banner(title: String, sub: String, dur: float) -> void:
	world.hud.banner(title, sub, dur)
	Net.send("banner", [title, sub, dur])


func _on_toast(_s: int, a: Array) -> void:
	GameState.toast(str(a[0]), float(a[1]))


func _on_banner(_s: int, a: Array) -> void:
	world.hud.banner(str(a[0]), str(a[1]), float(a[2]))


func ask_confirm(peer: int, text: String, kind: String) -> void:
	Net.send_to(peer, "confirm", [text, kind])


func _on_confirm(_s: int, a: Array) -> void:
	var kind := str(a[1])
	world.hud.confirm(str(a[0]), func() -> void: request(kind, []))


# ------------------------------------------------------------------ damage / death

## Host: a monster or hazard hurt someone else's diver.
func send_hit(peer: int, amount: float, cause: String, from: Vector3) -> void:
	Net.send_to(peer, "hit", [amount, cause, from])


func _on_hit(sender: int, a: Array) -> void:
	if sender != 1 or world.player == null:
		return
	var from: Vector3 = a[2]
	if from == Vector3.INF:
		world.player.damage(float(a[0]), str(a[1]))
	else:
		world.player.take_hit(float(a[0]), str(a[1]), from)


func _on_died(sender: int, a: Array) -> void:
	if Net.is_host():
		world.net_player_died(player_by_peer(sender), str(a[0]))


func _on_revive(_s: int, _a: Array) -> void:
	world.revive_local()


func _on_heal(_s: int, _a: Array) -> void:
	world.heal_local()


# ------------------------------------------------------------------ inventory

func send_inv(p: Player) -> void:
	if not Net.is_online() or not Net.is_host():
		return
	var inv := p.inventory_uids()
	Net.send("inv", [p.peer_id, inv[0], inv[1], inv[2]])


func _on_inv(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var p := player_by_peer(int(a[0]))
	if p == null:
		return
	var su: Array = a[1]
	var gu: Dictionary = a[2]
	var slot_items: Array = []
	for u in su:
		slot_items.append(_live(items.get(int(u), null)) if int(u) != 0 else null)
	var gear := {}
	for k in gu:
		gear[k] = _live(items.get(int(gu[k]), null)) if int(gu[k]) != 0 else null
	p.apply_inventory(slot_items, gear, int(a[3]))


# ------------------------------------------------------------------ items

static func item_new(it: Item) -> void:
	if inst != null:
		inst._new_items.append(it)


static func item_gone(uid: int) -> void:
	if inst != null:
		inst._gone_items.append(uid)
		inst.items.erase(uid)
		inst._item_last.erase(uid)


func register_item(it: Item) -> void:
	items[it.uid] = it


## How to find this item's spot on another machine.
func _place_of(it: Item) -> Array:
	match it.state:
		Item.State.HELD:
			return ["held"]
		Item.State.STOWED:
			if it.container == world.bell:
				return ["bell", world.bell.slot_of(it)]
			if it.container == world.boat:
				return ["cargo", world.boat.slot_of(it)]
	var parent := it.get_parent()
	var where := "loose" if parent == world.boat.loose_root else "loc"
	return [where, it.global_transform]


func _apply_place(it: Item, pl: Array) -> void:
	match str(pl[0]):
		"held":
			pass   # the "inv" message puts it in someone's hands
		"bell":
			world.bell.stow_at(it, int(pl[1]))
		"cargo":
			world.boat.cargo_put(it, int(pl[1]))
		"loose":
			it.detach()
			it.on_dropped(world.boat.loose_root, pl[1], Vector3.ZERO)
		_:
			it.detach()
			if world.location != null:
				it.on_dropped(world.location.items_root, pl[1], Vector3.ZERO)


func _item_record(it: Item) -> Array:
	return [it.uid, it.item_id, it.vseed, it.value, _place_of(it), it.net_extra()]


func _on_ispawn(sender: int, a: Array) -> void:
	if sender != 1:
		return
	for rec in a[0]:
		_make_item(rec)


func _make_item(rec: Array) -> Item:
	var uid := int(rec[0])
	if items.has(uid) and is_instance_valid(items[uid]):
		return items[uid]
	var it := ItemDB.create_item_seeded(str(rec[1]), int(rec[2]))
	it.uid = uid
	it.name = "%s_%d" % [it.item_id, uid]
	it.value = int(rec[3])
	it._net_seen = true
	items[uid] = it
	# Park it somewhere first; its placement moves it to the right spot.
	var pl: Array = rec[4]
	if str(pl[0]) == "held":
		world.boat.loose_root.add_child(it)
		it.on_picked_up(world.boat.loose_root)
	elif str(pl[0]) == "loose" or str(pl[0]) == "loc":
		var parent: Node3D = world.boat.loose_root if str(pl[0]) == "loose" or world.location == null else world.location.items_root
		parent.add_child(it)
		it.global_transform = pl[1]
		it.freeze = true
	else:
		world.boat.loose_root.add_child(it)
	_apply_place(it, pl)
	it.net_apply_extra(rec[5])
	return it


func _on_iplace(sender: int, a: Array) -> void:
	if sender != 1:
		return
	for rec in a[0]:
		var it: Item = _live(items.get(int(rec[0]), null))
		if it == null or not is_instance_valid(it):
			continue
		var pl: Array = rec[1]
		if str(pl[0]) != "held" and it.state == Item.State.HELD:
			# Leaving someone's hands: make sure no copy of a diver still lists it.
			for p in all_players():
				var pp := p as Player
				if pp.has_item(it):
					pp.remove_item(it)
		_apply_place(it, pl)
		it.net_apply_extra(rec[2])


func _on_idel(sender: int, a: Array) -> void:
	if sender != 1:
		return
	for u in a[0]:
		var it: Item = _live(items.get(int(u), null))
		items.erase(int(u))
		if it != null and is_instance_valid(it):
			for p in all_players():
				var pp := p as Player
				if pp.has_item(it):
					pp.remove_item(it)
			it.queue_free()


func _on_imove(sender: int, a: Array) -> void:
	if sender != 1:
		return
	for rec in a[0]:
		var it: Item = _live(items.get(int(rec[0]), null))
		if it == null or not is_instance_valid(it) or it.state != Item.State.WORLD:
			continue
		it.net_target = rec[1]
		it.net_has_target = true


# ------------------------------------------------------------------ the world snapshot

func _physics_process(delta: float) -> void:
	if not Net.is_online():
		return
	if Net.is_host():
		_host_flush(delta)
	else:
		_client_tick(delta)


func _host_flush(delta: float) -> void:
	# New items (their placement as of now, after whoever made them put them somewhere).
	if not _new_items.is_empty():
		var recs: Array = []
		for it in _new_items:
			if is_instance_valid(it) and it.is_inside_tree() and not it.is_queued_for_deletion():
				register_item(it)
				it.net_dirty = false
				recs.append(_item_record(it))
		_new_items.clear()
		if not recs.is_empty():
			Net.send("ispawn", [recs])
	# Inventories before placements: a client should see an item leave a hand before it lands.
	for p in all_players():
		if (p as Player).take_inv_dirty():
			send_inv(p)
	var placed: Array = []
	for uid in items:
		var it: Item = _live(items[uid])
		if not is_instance_valid(it):
			continue
		if it.net_dirty:
			it.net_dirty = false
			placed.append([uid, _place_of(it), it.net_extra()])
	if not placed.is_empty():
		Net.send("iplace", [placed])
	if not _gone_items.is_empty():
		Net.send("idel", [_gone_items.duplicate()])
		_gone_items.clear()
	_flush_creatures()
	# Loose items that are moving (sinking, rolling, reeled in by a spear).
	_move_t -= delta
	if _move_t <= 0.0:
		_move_t = 1.0 / ITEM_MOVE_HZ
		var moving: Array = []
		for uid in items:
			var it2: Item = _live(items[uid])
			if not is_instance_valid(it2) or it2.state != Item.State.WORLD:
				continue
			var last: Vector3 = _item_last.get(uid, Vector3.INF)
			if last.distance_to(it2.global_position) > 0.01:
				_item_last[uid] = it2.global_position
				moving.append([uid, it2.global_transform])
		if not moving.is_empty():
			Net.send_u("imove", [moving])
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 1.0 / Net.SNAPSHOT_HZ
		Net.send_u("ws", [world.bell.net_state(), _creature_states()])
	if _gs_dirty:
		_gs_dirty = false
		Net.send("gs", [GameState.net_state()])


func _client_tick(delta: float) -> void:
	_air_t -= delta
	if _air_t <= 0.0 and _air_used > 0.0:
		_air_t = 0.5
		Net.to_host("air", [_air_used])
		_air_used = 0.0


func _on_ws(sender: int, a: Array) -> void:
	if sender != 1:
		return
	world.bell.net_apply(a[0])
	_apply_creature_states(a[1])


func _on_gs(sender: int, a: Array) -> void:
	if sender == 1:
		GameState.net_apply(a[0])


## Client: breathing bell air; the host's bell keeps the books.
func used_bell_air(cost: float) -> void:
	_air_used += cost


func _on_air(sender: int, a: Array) -> void:
	if Net.is_host() and sender != 1:
		world.bell.air = maxf(world.bell.air - float(a[0]), 0.0)


func _on_noise(sender: int, a: Array) -> void:
	if Net.is_host() and sender != 1:
		world.noise_event(a[0], float(a[1]), false)


# ------------------------------------------------------------------ the dive

func _on_dive(sender: int, a: Array) -> void:
	if sender == 1:
		world.client_dive_started(a)


func _on_dive_end(sender: int, a: Array) -> void:
	if sender == 1:
		world.client_dive_ended(a)


func _on_travel(sender: int, a: Array) -> void:
	if sender == 1:
		world.client_travel(a)


func _on_game_over(sender: int, a: Array) -> void:
	if sender == 1:
		world.game_over.emit(str(a[0]))


# ------------------------------------------------------------------ creatures + hazards

## Host: a monster or hazard appeared (built by the location). Clients build the same one.
func creature_new(c: Node) -> void:
	if not Net.is_host():
		return
	var cid := _next_cid
	_next_cid += 1
	c.set_meta("cid", cid)
	creatures[cid] = c
	if Net.is_online():
		_new_creatures.append(c)


func creature_gone(c: Node) -> void:
	if not c.has_meta("cid"):
		return
	var cid := int(c.get_meta("cid"))
	creatures.erase(cid)
	if Net.is_host() and Net.is_online():
		Net.send("cdel", [cid])


func cid_of(c: Node) -> int:
	return int(c.get_meta("cid")) if c != null and c.has_meta("cid") else 0


func _flush_creatures() -> void:
	if _new_creatures.is_empty():
		return
	for c in _new_creatures:
		if is_instance_valid(c) and c.has_method("on_cid"):
			c.call("on_cid", int(c.get_meta("cid")))
		if is_instance_valid(c) and c.has_method("net_spawn_args"):
			Net.send("cspawn", [int(c.get_meta("cid")), c.get_script().get_global_name(), c.call("net_spawn_args")])
	_new_creatures.clear()


func _on_cspawn(sender: int, a: Array) -> void:
	if sender != 1 or world.location == null:
		return
	var cid := int(a[0])
	if creatures.has(cid):
		return
	var c := world.location.net_build_creature(str(a[1]), a[2])
	if c != null:
		c.set_meta("cid", cid)
		creatures[cid] = c
		if c.has_method("on_cid"):
			c.call("on_cid", cid)


func _on_cdel(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var c: Node = _live(creatures.get(int(a[0]), null))
	creatures.erase(int(a[0]))
	if c != null and is_instance_valid(c):
		c.queue_free()


func _creature_states() -> Array:
	var out: Array = []
	for cid in creatures:
		var c: Node = _live(creatures[cid])
		if is_instance_valid(c) and c.has_method("net_state"):
			out.append([cid, c.call("net_state")])
	return out


func _apply_creature_states(list: Array) -> void:
	for rec in list:
		var c: Node = _live(creatures.get(int(rec[0]), null))
		if c != null and is_instance_valid(c) and c.has_method("net_apply"):
			c.call("net_apply", rec[1])


## Host: a one-off creature/hazard event (a mine going off, a stalactite falling...).
func creature_event(c: Node, ev: String, args: Array = []) -> void:
	if Net.is_host() and Net.is_online() and c != null and c.has_meta("cid"):
		Net.send("cev", [int(c.get_meta("cid")), ev, args])


func _on_cev(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var c: Node = _live(creatures.get(int(a[0]), null))
	if c != null and is_instance_valid(c) and c.has_method("net_event"):
		c.call("net_event", str(a[1]), a[2])


## Host: a location-level event (cave collapse...). The location applies it on the clients.
func location_event(ev: String, args: Array) -> void:
	if Net.is_host() and Net.is_online():
		Net.send("fx", ["loc", ev, args])


## Host: a sound/effect at a spot that every machine should play.
func fx(kind: String, args: Array) -> void:
	if Net.is_host() and Net.is_online():
		Net.send("fx", [kind, "", args])


func _on_fx(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var kind := str(a[0])
	if kind == "loc":
		if world.location != null and world.location.has_method("net_event"):
			world.location.call("net_event", str(a[1]), a[2])
		return
	world.net_fx(kind, a[2])


# ------------------------------------------------------------------ spears

func spawn_spear(a: Array) -> void:
	var sid := int(a[0])
	if spears.has(sid) and is_instance_valid(spears[sid]):
		return
	var who := player_by_peer(int(a[3]))
	var gun: Item = _live(items.get(int(a[4]), null))
	var sp := Spear.new()
	sp.cosmetic = true
	sp.sid = sid
	world.location.add_child(sp)
	sp.launch(world, gun as SpearGun, a[1], a[2], who)
	Sfx.play_at("spear_fire", world, a[1], -2.0, randf_range(0.95, 1.05))


func spear_state(a: Array) -> void:
	var sp: Spear = _live(spears.get(int(a[0]), null))
	if sp == null or not is_instance_valid(sp):
		return
	sp.net_state(int(a[1]), a[2], int(a[3]))


# ------------------------------------------------------------------ guide lines

func line_event(reel: Item, ev: String, args: Array) -> void:
	if Net.is_host() and Net.is_online():
		Net.send("line", [reel.uid, ev, args])


func _on_line(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var reel: Item = _live(items.get(int(a[0]), null))
	if reel != null and is_instance_valid(reel) and reel.has_method("net_line"):
		reel.call("net_line", str(a[1]), a[2])


# ------------------------------------------------------------------ delivery drone + crates

func drone_state(state: int, t: float, cargo: Array, queue: Array) -> void:
	if Net.is_host() and Net.is_online():
		Net.send("drone", [state, t, cargo, queue])


func _on_drone(sender: int, a: Array) -> void:
	if sender == 1:
		world.delivery.net_apply(a)


func crate_new(c: SupplyCrate) -> int:
	var id := _next_crate
	_next_crate += 1
	crates[id] = c
	c.crate_id = id
	if Net.is_host() and Net.is_online():
		Net.send("crate", [id, c.contents, c.global_position, c.target])
	return id


func _on_crate(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var id := int(a[0])
	if crates.has(id):
		return
	var crate := SupplyCrate.new()
	world.boat.add_child(crate)
	crate.setup(world, a[1])
	crate.crate_id = id
	crates[id] = crate
	crate.global_position = a[2]
	crate.drop_to(a[3])


func crate_opened(c: SupplyCrate) -> void:
	if Net.is_host() and Net.is_online():
		Net.send("crate_open", [c.crate_id])


func _on_crate_open(sender: int, a: Array) -> void:
	if sender != 1:
		return
	var c: SupplyCrate = _live(crates.get(int(a[0]), null))
	if c != null and is_instance_valid(c):
		c.open_visual()


# ------------------------------------------------------------------ joining

## Everything a newcomer needs to see the game exactly as it is right now.
func build_welcome(for_peer: int) -> Dictionary:
	var item_recs: Array = []
	for uid in items:
		var it: Item = _live(items[uid])
		if is_instance_valid(it) and not it.is_queued_for_deletion():
			item_recs.append(_item_record(it))
	var players: Array = []
	for p in all_players():
		var pp := p as Player
		var inv := pp.inventory_uids()
		players.append([pp.peer_id, pp.global_position, pp.rotation.y, inv[0], inv[1], inv[2], pp.dead])
	var crate_recs: Array = []
	for id in crates:
		var c: SupplyCrate = crates[id]
		if is_instance_valid(c) and not c.is_opened():
			crate_recs.append([id, c.contents, c.global_position])
	return {
		"you": for_peer,
		"gs": GameState.net_state(),
		"items": item_recs,
		"players": players,
		"drone": world.delivery.net_state(),
		"crates": crate_recs,
		"next_cid": _next_cid,
	}


## Client: rebuild the host's game from the welcome package (World + location already built).
func apply_welcome(w: Dictionary) -> void:
	for id in Net.peers:
		if int(id) != Net.my_id():
			_spawn_puppet(int(id))
	for rec in w["items"]:
		_make_item(rec)
	for prec in w["players"]:
		var pid := int(prec[0])
		var p := player_by_peer(pid)
		if p == null:
			continue
		if pid != Net.my_id():
			p.global_position = prec[1]
			p.rotation.y = float(prec[2])
		var su: Array = prec[3]
		var gu: Dictionary = prec[4]
		var slot_items: Array = []
		for u in su:
			slot_items.append(_live(items.get(int(u), null)) if int(u) != 0 else null)
		var gear := {}
		for k in gu:
			gear[k] = _live(items.get(int(gu[k]), null)) if int(gu[k]) != 0 else null
		p.apply_inventory(slot_items, gear, int(prec[5]))
	world.delivery.net_apply(w["drone"])
	for crec in w["crates"]:
		var crate := SupplyCrate.new()
		world.boat.add_child(crate)
		crate.setup(world, crec[1])
		crate.crate_id = int(crec[0])
		crates[int(crec[0])] = crate
		crate.global_position = crec[2]
		crate.drop_to(crec[2])
