class_name Location
extends Node3D
## Base for every place the boat can be: dive sites (reef, wreck, depths) and the shore.
## The boat always sits at the world origin; locations are built around it.

var world: World
var location_id := ""
var display_name := ""
var subtitle := ""
var is_dive_site := false
var scrap_pool := "reef"
var items_root: Node3D
var creatures_root: Node3D
var rng := RandomNumberGenerator.new()

# Lighting / atmosphere (read by UnderwaterFX and World).
var fog_density := 0.03
var fog_color_shallow := Color(0.12, 0.45, 0.55)
var fog_color_deep := Color(0.02, 0.1, 0.18)
var dark_depth := 80.0
var air_fog_color := Color(0.75, 0.85, 0.95)
var sun_color := Color(1.0, 0.96, 0.9)
var sun_energy := 1.25
var sun_rotation := Vector3(-55, 35, 0)
var sky_top := Color(0.25, 0.5, 0.85)
var sky_horizon := Color(0.7, 0.82, 0.92)
var light_shafts := false
var surface_clarity := 2.0       # how far you see into the water from above (see Shaders.water)


func build(w: World) -> void:
	world = w
	rng.seed = GameState.rng.randi()
	items_root = Node3D.new()
	items_root.name = "Items"
	add_child(items_root)
	creatures_root = Node3D.new()
	creatures_root.name = "Creatures"
	add_child(creatures_root)


func get_bell_landing_y() -> float:
	return -20.0


func height_at(_x: float, _z: float) -> float:
	return -25.0


## Clears loose items in this location and spawns a fresh set of scrap (start of each dive).
func reroll_scrap() -> void:
	pass


## Called when the bell leaves the boat / when the dive ends (surfaced or died).
func start_dive() -> void:
	pass


func end_dive() -> void:
	for c in creatures_root.get_children():
		c.queue_free()


## Name of the area the point is in ("" = none). Shown on screen when you swim into a new area.
func zone_at(_p: Vector3) -> String:
	return ""


## Dev teleport targets: name -> position.
func dev_zones() -> Dictionary:
	return {}


## Positions small fish should flee from (monsters).
func get_threat_points() -> Array:
	var out: Array = []
	for c in creatures_root.get_children():
		if c is Node3D and not c.is_queued_for_deletion():
			out.append((c as Node3D).global_position)
	return out


## 0..1: how threatened the player should feel right now (drives tension audio).
func get_threat(p: Player) -> float:
	var t := 0.0
	for c in creatures_root.get_children():
		if c.has_method("threat_to"):
			t = maxf(t, float(c.call("threat_to", p)))
	return t


func get_monsters() -> Array:
	var out: Array = []
	for c in creatures_root.get_children():
		if c is Shark and not c.is_queued_for_deletion():
			out.append(c)
	return out


func clear_items() -> void:
	for c in items_root.get_children():
		c.queue_free()


func get_items() -> Array:
	var out: Array = []
	for c in items_root.get_children():
		if c is Item and not c.is_queued_for_deletion():
			out.append(c)
	return out


# ------------------------------------------------------------------ co-op

## Creatures built together with the location itself (same on every machine, e.g. reef morays).
func static_creatures() -> Array:
	return []


## Client: the host's bell just left. Reset what start_dive() resets, but spawn nothing
## (the host's monsters arrive as "cspawn" messages).
func client_start_dive() -> void:
	pass


## Client: build the monster/hazard the host made. Each class knows how from its spawn args.
func net_build_creature(kind: String, args: Array) -> Node:
	var c: Node = null
	match kind:
		"Shark":
			c = Shark.new()
		"HauntedDiver":
			c = HauntedDiver.new()
		"SeaMine":
			c = SeaMine.new()
		"Olm":
			c = Olm.new()
		"Angler":
			c = Angler.new()
		"FallingStalactite":
			c = FallingStalactite.new()
	if c == null:
		return null
	creatures_root.add_child(c)
	c.call("net_build", world, self, args)
	_net_built(c)
	return c


## Locations that keep lists of their monsters add client-built ones here.
func _net_built(_c: Node) -> void:
	pass


## Where the dev "teleport to seafloor" button sends you.
func dev_seafloor_point() -> Vector3:
	return Vector3(0, get_bell_landing_y() + 1.0, 6.0)
