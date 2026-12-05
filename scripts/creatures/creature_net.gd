class_name CreatureNet
extends RefCounted
## Shared co-op helpers for monsters and hazards.
##   pick_target: monsters on the host choose which diver to go after (the nearest one they can
##                actually reach, sticking with their current one unless another is much closer).
##   follow:      clients glide their copy of a monster to where the host says it is.


## The diver this monster should care about right now (null = nobody in the game).
## `ok` (optional) filters out divers it can't target (e.g. on the boat, in an air pocket).
static func pick_target(me: Node3D, current: Player, world: World, ok: Callable = Callable()) -> Player:
	if world == null:
		return null
	var players: Array = world.coop.all_players() if world.coop != null else [world.player]
	var best: Player = null
	var best_d := INF
	var cur_d := INF
	for pl in players:
		var p := pl as Player
		if p == null or not is_instance_valid(p) or p.dead:
			continue
		if ok.is_valid() and not bool(ok.call(p)):
			continue
		var d := me.global_position.distance_to(p.global_position)
		if p == current:
			cur_d = d
		if d < best_d:
			best_d = d
			best = p
	if current != null and is_instance_valid(current) and cur_d < INF and cur_d < best_d * 1.5 + 4.0:
		return current
	if best != null:
		return best
	# Nobody valid: keep pointing at someone (alive first) so the code always has a diver.
	for pl2 in players:
		if not (pl2 as Player).dead:
			return pl2
	return world.player


## Default filter: a diver in open water (not on deck, not in the bell or a cave air bell).
static func in_water(p: Player) -> bool:
	return p.head_under and not p.in_air_pocket


static func follow(n: Node3D, target: Transform3D, delta: float, snap_dist: float = 8.0, rate: float = 12.0) -> void:
	var xf := n.global_transform
	if xf.origin.distance_to(target.origin) > snap_dist:
		n.global_transform = target
		return
	n.global_transform = xf.interpolate_with(target, clampf(rate * delta, 0.0, 1.0))


static func xf_of(n: Node3D) -> Transform3D:
	return n.global_transform.orthonormalized()
