class_name InputSetup
extends RefCounted
## Registers every input action in code so the key map is readable in one place.

static func ensure_actions() -> void:
	_keys("move_forward", [KEY_W, KEY_UP])
	_keys("move_back", [KEY_S, KEY_DOWN])
	_keys("move_left", [KEY_A, KEY_LEFT])
	_keys("move_right", [KEY_D, KEY_RIGHT])
	_keys("move_up", [KEY_SPACE])            # jump on foot, swim up in water
	_keys("move_down", [KEY_C, KEY_CTRL])    # swim down
	_keys("sprint", [KEY_SHIFT])
	_keys("interact", [KEY_E])
	_keys("drop", [KEY_G])
	_keys("watch", [KEY_V])                  # hold: look at your dive watch
	_keys("lamp", [KEY_F])                   # headlamp on/off
	_keys("hold_breath", [KEY_Q])            # hold: no bubbles, no noise (uses stamina)
	_keys("slot_1", [KEY_1])
	_keys("slot_2", [KEY_2])
	_keys("slot_3", [KEY_3])
	_keys("slot_4", [KEY_4])
	_keys("pause", [KEY_ESCAPE])
	_keys("dev_panel", [KEY_QUOTELEFT, KEY_F1])   # ` (backtick) or F1
	_keys("dev_god", [KEY_F2])
	_keys("dev_noclip", [KEY_F3])
	_mouse("use_item", MOUSE_BUTTON_LEFT)
	_mouse("scan", MOUSE_BUTTON_RIGHT)
	_mouse("slot_prev", MOUSE_BUTTON_WHEEL_UP)
	_mouse("slot_next", MOUSE_BUTTON_WHEEL_DOWN)


static func _keys(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


static func _mouse(action: String, button: MouseButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
