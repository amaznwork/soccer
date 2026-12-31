class_name StadiumAudioManager
extends Node3D
## 100% procedural 3D stadium audio manager synthesizing AudioStreamWAV SFX at startup (ready for future .ogg overrides).

signal audio_event_triggered(event_name: String, detail: String)

const SAMPLE_RATE: int = 22050

@export var log_audio_events: bool = false
@export var ambient_crowd_volume_db: float = -22.0
@export var override_streams: Dictionary = {}

var _streams: Dictionary = {}
var _triggered_log: Array[String] = []

var _kick_3d: AudioStreamPlayer3D = null
var _whoosh_3d: AudioStreamPlayer3D = null
var _post_3d: AudioStreamPlayer3D = null
var _glove_3d: AudioStreamPlayer3D = null
var _net_3d: AudioStreamPlayer3D = null
var _slide_3d: AudioStreamPlayer3D = null
var _tackle_hit_3d: AudioStreamPlayer3D = null
var _skill_3d: AudioStreamPlayer3D = null
var _whistle_3d: AudioStreamPlayer3D = null

var _whistle_2d: AudioStreamPlayer = null
var _crowd_ambient_2d: AudioStreamPlayer = null
var _crowd_ambient_layer2_2d: AudioStreamPlayer = null
var _crowd_ooh_2d: AudioStreamPlayer = null
var _crowd_roar_2d: AudioStreamPlayer = null
var _crowd_roar_big_2d: AudioStreamPlayer = null
var _shot_riser_2d: AudioStreamPlayer = null
var _rain_ambient_2d: AudioStreamPlayer = null


func _ready() -> void:
	add_to_group("stadium_audio")
	if DisplayServer.get_name() == "headless":
		log_audio_events = true
	_synthesize_all_streams()
	_create_audio_players()
	start_stadium_ambience()


func _exit_tree() -> void:
	for p3d: AudioStreamPlayer3D in [_kick_3d, _whoosh_3d, _post_3d, _glove_3d, _net_3d, _slide_3d, _tackle_hit_3d, _skill_3d, _whistle_3d]:
		if p3d != null and is_instance_valid(p3d):
			p3d.stop()
			p3d.stream = null
	for p2d: AudioStreamPlayer in [_whistle_2d, _crowd_ambient_2d, _crowd_ambient_layer2_2d, _crowd_ooh_2d, _crowd_roar_2d, _crowd_roar_big_2d, _shot_riser_2d, _rain_ambient_2d]:
		if p2d != null and is_instance_valid(p2d):
			p2d.stop()
			p2d.stream = null
	_streams.clear()



func _create_audio_players() -> void:
	_kick_3d = _make_3d_player("KickPlayer3D", 85.0)
	_whoosh_3d = _make_3d_player("WhooshPlayer3D", 85.0)
	_post_3d = _make_3d_player("PostClangPlayer3D", 95.0)
	_glove_3d = _make_3d_player("GloveSavePlayer3D", 85.0)
	_net_3d = _make_3d_player("NetSwishPlayer3D", 85.0)
	_slide_3d = _make_3d_player("TurfSlidePlayer3D", 80.0)
	_tackle_hit_3d = _make_3d_player("TackleHitPlayer3D", 80.0)
	_skill_3d = _make_3d_player("SkillMovePlayer3D", 70.0)
	_whistle_3d = _make_3d_player("RefereeWhistlePlayer3D", 110.0)

	_whistle_2d = AudioStreamPlayer.new()
	_whistle_2d.name = "RefereeWhistlePlayer"
	add_child(_whistle_2d)

	_crowd_ambient_2d = AudioStreamPlayer.new()
	_crowd_ambient_2d.name = "CrowdAmbientPlayer"
	_crowd_ambient_2d.volume_db = ambient_crowd_volume_db
	add_child(_crowd_ambient_2d)

	# Phase 4: second detuned crowd bed layer (kills the audible 2s single-loop pattern).
	_crowd_ambient_layer2_2d = AudioStreamPlayer.new()
	_crowd_ambient_layer2_2d.name = "CrowdAmbientLayer2Player"
	_crowd_ambient_layer2_2d.volume_db = ambient_crowd_volume_db - 4.0
	_crowd_ambient_layer2_2d.pitch_scale = 0.93
	add_child(_crowd_ambient_layer2_2d)

	_crowd_ooh_2d = AudioStreamPlayer.new()
	_crowd_ooh_2d.name = "CrowdOohPlayer"
	add_child(_crowd_ooh_2d)

	_crowd_roar_2d = AudioStreamPlayer.new()
	_crowd_roar_2d.name = "CrowdRoarPlayer"
	add_child(_crowd_roar_2d)

	# Phase 4: big layered goal roar underlay (played together with crowd_roar on goals).
	_crowd_roar_big_2d = AudioStreamPlayer.new()
	_crowd_roar_big_2d.name = "CrowdRoarBigPlayer"
	add_child(_crowd_roar_big_2d)

	_shot_riser_2d = AudioStreamPlayer.new()
	_shot_riser_2d.name = "ShotRiserPlayer"
	add_child(_shot_riser_2d)

	_rain_ambient_2d = AudioStreamPlayer.new()
	_rain_ambient_2d.name = "RainAmbientPlayer"
	_rain_ambient_2d.volume_db = -18.0
	add_child(_rain_ambient_2d)


func _make_3d_player(node_name: String, max_dist: float) -> AudioStreamPlayer3D:
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p.name = node_name
	p.max_distance = max_dist
	p.unit_size = 10.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(p)
	return p


func _get_stream(key: String) -> AudioStream:
	if override_streams.has(key):
		var ov: Variant = override_streams[key]
		if ov is AudioStream:
			return ov as AudioStream
	if _streams.has(key):
		var st: Variant = _streams[key]
		if st is AudioStream:
			return st as AudioStream
	return null


func _record_event(event_name: String, detail: String) -> void:
	var entry: String = "%s (%s)" % [event_name, detail]
	_triggered_log.append(entry)
	audio_event_triggered.emit(event_name, detail)
	if log_audio_events:
		print("[Audio] %s: %s" % [event_name, detail])


func start_stadium_ambience() -> void:
	var st: AudioStream = _get_stream("crowd_ambient")
	if _crowd_ambient_2d != null and st != null:
		_crowd_ambient_2d.stream = st
		_crowd_ambient_2d.volume_db = ambient_crowd_volume_db
		if not _crowd_ambient_2d.playing:
			_crowd_ambient_2d.play()
		_record_event("crowd_ambient", "looping_murmur")
	if _crowd_ambient_layer2_2d != null and st != null:
		_crowd_ambient_layer2_2d.stream = st
		_crowd_ambient_layer2_2d.volume_db = ambient_crowd_volume_db - 4.0
		if not _crowd_ambient_layer2_2d.playing:
			_crowd_ambient_layer2_2d.play()


func set_crowd_ambient_layer2_mix(volume_db: float) -> void:
	if _crowd_ambient_layer2_2d != null:
		_crowd_ambient_layer2_2d.volume_db = clampf(volume_db, -60.0, 4.0)


func set_rain_ambience(active: bool, volume_db: float = -17.5) -> void:
	if _rain_ambient_2d == null:
		return
	if active:
		var st: AudioStream = _get_stream("rain_ambient")
		if st != null:
			_rain_ambient_2d.stream = st
			_rain_ambient_2d.volume_db = volume_db
			if not _rain_ambient_2d.playing:
				_rain_ambient_2d.play()
			_record_event("rain_ambient", "active vol=%.1fdB" % volume_db)
	else:
		if _rain_ambient_2d.playing:
			_rain_ambient_2d.stop()


func play_ball_kick(world_pos: Vector3, power_ratio: float, spin_magnitude: float = 0.0, is_aerial: bool = false) -> void:
	var p: float = clampf(power_ratio, 0.1, 1.0)
	var st: AudioStream = _get_stream("kick_bass")
	if _kick_3d != null and st != null:
		_kick_3d.global_position = world_pos
		_kick_3d.stream = st
		_kick_3d.volume_db = lerpf(-12.0, 2.0, p)
		_kick_3d.pitch_scale = lerpf(1.12, 0.84, p)
		_kick_3d.play()
	_record_event("kick_bass", "power=%.0f%% pos=(%.1f,%.1f,%.1f)" % [p * 100.0, world_pos.x, world_pos.y, world_pos.z])

	if is_aerial or spin_magnitude >= 15.0 or p >= 0.72:
		var wst: AudioStream = _get_stream("whoosh_curve")
		if _whoosh_3d != null and wst != null:
			_whoosh_3d.global_position = world_pos
			_whoosh_3d.stream = wst
			_whoosh_3d.volume_db = lerpf(-10.0, 0.5, p)
			_whoosh_3d.pitch_scale = 1.15 if is_aerial else lerpf(0.95, 1.18, clampf(spin_magnitude / 32.0, 0.0, 1.0))
			_whoosh_3d.play()
		_record_event("whoosh_curve", "aerial=%s spin=%.1f" % [str(is_aerial), spin_magnitude])


func play_post_clang(world_pos: Vector3, speed_mps: float) -> void:
	var st: AudioStream = _get_stream("post_clang")
	var intensity: float = clampf(speed_mps / 24.0, 0.3, 1.0)
	if _post_3d != null and st != null:
		_post_3d.global_position = world_pos
		_post_3d.stream = st
		_post_3d.volume_db = lerpf(-8.0, 3.0, intensity)
		_post_3d.pitch_scale = lerpf(0.94, 1.06, intensity)
		_post_3d.play()
	_record_event("post_clang", "speed=%.1fm/s pos=(%.1f,%.1f,%.1f)" % [speed_mps, world_pos.x, world_pos.y, world_pos.z])

	# Phase 4: metallic post hit = broadcast near-miss -> crowd "ooooh" reaction layered on top.
	var ooh: AudioStream = _get_stream("crowd_ooh")
	if _crowd_ooh_2d != null and ooh != null:
		_crowd_ooh_2d.stream = ooh
		_crowd_ooh_2d.volume_db = -6.0
		_crowd_ooh_2d.pitch_scale = lerpf(1.0, 1.10, intensity)
		_crowd_ooh_2d.play()
		_record_event("crowd_ooh", "post_near_miss speed=%.1fm/s" % speed_mps)


func play_glove_save(world_pos: Vector3, keeper_team: String) -> void:
	var st: AudioStream = _get_stream("glove_save")
	if _glove_3d != null and st != null:
		_glove_3d.global_position = world_pos
		_glove_3d.stream = st
		_glove_3d.volume_db = 0.5
		_glove_3d.pitch_scale = 1.02
		_glove_3d.play()
	_record_event("glove_save", "team=%s pos=(%.1f,%.1f,%.1f)" % [keeper_team, world_pos.x, world_pos.y, world_pos.z])


func play_net_swish(world_pos: Vector3, speed_mps: float) -> void:
	var st: AudioStream = _get_stream("net_swish")
	var intensity: float = clampf(speed_mps / 25.0, 0.35, 1.0)
	if _net_3d != null and st != null:
		_net_3d.global_position = world_pos
		_net_3d.stream = st
		_net_3d.volume_db = lerpf(-7.0, 1.5, intensity)
		_net_3d.pitch_scale = lerpf(0.92, 1.10, intensity)
		_net_3d.play()
	_record_event("net_swish", "speed=%.1fm/s pos=(%.1f,%.1f,%.1f)" % [speed_mps, world_pos.x, world_pos.y, world_pos.z])


func play_referee_whistle(reason: String = "kickoff", world_pos: Vector3 = Vector3.INF) -> void:
	var key: String = "referee_whistle"
	if reason == "fulltime":
		key = "referee_whistle_fulltime"
	elif reason == "foul" or reason == "penalty":
		key = "referee_whistle_foul"
	var st: AudioStream = _get_stream(key)
	if world_pos != Vector3.INF and _whistle_3d != null and st != null:
		_whistle_3d.global_position = world_pos + Vector3(0.0, 1.55, 0.0)
		_whistle_3d.stream = st
		_whistle_3d.volume_db = 1.5
		_whistle_3d.pitch_scale = 1.08 if reason == "penalty" else 1.04
		_whistle_3d.play()
		_record_event("referee_whistle_3d", "%s pos=(%.1f,%.1f,%.1f)" % [reason, world_pos.x, world_pos.y, world_pos.z])
	else:
		if _whistle_2d != null and st != null:
			_whistle_2d.stream = st
			_whistle_2d.volume_db = -3.5
			_whistle_2d.pitch_scale = 1.0
			_whistle_2d.play()
		_record_event("referee_whistle", reason)


func play_goal_crowd_roar(goal_id: String = "NorthGoal") -> void:
	var st: AudioStream = _get_stream("crowd_roar")
	if _crowd_roar_2d != null and st != null:
		_crowd_roar_2d.stream = st
		_crowd_roar_2d.volume_db = -1.5
		_crowd_roar_2d.play()
	# Phase 4: explosive layered goal roar — big chant underlay beneath the classic roar.
	var big: AudioStream = _get_stream("crowd_roar_big")
	if _crowd_roar_big_2d != null and big != null:
		_crowd_roar_big_2d.stream = big
		_crowd_roar_big_2d.volume_db = -3.5
		_crowd_roar_big_2d.play()
	_record_event("crowd_roar", "goal=%s layered_big=%s" % [goal_id, str(_crowd_roar_big_2d != null and big != null)])


func play_shot_riser() -> void:
	# Phase 4: subtle broadcast tension riser while the player charges a shot.
	var st: AudioStream = _get_stream("shot_riser")
	if _shot_riser_2d != null and st != null:
		_shot_riser_2d.stream = st
		_shot_riser_2d.volume_db = -14.0
		_shot_riser_2d.pitch_scale = 1.0
		if not _shot_riser_2d.playing:
			_shot_riser_2d.play()
		_record_event("shot_riser", "charge_start")


func stop_shot_riser() -> void:
	if _shot_riser_2d != null and _shot_riser_2d.playing:
		_shot_riser_2d.stop()


func play_turf_slide(world_pos: Vector3) -> void:
	var st: AudioStream = _get_stream("turf_slide")
	if _slide_3d != null and st != null:
		_slide_3d.global_position = world_pos
		_slide_3d.stream = st
		_slide_3d.volume_db = 0.5
		_slide_3d.pitch_scale = 1.0
		_slide_3d.play()
	_record_event("turf_slide", "pos=(%.1f,%.1f,%.1f)" % [world_pos.x, world_pos.y, world_pos.z])


func play_tackle_intercept(world_pos: Vector3) -> void:
	var st: AudioStream = _get_stream("tackle_thud")
	if _tackle_hit_3d != null and st != null:
		_tackle_hit_3d.global_position = world_pos
		_tackle_hit_3d.stream = st
		_tackle_hit_3d.volume_db = 1.5
		_tackle_hit_3d.pitch_scale = 0.96
		_tackle_hit_3d.play()
	_record_event("tackle_thud", "pos=(%.1f,%.1f,%.1f)" % [world_pos.x, world_pos.y, world_pos.z])


func play_skill_move(world_pos: Vector3, move_name: String = "STEPOVER") -> void:
	var st: AudioStream = _get_stream("skill_whoosh")
	if _skill_3d != null and st != null:
		_skill_3d.global_position = world_pos
		_skill_3d.stream = st
		_skill_3d.volume_db = -3.0
		_skill_3d.pitch_scale = 1.12 if move_name == "ROULETTE" else 1.0
		_skill_3d.play()
	_record_event("skill_whoosh", "move=%s pos=(%.1f,%.1f,%.1f)" % [move_name, world_pos.x, world_pos.y, world_pos.z])


func play_dry_pass(world_pos: Vector3, power_ratio: float = 0.32) -> void:
	var p: float = clampf(power_ratio, 0.15, 0.70)
	var st: AudioStream = _get_stream("kick_pass")
	if st == null:
		st = _get_stream("kick_bass")
	if _kick_3d != null and st != null:
		_kick_3d.global_position = world_pos
		_kick_3d.stream = st
		_kick_3d.volume_db = lerpf(-11.0, -3.5, p)
		_kick_3d.pitch_scale = lerpf(1.22, 1.04, p)
		_kick_3d.play()
	_record_event("kick_pass", "power=%.0f%% pos=(%.1f,%.1f,%.1f)" % [p * 100.0, world_pos.x, world_pos.y, world_pos.z])


func play_tension_murmur(reason: String = "set_piece") -> void:
	var st: AudioStream = _get_stream("crowd_tension")
	if _crowd_roar_2d != null and st != null:
		_crowd_roar_2d.stream = st
		_crowd_roar_2d.volume_db = -8.5
		_crowd_roar_2d.pitch_scale = 1.0
		_crowd_roar_2d.play()
	_record_event("crowd_tension", reason)


func set_crowd_ambient_mix(volume_db: float, pitch_scale: float = 1.0) -> void:
	if _crowd_ambient_2d != null:
		_crowd_ambient_2d.volume_db = clampf(volume_db, -48.0, 2.0)
		_crowd_ambient_2d.pitch_scale = clampf(pitch_scale, 0.80, 1.28)


func set_rain_volume_db(volume_db: float) -> void:
	if _rain_ambient_2d != null and _rain_ambient_2d.playing:
		_rain_ambient_2d.volume_db = clampf(volume_db, -48.0, 0.0)


func is_ambience_active() -> bool:
	return _streams.has("crowd_ambient") and _crowd_ambient_2d != null


func get_triggered_events() -> Array[String]:
	return _triggered_log.duplicate()


func clear_triggered_events() -> void:
	_triggered_log.clear()


# --- Procedural 16-bit Mono PCM AudioStreamWAV Synthesizers ---

func _synthesize_all_streams() -> void:
	_streams["kick_bass"] = _synth_kick_bass()
	_streams["kick_pass"] = _synth_kick_pass()
	_streams["whoosh_curve"] = _synth_whoosh_curve()
	_streams["post_clang"] = _synth_post_clang()
	_streams["glove_save"] = _synth_glove_save()
	_streams["net_swish"] = _synth_net_swish()
	_streams["turf_slide"] = _synth_turf_slide()
	_streams["tackle_thud"] = _synth_tackle_thud()
	_streams["skill_whoosh"] = _synth_skill_whoosh()
	_streams["referee_whistle"] = _synth_whistle(0.46, false)
	_streams["referee_whistle_foul"] = _synth_whistle(0.62, false)
	_streams["referee_whistle_fulltime"] = _synth_whistle(0.88, true)
	_streams["crowd_ambient"] = _synth_crowd_ambient(2.0)
	_streams["crowd_roar"] = _synth_crowd_roar(2.2)
	_streams["crowd_roar_big"] = _synth_crowd_roar_big(3.2)
	_streams["crowd_ooh"] = _synth_crowd_ooh(1.4)
	_streams["shot_riser"] = _synth_shot_riser(0.9)
	_streams["crowd_tension"] = _synth_crowd_tension(1.6)
	_streams["rain_ambient"] = _synth_rain_ambient(2.2)


func _synth_kick_pass() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.12)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 109
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 36.0)
		var freq: float = lerpf(210.0, 95.0, clampf(t / 0.06, 0.0, 1.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var slap: float = (rng.randf() * 2.0 - 1.0) * exp(-t * 85.0)
		lp = lerpf(lp, slap, 0.35)
		buf[i] = clampf((sin(phase) * 0.72 + lp * 0.45) * env, -1.0, 1.0)
	return _build_wav(buf, false)


func _synth_crowd_tension(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 612
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.25, t) * (1.0 - smoothstep(duration_sec - 0.55, duration_sec, t))
		var white: float = rng.randf() * 2.0 - 1.0
		lp1 = lerpf(lp1, white, 0.06)
		lp2 = lerpf(lp2, lp1, 0.08)
		var swell: float = 0.72 + 0.28 * sin(TAU * 1.4 * t)
		var sub_oh: float = sin(TAU * 145.0 * t) * 0.14 + sin(TAU * 220.0 * t) * 0.08
		buf[i] = clampf((lp2 * 2.2 + sub_oh) * swell * env * 0.65, -1.0, 1.0)
	return _build_wav(buf, false)


func _build_wav(samples: PackedFloat32Array, loop_audio: bool = false) -> AudioStreamWAV:
	var count: int = samples.size()
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(count * 2)
	for i: int in range(count):
		var clamped: float = clampf(samples[i], -1.0, 1.0)
		var s16: int = int(round(clamped * 32767.0))
		bytes[i * 2] = s16 & 0xFF
		bytes[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	if loop_audio:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav


func _synth_kick_bass() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.22)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 101
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var freq: float = lerpf(145.0, 44.0, clampf(t / 0.11, 0.0, 1.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var sub: float = sin(phase) * exp(-t * 18.0) * 0.85
		var raw_n: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw_n, 0.35)
		var snap: float = lp * exp(-t * 85.0) * 0.55
		buf[i] = tanh((sub + snap) * 1.4) * 0.92
	return _build_wav(buf, false)


func _synth_whoosh_curve() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.38)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 202
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var env: float = sin(u * PI) * pow(1.0 - u, 0.45)
		var noise: float = rng.randf_range(-1.0, 1.0)
		var cutoff: float = lerpf(0.08, 0.34, sin(u * PI))
		lp1 = lerpf(lp1, noise, cutoff)
		lp2 = lerpf(lp2, lp1, cutoff * 0.7)
		var band: float = lp1 - lp2 * 0.6
		var whistle_tone: float = sin(TAU * lerpf(420.0, 860.0, u) * (float(i) / float(SAMPLE_RATE))) * 0.12
		buf[i] = (band * 1.65 + whistle_tone) * env * 0.80
	return _build_wav(buf, false)


func _synth_post_clang() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.72)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 303
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p1: float = sin(TAU * 585.0 * t) * exp(-t * 4.8) * 0.50
		var p2: float = sin(TAU * 1245.0 * t) * exp(-t * 7.2) * 0.36
		var p3: float = sin(TAU * 1930.0 * t) * exp(-t * 11.0) * 0.24
		var p4: float = sin(TAU * 2840.0 * t) * exp(-t * 16.0) * 0.16
		var strike: float = rng.randf_range(-1.0, 1.0) * exp(-t * 110.0) * 0.50
		buf[i] = tanh((p1 + p2 + p3 + p4 + strike) * 1.15) * 0.90
	return _build_wav(buf, false)


func _synth_glove_save() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.18)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 404
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var freq: float = lerpf(195.0, 88.0, clampf(t / 0.08, 0.0, 1.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thud: float = sin(phase) * exp(-t * 28.0) * 0.65
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.45)
		var slap: float = lp * exp(-t * 52.0) * 0.65
		buf[i] = clampf((thud + slap) * 1.1, -0.95, 0.95)
	return _build_wav(buf, false)


func _synth_net_swish() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.34)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 505
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.025, t) * exp(-t * 8.5)
		var flutter: float = 0.72 + 0.28 * sin(TAU * 22.0 * t)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.28)
		buf[i] = lp * env * flutter * 0.90
	return _build_wav(buf, false)


func _synth_whistle(duration_sec: float, is_fulltime: bool) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = 1.0
		if is_fulltime:
			# Two short bursts + one triumphant long blast
			if t < 0.16:
				env = smoothstep(0.0, 0.015, t) * (1.0 - smoothstep(0.13, 0.16, t))
			elif t < 0.23:
				env = 0.0
			elif t < 0.39:
				env = smoothstep(0.23, 0.245, t) * (1.0 - smoothstep(0.36, 0.39, t))
			elif t < 0.46:
				env = 0.0
			else:
				env = smoothstep(0.46, 0.48, t) * (1.0 - smoothstep(duration_sec - 0.06, duration_sec, t))
		else:
			env = smoothstep(0.0, 0.02, t) * (1.0 - smoothstep(duration_sec - 0.06, duration_sec, t))

		var trill: float = 0.80 + 0.20 * sin(TAU * 38.0 * t)
		var freq: float = 2760.0 + 75.0 * sin(TAU * 38.0 * t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var sig: float = (sin(phase) * 0.78 + sin(phase * 2.0) * 0.18) * trill * env
		buf[i] = sig * 0.58
	return _build_wav(buf, false)


func _synth_crowd_ambient(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 707
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var noise: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, noise, 0.09)
		lp2 = lerpf(lp2, lp1, 0.04)
		var swell: float = 0.86 + 0.14 * sin(TAU * u)
		buf[i] = (lp1 * 0.55 + lp2 * 0.65) * swell * 0.72
	return _build_wav(buf, true)


func _synth_crowd_roar(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 808
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.22, t) * exp(-maxf(0.0, t - 0.55) * 1.35)
		var noise: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, noise, 0.20)
		lp2 = lerpf(lp2, lp1, 0.06)
		var cheer_wave: float = 0.88 + 0.12 * sin(TAU * 3.5 * t)
		buf[i] = tanh((lp1 * 0.9 + lp2 * 0.8) * cheer_wave * env * 1.4) * 0.88
	return _build_wav(buf, false)


func _synth_crowd_roar_big(duration_sec: float) -> AudioStreamWAV:
	# Phase 4: big layered goal-roar underlay — dense low rumble + 145/220 Hz chant tones + crowd claps.
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 818
	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp3: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.30, t) * exp(-maxf(0.0, t - 1.15) * 0.95)
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, raw, 0.26)
		lp2 = lerpf(lp2, lp1, 0.10)
		lp3 = lerpf(lp3, lp2, 0.05)
		var chant: float = sin(TAU * 145.0 * t) * 0.10 + sin(TAU * 220.0 * t) * 0.07
		var clap: float = 0.0
		var beat_t: float = fmod(t, 0.5)
		if beat_t < 0.02:
			clap = rng.randf_range(-0.5, 0.5) * exp(-beat_t * 240.0)
		buf[i] = tanh((lp1 * 0.7 + lp2 * 0.85 + lp3 * 0.5 + chant + clap) * env * 1.5) * 0.90
	return _build_wav(buf, false)


func _synth_crowd_ooh(duration_sec: float) -> AudioStreamWAV:
	# Phase 4: broadcast near-miss crowd gasp — band-passed noise swell + 495/900 Hz "oh" formants.
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1212
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.12, t) * exp(-maxf(0.0, t - 0.12) * 2.4)
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, raw, 0.18)
		lp2 = lerpf(lp2, lp1, 0.05)
		var band: float = lp1 - lp2
		var formant: float = sin(TAU * 495.0 * t) * 0.10 + sin(TAU * 900.0 * t) * 0.05
		var wobble: float = 0.85 + 0.15 * sin(TAU * 2.6 * t)
		buf[i] = clampf((band * 1.9 * wobble + formant * env) * env * 0.85, -1.0, 1.0)
	return _build_wav(buf, false)


func _synth_shot_riser(duration_sec: float) -> AudioStreamWAV:
	# Phase 4: subtle charge-tension riser — opening filtered noise + 300->900 Hz sine sweep.
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1313
	var lp: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = smoothstep(0.0, 0.18, t) * pow(u, 0.8)
		var cutoff: float = lerpf(0.05, 0.30, u * u)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), cutoff)
		var tone: float = sin(TAU * lerpf(300.0, 900.0, u * u) * t) * 0.10
		buf[i] = clampf((lp * 1.35 + tone) * env * 0.80, -0.85, 0.85)
	return _build_wav(buf, false)


func _synth_turf_slide() -> AudioStreamWAV:
	# Realistic 0.52s tearing grass & moist soil skid sound for slide tackles
	var n: int = int(SAMPLE_RATE * 0.52)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 909
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var env: float = smoothstep(0.0, 0.035, t) * pow(1.0 - u, 0.85)
		var raw: float = rng.randf_range(-1.0, 1.0)
		var cutoff: float = lerpf(0.42, 0.14, u)
		lp1 = lerpf(lp1, raw, cutoff)
		lp2 = lerpf(lp2, lp1, 0.09)
		var grass_rip: float = (lp1 - lp2 * 0.55) * 1.35
		var soil_rumble: float = lp2 * 0.90
		var grit: float = 0.80 + 0.20 * sin(TAU * 31.0 * t)
		buf[i] = tanh((grass_rip + soil_rumble) * grit * env * 1.35) * 0.88
	return _build_wav(buf, false)


func _synth_tackle_thud() -> AudioStreamWAV:
	# Crisp 0.14s leather-boot clean ball-interception thud
	var n: int = int(SAMPLE_RATE * 0.14)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 919
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var freq: float = lerpf(185.0, 56.0, clampf(t / 0.06, 0.0, 1.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var punch: float = sin(phase) * exp(-t * 32.0) * 0.85
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.42)
		var crack: float = lp * exp(-t * 95.0) * 0.65
		buf[i] = tanh((punch + crack) * 1.35) * 0.90
	return _build_wav(buf, false)


func _synth_skill_whoosh() -> AudioStreamWAV:
	# Agile 0.20s footwork swoosh on Stepover / Roulette
	var n: int = int(SAMPLE_RATE * 0.20)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 929
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var env: float = sin(u * PI) * pow(1.0 - u, 0.35)
		var raw: float = rng.randf_range(-1.0, 1.0)
		var cut: float = lerpf(0.16, 0.45, sin(u * PI))
		lp1 = lerpf(lp1, raw, cut)
		lp2 = lerpf(lp2, lp1, cut * 0.6)
		buf[i] = clampf((lp1 - lp2 * 0.72) * 1.9 * env, -0.88, 0.88)
	return _build_wav(buf, false)


func _synth_rain_ambient(duration_sec: float) -> AudioStreamWAV:
	# Soft looping stadium night rainfall hiss + subtle droplet patter
	var n: int = int(SAMPLE_RATE * duration_sec)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 977
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i: int in range(n):
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, raw, 0.34)
		lp2 = lerpf(lp2, lp1, 0.06)
		var rain_band: float = (lp1 - lp2 * 0.55) * 0.72
		var droplet: float = (raw * 0.38) if rng.randf() < 0.008 else 0.0
		var fade_edge: float = 1.0
		if i < 512:
			fade_edge = float(i) / 512.0
		elif i > n - 512:
			fade_edge = float(n - i) / 512.0
		buf[i] = clampf((rain_band + droplet) * fade_edge, -0.75, 0.75)
	return _build_wav(buf, true)


