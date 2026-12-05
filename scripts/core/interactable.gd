class_name Interactable
extends Area3D
## Anything the player can press E on that isn't an item (levers, helm, merchant...).
## The player's ray hits this area, asks get_prompt() for the on-screen text, and calls interact().
## Co-op note: interact() becomes a request to the host, which runs the action.

var prompt_text := "E: Interact"
var prompt_func: Callable = Callable()   # optional: func(player) -> String for dynamic prompts
var action: Callable = Callable()        # func(player)
var inspect_name := ""
## Co-op: the name every machine knows this by (set by whoever builds it; otherwise derived from
## its owner and position, which works for anything that doesn't move).
var key := ""
## Runs on the machine of whoever pressed E (opens a screen) instead of on the host.
var local_only := false


static func make(parent: Node3D, size: Vector3, pos: Vector3, prompt: String, on_interact: Callable,
		dynamic_prompt: Callable = Callable(), node_name: String = "Interactable") -> Interactable:
	var ia := Interactable.new()
	ia.name = node_name
	ia.inspect_name = node_name
	ia.prompt_text = prompt
	ia.action = on_interact
	ia.prompt_func = dynamic_prompt
	ia.collision_layer = Layers.INTERACT
	ia.collision_mask = 0
	ia.monitoring = false
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	ia.add_child(cs)
	ia.position = pos
	ia.add_to_group("interactables")
	parent.add_child(ia)
	return ia


func net_key() -> String:
	if key != "":
		return key
	var p := global_position
	return "%s@%d,%d,%d" % [inspect_name, roundi(p.x * 10.0), roundi(p.y * 10.0), roundi(p.z * 10.0)]


func get_prompt(player: Node) -> String:
	if prompt_func.is_valid():
		return str(prompt_func.call(player))
	return prompt_text


func interact(player: Node) -> void:
	if action.is_valid():
		action.call(player)


func get_inspect_text() -> String:
	return "Interactable: %s\nPrompt: %s" % [inspect_name, prompt_text]
