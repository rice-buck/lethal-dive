class_name WatchFace
extends Control
## The dive watch on your left wrist (hold V): depth, air left in your tank, a segment gauge.
## Backlit LCD look. Rendered into a SubViewport and shown on the watch in 3D.

var player: Player
var _depth: Label
var _o2: Label
var _status: Label
var _t := 0.0
const SEGMENTS := 12


func setup(p: Player) -> void:
	player = p
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status = Retro.label(self, "", 16, Retro.LCD_INK)
	_status.position = Vector2(14, 8)
	var dl := Retro.label(self, "DEPTH", 15, Retro.LCD_INK)
	dl.position = Vector2(14, 34)
	_depth = Retro.label(self, "", 40, Retro.LCD_INK)
	_depth.position = Vector2(12, 48)
	var ol := Retro.label(self, "AIR", 15, Retro.LCD_INK)
	ol.position = Vector2(14, 104)
	_o2 = Retro.label(self, "", 40, Retro.LCD_INK)
	_o2.position = Vector2(12, 118)


func _process(delta: float) -> void:
	_t += delta
	if player == null:
		return
	var depth := maxf(Balance.WATER_Y - player.head.global_position.y, 0.0)
	_depth.text = "%5.1fm" % depth if depth > 0.05 else " SURF"
	var secs := int(ceilf(player.oxygen))
	var low := player.oxygen < 60.0 and player.head_under
	var blink := low and fmod(_t, 0.8) < 0.4
	_o2.text = "" if blink else " %d:%02d" % [secs / 60, secs % 60]
	if player.in_air_pocket:
		_status.text = "BELL AIR"
	elif not player.head_under:
		_status.text = "BREATHING"
	elif low:
		_status.text = "!! LOW AIR !!"
	else:
		# Cycle through what's worth knowing: tank size, headlamp battery, spears.
		var info: Array = ["TANK %s" % Balance.fmt_time(player.max_oxygen)]
		var lf := player.lamp_charge_frac()
		if lf >= 0.0:
			info.append(("LAMP LOW %d%%" if lf < 0.15 else "LAMP %d%%") % int(lf * 100.0))
		var h := player.held_item()
		if h is SpearGun:
			var g := h as SpearGun
			info.append("SPEARS %d+%d" % [1 if g.loaded else 0, g.spare])
		_status.text = str(info[int(_t / 2.5) % info.size()])
	queue_redraw()


func _draw() -> void:
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Retro.LCD_BG)
	# Ghost segments + the live air gauge along the bottom.
	if player == null:
		return
	var frac := clampf(player.oxygen / player.max_oxygen, 0.0, 1.0)
	var lit := int(ceilf(frac * SEGMENTS))
	var w := (sz.x - 28.0) / SEGMENTS
	for i in SEGMENTS:
		var r := Rect2(14.0 + i * w, sz.y - 34.0, w - 3.0, 18.0)
		var c := Retro.LCD_INK if i < lit else Color(Retro.LCD_INK, 0.1)
		draw_rect(r, c)
	draw_rect(Rect2(Vector2(4, 4), sz - Vector2(8, 8)), Color(Retro.LCD_INK, 0.35), false, 2.0)
