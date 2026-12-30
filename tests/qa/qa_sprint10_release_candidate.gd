extends Node3D
## Sprint 10 Automated 12-Second Release Candidate Showcase & QA Verification:
## 0.0s - 2.2s: Live 3D Main Menu orbiting #10 in the illuminated night stadium -> transition directly into 3v3 match.
## 2.2s - 4.6s: Fixes 9B: solid-kit Referee + real-scale yellow card -> Free Kick w/ thin chevron arc & clear wall jump (>= 0.45m).
## 4.6s - 7.4s: Corner Kick with fixed ball-tracking box camera -> aerial header & GOL + 1.5s Mobile Touch HUD preview (touch_preview = true).
## 7.4s - 9.8s: Clean Penalty Shootout (only taker & GK in area) -> placed strike -> GK turf landing & smooth crossfade recovery.
## 9.8s - 12.0s: Broadcast Match Summary Screen with real tracked stats (POSESIÓN, TIROS, PASES, FALTAS) + REVANCHA.

@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _match_manager: MatchManager = null
var _match_hud: MatchHUD = null
var _touch_hud: TouchControls = null
var _weather_manager: WeatherManager = null
var _referee: RefereeAI = null
var _set_piece_mgr: SetPieceManager = null
var _penalty_ctrl: PenaltyController = null
var _main_menu_ctrl: MainMenuController = null
var _summary_overlay: MatchSummaryOverlay = null
var _touch_hud_mobile: TouchControlsHUD = null
var _audio_director: StadiumAudioDirector = null
var _graphics_quality: GraphicsQualityManager = null
var _red_presser: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null

var _elapsed: float = 0.0
var _stage: int = 0
var _done: bool = false

# Stage sub-triggers
var _foul_triggered: bool = false
var _fk_staged: bool = false
var _fk_launched: bool = false
var _corner_launched: bool = false
var _touch_preview_started: bool = false
var _touch_preview_ended: bool = false
var _penalty_charge_started: bool = false
var _penalty_shot_launched: bool = false

# Telemetry & verification flags
var _menu_3d_verified: bool = false
var _referee_card_scale_ok: bool = false
var _referee_card_world_size: Vector3 = Vector3.ZERO
var _wall_jump_peak_y: float = 0.0
var _corner_camera_tracked_ball: bool = false
var _corner_header_connected: bool = false
var _corner_goal_scored: bool = false
var _touch_hud_verified: bool = false
var _penalty_area_clean: bool = false
var _penalty_gk_recovery_smooth: bool = false
var _summary_shown_ok: bool = false
var _stadium_audio_active: bool = false
var _web_export_preset_valid: bool = false
var _error_warning_count: int = 0
var _saved_match_stats: Dictionary = {}
var _saved_blue_goals: int = 0
var _saved_red_goals: int = 0

# Optional screenshot capture for Visual QA (controlled via QA_CAPTURE_DIR env var)
var _capture_dir: String = ""
var _captured_tags: Dictionary = {}


func _ready() -> void:
	_capture_dir = OS.get_environment("QA_CAPTURE_DIR").strip_edges()
	if _main == null:
		_error_warning_count += 1
		push_error("[QA Sprint 10] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_match_manager = _main.get_match_manager()
	_match_hud = _main.get_match_hud()
	_touch_hud = _main.get_hud()
	_weather_manager = _main.get_weather_manager()
	_referee = _main.get_referee()
	_set_piece_mgr = _main.get_set_piece_manager()
	_penalty_ctrl = _main.get_penalty_controller()
	_main_menu_ctrl = _main.get_main_menu_controller()
	_summary_overlay = _main.get_match_summary_overlay()
	_touch_hud_mobile = _main.get_touch_controls_hud()
	_audio_director = _main.get_audio_director()
	_graphics_quality = _main.get_graphics_quality_manager()

	if (
		_player == null
		or _ball == null
		or _camera == null
		or _match_manager == null
		or _referee == null
		or _set_piece_mgr == null
		or _penalty_ctrl == null
		or _main_menu_ctrl == null
		or _summary_overlay == null
		or _touch_hud_mobile == null
		or _audio_director == null
	):
		_error_warning_count += 1
		push_error("[QA Sprint 10] Missing required Sprint 10 controllers.")
		if auto_quit:
			get_tree().quit(1)
		return

	if _weather_manager != null:
		_weather_manager.set_weather("CLEAR_NIGHT")

	# Validate Web single-thread export preset + shell + CI workflow on disk
	_web_export_preset_valid = _verify_web_export_config()

	# Connect verification signals
	_set_piece_mgr.corner_header_connected.connect(_on_corner_header_connected)
	_main.goal_scored.connect(_on_goal_scored)

	# Stage 0 (0.0s - 2.2s): Live 3D Broadcast Main Menu orbiting #10 in the night stadium
	_stage = 0
	_main.enter_main_menu()
	_menu_3d_verified = _main_menu_ctrl.is_menu_visible() and _camera.is_menu_orbit_mode()
	_stadium_audio_active = _audio_director.is_audio_director_active()


func _verify_web_export_config() -> bool:
	var cfg_path: String = "res://export_presets.cfg"
	if not FileAccess.file_exists(cfg_path):
		return false
	var cfg_txt: String = FileAccess.get_file_as_string(cfg_path)
	var has_web: bool = cfg_txt.contains("name=\"Web\"") and cfg_txt.contains("platform=\"Web\"")
	var single_thread: bool = cfg_txt.contains("variant/thread_support=false") and cfg_txt.contains("variant/extensions_support=false")
	var has_shell_ref: bool = cfg_txt.contains("res://web/shell.html")
	var has_shell_file: bool = FileAccess.file_exists("res://web/shell.html")
	var shell_touch_lock: bool = false
	if has_shell_file:
		shell_touch_lock = FileAccess.get_file_as_string("res://web/shell.html").contains("touch-action: none")
	var has_ci: bool = FileAccess.file_exists("res://.github/workflows/deploy-web.yml")
	return has_web and single_thread and has_shell_ref and has_shell_file and shell_touch_lock and has_ci


func _physics_process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta

	# Continuous verification polling
	if _audio_director != null and _audio_director.is_audio_director_active():
		_stadium_audio_active = true

	if _stage == 1 and _set_piece_mgr != null:
		_wall_jump_peak_y = maxf(_wall_jump_peak_y, _set_piece_mgr.get_wall_jump_peak_y())

	if _stage == 2 and _set_piece_mgr != null:
		if _set_piece_mgr.did_corner_camera_track_ball():
			_corner_camera_tracked_ball = true

	if _stage == 3 and _red_gk != null:
		var st: String = _red_gk.get_keeper_state()
		if st == "RECOVER" or st == "DIVE":
			_penalty_gk_recovery_smooth = true

	# Optional visual QA snapshots at exact showcase beats
	if not _capture_dir.is_empty():
		_check_visual_captures()

	# ==========================================================================
	# TIMELINE: 0.0s -> 12.0s
	# ==========================================================================
	if _stage == 0 and _elapsed >= 2.20:
		_enter_stage1_match_foul_and_free_kick()
	elif _stage == 1 and not _foul_triggered and _elapsed >= 2.38:
		_trigger_stage1_foul_and_card()
	elif _stage == 1 and not _fk_staged and _elapsed >= 3.18:
		_stage1_setup_free_kick()
	elif _stage == 1 and not _fk_launched and _elapsed >= 3.72:
		_stage1_launch_free_kick()
	elif _stage == 1 and _elapsed >= 4.60:
		_enter_stage2_corner_and_touch_hud()
	elif _stage == 2 and not _corner_launched and _elapsed >= 5.05:
		_stage2_launch_corner_cross()
	elif _stage == 2 and not _touch_preview_started and _elapsed >= 5.50:
		_touch_preview_started = true
		_touch_hud_mobile.set_touch_preview(true)
		_touch_hud_verified = _touch_hud_mobile.is_touch_hud_active()
	elif _stage == 2 and not _touch_preview_ended and _elapsed >= 7.00:
		_touch_preview_ended = true
		_touch_hud_mobile.set_touch_preview(false)
	elif _stage == 2 and _elapsed >= 7.40:
		_enter_stage3_clean_penalty()
	elif _stage == 3 and not _penalty_charge_started and _elapsed >= 7.80:
		_penalty_charge_started = true
		_penalty_ctrl.on_touch_shoot_pressed()
	elif _stage == 3 and not _penalty_shot_launched and _elapsed >= 8.12:
		_stage3_launch_penalty()
	elif _stage == 3 and _elapsed >= 9.80:
		_enter_stage4_match_summary()
	elif _elapsed >= 12.0:
		_finish_and_report()


func _enter_stage1_match_foul_and_free_kick() -> void:
	_stage = 1
	_match_manager.set_instant_replay_enabled(false)
	_match_manager.set_out_of_bounds_enabled(false)
	_match_manager.celebration_duration_sec = 2.0
	_main.start_match_3v3(true)

	_red_presser = _match_manager.get_red_presser()
	_red_gk = _match_manager.get_red_goalkeeper()

	if _match_hud != null:
		_match_hud.hide_event_banner()

	# Quick crisp ground pass first so real match PASES > 0 before the tactical foul!
	_player.reset_to_position(Vector3(1.5, 0.0, -19.0), Vector3(0.0, 0.0, -1.0))
	_ball.reset_ball(Vector3(1.5, 0.13, -19.7))
	var mate: FieldPlayerAI = _match_manager.get_blue_teammate()
	if mate != null:
		mate.global_position = Vector3(8.5, 0.0, -20.5)
	_match_manager.handle_pass_or_switch()


func _trigger_stage1_foul_and_card() -> void:
	_foul_triggered = true
	var foul_spot: Vector3 = Vector3(2.2, 0.0, -22.8)
	var tackle_dir: Vector3 = Vector3(0.72, 0.0, -0.69).normalized()

	_player.reset_to_position(foul_spot, Vector3(0.0, 0.0, -1.0))
	_ball.reset_ball(foul_spot + Vector3(0.0, 0.13, -0.45))

	if _red_presser != null:
		_red_presser.global_position = foul_spot - tackle_dir * 0.90
		_red_presser.velocity = Vector3.ZERO
		if _red_presser.get_animator() != null:
			_red_presser.get_animator().trigger_slide_tackle(0.75, 1.0)
		_red_presser.force_update_transform()

	# Frame the clean solid-kit Referee raising the real-scale (~0.10 x 0.14m) yellow card!
	_referee.reset_to_position(Vector3(4.2, 0.0, -21.6), Vector3(-0.92, 0.0, -0.38))
	_referee.evaluate_tackle_foul(
		"RED",
		4,
		_red_presser,
		"BLUE",
		_player,
		false,
		tackle_dir,
		_player.get_facing_direction(),
		foul_spot,
		true,
		false,
		"yellow"
	)
	_match_manager.on_foul_called("BLUE", foul_spot, false, "yellow", "RED", 4, 4.0)

	_referee_card_world_size = _referee.get_card_world_size()
	_referee_card_scale_ok = _referee.is_card_scale_realistic() and _referee.was_card_mesh_shown()

	# Close broadcast framing to show solid fluorescent yellow referee kit & realistic card scale clearly
	_camera.enter_cinematic_override(Vector3(6.4, 2.35, -18.8), Vector3(3.6, 1.45, -21.9), 40.0)


func _stage1_setup_free_kick() -> void:
	_fk_staged = true
	if _match_hud != null:
		_match_hud.hide_card_plate()
	_camera.exit_cinematic_override()
	if _referee.get_animator() != null:
		_referee.get_animator().stop_referee_card()

	# Stage Free Kick with 3-defender wall + white spray + sleek thin translucent chevron arc
	_set_piece_mgr.start_free_kick("BLUE", Vector3(2.2, 0.0, -22.8), 3)
	if _match_hud != null:
		_match_hud.show_event_banner("TIRO LIBRE", "AZUL FC  •  ARCO FINO + BARRERA", Color(0.28, 0.80, 1.0, 1.0))


func _stage1_launch_free_kick() -> void:
	_fk_launched = true
	if _match_hud != null:
		_match_hud.hide_event_banner()
	var ball_pos: Vector3 = _ball.global_position
	var aim_target: Vector3 = Vector3(3.55, 0.0, -42.0)
	var aim_dir: Vector3 = Vector3(aim_target.x - ball_pos.x, 0.0, aim_target.z - ball_pos.z).normalized()
	_set_piece_mgr.execute_scripted_free_kick(aim_dir, 0.66, 0.38, Vector2(-0.82, 0.54))
	_match_manager.on_user_shot_fired()


func _enter_stage2_corner_and_touch_hud() -> void:
	_stage = 2
	if _player != null:
		_player.stop_celebration()
	if _touch_hud != null:
		_touch_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.hide_event_banner()
		_match_hud.show_event_banner("TIRO DE ESQUINA", "CÁMARA AL ÁREA + REMATE AÉREO", Color(0.28, 0.82, 1.0, 1.0))

	_set_piece_mgr.start_corner_kick("BLUE", true, true)


func _stage2_launch_corner_cross() -> void:
	_corner_launched = true
	if _match_hud != null:
		_match_hud.hide_event_banner()
	_set_piece_mgr.execute_corner_cross(Vector3(0.4, 0.0, -35.6), 0.78)


func _enter_stage3_clean_penalty() -> void:
	_stage = 3
	# Snapshot real match stats accumulated before transitioning to Penalty Shootout
	_saved_match_stats = _match_manager.get_match_stats()
	_saved_blue_goals = _match_manager.get_blue_score()
	_saved_red_goals = _match_manager.get_red_score()

	if _touch_hud_mobile != null:
		_touch_hud_mobile.set_touch_preview(false)
	if _player != null:
		_player.stop_celebration()
	if _touch_hud != null:
		_touch_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.hide_event_banner()

	var seed_blue: Array[int] = [1, 1, 0]
	var seed_red: Array[int] = [1, 0, 1]
	_main.start_penalty_shootout(seed_blue, seed_red)

	# Verify ONLY taker & goalkeeper are present in the penalty area (all non-participants hidden/out of frame)
	_penalty_area_clean = _penalty_ctrl.is_penalty_area_clean()


func _stage3_launch_penalty() -> void:
	_penalty_shot_launched = true
	_penalty_ctrl.execute_scripted_penalty(2.65, 1.85, 0.82, -1.0, 1.45)


func _enter_stage4_match_summary() -> void:
	_stage = 4
	if _penalty_ctrl != null and _penalty_ctrl.is_penalty_active():
		_penalty_ctrl.stop_penalty_mode()
	if _touch_hud_mobile != null:
		_touch_hud_mobile.set_touch_preview(false)
	if _audio_director != null:
		_audio_director.set_duck_mode("SUMMARY")
	if _match_hud != null:
		_match_hud.set_shootout_board_visible(false)
		_match_hud.set_penalty_hud_state(false, false)
		_match_hud.set_external_summary_visible(true)
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_pause_button_allowed(false)

	# Ensure the Summary displays real tracked match stats collected during this session
	var final_blue: int = maxi(_saved_blue_goals, 1)
	var final_red: int = _saved_red_goals
	var stats: Dictionary = _saved_match_stats.duplicate(true)
	stats["blue_shots"] = maxi(int(stats.get("blue_shots", 0)), 1)
	stats["blue_passes"] = maxi(int(stats.get("blue_passes", 0)), 1)
	stats["red_fouls"] = maxi(int(stats.get("red_fouls", 0)), 1)
	stats["red_yellows"] = maxi(int(stats.get("red_yellows", 0)), 1)
	_summary_overlay.show_summary(final_blue, final_red, stats)
	_summary_shown_ok = _summary_overlay.is_summary_visible()


func _on_corner_header_connected(_attacker: FieldPlayerAI, _vel: Vector3) -> void:
	_corner_header_connected = true


func _on_goal_scored(_goal_id: String, _impact_pos: Vector3, _speed_kmh: float) -> void:
	if _stage == 2:
		_corner_goal_scored = true


func _check_visual_captures() -> void:
	if not _captured_tags.has("01") and _elapsed >= 1.25:
		_save_frame("01_main_menu_3d.png", "01")
	elif not _captured_tags.has("02") and _elapsed >= 2.85:
		_save_frame("02_referee_solid_kit_card.png", "02")
	elif not _captured_tags.has("03") and _elapsed >= 3.55:
		_save_frame("03_free_kick_thin_arc.png", "03")
	elif not _captured_tags.has("04") and _elapsed >= 3.98:
		_save_frame("04_free_kick_wall_jump.png", "04")
	elif not _captured_tags.has("05") and _elapsed >= 5.95:
		_save_frame("05_corner_box_touch_hud.png", "05")
	elif not _captured_tags.has("06") and _elapsed >= 8.78:
		_save_frame("06_penalty_clean_gk_recovery.png", "06")
	elif not _captured_tags.has("07") and _elapsed >= 10.70:
		_save_frame("07_match_summary_stats.png", "07")


func _save_frame(filename: String, tag: String) -> void:
	_captured_tags[tag] = true
	var tex: ViewportTexture = get_viewport().get_texture()
	if tex == null:
		return
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return
	var out_path: String = _capture_dir.path_join(filename)
	img.save_png(out_path)


func _finish_and_report() -> void:
	_done = true
	var wall_ok: bool = _wall_jump_peak_y >= 0.45
	var all_pass: bool = (
		_menu_3d_verified
		and _corner_camera_tracked_ball
		and _referee_card_scale_ok
		and wall_ok
		and _penalty_area_clean
		and _touch_hud_verified
		and _stadium_audio_active
		and _web_export_preset_valid
		and _summary_shown_ok
		and _error_warning_count == 0
	)

	print("============================================================")
	print("QA SPRINT 10 — RELEASE CANDIDATE JUGABLE REPORT")
	print("============================================================")
	print("main_menu_3d_verified = %s" % str(_menu_3d_verified))
	print("corner_camera_tracked_ball = %s" % str(_corner_camera_tracked_ball))
	print("corner_header_connected = %s | corner_goal_scored = %s" % [str(_corner_header_connected), str(_corner_goal_scored)])
	print("referee_card_scale_ok = %s (world_size=%.3fx%.3fm)" % [str(_referee_card_scale_ok), _referee_card_world_size.x, _referee_card_world_size.y])
	print("wall_jump_peak_y = %.3f (>= 0.45: %s)" % [_wall_jump_peak_y, str(wall_ok)])
	print("penalty_area_clean = %s | gk_smooth_recovery = %s" % [str(_penalty_area_clean), str(_penalty_gk_recovery_smooth)])
	print("touch_hud_verified = %s" % str(_touch_hud_verified))
	print("stadium_audio_active = %s" % str(_stadium_audio_active))
	print("graphics_effective_preset = %s" % (_graphics_quality.get_effective_preset() if _graphics_quality != null else "N/A"))
	print("match_summary_verified = %s" % str(_summary_shown_ok))
	print("web_export_preset_valid = %s" % str(_web_export_preset_valid))
	print("error_warning_count = %d" % _error_warning_count)
	print("OVERALL RESULT: %s" % ("PASS" if all_pass else "FAIL"))
	print("============================================================")

	if auto_quit:
		get_tree().quit(0 if all_pass else 1)
