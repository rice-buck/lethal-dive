class_name SupplyCrate
extends Node3D
## A delivery crate dropped by the drone onto the pad. E to open: the lid flips off and the
## items pop out onto the deck around it, then the empty crate is cleared away.

var world: World
var contents: Array = []
var _lid: Node3D
var _ia: Interactable
var _opened := false
var crate_id := 0
var target := Vector3.ZERO


static func crate_mesh(k: MeshKit, at: Vector3) -> void:
	var wood := Color(0.62, 0.46, 0.26)
	var dark := Color(0.4, 0.28, 0.15)
	var stripe := Color(0.95, 0.72, 0.08)
	k.box(Vector3(0.7, 0.5, 0.55), Transform3D(Basis(), at), wood)
	for sx in [-1.0, 1.0]:
		k.box(Vector3(0.05, 0.52, 0.57), Transform3D(Basis(), at + Vector3(0.32 * float(sx), 0, 0)), dark)
	k.box(Vector3(0.72, 0.08, 0.57), Transform3D(Basis(), at + Vector3(0, -0.1, 0)), stripe)
	k.box(Vector3(0.2, 0.12, 0.01), Transform3D(Basis(), at + Vector3(0.0, 0.08, 0.28)), Color(0.95, 0.95, 0.9))   # label


func setup(w: World, ids: Array) -> void:
	world = w
	contents = ids
	name = "SupplyCrate"
	var k := MeshKit.new()
	crate_mesh(k, Vector3.ZERO)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.8
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = mat
	add_child(mi)
	_lid = Node3D.new()
	_lid.position = Vector3(0, 0.25, -0.28)
	add_child(_lid)
	var lk := MeshKit.new()
	lk.box(Vector3(0.74, 0.06, 0.59), Transform3D(Basis(), Vector3(0, 0.03, 0.28)), Color(0.55, 0.4, 0.22))
	var lm := MeshInstance3D.new()
	lm.mesh = lk.commit()
	lm.material_override = mat
	_lid.add_child(lm)
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.7, 0.5, 0.55)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	_ia = Interactable.make(self, Vector3(0.9, 0.8, 0.8), Vector3(0, 0.1, 0), "", open, _prompt, "Supply crate")


func drop_to(to: Vector3) -> void:
	target = to
	_ia.key = "crate:%d" % crate_id
	var tw := create_tween()
	tw.tween_property(self, "global_position", to, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: Sfx.play_at("bell_clank", world, global_position, -4.0, 1.6))


func _prompt(_p: Node) -> String:
	if _opened:
		return ""
	var names: Array = []
	for id in contents:
		names.append(str(ItemDB.get_def(str(id)).get("name", id)))
	return "E: Open supply crate  (%s)" % ", ".join(PackedStringArray(names))


func is_opened() -> bool:
	return _opened


## The lid flying open (every machine).
func open_visual() -> void:
	if _opened:
		return
	_opened = true
	Sfx.play_at("crate_open", world, global_position, 0.0)
	var tw := create_tween()
	tw.tween_property(_lid, "rotation:x", -2.2, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_instance_valid(_ia):
		_ia.queue_free()
	get_tree().create_timer(2.5).timeout.connect(_vanish)


## Host: open it and spill the gear onto the deck.
func open(_p: Node = null) -> void:
	if _opened:
		return
	open_visual()
	if world.coop != null:
		world.coop.crate_opened(self)
	var n := contents.size()
	for i in n:
		var it := ItemDB.create_item(str(contents[i]), GameState.rng)
		var a := TAU * float(i) / maxf(float(n), 1.0) + 0.4
		var pos := global_position + Vector3(cos(a) * 0.6, 0.55, sin(a) * 0.6)
		var parent := world.get_drop_parent(pos)
		parent.add_child(it)
		it.global_position = pos
		it.linear_velocity = Vector3(cos(a), 2.0, sin(a)) * 0.8
		it.pop()


func _vanish() -> void:
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * 0.01, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)
