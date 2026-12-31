class_name QASprint12PlayerFluidity
extends Node3D
## Automated 14.5-second Sprint 12 QA: Phase 2 player fluidity & impact feel verification.
## 0.0s-3.2s:  Blend config gate + MOBILE VFX budget + stride-sync during a straight sprint (zero foot sliding).
## 3.2s-6.6s:  Circular sprint run -> body banking (rotation.z lean proportional to angular velocity, FC weight feel).
## 6.6s-8.8s:  Straighten (bank decays to zero) + 180 deg reversal -> NO instant visual yaw snap (smooth lerp_angle).
## 8.8s-10.9s: POWER shot (power>=0.92) -> ball trail intensity + kick impact VFX events + FOV kick telemetry.
## 10.9s-12.6s: Slide tackle -> persistent turf scuff + grass spray VFX counters.
## Run: godot --headless tests/qa/qa_sprint12_player_fluidity.tscn --fixed-fps 30 --write-movie

@export var test_duration_sec: float = 14.5
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _tackle_controller: TackleController = null
var _scuff_manager: TurfScuffManager = null
var _ball_trail: BallTrail3D = null
var _kick_impact_vfx: KickImpactVFX = null
var _match_manager: MatchManager = null
var _animator: PlayerAnimator = null

var _elapsed: float = 0.0
var _phase: String = "WAITING"
var _phase_start_t: float = 0.0
var _finished: bool = false

# --- Blend configuration gate ---
var _blend_loc_ok: bool = false
var _blend_kick_ok: bool = false
var _blend_action_ok: bool = false
var _budget_ok: bool = false

# --- Stride sync telemetry ---
var _stride_samples: int = 0
var _stride_max_rel_err: float = 0.0
var _peak_speed: float = 0.0

# --- Banking telemetry ---
var _bank_base_ang: float = 0.0
var _bank_spin: float = 0.0
var _peak_bank_rad: float = 0.0
var _straight_bank_max: float = 0.0

# --- Turn smoothing telemetry ---
var _turn_straight: bool = true
var _rev_start_t: float = -1.0
var _prev_visual_yaw: float = 0.0
var _rev_max_tick_delta_rad: float = 0.0
var _rev_converge_sec: float = -1.0
# Phase 4 fix: the reversal is locked ONCE at the pivot moment (input direction AND visual target).
# Old bugs fixed: (1) input = -current-facing every frame gives a constant 180deg steering error
# so the player spun forever; (2) VisualRoot yaw = atan2(-facing.x, -facing.z) (inverted
# convention), so a facing-derived target "converged" instantly on the very first tick.
var _rev_world_dir: Vector3 = Vector3.FORWARD
var _rev_target_yaw: float = 0.0

# --- Shot VFX telemetry ---
var _shot_charge_started: bool = false
var _shot_released: bool = false
var _shot_profile: String = "NONE"
var _shot_power: float = 0.0
var _fov_at_release: float = 0.0
var _fov_peak_delta: float = 0.0
var _peak_trail_intensity: float = 0.0
var _kick_vfx_before: int = 0

# --- Slide VFX telemetry ---
var _slide_triggered: bool = false
var _slide_observed: bool = false
var _scuffs_before: int = 0
var _slide_vfx_before: int = 0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 12] MainController child not found.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_tackle_controller = _main.get_tackle_controller()
	_scuff_manager = _main.get_turf_scuff_manager()
	_ball_trail = _main.get_ball_trail()
	_kick_impact_vfx = _main.get_kick_impact_vfx()
	_match_manager = _main.get_match_manager()

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _tackle_controller == null:
		push_error("[QA Sprint 12] Missing required controller references.")
		_fail_quit()
		return
	_animator = _player.get_animator()
	if _animator == null:
		push_error("[QA Sprint 12] PlayerAnimator not available.")
		_fail_quit()
		return

	# --- Sprint 12 blend configuration gate (locomotion 0.15-0.25, snappy-but-not-instant kicks) ---
	_blend_loc_ok = _animator.locomotion_xfade_sec >= 0.15 and _animator.locomotion_xfade_sec <= 0.25
	_blend_kick_ok = _animator.kick_contact_xfade_sec >= 0.09 and _animator.kick_contact_xfade_sec <= 0.16
	_blend_action_ok = _animator.action_xfade_sec >= 0.08

	# --- Force MOBILE preset to validate the Android VFX budget path end-to-end ---
	var gq: GraphicsQualityManager = _main.get_node_or_null("GraphicsQualityManager") as GraphicsQualityManager
	if gq == null:
		var gq_nodes: Array[Node] = get_tree().get_nodes_in_group("graphics_quality_manager")
		if gq_nodes.size() > 0 and gq_nodes[0] is GraphicsQualityManager:
			gq = gq_nodes[0] as GraphicsQualityManager
	if gq != null:
		gq.set_quality_preset("MOBILE")

	if _kick_impact_vfx != null and _ball_trail != null:
		var budget: int = _kick_impact_vfx.get_total_particle_budget()
		_budget_ok = budget > 0 and budget <= 80 and _ball_trail.max_points >= 8 and _ball_trail.max_points <= 17

	if _match_manager != null:
		_match_manager.set_instant_replay_enabled(false)

	_shot_controller.shot_executed_typed.connect(_on_shot_executed_typed)
	_tackle_controller.tackle_executed.connect(_on_tackle_executed)

	# Deterministic start: player deep in own half facing the north goal (-Z), ball parked far away
	_player.reset_to_position(Vector3(0.0, 0.0, 20.0), Vector3.FORWARD)
	_player.reset_stamina()
	var park_pos: Vector3 = Vector3(25.0, _ball.get_radius() + 0.01, 25.0)
	_ball.global_position = park_pos
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(park_pos)

	_camera.set_target(_player)
	_camera.snap_to_kickoff_framing(_player.global_position, 0.0)

	_phase = "STRIDE_SYNC"
	_phase_start_t = 0.0
	print("[QA Sprint 12] === START: Sprint 12 Player Fluidity & Impact Feel Test ===")
	print("[QA Sprint 12] BlendGate loc=%.2fs kick=%.2fs action=%.2fs | MOBILEBudget=%s (%d particles, %d trail pts)" % [
		_animator.locomotion_xfade_sec, _animator.kick_contact_xfade_sec, _animator.action_xfade_sec,
		str(_budget_ok), _kick_impact_vfx.get_total_particle_budget() if _kick_impact_vfx != null else -1,
		_ball_trail.max_points if _ball_trail != null else -1
	])


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _local_dir_from_world(world_dir: Vector3) -> Vector2:
	var cam_yaw: float = _camera.get_yaw()
	var local: Vector3 = Basis(Vector3.UP, -cam_yaw) * Vector3(world_dir.x, 0.0, world_dir.z)
	return Vector2(local.x, local.z)


func _get_visual_yaw() -> float:
	var vr: Node3D = _player.get_node_or_null("VisualRoot") as Node3D
	if vr == null:
		return 0.0
	return vr.rotation.y


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null:
		return

	_elapsed += delta

	match _phase:
		"STRIDE_SYNC":
			_player.set_override_input(Vector2(0.0, -1.0), true)
			_sample_stride_sync()
			if _elapsed >= 3.2:
				_begin_banking_phase()
		"BANKING":
			_drive_circular_input(delta)
			_sample_banking()
			if _elapsed >= 6.6:
				_begin_turn_phase()
		"TURN_SMOOTH":
			_drive_turn_phase()
			if _elapsed >= 8.8:
				_begin_shot_phase()
		"SHOT_VFX":
			_drive_shot_phase()
			if _elapsed >= 10.9:
				_begin_slide_phase()
		"SLIDE_VFX":
			_drive_slide_phase()
			if _elapsed >= 12.6 or _elapsed >= test_duration_sec:
				_finish_test()
		_:
			pass


# ============================== PHASE 1: STRIDE SYNC (zero foot sliding) ==============================

func _sample_stride_sync() -> void:
	if _elapsed < 1.4:
		return
	var spd: float = _player.get_horizontal_speed()
	if spd < 5.0:
		return
	var ref_stride: float = maxf(_animator.anim_ref_stride_speed, 1.2)
	# Mirror of PlayerAnimator.update_locomotion Priority 10 (sprinting branch, straight run)
	var expected: float = clampf(
		pow(spd / ref_stride, 0.85) * 1.06,
		_animator.anim_walk_play_speed_floor,
		_animator.anim_sprint_play_speed_cap
	)
	if _player.config != null and spd > maxf(_player.config.sprint_speed * 0.78, 6.6):
		expected = clampf(expected, 1.55, _animator.anim_sprint_play_speed_cap)
	var actual: float = _animator.get_current_speed_scale()
	var rel_err: float = absf(actual - expected) / maxf(expected, 0.1)
	_stride_max_rel_err = maxf(_stride_max_rel_err, rel_err)
	_stride_samples += 1
	_peak_speed = maxf(_peak_speed, spd)


# ============================== PHASE 2: BODY BANKING ==============================

func _begin_banking_phase() -> void:
	_player.reset_stamina()
	var f: Vector3 = _player.get_facing_direction()
	_bank_base_ang = atan2(f.x, f.z)
	_bank_spin = 0.0
	_phase_start_t = _elapsed
	_phase = "BANKING"
	_player.set_override_input(_local_dir_from_world(f), true)


func _drive_circular_input(delta: float) -> void:
	_bank_spin += delta * 1.5
	var world_dir: Vector3 = Vector3(sin(_bank_base_ang + _bank_spin), 0.0, cos(_bank_base_ang + _bank_spin))
	_player.set_override_input(_local_dir_from_world(world_dir), true)


func _sample_banking() -> void:
	if _elapsed - _phase_start_t < 0.5:
		return
	_peak_bank_rad = maxf(_peak_bank_rad, absf(_animator.get_body_bank_rad()))


# ============================== PHASE 3: TURN SMOOTHING (no instant snaps) ==============================

func _begin_turn_phase() -> void:
	_player.reset_stamina()
	_phase_start_t = _elapsed
	_turn_straight = true
	_prev_visual_yaw = _get_visual_yaw()
	_rev_max_tick_delta_rad = 0.0
	_rev_converge_sec = -1.0
	_rev_start_t = -1.0
	_phase = "TURN_SMOOTH"


func _drive_turn_phase() -> void:
	var phase_t: float = _elapsed - _phase_start_t
	var f: Vector3 = _player.get_facing_direction()
	if _turn_straight:
		# Straighten out: hold current heading so banking decays back to zero
		_player.set_override_input(_local_dir_from_world(f), true)
		if phase_t >= 0.3:
			_straight_bank_max = maxf(_straight_bank_max, absf(_animator.get_body_bank_rad()))
		if phase_t >= 0.9:
			_turn_straight = false
			_rev_start_t = _elapsed
			_prev_visual_yaw = _get_visual_yaw()
			# Phase 4 fix: lock the reversal once — input pinned to the reversed world direction,
			# and the visual convergence target is pivot yaw + 180deg (VisualRoot convention).
			_rev_world_dir = -f.normalized()
			_rev_target_yaw = wrapf(_prev_visual_yaw + PI, -PI, PI)
			_player.set_override_input(_local_dir_from_world(_rev_world_dir), false)
	else:
		_player.set_override_input(_local_dir_from_world(_rev_world_dir), false)
		# Visual yaw must NEVER teleport: track per-tick step and convergence time
		var cur_yaw: float = _get_visual_yaw()
		var tick_delta: float = absf(wrapf(cur_yaw - _prev_visual_yaw, -PI, PI))
		_rev_max_tick_delta_rad = maxf(_rev_max_tick_delta_rad, tick_delta)
		_prev_visual_yaw = cur_yaw
		if _rev_converge_sec < 0.0:
			if absf(wrapf(_rev_target_yaw - cur_yaw, -PI, PI)) < 0.12:
				_rev_converge_sec = _elapsed - _rev_start_t
				print("[QA Sprint 12] 180deg reversal converged in %.3fs | max yaw step = %.2f deg/tick" % [
					_rev_converge_sec, rad_to_deg(_rev_max_tick_delta_rad)
				])


# ============================== PHASE 4: POWER SHOT VFX ==============================

func _begin_shot_phase() -> void:
	_player.reset_stamina()
	_phase_start_t = _elapsed
	_shot_charge_started = false
	_shot_released = false
	_peak_trail_intensity = 0.0
	_fov_peak_delta = 0.0
	_kick_vfx_before = _kick_impact_vfx.get_kick_vfx_events() if _kick_impact_vfx != null else 0
	# Re-stage the striker well away from goal, facing north (-Z), ball right at the striking foot
	var p_pos: Vector3 = _player.global_position
	_player.reset_to_position(Vector3(clampf(p_pos.x, -12.0, 12.0), 0.0, maxf(p_pos.z, -14.0)), Vector3.FORWARD)
	_player.reset_stamina()
	var ball_pos: Vector3 = _player.global_position + Vector3(0.0, 0.0, -0.62)
	ball_pos.y = _ball.get_radius() + 0.01
	_ball.global_position = ball_pos
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(ball_pos)
	_phase = "SHOT_VFX"


func _drive_shot_phase() -> void:
	_player.set_override_input(Vector2.ZERO, false)
	# Aim wide of the left post so the strike never becomes a goal celebration mid-test
	var aim_pt: Vector3 = Vector3(-3.5, 0.0, -42.0)
	if not _shot_charge_started:
		if _player.can_strike_ball(2.2):
			_shot_charge_started = true
			_shot_controller.set_height_ratio(0.22)
			_shot_controller.set_spin_vector(Vector2(0.0, 0.0))
			var aim_dir: Vector3 = aim_pt - _ball.global_position
			aim_dir.y = 0.0
			if aim_dir.length_squared() > 0.01:
				_shot_controller.set_aim_override(true, aim_dir.normalized())
			_shot_controller.start_qa_charge(1.0)
	elif not _shot_released:
		var aim_dir2: Vector3 = aim_pt - _ball.global_position
		aim_dir2.y = 0.0
		if aim_dir2.length_squared() > 0.01:
			_shot_controller.set_aim_override(true, aim_dir2.normalized())
		if _shot_controller.get_power_ratio() >= 0.92 or (_elapsed - _phase_start_t) >= 1.35:
			_fov_at_release = _camera.get_camera_fov()
			_shot_controller.release_qa_shot()
			_shot_controller.set_aim_override(false)
			_shot_released = true
	else:
		# Sample luminous trail intensity + FOV kick during the first 0.7s of ball flight
		if _ball_trail != null:
			_peak_trail_intensity = maxf(_peak_trail_intensity, _ball_trail.get_trail_intensity())
		_fov_peak_delta = maxf(_fov_peak_delta, absf(_camera.get_camera_fov() - _fov_at_release))


func _on_shot_executed_typed(
	profile_name: String,
	power_ratio: float,
	_launch_velocity: Vector3,
	_spin_vector: Vector3,
	_impact_position: Vector3
) -> void:
	_shot_profile = profile_name
	_shot_power = power_ratio
	print("[QA Sprint 12] SHOT RELEASED [%s] at t=%.2fs | Power=%.0f%%" % [
		profile_name, _elapsed, power_ratio * 100.0
	])


# ============================== PHASE 5: SLIDE TACKLE VFX ==============================

func _begin_slide_phase() -> void:
	_player.reset_stamina()
	_phase_start_t = _elapsed
	_slide_triggered = false
	_slide_observed = false
	_scuffs_before = _scuff_manager.get_total_scuffs_created() if _scuff_manager != null else 0
	_slide_vfx_before = _kick_impact_vfx.get_slide_vfx_events() if _kick_impact_vfx != null else 0
	var p_pos: Vector3 = _player.global_position
	_player.reset_to_position(Vector3(clampf(p_pos.x, -8.0, 8.0), 0.0, -6.0), Vector3.FORWARD)
	_player.reset_stamina()
	_phase = "SLIDE_VFX"


func _drive_slide_phase() -> void:
	var phase_t: float = _elapsed - _phase_start_t
	if phase_t < 0.35:
		_player.set_override_input(Vector2(0.0, -1.0), true)
	elif not _slide_triggered:
		_slide_triggered = true
		_player.set_override_input(Vector2.ZERO, false)
		var ok: bool = _tackle_controller.trigger_user_tackle("SLIDE")
		print("[QA Sprint 12] SLIDE TACKLE requested at t=%.2fs | accepted=%s" % [_elapsed, str(ok)])


func _on_tackle_executed(tackle_type: String, actor_name: String, world_pos: Vector3) -> void:
	if tackle_type == "SLIDE":
		_slide_observed = true
		print("[QA Sprint 12] SLIDE TACKLE EXECUTED by %s at (%.2f, %.2f)" % [actor_name, world_pos.x, world_pos.z])


# ============================== SUMMARY ==============================

func _finish_test() -> void:
	_finished = true

	var kick_vfx_after: int = _kick_impact_vfx.get_kick_vfx_events() if _kick_impact_vfx != null else _kick_vfx_before
	var scuffs_after: int = _scuff_manager.get_total_scuffs_created() if _scuff_manager != null else _scuffs_before
	var slide_vfx_after: int = _kick_impact_vfx.get_slide_vfx_events() if _kick_impact_vfx != null else _slide_vfx_before

	var passed_blend: bool = _blend_loc_ok and _blend_kick_ok and _blend_action_ok
	var passed_budget: bool = _budget_ok
	var passed_stride: bool = _stride_samples >= 30 and _stride_max_rel_err <= 0.12
	var passed_bank: bool = _peak_bank_rad >= 0.06 and _peak_bank_rad <= 0.23
	var passed_bank_decay: bool = _straight_bank_max <= 0.05
	var passed_turn: bool = (
		_rev_max_tick_delta_rad <= 0.85
		and _rev_converge_sec >= 0.04
		and _rev_converge_sec <= 1.0
	)
	var passed_shot: bool = (
		_shot_profile == "POWER"
		and _shot_power >= 0.9
		and _peak_trail_intensity >= 0.4
		and (kick_vfx_after - _kick_vfx_before) >= 1
		and _fov_peak_delta >= 3.0
	)
	var passed_slide: bool = (
		_slide_observed
		and scuffs_after > _scuffs_before
		and slide_vfx_after > _slide_vfx_before
	)

	var all_passed: bool = (
		passed_blend
		and passed_budget
		and passed_stride
		and passed_bank
		and passed_bank_decay
		and passed_turn
		and passed_shot
		and passed_slide
	)

	print("[QA Sprint 12] ================= TELEMETRY SUMMARY =================")
	print("[QA Sprint 12] BlendGate loc=%s kick=%s action=%s | MOBILEBudget=%s | PASS=%s" % [
		str(_blend_loc_ok), str(_blend_kick_ok), str(_blend_action_ok), str(_budget_ok), str(passed_blend and passed_budget)
	])
	print("[QA Sprint 12] StrideSync samples=%d | maxRelErr=%.3f | PeakSpeed=%.2f m/s | PASS=%s" % [
		_stride_samples, _stride_max_rel_err, _peak_speed, str(passed_stride)
	])
	print("[QA Sprint 12] Banking peak=%.2f deg | straightDecay=%.3f deg | PASS=%s" % [
		rad_to_deg(_peak_bank_rad), rad_to_deg(_straight_bank_max), str(passed_bank and passed_bank_decay)
	])
	print("[QA Sprint 12] TurnSmooth maxStep=%.2f deg/tick | converge=%.3fs | PASS=%s" % [
		rad_to_deg(_rev_max_tick_delta_rad), maxf(_rev_converge_sec, 0.0), str(passed_turn)
	])
	print("[QA Sprint 12] PowerShot profile=%s | power=%.0f%% | trailIntensity=%.2f | kickVFX=+%d | fovKick=%.1f deg | PASS=%s" % [
		_shot_profile, _shot_power * 100.0, _peak_trail_intensity, kick_vfx_after - _kick_vfx_before,
		_fov_peak_delta, str(passed_shot)
	])
	print("[QA Sprint 12] SlideTackle observed=%s | scuffs %d->%d | sprayVFX %d->%d | PASS=%s" % [
		str(_slide_observed), _scuffs_before, scuffs_after, _slide_vfx_before, slide_vfx_after, str(passed_slide)
	])
	print("[QA Sprint 12] RESULT: %s" % ("ALL PASSED" if all_passed else "FAILURES DETECTED"))

	if auto_quit:
		get_tree().quit(0 if all_passed else 1)



