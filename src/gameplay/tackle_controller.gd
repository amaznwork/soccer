class_name TackleController
extends Node
## Defensive tackle controller: tap for Standing Tackle, hold or sprint for Slide Tackle with persistent turf scuffs and 3D audio.

signal tackle_executed(tackle_type: String, actor_name: String, world_pos: Vector3)
signal tackle_intercepted(tackle_type: String, actor_name: String, ball_pos: Vector3)
signal user_tackle_fouled_opponent(tackler: PlayerController, victim: FieldPlayerAI, hit_ball_first: bool, tackle_dir: Vector3, contact_pos: Vector3, is_slide: bool)

const SLIDE_HOLD_THRESHOLD_SEC: float = 0.16
const SPRINT_SPEED_FOR_INSTANT_SLIDE: float = 6.9
const STANDING_DURATION_SEC: float = 0.38
const SLIDE_DURATION_SEC: float = 0.78
const STANDING_REACH_M: float = 1.72
const SLIDE_REACH_M: float = 2.15
const STANDING_COOLDOWN_SEC: float = 0.65
const SLIDE_COOLDOWN_SEC: float = 1.05

@export var player_path: NodePath
@export var ball_path: NodePath
@export var scuff_manager_path: NodePath
@export var impact_vfx_path: NodePath
@export var audio_manager_path: NodePath

var _player: PlayerController = null
var _ball: SoccerBall = null
var _scuff_manager: TurfScuffManager = null
var _impact_vfx: KickImpactVFX = null
var _audio_manager: StadiumAudioManager = null

var _hold_active: bool = false
var _hold_elapsed: float = 0.0
var _cooldown: float = 0.0

var _active_user_tackle: String = "NONE"
var _active_tackle_dir: Vector3 = Vector3.FORWARD
var _active_tackle_elapsed: float = 0.0
var _active_tackle_duration: float = 0.0
var _active_tackle_hit_ball: bool = false
var _active_tackle_foul_reported: bool = false

# Telemetry counters
var _total_tackles: int = 0
var _slide_tackles: int = 0
var _standing_tackles: int = 0
var _intercept_count: int = 0
var _last_tackle_type: String = "NONE"


func _ready() -> void:
	add_to_group("tackle_controller")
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

	if not scuff_manager_path.is_empty():
		var sm: Node = get_node_or_null(scuff_manager_path)
		if sm is TurfScuffManager:
			_scuff_manager = sm as TurfScuffManager
	if _scuff_manager == null:
		var sms: Array[Node] = get_tree().get_nodes_in_group("turf_scuff_manager")
		if sms.size() > 0 and sms[0] is TurfScuffManager:
			_scuff_manager = sms[0] as TurfScuffManager

	if not impact_vfx_path.is_empty():
		var vfx: Node = get_node_or_null(impact_vfx_path)
		if vfx is KickImpactVFX:
			_impact_vfx = vfx as KickImpactVFX

	if not audio_manager_path.is_empty():
		var am: Node = get_node_or_null(audio_manager_path)
		if am is StadiumAudioManager:
			_audio_manager = am as StadiumAudioManager


func set_references(
	player: PlayerController,
	ball: SoccerBall,
	scuff_mgr: TurfScuffManager,
	impact_vfx: KickImpactVFX,
	audio_mgr: StadiumAudioManager
) -> void:
	_player = player
	_ball = ball
	_scuff_manager = scuff_mgr
	_impact_vfx = impact_vfx
	_audio_manager = audio_mgr


func on_tackle_pressed() -> void:
	if _player == null:
		_resolve_references()
	if _player == null or _cooldown > 0.0:
		return
	if _player.is_dribbling() or _player.is_tackling() or _player.is_performing_skill_move():
		return

	# Sprinting triggers an immediate Slide Tackle; otherwise short tap = Standing, hold = Slide
	if _player.is_sprinting() or _player.get_horizontal_speed() >= SPRINT_SPEED_FOR_INSTANT_SLIDE:
		_hold_active = false
		_hold_elapsed = 0.0
		_execute_user_tackle("SLIDE")
	else:
		_hold_active = true
		_hold_elapsed = 0.0


func on_tackle_released() -> void:
	if not _hold_active:
		return
	_hold_active = false
	var held: float = _hold_elapsed
	_hold_elapsed = 0.0
	if held < SLIDE_HOLD_THRESHOLD_SEC:
		_execute_user_tackle("STANDING")


func trigger_user_tackle(force_type: String = "") -> bool:
	if _player == null:
		_resolve_references()
	if _player == null or _cooldown > 0.0 or _player.is_dribbling() or _player.is_tackling():
		return false
	var chosen: String = force_type.to_upper()
	if chosen != "SLIDE" and chosen != "STANDING":
		chosen = "SLIDE" if (_player.is_sprinting() or _player.get_horizontal_speed() >= SPRINT_SPEED_FOR_INSTANT_SLIDE) else "STANDING"
	return _execute_user_tackle(chosen)


func _execute_user_tackle(tackle_type: String) -> bool:
	if _player == null:
		return false
	var dir: Vector3 = _compute_tackle_direction()
	var start_pos: Vector3 = _player.global_position
	var is_slide: bool = (tackle_type == "SLIDE")

	var cost: float = 18.0 if is_slide else 10.0
	if _player.stamina_config != null:
		cost = _player.stamina_config.slide_tackle_cost if is_slide else _player.stamina_config.standing_tackle_cost
	_player.consume_stamina(cost)

	var dur: float = SLIDE_DURATION_SEC if is_slide else STANDING_DURATION_SEC
	var speed: float = clampf(_player.get_horizontal_speed() + 2.8, 8.6, 11.4) if is_slide else clampf(_player.get_horizontal_speed() + 1.8, 5.2, 7.6)
	_player.start_tackle_motion(tackle_type, dir, speed, dur)

	_active_user_tackle = tackle_type
	_active_tackle_dir = dir
	_active_tackle_elapsed = 0.0
	_active_tackle_duration = dur
	_active_tackle_hit_ball = false
	_active_tackle_foul_reported = false
	_cooldown = SLIDE_COOLDOWN_SEC if is_slide else STANDING_COOLDOWN_SEC

	_total_tackles += 1
	_last_tackle_type = tackle_type
	if is_slide:
		_slide_tackles += 1
		var end_pos: Vector3 = start_pos + dir * 2.35
		if _scuff_manager != null:
			_scuff_manager.spawn_slide_scuff(start_pos, end_pos, dir, 0.58)
		if _impact_vfx != null:
			_impact_vfx.play_slide_turf_spray(start_pos, dir)
		if _audio_manager != null:
			_audio_manager.play_turf_slide(start_pos)
	else:
		_standing_tackles += 1

	tackle_executed.emit(tackle_type, "BLUE_USER_%d" % _player.get_jersey_number(), start_pos)
	return true


func _compute_tackle_direction() -> Vector3:
	if _player == null:
		return Vector3.FORWARD
	var input_dir: Vector3 = _player.get_active_input_world_direction()
	if input_dir.length_squared() > 0.01:
		return input_dir
	if _ball != null:
		var to_b: Vector3 = Vector3(_ball.global_position.x - _player.global_position.x, 0.0, _ball.global_position.z - _player.global_position.z)
		if to_b.length() > 0.15 and to_b.length() <= 6.5:
			return to_b.normalized()
	return _player.get_facing_direction()


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)

	if _hold_active:
		_hold_elapsed += delta
		if _player == null or _player.is_dribbling():
			_hold_active = false
			_hold_elapsed = 0.0
		elif _hold_elapsed >= SLIDE_HOLD_THRESHOLD_SEC:
			_hold_active = false
			_hold_elapsed = 0.0
			_execute_user_tackle("SLIDE")

	if _active_user_tackle != "NONE":
		_active_tackle_elapsed += delta
		var is_slide: bool = (_active_user_tackle == "SLIDE")
		var sweep_start: float = 0.05 if is_slide else 0.03
		var sweep_end: float = 0.48 if is_slide else 0.28
		if _active_tackle_elapsed >= sweep_start and _active_tackle_elapsed <= sweep_end:
			if not _active_tackle_hit_ball:
				_check_user_tackle_ball_intercept(is_slide)
			if not _active_tackle_foul_reported:
				_check_user_tackle_foul(is_slide)
		if _active_tackle_elapsed >= _active_tackle_duration:
			_active_user_tackle = "NONE"


func _check_user_tackle_foul(is_slide: bool) -> void:
	if _player == null:
		return
	var foot_probe: Vector3 = _player.global_position + _active_tackle_dir * (0.95 if is_slide else 0.72)
	var ais: Array[Node] = get_tree().get_nodes_in_group("ai_field_player")
	for node: Node in ais:
		if not (node is FieldPlayerAI):
			continue
		var rival: FieldPlayerAI = node as FieldPlayerAI
		if not rival.is_active() or rival.team_id == "BLUE":
			continue
		var d: float = Vector2(rival.global_position.x - foot_probe.x, rival.global_position.z - foot_probe.z).length()
		if d <= (1.02 if is_slide else 0.85):
			var from_behind: bool = _active_tackle_dir.dot(rival.get_facing_direction()) > 0.35
			if (not _active_tackle_hit_ball and rival.is_dribbling()) or (is_slide and from_behind):
				_active_tackle_foul_reported = true
				user_tackle_fouled_opponent.emit(_player, rival, _active_tackle_hit_ball, _active_tackle_dir, rival.global_position, is_slide)
				return


func _check_user_tackle_ball_intercept(is_slide: bool) -> void:
	if _player == null or _ball == null:
		return
	var bpos: Vector3 = _ball.global_position
	if bpos.y > 1.15:
		return

	var foot_probe: Vector3 = _player.global_position + _active_tackle_dir * (0.95 if is_slide else 0.72)
	var flat_dist: float = Vector2(bpos.x - foot_probe.x, bpos.z - foot_probe.z).length()
	var body_dist: float = Vector2(bpos.x - _player.global_position.x, bpos.z - _player.global_position.z).length()
	var max_reach: float = SLIDE_REACH_M if is_slide else STANDING_REACH_M
	if flat_dist > 1.18 and body_dist > max_reach:
		return

	_active_tackle_hit_ball = true
	_intercept_count += 1

	# Dislodge any AI carrier cleanly so the tackle wins the loose ball
	var ais: Array[Node] = get_tree().get_nodes_in_group("ai_field_player")
	for node: Node in ais:
		if node.has_method("force_lose_possession"):
			node.call("force_lose_possession", 0.72)

	var poke_spd: float = 9.4 if is_slide else 6.2
	var poke_vel: Vector3 = Vector3(_active_tackle_dir.x * poke_spd, 0.90 if is_slide else 0.45, _active_tackle_dir.z * poke_spd)
	_ball.apply_kick(poke_vel, Vector3.ZERO, 0.36 if is_slide else 0.22)
	if _audio_manager != null:
		_audio_manager.play_tackle_intercept(bpos)
	tackle_intercepted.emit(_active_user_tackle, "BLUE_USER_%d" % _player.get_jersey_number(), bpos)


func notify_ai_slide_tackle(actor_name: String, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3) -> void:
	_resolve_if_missing()
	_total_tackles += 1
	_slide_tackles += 1
	_last_tackle_type = "SLIDE"
	if _scuff_manager != null:
		_scuff_manager.spawn_slide_scuff(start_pos, end_pos, dir_xz, 0.60)
	if _impact_vfx != null:
		_impact_vfx.play_slide_turf_spray(start_pos, dir_xz)
	if _audio_manager != null:
		_audio_manager.play_turf_slide(start_pos)
	tackle_executed.emit("SLIDE", actor_name, start_pos)


func notify_ai_standing_tackle(actor_name: String, world_pos: Vector3) -> void:
	_total_tackles += 1
	_standing_tackles += 1
	_last_tackle_type = "STANDING"
	tackle_executed.emit("STANDING", actor_name, world_pos)


func notify_ai_tackle_intercept(tackle_type: String, actor_name: String, ball_pos: Vector3) -> void:
	_resolve_if_missing()
	_intercept_count += 1
	if _audio_manager != null:
		_audio_manager.play_tackle_intercept(ball_pos)
	tackle_intercepted.emit(tackle_type, actor_name, ball_pos)


func _resolve_if_missing() -> void:
	if _scuff_manager == null or _audio_manager == null or _impact_vfx == null:
		_resolve_references()


func get_total_tackles() -> int:
	return _total_tackles


func get_slide_tackles() -> int:
	return _slide_tackles


func get_standing_tackles() -> int:
	return _standing_tackles


func get_intercept_count() -> int:
	return _intercept_count


func get_last_tackle_type() -> String:
	return _last_tackle_type
