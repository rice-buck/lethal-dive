class_name Retro
extends RefCounted
## Shared look for every in-world screen (wrist watch, scanner tablet, ship + bell status screens,
## terminal): chunky monospace text, phosphor colours, scanlines. One place to restyle them all.

const PHOSPHOR := Color(0.35, 1.0, 0.55)
const PHOSPHOR_DIM := Color(0.15, 0.55, 0.28)
const AMBER := Color(1.0, 0.72, 0.25)
const RED := Color(1.0, 0.3, 0.22)
const CRT_BG := Color(0.015, 0.05, 0.03)
const LCD_BG := Color(0.48, 0.74, 0.64)
const LCD_INK := Color(0.04, 0.12, 0.1)

static var _font: Font = null


static func font() -> Font:
	if _font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Menlo", "Monaco", "Courier New", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
		f.font_weight = 700
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_font = f
	return _font


static func label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


static func box(bg: Color, border: Color, width: int = 2, radius: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


## A SubViewport that renders `ui` and the material to show it on a 3D quad (glowing, unshaded,
## with CRT scanlines). The viewport only redraws while `active` is set by the caller.
static func screen(owner: Node, size: Vector2i, ui: Control, scanlines: float = 0.35) -> Array:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.gui_disable_input = true
	owner.add_child(vp)
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.add_child(ui)
	var mat := Shaders.crt_screen()
	mat.set_shader_parameter("screen_tex", vp.get_texture())
	mat.set_shader_parameter("scanlines", scanlines)
	return [vp, mat]


static func quad(w: float, h: float, mat: Material) -> MeshInstance3D:
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	var mi := MeshInstance3D.new()
	mi.mesh = qm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
