class_name AudioDirector
extends Node
## Background audio: surface/underwater ambience crossfade, the bell winch, and tension
## (heartbeat + drone) that rises as monsters take an interest in you.

var world: World
var _surface: AudioStreamPlayer
var _under: AudioStreamPlayer
var _heart: AudioStreamPlayer
var _drone: AudioStreamPlayer
var _winch: AudioStreamPlayer3D
var _threat := 0.0


func setup(w: World) -> void:
	world = w
	name = "AudioDirector"
	_surface = _loop("amb_surface", -8.0)
	_under = _loop("amb_under", -80.0)
	_heart = _loop("heartbeat", -80.0)
	_drone = _loop("drone", -80.0)
	_winch = AudioStreamPlayer3D.new()
	_winch.stream = Sfx.stream("winch")
	_winch.volume_db = -6.0
	_winch.max_distance = 40.0
	_winch.unit_size = 6.0
	world.boat.add_child(_winch)
	_winch.position = Boat.WINCH


func _loop(id: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = Sfx.stream(id)
	p.volume_db = db
	add_child(p)
	p.play()
	return p


func _process(delta: float) -> void:
	if world == null or world.player == null or world.location == null:
		return
	var p := world.player
	var under := p.camera.global_position.y < Balance.WATER_Y
	var k := clampf(delta * 1.5, 0.0, 1.0)
	_surface.volume_db = lerpf(_surface.volume_db, -40.0 if under else -8.0, k)
	_under.volume_db = lerpf(_under.volume_db, -6.0 if under else -45.0, k)

	var target := world.location.get_threat(p) if under else 0.0
	_threat = lerpf(_threat, target, clampf(delta * 2.0, 0.0, 1.0))
	_heart.volume_db = linear_to_db(clampf((_threat - 0.25) * 1.4, 0.0001, 1.0)) - 2.0
	_heart.pitch_scale = 1.0 + clampf(_threat, 0.0, 1.0) * 0.45
	_drone.volume_db = linear_to_db(clampf(_threat * 0.9, 0.0001, 1.0)) - 4.0

	var moving := absf(world.bell.cable_speed) > 0.1
	if moving and not _winch.playing:
		_winch.play()
	elif not moving and _winch.playing:
		_winch.stop()
