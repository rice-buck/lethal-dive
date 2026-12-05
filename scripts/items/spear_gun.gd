class_name SpearGun
extends Item
## Band-powered spear gun. Left-click to fire where you're looking.
##   - Hit scrap: the line reels it back to you (into your hands if you have a free slot).
##   - Hit the shark: 40 damage and it backs off (3 hits kills it).
##   - Hit a moray: it hides in its den for a while.
##   - Hit rock: the spear sticks; swim over and press E to pull it out again.
## One spear loaded + spares in the side quiver (shown on the model). Reloads itself.

var loaded := true
var spare := Balance.SPEAR_START_SPARE
var _reload_t := 0.0
var _loaded_mesh: MeshInstance3D
var _quiver: Array = []


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	super.setup(id, def, rng)
	value = 0
	var mat := Item.material_for("metal", true)
	var k := MeshKit.new()
	k.rod(Vector3(0, 0.055, 0.25), Vector3(0, 0.055, -0.62), 0.006, 0.006, Color(0.75, 0.76, 0.78), 5)
	k.cylinder(0.012, 0.0, 0.06, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.055, -0.65)), Color(0.9, 0.9, 0.92), 6)
	_loaded_mesh = MeshInstance3D.new()
	_loaded_mesh.mesh = k.commit()
	_loaded_mesh.material_override = mat
	_visual.add_child(_loaded_mesh)
	for i in Balance.SPEAR_MAX_SPARE:
		var qk := MeshKit.new()
		var x := 0.03 + 0.004 * float(i % 3)
		var y := -0.02 + 0.016 * float(i / 3)
		qk.rod(Vector3(x + 0.04, y, 0.22), Vector3(x + 0.04, y, -0.2), 0.004, 0.004, Color(0.72, 0.73, 0.75), 4)
		var qm := MeshInstance3D.new()
		qm.mesh = qk.commit()
		qm.material_override = mat
		_visual.add_child(qm)
		_quiver.append(qm)
	_refresh_model()


## Held: grip in the hand, barrel pointing where you look.
func hand_pose() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -0.28), Vector3(0.02, 0.07, -0.26))


func hold_hint(_p: Node) -> String:
	if not loaded and spare <= 0:
		return "Out of spears: buy SPEARS at the terminal, or pull stuck spears out of the rock (E)"
	return ""


func use_item(player: Node) -> void:
	var p := player as Player
	if not loaded:
		Sfx.play("lever", p, -12.0, 2.6)
		if spare <= 0:
			p._tell("Out of spears.", 1.5)
		return
	loaded = false
	net_touch()
	_reload_t = Balance.SPEAR_RELOAD
	var cam := p.aim_xform()
	var fwd := -cam.basis.z
	var from := cam.origin + fwd * 0.7 + cam.basis.y * -0.08 + cam.basis.x * 0.08
	var sp := Spear.new()
	p.world.location.add_child(sp)
	sp.launch(p.world, self, from, fwd, p)
	Sfx.play("spear_fire", p, -2.0, randf_range(0.95, 1.05))
	p.add_trauma(0.18)
	if p.head_under:
		p.world.noise_event(p.global_position, Balance.NOISE_SPEAR)
	_refresh_model()


func add_spears(n: int) -> int:
	var room := Balance.SPEAR_MAX_SPARE - spare
	var added := mini(room, n)
	spare += added
	net_touch()
	_refresh_model()
	return added


func _process(delta: float) -> void:
	super._process(delta)
	if not loaded and spare > 0 and Net.is_host():
		_reload_t -= delta
		if _reload_t <= 0.0:
			loaded = true
			spare -= 1
			net_touch()
			_refresh_model()
			Sfx.play_at("spear_reload", self, global_position, -6.0)


func _refresh_model() -> void:
	if _loaded_mesh != null:
		_loaded_mesh.visible = loaded
	for i in _quiver.size():
		(_quiver[i] as MeshInstance3D).visible = i < spare


func net_extra() -> Dictionary:
	return {"loaded": loaded, "spare": spare}


func net_apply_extra(d: Dictionary) -> void:
	if d.has("loaded"):
		var was := loaded
		loaded = bool(d["loaded"])
		spare = int(d["spare"])
		if loaded and not was:
			Sfx.play_at("spear_reload", self, global_position, -6.0)
		_refresh_model()


func get_inspect_text() -> String:
	return super.get_inspect_text() + "\nLoaded: %s   spare: %d   reload in %.1fs" % [loaded, spare, maxf(_reload_t, 0.0)]
