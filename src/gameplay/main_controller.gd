class_name MainController
extends Node3D
## Root gameplay coordinator wiring player, ball, camera, shooting, VFX, goals, and hybrid HUD via decoupled signals.

signal goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float)

@onready var _player: PlayerController = $Player as PlayerController
@onready var _ball: SoccerBall = $SoccerBall as SoccerBall
@onready var _camera: FollowCamera = $FollowCamera as FollowCamera
@onready var _shot_controller: ShotController = $ShotController as ShotController
@onready var _aerial_controller: AerialController = $AerialController as AerialController
@onready var _trajectory_arc: TrajectoryArc3D = $TrajectoryArc3D as TrajectoryArc3D
@onready var _ball_trail: BallTrail3D = $BallTrail3D as BallTrail3D
@onready var _kick_impact_vfx: KickImpactVFX = $KickImpactVFX as KickImpactVFX
@onready var _aerial_shockwave_vfx: AerialShockwaveVFX = $AerialShockwaveVFX as AerialShockwaveVFX
@onready var _hud: TouchControls = $TouchControls as TouchControls

var _last_aerial_style_tag: String = ""
var _last_aerial_style_timer: float = 0.0


func _ready() -> void:
	if _player != null:
		if _camera != null:
			_player.set_camera_rig(_camera)
		if _ball != null:
			_player.set_ball(_ball)

	if _camera != null:
		if _player != null:
			_camera.set_target(_player)
		if _ball != null:
			_camera.set_ball(_ball)

	if _shot_controller != null:
		_shot_controller.set_references(_player, _ball, _camera, _trajectory_arc)
		if _aerial_controller != null:
			_shot_controller.set_aerial_controller(_aerial_controller)

	if _aerial_controller != null:
		_aerial_controller.set_references(_player, _ball, _camera, _shot_controller)

	if _ball_trail != null:
		_ball_trail.set_ball(_ball)
		_ball_trail.set_camera_rig(_camera)

	if _hud != null:
		_hud.set_world_references(_player, _camera)

	# Player -> Camera & HUD
	if _player != null and _camera != null:
		_player.movement_state_changed.connect(_camera.on_player_movement_state)

	if _player != null and _hud != null:
		_player.movement_state_changed.connect(_hud.on_player_movement_state)
		_player.dribble_state_changed.connect(_hud.on_player_dribble_state)
		_player.ball_reset_requested.connect(_on_reset_ball_requested)

	# Ball -> Camera impact game feel
	if _ball != null and _camera != null:
		_ball.kicked.connect(_camera.on_ball_kicked)

	# ShotController <-> HUD & VFX
	if _shot_controller != null:
		if _hud != null:
			_shot_controller.charge_started.connect(_hud.on_shot_charge_started)
			_shot_controller.charge_updated.connect(_hud.on_shot_charge_updated)
			_shot_controller.charge_cancelled.connect(_hud.on_shot_charge_ended)
			_shot_controller.shot_executed.connect(_hud.on_shot_charge_ended)
			_shot_controller.height_changed.connect(_hud.on_height_synced)
			_shot_controller.spin_changed.connect(_hud.on_spin_synced)

			_hud.shoot_charge_pressed.connect(_shot_controller.on_touch_shoot_pressed)
			_hud.shoot_charge_released.connect(_shot_controller.on_touch_shoot_released)
			_hud.height_changed.connect(_shot_controller.set_height_ratio)
			_hud.spin_changed.connect(_shot_controller.set_spin_vector)

			_hud.on_height_synced(_shot_controller.get_height_ratio())
			_hud.on_spin_synced(_shot_controller.get_spin_vector())

		_shot_controller.shot_executed.connect(_on_shot_executed_vfx)

	# AerialController <-> HUD, VFX & Camera
	if _aerial_controller != null:
		_aerial_controller.aerial_strike_connected.connect(_on_aerial_strike_connected)
		if _hud != null:
			_aerial_controller.aerial_window_changed.connect(_hud.on_aerial_window_changed)
			_hud.aerial_action_pressed.connect(_aerial_controller.on_touch_aerial_pressed)

	# HUD -> Camera & Reset
	if _hud != null and _camera != null:
		_hud.camera_drag_delta.connect(_camera.apply_look_delta)

	if _hud != null:
		_hud.reset_ball_pressed.connect(_on_reset_ball_requested)

	# Connect stadium goal triggers (GoalNetDamper on Trigger layer)
	_connect_goal_triggers()


func _process(delta: float) -> void:
	if _last_aerial_style_timer > 0.0:
		_last_aerial_style_timer = maxf(0.0, _last_aerial_style_timer - delta)
		if _last_aerial_style_timer <= 0.0:
			_last_aerial_style_tag = ""


func _connect_goal_triggers() -> void:
	var triggers: Array[Node] = get_tree().get_nodes_in_group("goal_trigger")
	for node: Node in triggers:
		if node is GoalNetDamper:
			var damper: GoalNetDamper = node as GoalNetDamper
			if not damper.goal_scored.is_connected(_on_goal_scored):
				damper.goal_scored.connect(_on_goal_scored)


func _on_shot_executed_vfx(power_ratio: float, launch_velocity: Vector3, _spin_vector: Vector3, impact_position: Vector3) -> void:
	_last_aerial_style_tag = ""
	_last_aerial_style_timer = 0.0
	if _kick_impact_vfx != null:
		_kick_impact_vfx.play_impact(impact_position, launch_velocity, power_ratio)


func _on_aerial_strike_connected(
	mode_name: String,
	impact_position: Vector3,
	launch_velocity: Vector3,
	_spin_vector: Vector3,
	_contact_height: float
) -> void:
	_last_aerial_style_tag = mode_name
	_last_aerial_style_timer = 5.5
	if _aerial_shockwave_vfx != null:
		_aerial_shockwave_vfx.play_aerial_impact(mode_name, impact_position, launch_velocity)
	if _ball_trail != null:
		_ball_trail.trigger_aerial_boost(1.25)
	if _camera != null:
		_camera.on_aerial_kicked(mode_name, 1.0, impact_position)


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	var style_tag: String = _last_aerial_style_tag if _last_aerial_style_timer > 0.0 else ""
	if _hud != null:
		_hud.show_goal_banner(goal_id, impact_position, speed_kmh, style_tag)
	if _camera != null:
		_camera.on_goal_scored(goal_id, impact_position, speed_kmh)
	goal_scored.emit(goal_id, impact_position, speed_kmh)


func _on_reset_ball_requested() -> void:
	_last_aerial_style_tag = ""
	_last_aerial_style_timer = 0.0
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	if _ball == null:
		return
	var reset_pos: Vector3 = Vector3(0.0, _ball.get_radius() + 0.04, 0.0)
	if _player != null:
		var fwd: Vector3 = _player.get_facing_direction()
		var candidate: Vector3 = _player.global_position + fwd * 1.45
		candidate.x = clampf(candidate.x, -26.0, 26.0)
		candidate.z = clampf(candidate.z, -40.0, 40.0)
		candidate.y = _ball.get_radius() + 0.04
		reset_pos = candidate
	_ball.reset_ball(reset_pos)


func get_player() -> PlayerController:
	return _player


func get_ball() -> SoccerBall:
	return _ball


func get_camera() -> FollowCamera:
	return _camera


func get_hud() -> TouchControls:
	return _hud


func get_shot_controller() -> ShotController:
	return _shot_controller


func get_aerial_controller() -> AerialController:
	return _aerial_controller


func get_trajectory_arc() -> TrajectoryArc3D:
	return _trajectory_arc


func get_ball_trail() -> BallTrail3D:
	return _ball_trail


func get_aerial_shockwave_vfx() -> AerialShockwaveVFX:
	return _aerial_shockwave_vfx
