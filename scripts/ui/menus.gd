class_name Menus
extends CanvasLayer
## Main menu, pause menu, controls screen and game-over screen.

const CONTROLS_TEXT := """MOVE            W A S D
LOOK            Mouse
JUMP / SWIM UP  Space
SWIM DOWN       C  or  Ctrl
SPRINT          Shift   (limited stamina, burns air faster underwater)
INTERACT        E   (pick up, lever, helm, terminal, merchant)
DROP            G   (inside the bell = stow it on the racks)
USE ITEM        Left click   (flare, gear, spear gun, lay guideline)
HEADLAMP        F   (when you're wearing one)
HOLD BREATH     Hold Q   (no bubbles, no noise: hide from things that hear)
DIVE WATCH      Hold V   (depth + air left in your tank)
SCAN            Right click   (name + value of scrap right next to you)
SLOTS           1-4 or mouse wheel
PAUSE           Esc
DEV PANEL       `  (backtick)  or  F1
GOD / NOCLIP    F2 / F3      (Mac: you may need to hold fn)"""

var main   # the Main node (scripts/core/main.gd); untyped so its methods are called dynamically
var _bg: ColorRect
var _main_panel: Control
var _pause_panel: Control
var _controls_panel: Control
var _over_panel: Control
var _over_text: Label
var _controls_back: Callable


func setup(main_node) -> void:
	main = main_node
	name = "Menus"
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS

	_bg = ColorRect.new()
	_bg.color = Color(0.02, 0.09, 0.13)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)

	_main_panel = _panel()
	var v := _main_panel.get_child(0)
	_title(v, "LETHAL DIVE", 64, Color(1.0, 0.82, 0.2))
	_title(v, "prototype — phase 4: the coral reef", 18, Color(0.6, 0.8, 0.85))
	_spacer(v)
	_button(v, "New Game", func() -> void: main.start_game(false))
	_button(v, "Sandbox Mode", func() -> void: main.start_game(true))
	_small(v, "Sandbox: god mode + inspector on, unlimited flares, $9999.\nThe dev panel ( ` or F1 ) works in both modes.")
	_button(v, "Controls", func() -> void: show_controls(show_main))
	_filter_button(v)
	_button(v, "Quit", func() -> void: get_tree().quit())

	_pause_panel = _panel()
	var pv := _pause_panel.get_child(0)
	_title(pv, "PAUSED", 48, Color(1.0, 0.82, 0.2))
	_spacer(pv)
	_button(pv, "Resume", func() -> void: main.resume())
	_button(pv, "Controls", func() -> void: show_controls(show_pause))
	_filter_button(pv)
	_button(pv, "Quit to Main Menu", func() -> void: main.quit_to_menu())

	_controls_panel = _panel()
	var cv := _controls_panel.get_child(0)
	_title(cv, "CONTROLS", 40, Color(1.0, 0.82, 0.2))
	var mono := _small(cv, CONTROLS_TEXT)
	mono.add_theme_font_size_override("font_size", 17)
	mono.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button(cv, "Back", func() -> void: _controls_back.call())

	_over_panel = _panel()
	var ov := _over_panel.get_child(0)
	_title(ov, "FIRED.", 64, Color(0.9, 0.2, 0.15))
	_title(ov, "The company has no use for divers who miss quota.", 18, Color(0.85, 0.85, 0.85))
	_over_text = _small(ov, "")
	_over_text.add_theme_font_size_override("font_size", 20)
	_spacer(ov)
	_button(ov, "Main Menu", func() -> void: show_main())

	hide_all()


var _filter_buttons: Array = []


## "Screen filter: ON/OFF" (the retro posterized CRT look). Saved between sessions.
func _filter_button(parent: Node) -> void:
	ScreenFilter.load_settings()
	_button(parent, "", func() -> void:
		ScreenFilter.set_enabled(not ScreenFilter.enabled)
		_sync_filter_buttons())
	var b: Button = parent.get_child(parent.get_child_count() - 1)
	_filter_buttons.append(b)
	_sync_filter_buttons()


func _sync_filter_buttons() -> void:
	for b in _filter_buttons:
		(b as Button).text = "Retro screen filter: %s" % ("ON" if ScreenFilter.enabled else "OFF")


func _panel() -> Control:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	c.add_child(v)
	# CenterContainer's first child is the VBox; callers grab it with get_child(0).
	return c


func _title(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _small(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.7, 0.8, 0.82))
	parent.add_child(l)
	return l


func _spacer(parent: Node) -> void:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, 16)
	parent.add_child(s)


func _button(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 48)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	parent.add_child(b)


func hide_all() -> void:
	_bg.visible = false
	_main_panel.visible = false
	_pause_panel.visible = false
	_controls_panel.visible = false
	_over_panel.visible = false


func show_main() -> void:
	hide_all()
	_bg.visible = true
	_main_panel.visible = true


func show_pause() -> void:
	hide_all()
	_pause_panel.visible = true


func show_controls(back: Callable) -> void:
	_controls_back = back
	var was_bg := _bg.visible
	hide_all()
	_bg.visible = was_bg
	_controls_panel.visible = true


func show_game_over(summary: String) -> void:
	hide_all()
	_bg.visible = true
	_over_text.text = summary
	_over_panel.visible = true
