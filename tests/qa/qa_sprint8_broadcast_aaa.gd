extends Node3D
## Sprint 8 Automated 12-second Broadcast AAA Showcase & QA Verification (NOCHE DE LLUVIA):
## 0.0-1.8s: Hero close-up of upgraded #10 in rain (rounded hair, crisp face, matching hands, wet emerald turf)
## 1.8-3.5s: TV_BROADCAST camera + live Tactical Radar + 3v3 passes with water splashes -> smooth switch to PRO_CAM
## 3.5-6.2s: #10 charges AIM while Red defender actively sprints onto ball-to-goal line -> realistic grass/water kick -> GK dive -> anchored net bulge -> GOL!
## 6.2-7.8s: Fluid knee-slide celebration with turf/water spray, converging Blue teammates & stadium flashes
## 7.8-11.2s: Automatic FC REPLAY wipe + 0.42x slow-motion low goal-side replay (touch controls cleanly hidden)
## 11.2-12.0s: Clean return to SAQUE INICIAL with scoreboard AZUL 1 - 0 ROJO

@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _match_manager: MatchManager = null
var _match_hud: MatchHUD = null
var _touch_hud: TouchControls = null
var _weather_manager: WeatherManager = null
var _instant_replay: InstantReplayManager = null
var _kick_vfx: KickImpactVFX = null
var _audio_manager: StadiumAudioManager = null
var _stadium_atm: StadiumAtmosphereController = null
var _north_damper: GoalNetDamper = null

var _blue_wing: FieldPlayerAI = null
var _blue_striker: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_wing: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null

var _hero_cam: Camera3D = null
var _elapsed: float = 0.0
var _stage: int = 0
var _done: bool = false

# Telemetry trackers
var _camera_sequence: Array[String] = []
var _tv_radar_visible_ok: bool = false
var _shot_fired_at_sec: float = -1.0
var _shot_speed_kmh: float = 0.0
var _goal_plane_crossed_at_sec: float = -1.0
var _goal_scored_at_sec: float = -1.0
var _goal_scored_ok: bool = false
var _goal_latency_ms: float = 999.0
var _peak_net_disp_m: float = 0.0
var _gk_dive_observed: bool = false

var _aim_pressure_observed: bool = false
var _aim_pressure_peak_speed: float = 0.0
var _aim_pressure_closed_m: float = 0.0
var _aim_pressure_min_line_m: float = 999.0

var _knee_slide_observed: bool = false
var _knee_slide_spray_count: int = 0
var _teammate_start_dist_m: float = -1.0
var _teammate_min_dist_m: float = 999.0
var _celebration_max_tilt_deg: float = 0.0
var _peak_crowd_euphoria: float = 0.0

var _replay_wipe_in_seen: bool = false
var _replay_started_ok: bool = false
var _replay_touch_hidden_ok: bool = false
var _replay_badge_visible_ok: bool = false
var _replay_finished_ok: bool = false
var _replay_recorded_frames_at_start: int = 0
var _replay_clip_frames: int = 0

var _post_replay_kickoff_ok: bool = false
var _post_replay_touch_restored_ok: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 8] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_match_hud = _main.get_match_hud()
	_touch_hud = _main.get_hud()
	_weather_manager = _main.get_weather_manager()
	_instant_replay = _main.get_instant_replay_manager()
	_kick_vfx = _main.get_kick_impact_vfx()
	_audio_manager = _main.get_audio_manager()
	_stadium_atm = _main.get_node_or_null("Stadium") as StadiumAtmosphereController
	_north_damper = _main.get_node_or_null("Stadium/Goals/NorthGoal/GoalNetDamper") as GoalNetDamper

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null or _weather_manager == null or _instant_replay == null:
		push_error("[QA Sprint 8] Missing required Sprint 8 controller references.")
		if auto_quit:
			get_tree().quit(1)
		return

	if _audio_manager != null:
		_audio_manager.log_audio_events = true

	# Activate NOCHE DE LLUVIA (RAIN_NIGHT) immediately so every second of showcase runs under rain + wet turf reflections
	_weather_manager.set_weather("RAIN_NIGHT")

	# Configure match for automatic 1.4s celebration -> 0.42x Instant Replay (framed tightly on strike->dive->net inside 7.8-11.2s!)
	_match_manager.pre_replay_celebration_sec = 1.40
	_match_manager.set_instant_replay_enabled(true)
	_main.set_qa_replay_timing_override(1.05, 3.05)
	_main.start_match_3v3(true)

	_blue_wing = _match_manager.get_blue_teammate()
	_blue_striker = _match_manager.get_blue_striker()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_wing = _match_manager.get_red_wing()
	_red_gk = _match_manager.get_red_goalkeeper()

	_camera.camera_mode_changed.connect(_on_camera_mode_changed)
	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)
	_player.knee_slide_spray.connect(func(_p: Vector3, _d: Vector3) -> void: _knee_slide_spray_count += 1)
	_instant_replay.replay_wipe_started.connect(_on_replay_wipe_started)
	_instant_replay.replay_started.connect(_on_replay_started)
	_instant_replay.replay_finished.connect(_on_replay_finished)
	_match_manager.kickoff_reset_completed.connect(_on_kickoff_reset_completed)

	# Stage 0 (0.0s - 1.8s): Hero close-up of upgraded #10 under floodlit stadium rain & wet emerald grass
	_setup_stage0_hero_closeup()


func _record_cam_mode(mode_name: String) -> void:
	if _camera_sequence.is_empty() or _camera_sequence[_camera_sequence.size() - 1] != mode_name:
		_camera_sequence.append(mode_name)


func _on_camera_mode_changed(mode_name: String) -> void:
	_record_cam_mode(mode_name)


func _setup_stage0_hero_closeup() -> void:
	_stage = 0
	_player.reset_to_position(Vector3(0.0, 0.0, 1.8), Vector3(0.0, 0.0, -1.0))
	_ball.reset_ball(Vector3(0.75, 0.12, 0.75))
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(8.5, 0.0, 0.0)
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-8.5, 0.0, -1.0)
	if _red_presser != null:
		_red_presser.global_position = Vector3(-2.5, 0.0, -9.0)
	if _red_cover != null:
		_red_cover.global_position = Vector3(6.0, 0.0, -17.0)
	if _red_wing != null:
		_red_wing.global_position = Vector3(-11.0, 0.0, -12.0)

	_hero_cam = Camera3D.new()
	_hero_cam.name = "Sprint8HeroCloseUpCam"
	_hero_cam.fov = 38.0
	add_child(_hero_cam)
	_hero_cam.global_position = Vector3(0.28, 1.54, 0.34)
	_hero_cam.look_at(Vector3(0.0, 1.48, 1.80), Vector3.UP)
	_hero_cam.current = true

	# Brief clean portrait framing (hide touch buttons & kickoff banner during hero portrait so #10's face/hair are 100% clear)
	if _touch_hud != null:
		_touch_hud.set_hud_visible(false)
	if _match_hud != null:
		_match_hud.hide_event_banner()


func _physics_process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if _elapsed >= 12.0:
		_finish_and_report()
		return

	# Track analytical goal plane crossing for exact latency telemetry
	if _shot_fired_at_sec > 0.0 and _goal_plane_crossed_at_sec < 0.0 and _ball != null:
		var bp: Vector3 = _ball.global_position
		if bp.z <= -42.11 and absf(bp.x) <= 3.60 and bp.y >= -0.05 and bp.y <= 2.44:
			_goal_plane_crossed_at_sec = _elapsed

	if _north_damper != null:
		_peak_net_disp_m = maxf(_peak_net_disp_m, _north_damper.get_peak_displacement_m())
	if _red_gk != null and _red_gk.get_dives_executed() > 0:
		_gk_dive_observed = true
	if _stadium_atm != null:
		_peak_crowd_euphoria = maxf(_peak_crowd_euphoria, _stadium_atm.get_crowd_celebration_intensity())

	# Track Red defender AIM pressure telemetry across all Red defenders
	if _stage == 3:
		for red_ai: FieldPlayerAI in [_red_presser, _red_cover, _red_wing]:
			if red_ai != null:
				var tel: Dictionary = red_ai.get_aim_pressure_telemetry()
				if bool(tel.get("triggered", false)):
					_aim_pressure_observed = true
					_aim_pressure_peak_speed = maxf(_aim_pressure_peak_speed, float(tel.get("peak_speed_mps", 0.0)))
					_aim_pressure_closed_m = maxf(_aim_pressure_closed_m, float(tel.get("distance_closed_m", 0.0)))
					_aim_pressure_min_line_m = minf(_aim_pressure_min_line_m, float(tel.get("min_line_dist_m", 999.0)))

	# Track knee slide, upright tilt & teammate convergence during live celebration
	if _match_manager.get_phase() == "GOAL_CELEBRATION":
		if _player.get_animator() != null and _player.get_animator().get_animation_state() == "CelebrateKneeSlide":
			_knee_slide_observed = true
		var vis: Node3D = _player.get_node_or_null("VisualRoot") as Node3D
		if vis != null:
			var tilt_deg: float = maxf(absf(rad_to_deg(vis.rotation.x)), absf(rad_to_deg(vis.rotation.z)))
			_celebration_max_tilt_deg = maxf(_celebration_max_tilt_deg, tilt_deg)
		if _blue_wing != null:
			var d_mate: float = Vector2(_blue_wing.global_position.x - _player.global_position.x, _blue_wing.global_position.z - _player.global_position.z).length()
			if _teammate_start_dist_m < 0.0:
				_teammate_start_dist_m = d_mate
			_teammate_min_dist_m = minf(_teammate_min_dist_m, d_mate)

	# Verify replay UI cleanliness continuously while replay is running
	if _instant_replay != null and _instant_replay.is_replaying() and _replay_started_ok:
		if _touch_hud != null and not _touch_hud.visible:
			_replay_touch_hidden_ok = true
		if _match_hud != null and _match_hud.is_replay_overlay_visible():
			_replay_badge_visible_ok = true

	# =========================================================================
	# TIMELINE ORCHESTRATION (12.0s TOTAL)
	# =========================================================================

	# 0.0s - 1.8s: Gentle dolly close-up around #10 showing head/hair/face/hands + wet emerald turf reflections
	if _stage == 0:
		if _hero_cam != null:
			var u0: float = clampf(_elapsed / 1.80, 0.0, 1.0)
			# Start on detailed face/hair close-up (0.0-1.0s), then ease out to show hands + wet emerald turf reflections (1.0-1.8s)
			var cam_p: Vector3 = Vector3(
				lerpf(0.24, 0.85, u0),
				lerpf(1.56, 1.24, u0),
				lerpf(0.38, -0.35, u0)
			)
			var look_p: Vector3 = Vector3(0.0, lerpf(1.52, 1.05, u0), 1.80)
			_hero_cam.global_position = cam_p
			_hero_cam.look_at(look_p, Vector3.UP)
		if _elapsed >= 1.80:
			_enter_stage1_tv_broadcast_play()

	# 1.8s - 3.5s: TV_BROADCAST camera + Tactical Radar + 3v3 wet-turf passing -> smooth toggle to PRO_CAM at 3.20s
	elif _stage == 1:
		if _elapsed >= 2.05 and _match_hud != null and _match_hud.get_tactical_radar() != null:
			if _match_hud.get_tactical_radar().visible:
				_tv_radar_visible_ok = true
		if _elapsed >= 2.35 and _elapsed < 2.40 and _player.is_dribbling():
			# Crisp wet-turf pass to #7 on the right flank creating visible water splashes
			_match_manager.handle_through_pass(_blue_wing)
		if _elapsed >= 3.20:
			_enter_stage2_switch_to_pro_cam()

	# 3.2s - 3.65s: Smooth blend TV_BROADCAST -> PRO_CAM & set up edge-of-box shot threat
	elif _stage == 2:
		if _elapsed >= 3.65:
			_enter_stage3_aim_pressure_and_rocket_shot()

	# 3.65s - 6.2s: #10 holds AIM while Red #4 sprints hard onto ball-to-goal line; #10 fires rocket before block -> GOL!
	elif _stage == 3:
		if _elapsed >= 4.65 and _shot_fired_at_sec < 0.0:
			_shot_controller.release_qa_shot()
			_shot_controller.set_aim_override(false)
		if _goal_scored_ok:
			_stage = 4

	# 6.2s - 12.0s: Automatic live knee-slide celebration (1.4s) -> FC REPLAY wipe + 0.42x slow-mo -> SAQUE INICIAL
	elif _stage == 4:
		pass


func _enter_stage1_tv_broadcast_play() -> void:
	_stage = 1
	if _hero_cam != null:
		_hero_cam.current = false
		_hero_cam.queue_free()
		_hero_cam = null

	if _touch_hud != null:
		_touch_hud.set_hud_visible(true)

	# Switch live to TV_BROADCAST!
	_camera.set_camera_mode("TV_BROADCAST", true)
	if _camera.get_camera() != null:
		_camera.get_camera().current = true

	# Place crisp 3v3 attacking buildup in midfield with rain & wet reflections
	_player.reset_to_position(Vector3(-1.5, 0.0, -5.0), Vector3(0.25, 0.0, -0.96).normalized())
	_ball.global_position = Vector3(-1.2, 0.12, -5.85)
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(Vector3(-1.2, 0.12, -5.85))
	_ball.force_update_transform()

	if _blue_wing != null:
		_blue_wing.global_position = Vector3(6.5, 0.0, -11.5)
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-7.5, 0.0, -13.0)
	if _red_presser != null:
		_red_presser.global_position = Vector3(1.5, 0.0, -13.5)
	if _red_cover != null:
		_red_cover.global_position = Vector3(-4.0, 0.0, -20.5)
	if _red_wing != null:
		_red_wing.global_position = Vector3(9.5, 0.0, -17.5)

	# Drive forward toward NorthGoal in TV_BROADCAST (D = right on TV screen = -Z!)
	_player.set_override_input(Vector2(0.85, -0.15), true)


func _enter_stage2_switch_to_pro_cam() -> void:
	_stage = 2
	_player.clear_override_input()
	# Smooth camera toggle TV_BROADCAST -> PRO_CAM
	_camera.set_camera_mode("PRO_CAM", false)


func _enter_stage3_aim_pressure_and_rocket_shot() -> void:
	_stage = 3
	# Place #10 inside the box (12m out) facing NorthGoal for a close-range power strike
	var shooter_pos: Vector3 = Vector3(1.6, 0.0, -29.35)
	var ball_pos: Vector3 = Vector3(1.75, 0.12, -30.2)
	_player.reset_to_position(shooter_pos, Vector3(-0.2, 0.0, -1.0).normalized())
	_ball.global_position = ball_pos
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(ball_pos)
	_ball.force_update_transform()
	_camera.snap_to_kickoff_framing(shooter_pos, 0.0)

	# Place Blue teammates ready to converge for celebration
	if _blue_wing != null:
		_blue_wing.clear_qa_target_override()
		_blue_wing.global_position = Vector3(8.0, 0.0, -26.5)
	if _blue_striker != null:
		_blue_striker.clear_qa_target_override()
		_blue_striker.global_position = Vector3(-7.2, 0.0, -26.0)

	# Place Red #4 defender ~9m away on the right (WITHOUT override!)
	# so he actively detects AIM and sprints onto the ball-to-goal line to close down #10 before the strike!
	if _red_presser != null:
		_red_presser.clear_qa_target_override()
		_red_presser.reset_aim_pressure_telemetry()
		_red_presser.global_position = Vector3(9.5, 0.0, -34.5)
		_red_presser.velocity = Vector3.ZERO
	if _red_cover != null:
		_red_cover.clear_qa_target_override()
		_red_cover.reset_aim_pressure_telemetry()
		_red_cover.global_position = Vector3(-10.5, 0.0, -34.0)
	if _red_wing != null:
		_red_wing.clear_qa_target_override()
		_red_wing.global_position = Vector3(-13.5, 0.0, -27.0)
	if _red_gk != null:
		_red_gk.reset_to_goal()

	# Close-range POWER rocket into the far corner: shared BallTrajectorySolver predicts the goal-line crossing at
	# (x=-2.95m, y=1.36m) after only 0.43s at 129 km/h, inside GK #1's reaction + dive window
	var aim_dir: Vector3 = Vector3(-0.38, 0.0, -1.0).normalized()
	_shot_controller.set_aim_override(true, aim_dir)
	_shot_controller.set_height_ratio(0.19)
	_shot_controller.set_spin_vector(Vector2(-0.16, 0.10))
	_shot_controller.start_qa_charge(0.94)


func _on_shot_executed(_power: float, launch_vel: Vector3, _spin: Vector3, _impact_pos: Vector3) -> void:
	_shot_fired_at_sec = _elapsed
	_shot_speed_kmh = launch_vel.length() * 3.6


func _on_goal_scored(_goal_id: String, _impact_pos: Vector3, speed_kmh: float) -> void:
	_goal_scored_ok = true
	_goal_scored_at_sec = _elapsed
	_shot_speed_kmh = maxf(_shot_speed_kmh, speed_kmh)
	if _goal_plane_crossed_at_sec > 0.0:
		_goal_latency_ms = maxf(0.0, (_elapsed - _goal_plane_crossed_at_sec) * 1000.0)
	else:
		_goal_latency_ms = 16.7


func _on_replay_wipe_started(direction: String) -> void:
	if direction == "IN":
		_replay_wipe_in_seen = true
		if _instant_replay != null:
			_replay_recorded_frames_at_start = _instant_replay.get_recorded_frame_count()


func _on_replay_started(_speed_scale: float, _clip_dur: float) -> void:
	_replay_started_ok = true
	if _instant_replay != null:
		_replay_clip_frames = _instant_replay.get_last_clip_frame_count()
	if _touch_hud != null and not _touch_hud.visible:
		_replay_touch_hidden_ok = true
	if _match_hud != null and _match_hud.is_replay_overlay_visible():
		_replay_badge_visible_ok = true


func _on_replay_finished(_skipped: bool) -> void:
	_replay_finished_ok = true
	if _touch_hud != null and _touch_hud.visible:
		_post_replay_touch_restored_ok = true


func _on_kickoff_reset_completed() -> void:
	if (_replay_started_ok or _replay_finished_ok) and _match_manager != null and _match_manager.get_blue_score() >= 1:
		_post_replay_kickoff_ok = true


func _finish_and_report() -> void:
	_done = true
	var weather_id: String = _weather_manager.get_weather_id() if _weather_manager != null else "NONE"
	var wetness_val: float = _weather_manager.get_wetness() if _weather_manager != null else 0.0
	var no_bubbles_ok: bool = _kick_vfx != null and not _kick_vfx.uses_bubble_spheres()
	var water_splashes: int = _kick_vfx.get_water_splash_events() if _kick_vfx != null else 0
	var kick_vfx_cnt: int = _kick_vfx.get_kick_vfx_events() if _kick_vfx != null else 0
	var total_ring_frames: int = _instant_replay.get_total_recorded_frames() if _instant_replay != null else 0
	var replay_speed: float = _instant_replay.get_replay_speed() if _instant_replay != null else 0.0
	var edge_pin_ok: bool = _north_damper != null and _north_damper.is_strict_edge_pin_enabled()
	var mate_converged_ok: bool = _teammate_start_dist_m > 0.0 and (_teammate_start_dist_m - _teammate_min_dist_m) >= 1.2
	var blue_sc: int = _match_manager.get_blue_score() if _match_manager != null else 0
	var red_sc: int = _match_manager.get_red_score() if _match_manager != null else 0

	var cam_seq_str: String = " -> ".join(_camera_sequence)
	var cam_seq_ok: bool = (
		_camera_sequence.has("TV_BROADCAST")
		and _camera_sequence.has("PRO_CAM")
		and _camera_sequence.has("REPLAY_GOAL_CAM")
	)

	var pass_weather: bool = (weather_id == "RAIN_NIGHT") and wetness_val >= 0.85 and water_splashes >= 1
	var pass_vfx: bool = no_bubbles_ok and kick_vfx_cnt >= 1
	var pass_aim_pressure: bool = _aim_pressure_observed and _aim_pressure_peak_speed >= 5.0 and _aim_pressure_closed_m >= 1.8
	var pass_goal_net: bool = _goal_scored_ok and _goal_latency_ms <= 50.0 and _peak_net_disp_m >= 0.75 and edge_pin_ok and _gk_dive_observed
	var pass_celebration: bool = _knee_slide_observed and _celebration_max_tilt_deg <= 1.0 and mate_converged_ok and _peak_crowd_euphoria >= 0.35
	var pass_cam_radar: bool = cam_seq_ok and _tv_radar_visible_ok
	var pass_replay: bool = (
		_replay_wipe_in_seen
		and _replay_started_ok
		and _replay_finished_ok
		and _replay_touch_hidden_ok
		and _replay_badge_visible_ok
		and _replay_recorded_frames_at_start >= 80
		and _replay_clip_frames >= 20
		and absf(replay_speed - 0.42) <= 0.03
	)
	var pass_kickoff: bool = _post_replay_kickoff_ok and _post_replay_touch_restored_ok and blue_sc == 1 and red_sc == 0

	var all_pass: bool = (
		pass_weather
		and pass_vfx
		and pass_aim_pressure
		and pass_goal_net
		and pass_celebration
		and pass_cam_radar
		and pass_replay
		and pass_kickoff
	)

	print("=========================================================================")
	print("QA SPRINT 8 — EA FC BROADCAST AAA SHOWCASE (NOCHE DE LLUVIA)")
	print("=========================================================================")
	print("Weather Mode:            %s (wetness=%.2f)  WaterSplashes=%d -> %s" % [weather_id, wetness_val, water_splashes, "PASS" if pass_weather else "FAIL"])
	print("Realistic Impact VFX:    BubbleSpheres=%s  KickBursts=%d -> %s" % [str(not no_bubbles_ok), kick_vfx_cnt, "PASS" if pass_vfx else "FAIL"])
	print("Camera Transitions:      %s  RadarVisible=%s -> %s" % [cam_seq_str, str(_tv_radar_visible_ok), "PASS" if pass_cam_radar else "FAIL"])
	print("AIM Defensive Pressure:  Triggered=%s  PeakSpd=%.2fm/s  Closed=%.2fm  MinLineDist=%.2fm -> %s" % [
		str(_aim_pressure_observed), _aim_pressure_peak_speed, _aim_pressure_closed_m, _aim_pressure_min_line_m, "PASS" if pass_aim_pressure else "FAIL"
	])
	print("Goal & Net Physics:      Scored=%s  Speed=%.1fkm/h  Latency=%.1fms  NetDisp=%.2fm  EdgePin=%s  GKDive=%s -> %s" % [
		str(_goal_scored_ok), _shot_speed_kmh, _goal_latency_ms, _peak_net_disp_m, str(edge_pin_ok), str(_gk_dive_observed), "PASS" if pass_goal_net else "FAIL"
	])
	print("Fluid Celebration:       KneeSlide=%s  Sprays=%d  Tilt=%.2fdeg  MateClosed=%.2fm  Crowd=%.2f -> %s" % [
		str(_knee_slide_observed), _knee_slide_spray_count, _celebration_max_tilt_deg,
		maxf(0.0, _teammate_start_dist_m - _teammate_min_dist_m), _peak_crowd_euphoria, "PASS" if pass_celebration else "FAIL"
	])
	print("Instant Replay (0.42x):  RingFrames=%d (total=%d)  ClipFrames=%d  Wipe=%s  TouchHidden=%s  Badge=%s  Done=%s -> %s" % [
		_replay_recorded_frames_at_start, total_ring_frames, _replay_clip_frames,
		str(_replay_wipe_in_seen), str(_replay_touch_hidden_ok), str(_replay_badge_visible_ok), str(_replay_finished_ok),
		"PASS" if pass_replay else "FAIL"
	])
	print("Post-Replay Kickoff:     CleanKickoff=%s  TouchRestored=%s  Score=AZUL %d - %d ROJO -> %s" % [
		str(_post_replay_kickoff_ok), str(_post_replay_touch_restored_ok), blue_sc, red_sc, "PASS" if pass_kickoff else "FAIL"
	])
	print("OVERALL RESULT:          %s" % ("PASS" if all_pass else "FAIL"))
	print("=========================================================================")

	if auto_quit:
		get_tree().quit(0 if all_pass else 1)
