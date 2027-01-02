class_name SkillMoveController
extends Node
## On-ball contextual Jogo Bonito skill move controller:
## - STEPOVER / Bicicleta (45 deg burst cut + wrong-foot stun)
## - ROULETTE 360 (tight turn / double-mark escape)
## - ELASTICO (single-marker lateral body-feint escape)
## All tuning is data-driven via SkillMoveConfig (resources/tuning/default_skill_move_config.tres).

signal skill_move_executed(move_name: String, world_pos: Vector3, exit_dir: Vector3)
signal defender_wrong_footed(defender_name: String, stun_duration: float)
signal skill_cooldown_changed(cooldown_ratio: float)

const DEFAULT_CONFIG_PATH: String = "res://resources/tuning/default_skill_move_config.tres"
const WRONG_FOOT_RADIUS_M: float = 4.45

@export var skill_move_config: SkillMoveConfig
@export var player_path: NodePath
@export var ball_path: NodePath
@export var audio_manager_path: NodePath

var _player: PlayerController = null
var _ball: SoccerBall = null
var _audio_manager: StadiumAudioManager = null
var _config: SkillMoveConfig = null

var _cooldown: float = 0.0
var _total_skill_moves: int = 0
var _last_skill_move: String = "NONE"
var _wrong_footed_count: int = 0


func _ready() -> void:
	add_to_group("skill_move_controller")
	if skill_move_config == null:
		var loaded_cfg: Resource = load(DEFAULT_CONFIG_PATH)
		if loaded_cfg is SkillMoveConfig:
			skill_move_config = loaded_cfg as SkillMoveConfig
	_config = skill_move_config
	_resolve_references()


func _resolve_references() -> void:
	if not player_path.is_empty():
		var p: Node = get_node_or_null(player_path)
		if p is PlayerController:
			_player = p as PlayerController
	if _player == null:
		var players: Array[Node] = get_tree().get_nodes_in_group("player")
		if players.size() > 0 and players[0] is PlayerController:
			_player = players[0] as PlayerController

	if not ball_path.is_empty():
		var b: Node = get_node_or_null(ball_path)
		if b is SoccerBall:
			_ball = b as SoccerBall
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			_ball = balls[0] as SoccerBall

	if not audio_manager_path.is_empty():
		var am: Node = get_node_or_null(audio_manager_path)
		if am is StadiumAudioManager:
			_audio_manager = am as StadiumAudioManager


func set_references(player: PlayerController, ball: SoccerBall, audio_mgr: StadiumAudioManager) -> void:
	_player = player
	_ball = ball
	_audio_manager = audio_mgr


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)
		skill_cooldown_changed.emit(get_cooldown_ratio())


func on_skill_move_pressed() -> void:
	trigger_skill_move("", 0.0)


func trigger_skill_move(forced_move: String = "", forced_cut_side: float = 0.0) -> bool:
	if _player == null or _ball == null:
		_resolve_references()
	if _player == null or _ball == null:
		return false
	if _cooldown > 0.0 or _player.is_tackling() or _player.is_performing_skill_move():
		return false

	# Must possess or be right on the grounded ball
	var bpos: Vector3 = _ball.global_position
	var flat_dist: float = Vector2(bpos.x - _player.global_position.x, bpos.z - _player.global_position.z).length()
	if not _player.is_dribbling() and (flat_dist > 1.55 or bpos.y > 0.85):
		return false

	var facing: Vector3 = _player.get_facing_direction()
	var input_dir: Vector3 = _player.get_active_input_world_direction()
	var right_vec: Vector3 = facing.cross(Vector3.UP).normalized()

	# Inspect nearby Red markers for contextual Roulette vs Stepover selection & dodge side
	var nearby_reds: Array[Node3D] = []
	var closest_red: Node3D = null
	var closest_dist: float = 999.0
	var ai_nodes: Array[Node] = get_tree().get_nodes_in_group("ai_field_player")
	for node: Node in ai_nodes:
		if not (node is Node3D):
			continue
		var n3: Node3D = node as Node3D
		if not n3.visible:
			continue
		if n3.get("team_id") != "RED":
			continue
		var d: float = Vector2(n3.global_position.x - _player.global_position.x, n3.global_position.z - _player.global_position.z).length()
		if d < closest_dist:
			closest_dist = d
			closest_red = n3
		if d <= 3.6:
			nearby_reds.append(n3)

	var move_name: String = forced_move.to_upper()
	if move_name != "STEPOVER" and move_name != "ROULETTE" and move_name != "ELASTICO":
		var sharp_turn: bool = false
		var lateral_dot: float = 0.0
		if input_dir.length_squared() > 0.01:
			var dot_in: float = clampf(facing.dot(input_dir), -1.0, 1.0)
			sharp_turn = (acos(dot_in) >= deg_to_rad(65.0))
			lateral_dot = input_dir.dot(right_vec)
		# ELASTICO: exactly one nearby marker + a decisive lateral input flick.
		if nearby_reds.size() == 1 and absf(lateral_dot) > 0.55 and not sharp_turn:
			move_name = "ELASTICO"
		elif sharp_turn or nearby_reds.size() >= 2:
			move_name = "ROULETTE"
		else:
			move_name = "STEPOVER"

	# Determine cut side (+1 right, -1 left) away from nearest marker or following input
	var cut_side: float = 1.0
	if absf(forced_cut_side) > 0.1:
		cut_side = 1.0 if forced_cut_side > 0.0 else -1.0
	elif input_dir.length_squared() > 0.01 and absf(input_dir.dot(right_vec)) > 0.20:
		cut_side = 1.0 if input_dir.dot(right_vec) >= 0.0 else -1.0
	elif closest_red != null and closest_dist < 5.5:
		var to_red: Vector3 = closest_red.global_position - _player.global_position
		to_red.y = 0.0
		# Cut away from the side the defender is lunging from
		cut_side = -1.0 if to_red.dot(right_vec) >= 0.0 else 1.0

	var exit_dir: Vector3 = facing
	if move_name == "STEPOVER":
		var cut_angle: float = -cut_side * deg_to_rad(45.0)
		exit_dir = (Basis(Vector3.UP, cut_angle) * facing).normalized()
	elif move_name == "ELASTICO":
		# Body feint one way, explosive outside push into the opposite lateral lane.
		var exit_angle: float = -cut_side * deg_to_rad(20.0)
		var base_dir: Vector3 = (Basis(Vector3.UP, exit_angle) * facing).normalized()
		if input_dir.length_squared() > 0.01:
			exit_dir = base_dir.lerp(input_dir.normalized(), 0.45).normalized()
		else:
			exit_dir = base_dir
	else:
		if input_dir.length_squared() > 0.01:
			exit_dir = input_dir
		else:
			var escape_angle: float = -cut_side * deg_to_rad(32.0)
			exit_dir = (Basis(Vector3.UP, escape_angle) * facing).normalized()

	var cost: float = 15.0
	if _player.stamina_config != null:
		cost = _player.stamina_config.skill_move_cost
	_player.consume_stamina(cost)

	var dur: float = 0.44
	var burst_spd: float = 9.4
	if _config != null:
		dur = _config.get_duration_sec(move_name)
		burst_spd = _config.get_burst_speed(move_name)
	if _player.is_stamina_exhausted() and _player.stamina_config != null:
		burst_spd *= _player.stamina_config.exhausted_speed_scale

	_player.start_skill_move_motion(move_name, exit_dir, burst_spd, dur, cut_side)
	_cooldown = _config.cooldown_sec if _config != null else 0.72
	_total_skill_moves += 1
	_last_skill_move = move_name

	if _audio_manager != null:
		_audio_manager.play_skill_move(_player.global_position)

	# Wrong-foot / stun nearby charging or lunging Red defenders!
	var stun_dur: float = 0.50
	if _config != null:
		stun_dur = _config.get_stun_sec(move_name)
	for node: Node in ai_nodes:
		if not (node is Node3D):
			continue
		var def_node: Node3D = node as Node3D
		if not def_node.visible or def_node.get("team_id") != "RED":
			continue
		var diff: Vector3 = def_node.global_position - _player.global_position
		diff.y = 0.0
		var dist: float = diff.length()
		if dist > WRONG_FOOT_RADIUS_M:
			continue
		var fwd_dot: float = diff.normalized().dot(facing) if dist > 0.05 else 1.0
		if dist <= 3.35 or fwd_dot > -0.25:
			if def_node.has_method("apply_wrong_foot_stun"):
				def_node.call("apply_wrong_foot_stun", stun_dur)
				_wrong_footed_count += 1
				defender_wrong_footed.emit(def_node.name, stun_dur)

	skill_move_executed.emit(move_name, _player.global_position, exit_dir)
	return true


func get_total_skill_moves() -> int:
	return _total_skill_moves


func get_last_skill_move() -> String:
	return _last_skill_move


func get_cooldown_ratio() -> float:
	## 0.0 -> just triggered, 1.0 -> ready for the next skill move.
	var total: float = _config.cooldown_sec if _config != null else 0.72
	if total <= 0.01:
		return 1.0
	return clampf(1.0 - (_cooldown / total), 0.0, 1.0)


func get_wrong_footed_count() -> int:
	return _wrong_footed_count
