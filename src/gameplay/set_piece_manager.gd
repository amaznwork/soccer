class_name SetPieceManager
extends Node3D
## Tactical Set-Piece Director managing Free Kicks (2-3 man jumping defensive wall, curved vanishing foam spray at y=0.012,
## low behind-kicker camera, Magnus + Height predictive arc), Corner Kicks (corner quadrant staging, angled box camera,
## controllable drop-zone ring, curved crosses & aerial headers), and Goal Kicks.

signal set_piece_started(piece_type: String, kicking_team: String, ball_pos: Vector3)
signal set_piece_executed(piece_type: String, kicking_team: String, launch_vel: Vector3)
signal set_piece_finished(piece_type: String)
signal wall_jumped(wall_count: int)
signal corner_header_connected(attacker: FieldPlayerAI, launch_vel: Vector3)

const SPRAY_SHADER_PATH: String = "res://assets/materials/referee_spray.gdshader"
const SPRAY_GROUND_Y: float = 0.012
const DROP_ZONE_GROUND_Y: float = 0.018
const PITCH_HALF_W: float = 27.0
const PITCH_HALF_L: float = 42.0

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _trajectory_arc: TrajectoryArc3D = null
var _ai_players: Array[FieldPlayerAI] = []
var _goalkeepers: Array[GoalkeeperAI] = []
var _referee: RefereeAI = null
var _audio_manager: StadiumAudioManager = null
var _instant_replay: InstantReplayManager = null

# Active set-piece state
var _active: bool = false
var _piece_type: String = "NONE" # NONE | FREE_KICK | CORNER_KICK | GOAL_KICK
var _kicking_team: String = "BLUE"
var _phase: String = "IDLE" # IDLE | AIMING | IN_FLIGHT
var _ball_spot: Vector3 = Vector3.ZERO
var _target_goal_z: float = -PITCH_HALF_L
var _ai_exec_timer: float = 0.0
var _flight_watch_timer: float = 0.0
var _camera_release_timer: float = 0.0

# Free Kick state (aim, wall, vanishing spray)
var _fk_base_dir: Vector3 = Vector3.FORWARD
var _fk_aim_yaw_offset: float = 0.0
var _fk_aim_dir: Vector3 = Vector3.FORWARD
var _wall_defenders: Array[FieldPlayerAI] = []
var _wall_center: Vector3 = Vector3.ZERO
var _spray_mesh_instance: MeshInstance3D = null
var _spray_ball_spot_mesh: MeshInstance3D = null
var _spray_material: ShaderMaterial = null
var _spray_alpha: float = 0.0
var _spray_fading: bool = false

# Corner Kick state (angled camera, tactical drop-zone indicator, box attackers)
var _corner_is_north: bool = true
var _corner_is_right: bool = true
var _corner_drop_pos: Vector3 = Vector3(0.0, 0.0, -35.0)
var _corner_charge_active: bool = false
var _corner_charge_ratio: float = 0.65
var _corner_drop_zone_root: Node3D = null
var _corner_drop_ring_mat: StandardMaterial3D = null
var _corner_pulse_clock: float = 0.0
var _corner_target_attacker: FieldPlayerAI = null
var _corner_header_armed: bool = false
var _corner_header_done: bool = false
var _corner_cam_tracking_active: bool = false
var _corner_cam_pos: Vector3 = Vector3.ZERO
var _corner_cam_look: Vector3 = Vector3.ZERO
var _corner_control_swap_timer: float = 0.0
var _corner_control_swapped: bool = false

# Telemetry flags for QA verification
var _wall_jumped_ever: bool = false
var _wall_jump_peak_y_max: float = 0.0
var _spray_drawn_ever: bool = false
var _free_kick_executed_ever: bool = false
var _corner_executed_ever: bool = false
var _corner_camera_tracked_ball: bool = false
var _goal_kick_executed_ever: bool = false
var _last_free_kick_clip: String = ""


func _ready() -> void:
	add_to_group("set_piece_manager")
	top_level = true
	global_transform = Transform3D.IDENTITY
	_ensure_visuals()


func set_references(
	player: PlayerController,
	ball: SoccerBall,
	camera: FollowCamera,
	shot_ctrl: ShotController,
	traj_arc: TrajectoryArc3D,
	ai_players: Array[FieldPlayerAI],
	goalkeepers: Array[GoalkeeperAI],
	referee: RefereeAI,
	audio_mgr: StadiumAudioManager,
	instant_replay: InstantReplayManager
) -> void:
	_player = player
	_ball = ball
	_camera = camera
	_shot_controller = shot_ctrl
	_trajectory_arc = traj_arc
	_ai_players = ai_players
	_goalkeepers = goalkeepers
	_referee = referee
	_audio_manager = audio_mgr
	_instant_replay = instant_replay

	if _shot_controller != null and not _shot_controller.shot_executed.is_connected(_on_shot_controller_executed):
		_shot_controller.shot_executed.connect(_on_shot_controller_executed)


func _ensure_visuals() -> void:
	if _spray_material == null:
		var sh: Shader = load(SPRAY_SHADER_PATH) as Shader
		_spray_material = ShaderMaterial.new()
		if sh != null:
			_spray_material.shader = sh
		_spray_material.set_shader_parameter("foam_color", Color(0.97, 0.99, 1.0))
		_spray_material.set_shader_parameter("opacity", 0.0)

	if _spray_mesh_instance == null:
		_spray_mesh_instance = MeshInstance3D.new()
		_spray_mesh_instance.name = "RefereeSprayWallArc"
		_spray_mesh_instance.material_override = _spray_material
		_spray_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_spray_mesh_instance.visible = false
		add_child(_spray_mesh_instance)

	if _spray_ball_spot_mesh == null:
		_spray_ball_spot_mesh = MeshInstance3D.new()
		_spray_ball_spot_mesh.name = "RefereeSprayBallSpot"
		_spray_ball_spot_mesh.material_override = _spray_material
		_spray_ball_spot_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_spray_ball_spot_mesh.visible = false
		add_child(_spray_ball_spot_mesh)

	if _corner_drop_zone_root == null:
		_build_corner_drop_zone_indicator()


func _build_corner_drop_zone_indicator() -> void:
	_corner_drop_zone_root = Node3D.new()
	_corner_drop_zone_root.name = "CornerDropZoneIndicator"
	_corner_drop_zone_root.visible = false
	add_child(_corner_drop_zone_root)

	_corner_drop_ring_mat = StandardMaterial3D.new()
	_corner_drop_ring_mat.albedo_color = Color(1.0, 0.88, 0.22, 0.72)
	_corner_drop_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_corner_drop_ring_mat.emission_enabled = true
	_corner_drop_ring_mat.emission = Color(1.0, 0.84, 0.16)
	_corner_drop_ring_mat.emission_energy_multiplier = 1.9
	_corner_drop_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_corner_drop_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Build sleek outer dashed tactical ring + subtle inner dot at y = DROP_ZONE_GROUND_Y
	var ring_mesh: ArrayMesh = _create_flat_ring_mesh(1.55, 1.85, 36)
	var ring_mi: MeshInstance3D = MeshInstance3D.new()
	ring_mi.name = "OuterRing"
	ring_mi.mesh = ring_mesh
	ring_mi.material_override = _corner_drop_ring_mat
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_corner_drop_zone_root.add_child(ring_mi)

	var inner_mesh: ArrayMesh = _create_flat_ring_mesh(0.0, 0.32, 20)
	var inner_mi: MeshInstance3D = MeshInstance3D.new()
	inner_mi.name = "InnerDot"
	inner_mi.mesh = inner_mesh
	inner_mi.material_override = _corner_drop_ring_mat
	inner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_corner_drop_zone_root.add_child(inner_mi)


func _create_flat_ring_mesh(r_inner: float, r_outer: float, segments: int) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(segments):
		var a0: float = TAU * float(i) / float(segments)
		var a1: float = TAU * float(i + 1) / float(segments)
		var c0: float = cos(a0)
		var s0: float = sin(a0)
		var c1: float = cos(a1)
		var s1: float = sin(a1)
		var p_in0: Vector3 = Vector3(c0 * r_inner, 0.0, s0 * r_inner)
		var p_out0: Vector3 = Vector3(c0 * r_outer, 0.0, s0 * r_outer)
		var p_in1: Vector3 = Vector3(c1 * r_inner, 0.0, s1 * r_inner)
		var p_out1: Vector3 = Vector3(c1 * r_outer, 0.0, s1 * r_outer)

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(float(i) / float(segments), 0.0))
		st.add_vertex(p_in0)
		st.set_uv(Vector2(float(i) / float(segments), 1.0))
		st.add_vertex(p_out0)
		st.set_uv(Vector2(float(i + 1) / float(segments), 1.0))
		st.add_vertex(p_out1)

		st.set_uv(Vector2(float(i) / float(segments), 0.0))
		st.add_vertex(p_in0)
		st.set_uv(Vector2(float(i + 1) / float(segments), 1.0))
		st.add_vertex(p_out1)
		st.set_uv(Vector2(float(i + 1) / float(segments), 0.0))
		st.add_vertex(p_in1)

	st.generate_normals()
	return st.commit()


func _build_curved_spray_arc_mesh(center: Vector3, forward_dir: Vector3, arc_width: float, curve_depth: float, ribbon_w: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fwd: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var segs: int = 24
	var half_w: float = ribbon_w * 0.5
	var pts: Array[Vector3] = []
	for i: int in range(segs + 1):
		var u: float = float(i) / float(segs)
		var s: float = (u - 0.5) * 2.0 # [-1..+1]
		var bend: float = (1.0 - s * s) * curve_depth
		var p: Vector3 = center + right * (s * arc_width * 0.5) - fwd * bend
		p.y = SPRAY_GROUND_Y
		pts.append(p)

	for i: int in range(segs):
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var tang: Vector3 = (p1 - p0).normalized()
		var n_side: Vector3 = tang.cross(Vector3.UP).normalized()

		var v0a: Vector3 = p0 - n_side * half_w
		var v0b: Vector3 = p0 + n_side * half_w
		var v1a: Vector3 = p1 - n_side * half_w
		var v1b: Vector3 = p1 + n_side * half_w

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(v0a)
		st.set_uv(Vector2(u0, 1.0))
		st.add_vertex(v0b)
		st.set_uv(Vector2(u1, 1.0))
		st.add_vertex(v1b)

		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(v0a)
		st.set_uv(Vector2(u1, 1.0))
		st.add_vertex(v1b)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(v1a)

	st.generate_normals()
	return st.commit()


# ==============================================================================
# BLOQUE 2 — FREE KICK WITH REAL 2-3 MAN WALL & WHITE REFEREE SPRAY
# ==============================================================================

func start_free_kick(kicking_team: String, foul_pos: Vector3, preferred_wall_size: int = 2) -> void:
	cancel_set_piece(false)
	_ensure_visuals()
	if _ball == null:
		return

	_active = true
	_piece_type = "FREE_KICK"
	_kicking_team = kicking_team
	_phase = "AIMING"
	_target_goal_z = -PITCH_HALF_L if kicking_team == "BLUE" else PITCH_HALF_L

	var ball_r: float = _ball.get_radius()
	_ball_spot = Vector3(
		clampf(foul_pos.x, -23.0, 23.0),
		ball_r + 0.015,
		clampf(foul_pos.z, -38.5, 38.5)
	)
	_ball.global_position = _ball_spot
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(_ball_spot)
	_ball.force_update_transform()

	var goal_pt: Vector3 = Vector3(0.0, 0.0, _target_goal_z)
	var to_goal: Vector3 = Vector3(goal_pt.x - _ball_spot.x, 0.0, goal_pt.z - _ball_spot.z)
	_fk_base_dir = to_goal.normalized() if to_goal.length_squared() > 0.05 else Vector3(0.0, 0.0, -1.0 if kicking_team == "BLUE" else 1.0)
	_fk_aim_yaw_offset = 0.0
	_fk_aim_dir = _fk_base_dir

	# 1. Place kicker behind the ball facing the goal
	var kicker_pos: Vector3 = Vector3(_ball_spot.x, 0.0, _ball_spot.z) - _fk_base_dir * 1.48
	kicker_pos.x = clampf(kicker_pos.x, -25.5, 25.5)
	kicker_pos.z = clampf(kicker_pos.z, -40.0, 40.0)
	if kicking_team == "BLUE" and _player != null:
		_player.reset_to_position(kicker_pos, _fk_base_dir)
		_player.set_controls_locked(true)
		if _shot_controller != null:
			_shot_controller.cancel_charge()
			_shot_controller.set_aim_override(true, _fk_aim_dir)
			_shot_controller.set_height_ratio(0.46)
			_shot_controller.set_spin_vector(Vector2(-0.48 if _ball_spot.x >= 0.0 else 0.48, 0.14))

	# 2. Gather 2 to 3 defenders and align a real shoulder-to-shoulder defensive wall covering the near post
	_wall_defenders.clear()
	var def_team: String = "RED" if kicking_team == "BLUE" else "BLUE"
	var dist_to_goal: float = Vector2(goal_pt.x - _ball_spot.x, goal_pt.z - _ball_spot.z).length()
	var wall_count: int = clampi(preferred_wall_size, 2, 3)
	if dist_to_goal <= 20.5 and absf(_ball_spot.x) <= 5.5 and preferred_wall_size >= 3:
		wall_count = 3

	var near_post_x: float = clampf(signf(_ball_spot.x) * 2.75 if absf(_ball_spot.x) > 0.4 else -2.35, -3.1, 3.1)
	var to_near_post: Vector3 = Vector3(near_post_x - _ball_spot.x, 0.0, _target_goal_z - _ball_spot.z).normalized()
	var wall_dist: float = clampf(dist_to_goal * 0.40, 6.2, 8.6)
	_wall_center = Vector3(_ball_spot.x, 0.0, _ball_spot.z) + to_near_post * wall_dist
	_wall_center.x = clampf(_wall_center.x, -21.0, 21.0)
	_wall_center.z = clampf(_wall_center.z, -36.5, 36.5)

	var wall_right: Vector3 = to_near_post.cross(Vector3.UP).normalized()
	var candidates: Array[FieldPlayerAI] = []
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == def_team:
			candidates.append(ai)

	var placed: int = 0
	for ai: FieldPlayerAI in candidates:
		if placed < wall_count:
			var offset_idx: float = float(placed) - float(wall_count - 1) * 0.5
			var wp: Vector3 = _wall_center + wall_right * (offset_idx * 0.88)
			ai.set_wall_stance(wp, -to_near_post)
			_wall_defenders.append(ai)
			placed += 1
		else:
			# Remaining defender guards the penalty spot / back post
			ai.clear_set_piece_role()
			ai.set_match_frozen(true)
			ai.global_position = Vector3(-signf(_ball_spot.x + 0.1) * 4.6, 0.0, clampf(_target_goal_z + (8.2 if kicking_team == "BLUE" else -8.2), -36.0, 36.0))
			ai.force_update_transform()

	# Position attacking teammates cleanly around the edge of the box for a short layoff or rebound!
	var mate_idx: int = 0
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == kicking_team:
			ai.clear_set_piece_role()
			ai.set_match_frozen(true)
			var side_s: float = 1.0 if mate_idx == 0 else -1.0
			var mate_p: Vector3 = Vector3(
				clampf(_ball_spot.x + side_s * (4.2 if mate_idx == 0 else 7.5), -20.0, 20.0),
				0.0,
				clampf(_ball_spot.z + (-2.8 if kicking_team == "BLUE" else 2.8), -34.0, 34.0)
			)
			ai.global_position = mate_p
			ai.force_update_transform()
			mate_idx += 1

	# Position defending GK biased slightly toward far post behind the wall!
	for gk: GoalkeeperAI in _goalkeepers:
		if is_instance_valid(gk) and gk.visible and gk.team_id == def_team:
			gk.reset_to_goal()
			var far_shift: float = -signf(near_post_x) * 1.15
			gk.global_position.x = clampf(far_shift, -2.15, 2.15)
			gk.force_update_transform()

	# 3. Paint crisp white FIFA vanishing spray arc at y = 0.012 right in front of the wall + ball spot!
	var spray_center: Vector3 = _wall_center - to_near_post * 0.56
	var spray_width: float = maxf(float(maxi(_wall_defenders.size(), 2)) * 1.05 + 0.65, 2.45)
	_spray_mesh_instance.mesh = _build_curved_spray_arc_mesh(spray_center, to_near_post, spray_width, 0.24, 0.16)
	_spray_mesh_instance.visible = true

	var ball_arc_center: Vector3 = Vector3(_ball_spot.x, 0.0, _ball_spot.z) - _fk_base_dir * 0.22
	_spray_ball_spot_mesh.mesh = _build_curved_spray_arc_mesh(ball_arc_center, _fk_base_dir, 0.72, 0.14, 0.11)
	_spray_ball_spot_mesh.visible = true

	_spray_alpha = 0.94
	_spray_fading = false
	_spray_drawn_ever = true
	if _spray_material != null:
		_spray_material.set_shader_parameter("opacity", _spray_alpha)

	# 4. Position referee cleanly to the side monitoring the wall line
	if _referee != null and is_instance_valid(_referee):
		var ref_side: float = 1.0 if _ball_spot.x <= 0.0 else -1.0
		var ref_watch: Vector3 = _wall_center + wall_right * (ref_side * 5.2) - to_near_post * 1.8
		_referee.reset_to_position(ref_watch, _wall_center - ref_watch)
		_referee.set_set_piece_watch(ref_watch, _wall_center)

	# 5. Low cinematic behind-the-kicker camera looking past the wall & white spray toward goal!
	if _trajectory_arc != null:
		_trajectory_arc.set_free_kick_style(true)
	if kicking_team == "BLUE":
		_update_free_kick_camera()
		_update_free_kick_preview_arc(0.76)
	else:
		_ai_exec_timer = 1.25

	if _audio_manager != null:
		_audio_manager.play_referee_whistle("kickoff", _referee.global_position if _referee != null else Vector3.INF)

	set_piece_started.emit("FREE_KICK", kicking_team, _ball_spot)


func _update_free_kick_camera() -> void:
	if _camera == null:
		return
	var right: Vector3 = _fk_aim_dir.cross(Vector3.UP).normalized()
	var cam_pos: Vector3 = Vector3(_ball_spot.x, 0.0, _ball_spot.z) - _fk_aim_dir * 5.35 + right * 0.52 + Vector3(0.0, 1.58, 0.0)
	var look_pt: Vector3 = Vector3(_ball_spot.x, 0.0, _ball_spot.z) + _fk_aim_dir * 16.5 + Vector3(0.0, 1.48, 0.0)
	if not _camera.is_cinematic_override_active():
		_camera.enter_cinematic_override(cam_pos, look_pt, 43.0)
	else:
		_camera.update_cinematic_override(cam_pos, look_pt, 43.0)


func _update_free_kick_preview_arc(preview_power: float) -> void:
	if _trajectory_arc == null or _shot_controller == null or _ball == null:
		return
	if _shot_controller.is_charging():
		return
	var vel: Vector3 = _shot_controller.compute_launch_velocity(preview_power, _shot_controller.get_height_ratio(), _fk_aim_dir)
	var spin: Vector3 = _shot_controller.compute_spin_angular_velocity(preview_power, _shot_controller.get_spin_vector(), _fk_aim_dir)
	var cam_node: Camera3D = _camera.get_camera() if _camera != null else null
	_trajectory_arc.update_arc(
		_ball.global_position,
		vel,
		spin,
		_ball.config,
		preview_power,
		1.65,
		BallTrajectorySolver.get_fixed_dt(),
		cam_node
	)


func execute_scripted_free_kick(
	aim_dir_xz: Vector3,
	power_ratio: float = 0.84,
	height_ratio: float = 0.44,
	spin_2d: Vector2 = Vector2(-0.56, 0.24)
) -> Vector3:
	if not _active or _piece_type != "FREE_KICK" or _ball == null or _shot_controller == null:
		return Vector3.ZERO
	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.001:
		_fk_aim_dir = flat.normalized()
	_shot_controller.set_aim_override(true, _fk_aim_dir)
	_shot_controller.set_height_ratio(height_ratio)
	_shot_controller.set_spin_vector(spin_2d)

	var launch_vel: Vector3 = _shot_controller.compute_launch_velocity(power_ratio, height_ratio, _fk_aim_dir)
	var spin_3d: Vector3 = _shot_controller.compute_spin_angular_velocity(power_ratio, spin_2d, _fk_aim_dir)
	var impact_pos: Vector3 = _ball.global_position

	if _player != null and _kicking_team == "BLUE":
		_player.notify_shot_released(power_ratio, spin_2d.x, "FREE_KICK")
		if _player.get_animator() != null:
			_last_free_kick_clip = _player.get_animator().get_last_kick_clip()
	_ball.apply_kick(launch_vel, spin_3d, power_ratio)

	if _instant_replay != null and _player != null:
		_instant_replay.mark_kick_moment(_player.get_instance_id(), _last_free_kick_clip)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(impact_pos, power_ratio, spin_3d.length(), false)
	if _trajectory_arc != null:
		_trajectory_arc.hide_arc()

	_on_free_kick_launched(launch_vel)
	return launch_vel


func _execute_short_free_kick_pass() -> bool:
	if _player == null or _ball == null:
		return false
	var target_mate: FieldPlayerAI = null
	var best_d: float = 999.0
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == _kicking_team:
			var d: float = ai.global_position.distance_to(_ball_spot)
			if d < best_d:
				best_d = d
				target_mate = ai
	if target_mate == null:
		return false
	var launch_v: Vector3 = _player.execute_ground_pass(target_mate.global_position, 15.5)
	if _instant_replay != null:
		_instant_replay.mark_kick_moment(_player.get_instance_id(), _player.get_animator().get_last_kick_clip() if _player.get_animator() != null else "kick_soccerball_2")
	if _audio_manager != null:
		_audio_manager.play_ball_kick(_ball.global_position, 0.36, 0.0, false)
	if _trajectory_arc != null:
		_trajectory_arc.hide_arc()
	_on_free_kick_launched(launch_v)
	return true


func _on_free_kick_launched(launch_vel: Vector3) -> void:
	if _phase == "IN_FLIGHT":
		return
	_phase = "IN_FLIGHT"
	_free_kick_executed_ever = true
	_flight_watch_timer = 1.65
	_camera_release_timer = 0.62
	_spray_fading = true

	if _shot_controller != null:
		_shot_controller.set_aim_override(false)

	# Synchronized wall jump right as the free kick leaves the boot!
	var jumped_count: int = 0
	for w_def: FieldPlayerAI in _wall_defenders:
		if is_instance_valid(w_def) and w_def.is_in_wall():
			w_def.trigger_wall_jump()
			jumped_count += 1
	if jumped_count > 0:
		_wall_jumped_ever = true
		wall_jumped.emit(jumped_count)

	if _player != null:
		_player.set_controls_locked(false)
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and not ai.is_in_wall():
			ai.set_match_frozen(false)
	if _referee != null:
		_referee.resume_open_play()

	set_piece_executed.emit("FREE_KICK", _kicking_team, launch_vel)


# ==============================================================================
# BLOQUE 3 — CORNER KICKS & GOAL KICKS
# ==============================================================================

func start_corner_kick(kicking_team: String, is_north_end: bool, is_right_side: bool) -> void:
	cancel_set_piece(false)
	_ensure_visuals()
	if _ball == null:
		return

	_active = true
	_piece_type = "CORNER_KICK"
	_kicking_team = kicking_team
	_phase = "AIMING"
	_corner_is_north = is_north_end
	_corner_is_right = is_right_side
	_corner_charge_active = false
	_corner_charge_ratio = 0.72
	_corner_header_armed = false
	_corner_header_done = false
	_corner_target_attacker = null
	_target_goal_z = -PITCH_HALF_L if is_north_end else PITCH_HALF_L

	var side_x: float = 1.0 if is_right_side else -1.0
	var end_z: float = -1.0 if is_north_end else 1.0
	var ball_r: float = _ball.get_radius()
	_ball_spot = Vector3(side_x * 26.20, ball_r + 0.015, end_z * 41.20)
	_ball.global_position = _ball_spot
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(_ball_spot)
	_ball.force_update_transform()

	# Default drop zone near central-near 6-yard edge ready for header/volley!
	_corner_drop_pos = Vector3(side_x * 1.4, 0.0, _target_goal_z - end_z * 6.4)
	if _corner_drop_zone_root != null:
		_corner_drop_zone_root.global_position = Vector3(_corner_drop_pos.x, DROP_ZONE_GROUND_Y, _corner_drop_pos.z)
		_corner_drop_zone_root.visible = true

	# Place kicker right behind the corner quadrant facing into the box
	var into_box: Vector3 = Vector3(_corner_drop_pos.x - _ball_spot.x, 0.0, _corner_drop_pos.z - _ball_spot.z).normalized()
	var kicker_pos: Vector3 = Vector3(_ball_spot.x, 0.0, _ball_spot.z) - into_box * 1.45
	kicker_pos.x = clampf(kicker_pos.x, -28.2, 28.2)
	kicker_pos.z = clampf(kicker_pos.z, -43.2, 43.2)

	if kicking_team == "BLUE" and _player != null:
		_player.reset_to_position(kicker_pos, into_box)
		_player.set_controls_locked(true)
		if _shot_controller != null:
			_shot_controller.cancel_charge()

	# Position attacking teammates inside the penalty box with defending markers!
	var atk_idx: int = 0
	var def_idx: int = 0
	var atk_spots: Array[Vector3] = [
		Vector3(side_x * 1.2, 0.0, _target_goal_z - end_z * 7.8),
		Vector3(-side_x * 3.4, 0.0, _target_goal_z - end_z * 9.2),
	]
	var def_spots: Array[Vector3] = [
		Vector3(side_x * 2.5, 0.0, _target_goal_z - end_z * 5.8),
		Vector3(-side_x * 2.2, 0.0, _target_goal_z - end_z * 7.8),
		Vector3(0.2, 0.0, _target_goal_z - end_z * 11.4),
	]

	for ai: FieldPlayerAI in _ai_players:
		if not is_instance_valid(ai) or not ai.is_active():
			continue
		ai.clear_set_piece_role()
		ai.set_match_frozen(true)
		if ai.team_id == kicking_team:
			var sp: Vector3 = atk_spots[mini(atk_idx, atk_spots.size() - 1)]
			ai.global_position = sp
			ai.velocity = Vector3.ZERO
			ai.force_update_transform()
			if atk_idx == 0:
				_corner_target_attacker = ai
			atk_idx += 1
		else:
			var dp: Vector3 = def_spots[mini(def_idx, def_spots.size() - 1)]
			ai.global_position = dp
			ai.velocity = Vector3.ZERO
			ai.force_update_transform()
			def_idx += 1

	# Position defending GK squarely commanding the 6-yard line
	var def_team: String = "RED" if kicking_team == "BLUE" else "BLUE"
	for gk: GoalkeeperAI in _goalkeepers:
		if is_instance_valid(gk) and gk.visible and gk.team_id == def_team:
			gk.reset_to_goal()
			gk.global_position = Vector3(side_x * 0.85, 0.0, _target_goal_z - end_z * 1.45)
			gk.force_update_transform()

	# Position referee on edge of penalty box observing box duels
	if _referee != null and is_instance_valid(_referee):
		var ref_corner_pos: Vector3 = Vector3(-side_x * 8.5, 0.0, _target_goal_z - end_z * 16.5)
		_referee.reset_to_position(ref_corner_pos, _corner_drop_pos - ref_corner_pos)
		_referee.set_set_piece_watch(ref_corner_pos, _corner_drop_pos)

	if kicking_team == "BLUE":
		_update_corner_camera()
	else:
		_ai_exec_timer = 1.10

	if _audio_manager != null:
		_audio_manager.play_referee_whistle("kickoff", _referee.global_position if _referee != null else Vector3.INF)

	set_piece_started.emit("CORNER_KICK", kicking_team, _ball_spot)


func _update_corner_camera() -> void:
	if _camera == null:
		return
	var side_x: float = 1.0 if _corner_is_right else -1.0
	var end_z: float = -1.0 if _corner_is_north else 1.0
	# Cinematic corner-flag broadcast angle framing kicker in foreground + 6-yard box + drop zone!
	var cam_pos: Vector3 = Vector3(side_x * 31.4, 3.55, end_z * 44.2)
	var look_pt: Vector3 = _corner_drop_pos.lerp(Vector3(0.0, 1.3, _target_goal_z - end_z * 4.5), 0.30) + Vector3(0.0, 1.05, 0.0)
	_corner_cam_pos = cam_pos
	_corner_cam_look = look_pt
	if not _camera.is_cinematic_override_active():
		_camera.enter_cinematic_override(cam_pos, look_pt, 46.0)
	else:
		_camera.update_cinematic_override(cam_pos, look_pt, 46.0)


func _update_corner_flight_camera(delta: float) -> void:
	if _camera == null or _ball == null:
		return
	var side_x: float = 1.0 if _corner_is_right else -1.0
	var end_z: float = -1.0 if _corner_is_north else 1.0
	var bpos: Vector3 = _ball.global_position
	var box_center: Vector3 = Vector3(0.0, 1.35, _target_goal_z - end_z * 5.2)

	# Immediately sweep from the corner flag to an elevated box-broadcast angle framing the ball in flight,
	# the leaping attacker, the goalkeeper, and the entire goal mouth!
	var desired_cam: Vector3 = Vector3(
		clampf(side_x * 13.5 + bpos.x * 0.22, -20.0, 20.0),
		5.45,
		_target_goal_z - end_z * 17.5
	)
	var desired_look: Vector3 = bpos.lerp(box_center, 0.42)
	desired_look.y = clampf(desired_look.y, 1.0, 2.8)

	var alpha: float = 1.0 - exp(-6.8 * delta)
	_corner_cam_pos = _corner_cam_pos.lerp(desired_cam, alpha)
	_corner_cam_look = _corner_cam_look.lerp(desired_look, 1.0 - exp(-9.5 * delta))
	if not _camera.is_cinematic_override_active():
		_camera.enter_cinematic_override(_corner_cam_pos, _corner_cam_look, 44.0)
	else:
		_camera.update_cinematic_override(_corner_cam_pos, _corner_cam_look, 44.0)
	_corner_camera_tracked_ball = true


func _swap_user_into_corner_box() -> void:
	if _corner_control_swapped or _kicking_team != "BLUE" or _player == null:
		return
	_corner_control_swapped = true
	# Transfer active user control to the attacking receiver closest to the drop zone (never stranded at corner flag!)
	var swap_mate: FieldPlayerAI = null
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == "BLUE" and ai != _corner_target_attacker:
			swap_mate = ai
			break
	if swap_mate == null:
		swap_mate = _corner_target_attacker
	if swap_mate != null and is_instance_valid(swap_mate):
		var old_user_pos: Vector3 = _player.global_position
		var box_pos: Vector3 = swap_mate.global_position
		var to_goal: Vector3 = Vector3(0.0 - box_pos.x, 0.0, _target_goal_z - box_pos.z).normalized()
		_player.reset_to_position(box_pos, to_goal)
		_player.set_controls_locked(false)
		swap_mate.global_position = old_user_pos
		swap_mate.velocity = Vector3.ZERO
		swap_mate.force_update_transform()


func execute_corner_cross(target_drop_pos: Vector3 = Vector3.INF, power_ratio: float = 0.78) -> Vector3:
	if not _active or _piece_type != "CORNER_KICK" or _ball == null:
		return Vector3.ZERO
	if target_drop_pos != Vector3.INF:
		_corner_drop_pos = target_drop_pos

	var end_z: float = -1.0 if _corner_is_north else 1.0
	var origin: Vector3 = _ball.global_position
	var aerial_target: Vector3 = Vector3(_corner_drop_pos.x, 1.82, _corner_drop_pos.z)
	var flight_t: float = lerpf(1.22, 0.88, clampf(power_ratio, 0.25, 1.0))

	# Inswinging / curling corner Magnus spin bending toward the goal mouth!
	var spin_y: float = (22.0 if _corner_is_right else -22.0) * (-end_z)
	var spin_3d: Vector3 = Vector3(0.0, spin_y, 0.0)
	var launch_vel: Vector3 = _solve_curved_cross(origin, aerial_target, flight_t, spin_3d)

	if _kicking_team == "BLUE" and _player != null:
		_player.notify_shot_released(power_ratio, signf(spin_y) * 0.65, "CROSS")
		if _instant_replay != null and _player.get_animator() != null:
			_instant_replay.mark_kick_moment(_player.get_instance_id(), _player.get_animator().get_last_kick_clip())
	_ball.apply_kick(launch_vel, spin_3d, power_ratio)

	if _audio_manager != null:
		_audio_manager.play_ball_kick(origin, power_ratio, spin_3d.length(), true)

	if _corner_drop_zone_root != null:
		_corner_drop_zone_root.visible = false
	if _trajectory_arc != null:
		_trajectory_arc.hide_arc()

	_phase = "IN_FLIGHT"
	_corner_executed_ever = true
	_corner_header_armed = true
	_corner_header_done = false
	_corner_cam_tracking_active = true
	_corner_control_swapped = false
	_corner_control_swap_timer = 0.14
	_flight_watch_timer = 2.65
	_camera_release_timer = 2.65
	_update_corner_flight_camera(0.0167)

	# Unfreeze players and send target attacker surging straight into the drop zone for an aerial header!
	if _player != null:
		_player.set_controls_locked(false)
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active():
			ai.set_match_frozen(false)
	if _corner_target_attacker != null and is_instance_valid(_corner_target_attacker):
		_corner_target_attacker.set_qa_target_override(Vector3(_corner_drop_pos.x, 0.0, _corner_drop_pos.z))
	if _referee != null:
		_referee.resume_open_play()

	set_piece_executed.emit("CORNER_KICK", _kicking_team, launch_vel)
	return launch_vel


func on_touch_set_piece_charge_pressed() -> void:
	if not _active or _phase != "AIMING" or _kicking_team != "BLUE":
		return
	if _piece_type == "CORNER_KICK":
		_corner_charge_active = true
		_corner_charge_ratio = 0.34
	elif _piece_type == "FREE_KICK" and _shot_controller != null:
		_shot_controller.on_touch_shoot_pressed()


func on_touch_set_piece_charge_released() -> void:
	if not _active or _phase != "AIMING" or _kicking_team != "BLUE":
		return
	if _piece_type == "CORNER_KICK" and _corner_charge_active:
		_corner_charge_active = false
		execute_corner_cross(_corner_drop_pos, _corner_charge_ratio)
	elif _piece_type == "FREE_KICK" and _shot_controller != null:
		_shot_controller.on_touch_shoot_released()


func cycle_set_piece_curve_and_height() -> String:
	if not _active or _phase != "AIMING":
		return ""
	if _piece_type == "FREE_KICK" and _shot_controller != null:
		var cur_spin: Vector2 = _shot_controller.get_spin_vector()
		var next_x: float = -0.78 if cur_spin.x >= 0.0 else 0.78
		var next_h: float = 0.44 if _shot_controller.get_height_ratio() < 0.40 else 0.32
		_shot_controller.set_spin_vector(Vector2(next_x, 0.32))
		_shot_controller.set_height_ratio(next_h)
		return "COMBA %s • ALT %.0f%%" % ["IZQ" if next_x < 0.0 else "DER", next_h * 100.0]
	elif _piece_type == "CORNER_KICK":
		var end_z: float = -1.0 if _corner_is_north else 1.0
		if _corner_drop_pos.x > 0.5:
			_corner_drop_pos = Vector3(-2.4, 0.0, _target_goal_z - end_z * 7.2)
			return "2.º PALO"
		elif _corner_drop_pos.x < -0.5:
			_corner_drop_pos = Vector3(0.2, 0.0, _target_goal_z - end_z * 6.0)
			return "CENTRO ÁREA"
		else:
			_corner_drop_pos = Vector3(2.2, 0.0, _target_goal_z - end_z * 5.6)
			return "1.º PALO"
	return ""


func start_goal_kick(kicking_team: String, is_north_end: bool) -> void:
	cancel_set_piece(false)
	if _ball == null:
		return
	_active = true
	_piece_type = "GOAL_KICK"
	_kicking_team = kicking_team
	_phase = "AIMING"
	var end_z: float = -1.0 if is_north_end else 1.0
	var ball_r: float = _ball.get_radius()
	_ball_spot = Vector3(3.0, ball_r + 0.015, end_z * 37.2)
	_ball.global_position = _ball_spot
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(_ball_spot)
	_ball.force_update_transform()

	var upfield_dir: Vector3 = Vector3(0.0, 0.0, -end_z)
	if kicking_team == "BLUE" and _player != null:
		_player.reset_to_position(_ball_spot - upfield_dir * 1.25, upfield_dir)
		_player.set_controls_locked(false)
		for ai: FieldPlayerAI in _ai_players:
			if is_instance_valid(ai):
				ai.set_match_frozen(false)
		_goal_kick_executed_ever = true
		_active = false
		_piece_type = "NONE"
		_phase = "IDLE"
		set_piece_started.emit("GOAL_KICK", kicking_team, _ball_spot)
		set_piece_finished.emit("GOAL_KICK")
		return

	# AI goal kick launches clean long clearance upfield after brief pause
	_ai_exec_timer = 0.70
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai):
			ai.set_match_frozen(true)
	set_piece_started.emit("GOAL_KICK", kicking_team, _ball_spot)


func _solve_curved_cross(origin: Vector3, target_pt: Vector3, flight_time: float, spin_rad_s: Vector3) -> Vector3:
	var t_f: float = maxf(flight_time, 0.40)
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
# INPUT & PHYSICS LOOP
# ==============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _active or _phase != "AIMING" or _kicking_team != "BLUE":
		return

	if _piece_type == "FREE_KICK":
		if event.is_action_pressed("pass_or_switch"):
			get_viewport().set_input_as_handled()
			_execute_short_free_kick_pass()
	elif _piece_type == "CORNER_KICK":
		if event.is_action_pressed("shoot_charge") or event.is_action_pressed("pass_or_switch"):
			get_viewport().set_input_as_handled()
			_corner_charge_active = true
			_corner_charge_ratio = 0.30
		elif event.is_action_released("shoot_charge") or event.is_action_released("pass_or_switch"):
			if _corner_charge_active:
				get_viewport().set_input_as_handled()
				_corner_charge_active = false
				execute_corner_cross(_corner_drop_pos, _corner_charge_ratio)


func _physics_process(delta: float) -> void:
	# 1. Always smoothly fade vanishing referee spray after play resumes!
	if _spray_fading and _spray_alpha > 0.0:
		_spray_alpha = maxf(0.0, _spray_alpha - delta * 0.22)
		if _spray_material != null:
			_spray_material.set_shader_parameter("opacity", _spray_alpha)
		if _spray_alpha <= 0.01:
			_spray_fading = false
			if _spray_mesh_instance != null:
				_spray_mesh_instance.visible = false
			if _spray_ball_spot_mesh != null:
				_spray_ball_spot_mesh.visible = false

	if not _active:
		return

	# 2. AIMING phase
	if _phase == "AIMING":
		if _piece_type == "FREE_KICK":
			_process_free_kick_aim(delta)
		elif _piece_type == "CORNER_KICK":
			_process_corner_aim(delta)
		elif _piece_type == "GOAL_KICK":
			_ai_exec_timer -= delta
			if _ai_exec_timer <= 0.0:
				_execute_ai_goal_kick()
		return

	# 3. IN_FLIGHT phase (track wall jump peak, track corner ball in box, connect aerial header!)
	if _phase == "IN_FLIGHT":
		for w_def: FieldPlayerAI in _wall_defenders:
			if is_instance_valid(w_def):
				_wall_jump_peak_y_max = maxf(_wall_jump_peak_y_max, maxf(w_def.global_position.y, w_def.get_wall_jump_peak_y()))

		if _piece_type == "CORNER_KICK":
			if _corner_cam_tracking_active:
				_update_corner_flight_camera(delta)
			if not _corner_control_swapped:
				_corner_control_swap_timer -= delta
				if _corner_control_swap_timer <= 0.0:
					_swap_user_into_corner_box()
			if _corner_header_armed and not _corner_header_done:
				_try_connect_corner_aerial_header()

		if _camera_release_timer > 0.0:
			_camera_release_timer -= delta
			if _camera_release_timer <= 0.0 and _camera != null and _camera.is_cinematic_override_active():
				_corner_cam_tracking_active = false
				_camera.exit_cinematic_override()

		_flight_watch_timer -= delta
		if _flight_watch_timer <= 0.0:
			_finish_active_set_piece()


func _process_free_kick_aim(delta: float) -> void:
	if _kicking_team != "BLUE":
		_ai_exec_timer -= delta
		if _ai_exec_timer <= 0.0:
			var ai_aim: Vector3 = _fk_base_dir
			execute_scripted_free_kick(ai_aim, 0.78, 0.44, Vector2(0.45, 0.16))
		return

	var lr: float = Input.get_axis("move_left", "move_right")
	if absf(lr) > 0.05:
		_fk_aim_yaw_offset = clampf(_fk_aim_yaw_offset - lr * 0.95 * delta, deg_to_rad(-34.0), deg_to_rad(34.0))
	_fk_aim_dir = (Basis(Vector3.UP, _fk_aim_yaw_offset) * _fk_base_dir).normalized()

	if _shot_controller != null:
		_shot_controller.set_aim_override(true, _fk_aim_dir)
	if _player != null:
		var vis: Node3D = _player.get_node_or_null("VisualRoot") as Node3D
		if vis != null:
			vis.rotation.y = atan2(-_fk_aim_dir.x, -_fk_aim_dir.z)

	_update_free_kick_camera()
	_update_free_kick_preview_arc(0.76)


func _process_corner_aim(delta: float) -> void:
	_corner_pulse_clock += delta
	if _kicking_team != "BLUE":
		_ai_exec_timer -= delta
		if _ai_exec_timer <= 0.0:
			execute_corner_cross(_corner_drop_pos, 0.78)
		return

	var move_2d: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if move_2d.length_squared() > 0.02:
		var end_z: float = -1.0 if _corner_is_north else 1.0
		_corner_drop_pos.x = clampf(_corner_drop_pos.x + move_2d.x * 7.5 * delta, -8.5, 8.5)
		var min_z: float = _target_goal_z + 2.5 if _corner_is_north else _target_goal_z - 13.5
		var max_z: float = _target_goal_z + 13.5 if _corner_is_north else _target_goal_z - 2.5
		_corner_drop_pos.z = clampf(_corner_drop_pos.z + move_2d.y * 7.5 * delta * (-end_z), min_z, max_z)

	if _corner_charge_active:
		_corner_charge_ratio = clampf(_corner_charge_ratio + delta * 0.85, 0.30, 1.0)

	if _corner_drop_zone_root != null:
		_corner_drop_zone_root.global_position = Vector3(_corner_drop_pos.x, DROP_ZONE_GROUND_Y, _corner_drop_pos.z)
		var pulse_s: float = 1.0 + sin(_corner_pulse_clock * 5.2) * 0.07
		_corner_drop_zone_root.scale = Vector3(pulse_s, 1.0, pulse_s)
		if _corner_drop_ring_mat != null:
			var col: Color = Color(1.0, 0.88, 0.22, 0.76) if not _corner_charge_active else Color(0.24, 0.96, 1.0, 0.88)
			_corner_drop_ring_mat.albedo_color = col
			_corner_drop_ring_mat.emission = col

	_update_corner_camera()


func _try_connect_corner_aerial_header() -> void:
	if _ball == null or _corner_target_attacker == null or not is_instance_valid(_corner_target_attacker):
		return
	var bpos: Vector3 = _ball.global_position
	var flat_d: float = Vector2(bpos.x - _corner_target_attacker.global_position.x, bpos.z - _corner_target_attacker.global_position.z).length()
	if flat_d <= 2.45 and bpos.y >= 0.95 and bpos.y <= 2.85:
		_corner_header_done = true
		_corner_header_armed = false
		_corner_target_attacker.clear_qa_target_override()
		var target_corner_x: float = -2.25 if _corner_is_right else 2.25
		var goal_target: Vector3 = Vector3(target_corner_x, 1.55, _target_goal_z)
		var vel: Vector3 = _corner_target_attacker.execute_corner_header(goal_target)
		if _audio_manager != null:
			_audio_manager.play_ball_kick(bpos, 0.85, 8.0, true)
		corner_header_connected.emit(_corner_target_attacker, vel)


func _execute_ai_goal_kick() -> void:
	if _ball == null:
		_finish_active_set_piece()
		return
	var up_z: float = 1.0 if _ball_spot.z < 0.0 else -1.0
	var launch_vel: Vector3 = Vector3(randf_range(-4.0, 4.0), 11.5, up_z * 21.0)
	_ball.apply_kick(launch_vel, Vector3.ZERO, 0.82)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(_ball.global_position, 0.82, 0.0, false)
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai):
			ai.set_match_frozen(false)
	_goal_kick_executed_ever = true
	set_piece_executed.emit("GOAL_KICK", _kicking_team, launch_vel)
	_finish_active_set_piece()


func _on_shot_controller_executed(_power: float, launch_vel: Vector3, _spin: Vector3, _impact_pos: Vector3) -> void:
	if _active and _piece_type == "FREE_KICK" and _phase == "AIMING":
		if _player != null and _player.get_animator() != null:
			_last_free_kick_clip = _player.get_animator().get_last_kick_clip()
		_on_free_kick_launched(launch_vel)


func _finish_active_set_piece() -> void:
	var finished_type: String = _piece_type
	_corner_cam_tracking_active = false
	for w_def: FieldPlayerAI in _wall_defenders:
		if is_instance_valid(w_def):
			_wall_jump_peak_y_max = maxf(_wall_jump_peak_y_max, w_def.get_wall_jump_peak_y())
			w_def.clear_set_piece_role()
			w_def.set_match_frozen(false)
	_wall_defenders.clear()
	if _corner_target_attacker != null and is_instance_valid(_corner_target_attacker):
		_corner_target_attacker.clear_qa_target_override()
	if _camera != null and _camera.is_cinematic_override_active():
		_camera.exit_cinematic_override()
	if _corner_drop_zone_root != null:
		_corner_drop_zone_root.visible = false
	if _trajectory_arc != null:
		_trajectory_arc.set_free_kick_style(false)
	if _shot_controller != null:
		_shot_controller.set_aim_override(false)
	_active = false
	_piece_type = "NONE"
	_phase = "IDLE"
	set_piece_finished.emit(finished_type)


func cancel_set_piece(clear_spray_now: bool = true) -> void:
	_corner_cam_tracking_active = false
	for w_def: FieldPlayerAI in _wall_defenders:
		if is_instance_valid(w_def):
			_wall_jump_peak_y_max = maxf(_wall_jump_peak_y_max, w_def.get_wall_jump_peak_y())
			w_def.clear_set_piece_role()
			w_def.set_match_frozen(false)
	_wall_defenders.clear()
	if _corner_target_attacker != null and is_instance_valid(_corner_target_attacker):
		_corner_target_attacker.clear_qa_target_override()
	if _camera != null and _camera.is_cinematic_override_active():
		_camera.exit_cinematic_override()
	if _corner_drop_zone_root != null:
		_corner_drop_zone_root.visible = false
	if _trajectory_arc != null:
		_trajectory_arc.set_free_kick_style(false)
		_trajectory_arc.hide_arc()
	if _shot_controller != null:
		_shot_controller.set_aim_override(false)
	if clear_spray_now:
		_spray_alpha = 0.0
		_spray_fading = false
		if _spray_mesh_instance != null:
			_spray_mesh_instance.visible = false
		if _spray_ball_spot_mesh != null:
			_spray_ball_spot_mesh.visible = false
	_active = false
	_piece_type = "NONE"
	_phase = "IDLE"


# ==============================================================================
# TELEMETRY & STATE GETTERS
# ==============================================================================

func is_set_piece_active() -> bool:
	return _active


func get_active_piece_type() -> String:
	return _piece_type


func is_spray_visible() -> bool:
	return _spray_mesh_instance != null and _spray_mesh_instance.visible and _spray_alpha > 0.05


func was_spray_drawn() -> bool:
	return _spray_drawn_ever


func did_wall_jump() -> bool:
	return _wall_jumped_ever


func get_wall_jump_peak_y() -> float:
	var best: float = _wall_jump_peak_y_max
	for w_def: FieldPlayerAI in _wall_defenders:
		if is_instance_valid(w_def):
			best = maxf(best, maxf(w_def.global_position.y, w_def.get_wall_jump_peak_y()))
	return best


func get_wall_count() -> int:
	return _wall_defenders.size()


func was_free_kick_executed() -> bool:
	return _free_kick_executed_ever


func was_corner_executed() -> bool:
	return _corner_executed_ever


func did_corner_camera_track_ball() -> bool:
	return _corner_camera_tracked_ball


func did_corner_header_connect() -> bool:
	return _corner_header_done


func get_last_free_kick_clip() -> String:
	return _last_free_kick_clip
