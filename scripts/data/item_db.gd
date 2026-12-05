class_name ItemDB
extends RefCounted
## All item definitions and the per-map spawn pools.
## To add an item: add one _def() line, give it a visual "shape" in item.gd, add it to a pool.

static var _defs: Dictionary = {}
static var _pools: Dictionary = {}


static func _ensure() -> void:
	if not _defs.is_empty():
		return
	#     id                 name                        $min $max  lb     vol 2H     shape        color                         collision size
	_def("rubber_duck",     "Rubber Duck",                 8,  15,   1.0,  1, false, "duck",      Color(1.0, 0.85, 0.1),        Vector3(0.32, 0.3, 0.32), true, "plastic")
	_def("dad_mug",         "\"World's Best Dad\" Mug",   20,  35,   2.0,  1, false, "mug",       Color(0.95, 0.95, 0.92),      Vector3(0.26, 0.22, 0.22), true, "porcelain")
	_def("toilet",          "A Whole Toilet",             40,  60,  90.0,  6, true,  "toilet",    Color(0.93, 0.93, 0.9),       Vector3(0.6, 0.8, 0.8), true, "porcelain")
	_def("porcelain_doll",  "Porcelain Doll",             60,  90,   4.0,  2, false, "doll",      Color(0.85, 0.6, 0.65),       Vector3(0.26, 0.52, 0.22), true, "porcelain")
	_def("ships_bell",      "Ship's Bell",                90, 140,  60.0,  4, true,  "ships_bell", Color(0.82, 0.62, 0.25),     Vector3(0.5, 0.56, 0.5), true, "metal")
	_def("bottle_message",  "Message in a Bottle",         5, 200,   1.0,  1, false, "bottle",    Color(0.25, 0.6, 0.3, 0.65),  Vector3(0.14, 0.38, 0.14), true, "glass")
	_def("gold_tooth",      "Gold Tooth",                 70, 110,   0.1,  1, false, "tooth",     Color(1.0, 0.8, 0.2),         Vector3(0.14, 0.14, 0.14), true, "gold")
	_def("laptop",          "Waterlogged Laptop",         30,  50,   5.0,  2, false, "laptop",    Color(0.35, 0.36, 0.4),       Vector3(0.46, 0.3, 0.36), true, "plastic")
	_def("mannequin_head",  "Mannequin Head",             15,  25,   6.0,  2, false, "head",      Color(0.92, 0.82, 0.7),       Vector3(0.26, 0.4, 0.26), true, "plastic")
	_def("captains_hat",    "Captain's Hat",              25,  40,   1.0,  1, false, "hat",       Color(0.1, 0.13, 0.3),        Vector3(0.36, 0.2, 0.36), true, "fabric")
	_def("treasure_chest",  "Treasure Chest",            250, 400, 120.0,  8, true,  "chest",     Color(0.45, 0.28, 0.12),      Vector3(0.8, 0.62, 0.56), true, "wood")
	# Wreck-only scrap (Phase 6).
	_def("brass_porthole",  "Brass Porthole",             40,  90,  14.0,  2, false, "porthole",  Color(0.8, 0.6, 0.25),       Vector3(0.44, 0.44, 0.14), true, "metal")
	_def("pocket_watch",    "Pocket Watch",               60, 140,   0.3,  1, false, "pocketwatch", Color(0.95, 0.78, 0.3),     Vector3(0.14, 0.04, 0.16), true, "gold")
	_def("ships_wheel",     "Ship's Wheel",               90, 180,  35.0,  5, true,  "wheel",     Color(0.42, 0.26, 0.12),      Vector3(1.0, 1.0, 0.18), true, "wood")
	# Cave-only scrap (Phase 7).
	_def("geode",           "Geode",                      45, 110,   9.0,  2, false, "geode",     Color(0.5, 0.45, 0.4),        Vector3(0.3, 0.26, 0.3), true, "plastic")
	_def("ammonite",        "Ammonite Fossil",            50, 120,   7.0,  2, false, "ammonite",  Color(0.72, 0.62, 0.48),      Vector3(0.34, 0.32, 0.12), true, "porcelain")
	_def("gold_nugget",     "Gold Nugget",                90, 170,   1.5,  1, false, "nugget",    Color(1.0, 0.78, 0.25),       Vector3(0.14, 0.1, 0.12), true, "gold")
	_def("old_dive_light",  "Old Dive Light",             25,  55,   3.0,  1, false, "divelight", Color(0.95, 0.75, 0.1),       Vector3(0.12, 0.12, 0.36), true, "plastic")
	_def("dive_computer",   "Lost Dive Computer",         60, 110,   0.5,  1, false, "divecomp",  Color(0.12, 0.13, 0.15),      Vector3(0.12, 0.05, 0.12), true, "plastic")
	_def("flare",           "Flare",                       0,   0,   1.0,  1, false, "flare",     Color(0.85, 0.1, 0.08),       Vector3(0.1, 0.34, 0.1), false, "plastic")
	# Equipment (Phase 5): not scrap, can't be sold. Left-click wearables to put them on.
	_def("flippers",        "Flippers",                    0,   0,   3.0,  2, false, "flippers",  Color(0.08, 0.5, 0.7),        Vector3(0.36, 0.1, 0.62), false, "plastic")
	_def("tank_75",         "Tank-75 (7.5 min)",           0,   0,   9.0,  3, false, "tank",      Color(0.95, 0.55, 0.1),       Vector3(0.24, 0.72, 0.24), false, "metal")
	_def("tank_95",         "Tank-95 (9.5 min)",           0,   0,  11.0,  3, false, "tank",      Color(0.85, 0.12, 0.12),      Vector3(0.26, 0.8, 0.26), false, "metal")
	_def("headlamp",        "Headlamp",                    0,   0,   0.5,  1, false, "headlamp",  Color(0.15, 0.15, 0.16),      Vector3(0.22, 0.12, 0.22), false, "plastic")
	_def("headlamp_pro",    "Pro Headlamp",                0,   0,   0.8,  1, false, "headlamp",  Color(0.9, 0.6, 0.08),        Vector3(0.24, 0.14, 0.24), false, "plastic")
	_def("spear_gun",       "Spear Gun",                   0,   0,   4.0,  2, false, "speargun",  Color(0.12, 0.13, 0.14),      Vector3(0.12, 0.22, 1.0), false, "metal")
	_def("guide_reel",      "Guideline Reel",              0,   0,   1.5,  1, false, "reel",      Color(0.15, 0.15, 0.16),      Vector3(0.16, 0.22, 0.12), false, "plastic")
	_def("spear_bundle",    "Spear Bundle (6)",            0,   0,   2.0,  1, false, "spears",    Color(0.7, 0.72, 0.74),       Vector3(0.12, 0.12, 0.8), false, "metal")

	# Spawn weights per map. Harder maps = more valuable pools (wreck/depths used from Phase 6/7).
	_pools = {
		"reef": {
			"rubber_duck": 18, "dad_mug": 14, "bottle_message": 10, "captains_hat": 10,
			"mannequin_head": 8, "laptop": 8, "gold_tooth": 4, "toilet": 5, "porcelain_doll": 3,
		},
		"wreck": {
			"porcelain_doll": 12, "ships_bell": 8, "toilet": 6, "laptop": 8, "captains_hat": 12,
			"dad_mug": 8, "gold_tooth": 8, "bottle_message": 7, "mannequin_head": 6,
			"brass_porthole": 12, "pocket_watch": 8, "ships_wheel": 5,
		},
		"cave": {
			"geode": 14, "ammonite": 12, "gold_nugget": 7, "old_dive_light": 10, "dive_computer": 8,
			"gold_tooth": 5, "pocket_watch": 3, "bottle_message": 4, "porcelain_doll": 2,
		},
		"depths": {
			"treasure_chest": 6, "gold_tooth": 14, "ships_bell": 10, "porcelain_doll": 10,
			"bottle_message": 10, "laptop": 6,
		},
	}


static func _def(id: String, display: String, vmin: int, vmax: int, weight: float, volume: int,
		two_handed: bool, shape: String, color: Color, size: Vector3, scrap: bool = true, mat: String = "plastic") -> void:
	_defs[id] = {
		"name": display, "min": vmin, "max": vmax, "weight": weight, "volume": volume,
		"two_handed": two_handed, "shape": shape, "color": color, "size": size, "scrap": scrap, "mat": mat,
	}


static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs.get(id, {})


static func all_ids() -> Array:
	_ensure()
	return _defs.keys()


static func pick_from_pool(pool_id: String, rng: RandomNumberGenerator) -> String:
	_ensure()
	var pool: Dictionary = _pools.get(pool_id, _pools["reef"])
	var total := 0
	for k in pool:
		total += int(pool[k])
	var roll := rng.randi_range(1, total)
	for k in pool:
		roll -= int(pool[k])
		if roll <= 0:
			return str(k)
	return "rubber_duck"


static func create_item(id: String, rng: RandomNumberGenerator) -> Item:
	var def := get_def(id)
	if def.is_empty():
		push_warning("Unknown item id: %s" % id)
		def = get_def("rubber_duck")
		id = "rubber_duck"
	var it := _new_for(id)
	it.setup(id, def, rng)
	return it


## Co-op: rebuild exactly the item the host made (same seed = same value and look).
static func create_item_seeded(id: String, seed_value: int) -> Item:
	var def := get_def(id)
	if def.is_empty():
		def = get_def("rubber_duck")
		id = "rubber_duck"
	var it := _new_for(id)
	it.vseed = seed_value
	it.setup(id, def, RandomNumberGenerator.new())
	return it


static func _new_for(id: String) -> Item:
	match id:
		"flare":
			return Flare.new()
		"flippers", "tank_75", "tank_95", "headlamp", "headlamp_pro":
			return Gear.new()
		"spear_gun":
			return SpearGun.new()
		"spear_bundle":
			return SpearBundle.new()
		"guide_reel":
			return GuideReel.new()
	return Item.new()
