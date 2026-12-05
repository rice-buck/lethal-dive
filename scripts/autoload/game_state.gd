extends Node
## Shared run state: money, quota, dives, location.
## Co-op note: in multiplayer this becomes host-authoritative and is synced to clients.
## Nothing else should own run progress.

signal stats_changed
signal toast_requested(text: String, duration: float)
signal banner_requested(title: String, subtitle: String, duration: float)

var sandbox := false
var in_game := false
var money := 0
var quota := 0
var base_quota := 0              # the quota for one diver; the real one scales with the crew
var crew := 1                    # how many divers the quota was set for
var sold_this_cycle := 0
var dives_done := 0
var quotas_met := 0
var total_earned := 0
var location_id := "reef"
var reef_seed := 20261202       # new every visit to the reef (see World.travel_to)
var wreck_seed := 731           # new every visit to the wreck
var cave_seed := 4242           # new every visit to the caves
var next_site := "reef"         # where the boat sails next (terminal ROUTE command)
var dive_active := false
var flare_stock := 0
var rng := RandomNumberGenerator.new()

var _next_uid := 1
var _ui_locks := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure_actions()
	rng.randomize()


func new_game(is_sandbox: bool) -> void:
	sandbox = is_sandbox
	in_game = true
	money = Balance.SANDBOX_START_MONEY if is_sandbox else Balance.START_MONEY
	base_quota = Balance.START_QUOTA
	crew = Net.player_count()
	quota = _scaled_quota()
	sold_this_cycle = 0
	dives_done = 0
	quotas_met = 0
	total_earned = 0
	location_id = "reef"
	next_site = "reef"
	reef_seed = randi() % 1000000 + 1
	wreck_seed = randi() % 1000000 + 1
	cave_seed = randi() % 1000000 + 1
	dive_active = false
	flare_stock = Balance.START_FLARES
	_next_uid = 1
	_ui_locks = 0
	rng.randomize()
	stats_changed.emit()


func end_game() -> void:
	in_game = false
	_ui_locks = 0
	update_mouse()


func next_uid() -> int:
	_next_uid += 1
	return _next_uid - 1


func dives_left() -> int:
	return maxi(Balance.DIVES_PER_QUOTA - dives_done, 0)


func is_quota_due() -> bool:
	return dives_done >= Balance.DIVES_PER_QUOTA


func is_quota_met() -> bool:
	return sold_this_cycle >= quota


func complete_dive() -> void:
	dives_done = mini(dives_done + 1, Balance.DIVES_PER_QUOTA)
	stats_changed.emit()


func add_sale(amount: int) -> void:
	money += amount
	sold_this_cycle += amount
	total_earned += amount
	stats_changed.emit()


func add_money(amount: int) -> void:
	money += amount
	stats_changed.emit()


static func site_name(id: String) -> String:
	match id:
		"reef":
			return "Coral Reef"
		"wreck":
			return "Shipwreck"
		"cave":
			return "Blue Hole"
		"shore":
			return "Shore"
	return id


func start_next_cycle(crew_now: int = 1) -> void:
	quotas_met += 1
	base_quota = Balance.next_quota(base_quota, rng)
	crew = maxi(crew_now, 1)
	quota = _scaled_quota()
	sold_this_cycle = 0
	dives_done = 0
	stats_changed.emit()


func _scaled_quota() -> int:
	return int(roundf(Balance.crew_scale(float(base_quota), Balance.COOP_QUOTA_PER_EXTRA, crew) / 5.0) * 5.0)


## Someone joined or left: the quota follows the crew size until the cycle's first dive or sale.
func rescale_quota(crew_now: int) -> void:
	crew_now = maxi(crew_now, 1)
	if crew_now == crew:
		return
	crew = crew_now
	if dives_done == 0 and sold_this_cycle == 0:
		quota = _scaled_quota()
	stats_changed.emit()


## How many divers are aboard right now (scrap and monster counts use this).
func crew_size() -> int:
	return Net.player_count()


const _NET_KEYS := ["sandbox", "money", "quota", "base_quota", "crew", "sold_this_cycle", "dives_done", "quotas_met",
	"total_earned", "location_id", "reef_seed", "wreck_seed", "cave_seed", "next_site", "dive_active", "flare_stock"]


func net_state() -> Dictionary:
	var d := {}
	for k in _NET_KEYS:
		d[k] = get(k)
	return d


func net_apply(d: Dictionary) -> void:
	for k in d:
		if k in _NET_KEYS:
			set(k, d[k])
	stats_changed.emit()


func toast(text: String, duration: float = 3.5) -> void:
	toast_requested.emit(text, duration)


func banner(title: String, subtitle: String = "", duration: float = 3.0) -> void:
	banner_requested.emit(title, subtitle, duration)


# --- UI lock: while any menu/panel is open the mouse is free and the player ignores input ---

func push_ui() -> void:
	_ui_locks += 1
	update_mouse()


func pop_ui() -> void:
	_ui_locks = maxi(_ui_locks - 1, 0)
	update_mouse()


func is_ui_locked() -> bool:
	return _ui_locks > 0


func update_mouse() -> void:
	if in_game and _ui_locks == 0:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
