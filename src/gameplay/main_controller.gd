class_name MainController
extends Node3D
## Root gameplay coordinator wiring player, ball, dynamic camera, and hybrid HUD via decoupled signals.

@onready var _player: PlayerController = $Player as PlayerController
@onready var _ball: SoccerBall = $SoccerBall as SoccerBall
@onready var _camera: FollowCamera = $FollowCamera as FollowCamera
@onready var _hud: TouchControls = $TouchControls as TouchControls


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

	if _player != null and _camera != null:
		_player.movement_state_changed.connect(_camera.on_player_movement_state)

	if _player != null and _hud != null:
		_player.movement_state_changed.connect(_hud.on_player_movement_state)
		_player.dribble_state_changed.connect(_hud.on_player_dribble_state)
		_player.ball_reset_requested.connect(_on_reset_ball_requested)

	if _hud != null and _camera != null:
		_hud.camera_drag_delta.connect(_camera.apply_look_delta)

	if _hud != null:
		_hud.reset_ball_pressed.connect(_on_reset_ball_requested)


func _on_reset_ball_requested() -> void:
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
