class_name ScreenFilter
extends CanvasLayer
## The retro "Lethal Company" screen filter (Shaders.screen_retro) over the 3D view and the
## underwater overlay. Sits under the HUD (layer 10) and menus (50) so text stays crisp.
## Settings persist in user://settings.cfg; toggle it from the main/pause menu or the dev panel.

const CFG := "user://settings.cfg"

static var enabled := true
static var v_res := 400.0
static var _loaded := false
static var _instances: Array = []

var _rect: ColorRect
var _mat: ShaderMaterial
var glitch := 0.0   # set by the HUD: extra tape damage when hurt / low on air


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		enabled = bool(cf.get_value("video", "retro_filter", true))
		v_res = float(cf.get_value("video", "retro_res", 400.0))


static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.load(CFG)
	cf.set_value("video", "retro_filter", enabled)
	cf.set_value("video", "retro_res", v_res)
	cf.save(CFG)


static func set_enabled(on: bool) -> void:
	enabled = on
	save_settings()
	_refresh_all()


static func set_resolution(r: float) -> void:
	v_res = r
	save_settings()
	_refresh_all()


## A burst of tape damage (getting hit).
static func kick(amount: float) -> void:
	for f in _instances:
		if is_instance_valid(f):
			(f as ScreenFilter).glitch = maxf((f as ScreenFilter).glitch, amount)


static func _refresh_all() -> void:
	for f in _instances:
		if is_instance_valid(f):
			(f as ScreenFilter).refresh()


func _ready() -> void:
	load_settings()
	name = "ScreenFilter"
	layer = 2
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Force a fresh copy of everything drawn so far (3D + underwater overlay) for the shader to read.
	var bb := BackBufferCopy.new()
	bb.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(bb)
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = Shaders.screen_retro()
	_rect.material = _mat
	add_child(_rect)
	_instances.append(self)
	refresh()


func _exit_tree() -> void:
	_instances.erase(self)


func refresh() -> void:
	visible = enabled
	_mat.set_shader_parameter("v_res", v_res)


func _process(delta: float) -> void:
	if visible:
		_mat.set_shader_parameter("glitch", glitch)
	glitch = maxf(glitch - delta * 0.5, 0.0)
