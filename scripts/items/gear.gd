class_name Gear
extends Item
## Wearable equipment bought from the ship terminal: flippers, air tanks, headlamps.
## Left-click while holding it to put it on (it leaves your hands and stops taking a slot).
## Putting on a second piece of the same kind swaps them: the old one ends up in your hands.
## Worn gear is kept when you die; only what's in your hands is lost.

var kind := ""            # "flippers" | "tank" | "headlamp"
var tank_seconds := 0.0   # tanks: capacity
var lamp: Array = []      # headlamps: Balance.HEADLAMP or HEADLAMP_PRO
var charge := 0.0         # headlamps: battery seconds left


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	super.setup(id, def, rng)
	value = 0
	match id:
		"flippers":
			kind = "flippers"
		"tank_75":
			kind = "tank"
			tank_seconds = Balance.TANK_MID_SECONDS
		"tank_95":
			kind = "tank"
			tank_seconds = Balance.TANK_BIG_SECONDS
		"headlamp":
			kind = "headlamp"
			lamp = Balance.HEADLAMP
		"headlamp_pro":
			kind = "headlamp"
			lamp = Balance.HEADLAMP_PRO
	if kind == "headlamp":
		charge = float(lamp[3])


func use_item(player: Node) -> void:
	(player as Player).equip(self)


func hold_hint(_p: Node) -> String:
	return "Left-click: put on the %s" % display_name


func net_extra() -> Dictionary:
	return {"charge": charge}


func net_apply_extra(d: Dictionary) -> void:
	charge = float(d.get("charge", charge))


func get_inspect_text() -> String:
	var t := super.get_inspect_text()
	match kind:
		"tank":
			t += "\nTank: %s" % Balance.fmt_time(tank_seconds)
		"headlamp":
			t += "\nBattery: %d%%" % int(charge / float(lamp[3]) * 100.0)
	return t
