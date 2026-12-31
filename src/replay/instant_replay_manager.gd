class_name InstantReplayManager
extends Node
## Lightweight 30 Hz (4.0s = 120-frame) in-memory ring-buffer recorder and automatic slow-motion (0.35x)
## EA FC broadcast Instant Replay director with dramatic multi-angle cinematic camera selection
## (goal-side low dolly / behind-shooter / elevated crane), net-bulge playback, and skip support.

signal replay_wipe_started(direction: String) # "IN" or "OUT"
signal replay_started(speed_scale: float, clip_duration_sec: float)
signal replay_finished(skipped: bool)

const RECORD_HZ: float = 30.0
const RECORD_DT: float = 1.0 / 30.0
const BUFFER_SECONDS: float = 4.0
const MAX_BUFFER_FRAMES: int = 120

@export_range(0.20, 0.85, 0.01) var default_replay_speed: float = 0.35
@export_range(1.0, 3.8, 0.05) var default_clip_duration_sec: float = 2.80
@export_range(0.15, 0.65, 0.02) var wipe_in_duration_sec: float = 0.32
@export_range(0.15, 0.55, 0.02) var wipe_out_duration_sec: float = 0.24

enum ReplayPhase {
	RECORDING,
	WIPE_IN,
	PLAYING,
	WIPE_OUT,
}

var _phase: int = ReplayPhase.RECORDING
var _recording_enabled: bool = true

# Scene references
var _ball: SoccerBall = null
var _user_player: PlayerController = null
var _ai_players: Array[FieldPlayerAI] = []
var _goalkeepers: Array[GoalkeeperAI] = []
var _referee: Node3D = null
var _camera_rig: FollowCamera = null
var _ball_trail: BallTrail3D = null
var _goal_dampers: Array[GoalNetDamper] = []

# Circular ring buffer (120 frames at 30 Hz = 4.0 seconds)
var _ring: Array[Dictionary] = []
var _write_idx: int = 0
var _frame_count: int = 0
var _total_recorded_frames: int = 0
var _record_accum: float = 0.0
var _sim_clock: float = 0.0
var _last_goal_sim_time: float = -1.0
var _last_kick_sim_time: float = -1.0
var _last_kick_clip_name: String = ""
var _last_kick_actor_id: int = -1

# Active replay playback clip (chronological snapshot copied from ring buffer)
var _clip_frames: Array[Dictionary] = []
var _playback_cursor_sec: float = 0.0
var _playback_speed: float = 0.35
var _playback_wall_elapsed: float = 0.0
var _playback_max_wall_sec: float = 0.0
var _wipe_timer: float = 0.0
var _was_skipped: bool = false

# Low goal-side cinematic camera framing for current goal replay
var _replay_goal_id: String = "NorthGoal"
var _replay_goal_z: float = -42.0
var _replay_inward_z_sign: float = -1.0
var _replay_cam_start: Vector3 = Vector3(5.6, 1.30, -35.8)
var _replay_cam_end: Vector3 = Vector3(4.6, 1.48, -38.8)
var _replay_look_smoothed: Vector3 = Vector3(0.0, 1.15, -41.5)
var _replay_cam_initialized: bool = false
# Phase 3: dramatic multi-angle selection + cinematic FOV pulse at net impact
var _replay_angle_id: String = "GOAL_SIDE"
var _replay_goal_cursor_sec: float = -1.0

# Telemetry counters
var _replays_played: int = 0
var _last_clip_frame_count: int = 0


func _ready() -> void:
	add_to_group("instant_replay_manager")
	_ring.resize(MAX_BUFFER_FRAMES)
	for i: int in range(MAX_BUFFER_FRAMES):
		_ring[i] = {}


func set_references(
	ball: SoccerBall,
	user_player: PlayerController,
	ai_players: Array[FieldPlayerAI],
	goalkeepers: Array[GoalkeeperAI],
	camera_rig: FollowCamera,
	ball_trail: BallTrail3D,
	goal_dampers: Array[GoalNetDamper]
) -> void:
	_ball = ball
	_user_player = user_player
	_ai_players = ai_players
	_goalkeepers = goalkeepers
	_camera_rig = camera_rig
	_ball_trail = ball_trail
	_goal_dampers = goal_dampers


func set_referee(ref_node: Node3D) -> void:
	_referee = ref_node


func set_recording_enabled(enabled: bool) -> void:
	_recording_enabled = enabled


func clear_buffer() -> void:
	_write_idx = 0
	_frame_count = 0
	_record_accum = 0.0
	_last_goal_sim_time = -1.0
	_last_kick_sim_time = -1.0
	_last_kick_clip_name = ""
	_last_kick_actor_id = -1
	_replay_goal_cursor_sec = -1.0


func mark_kick_moment(actor_id: int = -1, clip_name: String = "") -> void:
	_last_kick_sim_time = _sim_clock
	_last_kick_actor_id = actor_id
	if not clip_name.is_empty():
		_last_kick_clip_name = clip_name
	elif _user_player != null and _user_player.get_animator() != null:
		_last_kick_clip_name = _user_player.get_animator().get_active_clip_name()
	# Capture exact kick release frame immediately into ring buffer so 0.4x playback never misses strike impact!
	if _phase == ReplayPhase.RECORDING and _recording_enabled:
		_record_frame()


func mark_goal_moment() -> void:
	_last_goal_sim_time = _sim_clock


func has_kick_clip_in_buffer(clip_substring: String = "kick") -> bool:
	var sub: String = clip_substring.to_lower()
	var chrono: Array[Dictionary] = _extract_chronological_frames()
	for fr: Dictionary in chrono:
		var ents_var: Variant = fr.get("entities", {})
		if ents_var is Dictionary:
			var ents: Dictionary = ents_var as Dictionary
			for k: Variant in ents.keys():
				var st_var: Variant = ents[k]
				if st_var is Dictionary:
					var aname: String = str((st_var as Dictionary).get("anim_name", "")).to_lower()
					if aname.contains(sub) or aname.contains("penalty") or aname.contains("strike") or aname.contains("bicycle") or aname.contains("header"):
						return true
	return false


func get_recorded_kick_clips() -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	var chrono: Array[Dictionary] = _extract_chronological_frames()
	for fr: Dictionary in chrono:
		var ents_var: Variant = fr.get("entities", {})
		if ents_var is Dictionary:
			var ents: Dictionary = ents_var as Dictionary
			for k: Variant in ents.keys():
				var st_var: Variant = ents[k]
				if st_var is Dictionary:
					var aname: String = str((st_var as Dictionary).get("anim_name", ""))
					var low: String = aname.to_lower()
					if (low.contains("kick") or low.contains("penalty") or low.contains("strike") or low.contains("pass") or low.contains("header")) and not found.has(aname):
						found.append(aname)
	return found


func get_last_kick_clip_name() -> String:
	return _last_kick_clip_name


func is_replaying() -> bool:
	return _phase != ReplayPhase.RECORDING


func get_recorded_frame_count() -> int:
	return _frame_count


func get_total_recorded_frames() -> int:
	return _total_recorded_frames


func get_replays_played() -> int:
	return _replays_played


func get_last_clip_frame_count() -> int:
	return _last_clip_frame_count


func get_replay_speed() -> float:
	return _playback_speed


## Phase 3: cinematic angle preset chosen for the last goal clip
## ("GOAL_SIDE" | "CRANE" | "BEHIND_SHOOTER").
func get_last_replay_angle_id() -> String:
	return _replay_angle_id


func start_goal_replay(
	goal_id: String,
	impact_pos: Vector3,
	clip_duration_sec: float = -1.0,
	replay_speed: float = -1.0,
	max_wall_sec: float = 0.0,
	lead_before_goal_sec: float = -1.0
) -> bool:
	if _phase != ReplayPhase.RECORDING or _frame_count < 8:
		return false

	var clip_dur: float = clip_duration_sec if clip_duration_sec > 0.2 else default_clip_duration_sec
	_playback_speed = clampf(replay_speed if replay_speed > 0.05 else default_replay_speed, 0.20, 0.90)
	_playback_max_wall_sec = maxf(max_wall_sec, 0.0)
	_was_skipped = false

	# Extract chronological frames from circular ring buffer
	var chrono: Array[Dictionary] = _extract_chronological_frames()
	if chrono.size() < 4:
		return false

	var oldest_t: float = float(chrono[0].get("t", 0.0))
	var newest_t: float = float(chrono[chrono.size() - 1].get("t", 0.0))
	var goal_t: float = _last_goal_sim_time if _last_goal_sim_time > 0.0 else newest_t
	# Frame window centered around the goal strike (>= 0.35s before kick impact) -> GK dive -> net bulge!
	var end_t: float = minf(newest_t, goal_t + 0.42)
	var lead_s: float = lead_before_goal_sec if lead_before_goal_sec > 0.2 else maxf(clip_dur - 0.42, 0.75)
	var start_t: float = maxf(oldest_t, end_t - clampf(lead_s + 0.42, 0.85, BUFFER_SECONDS))
	if clip_duration_sec > 0.2 and lead_before_goal_sec <= 0.0:
		start_t = maxf(oldest_t, end_t - clip_dur)
	# Guarantee slow-motion replay always starts at least 0.35s BEFORE the kick moment so the mocap strike is crystal clear!
	if _last_kick_sim_time > 0.0 and (goal_t - _last_kick_sim_time) >= 0.0 and (goal_t - _last_kick_sim_time) <= 3.2:
		var pre_kick_start: float = maxf(oldest_t, _last_kick_sim_time - 0.35)
		start_t = minf(start_t, pre_kick_start)

	_clip_frames.clear()
	for fr: Dictionary in chrono:
		var ft: float = float(fr.get("t", 0.0))
		if ft >= start_t - 0.04 and ft <= end_t + 0.04:
			_clip_frames.append(fr)

	if _clip_frames.size() < 4:
		_clip_frames = chrono

	_last_clip_frame_count = _clip_frames.size()
	_playback_cursor_sec = 0.0
	_playback_wall_elapsed = 0.0
	_replay_goal_id = goal_id
	# Phase 3: cinematic FOV pulse lands exactly when the clip reaches the net-bulge moment
	_replay_goal_cursor_sec = goal_t - float(_clip_frames[0].get("t", 0.0))
	_configure_goal_side_camera(goal_id, impact_pos, _analyze_goal_shot(chrono))

	_phase = ReplayPhase.WIPE_IN
	_wipe_timer = wipe_in_duration_sec
	replay_wipe_started.emit("IN")
	return true


func skip_replay() -> void:
	if _phase == ReplayPhase.PLAYING or _phase == ReplayPhase.WIPE_IN:
		_was_skipped = true
		_begin_wipe_out()


func _unhandled_input(event: InputEvent) -> void:
	if _phase != ReplayPhase.PLAYING:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and (ek.physical_keycode == KEY_SPACE or ek.physical_keycode == KEY_ESCAPE or ek.physical_keycode == KEY_ENTER):
			get_viewport().set_input_as_handled()
			skip_replay()


func _physics_process(delta: float) -> void:
	match _phase:
		ReplayPhase.RECORDING:
			if not _recording_enabled:
				return
			_sim_clock += delta
			_record_accum += delta
			if _record_accum >= RECORD_DT:
				_record_accum -= RECORD_DT
				if _record_accum > RECORD_DT:
					_record_accum = 0.0
				_record_frame()

		ReplayPhase.WIPE_IN:
			_wipe_timer -= delta
			if _wipe_timer <= 0.0:
				_enter_playback_phase()

		ReplayPhase.PLAYING:
			_step_playback(delta)

		ReplayPhase.WIPE_OUT:
			_wipe_timer -= delta
			if _wipe_timer <= 0.0:
				_finish_replay_cleanly()


func _record_frame() -> void:
	if _ball == null or not is_instance_valid(_ball):
		return

	var ent_map: Dictionary = {}
	if _user_player != null and is_instance_valid(_user_player):
		ent_map[_user_player.get_instance_id()] = _capture_character_snapshot(_user_player, _user_player.get_animator())
	for ai: FieldPlayerAI in _ai_players:
		if ai != null and is_instance_valid(ai) and ai.is_active():
			ent_map[ai.get_instance_id()] = _capture_character_snapshot(ai, ai.get_animator())
	for gk: GoalkeeperAI in _goalkeepers:
		if gk != null and is_instance_valid(gk) and gk.visible:
			ent_map[gk.get_instance_id()] = _capture_character_snapshot(gk, gk.get_animator())
	if _referee != null and is_instance_valid(_referee) and _referee.visible and _referee.has_method("get_animator"):
		var ref_anim: PlayerAnimator = _referee.call("get_animator") as PlayerAnimator
		ent_map[_referee.get_instance_id()] = _capture_character_snapshot(_referee, ref_anim)

	var net_map: Dictionary = {}
	for damper: GoalNetDamper in _goal_dampers:
		if damper != null and is_instance_valid(damper):
			net_map[damper.goal_id] = damper.capture_replay_state()

	# Phase 3: record the live broadcast camera transform so replay direction analysis can
	# frame the clip against the exact shooting geometry the viewer just watched live.
	var cam_pos: Vector3 = Vector3.ZERO
	var cam_fov: float = 62.0
	if _camera_rig != null and is_instance_valid(_camera_rig):
		var cam3d: Camera3D = _camera_rig.get_camera()
		if cam3d != null:
			cam_pos = cam3d.global_position
			cam_fov = cam3d.fov

	var snap: Dictionary = {
		"t": _sim_clock,
		"ball_pos": _ball.global_position,
		"ball_quat": _ball.global_basis.get_rotation_quaternion(),
		"ball_vel": _ball.linear_velocity,
		"cam_pos": cam_pos,
		"cam_fov": cam_fov,
		"entities": ent_map,
		"nets": net_map,
	}

	_ring[_write_idx] = snap
	_write_idx = (_write_idx + 1) % MAX_BUFFER_FRAMES
	_frame_count = mini(_frame_count + 1, MAX_BUFFER_FRAMES)
	_total_recorded_frames += 1


func _capture_character_snapshot(body: Node3D, anim: PlayerAnimator) -> Dictionary:
	var vis: Node3D = body.get_node_or_null("VisualRoot") as Node3D
	var vis_yaw: float = vis.rotation.y if vis != null else 0.0
	var pose: Dictionary = anim.capture_skeleton_pose() if anim != null else {}
	var anim_name: String = anim.get_active_clip_name() if anim != null else ""
	var anim_time: float = anim.get_active_clip_time() if anim != null else 0.0
	return {
		"pos": body.global_position,
		"vis_yaw": vis_yaw,
		"anim_name": anim_name,
		"anim_time": anim_time,
		"pose": pose,
	}


func _extract_chronological_frames() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _frame_count <= 0:
		return out
	var start_idx: int = (_write_idx - _frame_count + MAX_BUFFER_FRAMES) % MAX_BUFFER_FRAMES
	for i: int in range(_frame_count):
		var idx: int = (start_idx + i) % MAX_BUFFER_FRAMES
		var fr: Dictionary = _ring[idx]
		if not fr.is_empty():
			out.append(fr)
	return out


func _analyze_goal_shot(chrono: Array[Dictionary]) -> Dictionary:
	## Phase 3: shot geometry analysis from the ring buffer itself — where the strike happened
	## and how much the ball curved in flight — so the replay director can pick the angle that
	## shows THAT goal's drama best (curl -> crane, long-range -> behind-shooter, else goal-side).
	var kick_t: float = _last_kick_sim_time
	var goal_t: float = _last_goal_sim_time if _last_goal_sim_time > 0.0 else _sim_clock
	var kick_pos: Vector3 = Vector3.ZERO
	var have_kick: bool = false
	if kick_t > 0.0:
		for fr: Dictionary in chrono:
			var ft: float = float(fr.get("t", 0.0))
			if ft >= kick_t - 0.04 and ft <= kick_t + 0.06:
				kick_pos = fr.get("ball_pos", Vector3.ZERO) as Vector3
				have_kick = true
				break
	if not have_kick and chrono.size() > 0:
		kick_pos = chrono[0].get("ball_pos", Vector3.ZERO) as Vector3
		have_kick = true

	var impact: Vector3 = kick_pos
	if chrono.size() > 0:
		impact = chrono[chrono.size() - 1].get("ball_pos", kick_pos) as Vector3

	var line: Vector3 = impact - kick_pos
	var line_len: float = line.length()
	var curve_m: float = 0.0
	if line_len > 2.0 and have_kick:
		var line_dir: Vector3 = line / line_len
		for fr: Dictionary in chrono:
			var ft: float = float(fr.get("t", 0.0))
			if kick_t > 0.0 and (ft < kick_t - 0.05 or ft > goal_t + 0.05):
				continue
			var bp: Vector3 = fr.get("ball_pos", Vector3.ZERO) as Vector3
			var off: Vector3 = bp - kick_pos
			var along: float = clampf(off.dot(line_dir), 0.0, line_len)
			var dev: Vector3 = off - line_dir * along
			dev.y = 0.0
			curve_m = maxf(curve_m, dev.length())

	return {
		"kick_pos": kick_pos,
		"shot_dist_m": line_len,
		"curve_m": curve_m,
	}


func _configure_goal_side_camera(goal_id: String, impact_pos: Vector3, analysis: Dictionary = {}) -> void:
	_replay_goal_z = -42.0 if goal_id == "NorthGoal" else 42.0
	_replay_inward_z_sign = -1.0 if goal_id == "NorthGoal" else 1.0
	var pitch_side_sign: float = -_replay_inward_z_sign # +1 for NorthGoal (-42 -> +Z is pitch), -1 for SouthGoal
	# Place the broadcast camera on the far side opposite the ball's strike angle so the viewer
	# watches the shot curl past the diving keeper and ripple the net right in foreground!
	var side_x: float = -1.0 if impact_pos.x >= 0.0 else 1.0
	var curve_m: float = float(analysis.get("curve_m", 0.0))
	var shot_dist_m: float = float(analysis.get("shot_dist_m", 0.0))
	var kick_pos: Vector3 = analysis.get("kick_pos", Vector3.ZERO) as Vector3

	if curve_m > 0.9:
		# Phase 3 Preset CRANE: elevated side crane so a finesse banana bend reads dramatically
		# against the full pitch while the ball swerves past the diving keeper into the net.
		_replay_angle_id = "CRANE"
		_replay_cam_start = Vector3(side_x * 7.5, 4.6, _replay_goal_z + pitch_side_sign * 9.5)
		_replay_cam_end = Vector3(side_x * 5.2, 2.9, _replay_goal_z + pitch_side_sign * 5.5)
		_replay_look_smoothed = Vector3(clampf(impact_pos.x * 0.45, -2.2, 2.2), 1.25, _replay_goal_z + pitch_side_sign * 0.65)
	elif shot_dist_m > 22.0 and kick_pos.length_squared() > 1.0:
		# Phase 3 Preset BEHIND_SHOOTER: broadcast dolly behind the strike so a long-range
		# rocket reads end-to-end exactly the way the shooter saw it.
		_replay_angle_id = "BEHIND_SHOOTER"
		var back_dir: Vector3 = kick_pos - Vector3(0.0, 0.0, _replay_goal_z)
		back_dir.y = 0.0
		back_dir = back_dir.normalized() if back_dir.length_squared() > 0.04 else Vector3(0.0, 0.0, pitch_side_sign)
		_replay_cam_start = kick_pos + back_dir * 7.0 + Vector3(0.0, 3.2, 0.0)
		_replay_cam_end = kick_pos + back_dir * 5.2 + Vector3(0.0, 2.4, 0.0)
		_replay_look_smoothed = Vector3(clampf(impact_pos.x * 0.5, -2.5, 2.5), 1.35, _replay_goal_z + pitch_side_sign * 0.5)
	else:
		# Default Preset GOAL_SIDE: low broadcast crane opposite the strike angle
		_replay_angle_id = "GOAL_SIDE"
		_replay_cam_start = Vector3(side_x * 5.85, 1.32, _replay_goal_z + pitch_side_sign * 6.40)
		_replay_cam_end = Vector3(side_x * 4.55, 1.54, _replay_goal_z + pitch_side_sign * 3.10)
		_replay_look_smoothed = Vector3(clampf(impact_pos.x * 0.45, -2.2, 2.2), 1.25, _replay_goal_z + pitch_side_sign * 0.65)
	_replay_cam_initialized = false


func _enter_playback_phase() -> void:
	_phase = ReplayPhase.PLAYING
	_replays_played += 1
	_set_world_replay_mode(true)
	_apply_interpolated_frame(0.0, 0.0)
	var clip_len: float = _get_clip_span_sec()
	replay_started.emit(_playback_speed, clip_len)


func _get_clip_span_sec() -> float:
	if _clip_frames.size() < 2:
		return 0.5
	var t0: float = float(_clip_frames[0].get("t", 0.0))
	var t1: float = float(_clip_frames[_clip_frames.size() - 1].get("t", t0 + 0.5))
	return maxf(t1 - t0, 0.25)


func _step_playback(delta: float) -> void:
	var clip_span: float = _get_clip_span_sec()
	var delta_sim: float = delta * _playback_speed
	_playback_cursor_sec += delta_sim
	_playback_wall_elapsed += delta

	var clamped_cursor: float = minf(_playback_cursor_sec, clip_span)
	_apply_interpolated_frame(clamped_cursor, delta_sim)

	var reached_end: bool = _playback_cursor_sec >= clip_span
	var reached_wall_cap: bool = _playback_max_wall_sec > 0.1 and _playback_wall_elapsed >= _playback_max_wall_sec
	if reached_end or reached_wall_cap:
		_begin_wipe_out()


func _apply_interpolated_frame(cursor_sec: float, delta_sim: float) -> void:
	if _clip_frames.is_empty():
		return
	var t0: float = float(_clip_frames[0].get("t", 0.0))
	var target_t: float = t0 + cursor_sec

	var idx_a: int = 0
	var idx_b: int = 0
	var alpha: float = 0.0
	var n: int = _clip_frames.size()
	for i: int in range(n - 1):
		var ta: float = float(_clip_frames[i].get("t", 0.0))
		var tb: float = float(_clip_frames[i + 1].get("t", ta))
		if target_t <= tb or i == n - 2:
			idx_a = i
			idx_b = i + 1
			var denom: float = maxf(tb - ta, 0.0001)
			alpha = clampf((target_t - ta) / denom, 0.0, 1.0)
			break

	var fa: Dictionary = _clip_frames[idx_a]
	var fb: Dictionary = _clip_frames[idx_b]

	# 1. Interpolate ball transform & luminous ribbon trail
	var bp_a: Vector3 = fa.get("ball_pos", Vector3.ZERO) as Vector3
	var bp_b: Vector3 = fb.get("ball_pos", bp_a) as Vector3
	var ball_pos: Vector3 = bp_a.lerp(bp_b, alpha)
	var bq_a: Quaternion = fa.get("ball_quat", Quaternion.IDENTITY) as Quaternion
	var bq_b: Quaternion = fb.get("ball_quat", bq_a) as Quaternion
	var bv_a: Vector3 = fa.get("ball_vel", Vector3.ZERO) as Vector3
	var bv_b: Vector3 = fb.get("ball_vel", bv_a) as Vector3
	var ball_vel: Vector3 = bv_a.lerp(bv_b, alpha)

	if _ball != null and is_instance_valid(_ball):
		_ball.global_position = ball_pos
		_ball.global_basis = Basis(bq_a.slerp(bq_b, alpha))
		_ball.force_update_transform()
	if _ball_trail != null and is_instance_valid(_ball_trail):
		_ball_trail.push_replay_sample(ball_pos, ball_vel.length(), maxf(delta_sim, 0.004))

	# 2. Interpolate all players (User + AI + GKs + Referee) positions, facings & exact mocap anim_name/anim_time!
	var ents_a: Dictionary = fa.get("entities", {}) as Dictionary
	var ents_b: Dictionary = fb.get("entities", ents_a) as Dictionary
	if _user_player != null and is_instance_valid(_user_player):
		_apply_character_interp(_user_player, _user_player.get_animator(), ents_a, ents_b, alpha)
	for ai: FieldPlayerAI in _ai_players:
		if ai != null and is_instance_valid(ai) and ai.is_active():
			_apply_character_interp(ai, ai.get_animator(), ents_a, ents_b, alpha)
	for gk: GoalkeeperAI in _goalkeepers:
		if gk != null and is_instance_valid(gk) and gk.visible:
			_apply_character_interp(gk, gk.get_animator(), ents_a, ents_b, alpha)
	if _referee != null and is_instance_valid(_referee) and _referee.visible and _referee.has_method("get_animator"):
		var ref_anim: PlayerAnimator = _referee.call("get_animator") as PlayerAnimator
		_apply_character_interp(_referee, ref_anim, ents_a, ents_b, alpha)

	# 3. Interpolate reactive goal net bulge shaders in slow motion!
	var nets_a: Dictionary = fa.get("nets", {}) as Dictionary
	var nets_b: Dictionary = fb.get("nets", nets_a) as Dictionary
	for damper: GoalNetDamper in _goal_dampers:
		if damper != null and is_instance_valid(damper):
			var sa_var: Variant = nets_a.get(damper.goal_id, {})
			var sb_var: Variant = nets_b.get(damper.goal_id, sa_var)
			if sa_var is Dictionary and sb_var is Dictionary:
				damper.apply_replay_state(sa_var as Dictionary, sb_var as Dictionary, alpha)

	# 4. Smooth low goal-side cinematic dolly camera tracking ball -> diving GK -> vibrating net!
	if _camera_rig != null and is_instance_valid(_camera_rig):
		var clip_span: float = _get_clip_span_sec()
		var progress: float = clampf(cursor_sec / maxf(clip_span, 0.1), 0.0, 1.0)
		var smooth_p: float = progress * progress * (3.0 - 2.0 * progress)
		var cam_pos: Vector3 = _replay_cam_start.lerp(_replay_cam_end, smooth_p)
		# Pull aim smoothly from incoming ball toward the goal mouth / net bulge
		var goal_focus: Vector3 = Vector3(clampf(ball_pos.x * 0.65, -3.2, 3.2), clampf(ball_pos.y, 0.85, 2.15), _replay_goal_z + _replay_inward_z_sign * 0.45)
		var desired_look: Vector3 = ball_pos.lerp(goal_focus, smoothstep(0.35, 0.88, progress))
		desired_look.y = clampf(desired_look.y, 0.72, 2.35)
		var fov_deg: float = lerpf(40.0, 34.0, smooth_p)
		# Phase 3: crisp cinematic FOV punch-in exactly as the ball smashes the net
		if _replay_goal_cursor_sec > 0.0:
			var impact_gap: float = absf(cursor_sec - _replay_goal_cursor_sec)
			if impact_gap < 0.16:
				fov_deg -= 3.0 * (1.0 - impact_gap / 0.16)
		if not _replay_cam_initialized:
			_replay_look_smoothed = desired_look
			_replay_cam_initialized = true
			_camera_rig.enter_replay_camera(cam_pos, _replay_look_smoothed, fov_deg)
		else:
			_replay_look_smoothed = _replay_look_smoothed.lerp(desired_look, 0.18)
			_camera_rig.update_replay_camera(cam_pos, _replay_look_smoothed, fov_deg)


func _apply_character_interp(
	body: Node3D,
	anim: PlayerAnimator,
	ents_a: Dictionary,
	ents_b: Dictionary,
	alpha: float
) -> void:
	var id_key: int = body.get_instance_id()
	if not ents_a.has(id_key):
		return
	var sa: Dictionary = ents_a[id_key] as Dictionary
	var sb: Dictionary = ents_b.get(id_key, sa) as Dictionary
	var pa: Vector3 = sa.get("pos", body.global_position) as Vector3
	var pb: Vector3 = sb.get("pos", pa) as Vector3
	body.global_position = pa.lerp(pb, alpha)

	var vis: Node3D = body.get_node_or_null("VisualRoot") as Node3D
	if vis != null:
		var ya: float = float(sa.get("vis_yaw", vis.rotation.y))
		var yb: float = float(sb.get("vis_yaw", ya))
		vis.rotation = Vector3(0.0, lerp_angle(ya, yb, alpha), 0.0)
		var cshadow: MeshInstance3D = vis.get_node_or_null("ContactShadowMesh") as MeshInstance3D
		if cshadow != null:
			cshadow.position.y = 0.015 - maxf(body.global_position.y, 0.0)

	if anim != null:
		var pose_a_var: Variant = sa.get("pose", {})
		var pose_b_var: Variant = sb.get("pose", pose_a_var)
		var clip_a: String = str(sa.get("anim_name", ""))
		var clip_b: String = str(sb.get("anim_name", clip_a))
		var time_a: float = float(sa.get("anim_time", 0.0))
		var time_b: float = float(sb.get("anim_time", time_a))
		if pose_a_var is Dictionary and pose_b_var is Dictionary:
			anim.apply_replay_pose(pose_a_var as Dictionary, pose_b_var as Dictionary, alpha, clip_a, time_a, clip_b, time_b)


func are_world_overlays_hidden() -> bool:
	if _user_player != null and is_instance_valid(_user_player):
		if _user_player.is_selection_ring_visible():
			return false
	for ai: FieldPlayerAI in _ai_players:
		if ai != null and is_instance_valid(ai):
			var chev: Node3D = ai.get_node_or_null("DesmarqueChevron") as Node3D
			if chev != null and chev.visible:
				return false
	return true


func _begin_wipe_out() -> void:
	if _phase == ReplayPhase.WIPE_OUT or _phase == ReplayPhase.RECORDING:
		return
	_phase = ReplayPhase.WIPE_OUT
	_wipe_timer = wipe_out_duration_sec
	replay_wipe_started.emit("OUT")


func _finish_replay_cleanly() -> void:
	_set_world_replay_mode(false)
	if _camera_rig != null and is_instance_valid(_camera_rig):
		_camera_rig.exit_replay_camera()
	_clip_frames.clear()
	_phase = ReplayPhase.RECORDING
	clear_buffer()
	replay_finished.emit(_was_skipped)


func _set_world_replay_mode(enabled: bool) -> void:
	if _ball != null and is_instance_valid(_ball):
		_ball.set_replay_mode(enabled)
	if _ball_trail != null and is_instance_valid(_ball_trail):
		_ball_trail.set_replay_mode(enabled)
	if _user_player != null and is_instance_valid(_user_player):
		_user_player.set_replay_mode(enabled)
	for ai: FieldPlayerAI in _ai_players:
		if ai != null and is_instance_valid(ai):
			ai.set_replay_mode(enabled)
	for gk: GoalkeeperAI in _goalkeepers:
		if gk != null and is_instance_valid(gk):
			gk.set_replay_mode(enabled)
	if _referee != null and is_instance_valid(_referee) and _referee.has_method("set_replay_mode"):
		_referee.call("set_replay_mode", enabled)
	for damper: GoalNetDamper in _goal_dampers:
		if damper != null and is_instance_valid(damper):
			damper.set_replay_mode(enabled)
	if enabled:
		# Ensure predictive trajectory arc & target marker are cleanly hidden during Replay!
		var parent_n: Node = get_parent()
		if parent_n != null:
			var arc_node: Node = parent_n.get_node_or_null("TrajectoryArc3D")
			if arc_node != null and arc_node.has_method("hide_arc"):
				arc_node.call("hide_arc")
