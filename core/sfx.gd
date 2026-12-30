extends Node
## Autoload "Sfx": all audio, synthesized at startup (no asset files needed).
## One-shots (UI, countdown, crash, fanfares), loops (engine hum, wall-grip
## rumble) and a synthwave menu music loop. Everything respects the toggles in
## Prefs, and haptics ride along with the heavier sounds.

const RATE := 22050

var _streams: Dictionary = {}
var _pool: Array = []            # round-robin one-shot players
var _pool_i: int = 0
var _engine: AudioStreamPlayer
var _grip: AudioStreamPlayer
var _music: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_streams()

	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)

	_engine = AudioStreamPlayer.new()
	_engine.stream = _streams["engine"]
	_engine.volume_db = -60.0
	add_child(_engine)

	_grip = AudioStreamPlayer.new()
	_grip.stream = _streams["grip"]
	_grip.volume_db = -60.0
	add_child(_grip)

	_music = AudioStreamPlayer.new()
	_music.stream = _streams["music_menu"]
	_music.volume_db = -9.0
	add_child(_music)

	apply_master_volume()


## Scale ALL audio via the Master bus. 1.0 = full, 0 = silent.
func apply_master_volume() -> void:
	var v: float = clampf(Prefs.master_volume, 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, -80.0 if v <= 0.001 else linear_to_db(v))
	AudioServer.set_bus_mute(0, v <= 0.001)


# --- Public API ---------------------------------------------------------------

func play(key: String, vol_db: float = 0.0, pitch: float = 1.0) -> void:
	if not Prefs.sound_on or not _streams.has(key):
		return
	var p: AudioStreamPlayer = _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _streams[key]
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()

## UI tap: click + tiny haptic.
func ui() -> void:
	play("click", -6.0)
	Prefs.haptic(8)

## Per-ship engine voice: heavier classes hum lower, twitchy ones sit higher
## and angrier. Set once when a ship is applied; engine_update rides on top.
var _engine_voice := 1.0

func engine_voice(char_idx: int) -> void:
	var voices := [1.0, 0.94, 0.90, 1.08, 1.16, 0.82, 1.24]
	_engine_voice = voices[clampi(char_idx, 0, voices.size() - 1)]

## Engine hum driven by speed fraction 0..1. Call every frame while racing.
func engine_update(frac: float) -> void:
	if not Prefs.sound_on:
		_engine.stop()
		return
	if not _engine.playing:
		_engine.play()
	frac = clampf(frac, 0.0, 1.0)
	_engine.pitch_scale = (0.78 + 0.62 * frac) * _engine_voice
	_engine.volume_db = lerpf(-32.0, -19.0, frac)

func engine_stop() -> void:
	_engine.stop()

## Wall-grip rumble. intensity 0..1 (use the grip gauge level).
func grip_update(active: bool, intensity: float) -> void:
	if not active or not Prefs.sound_on:
		_grip.stop()
		return
	if not _grip.playing:
		_grip.play()
	_grip.volume_db = lerpf(-26.0, -12.0, clampf(intensity, 0.0, 1.0))
	_grip.pitch_scale = 0.9 + 0.4 * intensity

## Crash thud scaled by severity 0..1 (adds a haptic kick).
func crash(severity: float) -> void:
	play("crash", lerpf(-16.0, -2.0, severity), randf_range(0.9, 1.1))
	Prefs.haptic(int(lerpf(10.0, 40.0, severity)))

var mood := "menu"               # the last one asked for, to go on with after a switch

## Music with moods: "menu" (synthwave), and three RACE loops picked by the
## circuit tier — "bright" (Easy/Medium), "dark" (Hard), "apex" (Expert).
func music(on: bool, kind: String = "menu") -> void:
	if on:
		mood = kind
	if on and Prefs.music_on:
		var st: AudioStreamWAV = _streams.get("music_" + kind, _streams["music_menu"])
		if _music.stream != st:
			_music.stop()
			_music.stream = st
		_music.volume_db = -9.0 if kind == "menu" else -14.0
		if not _music.playing:
			_music.play()
	else:
		_music.stop()

## Re-apply toggles after a settings change.
func refresh() -> void:
	if not Prefs.music_on:
		_music.stop()
	if not Prefs.sound_on:
		_engine.stop()
		_grip.stop()


# --- Synthesis ----------------------------------------------------------------

func _build_streams() -> void:
	_streams["click"] = _render(0.05, func(buf):
		_add(buf, 0.0, 0.05, 1250.0, 0.5, "sine", 12.0))
	_streams["count"] = _render(0.16, func(buf):
		_add(buf, 0.0, 0.16, 660.0, 0.5, "square", 8.0))
	_streams["go"] = _render(0.45, func(buf):
		_add(buf, 0.0, 0.45, 990.0, 0.45, "square", 5.0)
		_add(buf, 0.0, 0.45, 1485.0, 0.25, "sine", 5.0))
	_streams["crash"] = _render(0.30, func(buf):
		_add(buf, 0.0, 0.30, 0.0, 0.8, "noise", 14.0)
		_add(buf, 0.0, 0.18, 70.0, 0.7, "sine", 10.0))
	_streams["lap"] = _render(0.30, func(buf):
		_add(buf, 0.0, 0.12, 880.0, 0.4, "sine", 10.0)
		_add(buf, 0.12, 0.18, 1174.7, 0.4, "sine", 8.0))
	_streams["record"] = _render(0.55, func(buf):
		_sweep(buf, 0.0, 0.4, 600.0, 1800.0, 0.35)
		_add(buf, 0.35, 0.2, 2093.0, 0.25, "sine", 8.0))
	_streams["finish"] = _render(1.0, func(buf):
		var notes := [440.0, 554.37, 659.25, 880.0]
		for i in notes.size():
			_add(buf, i * 0.13, 0.5, notes[i], 0.30, "square", 5.0))
	_streams["lockout"] = _render(0.35, func(buf):
		_add(buf, 0.0, 0.35, 220.0, 0.5, "square", 7.0)
		_add(buf, 0.0, 0.35, 233.0, 0.5, "square", 7.0))
	# v1.9 stings.
	_streams["overtake"] = _render(0.20, func(buf):
		_sweep(buf, 0.0, 0.18, 520.0, 980.0, 0.30))
	_streams["fastest"] = _render(0.40, func(buf):
		_add(buf, 0.0, 0.10, 1318.5, 0.32, "sine", 10.0)
		_add(buf, 0.10, 0.26, 1760.0, 0.30, "sine", 7.0)
		_add(buf, 0.10, 0.26, 3520.0, 0.08, "sine", 9.0))
	_streams["unlock"] = _render(0.85, func(buf):
		var seq := [523.25, 659.25, 783.99, 1046.5]
		for i in seq.size():
			_add(buf, i * 0.11, 0.30, seq[i], 0.26, "square", 5.0)
			_add(buf, i * 0.11, 0.30, seq[i] * 2.0, 0.10, "sine", 6.0))
	_streams["medal"] = _render(0.95, func(buf):
		for f in [659.25, 830.61, 987.77]:
			_add(buf, 0.0, 0.9, f, 0.18, "sine", 2.2)
		_add(buf, 0.18, 0.6, 1318.5, 0.12, "sine", 3.0))
	# Arcade: one short, different sound per thing that can happen.
	_streams["pick"] = _render(0.20, func(buf):
		_add(buf, 0.0, 0.09, 784.0, 0.32, "sine", 14.0)
		_add(buf, 0.07, 0.13, 1174.7, 0.32, "sine", 12.0))
	_streams["bolt"] = _render(0.32, func(buf):
		_sweep(buf, 0.0, 0.30, 1500.0, 320.0, 0.34)
		_add(buf, 0.0, 0.10, 0.0, 0.25, "noise", 26.0))
	_streams["zap"] = _render(0.55, func(buf):
		_add(buf, 0.0, 0.22, 0.0, 0.55, "noise", 12.0)
		_sweep(buf, 0.03, 0.50, 760.0, 110.0, 0.42))
	_streams["shield"] = _render(0.40, func(buf):
		_add(buf, 0.0, 0.38, 392.0, 0.26, "sine", 5.0)
		_add(buf, 0.05, 0.33, 587.3, 0.24, "sine", 5.0))
	_streams["block"] = _render(0.30, func(buf):
		_add(buf, 0.0, 0.28, 1046.5, 0.30, "sine", 11.0)
		_add(buf, 0.0, 0.28, 1568.0, 0.22, "sine", 13.0))
	_streams["dash"] = _render(0.55, func(buf):
		_sweep(buf, 0.0, 0.50, 180.0, 900.0, 0.32)
		_add(buf, 0.0, 0.50, 0.0, 0.22, "noise", 5.0))
	_streams["green"] = _render(0.50, func(buf):
		for i in 4:
			_add(buf, i * 0.06, 0.30, [440.0, 554.4, 659.3, 880.0][i], 0.20, "sine", 7.0))
	_streams["bump"] = _render(0.16, func(buf):
		_add(buf, 0.0, 0.15, 118.0, 0.75, "sine", 20.0)
		_add(buf, 0.0, 0.05, 0.0, 0.30, "noise", 50.0))
	_streams["warn"] = _render(0.24, func(buf):
		_add(buf, 0.0, 0.09, 932.0, 0.26, "square", 12.0)
		_add(buf, 0.12, 0.09, 932.0, 0.26, "square", 12.0))
	_streams["engine"] = _make_engine_loop()
	_streams["grip"] = _make_grip_loop()
	_streams["music_menu"] = _make_music_loop()
	# Race moods: bright pop-major for the flowing tiers, a driving minor for
	# Hard, and a fast phrygian pulse for Expert. Same synth, different souls.
	_streams["music_bright"] = _make_music(
		[{"bass": 130.81, "notes": [261.63, 329.63, 392.00]},    # C
		 {"bass": 98.00,  "notes": [196.00, 246.94, 293.66]},    # G
		 {"bass": 110.00, "notes": [220.00, 261.63, 329.63]},    # Am
		 {"bass": 87.31,  "notes": [174.61, 220.00, 261.63]}],   # F
		0.25, false)
	_streams["music_dark"] = _make_music(
		[{"bass": 110.00, "notes": [220.00, 261.63, 329.63]},    # Am
		 {"bass": 98.00,  "notes": [196.00, 246.94, 293.66]},    # G
		 {"bass": 87.31,  "notes": [174.61, 220.00, 261.63]},    # F
		 {"bass": 82.41,  "notes": [164.81, 207.65, 246.94]}],   # E
		0.25, true)
	_streams["music_apex"] = _make_music(
		[{"bass": 130.81, "notes": [261.63, 311.13, 392.00]},    # Cm
		 {"bass": 103.83, "notes": [207.65, 261.63, 311.13]},    # Ab
		 {"bass": 116.54, "notes": [233.08, 293.66, 349.23]},    # Bb
		 {"bass": 98.00,  "notes": [196.00, 246.94, 293.66]}],   # G
		0.125, true)


## The draw and the eight newer power-ups. Made while the first arcade race
## counts down, one a frame, so opening the app takes no longer than before.
func arcade_sounds() -> void:
	if _streams.has("draw"):
		return
	_streams["draw"] = _render(0.95, func(buf):          # a wheel running out
		var at := 0.0
		for i in 9:
			_add(buf, at, 0.05, 620.0 + 40.0 * i, 0.26, "sine", 40.0)
			at += 0.05 + 0.012 * i)
	await get_tree().process_frame
	_streams["inside"] = _render(0.55, func(buf):        # up, then turned over
		_sweep(buf, 0.0, 0.24, 300.0, 900.0, 0.28)
		_sweep(buf, 0.24, 0.30, 900.0, 240.0, 0.28))
	await get_tree().process_frame
	_streams["paint"] = _render(0.50, func(buf):         # three wet drops
		for i in 3:
			_sweep(buf, i * 0.13, 0.12, 260.0 + 90.0 * i, 620.0 + 120.0 * i, 0.30))
	await get_tree().process_frame
	_streams["gold"] = _render(0.85, func(buf):          # a small bell
		_add(buf, 0.0, 0.80, 1046.5, 0.26, "sine", 4.0)
		_add(buf, 0.0, 0.80, 1568.0, 0.16, "sine", 5.0)
		_add(buf, 0.09, 0.70, 2093.0, 0.14, "sine", 6.0))
	await get_tree().process_frame
	_streams["borrow"] = _render(0.42, func(buf):        # one note leaves, a higher one arrives
		_add(buf, 0.0, 0.16, 440.0, 0.30, "sine", 11.0)
		_add(buf, 0.18, 0.24, 659.3, 0.32, "sine", 9.0))
	await get_tree().process_frame
	_streams["bird"] = _render(0.55, func(buf):          # a chirp
		for i in 3:
			_sweep(buf, i * 0.15, 0.10, 1700.0 + 160.0 * i, 2500.0 + 160.0 * i, 0.20))
	await get_tree().process_frame
	_streams["pass"] = _render(0.34, func(buf):
		_add(buf, 0.0, 0.10, 523.3, 0.24, "square", 14.0)
		_add(buf, 0.14, 0.16, 698.5, 0.24, "square", 12.0))
	await get_tree().process_frame
	_streams["tick"] = _render(0.09, func(buf):
		_add(buf, 0.0, 0.08, 1046.5, 0.34, "sine", 30.0))
	await get_tree().process_frame
	_streams["undertow"] = _render(0.75, func(buf):      # water pulling back
		_sweep(buf, 0.0, 0.72, 420.0, 90.0, 0.36)
		_add(buf, 0.0, 0.70, 0.0, 0.10, "noise", 4.0))
	await get_tree().process_frame
	_streams["magnet"] = _render(0.45, func(buf):        # a hum and a click
		_add(buf, 0.0, 0.34, 146.8, 0.42, "sine", 3.0)
		_add(buf, 0.0, 0.34, 151.0, 0.32, "sine", 3.0)
		_add(buf, 0.34, 0.08, 880.0, 0.30, "sine", 40.0))


func _render(dur: float, fill: Callable) -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(dur * RATE))
	fill.call(buf)
	return _to_wav(buf, false)

## Add a tone into buf: start/dur seconds, exponential decay `dk` per second.
func _add(buf: PackedFloat32Array, start: float, dur: float, freq: float,
		vol: float, shape: String, dk: float) -> void:
	var s0 := int(start * RATE)
	var n := int(dur * RATE)
	var phase := randf() * TAU if shape == "noise" else 0.0
	for i in n:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var t := float(i) / RATE
		var env := exp(-dk * t) * minf(t / 0.004, 1.0)   # 4ms attack
		var v: float
		match shape:
			"square":
				v = signf(sin(TAU * freq * t + phase)) * 0.6
			"saw":
				v = 2.0 * fposmod(freq * t, 1.0) - 1.0
			"noise":
				v = randf_range(-1.0, 1.0)
			_:
				v = sin(TAU * freq * t + phase)
		buf[idx] += v * vol * env

func _sweep(buf: PackedFloat32Array, start: float, dur: float,
		f0: float, f1: float, vol: float) -> void:
	var s0 := int(start * RATE)
	var n := int(dur * RATE)
	var phase := 0.0
	for i in n:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var t := float(i) / n
		phase += TAU * lerpf(f0, f1, t) / RATE
		buf[idx] += sin(phase) * vol * (1.0 - t * 0.5)

func _make_engine_loop() -> AudioStreamWAV:
	# 1 s seamless loop: low sine stack = deep, round hum (no buzzy saw
	# harmonics — the old version whined like a mosquito at high pitch).
	var n := RATE
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		v += sin(TAU * 55.0 * t) * 0.48
		v += sin(TAU * 110.0 * t) * 0.26
		v += sin(TAU * 165.0 * t) * 0.11
		v += sin(TAU * 220.0 * t) * 0.05
		# Gentle amplitude throb for texture instead of harmonic buzz.
		v *= 0.86 + 0.14 * sin(TAU * 9.0 * t)
		buf[i] = v * 0.55
	return _to_wav(buf, true)

func _make_grip_loop() -> AudioStreamWAV:
	# 1 s seamless loop: detuned low sines + shimmer = sparks scraping a rail.
	var n := RATE
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		v += sin(TAU * 52.0 * t) * 0.35
		v += sin(TAU * 89.0 * t) * 0.25
		v += sin(TAU * 1700.0 * t) * sin(TAU * 31.0 * t) * 0.18
		v += sin(TAU * 2333.0 * t) * sin(TAU * 47.0 * t) * 0.10
		v *= 0.75 + 0.25 * sin(TAU * 7.0 * t)
		buf[i] = v * 0.55
	return _to_wav(buf, true)

## Parameterized 8s loop: 4 chords x 2s. arp_step: 0.25 = eighths, 0.125 =
## sixteenths. driving_bass: pulse the bass on eighths instead of sustaining.
func _make_music(chords: Array, arp_step: float, driving_bass: bool) -> AudioStreamWAV:
	var dur := 8.0
	var n := int(dur * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for c in chords.size():
		var t0 := c * 2.0
		var ch: Dictionary = chords[c]
		if driving_bass:
			for k in 8:
				_add(buf, t0 + k * 0.25, 0.20, float(ch["bass"]), 0.17, "sine", 6.0)
		else:
			_add(buf, t0, 2.0, float(ch["bass"]), 0.20, "sine", 0.4)
		for f in ch["notes"]:
			_add(buf, t0, 2.0, float(f), 0.040, "sine", 0.3)
		var notes: Array = ch["notes"]
		var steps := int(2.0 / arp_step)
		for k in steps:
			var ni: int = [0, 1, 2, 1][k % 4]
			var f2: float = float(notes[ni]) * 2.0
			_add(buf, t0 + k * arp_step, arp_step * 0.9, f2, 0.10, "sine", 11.0)
		for k in 4:
			_add(buf, t0 + k * 0.5 + 0.25, 0.03, 0.0, 0.05, "noise", 60.0)
	return _to_wav(buf, true)

func _make_music_loop() -> AudioStreamWAV:
	# 8 s synthwave loop: Am F C G — sine bass, triangle pad, arpeggio, hats.
	var dur := 8.0
	var n := int(dur * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var chords := [
		{"bass": 110.00, "notes": [220.00, 261.63, 329.63]},   # Am
		{"bass": 87.31,  "notes": [174.61, 220.00, 261.63]},   # F
		{"bass": 130.81, "notes": [261.63, 329.63, 392.00]},   # C
		{"bass": 98.00,  "notes": [196.00, 246.94, 293.66]},   # G
	]
	for c in chords.size():
		var t0 := c * 2.0
		var ch: Dictionary = chords[c]
		# Bass: soft sine, whole chord.
		_add(buf, t0, 2.0, float(ch["bass"]), 0.20, "sine", 0.4)
		# Pad: chord tones sustained quietly.
		for f in ch["notes"]:
			_add(buf, t0, 2.0, float(f), 0.045, "sine", 0.3)
		# Arpeggio: 8 eighth-notes up-down.
		var seq := [0, 1, 2, 1, 0, 1, 2, 1]
		for k in 8:
			var f: float = float(ch["notes"][seq[k]]) * 2.0
			_add(buf, t0 + k * 0.25, 0.22, f, 0.11, "sine", 9.0)
		# Hats: tiny noise ticks on the off-beats.
		for k in 4:
			_add(buf, t0 + k * 0.5 + 0.25, 0.03, 0.0, 0.05, "noise", 60.0)
	return _to_wav(buf, true)

func _to_wav(buf: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w
