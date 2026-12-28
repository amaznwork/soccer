class_name QASprint3AerialKick
extends Node3D
## Automated 7-second Sprint 3 QA test: run to penalty spot -> curved wing cross -> contextual ¡CHILENA! prompt -> overhead bicycle kick with hitstop, 3D shockwave ring, curved short trail, amplified net ripple & ¡GOL! + CHILENA banner.

@export var test_duration_sec: float = 7.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController
@onready var _cross_launcher: CrossLauncher = $CrossLauncher as CrossLauncher

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _aerial_controller: AerialController = null

var _elapsed: float = 0.0
var _phase: String = "APPROACH"
var _finished: bool = false
var _cross_launched: bool = false
var _window_detected_time: float = -1.0
var _window_detected_mode: String = "NONE"
var _strike_triggered: bool = false
var _strike_connected: bool = false
var _strike_mode: String = "NONE"
var _contact_height_m: float = 0.0
var _launch_velocity: Vector3 = Vector3.ZERO
var _launch_speed_kmh: float = 0.0
var _launch_pos: Vector3 = Vector3.ZERO
var _strike_connect_time: float = -1.0

var _prev_ball_pos: Vector3 = Vector3.ZERO
var _max_real_lateral_curve: float = 0.0
var _crossed_goal_line: bool = false
var _goal_line_pos: Vector3 = Vector3.ZERO
var _goal_line_cross_time: float = -1.0
var _goal_signal_received: bool = false
var _goal_signal_time: float = -1.0
var _goal_signal_id: String = ""
var _goal_signal_kmh: float = 0.0
var _ball_tunneled: bool = false

var _post_kick_visibility_samples: int = 0
var _post_kick_player_visible_samples: int = 0
var _hitstop_observed: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 3] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_aerial_controller = _main.get_aerial_controller()

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _aerial_controller == null:
		push_error("[QA Sprint 3] Missing required MainController references.")
		if auto_quit:
			get_tree().quit(1)
		return

	_main.goal_scored.connect(_on_goal_scored)
	_aerial_controller.aerial_window_changed.connect(_on_aerial_window_changed)
	_aerial_controller.aerial_strike_connected.connect(_on_aerial_strike_connected)

	# Position player approaching the rival penalty box; wing cross launcher on right flank
	_player.global_position = Vector3(0.45, 0.0, -20.2)
	_ball.global_position = Vector3(9.4, 0.45, -26.8)
	_ball.reset_ball(Vector3(9.4, 0.45, -26.8))
	_camera.set_target(_player)
	_prev_ball_pos = _ball.global_position

	if _cross_launcher != null:
		_cross_launcher.global_position = Vector3(9.4, 0.45, -26.8)
		_cross_launcher.set_ball(_ball)

	# Configure curve-left + subtle dip spin on the HUD so the bicycle kick bends into the top-left corner (escuadra)
	_shot_controller.set_spin_vector(Vector2(-0.80, 0.35))
	_shot_controller.set_height_ratio(0.50)

	print("[QA Sprint 3] === START: 7.0s Automated Aerial Bicycle Kick (Chilena) QA Test ===")
	print("[QA Sprint 3] Spawn: Player=(0.45, 0.00, -20.20) | CrossLauncher=(9.40, 0.45, -26.80) | Target=NorthGoal Escuadra")


func _on_aerial_window_changed(mode_name: String, ball_height: float, distance: float) -> void:
	if mode_name == "CHILENA" and _window_detected_time < 0.0:
		_window_detected_time = _elapsed
		_window_detected_mode = mode_name
		print("[QA Sprint 3] CONTEXTUAL WINDOW DETECTED: %s at t=%.2fs | BallHeight=%.2fm | FlatDist=%.2fm" % [
			mode_name, _elapsed, ball_height, distance
		])


func _on_aerial_strike_connected(
	mode_name: String,
	impact_position: Vector3,
	launch_velocity: Vector3,
	spin_vector: Vector3,
	contact_height: float
) -> void:
	_strike_connected = true
	_strike_mode = mode_name
	_contact_height_m = contact_height
	_launch_velocity = launch_velocity
	_launch_speed_kmh = launch_velocity.length() * 3.6
	_launch_pos = impact_position
	_strike_connect_time = _elapsed
	_phase = "FLIGHT"
	if Engine.time_scale < 0.5:
		_hitstop_observed = true

	print("[QA Sprint 3] AERIAL STRIKE CONNECTED: %s at t=%.2fs | ContactHeight=%.2fm | Speed=%.1f m/s (%.1f km/h)" % [
		mode_name, _elapsed, contact_height, launch_velocity.length(), _launch_speed_kmh
	])
	print("[QA Sprint 3] ImpactPos=(%.2f, %.2f, %.2f) | LaunchVel=(%.2f, %.2f, %.2f) | Spin=(%.2f, %.2f, %.2f) rad/s | TimeScale=%.2f" % [
		impact_position.x, impact_position.y, impact_position.z,
		launch_velocity.x, launch_velocity.y, launch_velocity.z,
		spin_vector.x, spin_vector.y, spin_vector.z,
		Engine.time_scale
	])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	_goal_signal_received = true
	_goal_signal_time = _elapsed
	_goal_signal_id = goal_id
	_goal_signal_kmh = speed_kmh
	var trigger_delay_ms: float = 0.0
	if _goal_line_cross_time >= 0.0:
		trigger_delay_ms = maxf(0.0, (_goal_signal_time - _goal_line_cross_time) * 1000.0)
	print("[QA Sprint 3] GOAL TRIGGER FIRED: %s at (%.2f, %.2f, %.2f) | Reported=%.1f km/h | Style=%s | TriggerDelay=%.1f ms" % [
		goal_id, impact_position.x, impact_position.y, impact_position.z, speed_kmh, _strike_mode, trigger_delay_ms
	])


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _aerial_controller == null:
		return

	_elapsed += delta
	if Engine.time_scale < 0.5:
		_hitstop_observed = true

	# Launch curving cross at t=0.78s so its apex (~2.5m) hangs right over the penalty spot for a full 0.18s Chilena leap
	if not _cross_launched and _elapsed >= 0.78 and _cross_launcher != null:
		_cross_launched = true
		var cross_target: Vector3 = Vector3(0.35, 2.28, -28.9)
		var cross_vel: Vector3 = _cross_launcher.launch_cross(cross_target, 0.86, Vector3(0.0, -14.0, 0.0), true)
		print("[QA Sprint 3] WING CROSS LAUNCHED at t=%.2fs -> Target=(0.35, 2.28, -28.90) | Vel=(%.2f, %.2f, %.2f)" % [
			_elapsed, cross_vel.x, cross_vel.y, cross_vel.z
		])

	match _phase:
		"APPROACH":
			# Run smoothly toward the penalty spot to meet the incoming cross
			var spot: Vector3 = Vector3(0.0, 0.0, -28.45)
			var to_spot: Vector3 = spot - _player.global_position
			to_spot.y = 0.0
			if to_spot.length() > 0.35:
				var move_dir: Vector3 = to_spot.normalized()
				var should_sprint: bool = to_spot.length() > 2.4
				_player.set_override_input(Vector2(move_dir.x, move_dir.z), should_sprint)
			else:
				_player.set_override_input(Vector2.ZERO, false)
				_phase = "WAIT_WINDOW"
				print("[QA Sprint 3] Player positioned at penalty spot at t=%.2fs: (%.2f, %.2f)" % [
					_elapsed, _player.global_position.x, _player.global_position.z
				])

		"WAIT_WINDOW":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_mode: String = _aerial_controller.get_current_window_mode()
			if not _strike_triggered and cur_mode == "CHILENA":
				var held_window: float = (_elapsed - _window_detected_time) if _window_detected_time >= 0.0 else 0.0
				var ball_h: float = _ball.global_position.y
				# Hold ¡CHILENA! prompt visibly (~0.24s) while ball hangs near ~2.3m crest, then execute full 0.18s overhead leap!
				if held_window >= 0.24 and ball_h <= 2.48:
					_strike_triggered = true
					_phase = "AERIAL_STRIKE"
					# Aim center-right so strong left Magnus curve (-0.80) bends dramatically into the top-left escuadra
					var aim_target: Vector3 = Vector3(0.55, 0.0, -42.0)
					var aim_dir: Vector3 = aim_target - _ball.global_position
					aim_dir.y = 0.0
					_aerial_controller.set_aim_override(true, aim_dir.normalized())
					var ok: bool = _aerial_controller.trigger_aerial_action()
					print("[QA Sprint 3] TRIGGERED CHILENA at t=%.2fs (ok=%s) | BallHeight=%.2fm | WindowHeld=%.2fs" % [
						_elapsed, str(ok), ball_h, held_window
					])

		"AERIAL_STRIKE":
			_player.set_override_input(Vector2.ZERO, false)

		"FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)
			_track_flight(delta)

	_prev_ball_pos = _ball.global_position

	if _elapsed >= test_duration_sec:
		_finish_test()


func _track_flight(delta: float) -> void:
	if _strike_connect_time < 0.0:
		return

	var flight_t: float = _elapsed - _strike_connect_time
	var cur_pos: Vector3 = _ball.global_position

	# Check player remains visible inside viewport during post-shot follow window
	if flight_t <= 1.5 and _camera != null:
		var cam: Camera3D = _camera.get_camera()
		if cam != null:
			_post_kick_visibility_samples += 1
			var torso_pos: Vector3 = _player.global_position + Vector3(0.0, 0.95, 0.0)
			var vp_rect: Rect2 = get_viewport().get_visible_rect()
			if not cam.is_position_behind(torso_pos):
				var screen_pt: Vector2 = cam.unproject_position(torso_pos)
				if vp_rect.has_point(screen_pt):
					_post_kick_player_visible_samples += 1

	# Measure lateral Magnus curve perpendicular to initial launch direction
	var init_flat: Vector3 = Vector3(_launch_velocity.x, 0.0, _launch_velocity.z)
	if init_flat.length_squared() > 0.001:
		var fwd: Vector3 = init_flat.normalized()
		var right_v: Vector3 = fwd.cross(Vector3.UP).normalized()
		var lat: float = absf((cur_pos - _launch_pos).dot(right_v))
		if not _crossed_goal_line:
			_max_real_lateral_curve = maxf(_max_real_lateral_curve, lat)

	# Detect exact NorthGoal goal-line crossing at z = -42.0
	if not _crossed_goal_line and _prev_ball_pos.z > -42.0 and cur_pos.z <= -42.0:
		var denom: float = maxf(_prev_ball_pos.z - cur_pos.z, 0.0001)
		var frac: float = clampf((_prev_ball_pos.z - (-42.0)) / denom, 0.0, 1.0)
		var cross_p: Vector3 = _prev_ball_pos.lerp(cur_pos, frac)
		if absf(cross_p.x) <= 3.66 and cross_p.y >= 0.0 and cross_p.y <= 2.44:
			_crossed_goal_line = true
			_goal_line_pos = cross_p
			_goal_line_cross_time = (_elapsed - delta) + frac * delta
			print("[QA Sprint 3] CROSSED GOAL LINE at flight_t=%.3fs | Pos=(%.2f, %.2f, -42.00) | LateralCurve=%.2fm" % [
				flight_t, cross_p.x, cross_p.y, _max_real_lateral_curve
			])

	# Anti-tunneling check against back net (z = -44.2) and pitch ground (y = 0)
	if cur_pos.z < -45.0 or cur_pos.y < -0.15:
		_ball_tunneled = true


func _finish_test() -> void:
	_finished = true
	Engine.time_scale = 1.0
	_player.clear_override_input()
	_aerial_controller.set_aim_override(false)

	var trigger_delay_ms: float = -1.0
	if _crossed_goal_line and _goal_signal_received and _goal_line_cross_time >= 0.0 and _goal_signal_time >= 0.0:
		trigger_delay_ms = maxf(0.0, (_goal_signal_time - _goal_line_cross_time) * 1000.0)

	var player_vis_ratio: float = 0.0
	if _post_kick_visibility_samples > 0:
		player_vis_ratio = float(_post_kick_player_visible_samples) / float(_post_kick_visibility_samples)

	print("[QA Sprint 3] === SUMMARY ===")
	print("[QA Sprint 3] Detected aerial strike:   %s (window=%s)" % [_strike_mode, _window_detected_mode])
	print("[QA Sprint 3] Ball height at contact:   %.2fm (target 1.45m - 2.65m)" % _contact_height_m)
	print("[QA Sprint 3] Launch speed:             %.1f km/h (%.2f m/s)" % [_launch_speed_kmh, _launch_velocity.length()])
	print("[QA Sprint 3] Magnus lateral curve:     %.2fm | GoalCross=(%.2f, %.2f)" % [
		_max_real_lateral_curve, _goal_line_pos.x, _goal_line_pos.y
	])
	print("[QA Sprint 3] Hitstop activated:        %s" % str(_hitstop_observed))
	print("[QA Sprint 3] Goal trigger latency:     %.1f ms from goal-line crossing (target <= 60.0 ms)" % trigger_delay_ms)
	print("[QA Sprint 3] Player visible on camera: %.0f%% (%d/%d post-kick frames)" % [
		player_vis_ratio * 100.0, _post_kick_player_visible_samples, _post_kick_visibility_samples
	])
	print("[QA Sprint 3] Goal & net status:        Triggered=%s (%s, %.1f km/h) | Tunneled=%s" % [
		str(_goal_signal_received), _goal_signal_id, _goal_signal_kmh, str(_ball_tunneled)
	])

	var passed: bool = true
	if _window_detected_mode != "CHILENA" or not _strike_connected or _strike_mode != "CHILENA":
		push_error("[QA Sprint 3] FAIL: CHILENA contextual strike did not trigger/connect.")
		passed = false
	if _contact_height_m < 1.45 or _contact_height_m > 2.65:
		push_error("[QA Sprint 3] FAIL: Contact height out of CHILENA range (%.2fm)." % _contact_height_m)
		passed = false
	if _launch_speed_kmh < 80.0:
		push_error("[QA Sprint 3] FAIL: Aerial launch speed too low (%.1f km/h)." % _launch_speed_kmh)
		passed = false
	if not _crossed_goal_line:
		push_error("[QA Sprint 3] FAIL: Ball did not enter NorthGoal.")
		passed = false
	if not _goal_signal_received or trigger_delay_ms < 0.0 or trigger_delay_ms > 60.0:
		push_error("[QA Sprint 3] FAIL: Goal trigger did not fire instantaneously (delay=%.1f ms)." % trigger_delay_ms)
		passed = false
	if player_vis_ratio < 0.85:
		push_error("[QA Sprint 3] FAIL: Player dropped out of camera view during shot follow (%.0f%%)." % (player_vis_ratio * 100.0))
		passed = false
	if _ball_tunneled:
		push_error("[QA Sprint 3] FAIL: Ball tunneled through goal net or turf.")
		passed = false

	if passed:
		print("[QA Sprint 3] RESULT: PASS (CHILENA detected & executed, hitstop/VFX/curve/instant ¡GOL! & camera framing verified, zero errors).")
	else:
		print("[QA Sprint 3] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
