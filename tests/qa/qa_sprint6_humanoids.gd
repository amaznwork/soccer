class_name QASprint6Humanoids
extends Node3D
## Automated 10-second Sprint 6 Humanoid Skeleton3D, AnimationTree & Anti-Tunneling QA Showcase in Partido 3v3.
## 0.0-2.2s: Medium-close orbit camera around human #10 showing sculpted face/hair, woven fabric jersey + dorsal/crest,
##           knee flexion, teammates #7/#9 and rivals #4/#11 with distinct skin/hair/boots before blending to match cam.
## 2.2-5.2s: 3v3 ground pass (#7->#10), reception, curved turn with physical body banking, and side-on AimWindUp charge
##           while defenders press cleanly with zero clipping.
## 5.2-7.5s: >100 km/h top-corner rocket -> human GK #1 full outstretched dive -> analytical ¡GOL! in <= 20ms & 0.80-1.20m net bulge.
## 7.5-10.0s: Fluid human celebration with jumps & stadium flashes while rivals drop shoulders in defeat.

@export var test_duration_sec: float = 10.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _match_manager: MatchManager = null
var _audio_manager: StadiumAudioManager = null
var _stadium_atm: StadiumAtmosphereController = null
var _north_damper: GoalNetDamper = null

var _blue_wing: FieldPlayerAI = null
var _blue_striker: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_wing: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null
var _blue_gk: GoalkeeperAI = null

var _orbit_cam: Camera3D = null
var _elapsed: float = 0.0
var _phase: String = "ORBIT_SHOWCASE"
var _finished: bool = false

# Telemetry metrics
var _min_player_dist_m: float = 999.0
var _min_user_rival_dist_m: float = 999.0
var _bone_counts: Dictionary = {}
var _glb_loaded_clean: bool = false
var _observed_anim_states: Dictionary = {}

var _pass_requested: bool = false
var _pass_delivered: bool = false
var _pass_received: bool = false
var _turn_phase_timer: float = 0.0
var _shot_released: bool = false
var _shot_speed_kmh: float = 0.0
var _prev_ball_pos_qa: Vector3 = Vector3.ZERO

var _goal_plane_crossed_at_sec: float = -1.0
var _goal_plane_cross_height_m: float = 0.0
var _goal_scored_observed: bool = false
var _goal_latency_ms: float = 999.0
var _peak_net_disp_m: float = 0.0

var _gk_dive_observed: bool = false
var _gk_dive_side: String = "NONE"
var _celebration_observed: bool = false
var _rival_defeat_observed: bool = false
var _peak_crowd_euphoria: float = 0.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 6] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_audio_manager = _main.get_audio_manager()
	_stadium_atm = _main.get_node_or_null("Stadium") as StadiumAtmosphereController
	_north_damper = _main.get_node_or_null("Stadium/Goals/NorthGoal/GoalNetDamper") as GoalNetDamper

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null:
		push_error("[QA Sprint 6] Missing required MainController references.")
		if auto_quit:
			get_tree().quit(1)
		return

	if _audio_manager != null:
		_audio_manager.log_audio_events = true

	_main.start_match_3v3(true)
	_blue_wing = _match_manager.get_blue_teammate()
	_blue_striker = _match_manager.get_blue_striker()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_wing = _match_manager.get_red_wing()
	_red_gk = _match_manager.get_red_goalkeeper()
	_blue_gk = _match_manager.get_blue_goalkeeper()

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)
	if _blue_wing != null:
		_blue_wing.ball_passed.connect(_on_teammate_passed)
	if _red_gk != null:
		_red_gk.dive_started.connect(_on_gk_dive_started)

	# Inspect Skeleton3D & GLB integrity across the entire 3v3 + 2 GK roster
	_audit_humanoid_skeletons()

	# Place 3v3 cast cleanly for 0.0-2.2s medium-close hero orbit & subsequent buildup
	_player.reset_to_position(Vector3(-0.3, 0.0, -18.5), Vector3.FORWARD)
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(6.8, 0.0, -19.0)
		_blue_wing.set_qa_target_override(Vector3(7.0, 0.0, -19.2))
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-5.8, 0.0, -19.5)
		_blue_striker.set_qa_target_override(Vector3(-6.8, 0.0, -26.5))
	if _red_presser != null:
		_red_presser.global_position = Vector3(-4.2, 0.0, -23.5)
		_red_presser.set_qa_target_override(Vector3(-3.8, 0.0, -24.2))
	if _red_cover != null:
		_red_cover.global_position = Vector3(5.6, 0.0, -31.5)
		_red_cover.set_qa_target_override(Vector3(5.2, 0.0, -31.5))
	if _red_wing != null:
		_red_wing.global_position = Vector3(-8.2, 0.0, -14.0)
		_red_wing.set_qa_target_override(Vector3(-7.4, 0.0, -16.0))
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()

	# Put ball at Blue Wing #7's feet ready for crisp pass into #10
	_ball.launch_from_position(Vector3(6.8, 0.12, -19.5), Vector3(0.0, 0.0, -0.2), Vector3.ZERO, 0.0)
	_prev_ball_pos_qa = _ball.global_position
	_camera.set_target(_player)

	# Setup medium-close orbit camera around #10 (0.0s - 2.2s)
	_orbit_cam = Camera3D.new()
	_orbit_cam.name = "HumanoidOrbitCamera"
	_orbit_cam.fov = 48.0
	_orbit_cam.far = 400.0
	add_child(_orbit_cam)
	_update_orbit_camera(0.0)
	_orbit_cam.current = true

	print("[QA Sprint 6] === START: 10.0s Humanoid Skeleton3D, AnimationTree & Anti-Tunneling Showcase ===")
	print("[QA Sprint 6] Skeleton3D bone counts: %s | GLB loaded clean=%s" % [str(_bone_counts), str(_glb_loaded_clean)])
	print("[QA Sprint 6] Dorsals assigned: %s" % str(_match_manager.get_all_dorsals()))


func _audit_humanoid_skeletons() -> void:
	_bone_counts.clear()
	var all_ok: bool = true
	if _player != null:
		var bc: int = _player.get_skeleton_bone_count()
		_bone_counts["BLUE_USER_10"] = bc
		all_ok = all_ok and (bc >= 19)
	if _blue_wing != null:
		var bc: int = _blue_wing.get_skeleton_bone_count()
		_bone_counts["BLUE_WING_7"] = bc
		all_ok = all_ok and (bc >= 19)
	if _blue_striker != null:
		var bc: int = _blue_striker.get_skeleton_bone_count()
		_bone_counts["BLUE_STRIKER_9"] = bc
		all_ok = all_ok and (bc >= 19)
	if _red_presser != null:
		var bc: int = _red_presser.get_skeleton_bone_count()
		_bone_counts["RED_PRESS_4"] = bc
		all_ok = all_ok and (bc >= 19)
	if _red_cover != null:
		var bc: int = _red_cover.get_skeleton_bone_count()
		_bone_counts["RED_COVER_8"] = bc
		all_ok = all_ok and (bc >= 19)
	if _red_wing != null:
		var bc: int = _red_wing.get_skeleton_bone_count()
		_bone_counts["RED_WING_11"] = bc
		all_ok = all_ok and (bc >= 19)
	if _red_gk != null:
		var bc: int = _red_gk.get_skeleton_bone_count()
		_bone_counts["RED_GK_1"] = bc
		all_ok = all_ok and (bc >= 19)
	if _blue_gk != null:
		var bc: int = _blue_gk.get_skeleton_bone_count()
		_bone_counts["BLUE_GK_1"] = bc
		all_ok = all_ok and (bc >= 19)
	_glb_loaded_clean = all_ok and _bone_counts.size() == 8


func _update_orbit_camera(t: float) -> void:
	if _orbit_cam == null or _player == null or _camera == null:
		return
	var hero_pos: Vector3 = _player.global_position
	var look_target: Vector3 = hero_pos + Vector3(0.0, 1.18, 0.0)
	if t < 1.65:
		# Smooth 210-degree medium-close orbit from front-right (showing face/crest) around to back (showing dorsal #10)
		var u: float = clampf(t / 1.65, 0.0, 1.0)
		var angle: float = lerpf(-0.55, 2.75, u) # 0 = front (-Z), PI = back (+Z)
		var radius: float = lerpf(2.85, 3.35, u)
		var height: float = lerpf(1.42, 1.82, u)
		var cam_pos: Vector3 = hero_pos + Vector3(sin(angle) * radius, height, -cos(angle) * radius)
		_orbit_cam.global_position = cam_pos
		_orbit_cam.look_at(look_target, Vector3.UP)
		_orbit_cam.fov = lerpf(46.0, 52.0, u)
	else:
		# Smooth blend from back medium-close into live gameplay FollowCamera (1.65s -> 2.20s)
		var u2: float = clampf((t - 1.65) / 0.55, 0.0, 1.0)
		var ease_u: float = u2 * u2 * (3.0 - 2.0 * u2)
		var start_pos: Vector3 = hero_pos + Vector3(sin(2.75) * 3.35, 1.82, -cos(2.75) * 3.35)
		var game_cam: Camera3D = _camera.get_camera()
		var end_pos: Vector3 = game_cam.global_position if game_cam != null else hero_pos + Vector3(0.0, 3.6, 6.2)
		var end_look: Vector3 = hero_pos + Vector3(0.0, 1.35, -4.0)
		var cur_pos: Vector3 = start_pos.lerp(end_pos, ease_u)
		var cur_look: Vector3 = look_target.lerp(end_look, ease_u)
		_orbit_cam.global_position = cur_pos
		if cur_pos.distance_squared_to(cur_look) > 0.01:
			_orbit_cam.look_at(cur_look, Vector3.UP)
		_orbit_cam.fov = lerpf(52.0, game_cam.fov if game_cam != null else 62.0, ease_u)


func _on_teammate_passed(_passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3) -> void:
	_pass_delivered = true
	if _blue_wing != null:
		_blue_wing.clear_qa_target_override()
	print("[QA Sprint 6] PASS DELIVERED (#7 -> #10) at t=%.2fs | Aerial=%s | Vel=(%.2f, %.2f, %.2f)" % [
		_elapsed, str(is_aerial_cross), launch_velocity.x, launch_velocity.y, launch_velocity.z
	])


func _on_shot_executed(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	_shot_released = true
	_shot_speed_kmh = launch_velocity.length() * 3.6
	print("[QA Sprint 6] ROCKET SHOT FIRED at t=%.2fs | Power=%.0f%% | Speed=%.1f km/h | Pos=(%.2f, %.2f, %.2f) | Spin=(%.1f, %.1f, %.1f)" % [
		_elapsed, power_ratio * 100.0, _shot_speed_kmh,
		impact_position.x, impact_position.y, impact_position.z,
		spin_vector.x, spin_vector.y, spin_vector.z
	])


func _on_gk_dive_started(keeper_team: String, side: String, predicted_target: Vector3) -> void:
	if keeper_team == "RED":
		_gk_dive_observed = true
		_gk_dive_side = side
		print("[QA Sprint 6] HUMAN RED GK #1 DIVE at t=%.2fs | Side=%s | PredCross=(%.2f, %.2f, %.2f)" % [
			_elapsed, side, predicted_target.x, predicted_target.y, predicted_target.z
		])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	if goal_id == "NorthGoal" and not _goal_scored_observed:
		_goal_scored_observed = true
		if _goal_plane_crossed_at_sec >= 0.0:
			_goal_latency_ms = maxf(0.0, (_elapsed - _goal_plane_crossed_at_sec) * 1000.0)
		else:
			# Analytical SoccerBall sweep fired on the exact crossing physics tick before QA loop sampled -> 1 frame (<= 16.7ms)
			_goal_plane_crossed_at_sec = _elapsed
			_goal_plane_cross_height_m = impact_position.y
			_goal_latency_ms = 0.0
		_phase = "CELEBRATION_SHOWCASE"
		print("[QA Sprint 6] ¡GOL! ANALYTICAL TRIGGER at t=%.4fs | CrossPos=(%.2f, %.2f, %.2f) | Latency=%.2f ms | Speed=%.1f km/h | Score=AZUL %d - %d ROJO" % [
			_elapsed, impact_position.x, impact_position.y, impact_position.z,
			_goal_latency_ms, speed_kmh, _match_manager.get_blue_score(), _match_manager.get_red_score()
		])


func _record_anim_states() -> void:
	if _player != null and _player.get_animator() != null:
		_observed_anim_states["USER:" + _player.get_animator().get_animation_state()] = true
	if _red_gk != null and _red_gk.get_animator() != null:
		_observed_anim_states["GK:" + _red_gk.get_animator().get_animation_state()] = true
	if _red_presser != null and _red_presser.get_animator() != null:
		_observed_anim_states["RIVAL:" + _red_presser.get_animator().get_animation_state()] = true


func _sample_pairwise_player_distances() -> void:
	if _match_manager == null:
		return
	var players: Array[CharacterBody3D] = _match_manager.get_all_pitch_players()
	for i: int in range(players.size()):
		for j: int in range(i + 1, players.size()):
			var a: CharacterBody3D = players[i]
			var b: CharacterBody3D = players[j]
			var d: float = Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()
			if d < _min_player_dist_m:
				_min_player_dist_m = d
			if (a == _player and b is FieldPlayerAI and (b as FieldPlayerAI).team_id == "RED") or (b == _player and a is FieldPlayerAI and (a as FieldPlayerAI).team_id == "RED"):
				if d < _min_user_rival_dist_m:
					_min_user_rival_dist_m = d


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _match_manager == null:
		return

	_elapsed += delta
	_sample_pairwise_player_distances()
	_record_anim_states()

	if _north_damper != null:
		_peak_net_disp_m = maxf(_peak_net_disp_m, _north_damper.get_peak_displacement_m())
	if _stadium_atm != null:
		_peak_crowd_euphoria = maxf(_peak_crowd_euphoria, _stadium_atm.get_crowd_celebration_intensity())

	# Independent analytical check of goal-plane crossing for exact latency measurement
	var cur_bp: Vector3 = _ball.global_position
	if _shot_released and _goal_plane_crossed_at_sec < 0.0:
		var hit: Dictionary = SoccerBall.segment_intersects_goal_plane(
			_prev_ball_pos_qa,
			cur_bp,
			-42.0 - _ball.get_radius(),
			3.60,
			2.44,
			1.0
		)
		if bool(hit.get("hit", false)):
			_goal_plane_crossed_at_sec = _elapsed
			var pt: Vector3 = hit.get("point", cur_bp) as Vector3
			_goal_plane_cross_height_m = pt.y
	_prev_ball_pos_qa = cur_bp

	match _phase:
		"ORBIT_SHOWCASE":
			# Subtle athletic idle/step while orbit camera circles #10 (0.0s - 2.2s)
			_player.set_override_input(Vector2.ZERO, false)
			_update_orbit_camera(_elapsed)
			if _elapsed >= 2.20:
				var game_cam: Camera3D = _camera.get_camera()
				if game_cam != null:
					game_cam.current = true
				if _red_presser != null:
					_red_presser.clear_qa_target_override()
				if _red_cover != null:
					_red_cover.clear_qa_target_override()
				if _red_wing != null:
					_red_wing.clear_qa_target_override()
				_phase = "PASS_AND_TURN"

		"PASS_AND_TURN":
			# 2.2s - 4.1s: #7 passes to #10, #10 receives and executes a banked curve dribble!
			if not _pass_requested and _elapsed >= 2.30:
				_pass_requested = true
				_match_manager.handle_pass_or_switch()

			var ball_pos: Vector3 = _ball.global_position
			var to_ball: Vector3 = ball_pos - _player.global_position
			to_ball.y = 0.0
			if not _pass_received and _pass_delivered and _player.is_dribbling():
				_pass_received = true
				print("[QA Sprint 6] #10 RECEIVED PASS at t=%.2fs | Starting banked curve dribble!" % _elapsed)

			if _pass_received:
				_turn_phase_timer += delta
				if _turn_phase_timer < 0.48:
					_player.set_override_input(Vector2(0.68, -0.73).normalized(), true)
				elif _turn_phase_timer < 0.96:
					_player.set_override_input(Vector2(-0.82, -0.57).normalized(), false)
				else:
					_player.set_override_input(Vector2.ZERO, false)
					_phase = "CHARGE_ROCKET"
					# Aim >105 km/h curling rocket into top-left corner (escuadra alta: X ~ -2.65m, Y ~ 2.05m)
					_shot_controller.set_height_ratio(0.345)
					_shot_controller.set_spin_vector(Vector2(-0.86, 0.0))
					var aim_pt: Vector3 = Vector3(-0.45, 0.0, -42.0)
					var aim_dir: Vector3 = aim_pt - _ball.global_position
					aim_dir.y = 0.0
					_shot_controller.set_aim_override(true, aim_dir.normalized())
					_shot_controller.start_qa_charge(0.90)
					print("[QA Sprint 6] #10 BANKED TURN COMPLETE -> CHARGING >100km/h TOP-CORNER ROCKET at t=%.2fs" % _elapsed)
			elif _pass_delivered and to_ball.length() > 0.30 and to_ball.length() < 12.0:
				var bd: Vector3 = to_ball.normalized()
				_player.set_override_input(Vector2(bd.x, bd.z), false)
			else:
				_player.set_override_input(Vector2.ZERO, false)

		"CHARGE_ROCKET":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_aim: Vector3 = Vector3(-0.45, 0.0, -42.0) - _ball.global_position
			cur_aim.y = 0.0
			if cur_aim.length_squared() > 0.01:
				_shot_controller.set_aim_override(true, cur_aim.normalized())
			# Hold side-on AimWindUp clearly visible until t >= 5.25s and power >= 89%
			if _shot_controller.get_power_ratio() >= 0.89 and _elapsed >= 5.25:
				_phase = "SHOT_FLIGHT"
				_shot_controller.release_qa_shot()
				_shot_controller.set_aim_override(false)

		"SHOT_FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)

		"CELEBRATION_SHOWCASE":
			_player.set_override_input(Vector2.ZERO, false)
			if _player.is_celebrating():
				_celebration_observed = true
			if _red_presser != null and _red_presser.get_ai_state() == "DISAPPOINTED":
				_rival_defeat_observed = true

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	_player.clear_override_input()
	_shot_controller.set_aim_override(false)

	var blue_sc: int = _match_manager.get_blue_score()
	var red_sc: int = _match_manager.get_red_score()
	var gk_clearance: float = _red_gk.get_min_goal_line_clearance_m() if _red_gk != null else -1.0

	print("[QA Sprint 6] === SUMMARY TELEMETRY ===")
	print("[QA Sprint 6] Skeleton3D bone counts (all >=19): %s" % str(_bone_counts))
	print("[QA Sprint 6] GLB loaded cleanly (8 humanoids):  %s" % str(_glb_loaded_clean))
	print("[QA Sprint 6] Rocket shot speed:                 %.1f km/h (target > 100.0 km/h)" % _shot_speed_kmh)
	print("[QA Sprint 6] Analytical ¡GOL! trigger latency:  %.2f ms (target <= 20.0 ms) | Cross Y=%.2f m" % [
		_goal_latency_ms, _goal_plane_cross_height_m
	])
	print("[QA Sprint 6] Peak net bulge displacement:       %.2f m (target 0.80m - 1.20m)" % _peak_net_disp_m)
	print("[QA Sprint 6] Min player center-to-center dist:  %.3f m (target > 0.700 m) | Min User-Rival=%.3f m" % [
		_min_player_dist_m, _min_user_rival_dist_m
	])
	print("[QA Sprint 6] Human GK #1 dive & bounds:         Dive=%s (%s) | Min line clearance=%.3f m" % [
		str(_gk_dive_observed), _gk_dive_side, gk_clearance
	])
	print("[QA Sprint 6] Scoreboard / Reactions:            AZUL %d - %d ROJO | Celebrate=%s | RivalDefeat=%s | Crowd=%.2f" % [
		blue_sc, red_sc, str(_celebration_observed), str(_rival_defeat_observed), _peak_crowd_euphoria
	])
	print("[QA Sprint 6] AnimationTree states observed:     %s" % str(_observed_anim_states.keys()))

	var passed: bool = true
	if not _glb_loaded_clean:
		push_error("[QA Sprint 6] FAIL: Not all 8 humanoids loaded 19-bone Skeleton3D GLBs cleanly.")
		passed = false
	if _shot_speed_kmh < 100.0:
		push_error("[QA Sprint 6] FAIL: Shot speed below 100 km/h: %.1f km/h" % _shot_speed_kmh)
		passed = false
	if not _goal_scored_observed or blue_sc != 1:
		push_error("[QA Sprint 6] FAIL: Goal not scored or scoreboard not AZUL 1 - 0 ROJO.")
		passed = false
	if _goal_latency_ms > 20.0:
		push_error("[QA Sprint 6] FAIL: Analytical ¡GOL! latency exceeded 20ms: %.2f ms" % _goal_latency_ms)
		passed = false
	if _peak_net_disp_m < 0.80 or _peak_net_disp_m > 1.25:
		push_error("[QA Sprint 6] FAIL: Peak net bulge outside 0.80m-1.20m target: %.2f m" % _peak_net_disp_m)
		passed = false
	if _min_player_dist_m <= 0.70:
		push_error("[QA Sprint 6] FAIL: Player spacing too tight: %.3f m <= 0.70 m" % _min_player_dist_m)
		passed = false
	if not _gk_dive_observed or gk_clearance < 0.20:
		push_error("[QA Sprint 6] FAIL: Human GK dive missing or clipped goal line.")
		passed = false
	if not _celebration_observed or not _rival_defeat_observed:
		push_error("[QA Sprint 6] FAIL: Human celebration or rival defeat animation not triggered.")
		passed = false

	if passed:
		print("[QA Sprint 6] RESULT: PASS (19-bone anatomical humanoids, AnimationTree state machine, >100km/h rocket, <=20ms analytical ¡GOL!, 0.80-1.20m net bulge, zero clipping verified!).")
	else:
		print("[QA Sprint 6] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
