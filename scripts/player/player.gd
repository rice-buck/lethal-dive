class_name Player
extends CharacterBody3D
## First-person diver. Walks on the boat / in the bell, swims in open water.
## Co-op note: only the local player (is_local) reads input. A remote player would be driven
## by synced state; everything else (vitals, inventory) already lives on this node.

signal died(cause: String)
signal inventory_changed

enum Mode { FOOT, SWIM, NOCLIP }

var world: World
var peer_id := 1
var is_local := true
var input_enabled := true

var mode: Mode = Mode.FOOT
var head: Node3D
var camera: Camera3D
var rig: DiverRig
var stash: Node3D
var bubbles: CPUParticles3D

var max_oxygen := Balance.TANK_SECONDS
var oxygen := Balance.TANK_SECONDS
var health := Balance.MAX_HEALTH
var dead := false
var speed_bonus := 0.0             # flippers
## Worn equipment (Gear items, kept in the hidden stash). Kept when you die.
var gear := {"flippers": null, "tank": null, "headlamp": null}
var headlamp: SpotLight3D
var _lamp_spill: OmniLight3D
var lamp_on := false

var slots: Array = []
var selected := 0

var in_air_pocket := false
var water_y := Balance.WATER_Y   # the water line above you (the sea surface, or a cave air bell's)
var cave_pocket := -1            # index of the cave air bell your head is in (-1 = none)
var holding_breath := false      # Q: no bubbles, no breathing sound (blind olms hunt by sound)
var _vapor: CPUParticles3D
var _vapor_t := 0.0
var head_under := false
var sprinting := false
var _stuck_t := 0.0
var stamina := 1.0              # 0..1, drawn as the thin line at the bottom of the screen
var _exhausted := false
var _stam_delay := 0.0

var _look_target: Object = null
var _yaw := 0.0
var _pitch := 0.0
var _scan_cd := 0.0
var _breath_t := 0.0
var _o2_warned: Dictionary = {}
var _noclip_was := false
var _trauma := 0.0
var _bob_t := 0.0
var _step_acc := 0.0
var _clock := 0.0
var _was_head_under := false
var _blood: CPUParticles3D
var _blood_burst: CPUParticles3D

# --- co-op ---
var display_name := ""
var net_on_floor := false        # remote divers: on the floor (walk animation)
var net_in_bell := false         # remote divers: their own machine says they're inside the bell
var net_aim := Transform3D()     # remote divers: where they aimed their last action
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_yaw := 0.0
var _net_pitch := 0.0
var _net_age := 0.0
var _net_has := false
var _net_reach := false
var _inv_dirty := false
var _ps_t := 0.0
var _name_tag: Label3D


func build() -> void:
	name = "Player"
	add_to_group("players")
	collision_layer = Layers.PLAYER
	collision_mask = Layers.WORLD
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	slots.resize(Balance.INVENTORY_SLOTS)

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.7
	cs.shape = cap
	cs.position = Vector3(0, 0.85, 0)
	add_child(cs)

	head = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.55, 0)
	add_child(head)

	camera = Camera3D.new()
	camera.fov = 75.0
	camera.near = 0.05
	camera.far = 700.0
	head.add_child(camera)
	camera.current = is_local

	rig = DiverRig.new()
	add_child(rig)
	rig.setup(self)
	if not is_local:
		# Another diver: we only place it where its owner says it is.
		collision_mask = 0
		rig.make_third_person()
		_name_tag = Label3D.new()
		_name_tag.text = display_name
		_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_name_tag.fixed_size = true
		_name_tag.pixel_size = 0.0011
		_name_tag.font_size = 30
		_name_tag.outline_size = 8
		_name_tag.modulate = Color(0.85, 0.95, 1.0, 0.85)
		_name_tag.position = Vector3(0, 2.05, 0)
		_name_tag.no_depth_test = false
		add_child(_name_tag)

	stash = Node3D.new()
	stash.name = "Stash"
	stash.visible = false
	add_child(stash)

	# Headlamp beam (only on when a headlamp is worn and switched on with F).
	headlamp = SpotLight3D.new()
	headlamp.name = "Headlamp"
	headlamp.light_color = Color(0.95, 0.97, 1.0)
	headlamp.spot_attenuation = 0.9
	headlamp.spot_angle_attenuation = 1.6
	# Generous bias: the cave walls are one big self-shadowing mesh, and a tight bias draws
	# contour-line acne all over them.
	headlamp.shadow_bias = 0.12
	headlamp.shadow_normal_bias = 2.5
	headlamp.position = Vector3(0.0, 0.08, -0.05)
	headlamp.visible = false
	camera.add_child(headlamp)
	# Back-scatter: the beam lights up the water around you a little, so walls just outside the
	# cone are faintly there instead of pitch black.
	_lamp_spill = OmniLight3D.new()
	_lamp_spill.name = "Spill"
	_lamp_spill.light_color = Color(0.8, 0.88, 0.95)
	_lamp_spill.omni_range = 7.0
	_lamp_spill.omni_attenuation = 1.6
	_lamp_spill.shadow_enabled = false
	_lamp_spill.light_specular = 0.0
	_lamp_spill.position = Vector3(0, 0, -1.2)
	headlamp.add_child(_lamp_spill)

	bubbles = CPUParticles3D.new()
	bubbles.amount = 14
	bubbles.lifetime = 2.5
	bubbles.one_shot = true
	bubbles.explosiveness = 0.85
	bubbles.local_coords = false
	bubbles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	bubbles.emission_sphere_radius = 0.08
	bubbles.direction = Vector3.UP
	bubbles.spread = 20.0
	bubbles.initial_velocity_min = 0.4
	bubbles.initial_velocity_max = 0.9
	bubbles.gravity = Vector3(0, 1.4, 0)
	bubbles.scale_amount_min = 0.4
	bubbles.scale_amount_max = 1.3
	var bm := SphereMesh.new()
	bm.radius = 0.025
	bm.height = 0.05
	bm.radial_segments = 8
	bm.rings = 4
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.roughness = 0.1
	bm.material = bmat
	bubbles.mesh = bm
	bubbles.position = Vector3(0, -0.05, -0.3)
	bubbles.emitting = false
	head.add_child(bubbles)

	_blood = _make_blood(18, 3.0, false)
	_blood.position = Vector3(0, 0.9, 0.2)
	add_child(_blood)
	_blood_burst = _make_blood(60, 2.5, true)
	_blood_burst.position = Vector3(0, 1.0, -0.4)
	add_child(_blood_burst)


func _make_blood(amount: int, lifetime: float, burst: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = burst
	p.explosiveness = 0.9 if burst else 0.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.25 if burst else 0.15
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 1.4 if burst else 0.3
	p.gravity = Vector3(0, 0.05, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 3.5
	var curve := Curve.new()
	curve.max_value = 2.0
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(0.5, 0.0, 0.02, 0.7))
	grad.set_color(1, Color(0.25, 0.0, 0.02, 0.0))
	p.color_ramp = grad
	# Soft billboarded puffs (a radial-gradient sprite) so blood reads as a cloud in the water.
	var m := QuadMesh.new()
	m.size = Vector2(0.22, 0.22)
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	var sg := Gradient.new()
	sg.set_color(0, Color(1, 1, 1, 0.9))
	sg.set_color(1, Color(1, 1, 1, 0.0))
	soft.gradient = sg
	soft.width = 64
	soft.height = 64
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.material = mat
	p.mesh = m
	p.emitting = false
	return p


# ------------------------------------------------------------------ input

func _can_act() -> bool:
	return is_local and input_enabled and not dead and not GameState.is_ui_locked() and not get_tree().paused


func _unhandled_input(event: InputEvent) -> void:
	if not _can_act():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * Balance.MOUSE_SENSITIVITY
		_pitch = clampf(_pitch - mm.relative.y * Balance.MOUSE_SENSITIVITY, -1.5, 1.5)
		rotation.y = _yaw
		head.rotation.x = _pitch
		rig.add_look_lag(mm.relative)
	elif event.is_action_pressed("interact"):
		_try_interact()
	elif event.is_action_pressed("drop"):
		drop_selected()
	elif event.is_action_pressed("use_item"):
		_use_selected()
	elif event.is_action_pressed("scan"):
		scan()
	elif event.is_action_pressed("lamp"):
		toggle_lamp()
	elif event.is_action_pressed("slot_1"):
		select_slot(0)
	elif event.is_action_pressed("slot_2"):
		select_slot(1)
	elif event.is_action_pressed("slot_3"):
		select_slot(2)
	elif event.is_action_pressed("slot_4"):
		select_slot(3)
	elif event.is_action_pressed("slot_next"):
		select_slot(wrapi(selected + 1, 0, slots.size()))
	elif event.is_action_pressed("slot_prev"):
		select_slot(wrapi(selected - 1, 0, slots.size()))


# ------------------------------------------------------------------ movement

func _physics_process(delta: float) -> void:
	if world == null:
		return
	if not is_local:
		_puppet_physics(delta)
		return
	if Net.is_online():
		_ps_t -= delta
		if _ps_t <= 0.0:
			_ps_t = 1.0 / Net.SNAPSHOT_HZ
			_send_state()
	if dead:
		velocity = Vector3.ZERO
		return
	_update_water_flags()

	var input_dir := Vector2.ZERO
	var up := 0.0
	sprinting = false
	if _can_act():
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		up = Input.get_action_strength("move_up") - Input.get_action_strength("move_down")
		var want_sprint := Input.is_action_pressed("sprint") and (input_dir.length() > 0.1 or absf(up) > 0.1)
		holding_breath = Input.is_action_pressed("hold_breath") and head_under and not _exhausted and stamina > 0.0
		if holding_breath:
			want_sprint = false
		sprinting = want_sprint and stamina > 0.0 and not _exhausted
	else:
		holding_breath = false
	rig.want_watch = _can_act() and Input.is_action_pressed("watch")
	_update_stamina(delta)

	if Dev.noclip != _noclip_was:
		_noclip_was = Dev.noclip
		collision_mask = 0 if Dev.noclip else Layers.WORLD

	if Dev.noclip:
		mode = Mode.NOCLIP
		_move_noclip(input_dir, up)
	elif mode == Mode.SWIM:
		_move_swim(delta, input_dir, up)
	else:
		_move_foot(delta, input_dir)

	_update_vitals(delta)
	_update_lamp(delta)
	_update_look_target()
	_scan_cd = maxf(_scan_cd - delta, 0.0)


func _update_stamina(delta: float) -> void:
	if Dev.god_mode or Dev.noclip:
		stamina = 1.0
		_exhausted = false
		return
	if holding_breath:
		stamina = maxf(stamina - delta / Balance.BREATH_HOLD_SECONDS, 0.0)
		_stam_delay = Balance.STAMINA_REFILL_DELAY
		if stamina <= 0.0:
			# Can't hold it any longer: a big burst of bubbles and a cough. Loud.
			_exhausted = true
			holding_breath = false
			_breath_t = 0.0
			bubbles.restart()
			Sfx.play("exhale_burst", self, -2.0)
			world.noise_event(global_position, Balance.NOISE_FORCED_EXHALE)
	elif sprinting:
		stamina = maxf(stamina - delta / Balance.STAMINA_SPRINT_SECONDS, 0.0)
		_stam_delay = Balance.STAMINA_REFILL_DELAY
		if stamina <= 0.0:
			_exhausted = true
			Sfx.play("breath", self, -6.0, 1.25)
	else:
		_stam_delay -= delta
		if _stam_delay <= 0.0:
			stamina = minf(stamina + delta / Balance.STAMINA_REFILL_SECONDS, 1.0)
		if _exhausted and stamina >= Balance.STAMINA_EXHAUSTED_UNTIL:
			_exhausted = false


func is_exhausted() -> bool:
	return _exhausted


func _update_water_flags() -> void:
	var head_pos := head.global_position
	var bell := world.bell
	var was_pocket := cave_pocket
	cave_pocket = -1
	water_y = Balance.WATER_Y
	# Under a cave air bell the "surface" is the bell's water line: you tread water there with your
	# head in the trapped air, exactly like at the sea surface.
	if world.location != null and world.location.has_method("water_level_at"):
		var wl: Array = world.location.call("water_level_at", global_position)
		if int(wl[1]) != -1:
			water_y = float(wl[0])
			if head_pos.y > water_y and world.location.call("air_pocket_at", head_pos) != -1:
				cave_pocket = int(wl[1])
	if cave_pocket != -1 and was_pocket == -1:
		Sfx.play("gasp", self, -4.0, randf_range(0.95, 1.05))
	var inside_bell := bell.is_point_inside(head_pos) or bell.is_point_inside(global_position + Vector3(0, 0.5, 0))
	in_air_pocket = cave_pocket != -1 or inside_bell
	head_under = head_pos.y < water_y and not in_air_pocket
	var body_in_water := global_position.y + 0.9 < water_y and not inside_bell
	if not Dev.noclip:
		mode = Mode.SWIM if body_in_water else Mode.FOOT
	# Floating motion while swimming/flying: no floor snapping, every surface is a wall.
	var want_motion := CharacterBody3D.MOTION_MODE_GROUNDED if (mode == Mode.FOOT and not Dev.noclip) else CharacterBody3D.MOTION_MODE_FLOATING
	if motion_mode != want_motion:
		motion_mode = want_motion


func speed_factor() -> float:
	var f := clampf(1.0 - total_weight() * Balance.WEIGHT_SPEED_PER_LB, Balance.MIN_SPEED_FACTOR, 1.0)
	return f * (1.0 + speed_bonus)


func _move_foot(delta: float, input_dir: Vector2) -> void:
	var speed := Balance.WALK_SPEED * speed_factor()
	if sprinting:
		speed *= Balance.SPRINT_MULT
	var dir := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	dir.y = 0.0
	if is_on_floor():
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		if _can_act() and Input.is_action_just_pressed("move_up"):
			velocity.y = Balance.JUMP_VELOCITY
	else:
		velocity.x = lerpf(velocity.x, dir.x * speed, clampf(4.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, dir.z * speed, clampf(4.0 * delta, 0.0, 1.0))
		velocity.y -= Balance.GRAVITY * delta
	move_and_slide()


func _move_swim(delta: float, input_dir: Vector2, up: float) -> void:
	# Subnautica-style: W swims where you look (including up/down), Space/C for straight up/down.
	var wish := camera.global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	wish += Vector3.UP * up
	if wish.length() > 1.0:
		wish = wish.normalized()
	var spd := Balance.SWIM_SPEED * speed_factor()
	if sprinting:
		spd *= Balance.SWIM_SPRINT_MULT
	velocity = velocity.lerp(wish * spd, clampf(Balance.SWIM_ACCEL * delta, 0.0, 1.0))
	var before := global_position
	# Buoyancy: heavy loot drags you down.
	velocity.y -= (Balance.BASE_SINK + total_weight() * Balance.SINK_PER_LB) * delta
	# Can't leave the water by swimming up — just bob at the surface.
	if head.global_position.y > water_y + 0.3 and velocity.y > 0.0:
		velocity.y = 0.0
	move_and_slide()
	_check_stuck(delta, wish, before)


## Wedged between rocks/coral: you're pushing but not moving while touching something. After a
## moment, pop to the nearest spot where you fit (prefers up and back the way you came).
func _check_stuck(delta: float, wish: Vector3, before: Vector3) -> void:
	var trying := wish.length() > 0.3
	var moved := (global_position - before).length() / maxf(delta, 0.0001)
	if trying and moved < 0.3 and get_slide_collision_count() > 0:
		_stuck_t += delta
	else:
		_stuck_t = maxf(_stuck_t - delta * 2.0, 0.0)
	if _stuck_t > 0.6:
		_stuck_t = 0.0
		_unstick(wish)


func _unstick(wish: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var shape := CapsuleShape3D.new()
	shape.radius = 0.37
	shape.height = 1.74
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = Layers.WORLD
	q.margin = 0.02
	var w := wish.normalized() if wish.length() > 0.01 else Vector3.FORWARD
	var side := w.cross(Vector3.UP).normalized() if absf(w.y) < 0.95 else Vector3.RIGHT
	var dirs := [Vector3.UP, (-w + Vector3.UP).normalized(), -w, (w + Vector3.UP).normalized(), side, -side,
		(side + Vector3.UP).normalized(), (-side + Vector3.UP).normalized(), w, Vector3.DOWN]
	for dist in [0.35, 0.7, 1.1, 1.6, 2.2]:
		for d in dirs:
			var dv: Vector3 = d
			var p := global_position + dv * float(dist)
			q.transform = Transform3D(Basis(), p + Vector3(0, 0.85, 0))
			if space.intersect_shape(q, 1).is_empty():
				var tw := create_tween()
				tw.tween_property(self, "global_position", p, 0.15).set_trans(Tween.TRANS_SINE)
				velocity = dv * 1.5
				return


func _move_noclip(input_dir: Vector2, up: float) -> void:
	var wish := camera.global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	wish += Vector3.UP * up
	var spd := Balance.NOCLIP_SPEED * Dev.noclip_speed * (2.5 if sprinting else 1.0)
	velocity = wish * spd
	move_and_slide()


func teleport(pos: Vector3, yaw: float) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_yaw = yaw
	rotation.y = yaw
	_pitch = 0.0
	head.rotation.x = 0.0


# ------------------------------------------------------------------ vitals

func _update_vitals(delta: float) -> void:
	if Dev.god_mode:
		oxygen = max_oxygen
		health = Balance.MAX_HEALTH
		return
	if cave_pocket != -1:
		# A cave air bell: breathe the trapped air, and it tops your tank up while it lasts.
		if oxygen < max_oxygen:
			var want2 := minf(Balance.AIR_POCKET_REFILL_RATE * delta, max_oxygen - oxygen)
			oxygen += float(world.location.call("breathe_pocket", cave_pocket, want2))
		_vapor_t += delta
		if _vapor_t > 3.4:
			_vapor_t = 0.0
			_puff_vapor()
	elif in_air_pocket and world.bell.bell_state != DivingBell.BellState.DOCKED:
		# Breathing bell air; the bell also tops up your tank from its reserve.
		if oxygen < max_oxygen:
			var want := minf(Balance.BELL_REFILL_RATE * delta, max_oxygen - oxygen)
			oxygen += world.bell.supply_air(want)
	elif head_under:
		var burn := Balance.SPRINT_O2_MULT if (sprinting and mode == Mode.SWIM) else 1.0
		oxygen = maxf(oxygen - delta * burn, 0.0)
		_breath_t += delta
		if _breath_t > 3.5 and not holding_breath:
			_breath_t = 0.0
			bubbles.restart()
			Sfx.play("breath", self, -16.0, randf_range(0.9, 1.1))
			world.noise_event(global_position, Balance.NOISE_BREATH)
	elif global_position.y > Balance.WATER_Y + 0.5:
		oxygen = minf(max_oxygen, oxygen + Balance.SURFACE_REFILL_RATE * delta)
	# (treading water at the surface: breathing air, tank untouched)

	for th in Balance.O2_WARNINGS:
		var t: float = th
		if oxygen < t and head_under and not _o2_warned.has(t):
			_o2_warned[t] = true
			# Your dive watch beeps; hold V to read it.
			Sfx.play("watch_beep", self, -4.0)
			get_tree().create_timer(0.45).timeout.connect(func() -> void: Sfx.play("watch_beep", self, -4.0))
			if t <= 60.0:
				GameState.toast("Your watch is beeping: low air (hold V)", 3.0)
		elif oxygen > t + 5.0 and _o2_warned.has(t):
			_o2_warned.erase(t)

	if oxygen <= 0.0 and head_under:
		damage(Balance.DROWN_DPS * delta, "Drowned")


func damage(amount: float, cause: String) -> void:
	if not is_local:
		if Net.is_host() and not dead:
			world.coop.send_hit(peer_id, amount, cause, Vector3.INF)
		return
	if dead or Dev.god_mode:
		return
	health -= amount
	if health <= 0.0:
		health = 0.0
		dead = true
		died.emit(cause)


func revive() -> void:
	dead = false
	health = Balance.MAX_HEALTH
	oxygen = max_oxygen
	velocity = Vector3.ZERO
	_o2_warned.clear()


# ------------------------------------------------------------------ looking / interacting

func _update_look_target() -> void:
	_look_target = null
	if not _can_act():
		return
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * Balance.INTERACT_RANGE
	var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.ITEMS | Layers.INTERACT, [get_rid()])
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty():
		return
	var col: Object = res["collider"]
	if col is Item:
		if (col as Item).state != Item.State.HELD:
			_look_target = col
	elif col is Interactable:
		_look_target = col


func get_prompt_text() -> String:
	if _look_target == null or not is_instance_valid(_look_target):
		var h := held_item()
		if h != null and h.has_method("hold_hint"):
			return str(h.call("hold_hint", self))
		return ""
	if _look_target is Item:
		var it := _look_target as Item
		var s := "E: Pick up %s" % it.display_name
		if it.two_handed:
			s += "   [two-handed]"
		if it.weight >= 10.0:
			s += "   %d lb" % int(it.weight)
		return s
	if _look_target is Interactable:
		return (_look_target as Interactable).get_prompt(self)
	return ""


func _try_interact() -> void:
	if _look_target == null or not is_instance_valid(_look_target):
		return
	rig.reach()
	if _look_target is Item:
		if Net.is_host():
			pick_up(_look_target as Item)
		else:
			world.coop.request("pick", [(_look_target as Item).uid])
	elif _look_target is Interactable:
		var ia := _look_target as Interactable
		if Net.is_host() or ia.local_only:
			ia.interact(self)
		else:
			world.coop.request("ia", [ia.net_key()])


# ------------------------------------------------------------------ inventory

## Put on a piece of gear from your hands. A piece of the same kind you were wearing goes to your hands.
func equip(g: Gear) -> void:
	var idx := slots.find(g)
	if idx == -1:
		return
	var old: Gear = gear[g.kind]
	slots[idx] = null
	g.hide_from_hand()
	gear[g.kind] = g
	if old != null:
		slots[idx] = old
	_apply_gear(old)
	_refresh_held()
	inventory_changed.emit()
	Sfx.play("stow", self, -6.0, 1.3)
	var msg := "Put on the %s." % g.display_name
	match g.kind:
		"flippers":
			msg += " You swim 20% faster."
		"tank":
			msg += " Your air now lasts %s." % Balance.fmt_time(max_oxygen)
		"headlamp":
			msg += " Press F to switch it on."
	if old != null:
		msg += " (Your old %s is in your hands.)" % old.display_name
	_tell(msg, 3.5)


func _apply_gear(old: Gear = null) -> void:
	speed_bonus = Balance.FLIPPERS_SPEED_BONUS if gear["flippers"] != null else 0.0
	rig.set_pro_fins(gear["flippers"] != null)
	var t: Gear = gear["tank"]
	var new_max := t.tank_seconds if t != null else Balance.TANK_SECONDS
	if not is_equal_approx(new_max, max_oxygen):
		var old_max := max_oxygen
		max_oxygen = new_max
		oxygen = clampf(oxygen + (new_max - old_max), 0.0, max_oxygen)
	var hl: Gear = gear["headlamp"]
	if hl == null:
		lamp_on = false
	else:
		headlamp.spot_range = float(hl.lamp[0])
		headlamp.spot_angle = float(hl.lamp[1])
		headlamp.light_energy = float(hl.lamp[2])
		headlamp.shadow_enabled = bool(hl.lamp[4]) and is_local
		_lamp_spill.light_energy = headlamp.light_energy * 0.07
	headlamp.visible = lamp_on
	var _unused := old


func toggle_lamp() -> void:
	var hl: Gear = gear["headlamp"]
	if hl == null:
		GameState.toast("You're not wearing a headlamp (buy one at the ship terminal).", 2.5)
		return
	if not lamp_on and hl.charge <= 0.0:
		Sfx.play("lever", self, -14.0, 2.0)
		GameState.toast("Headlamp battery is flat. It recharges on the boat and in the bell.", 2.5)
		return
	lamp_on = not lamp_on
	headlamp.visible = lamp_on
	Sfx.play("lever", self, -12.0, 2.2)


func _update_lamp(delta: float) -> void:
	var hl: Gear = gear["headlamp"]
	if hl == null:
		return
	var cap := float(hl.lamp[3])
	var charging := in_air_pocket or (mode == Mode.FOOT and not head_under)
	if lamp_on and not Dev.god_mode:
		hl.charge = maxf(hl.charge - delta, 0.0)
	if charging:
		hl.charge = minf(hl.charge + Balance.HEADLAMP_RECHARGE * delta, cap)
	var frac := hl.charge / cap
	if lamp_on:
		var e := float(hl.lamp[2])
		if frac < 0.15:
			# Dying battery: dim and flicker.
			e *= lerpf(0.3, 1.0, frac / 0.15) * (0.6 + 0.4 * absf(sin(Time.get_ticks_msec() * 0.023)) if randf() < 0.3 else 1.0)
		headlamp.light_energy = e
		_lamp_spill.light_energy = e * 0.07
		if hl.charge <= 0.0:
			lamp_on = false
			headlamp.visible = false
			Sfx.play("lever", self, -14.0, 1.6)


func lamp_charge_frac() -> float:
	var hl: Gear = gear["headlamp"]
	if hl == null:
		return -1.0
	return hl.charge / float(hl.lamp[3])


## Use up an item in your hands (spear bundles).
func consume_held(it: Item) -> void:
	var idx := slots.find(it)
	if idx == -1:
		return
	slots[idx] = null
	it.hide_from_hand()
	it.queue_free()
	_refresh_held()
	inventory_changed.emit()


func held_item() -> Item:
	return slots[selected] as Item


func get_items() -> Array:
	var out: Array = []
	for it in slots:
		if it != null:
			out.append(it)
	return out


func has_item(it: Item) -> bool:
	return slots.has(it)


func total_weight() -> float:
	var w := 0.0
	for it in slots:
		if it != null:
			w += (it as Item).weight
	return w


func _holding_two_handed() -> bool:
	var it := held_item()
	return it != null and it.two_handed


func _free_slot() -> int:
	if slots[selected] == null:
		return selected
	return slots.find(null)


func pick_up(it: Item) -> bool:
	if _holding_two_handed():
		_tell("Hands full — drop the %s first (G)." % held_item().display_name, 2.5)
		return false
	var idx := _free_slot()
	if idx == -1:
		_tell("Inventory full (4 slots).", 2.0)
		return false
	slots[idx] = it
	selected = idx
	it.on_picked_up(stash)
	_refresh_held()
	it.pop()
	Sfx.play("pickup", self, -8.0, randf_range(0.95, 1.08))
	return true


## Put an item straight into the inventory (crate, dev spawn). Returns false if no room.
func give_item(it: Item) -> bool:
	if _holding_two_handed() or _free_slot() == -1:
		return false
	return pick_up(it)


func select_slot(i: int) -> void:
	if i == selected:
		return
	if _holding_two_handed():
		GameState.toast("You need both hands for the %s." % held_item().display_name, 2.0)
		return
	selected = i
	_refresh_held()
	if not Net.is_host() and is_local:
		world.coop.request("sel", [i])


func _refresh_held() -> void:
	for i in slots.size():
		var it := slots[i] as Item
		if it != null:
			if i == selected:
				it.show_in_hand(rig.hold_point(it.two_handed))
			else:
				it.hide_from_hand()
	_inv_dirty = true
	inventory_changed.emit()


func remove_item(it: Item) -> void:
	var idx := slots.find(it)
	if idx != -1:
		slots[idx] = null
		_refresh_held()


## Destroys everything carried (death). Returns the scrap value lost.
func clear_inventory() -> int:
	var lost := 0
	for i in slots.size():
		var it := slots[i] as Item
		if it != null:
			if it.is_scrap:
				lost += it.value
			it.queue_free()
			slots[i] = null
	_inv_dirty = true
	inventory_changed.emit()
	return lost


func drop_selected() -> void:
	var it := held_item()
	if it == null:
		return
	var fwd := -camera.global_transform.basis.z
	var from := camera.global_position
	var target := from + fwd * 0.9 + Vector3(0, -0.25, 0)
	var q := PhysicsRayQueryParameters3D.create(from, target, Layers.WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		target = hp - fwd * 0.35
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, rotation.y, 0.0)), target)
	var vel := velocity * 0.5 + fwd * 0.8
	if Net.is_host():
		drop_item(it, xf, vel)
	else:
		world.coop.request("drop", [it.uid, xf, vel])


## Let go of `it` (host side). Inside the bell it goes onto the racks instead.
func drop_item(it: Item, xf: Transform3D, vel: Vector3) -> void:
	var idx := slots.find(it)
	if idx == -1:
		return
	if in_bell():
		slots[idx] = null
		if world.bell.try_stow(it, self):
			_tell("Stowed %s in the bell  (%d/%d)" % [it.display_name, world.bell.used_volume, Balance.BELL_CAPACITY], 2.0)
			_refresh_held()
			return
		slots[idx] = it
		return
	slots[idx] = null
	it.on_dropped(world.get_drop_parent(xf.origin), xf, vel)
	_refresh_held()
	Sfx.play("drop", self, -10.0, randf_range(0.9, 1.1))
	if head_under:
		world.noise_event(xf.origin, Balance.NOISE_DROP)


## A message for this diver only (the toast shows on its owner's screen).
func _tell(text: String, dur: float = 3.0) -> void:
	if is_local:
		GameState.toast(text, dur)
	else:
		world.coop.toast_to(peer_id, text, dur)


func _use_selected() -> void:
	var it := held_item()
	if it == null or not it.has_method("use_item"):
		return
	if Net.is_host():
		it.call("use_item", self)
	else:
		world.coop.request("use", [it.uid, camera.global_transform])


## Where this diver is looking from/at (for remote divers: what they sent with their action).
func aim_xform() -> Transform3D:
	if is_local or net_aim == Transform3D():
		return camera.global_transform
	return net_aim


## Right-click: a short-range sonar pulse that shows the name and value of scrap right next to you
## (like Lethal Company). Scrap further away you find by eye: it glints.
func scan() -> void:
	if _scan_cd > 0.0:
		return
	_scan_cd = Balance.SCAN_COOLDOWN
	for node in get_tree().get_nodes_in_group("items"):
		var it := node as Item
		if it == null or it.state == Item.State.HELD:
			continue
		if it.global_position.distance_to(camera.global_position) > Balance.SCAN_RANGE:
			continue
		it.show_scan(Balance.SCAN_SHOW_SECONDS)
	# Things that only look like scrap (anglerfish lures) answer too... not quite right.
	for node in get_tree().get_nodes_in_group("fake_scrap"):
		var n3 := node as Node3D
		if n3 != null and n3.global_position.distance_to(camera.global_position) <= Balance.SCAN_RANGE:
			n3.call("show_scan", Balance.SCAN_SHOW_SECONDS)
	Sfx.play("scan", self, -8.0)
	_spawn_scan_wave()


func _spawn_scan_wave() -> void:
	var wave := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	wave.mesh = sm
	var mat := Shaders.scan_wave()
	wave.material_override = mat
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(wave)
	wave.global_position = camera.global_position
	wave.scale = Vector3.ONE * 0.5
	var tw := wave.create_tween()
	tw.set_parallel(true)
	tw.tween_property(wave, "scale", Vector3.ONE * Balance.SCAN_RANGE, 0.75).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_method(_set_wave_fade.bind(mat), 1.0, 0.0, 0.75)
	tw.chain().tween_callback(wave.queue_free)


func _set_wave_fade(v: float, mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("fade", v)


## Hit by a monster: damage + shake + knockback + blood.
func take_hit(amount: float, cause: String, from: Vector3) -> void:
	if not is_local:
		if Net.is_host() and not dead:
			world.coop.send_hit(peer_id, amount, cause, from)
		return
	_trauma = minf(_trauma + 0.9, 1.0)
	var away := global_position - from
	away.y *= 0.3
	if away.length() > 0.01:
		velocity += away.normalized() * 5.0
	_blood_burst.restart()
	world.hud.hit_flash()
	damage(amount, cause)


## How far away a listening monster can hear you right now (fins, sprinting). Breathing is
## separate: each exhale is a noise event (see _update_vitals), and holding your breath stops it.
## Is the camera out of the water (above the sea, or up in a cave air bell)?
func camera_in_air() -> bool:
	var cy := camera.global_position.y
	return cy > Balance.WATER_Y or (cave_pocket != -1 and cy > water_y)


func noise_radius() -> float:
	if dead or not head_under:
		return 0.0
	var r := velocity.length() * Balance.NOISE_MOVE_PER_MPS
	if sprinting:
		r += Balance.NOISE_SPRINT_BONUS
	return r


## Your breath fogging in a cave air bell.
func _puff_vapor() -> void:
	if _vapor == null:
		_vapor = CPUParticles3D.new()
		_vapor.one_shot = true
		_vapor.amount = 14
		_vapor.lifetime = 2.2
		_vapor.explosiveness = 0.7
		_vapor.direction = Vector3(0, 0.3, -1)
		_vapor.spread = 25.0
		_vapor.initial_velocity_min = 0.2
		_vapor.initial_velocity_max = 0.5
		_vapor.gravity = Vector3(0, 0.08, 0)
		_vapor.scale_amount_min = 1.0
		_vapor.scale_amount_max = 2.5
		var m := SphereMesh.new()
		m.radius = 0.05
		m.height = 0.1
		m.radial_segments = 6
		m.rings = 3
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.9, 0.95, 1.0, 0.12)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.material = mat
		_vapor.mesh = m
		_vapor.position = Vector3(0, -0.08, -0.25)
		camera.add_child(_vapor)
	_vapor.restart()


func add_trauma(t: float) -> void:
	_trauma = minf(_trauma + t, 1.0)


# ------------------------------------------------------------------ camera feel

func _process(delta: float) -> void:
	if world == null or head == null:
		return
	_clock += delta
	var hv := Vector2(velocity.x, velocity.z).length()
	var y_off := 0.0
	var roll := 0.0
	var pitch_off := 0.0
	if dead:
		y_off = -0.6
		roll = 0.35
	elif mode == Mode.FOOT and on_floor() and hv > 0.5:
		_bob_t += delta * hv * 1.9
		y_off = -absf(sin(_bob_t)) * 0.05
		_step_acc += delta * hv
		if _step_acc > 1.7:
			_step_acc = 0.0
			Sfx.play("step", self, -14.0 if world.boat.contains_point(global_position) else -18.0, randf_range(0.85, 1.15))
	elif mode == Mode.SWIM:
		_bob_t += delta
		y_off = sin(_bob_t * 1.3) * 0.045
		var local_v := global_transform.basis.inverse() * velocity
		roll = clampf(-local_v.x * 0.012, -0.05, 0.05) + sin(_bob_t * 0.9) * 0.01
	# Gentle sea swell while standing on the boat at sea.
	if mode == Mode.FOOT and global_position.y > Balance.WATER_Y + 0.5 and world.location != null and world.location.is_dive_site:
		roll += sin(_clock * 0.55) * 0.012
		pitch_off += sin(_clock * 0.42 + 1.3) * 0.008
		y_off += sin(_clock * 0.5) * 0.04
	# Shake.
	_trauma = maxf(_trauma - delta * 1.4, 0.0)
	var sh := _trauma * _trauma
	var shake := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * sh * 0.12
	roll += randf_range(-1, 1) * sh * 0.08
	pitch_off += randf_range(-1, 1) * sh * 0.05
	head.position = Vector3(0, 1.55 + y_off, 0) + shake
	camera.rotation = Vector3(pitch_off, 0.0, roll)
	if not is_local:
		_puppet_process(delta)
		return
	var fov_target := 75.0
	if sprinting and hv > 3.0:
		fov_target = 81.0
	camera.fov = lerpf(camera.fov, fov_target, clampf(delta * 4.0, 0.0, 1.0))
	# Hand sway.
	# Splash when crossing the surface.
	if head_under != _was_head_under and not in_air_pocket:
		_was_head_under = head_under
		Sfx.play("splash", self, -6.0, 1.1 if head_under else 0.9)
	# Blood trail while injured underwater (sharks smell it).
	var bleeding := health < Balance.PLAYER_BLEED_HEALTH and head_under and not dead
	if _blood.emitting != bleeding:
		_blood.emitting = bleeding


func get_inspect_text() -> String:
	return "Player (peer %d)\nmode %s   O2 %.0f/%.0f   HP %.0f\nweight %.1f lb   speed x%.2f   air pocket %s" % [
		peer_id, Mode.keys()[mode], oxygen, max_oxygen, health, total_weight(), speed_factor(), in_air_pocket]


# ------------------------------------------------------------------ co-op

## Inside the diving bell? (For other divers we trust their own machine, which knows exactly.)
func in_bell() -> bool:
	if is_local:
		return world.bell.is_point_inside(global_position + Vector3(0, 0.9, 0))
	return net_in_bell or world.bell.is_point_inside(global_position + Vector3(0, 0.9, 0))


func on_floor() -> bool:
	return is_on_floor() if is_local else net_on_floor


## Our own diver, 20 times a second, to everyone (the host relays it).
func _send_state() -> void:
	var flags := 0
	if head_under: flags |= 1
	if sprinting: flags |= 2
	if holding_breath: flags |= 4
	if lamp_on: flags |= 8
	if in_air_pocket: flags |= 16
	if dead: flags |= 32
	if rig.want_watch: flags |= 64
	if rig.is_reaching(): flags |= 128
	if is_on_floor(): flags |= 256
	if world.bell.is_point_inside(global_position + Vector3(0, 0.9, 0)): flags |= 512
	Net.send_u("ps", [global_position, rotation.y, head.rotation.x, velocity, int(mode), flags, selected,
		health, cave_pocket, oxygen])


## Someone else's diver: a snapshot arrived.
func apply_state(a: Array) -> void:
	_net_pos = a[0]
	_net_yaw = float(a[1])
	_net_pitch = float(a[2])
	_net_vel = a[3]
	mode = int(a[4]) as Mode
	var flags := int(a[5])
	head_under = flags & 1 != 0
	sprinting = flags & 2 != 0
	holding_breath = flags & 4 != 0
	var want_lamp := flags & 8 != 0 and gear["headlamp"] != null
	if want_lamp != lamp_on:
		lamp_on = want_lamp
		headlamp.visible = lamp_on
	in_air_pocket = flags & 16 != 0
	dead = flags & 32 != 0
	visible = not dead
	rig.want_watch = flags & 64 != 0
	var reach := flags & 128 != 0
	if reach and not _net_reach:
		rig.reach()
	_net_reach = reach
	net_on_floor = flags & 256 != 0
	net_in_bell = flags & 512 != 0
	var sel := int(a[6])
	if sel != selected and sel >= 0 and sel < slots.size():
		selected = sel
		_refresh_held()
	health = float(a[7])
	cave_pocket = int(a[8])
	oxygen = float(a[9])
	_net_age = 0.0
	if not _net_has:
		_net_has = true
		global_position = _net_pos
		rotation.y = _net_yaw


func _puppet_physics(delta: float) -> void:
	if not _net_has:
		return
	_net_age += delta
	var target := _net_pos + _net_vel * minf(_net_age, 0.25)
	var k := 1.0 - exp(-14.0 * delta)
	if global_position.distance_to(target) > 6.0:
		global_position = target
	else:
		global_position = global_position.lerp(target, k)
	velocity = _net_vel
	rotation.y = lerp_angle(rotation.y, _net_yaw, k)
	head.rotation.x = lerpf(head.rotation.x, _net_pitch, k)
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED if mode == Mode.FOOT else CharacterBody3D.MOTION_MODE_FLOATING
	_update_lamp(delta)


func _puppet_process(_delta: float) -> void:
	if _name_tag != null:
		_name_tag.text = display_name + ("  ((talking))" if Voice.is_speaking(peer_id) else "")
		# Name tags are for finding each other on deck, not for spotting teammates through rock.
		_name_tag.visible = not dead and not head_under


func set_display_name(n: String) -> void:
	display_name = n
	if _name_tag != null:
		_name_tag.text = n


## The host says what this diver carries. Applies to every copy (yours included).
func apply_inventory(slot_items: Array, gear_items: Dictionary, sel: int) -> void:
	for i in slots.size():
		var it: Item = slot_items[i] if i < slot_items.size() else null
		slots[i] = it
		if it != null and (it.state != Item.State.HELD or it.get_parent() != stash):
			it.on_picked_up(stash)
	var old_lamp: Gear = gear["headlamp"]
	for kind in gear.keys():
		var g: Gear = gear_items.get(kind, null)
		gear[kind] = g
		if g != null:
			if g.state != Item.State.HELD or g.get_parent() != stash:
				g.on_picked_up(stash)
			g.hide_from_hand()
	# Your own selection is yours; other divers' comes from the host.
	if not is_local and sel >= 0 and sel < slots.size():
		selected = sel
	_apply_gear()
	if gear["headlamp"] != old_lamp and gear["headlamp"] == null:
		lamp_on = false
	_refresh_held()
	_inv_dirty = false


func inventory_uids() -> Array:
	var su: Array = []
	for it in slots:
		su.append((it as Item).uid if it != null else 0)
	var gu := {}
	for kind in gear:
		gu[kind] = (gear[kind] as Item).uid if gear[kind] != null else 0
	return [su, gu, selected]


## Host: anything in this diver's hands changed since the last broadcast?
func take_inv_dirty() -> bool:
	var d := _inv_dirty
	_inv_dirty = false
	return d
