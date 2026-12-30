extends Node3D
## Sprint 9B Automated 12-Second Showcase & QA Verification (NOCHE DE ESTADIO):
## 0.0s - 2.5s: Live 3v3 play with 3D Referee visible on open diagonal (no dorsal) -> hard slide foul at edge of box
##              -> 3D whistle, 3D yellow card raised overhead, and broadcast plate "TARJETA AMARILLA  •  #4 ROJO FC".
## 2.5s - 6.2s: Free Kick with 2-defender wall + white vanishing spray (y=0.012) -> curling Magnus strike over the wall
##              (clean mocap kick recorded in replay_buffer, synchronized wall jump, synced GK dive) -> GOL + clean upright celebration!
## 6.2s - 9.0s: Corner Kick from corner quadrant -> angled corner camera + drop-zone indicator -> curved cross + aerial header!
## 9.0s - 12.0s: Penalty Kick from 11m spot -> shootout scoreboard (● ● ○) + aim reticle + power meter -> upper-corner strike + GK dive turf landing!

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
var _referee: RefereeAI = null
var _set_piece_mgr: SetPieceManager = null
var _penalty_ctrl: PenaltyController = null

var _red_presser: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null

var _elapsed: float = 0.0
var _stage: int = 0
var _done: bool = false

# Telemetry & QA verification flags
var _referee_spawned: bool = false
var _referee_no_dorsal_ok: bool = false
var _card_shown: String = "none"
var _card_mesh_shown: bool = false
var _card_plate_text: String = ""
var _spray_visible_ok: bool = false
var _wall_count_seen: int = 0
var _free_kick_wall_jumped: bool = false
var _kick_clip_used: String = ""
var _replay_buffer_has_kick: bool = false
var _free_kick_goal_scored: bool = false
var _celebration_clip: String = ""
var _celebration_no_fall_ok: bool = true
var _gk_dive_ok: bool = false
var _gk_dive_clip_used: String = ""
var _gk_dive_band_used: String = ""
var _gk_landed_ok: bool = false
var _corner_executed: bool = false
var _corner_header_ok: bool = false
var _penalty_executed: bool = false
var _penalty_goal_scored: bool = false
var _shootout_board_seen: bool = false
var _penalty_gk_landed_ok: bool = false
var _error_warning_count: int = 0
var _card_foul_triggered: bool = false
var _free_kick_launched: bool = false
var _corner_cross_launched: bool = false
var _penalty_charge_started: bool = false
var _penalty_shot_launched: bool = false


func _ready() -> void:
	if _main == null:
		_error_warning_count += 1
		push_error("[QA Sprint 9B] MainController child not found.")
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
	_referee = _main.get_referee()
	_set_piece_mgr = _main.get_set_piece_manager()
	_penalty_ctrl = _main.get_penalty_controller()

	if _player == null or _ball == null or _camera == null or _match_manager == null or _referee == null or _set_piece_mgr == null or _penalty_ctrl == null:
		_error_warning_count += 1
		push_error("[QA Sprint 9B] Missing required Sprint 9B controllers.")
		if auto_quit:
			get_tree().quit(1)
		return

	# Bright, crisp NOCHE DE ESTADIO floodlights for clear referee kit, white spray, wall, and penalty readability
	if _weather_manager != null:
		_weather_manager.set_weather("CLEAR_NIGHT")

	# Start live 3v3 match immediately (skip pre-match intro; keep replay buffer actively recording at 30 Hz!)
	_match_manager.set_instant_replay_enabled(false)
	_match_manager.set_out_of_bounds_enabled(false)
	_match_manager.celebration_duration_sec = 2.6
	_main.start_match_3v3(true)

	_red_presser = _match_manager.get_red_presser()
	_red_gk = _match_manager.get_red_goalkeeper()

	_referee_spawned = is_instance_valid(_referee) and _referee.visible
	var ref_anim: PlayerAnimator = _referee.get_animator()
	_referee_no_dorsal_ok = (ref_anim != null and not ref_anim.is_dorsal_visible())

	# Connect verification telemetry signals
	_referee.card_issued.connect(_on_referee_card_issued)
	_set_piece_mgr.wall_jumped.connect(_on_wall_jumped)
	_set_piece_mgr.set_piece_executed.connect(_on_set_piece_executed)
	_set_piece_mgr.corner_header_connected.connect(_on_corner_header_connected)
	_penalty_ctrl.penalty_kick_executed.connect(_on_penalty_kick_executed)
	_main.goal_scored.connect(_on_goal_scored)
	if _red_gk != null:
		_red_gk.dive_landed.connect(_on_gk_dive_landed)

	_setup_stage0_live_play_with_referee()


func _setup_stage0_live_play_with_referee() -> void:
	_stage = 0
	if _match_hud != null:
		_match_hud.hide_event_banner()
	if _touch_hud != null:
		_touch_hud.set_hud_visible(false)

	# Stage crisp attack near the North edge of the penalty box with Referee visible in open diagonal!
	_player.reset_to_position(Vector3(2.4, 0.0, -17.2), Vector3(-0.08, 0.0, -1.0))
	_ball.reset_ball(Vector3(2.30, 0.13, -17.95))

	if _red_presser != null:
		_red_presser.global_position = Vector3(-0.5, 0.0, -21.8)
		_red_presser.velocity = Vector3.ZERO
		_red_presser.force_update_transform()
	var red_cover: FieldPlayerAI = _match_manager.get_red_cover()
	if red_cover != null:
		red_cover.global_position = Vector3(-5.8, 0.0, -27.5)
	var red_wing: FieldPlayerAI = _match_manager.get_red_wing()
	if red_wing != null:
		red_wing.global_position = Vector3(11.0, 0.0, -22.5)
	var blue_wing: FieldPlayerAI = _match_manager.get_blue_teammate()
	if blue_wing != null:
		blue_wing.global_position = Vector3(10.2, 0.0, -19.2)
	var blue_striker: FieldPlayerAI = _match_manager.get_blue_striker()
	if blue_striker != null:
		blue_striker.global_position = Vector3(-6.8, 0.0, -20.5)
	if _red_gk != null:
		_red_gk.reset_to_goal()

	# Position Referee clearly visible on open right-hand diagonal (>= 4.8m from ball!)
	_referee.reset_to_position(Vector3(7.4, 0.0, -18.8), Vector3(-0.85, 0.0, -0.52))
	_referee.resume_open_play()

	# Broadcast angle framing #10 dribbling, Red #4 closing in, AND the black/yellow Referee trotting on the diagonal!
	_camera.enter_cinematic_override(Vector3(7.8, 4.6, -10.8), Vector3(2.6, 1.0, -21.0), 46.0)
	_player.set_override_input(Vector2(-0.04, -1.0), true)


func _trigger_stage0_foul_and_yellow_card() -> void:
	_card_foul_triggered = true
	_player.clear_override_input()
	_player.set_override_input(Vector2.ZERO, false)

	var foul_spot: Vector3 = Vector3(2.2, 0.0, -22.6)
	var tackle_dir: Vector3 = Vector3(0.75, 0.0, -0.66).normalized()
	_player.global_position = foul_spot
	_player.velocity = Vector3.ZERO
	_player.force_update_transform()

	if _red_presser != null:
		_red_presser.global_position = foul_spot - tackle_dir * 0.85
		_red_presser.velocity = Vector3.ZERO
		var vis_r: Node3D = _red_presser.get_node_or_null("VisualRoot") as Node3D
		if vis_r != null:
			vis_r.rotation = Vector3(0.0, atan2(-tackle_dir.x, -tackle_dir.z), 0.0)
		if _red_presser.get_animator() != null:
			_red_presser.get_animator().trigger_slide_tackle(0.78, 1.0)
		_red_presser.force_update_transform()

	# Place Referee crisp and legible ~3.4m to the right-front facing Red #4 to raise the 3D Yellow Card overhead!
	_referee.reset_to_position(Vector3(4.9, 0.0, -21.4), Vector3(-0.92, 0.0, -0.38))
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

	# Keep FOUL_PAUSE active until Stage 1 (t = 2.50s) so the yellow card pose & plate shine clearly
	_match_manager.on_foul_called("BLUE", foul_spot, false, "yellow", "RED", 4, 5.0)
	_card_mesh_shown = _referee.was_card_mesh_shown()
	if _match_hud != null:
		_card_plate_text = _match_hud.get_last_card_plate_text()


func _enter_stage1_free_kick() -> void:
	_stage = 1
	if _match_hud != null:
		_match_hud.hide_card_plate()
	_camera.exit_cinematic_override()
	if _referee.get_animator() != null:
		_referee.get_animator().stop_referee_card()

	# Stage Free Kick at (2.2, 0, -22.8) with a 2-defender Red wall + bright white FIFA vanishing spray!
	_set_piece_mgr.start_free_kick("BLUE", Vector3(2.2, 0.0, -22.8), 2)
	_spray_visible_ok = _set_piece_mgr.is_spray_visible()
	_wall_count_seen = _set_piece_mgr.get_wall_count()
	if _match_hud != null:
		_match_hud.show_event_banner("TIRO LIBRE", "AZUL FC  •  BARRERA + SPRAY", Color(0.28, 0.78, 1.0, 1.0))


func _launch_stage1_curling_free_kick() -> void:
	_free_kick_launched = true
	if _match_hud != null:
		_match_hud.hide_event_banner()
	# Aim cleanly just outside the right shoulder of the 2-man wall with strong left Magnus bend + topspin dip into NorthGoal!
	var ball_pos: Vector3 = _ball.global_position
	var aim_target: Vector3 = Vector3(3.85, 0.0, -42.0)
	var aim_dir: Vector3 = Vector3(aim_target.x - ball_pos.x, 0.0, aim_target.z - ball_pos.z).normalized()
	_set_piece_mgr.execute_scripted_free_kick(aim_dir, 0.64, 0.36, Vector2(-0.82, 0.56))

	_kick_clip_used = _set_piece_mgr.get_last_free_kick_clip()
	if _kick_clip_used.is_empty() and _player.get_animator() != null:
		_kick_clip_used = _player.get_animator().get_last_kick_clip()
	if _instant_replay != null:
		_replay_buffer_has_kick = _instant_replay.has_kick_clip_in_buffer()


func _enter_stage2_corner_kick() -> void:
	_stage = 2
	if _player != null:
		_player.stop_celebration()
	if _touch_hud != null:
		_touch_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.hide_event_banner()
		_match_hud.show_event_banner("TIRO DE ESQUINA", "AZUL FC  •  CENTRO AL ÁREA", Color(0.28, 0.78, 1.0, 1.0))

	# Clean Corner Kick from North-Right corner quadrant with box runners & tactical drop zone
	_set_piece_mgr.start_corner_kick("BLUE", true, true)


func _launch_stage2_corner_cross() -> void:
	_corner_cross_launched = true
	if _match_hud != null:
		_match_hud.hide_event_banner()
	_set_piece_mgr.execute_corner_cross(Vector3(1.1, 0.0, -34.8), 0.78)


func _enter_stage3_penalty_duel() -> void:
	_stage = 3
	_set_piece_mgr.cancel_set_piece(true)
	if _touch_hud != null:
		_touch_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.hide_event_banner()

	# Launch Penalty Shootout with compact TV scoreboard displaying ● ● ○ · · vs ● ○ ● · · (Round 4: #10 kicks!)
	var seed_blue: Array[int] = [1, 1, -1]
	var seed_red: Array[int] = [1, -1, 1]
	_main.start_penalty_shootout(seed_blue, seed_red)
	_shootout_board_seen = (_match_hud != null and _match_hud.is_shootout_board_visible())
	if _match_hud != null:
		_match_hud.show_event_banner("PENALTI", "TANDA DE PENALES  •  #10 MARQUÉ", Color(1.0, 0.86, 0.16, 1.0))


func _physics_process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if _elapsed >= 12.0:
		_finish_and_report()
		return

	# Track ongoing telemetry across all 4 stages
	if _instant_replay != null and _instant_replay.has_kick_clip_in_buffer():
		_replay_buffer_has_kick = true

	if _red_gk != null:
		if _red_gk.get_dives_executed() > 0:
			_gk_dive_ok = true
			if _red_gk.get_animator() != null:
				_gk_dive_clip_used = _red_gk.get_animator().get_last_gk_dive_clip()
				_gk_dive_band_used = _red_gk.get_animator().get_last_gk_dive_height_band()
		if _red_gk.has_landed_from_dive():
			_gk_landed_ok = true
			if _stage == 3:
				_penalty_gk_landed_ok = true

	# Verify celebration NEVER uses fallen/fall/dive clips!
	if _player != null and _player.is_celebrating() and _player.get_animator() != null:
		var active_cel: String = _player.get_animator().get_active_clip_name()
		var last_cel: String = _player.get_animator().get_last_celebration_clip()
		if not last_cel.is_empty():
			_celebration_clip = last_cel
		if PlayerAnimator.is_forbidden_celebration_clip(active_cel) or PlayerAnimator.is_forbidden_celebration_clip(_celebration_clip):
			_celebration_no_fall_ok = false

	# =========================================================================
	# 12.0-SECOND CONTINUOUS SHOWCASE TIMELINE
	# =========================================================================

	# 0.0s - 2.5s: Live play + Referee on diagonal -> hard slide foul -> 3D Yellow Card & Broadcast Plate
	if _stage == 0:
		if _elapsed < 0.92:
			# Smooth broadcast pan keeping #10, #4, and Referee all framed on screen
			var u0: float = clampf(_elapsed / 0.92, 0.0, 1.0)
			var cam_p: Vector3 = Vector3(lerpf(7.8, 7.2, u0), lerpf(4.6, 3.8, u0), lerpf(-10.8, -14.2, u0))
			var look_p: Vector3 = Vector3(lerpf(2.8, 3.2, u0), 1.05, lerpf(-20.4, -22.2, u0))
			_camera.update_cinematic_override(cam_p, look_p, 45.0)
		elif not _card_foul_triggered:
			_trigger_stage0_foul_and_yellow_card()
		else:
			# Dramatic medium close-up showcasing Referee raising the 3D Yellow Card overhead toward Red #4!
			var u_card: float = clampf((_elapsed - 0.92) / 1.55, 0.0, 1.0)
			var ref_p: Vector3 = _referee.global_position
			var cam_c: Vector3 = ref_p + Vector3(lerpf(-1.6, -2.4, u_card), 1.62, lerpf(3.4, 2.85, u_card))
			var look_c: Vector3 = ref_p.lerp(_player.global_position, 0.25) + Vector3(0.0, 1.38, 0.0)
			_camera.update_cinematic_override(cam_c, look_c, 38.0)

		if _elapsed >= 2.50:
			_enter_stage1_free_kick()

	# 2.5s - 6.2s: Free Kick (2-man wall + white spray) -> curling Magnus goal -> clean upright celebration!
	elif _stage == 1:
		if _elapsed >= 3.30 and not _free_kick_launched:
			_launch_stage1_curling_free_kick()
		if _elapsed >= 6.20:
			_enter_stage2_corner_kick()

	# 6.2s - 9.0s: Corner Kick from quadrant -> curved inswing cross -> aerial header toward goal!
	elif _stage == 2:
		if _elapsed >= 7.10 and not _corner_cross_launched:
			_launch_stage2_corner_cross()
		if _elapsed >= 9.00:
			_enter_stage3_penalty_duel()

	# 9.0s - 12.0s: Penalty Duel from 11m spot -> shootout scoreboard (● ● ○) -> upper-corner strike + GK dive landing!
	elif _stage == 3:
		if _elapsed >= 9.45 and not _penalty_charge_started:
			_penalty_charge_started = true
			if _match_hud != null:
				_match_hud.hide_event_banner()
			_penalty_ctrl.on_touch_shoot_pressed()
		if _elapsed >= 10.00 and not _penalty_shot_launched:
			_penalty_shot_launched = true
			_penalty_ctrl.execute_scripted_penalty(2.85, 1.96, 0.84, 1.0, 0.92)


func _on_referee_card_issued(card_type: String, _team: String, _num: int, _reason: String) -> void:
	_card_shown = card_type.to_lower()


func _on_wall_jumped(_wall_count: int) -> void:
	_free_kick_wall_jumped = true


func _on_set_piece_executed(piece_type: String, _team: String, _vel: Vector3) -> void:
	if piece_type == "CORNER_KICK":
		_corner_executed = true


func _on_corner_header_connected(_attacker: FieldPlayerAI, _vel: Vector3) -> void:
	_corner_header_ok = true


func _on_penalty_kick_executed(_team: String, _target: Vector3, _vel: Vector3) -> void:
	_penalty_executed = true


func _on_goal_scored(_goal_id: String, _impact_pos: Vector3, _speed_kmh: float) -> void:
	if _stage == 1:
		_free_kick_goal_scored = true
	elif _stage == 3:
		_penalty_goal_scored = true


func _on_gk_dive_landed(_team: String, _landing_pos: Vector3, _vel: Vector3) -> void:
	_gk_landed_ok = true
	if _stage == 3:
		_penalty_gk_landed_ok = true


func _finish_and_report() -> void:
	_done = true
	if _celebration_clip.is_empty() and _player != null and _player.get_animator() != null:
		_celebration_clip = _player.get_animator().get_last_celebration_clip()
	if _kick_clip_used.is_empty() and _player != null and _player.get_animator() != null:
		_kick_clip_used = _player.get_animator().get_last_kick_clip()
	if _instant_replay != null and _instant_replay.has_kick_clip_in_buffer():
		_replay_buffer_has_kick = true

	var cel_valid: bool = (
		not _celebration_clip.is_empty()
		and not PlayerAnimator.is_forbidden_celebration_clip(_celebration_clip)
		and _celebration_no_fall_ok
	)
	var kick_valid: bool = (not _kick_clip_used.is_empty()) and _replay_buffer_has_kick
	var ref_valid: bool = _referee_spawned and _referee_no_dorsal_ok and _card_shown == "yellow" and _card_mesh_shown
	var fk_valid: bool = _free_kick_wall_jumped and _spray_visible_ok and _wall_count_seen >= 2 and _free_kick_goal_scored
	var corner_valid: bool = _corner_executed and _corner_header_ok
	var penalty_valid: bool = _penalty_executed and _shootout_board_seen and _gk_dive_ok
	var overall: bool = cel_valid and kick_valid and ref_valid and fk_valid and corner_valid and penalty_valid and _error_warning_count == 0

	print("=========================================================================")
	print("QA SPRINT 9B — MOCAP POLISH + REFEREE + FREE KICK + CORNER + PENALTY (12.0s)")
	print("=========================================================================")
	print("celebration_clip = %s (contains_fallen_or_fall=%s) -> %s" % [_celebration_clip, str(not cel_valid), "PASS" if cel_valid else "FAIL"])
	print("kick_clip_used = %s | replay_buffer_recorded = %s | clips=%s -> %s" % [
		_kick_clip_used,
		str(_replay_buffer_has_kick),
		str(_instant_replay.get_recorded_kick_clips()) if _instant_replay != null else "[]",
		"PASS" if kick_valid else "FAIL"
	])
	print("referee_spawned = %s | referee_no_dorsal = %s | card_shown = %s | card_3d_visible = %s | plate = '%s' -> %s" % [
		str(_referee_spawned),
		str(_referee_no_dorsal_ok),
		_card_shown,
		str(_card_mesh_shown),
		_card_plate_text,
		"PASS" if ref_valid else "FAIL"
	])
	print("free_kick_wall_jumped = %s (wall=%d) | spray_visible = %s | fk_goal_scored = %s -> %s" % [
		str(_free_kick_wall_jumped),
		_wall_count_seen,
		str(_spray_visible_ok),
		str(_free_kick_goal_scored),
		"PASS" if fk_valid else "FAIL"
	])
	print("gk_dive_sync = %s | gk_clip = %s (%s) | gk_landed = %s | pen_gk_landed = %s" % [
		str(_gk_dive_ok),
		_gk_dive_clip_used,
		_gk_dive_band_used,
		str(_gk_landed_ok),
		str(_penalty_gk_landed_ok)
	])
	print("corner_executed = %s | corner_header_connected = %s -> %s" % [
		str(_corner_executed),
		str(_corner_header_ok),
		"PASS" if corner_valid else "FAIL"
	])
	print("penalty_executed = %s | penalty_goal_scored = %s | shootout_board_visible = %s -> %s" % [
		str(_penalty_executed),
		str(_penalty_goal_scored),
		str(_shootout_board_seen),
		"PASS" if penalty_valid else "FAIL"
	])
	print("error_warning_count = %d" % _error_warning_count)
	print("OVERALL RESULT: %s" % ("PASS" if overall else "FAIL"))
	print("=========================================================================")

	if auto_quit:
		get_tree().quit(0 if overall else 1)
