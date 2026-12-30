class_name PenaltyController
extends Node3D
## Penalty Kick & 5-Round Alternating Penalty Shootout controller ("TANDA DE PENALES"):
## exact painted penalty spot staging (Z = +-32.5m), tense behind-taker camera, clean 3D goal reticle + power/precision gauge,
## goalkeeper swaying stance & height-matched mocap dive with gravity turf landing, and compact shootout scoreboard telemetry.

signal penalty_started(is_shootout: bool, kicking_team: String, player_is_keeper: bool)
signal penalty_aim_updated(reticle_norm: Vector2, power_ratio: float, is_charging: bool)
signal penalty_kick_executed(kicking_team: String, target_point: Vector3, launch_vel: Vector3)
signal penalty_resolved(kicking_team: String, scored: bool, outcome_label: String)
signal shootout_score_updated(blue_results: Array[int], red_results: Array[int], round_num: int, turn_hint: String)
signal shootout_finished(blue_goals: int, red_goals: int, blue_results: Array[int], red_results: Array[int])

const PITCH_HALF_L: float = 42.0
const PENALTY_SPOT_OFFSET_FROM_GOAL: float = 9.5 # Exact match to pitch_grass.gdshader (hl - 9.5 = 32.5m)
const GOAL_MAX_AIM_X: float = 3.25
const GOAL_MIN_AIM_Y: float = 0.28
const GOAL_MAX_AIM_Y: float = 2.22

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _ai_players: Array[FieldPlayerAI] = []
var _red_gk: GoalkeeperAI = null
var _blue_gk: GoalkeeperAI = null
var _referee: RefereeAI = null
var _audio_manager: StadiumAudioManager = null
var _instant_replay: InstantReplayManager = null

# Active duel state
var _active: bool = false
var _is_shootout: bool = false
var _is_north_goal: bool = true
var _kicking_team: String = "BLUE"
var _player_is_keeper: bool = false
var _phase: String = "IDLE" # IDLE | AIMING | RUNUP | IN_FLIGHT | RESOLVE_PAUSE
var _spot_pos: Vector3 = Vector3(0.0, 0.13, -32.5)
var _goal_z: float = -PITCH_HALF_L

# Aim reticle (3D world target on goal plane) & power/precision charge
var _reticle_root: Node3D = null
var _reticle_mat: StandardMaterial3D = null
var _reticle_pos_goal: Vector2 = Vector2(2.35, 1.72) # (x in [-3.25..3.25], y in [0.28..2.22])
var _charging: bool = false
var _power_ratio: float = 0.0
var _power_dir: float = 1.0
var _runup_timer: float = 0.0
var _runup_duration: float = 0.28
var _flight_timer: float = 0.0
var _resolve_timer: float = 0.0
var _kick_resolved_scored: bool = false
var _kick_resolved_saved: bool = false
var _pending_target_3d: Vector3 = Vector3.ZERO
var _pending_power: float = 0.78
var _pending_gk_side: float = 0.0
var _pending_gk_height: float = 1.25
var _gk_dived_this_kick: bool = false
var _gk_dive_delay_timer: float = 0.0

# Player-as-GK shootout turn state
var _player_gk_choice_side: float = 0.0 # -1 left, 0 center, +1 right
var _player_gk_choice_made: bool = false
var _ai_taker: FieldPlayerAI = null
var _ai_shoot_delay: float = 1.65

# 5-round alternating shootout state (1=GOAL, -1=MISS/SAVE, 0=PENDING)
var _blue_results: Array[int] = []
var _red_results: Array[int] = []
var _shootout_round: int = 1
var _turn_is_blue: bool = true

# Telemetry flags for QA verification
var _penalty_executed_ever: bool = false
var _last_penalty_kick_clip: String = ""


func _ready() -> void:
	add_to_group("penalty_controller")
	top_level = true
	global_transform = Transform3D.IDENTITY
	_build_3d_reticle()


func set_references(
	player: PlayerController,
	ball: SoccerBall,
	camera: FollowCamera,
	shot_ctrl: ShotController,
	ai_players: Array[FieldPlayerAI],
	red_gk: GoalkeeperAI,
	blue_gk: GoalkeeperAI,
	referee: RefereeAI,
	audio_mgr: StadiumAudioManager,
	instant_replay: InstantReplayManager
) -> void:
	_player = player
	_ball = ball
	_camera = camera
	_shot_controller = shot_ctrl
	_ai_players = ai_players
	_red_gk = red_gk
	_blue_gk = blue_gk
	_referee = referee
	_audio_manager = audio_mgr
	_instant_replay = instant_replay

	if _red_gk != null and not _red_gk.shot_saved.is_connected(_on_keeper_saved):
		_red_gk.shot_saved.connect(_on_keeper_saved)
	if _blue_gk != null and not _blue_gk.shot_saved.is_connected(_on_keeper_saved):
		_blue_gk.shot_saved.connect(_on_keeper_saved)


func _build_3d_reticle() -> void:
	if _reticle_root != null:
		return
	_reticle_root = Node3D.new()
	_reticle_root.name = "PenaltyAimReticle3D"
	_reticle_root.visible = false
	add_child(_reticle_root)

	_reticle_mat = StandardMaterial3D.new()
	_reticle_mat.albedo_color = Color(0.24, 0.98, 0.62, 0.92)
	_reticle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle_mat.emission_enabled = true
	_reticle_mat.emission = Color(0.20, 0.96, 0.58)
	_reticle_mat.emission_energy_multiplier = 2.4
	_reticle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Clean circular aim ring facing +Z (flat in XY plane on goal line)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 28
	var r_in: float = 0.25
	var r_out: float = 0.34
	for i: int in range(segs):
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var p0i: Vector3 = Vector3(cos(a0) * r_in, sin(a0) * r_in, 0.0)
		var p0o: Vector3 = Vector3(cos(a0) * r_out, sin(a0) * r_out, 0.0)
		var p1i: Vector3 = Vector3(cos(a1) * r_in, sin(a1) * r_in, 0.0)
		var p1o: Vector3 = Vector3(cos(a1) * r_out, sin(a1) * r_out, 0.0)
		st.set_normal(Vector3(0.0, 0.0, 1.0))
		st.add_vertex(p0i)
		st.add_vertex(p0o)
		st.add_vertex(p1o)
		st.add_vertex(p0i)
		st.add_vertex(p1o)
		st.add_vertex(p1i)
	st.generate_normals()

	var ring_mi: MeshInstance3D = MeshInstance3D.new()
	ring_mi.mesh = st.commit()
	ring_mi.material_override = _reticle_mat
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reticle_root.add_child(ring_mi)

	# Crisp center dot
	var dot_sphere: SphereMesh = SphereMesh.new()
	dot_sphere.radius = 0.065
	dot_sphere.height = 0.13
	var dot_mi: MeshInstance3D = MeshInstance3D.new()
	dot_mi.mesh = dot_sphere
	dot_mi.material_override = _reticle_mat
	dot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reticle_root.add_child(dot_mi)


# ==============================================================================
# PUBLIC ENTRY POINTS: IN-MATCH PENALTY & 5-ROUND PENALTY SHOOTOUT
# ==============================================================================

func start_match_penalty(kicking_team: String, is_north_goal: bool = true) -> void:
	_is_shootout = false
	_is_north_goal = is_north_goal
	_setup_penalty_duel(kicking_team, kicking_team != "BLUE")


func start_shootout_mode(seed_blue_results: Array[int] = [], seed_red_results: Array[int] = []) -> void:
	_is_shootout = true
	_is_north_goal = true
	_blue_results = seed_blue_results.duplicate()
	_red_results = seed_red_results.duplicate()
	_shootout_round = maxi(_blue_results.size(), _red_results.size()) + 1
	_turn_is_blue = (_blue_results.size() <= _red_results.size())
	_emit_shootout_scoreboard()
	_setup_penalty_duel("BLUE" if _turn_is_blue else "RED", not _turn_is_blue)


func _setup_penalty_duel(kicking_team: String, player_is_keeper: bool) -> void:
	if _ball == null:
		return
	_active = true
	_kicking_team = kicking_team
	_player_is_keeper = player_is_keeper
	_phase = "AIMING"
	_charging = false
	_power_ratio = 0.0
	_power_dir = 1.0
	_kick_resolved_scored = false
	_kick_resolved_saved = false
	_gk_dived_this_kick = false
	_gk_dive_delay_timer = 0.0
	_player_gk_choice_made = false
	_player_gk_choice_side = 0.0
	_ai_shoot_delay = 1.85

	var end_sign: float = -1.0 if _is_north_goal else 1.0
	_goal_z = end_sign * PITCH_HALF_L
	var ball_r: float = _ball.get_radius()
	var spot_z: float = end_sign * (PITCH_HALF_L - PENALTY_SPOT_OFFSET_FROM_GOAL) # -32.5 or +32.5
	_spot_pos = Vector3(0.0, ball_r + 0.015, spot_z)

	_ball.global_position = _spot_pos
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(_spot_pos)
	_ball.force_update_transform()

	for trig: Node in get_tree().get_nodes_in_group("goal_trigger"):
		if trig is GoalNetDamper:
			(trig as GoalNetDamper).reset_goal_state()

	if _shot_controller != null:
		_shot_controller.cancel_charge()

	var face_goal: Vector3 = Vector3(0.0, 0.0, end_sign)
	var taker_pos: Vector3 = Vector3(-0.35, 0.0, spot_z - end_sign * 3.15)

	# Keep all non-participating outfielders clearly outside the penalty arc (and hidden during Penalty Shootout!)
	var arc_z: float = spot_z - end_sign * 9.5
	var blue_lanes: Array[float] = [-9.2, -6.2, -3.2]
	var red_lanes: Array[float] = [3.2, 6.2, 9.2]
	var blue_idx: int = 0
	var red_idx: int = 0
	_ai_taker = null

	for ai: FieldPlayerAI in _ai_players:
		if not is_instance_valid(ai) or not ai.is_active():
			continue
		ai.clear_set_piece_role()
		ai.set_match_frozen(true)
		if kicking_team == "RED" and ai.team_id == "RED" and _ai_taker == null:
			_ai_taker = ai
			red_idx += 1
			ai.visible = true
			ai.global_position = taker_pos
			ai.velocity = Vector3.ZERO
			var vis_t: Node3D = ai.get_node_or_null("VisualRoot") as Node3D
			if vis_t != null:
				vis_t.rotation = Vector3(0.0, atan2(-face_goal.x, -face_goal.z), 0.0)
			if ai.get_animator() != null:
				ai.get_animator().force_idle_instant()
			ai.force_update_transform()
		else:
			var lane_x: float = 0.0
			if ai.team_id == "BLUE":
				lane_x = blue_lanes[mini(blue_idx, blue_lanes.size() - 1)]
				blue_idx += 1
			else:
				lane_x = red_lanes[mini(red_idx, red_lanes.size() - 1)]
				red_idx += 1
			# In TANDA DE PENALES, hide & park bystanders cleanly out of frame so ONLY taker & GK occupy the area!
			ai.visible = not _is_shootout
			ai.global_position = Vector3(lane_x, 0.0, 0.0 if _is_shootout else arc_z)
			ai.velocity = Vector3.ZERO
			var vis_w: Node3D = ai.get_node_or_null("VisualRoot") as Node3D
			if vis_w != null:
				vis_w.rotation = Vector3(0.0, atan2(-face_goal.x, -face_goal.z), 0.0)
			if ai.get_animator() != null:
				ai.get_animator().force_idle_instant()
			ai.force_update_transform()

	# Position User Player (#10) as taker or cleanly hidden/out of frame during Red's shootout turn
	if _player != null:
		_player.set_controls_locked(true)
		_player.set_selection_ring_visible(not player_is_keeper)
		if kicking_team == "BLUE":
			_player.visible = true
			_player.reset_to_position(taker_pos, face_goal)
		else:
			_player.visible = not _is_shootout
			_player.reset_to_position(Vector3(-3.2, 0.0, 0.0 if _is_shootout else arc_z), face_goal)

	# Active goalkeeper stands squarely on the goal line swaying in goalkeeper_idle_2
	var active_gk: GoalkeeperAI = _get_active_keeper()
	var inactive_gk: GoalkeeperAI = _blue_gk if active_gk == _red_gk else _red_gk
	if active_gk != null:
		active_gk.set_active(true)
		active_gk.goal_line_z = _goal_z
		active_gk.defend_dir_z = -end_sign
		active_gk.set_penalty_mode(true, true)
	if inactive_gk != null:
		inactive_gk.set_active(false)

	# Position referee on edge of penalty box monitoring the goal line & spot
	if _referee != null and is_instance_valid(_referee):
		_referee.set_active(true)
		var ref_pen_pos: Vector3 = Vector3(6.8, 0.0, spot_z - end_sign * 1.6)
		_referee.reset_to_position(ref_pen_pos, _spot_pos - ref_pen_pos)
		_referee.set_set_piece_watch(ref_pen_pos, _spot_pos)

	# Set aiming reticle cleanly on the goal plane
	_reticle_pos_goal = Vector2(2.25, 1.65)
	_update_reticle_visual()
	if _reticle_root != null:
		_reticle_root.visible = not player_is_keeper

	_update_penalty_camera()

	if _audio_manager != null:
		_audio_manager.play_referee_whistle("penalty", _referee.global_position if _referee != null else Vector3.INF)

	penalty_started.emit(_is_shootout, kicking_team, player_is_keeper)
	penalty_aim_updated.emit(_get_reticle_normalized(), 0.0, false)


func _get_active_keeper() -> GoalkeeperAI:
	if _kicking_team == "BLUE":
		return _red_gk
	return _blue_gk


func _update_penalty_camera() -> void:
	if _camera == null:
		return
	var end_sign: float = -1.0 if _is_north_goal else 1.0
	if _player_is_keeper:
		# Dramatic unobstructed goal-line goalkeeper broadcast view inside the goal mouth (in front of -44.2 back net, below 2.44 crossbar)!
		var cam_p: Vector3 = Vector3(0.0, 1.88, _goal_z + end_sign * 1.35)
		var look_p: Vector3 = Vector3(0.0, 1.05, _spot_pos.z)
		if not _camera.is_cinematic_override_active():
			_camera.enter_cinematic_override(cam_p, look_p, 54.0)
		else:
			_camera.update_cinematic_override(cam_p, look_p, 54.0)
	else:
		# Tense low behind-the-taker penalty framing showcasing #10, the ball on the white spot, and the swaying keeper!
		var cam_p: Vector3 = Vector3(0.42, 1.54, _spot_pos.z - end_sign * 6.05)
		var look_p: Vector3 = Vector3(_reticle_pos_goal.x * 0.16, 1.24, _goal_z)
		if not _camera.is_cinematic_override_active():
			_camera.enter_cinematic_override(cam_p, look_p, 38.0)
		else:
			_camera.update_cinematic_override(cam_p, look_p, 38.0)


func _update_reticle_visual() -> void:
	if _reticle_root == null:
		return
	var end_sign: float = -1.0 if _is_north_goal else 1.0
	_reticle_root.global_position = Vector3(_reticle_pos_goal.x, _reticle_pos_goal.y, _goal_z - end_sign * 0.12)
	if _reticle_mat != null:
		# Green precision zone (0.55..0.85), gold normal, hot red overcharge (>0.90)
		var col: Color = Color(0.24, 0.98, 0.62, 0.92)
		if _charging:
			if _power_ratio > 0.90:
				col = Color(1.0, 0.24, 0.20, 0.96)
			elif _power_ratio >= 0.52:
				col = Color(0.20, 1.0, 0.52, 0.96)
			else:
				col = Color(1.0, 0.84, 0.20, 0.92)
		_reticle_mat.albedo_color = col
		_reticle_mat.emission = col
		var s: float = lerpf(1.0, 0.72, clampf(_power_ratio, 0.0, 0.85)) if _charging else 1.0
		if _power_ratio > 0.90:
			s = 1.24
		_reticle_root.scale = Vector3.ONE * s


func _get_reticle_normalized() -> Vector2:
	var nx: float = clampf(_reticle_pos_goal.x / GOAL_MAX_AIM_X, -1.0, 1.0)
	var ny: float = clampf((_reticle_pos_goal.y - GOAL_MIN_AIM_Y) / maxf(GOAL_MAX_AIM_Y - GOAL_MIN_AIM_Y, 0.1), 0.0, 1.0)
	return Vector2(nx, ny)


# ==============================================================================
# PLAYER INPUT & SCRIPTED / QA EXECUTION
# ==============================================================================

func choose_keeper_dive(side_sign: float) -> void:
	if not _active or not _player_is_keeper:
		return
	_player_gk_choice_side = clampf(side_sign, -1.0, 1.0)
	_player_gk_choice_made = true
	if _phase == "IN_FLIGHT" and not _gk_dived_this_kick:
		var gk: GoalkeeperAI = _get_active_keeper()
		if gk != null:
			_gk_dived_this_kick = true
			gk.trigger_penalty_dive(_player_gk_choice_side, 1.25)


func on_touch_shoot_pressed() -> void:
	if not _active or _phase != "AIMING" or _player_is_keeper:
		return
	_charging = true
	_power_ratio = 0.12
	_power_dir = 1.0


func on_touch_shoot_released() -> void:
	if not _active or _phase != "AIMING" or _player_is_keeper or not _charging:
		return
	_charging = false
	_begin_taker_runup(_reticle_pos_goal.x, _reticle_pos_goal.y, _power_ratio)


func execute_scripted_penalty(
	target_x: float = 2.68,
	target_y: float = 1.88,
	power_ratio: float = 0.82,
	forced_gk_dive_side: float = 1.0,
	forced_gk_dive_height: float = 1.55
) -> void:
	if not _active or _phase != "AIMING":
		return
	_reticle_pos_goal = Vector2(
		clampf(target_x, -GOAL_MAX_AIM_X, GOAL_MAX_AIM_X),
		clampf(target_y, GOAL_MIN_AIM_Y, GOAL_MAX_AIM_Y)
	)
	_charging = false
	_power_ratio = clampf(power_ratio, 0.30, 1.0)
	_update_reticle_visual()
	_pending_gk_side = clampf(forced_gk_dive_side, -1.0, 1.0)
	_pending_gk_height = clampf(forced_gk_dive_height, 0.45, 2.15)
	_begin_taker_runup(_reticle_pos_goal.x, _reticle_pos_goal.y, _power_ratio, true)


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return

	if _player_is_keeper:
		if event.is_action_pressed("move_left"):
			get_viewport().set_input_as_handled()
			choose_keeper_dive(-1.0)
		elif event.is_action_pressed("move_right"):
			get_viewport().set_input_as_handled()
			choose_keeper_dive(1.0)
		elif event.is_action_pressed("move_forward"):
			get_viewport().set_input_as_handled()
			choose_keeper_dive(0.0)
		return

	if _phase == "AIMING":
		if event.is_action_pressed("shoot_charge"):
			get_viewport().set_input_as_handled()
			_charging = true
			_power_ratio = 0.12
			_power_dir = 1.0
		elif event.is_action_released("shoot_charge"):
			if _charging:
				get_viewport().set_input_as_handled()
				_charging = false
				_begin_taker_runup(_reticle_pos_goal.x, _reticle_pos_goal.y, _power_ratio)


func _begin_taker_runup(target_x: float, target_y: float, power_ratio: float, keep_forced_gk: bool = false) -> void:
	_phase = "RUNUP"
	_runup_timer = _runup_duration
	_pending_power = clampf(power_ratio, 0.30, 1.0)

	# Overcharging (> 0.90) adds realistic tension jitter; sweet spot (0.55..0.85) is laser-accurate!
	var jitter_x: float = 0.0
	var jitter_y: float = 0.0
	if not keep_forced_gk and _pending_power > 0.90:
		var excess: float = (_pending_power - 0.90) / 0.10
		jitter_x = randf_range(-0.65, 0.65) * excess
		jitter_y = randf_range(0.10, 0.58) * excess

	_pending_target_3d = Vector3(
		clampf(target_x + jitter_x, -3.95, 3.95),
		clampf(target_y + jitter_y, 0.22, 2.75),
		_goal_z
	)

	if not keep_forced_gk:
		if _player_is_keeper:
			_pending_gk_side = _player_gk_choice_side
			_pending_gk_height = _pending_target_3d.y
		else:
			# AI goalkeeper reads/guesses direction (~58% reads side, ~42% guesses opposite for fair dramatic duels!)
			var shot_side: float = signf(_pending_target_3d.x) if absf(_pending_target_3d.x) > 0.55 else 0.0
			if randf() < 0.58:
				_pending_gk_side = shot_side
			else:
				_pending_gk_side = -shot_side if shot_side != 0.0 else (1.0 if randf() > 0.5 else -1.0)
			_pending_gk_height = clampf(_pending_target_3d.y + randf_range(-0.22, 0.22), 0.50, 2.05)

	if _reticle_root != null:
		_reticle_root.visible = false
	penalty_aim_updated.emit(_get_reticle_normalized(), _pending_power, false)


func _execute_strike_on_ball() -> void:
	if _ball == null:
		return
	var origin: Vector3 = _ball.global_position
	var shot_speed: float = lerpf(21.5, 30.8, clampf(_pending_power, 0.25, 1.0))
	var dist: float = origin.distance_to(_pending_target_3d)
	var flight_t: float = clampf(dist / maxf(shot_speed, 16.0), 0.30, 0.62)

	# Crisp placement curl toward side netting
	var spin_y: float = -signf(_pending_target_3d.x) * lerpf(6.0, 14.0, _pending_power)
	var spin_3d: Vector3 = Vector3(0.0, spin_y, 0.0)
	var launch_vel: Vector3 = _solve_ballistic_penalty(origin, _pending_target_3d, flight_t, spin_3d)

	if _kicking_team == "BLUE" and _player != null:
		_player.notify_shot_released(_pending_power, signf(spin_y) * 0.35, "PENALTY")
		if _player.get_animator() != null:
			_last_penalty_kick_clip = _player.get_animator().get_last_kick_clip()
		if _instant_replay != null:
			_instant_replay.mark_kick_moment(_player.get_instance_id(), _last_penalty_kick_clip)
	elif _ai_taker != null and is_instance_valid(_ai_taker):
		if _ai_taker.get_animator() != null:
			_ai_taker.get_animator().trigger_kick_profile(_pending_power, signf(spin_y) * 0.35, "PENALTY")
			_last_penalty_kick_clip = _ai_taker.get_animator().get_last_kick_clip()

	_ball.apply_kick(launch_vel, spin_3d, _pending_power)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(origin, _pending_power, spin_3d.length(), false)

	_phase = "IN_FLIGHT"
	_flight_timer = 1.95
	_gk_dived_this_kick = false
	_gk_dive_delay_timer = 0.09
	_penalty_executed_ever = true
	penalty_kick_executed.emit(_kicking_team, _pending_target_3d, launch_vel)


func _solve_ballistic_penalty(origin: Vector3, target_pt: Vector3, flight_time: float, spin_rad_s: Vector3) -> Vector3:
	var t_f: float = maxf(flight_time, 0.28)
	var grav: Vector3 = BallTrajectorySolver.get_gravity_vector(_ball.config)
	var vel: Vector3 = (target_pt - origin - 0.5 * grav * t_f * t_f) / t_f
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	for _i: int in range(5):
		var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			origin, vel, spin_rad_s, _ball.config, t_f + dt * 2.0, dt, -10.0, null, 0
		)
		var reached: Vector3 = BallTrajectorySolver.sample_position_at_time(sim, t_f)
		vel += (target_pt - reached) / t_f
	return vel


# ==============================================================================
# PHYSICS LOOP & OUTCOME RESOLUTION
# ==============================================================================

func _physics_process(delta: float) -> void:
	if not _active:
		return

	match _phase:
		"AIMING":
			if _player_is_keeper:
				_ai_shoot_delay -= delta
				if _ai_shoot_delay <= 0.0:
					var ai_sides: Array[float] = [-2.55, 0.0, 2.55]
					var ai_side: float = ai_sides[randi() % ai_sides.size()]
					var ai_h: float = randf_range(0.55, 1.92)
					_begin_taker_runup(ai_side, ai_h, randf_range(0.68, 0.86), false)
			else:
				var move_v: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
				if move_v.length_squared() > 0.01:
					_reticle_pos_goal.x = clampf(_reticle_pos_goal.x + move_v.x * 4.4 * delta, -GOAL_MAX_AIM_X, GOAL_MAX_AIM_X)
					_reticle_pos_goal.y = clampf(_reticle_pos_goal.y - move_v.y * 2.8 * delta, GOAL_MIN_AIM_Y, GOAL_MAX_AIM_Y)
				if _charging:
					_power_ratio += _power_dir * delta * 1.15
					if _power_ratio >= 1.0:
						_power_ratio = 1.0
						_power_dir = -1.0
					elif _power_ratio <= 0.15:
						_power_ratio = 0.15
						_power_dir = 1.0
				_update_reticle_visual()
				_update_penalty_camera()
				penalty_aim_updated.emit(_get_reticle_normalized(), _power_ratio, _charging)

		"RUNUP":
			_runup_timer -= delta
			var end_sign: float = -1.0 if _is_north_goal else 1.0
			var stride_pos: Vector3 = Vector3(
				lerpf(-0.35, -0.10, 1.0 - clampf(_runup_timer / maxf(_runup_duration, 0.05), 0.0, 1.0)),
				0.0,
				lerpf(_spot_pos.z - end_sign * 3.15, _spot_pos.z - end_sign * 0.92, 1.0 - clampf(_runup_timer / maxf(_runup_duration, 0.05), 0.0, 1.0))
			)
			var runner: CharacterBody3D = _player if _kicking_team == "BLUE" else _ai_taker
			if runner != null and is_instance_valid(runner):
				runner.global_position = stride_pos
				runner.force_update_transform()
				if runner.has_method("get_animator"):
					var anim: PlayerAnimator = runner.call("get_animator") as PlayerAnimator
					if anim != null:
						anim.update_locomotion(delta, 5.4, 5.6, 7.6, false, 0.0)
			if _runup_timer <= 0.0:
				_execute_strike_on_ball()

		"IN_FLIGHT":
			if not _gk_dived_this_kick:
				_gk_dive_delay_timer -= delta
				if _gk_dive_delay_timer <= 0.0:
					_gk_dived_this_kick = true
					var gk: GoalkeeperAI = _get_active_keeper()
					if gk != null:
						var dive_side: float = _player_gk_choice_side if (_player_is_keeper and _player_gk_choice_made) else _pending_gk_side
						gk.trigger_penalty_dive(dive_side, _pending_gk_height)
			_flight_timer -= delta
			if _flight_timer <= 0.0:
				_finalize_current_penalty(false, "¡FALLADO!" if not _kick_resolved_saved else "¡ATAJADÓN!")

		"RESOLVE_PAUSE":
			_resolve_timer -= delta
			if _resolve_timer <= 0.0:
				_advance_after_resolve()


func notify_goal_scored(goal_id: String) -> bool:
	if not _active or _phase != "IN_FLIGHT":
		return false
	var expected_goal: String = "NorthGoal" if _is_north_goal else "SouthGoal"
	if goal_id != expected_goal:
		return false
	_kick_resolved_scored = true
	_finalize_current_penalty(true, "¡GOL DE PENALTI!")
	return true


func _on_keeper_saved(_team: String, _save_pos: Vector3, _vel: Vector3) -> void:
	if not _active or _phase != "IN_FLIGHT":
		return
	_kick_resolved_saved = true
	_flight_timer = minf(_flight_timer, 0.55)


func _finalize_current_penalty(scored: bool, label: String) -> void:
	if _phase == "RESOLVE_PAUSE":
		return
	_phase = "RESOLVE_PAUSE"
	# Leave enough room for GK turf landing hold + smooth 0.28s crossfade recovery (zero snap!)
	_resolve_timer = 2.05

	if _is_shootout:
		if _turn_is_blue:
			_blue_results.append(1 if scored else -1)
		else:
			_red_results.append(1 if scored else -1)
		_emit_shootout_scoreboard()

	if scored and _kicking_team == "BLUE" and _player != null:
		_player.trigger_celebration(1.55, false)

	penalty_resolved.emit(_kicking_team, scored, label)


func _advance_after_resolve() -> void:
	if not _is_shootout:
		stop_penalty_mode()
		return

	# Check 5-round shootout winner (including early clinch and sudden death!)
	var b_goals: int = _count_goals(_blue_results)
	var r_goals: int = _count_goals(_red_results)
	var b_taken: int = _blue_results.size()
	var r_taken: int = _red_results.size()

	var shootout_over: bool = false
	if b_taken <= 5 and r_taken <= 5:
		var b_rem: int = 5 - b_taken
		var r_rem: int = 5 - r_taken
		if b_goals > r_goals + r_rem or r_goals > b_goals + b_rem:
			shootout_over = true
		elif b_taken == 5 and r_taken == 5 and b_goals != r_goals:
			shootout_over = true
	else:
		# Sudden death: both teams must have taken equal kicks before declaring a winner
		if b_taken == r_taken and b_goals != r_goals:
			shootout_over = true

	if shootout_over:
		var b_copy: Array[int] = _blue_results.duplicate()
		var r_copy: Array[int] = _red_results.duplicate()
		stop_penalty_mode()
		shootout_finished.emit(b_goals, r_goals, b_copy, r_copy)
		return

	# Alternate kickers cleanly (BLUE kicks -> RED kicks -> next round)
	_turn_is_blue = not _turn_is_blue
	if _turn_is_blue:
		_shootout_round += 1
	_emit_shootout_scoreboard()
	_setup_penalty_duel("BLUE" if _turn_is_blue else "RED", not _turn_is_blue)


func _emit_shootout_scoreboard() -> void:
	var hint: String = "TURNO AZUL (#10 PATEA)" if _turn_is_blue else "TURNO ROJO (ELIGE ESTIRADA: A / W / D)"
	shootout_score_updated.emit(_blue_results.duplicate(), _red_results.duplicate(), _shootout_round, hint)


func _count_goals(arr: Array[int]) -> int:
	var total: int = 0
	for v: int in arr:
		if v == 1:
			total += 1
	return total


func stop_penalty_mode() -> void:
	_active = false
	_is_shootout = false
	_phase = "IDLE"
	_charging = false
	if _reticle_root != null:
		_reticle_root.visible = false
	if _red_gk != null:
		_red_gk.goal_line_z = -PITCH_HALF_L
		_red_gk.defend_dir_z = 1.0
		_red_gk.set_penalty_mode(false)
		_red_gk.set_active(true)
	if _blue_gk != null:
		_blue_gk.goal_line_z = PITCH_HALF_L
		_blue_gk.defend_dir_z = -1.0
		_blue_gk.set_penalty_mode(false)
		_blue_gk.set_active(true)
	if _camera != null and _camera.is_cinematic_override_active():
		_camera.exit_cinematic_override()
	if _player != null:
		_player.visible = true
		_player.set_controls_locked(false)
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai):
			ai.visible = ai.is_active()
			ai.set_match_frozen(false)
	if _referee != null:
		_referee.resume_open_play()


# ==============================================================================
# TELEMETRY & STATE GETTERS
# ==============================================================================

func is_penalty_active() -> bool:
	return _active


func is_shootout_mode() -> bool:
	return _active and _is_shootout


func is_player_goalkeeper_turn() -> bool:
	return _active and _player_is_keeper


func is_penalty_area_clean() -> bool:
	# Verifies ONLY the active taker and active goalkeeper are visible inside the penalty area!
	var box_min_z: float = -42.5 if _is_north_goal else 27.5
	var box_max_z: float = -27.5 if _is_north_goal else 42.5
	for ai: FieldPlayerAI in _ai_players:
		if not is_instance_valid(ai) or not ai.visible:
			continue
		if ai == _ai_taker and _kicking_team == "RED":
			continue
		var p: Vector3 = ai.global_position
		if absf(p.x) <= 17.5 and p.z >= box_min_z and p.z <= box_max_z:
			return false
	if _player != null and _player.visible and _kicking_team != "BLUE":
		var up: Vector3 = _player.global_position
		if absf(up.x) <= 17.5 and up.z >= box_min_z and up.z <= box_max_z:
			return false
	return true


func was_penalty_executed() -> bool:
	return _penalty_executed_ever


func get_last_penalty_kick_clip() -> String:
	return _last_penalty_kick_clip


func get_blue_shootout_results() -> Array[int]:
	return _blue_results.duplicate()


func get_red_shootout_results() -> Array[int]:
	return _red_results.duplicate()
