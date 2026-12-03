extends Object

## Procedural 1990s JDM internal combustion engine & exhaust synthesis.
## Generates zero-click, integer-cycle multi-harmonic AudioStreamWAV layers
## tailored to 4A-GE (AE86), SR20DET (Silvia S13), and 2JZ/RB26 Inline-6 profiles.

static var _wave_cache: Dictionary = {}
static var _crackle_stream: AudioStreamWAV = null
static var _limiter_pop_stream: AudioStreamWAV = null
static var _spool_stream: AudioStreamWAV = null

static func ensure_engine_audio_bus() -> StringName:
	if AudioServer.get_bus_index(&"Engine") != -1:
		return &"Engine"
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, &"Engine")
	AudioServer.set_bus_send(idx, &"Master")
	AudioServer.set_bus_volume_db(idx, -1.0)
	var dist := AudioEffectDistortion.new()
	dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
	dist.pre_gain = 1.5
	dist.drive = 0.34
	dist.post_gain = -2.5
	AudioServer.add_bus_effect(idx, dist, 0)
	var lpf := AudioEffectLowPassFilter.new()
	lpf.cutoff_hz = 5600.0
	lpf.resonance = 0.58
	AudioServer.add_bus_effect(idx, lpf, 1)
	return &"Engine"

static func get_engine_profile(style: String) -> Dictionary:
	match style.to_lower():
		"s13", "silvia", "s15":
			# SR20DET Turbo 4-Cylinder: gritty mid-bass, boosted spool, 7,600 RPM redline
			return {
				"id": "sr20det",
				"label": "SR20DET",
				"cyl_fire_factor": 2.0, # 4-cyl: 2 firings per crank rev
				"cylinders": 4,
				"idle_rpm": 900.0,
				"shift_rpm": 7050.0,
				"redline_rpm": 7600.0,
				"limiter_drop_rpm": 520.0,
				"base_low_rpm": 2000.0,
				"base_high_rpm": 4600.0,
				"has_factory_turbo": true,
				"gear_speed_fracs": [0.27, 0.46, 0.66, 0.85, 0.97],
				"low_weights": [0.44, 1.00, 0.38, 0.76, 0.24, 0.34, 0.14], # 0.5x, 1x, 1.5x, 2x, 2.5x, 3x, 4x
				"high_weights": [0.22, 0.85, 0.52, 0.92, 0.48, 0.62, 0.32],
				"drive": 2.6,
				"noise_amt": 0.12,
				"spool_gain_boost": 2.5,
			}
		"rx7", "inline6", "2jz", "rb26":
			# Deep, throaty 2JZ / RB26 Inline-6 growl, 8,000 RPM redline
			return {
				"id": "inline6",
				"label": "2JZ / RB26",
				"cyl_fire_factor": 3.0, # 6-cyl: 3 firings per crank rev
				"cylinders": 6,
				"idle_rpm": 850.0,
				"shift_rpm": 7450.0,
				"redline_rpm": 8000.0,
				"limiter_drop_rpm": 500.0,
				"base_low_rpm": 2000.0,
				"base_high_rpm": 4800.0,
				"has_factory_turbo": true,
				"gear_speed_fracs": [0.29, 0.49, 0.69, 0.87, 0.97],
				"low_weights": [0.36, 1.00, 0.46, 0.64, 0.22, 0.38, 0.16],
				"high_weights": [0.18, 0.72, 0.68, 0.88, 0.42, 0.76, 0.38],
				"drive": 2.1,
				"noise_amt": 0.10,
				"spool_gain_boost": 1.8,
			}
		_:
			# Toyota AE86 4A-GE NA: high-pitched, raspy 8,400 RPM ITB scream
			return {
				"id": "4age",
				"label": "4A-GE",
				"cyl_fire_factor": 2.0,
				"cylinders": 4,
				"idle_rpm": 950.0,
				"shift_rpm": 7850.0,
				"redline_rpm": 8400.0,
				"limiter_drop_rpm": 560.0,
				"base_low_rpm": 2200.0,
				"base_high_rpm": 5400.0,
				"has_factory_turbo": false,
				"gear_speed_fracs": [0.26, 0.45, 0.64, 0.84, 0.97],
				"low_weights": [0.30, 0.92, 0.44, 0.84, 0.34, 0.48, 0.20],
				"high_weights": [0.14, 0.68, 0.64, 0.96, 0.66, 0.86, 0.56],
				"drive": 2.45,
				"noise_amt": 0.11,
				"spool_gain_boost": 0.0,
			}

static func get_engine_streams(style: String) -> Dictionary:
	var profile := get_engine_profile(style)
	var key := str(profile["id"])
	if _wave_cache.has(key):
		return _wave_cache[key]

	var cyl_factor: float = float(profile["cyl_fire_factor"])
	var cylinders: int = int(profile["cylinders"])
	var low_fire_hz: float = float(profile["base_low_rpm"]) * cyl_factor / 60.0
	var high_fire_hz: float = float(profile["base_high_rpm"]) * cyl_factor / 60.0

	var low_wav := _synthesize_engine_loop(
		low_fire_hz,
		cylinders,
		profile["low_weights"],
		float(profile["drive"]),
		float(profile["noise_amt"]),
		0.45,
		false,
		101 + cylinders
	)
	var high_wav := _synthesize_engine_loop(
		high_fire_hz,
		cylinders,
		profile["high_weights"],
		float(profile["drive"]) * 1.15,
		float(profile["noise_amt"]) * 1.15,
		0.35,
		true,
		207 + cylinders
	)
	var entry := {"low": low_wav, "high": high_wav}
	_wave_cache[key] = entry
	return entry

static func _synthesize_engine_loop(
	fire_hz: float,
	cylinders: int,
	weights: Array,
	drive: float,
	noise_amt: float,
	target_duration: float,
	is_high_band: bool,
	seed_val: int
) -> AudioStreamWAV:
	var sample_rate: int = 22050
	# Lock loop length to an exact integer number of 720-degree (half-order) cycles so LOOP_FORWARD is click-free
	var half_hz: float = fire_hz * 0.5
	var full_cycles: int = maxi(4, int(round(target_duration * half_hz)))
	var num_samples: int = maxi(1024, int(round(float(full_cycles) / half_hz * float(sample_rate))))
	var exact_dur: float = float(num_samples) / float(sample_rate)
	var f_half_exact: float = float(full_cycles) / exact_dur
	var f_fire_exact: float = f_half_exact * 2.0

	var cyl_gains: Array = [1.0, 0.90, 1.05, 0.93] if cylinders == 4 else [1.0, 0.94, 1.03, 0.91, 1.04, 0.92]
	var harm_orders: Array = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0]
	var extra_orders: Array = [5.0, 6.0, 7.0] if is_high_band else [3.5, 5.0]
	var extra_gains: Array = [0.34, 0.24, 0.16] if is_high_band else [0.14, 0.10]

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var lp_noise: float = 0.0
	var raw_samples := PackedFloat32Array()
	raw_samples.resize(num_samples)

	var max_abs: float = 0.001
	var half_period: float = 1.0 / f_half_exact
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		# Cylinder-by-cylinder pulse envelope across the 4-stroke cycle
		var cycle_pos: float = fposmod(t / half_period, 1.0)
		var cyl_float: float = cycle_pos * float(cylinders)
		var cyl_idx: int = int(cyl_float) % cylinders
		var cyl_phase: float = fposmod(cyl_float, 1.0)
		var pulse_env: float = (sin(cyl_phase * PI) * exp(-cyl_phase * 1.45)) * cyl_gains[cyl_idx]

		var val: float = 0.0
		for h_idx in range(harm_orders.size()):
			var order: float = harm_orders[h_idx]
			var phase: float = TAU * (f_fire_exact * order) * t
			val += sin(phase + float(h_idx) * 0.25) * float(weights[h_idx])

		for e_idx in range(extra_orders.size()):
			var e_phase: float = TAU * (f_fire_exact * extra_orders[e_idx]) * t
			val += sin(e_phase + float(e_idx) * 0.4) * extra_gains[e_idx]

		# Combustion asymmetry: sharper compression/ignition bite + resonant tail
		var pulsed: float = val * (0.68 + 0.58 * pulse_env)
		var shaped: float = tanh(pulsed * drive + 0.18 * pulse_env)

		# Smooth loop-safe intake/exhaust gas rasp
		var wn: float = rng.randf_range(-1.0, 1.0)
		lp_noise = lp_noise * 0.58 + wn * 0.42
		var rasp: float = lp_noise * noise_amt * (0.45 + 0.85 * pulse_env)

		var out_v: float = shaped + rasp
		raw_samples[i] = out_v
		max_abs = maxf(max_abs, absf(out_v))

	# Crossfade last 32 samples cleanly into start for noise continuity
	var xfade_len: int = mini(32, num_samples / 8)
	for i in range(xfade_len):
		var alpha: float = float(i) / float(xfade_len)
		var tail_idx: int = num_samples - xfade_len + i
		raw_samples[tail_idx] = lerpf(raw_samples[tail_idx], raw_samples[i], alpha)

	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var norm: float = 0.82 / max_abs
	for i in range(num_samples):
		var s: float = clampf(raw_samples[i] * norm, -1.0, 1.0)
		byte_array.encode_s16(i * 2, int(s * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = num_samples
	wav.data = byte_array
	return wav

static func get_exhaust_crackle_stream() -> AudioStreamWAV:
	if _crackle_stream != null:
		return _crackle_stream
	var sample_rate: int = 22050
	var duration: float = 0.34
	var num_samples: int = int(sample_rate * duration)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4096
	# 3 staggered subtle overrun pops/burbles (warm exhaust thump + filtered crackle)
	var pop_times: Array[float] = [0.005, 0.095, 0.215]
	var pop_amps: Array[float] = [0.95, 0.72, 0.58]
	var lp: float = 0.0
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var n: float = rng.randf_range(-1.0, 1.0)
		lp = lp * 0.55 + n * 0.45
		var s: float = 0.0
		for p in range(pop_times.size()):
			var dt: float = t - pop_times[p]
			if dt >= 0.0 and dt < 0.09:
				var env: float = minf(dt / 0.003, 1.0) * exp(-dt * 42.0)
				var thump: float = sin(dt * lerpf(210.0, 72.0, minf(dt * 14.0, 1.0)) * TAU)
				var bark: float = lp * 0.65 + thump * 0.55
				s += tanh(bark * 2.0) * env * pop_amps[p]
		byte_array.encode_s16(i * 2, int(clampf(s * 0.72, -1.0, 1.0) * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_array
	_crackle_stream = wav
	return wav

static func get_turbo_spool_stream() -> AudioStreamWAV:
	if _spool_stream != null:
		return _spool_stream
	var sample_rate: int = 22050
	var duration: float = 0.30
	var num_samples: int = int(sample_rate * duration)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		# Filtered air induction rush + subtle soft turbo impeller whine (not an EV tone)
		var n: float = rng.randf_range(-1.0, 1.0)
		lp1 = lp1 * 0.72 + n * 0.28
		lp2 = lp2 * 0.30 + lp1 * 0.70
		var air_whoosh: float = (lp1 - lp2 * 0.6) * 0.85
		var turbine: float = sin(t * 1950.0 * TAU) * 0.14
		var sample_val: int = int(clampf(air_whoosh + turbine, -1.0, 1.0) * 32767.0)
		byte_array.encode_s16(i * 2, sample_val)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = num_samples
	wav.data = byte_array
	_spool_stream = wav
	return wav

static func get_limiter_pop_stream() -> AudioStreamWAV:
	if _limiter_pop_stream != null:
		return _limiter_pop_stream
	var sample_rate: int = 22050
	var duration: float = 0.085
	var num_samples: int = int(sample_rate * duration)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9860
	var lp: float = 0.0
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var env: float = minf(t / 0.002, 1.0) * exp(-t * 52.0)
		var n: float = rng.randf_range(-1.0, 1.0)
		lp = lp * 0.45 + n * 0.55
		var pulse: float = sin(t * lerpf(280.0, 82.0, minf(t * 18.0, 1.0)) * TAU)
		var s: float = tanh((lp * 0.72 + pulse * 0.65) * 2.2) * env * 0.78
		byte_array.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_array
	_limiter_pop_stream = wav
	return wav
