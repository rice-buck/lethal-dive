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
	quota = Balance.START_QUOTA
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


func start_next_cycle() -> void:
	quotas_met += 1
	quota = Balance.next_quota(quota, rng)
	sold_this_cycle = 0
	dives_done = 0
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
