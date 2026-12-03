class_name SpearBundle
extends Item
## Six spare spears. Left-click with a spear gun somewhere in your inventory to load them into its quiver.


func setup(id: String, def: Dictionary, rng: RandomNumberGenerator) -> void:
	super.setup(id, def, rng)
	value = 0


func hold_hint(_p: Node) -> String:
	return "Left-click: load these spears into your spear gun"


func use_item(player: Node) -> void:
	var p := player as Player
	var gun: SpearGun = null
	for it in p.slots:
		if it is SpearGun:
			gun = it
	if gun == null:
		GameState.toast("You need a spear gun in your inventory.", 2.0)
		return
	var added := gun.add_spears(Balance.SPEAR_BUNDLE)
	if added <= 0:
		GameState.toast("The spear gun's quiver is full.", 2.0)
		return
	Sfx.play("stow", p, -6.0, 1.6)
	GameState.toast("Loaded %d spears into the spear gun." % added, 2.0)
	p.consume_held(self)
