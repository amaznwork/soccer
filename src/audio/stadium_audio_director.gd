class_name StadiumAudioDirector
extends Node
## Dynamic Stadium Broadcast Audio Director (100% procedural, zero external assets, Web/Dummy safe):
## - Live reactive stadium crowd murmur ramping energy in attacking danger zones & shot charging.
## - Broadcast audio ducking in Main Menu, Pause, Match Summary, and FC REPLAY.
## - Coordinates tension murmurs (fouls/cards/penalties), goal roars, dry passes, power shots, rain, and master volume.

var _audio_mgr: StadiumAudioManager = null
var _ball: SoccerBall = null
var _shot_ctrl: ShotController = null
var _weather_mgr: WeatherManager = null

var _master_volume_linear: float = 0.85
var _duck_mode: String = "LIVE" # LIVE | MENU | PAUSE | REPLAY | SUMMARY
var _current_duck_db: float = 0.0
var _crowd_energy: float = 0.0
var _was_charging: bool = false
var _goal_excitement_timer: float = 0.0
var _tension_timer: float = 0.0
# Phase 6 (Sprint 17): sustained broadcast crowd peak during the goal celebration close-up.
var _celebration_peak_timer: float = 0.0
var _celebration_roar_lift_db: float = 0.0
var _base_crowd_db: float = -21.0
var _base_rain_db: float = -17.5


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("stadium_audio_director")
	set_master_volume(_master_volume_linear)


func set_references(
	audio_mgr: StadiumAudioManager,
	ball: SoccerBall,
	shot_ctrl: ShotController,
	weather_mgr: WeatherManager
) -> void:
	_audio_mgr = audio_mgr
	_ball = ball
	_shot_ctrl = shot_ctrl
	_weather_mgr = weather_mgr
	if _audio_mgr != null:
		_base_crowd_db = _audio_mgr.ambient_crowd_volume_db


func set_master_volume(linear_vol: float) -> void:
	_master_volume_linear = clampf(linear_vol, 0.0, 1.0)
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		if _master_volume_linear <= 0.005:
			AudioServer.set_bus_mute(bus_idx, true)
		else:
			AudioServer.set_bus_mute(bus_idx, false)
			AudioServer.set_bus_volume_db(bus_idx, linear_to_db(_master_volume_linear))


func get_master_volume() -> float:
	return _master_volume_linear


func set_duck_mode(mode_name: String) -> void:
	var norm: String = mode_name.to_upper()
	if norm == "LIVE" or norm == "MENU" or norm == "PAUSE" or norm == "REPLAY" or norm == "SUMMARY":
		_duck_mode = norm


func get_duck_mode() -> String:
	return _duck_mode


func notify_foul_or_card(reason: String = "foul") -> void:
	_tension_timer = 2.4
	if _audio_mgr != null:
		_audio_mgr.play_tension_murmur(reason)


func notify_set_piece_tension(piece_type: String = "PENALTY") -> void:
	_tension_timer = 3.2
	if _audio_mgr != null:
		_audio_mgr.play_tension_murmur(piece_type)


func notify_goal_scored(goal_id: String) -> void:
	_goal_excitement_timer = 4.2
	_tension_timer = 0.0
	if _audio_mgr != null:
		_audio_mgr.play_goal_crowd_roar(goal_id)


## Phase 6 (Sprint 17): hold the crowd energy at its peak for the whole celebration
## window and add a +1.2 dB roar lift on top of the base goal excitement.
func notify_celebration_peak(duration_sec: float) -> void:
	_celebration_peak_timer = maxf(duration_sec, 1.0)
	_goal_excitement_timer = maxf(_goal_excitement_timer, duration_sec + 1.6)


func is_celebration_peak_active() -> bool:
	return _celebration_peak_timer > 0.0


func play_dry_pass(world_pos: Vector3, power_ratio: float = 0.34) -> void:
	if _audio_mgr != null:
		_audio_mgr.play_dry_pass(world_pos, power_ratio)


func _process(delta: float) -> void:
	if _audio_mgr == null:
		return

	# 1. Compute live crowd excitement energy (0.0 calm midfield -> 1.0 danger box / shot charge / goal euphoria!)
	var target_energy: float = 0.10
	if _duck_mode == "LIVE":
		if _ball != null and is_instance_valid(_ball):
			var bz: float = absf(_ball.global_position.z)
			# Ramps smoothly once attacker crosses into final third (|Z| in [20..38])
			var danger_t: float = smoothstep(19.0, 36.0, bz)
			target_energy = maxf(target_energy, danger_t * 0.68)
			# Phase 4: inside the actual penalty box (|Z| >= 28) the crowd holds its breath -> sharper swell.
			if bz >= 28.0:
				target_energy = maxf(target_energy, 0.82)
		if _shot_ctrl != null and _shot_ctrl.is_charging():
			target_energy = maxf(target_energy, 0.55 + _shot_ctrl.get_power_ratio() * 0.45)
		if _tension_timer > 0.0:
			_tension_timer = maxf(0.0, _tension_timer - delta)
			target_energy = maxf(target_energy, 0.46)
		if _goal_excitement_timer > 0.0:
			_goal_excitement_timer = maxf(0.0, _goal_excitement_timer - delta)
			target_energy = 1.0
		# Phase 6 (Sprint 17): the celebration close-up keeps the stadium at full roar.
		if _celebration_peak_timer > 0.0:
			_celebration_peak_timer = maxf(0.0, _celebration_peak_timer - delta)
			target_energy = 1.0
	else:
		target_energy = 0.05

	_crowd_energy = lerpf(_crowd_energy, target_energy, 1.0 - exp(-4.0 * delta))

	# Phase 6 (Sprint 17): extra roar lift (+1.2 dB) held through the celebration window.
	var target_lift_db: float = 1.2 if _celebration_peak_timer > 0.0 else 0.0
	_celebration_roar_lift_db = lerpf(_celebration_roar_lift_db, target_lift_db, 1.0 - exp(-6.0 * delta))

	# Phase 4: shot-charge tension riser — starts on charge press, stops on release/cancel (any duck mode).
	var charging_now: bool = _shot_ctrl != null and _shot_ctrl.is_charging()
	if charging_now and not _was_charging:
		_audio_mgr.play_shot_riser()
	elif not charging_now and _was_charging:
		_audio_mgr.stop_shot_riser()
	_was_charging = charging_now

	# 2. Smooth TV Broadcast audio ducking in Menu, Pause, Summary & FC REPLAY
	var target_duck_db: float = 0.0
	match _duck_mode:
		"MENU":
			target_duck_db = -9.5
		"PAUSE":
			target_duck_db = -12.0
		"SUMMARY":
			target_duck_db = -8.5
		"REPLAY":
			target_duck_db = -6.5
		_:
			target_duck_db = 0.0

	_current_duck_db = lerpf(_current_duck_db, target_duck_db, 1.0 - exp(-6.5 * delta))

	# 3. Apply smooth dynamic crowd volume + subtle pitch lift and ducked rain ambience
	var live_crowd_db: float = _base_crowd_db + lerpf(0.0, 9.2, _crowd_energy) + _current_duck_db + _celebration_roar_lift_db
	var live_crowd_pitch: float = lerpf(0.96, 1.14, _crowd_energy)
	_audio_mgr.set_crowd_ambient_mix(live_crowd_db, live_crowd_pitch)

	# Phase 4: detuned second crowd bed layer blends louder as stadium energy rises.
	_audio_mgr.set_crowd_ambient_layer2_mix(
		_base_crowd_db - 4.0 - (1.0 - _crowd_energy) * 6.0 + _current_duck_db + _celebration_roar_lift_db * 0.5
	)

	if _weather_mgr != null and _weather_mgr.is_raining():
		_audio_mgr.set_rain_volume_db(_base_rain_db + _current_duck_db * 0.75)


func get_crowd_energy() -> float:
	return _crowd_energy


func is_audio_director_active() -> bool:
	return _audio_mgr != null and _audio_mgr.is_ambience_active()
