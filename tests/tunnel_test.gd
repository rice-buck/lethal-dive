extends Node
## Physically swims the real player body through every Spine tunnel (west to east and back).

var w: World
var push := Vector3.ZERO


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _physics_process(_delta: float) -> void:
	if w != null and push != Vector3.ZERO:
		w.player.velocity = push
		w.player.move_and_slide()


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.3)
	main.start_game(true)
	await wait(1.0)
	w = main.world
	var reef := w.location as ReefSite
	w.player.set_physics_process(false)
	w.player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	for t in reef._tunnels:
		var td: Dictionary = t
		var z: float = td["z"]
		var x0: float = td["x0"]
		var x1: float = td["x1"]
		var fl: float = td["floor"]
		var results := []
		for dir in [1.0, -1.0]:
			var start_x: float = x0 - 7.0 if dir > 0.0 else x1 + 7.0
			var goal_x: float = x1 + 4.0 if dir > 0.0 else x0 - 4.0
			w.player.global_position = Vector3(start_x, reef.height_at(start_x, z) + 0.4, z)
			push = Vector3(4.0 * dir, -1.2, 0)
			var t0 := 0.0
			while t0 < 15.0:
				await wait(0.1)
				t0 += 0.1
				var px := w.player.global_position.x
				if (dir > 0.0 and px > goal_x) or (dir < 0.0 and px < goal_x):
					break
				# small hop if stuck on a ledge
				if t0 > 1.0 and int(t0 * 10) % 10 == 0:
					push.y = 1.5
				else:
					push.y = -1.2
			push = Vector3.ZERO
			var ok: bool = (dir > 0.0 and w.player.global_position.x > goal_x) or (dir < 0.0 and w.player.global_position.x < goal_x)
			results.append("%s %s (%.1fs, ended x=%.1f, y-floor=%.1f)" % ["east" if dir > 0.0 else "west", "THROUGH" if ok else "STUCK", t0, w.player.global_position.x, w.player.global_position.y - fl])
		print("tunnel z=%.0f: %s" % [z, " | ".join(results)])
	get_tree().quit()
