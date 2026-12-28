class_name MatchManager
extends Node
## 3v3 match lifecycle manager: Main Menu / Free Training / Match 3v3 (03:00 clock, scoreboard, 2.0s goal celebration, kickoff resets, pass/switch routing, and full-time stats).

signal mode_changed(mode_name: String)
signal score_changed(blue_score: int, red_score: int)
signal clock_updated(seconds_remaining: float)
signal match_event_banner(title: String, subtitle: String, accent_color: Color)
signal match_ended(blue_score: int, red_score: int, stats: Dictionary)
signal pass_context_changed(button_label: String)
signal kickoff_whistle()
signal goal_whistle(scoring_team: String)
signal fulltime_whistle()
signal user_pass_executed(launch_velocity: Vector3, impact_position: Vector3)

const AI_PLAYER_SCENE_PATH: String = "res://scenes/entities/ai_player.tscn"
const GOALKEEPER_SCENE_PATH: String = "res://scenes/entities/goalkeeper.tscn"
const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"

@export var ai_config: AIConfig
@export_range(30.0, 600.0, 10.0) var match_duration_sec: float = 180.0
@export_range(1.0, 4.0, 0.1) var celebration_duration_sec: float = 2.0

var _mode: String = "FREE_TRAINING" # MENU | FREE_TRAINING | MATCH_3V3
var _phase: String = "IDLE" # IDLE | KICKOFF | PLAYING | GOAL_CELEBRATION | FULL_TIME

var _world_root: Node3D = null
var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _aerial_controller: AerialController = null

var _roster_container: Node3D = null
var _blue_teammate: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _blue_gk: GoalkeeperAI = null
var _red_gk: GoalkeeperAI = null
var _field_ai_list: Array[FieldPlayerAI] = []

var _blue_score: int = 0
var _red_score: int = 0
var _blue_shots: int = 0
var _red_shots: int = 0
var _blue_saves: int = 0
var _red_saves: int = 0
var _clock_remaining: float = 180.0
var _celebration_timer: float = 0.0
var _kickoff_pause_timer: float = 0.0
var _last_pass_label: String = "PASE / PEDIR"
var _roster_spawned: bool = false


func _ready() -> void:
	if ai_config == null:
		ai_config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig


func setup_references(
	world_root: Node3D,
	player: PlayerController,
	ball: SoccerBall,
	camera: FollowCamera,
	shot_ctrl: ShotController,
	aerial_ctrl: AerialController
) -> void:
	_world_root = world_root
	_player = player
	_ball = ball
	_camera = camera
	_shot_controller = shot_ctrl
	_aerial_controller = aerial_ctrl
	_ensure_roster_spawned()


func _ensure_roster_spawned() -> void:
	if _roster_spawned or _world_root == null:
		return
	_roster_spawned = true

	_roster_container = Node3D.new()
	_roster_container.name = "Match3v3Roster"
	_world_root.add_child(_roster_container)

	var ai_packed: PackedScene = load(AI_PLAYER_SCENE_PATH) as PackedScene
	var gk_packed: PackedScene = load(GOALKEEPER_SCENE_PATH) as PackedScene

	if ai_packed != null:
		_blue_teammate = ai_packed.instantiate() as FieldPlayerAI
		_blue_teammate.name = "BlueWingRight"
		_blue_teammate.config = ai_config
		_roster_container.add_child(_blue_teammate)

		_red_presser = ai_packed.instantiate() as FieldPlayerAI
		_red_presser.name = "RedPresser"
		_red_presser.config = ai_config
		_roster_container.add_child(_red_presser)

		_red_cover = ai_packed.instantiate() as FieldPlayerAI
		_red_cover.name = "RedCover"
		_red_cover.config = ai_config
		_roster_container.add_child(_red_cover)

		_field_ai_list = [_blue_teammate, _red_presser, _red_cover]
		for ai_agent: FieldPlayerAI in _field_ai_list:
			ai_agent.set_references(_ball, _player, _field_ai_list)
			ai_agent.ball_shot.connect(_on_ai_ball_shot)

		_blue_teammate.configure_agent("BLUE", "WING_RIGHT", Vector3(9.5, 0.0, 2.5), -1.0)
		_red_presser.configure_agent("RED", "PRESSER", Vector3(-2.5, 0.0, -7.5), 1.0)
		_red_cover.configure_agent("RED", "COVER", Vector3(5.5, 0.0, -16.5), 1.0)

	if gk_packed != null:
		_red_gk = gk_packed.instantiate() as GoalkeeperAI
		_red_gk.name = "RedGoalkeeper"
		_red_gk.config = ai_config
		_roster_container.add_child(_red_gk)
		_red_gk.set_ball(_ball)
		_red_gk.configure_keeper("RED", -42.0, 1.0)
		_red_gk.shot_saved.connect(_on_goalkeeper_save)

		_blue_gk = gk_packed.instantiate() as GoalkeeperAI
		_blue_gk.name = "BlueGoalkeeper"
		_blue_gk.config = ai_config
		_roster_container.add_child(_blue_gk)
		_blue_gk.set_ball(_ball)
		_blue_gk.configure_keeper("BLUE", 42.0, -1.0)
		_blue_gk.shot_saved.connect(_on_goalkeeper_save)

	_set_roster_active(false)


func _set_roster_active(active: bool) -> void:
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_active(active)
	if is_instance_valid(_red_gk):
		_red_gk.set_active(active)
	if is_instance_valid(_blue_gk):
		_blue_gk.set_active(active)


func _set_roster_frozen(frozen: bool) -> void:
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_match_frozen(frozen)


func enter_main_menu() -> void:
	_ensure_roster_spawned()
	_mode = "MENU"
	_phase = "IDLE"
	_set_roster_active(true)
	_set_roster_frozen(true)
	_place_kickoff_formation()
	if _player != null:
		_player.set_controls_locked(true)
		_player.set_selection_ring_visible(false)
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	if _camera != null:
		_camera.set_menu_orbit_mode(true)
	mode_changed.emit(_mode)


func start_free_training() -> void:
	_ensure_roster_spawned()
	_mode = "FREE_TRAINING"
	_phase = "IDLE"
	_set_roster_active(false)
	if _camera != null:
		_camera.set_menu_orbit_mode(false)
	if _player != null:
		_player.set_controls_locked(false)
		_player.set_selection_ring_visible(false)
	mode_changed.emit(_mode)


func start_match_3v3(skip_kickoff_freeze: bool = false) -> void:
	_ensure_roster_spawned()
	_mode = "MATCH_3V3"
	_blue_score = 0
	_red_score = 0
	_blue_shots = 0
	_red_shots = 0
	_blue_saves = 0
	_red_saves = 0
	_clock_remaining = match_duration_sec
	_celebration_timer = 0.0

	_set_roster_active(true)
	_place_kickoff_formation()

	if _camera != null:
		_camera.set_menu_orbit_mode(false)
	if _player != null:
		_player.set_selection_ring_visible(true)
		_player.set_controls_locked(not skip_kickoff_freeze)
	if _shot_controller != null:
		_shot_controller.cancel_charge()

	if skip_kickoff_freeze:
		_phase = "PLAYING"
		_kickoff_pause_timer = 0.0
		_set_roster_frozen(false)
	else:
		_phase = "KICKOFF"
		_kickoff_pause_timer = 1.05
		_set_roster_frozen(true)

	mode_changed.emit(_mode)
	score_changed.emit(_blue_score, _red_score)
	clock_updated.emit(_clock_remaining)
	match_event_banner.emit("¡SAQUE INICIAL!", "PARTIDO 3v3", Color(1.0, 0.86, 0.22, 1.0))
	kickoff_whistle.emit()


func _place_kickoff_formation() -> void:
	if _player != null:
		_player.reset_to_position(Vector3(0.0, 0.0, 2.2), Vector3.FORWARD)
	if _ball != null:
		_ball.global_position = Vector3(0.0, _ball.get_radius() + 0.02, 0.0)
		_ball.reset_ball(Vector3(0.0, _ball.get_radius() + 0.02, 0.0))
	if _blue_teammate != null:
		_blue_teammate.home_position = Vector3(9.5, 0.0, 3.0)
		_blue_teammate.reset_to_home()
	if _red_presser != null:
		_red_presser.home_position = Vector3(-2.5, 0.0, -7.8)
		_red_presser.reset_to_home()
	if _red_cover != null:
		_red_cover.home_position = Vector3(5.2, 0.0, -17.5)
		_red_cover.reset_to_home()
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()


func _physics_process(delta: float) -> void:
	if _mode != "MATCH_3V3":
		return

	match _phase:
		"KICKOFF":
			_kickoff_pause_timer = maxf(0.0, _kickoff_pause_timer - delta)
			if _kickoff_pause_timer <= 0.0:
				_phase = "PLAYING"
				_set_roster_frozen(false)
				if _player != null:
					_player.set_controls_locked(false)

		"PLAYING":
			_clock_remaining = maxf(0.0, _clock_remaining - delta)
			clock_updated.emit(_clock_remaining)
			_update_pass_button_context()
			if _clock_remaining <= 0.0:
				_finish_match()

		"GOAL_CELEBRATION":
			_celebration_timer = maxf(0.0, _celebration_timer - delta)
			if _celebration_timer <= 0.0:
				_reset_after_goal()


func _update_pass_button_context() -> void:
	if _player == null:
		return
	var next_label: String = "PASE / PEDIR"
	if _player.is_dribbling():
		next_label = "PASE"
	elif _blue_teammate != null and _blue_teammate.is_dribbling():
		next_label = "PEDIR"
	elif _ball != null and _blue_teammate != null:
		var user_d: float = _player.global_position.distance_to(_ball.global_position)
		var mate_d: float = _blue_teammate.global_position.distance_to(_ball.global_position)
		if mate_d + 1.5 < user_d:
			next_label = "CAMBIAR"
		else:
			next_label = "PEDIR"

	if next_label != _last_pass_label:
		_last_pass_label = next_label
		pass_context_changed.emit(next_label)


func handle_pass_or_switch() -> bool:
	if _mode != "MATCH_3V3" or _phase != "PLAYING" or _player == null or _ball == null:
		return false

	# 1. User has the ball -> direct ground pass toward Blue teammate
	if _player.is_dribbling() and _blue_teammate != null:
		var target_pos: Vector3 = _blue_teammate.global_position + Vector3(_blue_teammate.velocity.x, 0.0, _blue_teammate.velocity.z) * 0.32
		var spd: float = ai_config.pass_speed if ai_config != null else 16.5
		var launch_v: Vector3 = _player.execute_ground_pass(target_pos, spd)
		user_pass_executed.emit(launch_v, _ball.global_position)
		return true

	var red_has_ball: bool = (
		(_red_presser != null and _red_presser.is_dribbling())
		or (_red_cover != null and _red_cover.is_dribbling())
	)

	# 2. Blue teammate has (or is right next to) an uncontested ball -> call for ground pass or aerial cross inside the box
	if not red_has_ball and _blue_teammate != null and (_blue_teammate.is_dribbling() or _blue_teammate.global_position.distance_to(_ball.global_position) < 2.2):
		var user_in_box: bool = _player.global_position.z <= -25.5
		return _blue_teammate.request_pass_to_user(user_in_box)

	# 3. Opponent or free ball -> switch user control seamlessly to the closer Blue field teammate!
	if _blue_teammate != null and _blue_teammate.is_active():
		var user_d: float = _player.global_position.distance_to(_ball.global_position)
		var mate_d: float = _blue_teammate.global_position.distance_to(_ball.global_position)
		if mate_d < user_d:
			_swap_user_with_teammate(_blue_teammate)
			return true
		if not red_has_ball:
			return _blue_teammate.request_pass_to_user(_player.global_position.z <= -25.5)

	return false


func _swap_user_with_teammate(mate: FieldPlayerAI) -> void:
	var old_user_pos: Vector3 = _player.global_position
	var old_user_vel: Vector3 = _player.velocity
	var old_mate_pos: Vector3 = mate.global_position
	var old_mate_vel: Vector3 = mate.velocity

	_player.global_position = old_mate_pos
	_player.velocity = old_mate_vel
	mate.global_position = old_user_pos
	mate.velocity = old_user_vel
	mate.force_lose_possession(0.25)


func on_user_shot_fired() -> void:
	if _mode == "MATCH_3V3" and _phase == "PLAYING":
		_blue_shots += 1


func _on_ai_ball_shot(shooter: FieldPlayerAI, _launch_velocity: Vector3) -> void:
	if _mode != "MATCH_3V3" or _phase != "PLAYING":
		return
	if shooter.team_id == "RED":
		_red_shots += 1
	else:
		_blue_shots += 1


func _on_goalkeeper_save(keeper_team: String, _save_pos: Vector3, _deflect_vel: Vector3) -> void:
	if _mode != "MATCH_3V3":
		return
	if keeper_team == "RED":
		_red_saves += 1
		match_event_banner.emit("¡ATAJADA!", "PORTERO ROJO", Color(0.32, 0.96, 1.0, 1.0))
	else:
		_blue_saves += 1
		match_event_banner.emit("¡ATAJADA!", "PORTERO AZUL", Color(0.32, 0.96, 1.0, 1.0))


func on_goal_scored(goal_id: String) -> void:
	if _mode != "MATCH_3V3" or _phase != "PLAYING":
		return

	var scoring_team: String = "BLUE" if goal_id == "NorthGoal" else "RED"
	if scoring_team == "BLUE":
		_blue_score += 1
	else:
		_red_score += 1

	score_changed.emit(_blue_score, _red_score)
	goal_whistle.emit(scoring_team)

	_phase = "GOAL_CELEBRATION"
	_celebration_timer = celebration_duration_sec
	_set_roster_frozen(true)

	if scoring_team == "BLUE":
		if _player != null:
			_player.trigger_celebration(celebration_duration_sec)
		if _blue_teammate != null:
			_blue_teammate.trigger_celebration(celebration_duration_sec)
	else:
		if _red_presser != null:
			_red_presser.trigger_celebration(celebration_duration_sec)
		if _red_cover != null:
			_red_cover.trigger_celebration(celebration_duration_sec)


func _reset_after_goal() -> void:
	if _mode != "MATCH_3V3":
		return
	_place_kickoff_formation()
	_phase = "KICKOFF"
	_kickoff_pause_timer = 0.85
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)
	match_event_banner.emit("SAQUE INICIAL", "AZUL %d - %d ROJO" % [_blue_score, _red_score], Color(1.0, 0.86, 0.22, 1.0))
	kickoff_whistle.emit()


func _finish_match() -> void:
	_phase = "FULL_TIME"
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	fulltime_whistle.emit()
	var stats: Dictionary = {
		"blue_goals": _blue_score,
		"red_goals": _red_score,
		"blue_shots": _blue_shots,
		"red_shots": _red_shots,
		"blue_saves": _blue_saves,
		"red_saves": _red_saves,
	}
	match_ended.emit(_blue_score, _red_score, stats)


func get_mode() -> String:
	return _mode


func get_phase() -> String:
	return _phase


func get_blue_score() -> int:
	return _blue_score


func get_red_score() -> int:
	return _red_score


func get_clock_remaining() -> float:
	return _clock_remaining


func get_blue_teammate() -> FieldPlayerAI:
	return _blue_teammate


func get_red_presser() -> FieldPlayerAI:
	return _red_presser


func get_red_cover() -> FieldPlayerAI:
	return _red_cover


func get_red_goalkeeper() -> GoalkeeperAI:
	return _red_gk


func get_blue_goalkeeper() -> GoalkeeperAI:
	return _blue_gk


func get_all_pitch_players_telemetry() -> Array[String]:
	var lines: Array[String] = []
	if _player != null:
		lines.append("BLUE_USER: pos=(%.1f, %.1f) state=%s" % [_player.global_position.x, _player.global_position.z, _player.get_movement_state()])
	if _blue_teammate != null:
		lines.append("BLUE_WING: pos=(%.1f, %.1f) state=%s" % [_blue_teammate.global_position.x, _blue_teammate.global_position.z, _blue_teammate.get_ai_state()])
	if _blue_gk != null:
		lines.append("BLUE_GK:   pos=(%.1f, %.1f) state=%s saves=%d" % [_blue_gk.global_position.x, _blue_gk.global_position.z, _blue_gk.get_keeper_state(), _blue_gk.get_saves_made()])
	if _red_presser != null:
		lines.append("RED_PRESS: pos=(%.1f, %.1f) state=%s" % [_red_presser.global_position.x, _red_presser.global_position.z, _red_presser.get_ai_state()])
	if _red_cover != null:
		lines.append("RED_COVER: pos=(%.1f, %.1f) state=%s" % [_red_cover.global_position.x, _red_cover.global_position.z, _red_cover.get_ai_state()])
	if _red_gk != null:
		lines.append("RED_GK:    pos=(%.1f, %.1f) state=%s dives=%d saves=%d" % [_red_gk.global_position.x, _red_gk.global_position.z, _red_gk.get_keeper_state(), _red_gk.get_dives_executed(), _red_gk.get_saves_made()])
	return lines
