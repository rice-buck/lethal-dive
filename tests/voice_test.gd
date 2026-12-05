extends Node
## Voice chat codec test: IMA ADPCM round trip at 16 kHz must sound like the input.
## Run: godot --headless --path . res://tests/voice_test.tscn

var fails: Array = []


func check(cond: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if cond else "FAIL", what])
	if not cond:
		fails.append(what)


func _ready() -> void:
	var frames := 25    # half a second
	var sig := 0.0
	var err := 0.0
	var total_bytes := 0
	for f in frames:
		var pcm := PackedFloat32Array()
		pcm.resize(Voice.FRAME)
		for i in Voice.FRAME:
			var t := float(f * Voice.FRAME + i) / Voice.RATE
			# A voice-ish mix: a fundamental, two formants and a little noise.
			pcm[i] = 0.35 * sin(TAU * 180.0 * t) + 0.2 * sin(TAU * 720.0 * t) + 0.1 * sin(TAU * 2400.0 * t) + randf_range(-0.01, 0.01)
		var enc: PackedByteArray = Voice._encode(pcm)
		total_bytes += enc.size()
		var dec: PackedFloat32Array = Voice._decode(enc)
		check(dec.size() == Voice.FRAME, "frame %d decodes to %d samples" % [f, Voice.FRAME]) if f == 0 else null
		if f > 0:    # the first frame starts the predictor from silence
			for i in Voice.FRAME:
				sig += pcm[i] * pcm[i]
				err += (pcm[i] - dec[i]) * (pcm[i] - dec[i])
	var snr := 10.0 * log(sig / maxf(err, 1e-9)) / log(10.0)
	print("     SNR %.1f dB, %d bytes per 20 ms frame, %.1f kB/s while talking" % [snr, total_bytes / frames, float(total_bytes) / frames * 50.0 / 1000.0])
	check(snr > 18.0, "round trip keeps the voice (SNR > 18 dB)")
	check(total_bytes / frames <= 170, "frames are small (<= 170 bytes)")
	print("VOICE TEST %s" % ("PASSED" if fails.is_empty() else "FAILED"))
	get_tree().quit(0 if fails.is_empty() else 1)
