class_name Balance
extends RefCounted
## Every gameplay number lives here, so tuning never means hunting through code.
## Times are in seconds, speeds in m/s, weights in lb.

# --- World ---
const WATER_Y := 0.0

# --- Run / quota ---
const DIVES_PER_QUOTA := 3
const START_QUOTA := 130
const START_MONEY := 0
const SANDBOX_START_MONEY := 9999
const START_FLARES := 6
const QUOTA_GROWTH := 1.3          # next quota = current * growth + flat, +-random
const QUOTA_FLAT_INCREASE := 60

# --- Player ---
const MAX_HEALTH := 100.0
const TANK_SECONDS := 300.0          # starter tank: 5 minutes
const TANK_MID_SECONDS := 450.0      # shop tank (Phase 5): 7.5 minutes
const TANK_BIG_SECONDS := 570.0      # shop tank (Phase 5): 9.5 minutes
# Stamina (sprinting). Full bar = this many seconds of sprint; refills after a short pause.
const STAMINA_SPRINT_SECONDS := 6.0
const STAMINA_REFILL_SECONDS := 5.0
const STAMINA_REFILL_DELAY := 1.0
const STAMINA_EXHAUSTED_UNTIL := 0.3  # when emptied, can't sprint again until it's back to 30%
const LOW_HEALTH := 25.0              # below this the screen edges turn red (no health bar)
const SURFACE_REFILL_RATE := 120.0   # tank-seconds per second while standing on the boat / pier
const DROWN_DPS := 12.0              # health lost per second with an empty tank
const WALK_SPEED := 4.5
const SPRINT_MULT := 1.5
const JUMP_VELOCITY := 4.8
const GRAVITY := 14.0
const SWIM_SPEED := 4.0
const SWIM_SPRINT_MULT := 1.5
const SWIM_ACCEL := 3.0              # how quickly swim velocity catches up (higher = snappier)
const SPRINT_O2_MULT := 1.75         # sprint-swimming burns air faster
const BASE_SINK := 0.15              # slight negative buoyancy with empty hands
const SINK_PER_LB := 0.04            # extra sinking per lb carried (the buoyancy mechanic)
const WEIGHT_SPEED_PER_LB := 0.004   # speed lost per lb carried
const MIN_SPEED_FACTOR := 0.45
const NOCLIP_SPEED := 12.0
const MOUSE_SENSITIVITY := 0.0025
const INVENTORY_SLOTS := 4
const INTERACT_RANGE := 2.6
const SCAN_RANGE := 10.0            # right-click: show the value of items this close
const SCAN_SHOW_SECONDS := 5.0
const SCAN_COOLDOWN := 1.5
const O2_WARNINGS := [120.0, 60.0, 20.0]

# --- Future equipment hooks (Phase 5) ---
const FLIPPERS_SPEED_BONUS := 0.20

# --- Diving bell ---
const BELL_AIR_SECONDS := 1200.0     # air reserve per dive (20 min). Drains 1/s while the bell is down.
const BELL_REFILL_RATE := 60.0       # tank-seconds added per second while standing in the bell
const BELL_REFILL_COST := 0.5        # reserve-seconds spent per tank-second refilled
const BELL_CAPACITY := 30            # volume units
const BELL_SPEED := 4.0
const BELL_FAST_MULT := 6.0          # dev "fast bell"
const BELL_AIR_WARNINGS := [180.0, 60.0, 20.0]

# --- Flares ---
const FLARE_RANGE := 10.0
const FLARE_ENERGY := 2.2

# --- Coral reef ---
const REEF_SCRAP_MIN := 12
const REEF_SCRAP_MAX := 16

# --- Dive sites: [id, TERMINAL NAME, depth, danger, route cost, unlocked] ---
const SITES := [
	["reef", "CORAL REEF", "18-40 m", "sharks, eels", 0, true],
	["wreck", "SHIPWRECK", "52 m", "the divers", 0, true],
	["cave", "THE BLUE HOLE", "47-128 m", "olms, anglers", 0, true],
	["depths", "THE DEPTHS", "???", "???", 0, false],
]

# --- Shipwreck (Phase 6) ---
const WRECK_SCRAP_MIN := 28
const WRECK_SCRAP_MAX := 36
const WRECK_DIVERS := 3                  # one per third of the ship (each keeps to his own part)
const DIVER_WANDER_SPEED := 1.3          # plodding walk in lead boots
const DIVER_HUNT_SPEED := 3.5            # swims after you: a bit slower than you swim (4.0)
const DIVER_CHARGE_SPEED := 4.2          # while reloading he charges in to club you
const DIVER_SIGHT := 24.0                # sees you this far...
const DIVER_SIGHT_LAMP := 36.0           # ... or this far if your headlamp is on
const DIVER_FOV_DEG := 140.0
const DIVER_HEAR := 12.0                 # hears you sprint-kicking within this
const DIVER_HEAR_CLOSE := 5.0            # ... or just swimming, this close
const DIVER_NOTICE_TIME := 0.7           # freezes and stares when he first spots you
const DIVER_AIM_TIME := 0.95             # telegraph: helmet + eyes go red, a ratchet click
const DIVER_LEAD := 0.7                  # how much he leads a moving target
const DIVER_RELOAD := 4.5                # slow reload: your window to run (or he charges you)
const DIVER_SPEAR_SPEED := 18.0
const DIVER_SPEAR_DAMAGE := 35.0
const DIVER_SHOOT_RANGE := 20.0
const DIVER_SEARCH_TIME := 15.0          # how long he searches after losing you
const DIVER_GRAB_RANGE := 1.8            # clubs you with the gun butt
const DIVER_GRAB_DAMAGE := 25.0
const DIVER_HITS_TO_BANISH := 3          # spear hits that make him dissolve for a while
const DIVER_BANISH_TIME := 60.0
const DIVER_SPAWN_DELAY := 20.0          # quiet for the first moments of a dive

# --- The Blue Hole caves (Phase 7) ---
const CAVE_SCRAP_MIN := 26
const CAVE_SCRAP_MAX := 34
const AIR_POCKET_RESERVE := 50.0         # seconds of tank air each air bell holds per dive
const AIR_POCKET_REFILL_RATE := 25.0     # tank seconds per second while breathing in one
const BREATH_HOLD_SECONDS := 9.0         # Q: how long you can hold your breath (uses stamina)
const NOISE_MOVE_PER_MPS := 2.6          # hearing radius per m/s you swim
const NOISE_SPRINT_BONUS := 9.0
const NOISE_BREATH := 9.0                # each exhale (every 3.5 s)
const NOISE_FORCED_EXHALE := 24.0        # held it too long
const NOISE_SPEAR := 14.0
const NOISE_DROP := 8.0
const COLLAPSE_GRACE := 40.0             # no collapses in the first seconds of a dive
const COLLAPSE_MAX := 3                  # per dive
const COLLAPSE_COOLDOWN := 50.0
const COLLAPSE_BEHIND_CHANCE := 0.12     # per passage you come out of
const COLLAPSE_AHEAD_CHANCE := 0.06      # per passage mouth you swim towards
const CAVE_MINES := 9
const WRECK_MINES := 12
const OLM_COUNT := 3
const OLM_ROAM_SPEED := 2.0
const OLM_PROWL_CHANCE := 0.45           # each new roam: chance it heads for roughly where you are
const OLM_PROWL_SLOP := 18.0             # ...within this many metres
const OLM_STALK_SPEED := 2.4
const OLM_HUNT_SPEED := 4.4              # a touch faster than you swim; sprint or hide
const OLM_LUNGE_SPEED := 9.0
const OLM_BITE_RANGE := 2.3
const OLM_BITE_DAMAGE := 45.0
const OLM_MIN_PASSAGE := 1.0             # it can't get through anything narrower (squeezes, rifts)
const OLM_LOSE_TIME := 4.0               # silence this long and it's lost you
const OLM_SEARCH_TIME := 12.0
const ANGLER_STRIKE_RANGE := 3.0         # from its mouth
const ANGLER_TELEGRAPH := 0.45
const ANGLER_BITE_DAMAGE := 80.0
const ANGLER_COOLDOWN := 18.0
const ANGLER_HITS := 3
const STALACTITE_WARN_R := 8.0           # pebbles trickle when you're this close
const STALACTITE_TRIGGER_R := 2.2        # horizontal distance under it that sets it off
const STALACTITE_SHAKE := 0.9            # seconds of shaking before it drops
const STALACTITE_DAMAGE := 40.0
const REEL_LENGTH := 400.0               # metres of line on a guideline reel

# --- Shark (reef) ---
const SHARK_SPAWN_DELAY_FIRST := 35.0   # seconds into the first dive of a quota before it shows up
const SHARK_SPAWN_DELAY := 20.0         # later dives
const SHARK_COUNT := 3                  # one per territory
const SHARK_SPAWN_STAGGER := 15.0       # seconds between each shark arriving
const SHARK_TERRITORY_DIST := 52.0      # territory centres, this far from the bell (120 deg apart)
const SHARK_TERRITORY_R := 40.0         # territory radius; the landing is left out of all of them
const SHARK_LEASH := 10.0               # follows you at most this far out of its territory
const SHARK_PATROL_SPEED := 3.0
const SHARK_CIRCLE_SPEED := 4.4
const SHARK_CHARGE_SPEED := 14.0
const SHARK_CHASE_SPEED := 5.6          # if you flee: faster than swimming (4), just under sprinting (6)
const SHARK_CHASE_SPEED_MAX := 6.8     # chase speeds up the longer it lasts: out-sprints a sprinting diver, not one in flippers
const SHARK_CHASE_RAMP_TIME := 8.0
const SHARK_CHARGE_HOMING := 2.2        # how hard a charge steers toward you (rad/s)
const SHARK_DETECT_RADIUS := 24.0
const SHARK_BLOOD_DETECT_MULT := 1.6    # injured divers are noticed from much further away
const SHARK_GIVE_UP_RADIUS := 60.0
const SHARK_CIRCLE_TIME_MIN := 4.0
const SHARK_CIRCLE_TIME_MAX := 7.0
const SHARK_CIRCLE_RADIUS_START := 9.0
const SHARK_CIRCLE_RADIUS_END := 4.5
const SHARK_TELEGRAPH_TIME := 0.8       # the "it's about to charge" warning
const SHARK_LUNGE_TELEGRAPH_TIME := 0.45   # shorter warning when a chase ends in a lunge
const SHARK_CHARGE_TIME := 2.0
const SHARK_BITE_DAMAGE := 30.0
const SHARK_BITE_RANGE := 2.1
const SHARK_RETREAT_TIME := 9.0
const SHARK_LOSE_INTEREST_TIME := 9.0   # seconds it can't reach you before it gives up
const SHARK_REACH_RADIUS := 0.85        # can't fit through gaps narrower than ~1.7 m
const PLAYER_BLEED_HEALTH := 70.0

# --- Eels (reef) ---
const EEL_BITE_DAMAGE := 20.0
const EEL_COOLDOWN := 3.0
const EEL_WATCH_RANGE := 8.0       # head comes out, eyes glow, hiss
const EEL_PROVOKE_RANGE := 6.0     # hanging around inside this makes it angry...
const EEL_PROVOKE_RATE := 0.6      # ...this fast (at point blank; ~2-3 s close up, never at 6 m)
const EEL_STRIKE_RANGE := 3.0      # this close = instant attack
const EEL_CHASE_RANGE := 7.0       # how far it comes out of the den after you
const EEL_CHASE_SPEED := 6.2       # faster than swimming, about sprint speed
const EEL_LUNGE_SPEED := 11.0      # the first burst out of the hole
const EEL_CHASE_TIME := 8.0        # longest it keeps chasing before going home
const EEL_BITE_DISTANCE := 0.95


# ------------------------------------------------------------------ Phase 8: co-op
# More divers = a higher quota and a bit more scrap and monsters, so 1 and 4 players both sweat.
const COOP_QUOTA_PER_EXTRA := 0.45       # +45% quota per extra diver
const COOP_SCRAP_PER_EXTRA := 0.3        # +30% scrap per extra diver
const COOP_MONSTERS_AT := 3              # from this many divers: one more olm / haunted diver / shark
const COOP_SPECTATE_DIST := 3.2          # dead divers watch a teammate from this far behind


## Scale a count or amount for a crew of `crew` divers.
static func crew_scale(base: float, per_extra: float, crew: int) -> float:
	return base * (1.0 + per_extra * float(maxi(crew, 1) - 1))


static func next_quota(current: int, rng: RandomNumberGenerator) -> int:
	var grown := float(current) * QUOTA_GROWTH + QUOTA_FLAT_INCREASE
	grown *= rng.randf_range(0.95, 1.1)
	return int(roundf(grown / 5.0) * 5.0)


# ------------------------------------------------------------------ Phase 5: shop & equipment
# Store: id, terminal name, price, what's in the delivery crate, blurb.
const STORE := [
	["flares", "FLARES", 20, ["flare", "flare", "flare"], "x3 red flares, burn forever"],
	["flippers", "FLIPPERS", 60, ["flippers"], "+20% swim speed"],
	["headlamp", "HEADLAMP", 45, ["headlamp"], "white beam, 22 m, F to toggle"],
	["headlamp_pro", "PRO HEADLAMP", 110, ["headlamp_pro"], "wide bright beam, 40 m, longer battery"],
	["tank_75", "TANK-75", 140, ["tank_75"], "7.5 min tank"],
	["tank_95", "TANK-95", 260, ["tank_95"], "9.5 min tank"],
	["spear_gun", "SPEAR GUN", 180, ["spear_gun"], "reels in scrap, hurts monsters, 6 spears"],
	["spears", "SPEARS", 15, ["spear_bundle"], "bundle of 6 spears"],
	["reel", "GUIDELINE REEL", 40, ["guide_reel"], "400 m of glowing cave line, arrows point out"],
]
const DRONE_LAUNCH_DELAY := 6.0      # after ordering, before the drone takes off
const DRONE_FLIGHT_TIME := 14.0      # horizon -> above the pad
const MAX_ORDER_QTY := 8
# Headlamps: [range m, cone half-angle deg, energy, battery seconds, shadows]
const HEADLAMP := [22.0, 26.0, 3.2, 420.0, false]
const HEADLAMP_PRO := [40.0, 36.0, 5.0, 600.0, true]
const HEADLAMP_RECHARGE := 6.0        # battery-seconds regained per second on the boat / in the bell
# Spear gun.
const SPEAR_SPEED := 30.0
const SPEAR_RANGE_TIME := 1.1        # seconds of flight before it loses power and sinks (~30 m)
const SPEAR_RELOAD := 2.2
const SPEAR_START_SPARE := 5         # + 1 loaded = 6
const SPEAR_MAX_SPARE := 9
const SPEAR_BUNDLE := 6
const SPEAR_DAMAGE := 40.0           # shark has 100 HP: 3 hits
const SPEAR_REEL_SPEED := 9.0        # m/s an item is pulled back at
const EEL_STUN_TIME := 25.0          # a speared moray hides this long


static func fmt_time(seconds: float) -> String:
	var s := maxi(int(ceilf(seconds)), 0)
	return "%d:%02d" % [floori(s / 60.0), s % 60]
