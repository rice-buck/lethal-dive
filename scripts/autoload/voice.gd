extends Node
## Co-op proximity voice chat.
##
## Your microphone is captured, cut to 16 kHz mono, squeezed 4:1 with IMA ADPCM (about 8 kB/s
## while you talk, nothing while you're quiet) and sent to the crew. Each crewmate's voice plays
## from their diver's head, so it gets quieter with distance and comes from where they are.
## Dead divers can still talk, but only other dead divers hear them (like Lethal Company).
## Voices are NOT muffled underwater yet (that comes later): they play on their own bus that
## skips the underwater filter.
##
## Open mic by default (it only sends while you're actually talking); push-to-talk (hold T) can
## be switched on in the co-op menu. Both are saved.

const RATE := 16000
const FRAME := 320                 # 20 ms at 16 kHz
const GATE_RMS := 0.012            # open mic: louder than this counts as talking
const GATE_HANG := 0.35            # keep sending this long after you stop
const HEAR_DIST := 40.0
const JITTER := 0.08               # buffer this much before a voice starts playing

const STEP_TABLE := [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60,
	66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494,
	544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
	3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289,
	16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
const INDEX_TABLE := [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]

var push_to_talk := false
var mic_enabled := true
var talking := false               # are we sending right now (for the HUD)

var _capture: AudioEffectCapture
var _mic: AudioStreamPlayer
var _running := false
var _resample_acc := 0.0
var _pcm: PackedFloat32Array = []
var _gate_t := 0.0
var _enc_pred := 0
var _enc_index := 0
var _seq := 0
var _speakers: Dictionary = {}     # peer -> {"p3": AudioStreamPlayer3D, "p2": AudioStreamPlayer, "pb": playback, "dec": [pred, index], "last": time}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	push_to_talk = bool(Net.get_setting("voice", "push_to_talk", false))
	mic_enabled = bool(Net.get_setting("voice", "mic", true))
	Net.on("voice", _on_voice)
	if not InputMap.has_action("push_to_talk"):
		InputMap.add_action("push_to_talk")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_T
		InputMap.action_add_event("push_to_talk", ev)


## Game audio goes through a bus named "Master" (where the underwater filter lives); voices go
## around it straight to the real output. The real master bus is renamed "Out" for that.
func _setup_buses() -> void:
	if AudioServer.get_bus_index("Out") != -1:
		return
	AudioServer.set_bus_name(0, "Out")
	AudioServer.add_bus(1)
	AudioServer.set_bus_name(1, "Master")
	AudioServer.set_bus_send(1, "Out")
	AudioServer.add_bus(2)
	AudioServer.set_bus_name(2, "Voice")
	AudioServer.set_bus_send(2, "Out")
	AudioServer.add_bus(3)
	AudioServer.set_bus_name(3, "VoiceMic")
	AudioServer.set_bus_send(3, "Out")
	AudioServer.set_bus_mute(3, true)        # never hear yourself
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(3, _capture)


func set_push_to_talk(on: bool) -> void:
	push_to_talk = on
	Net.set_setting("voice", "push_to_talk", on)


func set_mic_enabled(on: bool) -> void:
	mic_enabled = on
	Net.set_setting("voice", "mic", on)
	if not on:
		_stop_mic()


func _start_mic() -> void:
	if _running:
		return
	if _mic == null:
		_mic = AudioStreamPlayer.new()
		_mic.stream = AudioStreamMicrophone.new()
		_mic.bus = "VoiceMic"
		add_child(_mic)
	_mic.play()
	_capture.clear_buffer()
	_running = true


func _stop_mic() -> void:
	if _mic != null:
		_mic.stop()
	_running = false
	talking = false


func _process(delta: float) -> void:
	var want := Net.is_online() and GameState.in_game and mic_enabled
	if want and not _running:
		_start_mic()
	elif not want and _running:
		_stop_mic()
	if _running:
		_pump_mic(delta)
	_tidy_speakers()


# ------------------------------------------------------------------ sending

func _pump_mic(delta: float) -> void:
	var n := _capture.get_frames_available()
	if n <= 0:
		return
	var frames := _capture.get_buffer(n)
	var step := float(RATE) / AudioServer.get_mix_rate()
	for f in frames:
		_resample_acc += step
		if _resample_acc >= 1.0:
			_resample_acc -= 1.0
			_pcm.append(clampf((f.x + f.y) * 0.5 * 1.6, -1.0, 1.0))
	var ptt := Input.is_action_pressed("push_to_talk") and not GameState.is_ui_locked()
	while _pcm.size() >= FRAME:
		var chunk := _pcm.slice(0, FRAME)
		_pcm = _pcm.slice(FRAME)
		var send := false
		if push_to_talk:
			send = ptt
		else:
			var e := 0.0
			for v in chunk:
				e += v * v
			if sqrt(e / FRAME) > GATE_RMS:
				_gate_t = GATE_HANG
			send = _gate_t > 0.0
			_gate_t -= float(FRAME) / RATE
		talking = send
		if send:
			Net.send_voice(_encode(chunk))
		else:
			_enc_pred = 0
			_enc_index = 0
	var _unused := delta


## [seq][pred lo][pred hi][index] + FRAME/2 bytes of 4-bit samples.
func _encode(pcm: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(4 + FRAME / 2)
	_seq = (_seq + 1) & 0xFF
	out[0] = _seq
	out[1] = _enc_pred & 0xFF
	out[2] = (_enc_pred >> 8) & 0xFF
	out[3] = _enc_index
	var pred := _enc_pred
	var index := _enc_index
	for i in FRAME:
		var sample := int(pcm[i] * 32767.0)
		var step: int = STEP_TABLE[index]
		var diff := sample - pred
		var code := 0
		if diff < 0:
			code = 8
			diff = -diff
		var dq := step >> 3
		if diff >= step:
			code |= 4
			diff -= step
			dq += step
		if diff >= step >> 1:
			code |= 2
			diff -= step >> 1
			dq += step >> 1
		if diff >= step >> 2:
			code |= 1
			dq += step >> 2
		pred = clampi(pred - dq if code & 8 else pred + dq, -32768, 32767)
		index = clampi(index + int(INDEX_TABLE[code]), 0, 88)
		var b := 4 + (i >> 1)
		if i & 1 == 0:
			out[b] = code
		else:
			out[b] = out[b] | (code << 4)
	_enc_pred = pred
	_enc_index = index
	return out


# ------------------------------------------------------------------ hearing

func _on_voice(sender: int, a: Array) -> void:
	if not GameState.in_game or Coop.inst == null:
		return
	var frame: PackedByteArray = a[0]
	if frame.size() < 4 + FRAME / 2:
		return
	var speaker := Coop.inst.player_by_peer(sender)
	var me := Coop.inst.world.player
	if speaker == null or me == null or speaker.is_local:
		return
	# The dead hear the dead; the living hear the living.
	if speaker.dead != me.dead:
		return
	var sp := _speaker(sender, speaker)
	var pcm := _decode(frame)
	var use_2d := speaker.dead
	var player: Node = sp["p2"] if use_2d else sp["p3"]
	var other: Node = sp["p3"] if use_2d else sp["p2"]
	if other.playing:
		other.stop()
	if not player.playing:
		player.play()
		sp["pb"] = player.get_stream_playback()
		# A little silence up front so network jitter doesn't stutter.
		var pb0: AudioStreamGeneratorPlayback = sp["pb"]
		for i in int(JITTER * RATE):
			pb0.push_frame(Vector2.ZERO)
	var pb: AudioStreamGeneratorPlayback = sp["pb"]
	if pb == null:
		return
	if pb.get_frames_available() < pcm.size():
		pb.clear_buffer()
	for v in pcm:
		pb.push_frame(Vector2(v, v))
	sp["last"] = Time.get_ticks_msec()


func _decode(frame: PackedByteArray) -> PackedFloat32Array:
	var pred := frame[1] | (frame[2] << 8)
	if pred >= 32768:
		pred -= 65536
	var index := clampi(frame[3], 0, 88)
	var out := PackedFloat32Array()
	out.resize(FRAME)
	for i in FRAME:
		var byte := frame[4 + (i >> 1)]
		var code := byte & 0x0F if i & 1 == 0 else (byte >> 4) & 0x0F
		var step: int = STEP_TABLE[index]
		var dq := step >> 3
		if code & 4:
			dq += step
		if code & 2:
			dq += step >> 1
		if code & 1:
			dq += step >> 2
		pred = clampi(pred - dq if code & 8 else pred + dq, -32768, 32767)
		index = clampi(index + int(INDEX_TABLE[code]), 0, 88)
		out[i] = float(pred) / 32768.0
	return out


func _speaker(peer: int, who: Player) -> Dictionary:
	var sp: Dictionary = _speakers.get(peer, {})
	if not sp.is_empty() and is_instance_valid(sp["p3"]) and (sp["p3"] as Node).get_parent() == who.head:
		return sp
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.6
	var p3 := AudioStreamPlayer3D.new()
	p3.name = "Voice"
	p3.stream = gen
	p3.bus = "Voice"
	p3.max_distance = HEAR_DIST
	p3.unit_size = 7.0
	p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p3.volume_db = 2.0
	who.head.add_child(p3)
	var gen2 := AudioStreamGenerator.new()
	gen2.mix_rate = RATE
	gen2.buffer_length = 0.6
	var p2 := AudioStreamPlayer.new()
	p2.stream = gen2
	p2.bus = "Voice"
	p2.volume_db = -2.0
	who.add_child(p2)
	sp = {"p3": p3, "p2": p2, "pb": null, "last": 0}
	_speakers[peer] = sp
	return sp


## Stop players that went quiet (so a stale buffer doesn't loop silence forever).
func _tidy_speakers() -> void:
	var now := Time.get_ticks_msec()
	for peer in _speakers.keys():
		var sp: Dictionary = _speakers[peer]
		if not is_instance_valid(sp["p3"]):
			_speakers.erase(peer)
			continue
		if now - int(sp["last"]) > 600:
			for k in ["p3", "p2"]:
				var pl: Node = sp[k]
				if pl.playing:
					pl.stop()
			sp["pb"] = null


## Is this crewmate talking right now (for their name tag)?
func is_speaking(peer: int) -> bool:
	var sp: Dictionary = _speakers.get(peer, {})
	return not sp.is_empty() and Time.get_ticks_msec() - int(sp["last"]) < 250
