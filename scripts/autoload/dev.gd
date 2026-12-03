extends Node
## Developer / sandbox switches. Toggled from the dev panel (` or F1) or hotkeys.

signal changed

var god_mode := false            # no oxygen use, no damage
var noclip := false              # fly through walls
var infinite_bell_air := false
var fast_bell := false
var fullbright := false          # no fog, bright ambient — for inspecting dark areas
var inspector := false           # on-screen readout of whatever you aim at
var show_markers := false        # floating value tags over every scrap item
var monsters := true             # sharks etc. spawn and hunt
var ai_debug := false            # state labels over monsters
var noclip_speed := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func reset(sandbox: bool) -> void:
	god_mode = sandbox
	noclip = false
	infinite_bell_air = false
	fast_bell = false
	fullbright = false
	inspector = sandbox
	show_markers = false
	monsters = true
	ai_debug = false
	noclip_speed = 1.0
	Engine.time_scale = 1.0
	changed.emit()


func set_flag(flag: String, value: Variant) -> void:
	set(flag, value)
	changed.emit()


func toggle(flag: String) -> bool:
	var v: bool = not bool(get(flag))
	set_flag(flag, v)
	return v
