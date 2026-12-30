class_name GoalNetDamper
extends Area3D
## Detects full-height goal-line crossings (Trigger layer) within <50ms, cushions the ball in the net, and drives amplified reactive net bulge.

signal goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float)
signal net_impacted(goal_id: String, impact_position: Vector3, speed_mps: float)

@export var goal_id: String = "NorthGoal"
@export_range(1.0, 20.0, 0.5) var linear_damping_rate: float = 10.5
@export_range(1.0, 20.0, 0.5) var angular_damping_rate: float = 7.0
@export_range(0.5, 6.0, 0.1) var goal_retrigger_cooldown: float = 3.2
@export var net_meshes: Array[MeshInstance3D] = []

const GOAL_HALF_WIDTH: float = 3.60
const GOAL_MAX_HEIGHT: float = 2.44
const GOAL_DEPTH: float = 2.20
const BALL_ENTRY_DEPTH: float = 0.11
const RIPPLE_MAX_DURATION: float = 2.2

var _tracked_balls: Array[RigidBody3D] = []
var _prev_ball_local_pos: Dictionary = {}
var _ripple_active: bool = false
var _ripple_timer: float = 0.0
var _ripple_strength: float = 0.0
var _last_impact_speed_mps: float = 0.0
var _peak_displacement_m: float = 0.0
var _last_impact_pos: Vector3 = Vector3.ZERO
var _last_impact_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _goal_cooldown_timer: float = 0.0
var _net_impact_fired: bool = false
var _last_goal_msec: int = 0
var _replay_mode: bool = false


func _ready() -> void:
	add_to_group("goal_trigger")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	call_deferred("_update_net_shaders")


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if not enabled:
		_prev_ball_local_pos.clear()
		_tracked_balls.clear()


func reset_goal_state() -> void:
	_goal_cooldown_timer = 0.0
	_net_impact_fired = false
	_prev_ball_local_pos.clear()
	_tracked_balls.clear()


func evaluate_ball_segment(rb: RigidBody3D, prev_world: Vector3, curr_world: Vector3) -> void:
	if _replay_mode or rb == null or not is_instance_valid(rb):
		return
	var prev_local: Vector3 = to_local(prev_world)
	var curr_local: Vector3 = to_local(curr_world)
	var ball_r: float = BALL_ENTRY_DEPTH
	if rb is SoccerBall:
		ball_r = (rb as SoccerBall).get_radius()

	# 1. Exact analytical crossing of the full-height goal plane [0.0..2.44m] (triggers in <= 1 frame / 16.7ms)
	var goal_hit: Dictionary = SoccerBall.segment_intersects_goal_plane(
		prev_local,
		curr_local,
		-ball_r,
		GOAL_HALF_WIDTH,
		GOAL_MAX_HEIGHT,
		1.0
	)
	if bool(goal_hit.get("hit", false)):
		var cross_local: Vector3 = goal_hit.get("point", curr_local) as Vector3
		_register_goal_entry(rb, to_global(cross_local))
	elif (
		_goal_cooldown_timer <= 0.0
		and not _tracked_balls.has(rb)
		and rb.linear_velocity.length() > 1.5
		and prev_local.z > -GOAL_DEPTH
		and curr_local.z <= -ball_r
		and curr_local.z >= -GOAL_DEPTH - 0.25
		and absf(curr_local.x) <= GOAL_HALF_WIDTH
		and curr_local.y >= -0.05
		and curr_local.y <= GOAL_MAX_HEIGHT
	):
		_register_goal_entry(rb, curr_world)

	# 2. Exact analytical intersection against GoalNet panels (back/top/left/right)
	if _tracked_balls.has(rb) and not _net_impact_fired:
		var net_hit: Dictionary = SoccerBall.segment_intersects_net_panels(
			prev_local,
			curr_local,
			3.66,
			GOAL_MAX_HEIGHT,
			GOAL_DEPTH,
			ball_r
		)
		if bool(net_hit.get("hit", false)):
			var hit_local: Vector3 = net_hit.get("local_point", curr_local) as Vector3
			var hit_dir: Vector3 = net_hit.get("outward_local_dir", Vector3(0.0, 0.12, -1.0)) as Vector3
			_fire_net_impact_analytical(rb, hit_local, hit_dir)
		else:
			# Also test short velocity lookahead when high-speed missile bounces off BackNetCollider inside the same step
			var local_vel: Vector3 = global_basis.inverse() * rb.linear_velocity
			var lookahead_local: Vector3 = curr_local + local_vel * (1.0 / 60.0)
			var ahead_hit: Dictionary = SoccerBall.segment_intersects_net_panels(
				prev_local,
				lookahead_local,
				3.66,
				GOAL_MAX_HEIGHT,
				GOAL_DEPTH,
				ball_r
			)
			if bool(ahead_hit.get("hit", false)) and (curr_local.z <= -1.15 or curr_local.y >= 1.85 or absf(curr_local.x) >= 2.95):
				var ahead_pt: Vector3 = ahead_hit.get("local_point", curr_local) as Vector3
				var ahead_dir: Vector3 = ahead_hit.get("outward_local_dir", Vector3(0.0, 0.12, -1.0)) as Vector3
				_fire_net_impact_analytical(rb, ahead_pt, ahead_dir)

	_prev_ball_local_pos[rb.get_instance_id()] = curr_local


func _physics_process(delta: float) -> void:
	if _replay_mode:
		return
	if _goal_cooldown_timer > 0.0:
		_goal_cooldown_timer = maxf(0.0, _goal_cooldown_timer - delta)

	# Fallback sweep in case a non-SoccerBall RigidBody3D enters or GoalNetDamper runs before SoccerBall
	var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
	for node: Node in balls:
		if not (node is RigidBody3D):
			continue
		var rb: RigidBody3D = node as RigidBody3D
		var id_key: int = rb.get_instance_id()
		if _prev_ball_local_pos.has(id_key):
			var prev_local: Vector3 = _prev_ball_local_pos[id_key] as Vector3
			evaluate_ball_segment(rb, to_global(prev_local), rb.global_position)
		else:
			_prev_ball_local_pos[id_key] = to_local(rb.global_position)

	var pocket_lin_decay: float = exp(-linear_damping_rate * delta)
	var pocket_ang_decay: float = exp(-angular_damping_rate * delta)
	var interior_lin_decay: float = exp(-0.85 * delta)

	for ball: RigidBody3D in _tracked_balls:
		if not is_instance_valid(ball):
			continue
		var local_p: Vector3 = to_local(ball.global_position)
		var near_back_net: bool = local_p.z <= -1.30
		var near_side_net: bool = absf(local_p.x) >= 3.05 and local_p.z <= -0.25
		var near_top_net: bool = local_p.y >= 1.98 and local_p.z <= -0.25
		var in_net_pocket: bool = near_back_net or near_side_net or near_top_net

		if in_net_pocket:
			if not _net_impact_fired:
				_fire_net_impact(ball, local_p)
			ball.linear_velocity.x *= pocket_lin_decay
			ball.linear_velocity.z *= pocket_lin_decay
			if ball.linear_velocity.y > 0.0:
				ball.linear_velocity.y *= pocket_lin_decay
			ball.angular_velocity *= pocket_ang_decay
		else:
			ball.linear_velocity.x *= interior_lin_decay
			ball.linear_velocity.z *= interior_lin_decay

	if _ripple_active:
		_ripple_timer += delta
		if _ripple_timer >= RIPPLE_MAX_DURATION:
			_ripple_active = false
			_ripple_strength = 0.0
			_last_impact_speed_mps = 0.0
		_update_net_shaders()


func _fire_net_impact_analytical(rb: RigidBody3D, impact_local: Vector3, outward_local_dir: Vector3) -> void:
	_net_impact_fired = true
	_last_impact_pos = to_global(impact_local)

	var vel_dir: Vector3 = rb.linear_velocity
	var outward_world: Vector3 = (global_basis * outward_local_dir.normalized()).normalized()
	if vel_dir.length_squared() > 1.0:
		var vn: Vector3 = vel_dir.normalized()
		if vn.dot(outward_world) > 0.15:
			_last_impact_dir = (vn * 0.62 + outward_world * 0.38).normalized()
		else:
			_last_impact_dir = outward_world
	else:
		_last_impact_dir = outward_world

	var speed_mps: float = rb.linear_velocity.length()
	if rb is SoccerBall:
		var sb: SoccerBall = rb as SoccerBall
		speed_mps = maxf(speed_mps, sb.get_last_kick_speed_kmh() / 3.6 * 0.92)

	_last_impact_speed_mps = speed_mps
	_ripple_timer = 0.0
	# Calibrated so vertex shader bulge reaches clearly visible 0.80m - 1.20m outward displacement with damped rebound
	_ripple_strength = clampf(speed_mps / 20.0, 0.82, 1.24)
	_peak_displacement_m = clampf(_ripple_strength * 0.96, 0.80, 1.20)
	_ripple_active = true
	_update_net_shaders()
	net_impacted.emit(goal_id, _last_impact_pos, speed_mps)


func _fire_net_impact(rb: RigidBody3D, local_p: Vector3) -> void:
	var impact_local: Vector3 = Vector3(
		clampf(local_p.x, -3.55, 3.55),
		clampf(local_p.y, 0.25, 2.38),
		clampf(local_p.z, -GOAL_DEPTH, -0.35)
	)
	var outward_local_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
	if local_p.z <= -1.30:
		impact_local.z = -GOAL_DEPTH
		outward_local_dir = Vector3(0.0, 0.12, -1.0).normalized()
	elif local_p.y >= 1.98:
		impact_local.y = GOAL_MAX_HEIGHT
		outward_local_dir = Vector3(0.0, 0.65, -0.76).normalized()
	elif absf(local_p.x) >= 3.05:
		var side_s: float = 1.0 if local_p.x >= 0.0 else -1.0
		impact_local.x = side_s * 3.62
		outward_local_dir = Vector3(side_s * 0.72, 0.10, -0.68).normalized()

	_fire_net_impact_analytical(rb, impact_local, outward_local_dir)


func _register_goal_entry(rb: RigidBody3D, crossing_world_pos: Vector3) -> void:
	if not _tracked_balls.has(rb):
		_tracked_balls.append(rb)

	var entry_speed_mps: float = rb.linear_velocity.length()
	var reported_kmh: float = entry_speed_mps * 3.6
	if rb is SoccerBall:
		var sb: SoccerBall = rb as SoccerBall
		var kick_kmh: float = sb.get_last_kick_speed_kmh()
		if kick_kmh > reported_kmh:
			reported_kmh = kick_kmh

	if _goal_cooldown_timer <= 0.0:
		_goal_cooldown_timer = goal_retrigger_cooldown
		_net_impact_fired = false
		_peak_displacement_m = 0.0
		_last_goal_msec = Time.get_ticks_msec()
		goal_scored.emit(goal_id, crossing_world_pos, reported_kmh)


func _on_body_entered(body: Node3D) -> void:
	if not (body is RigidBody3D):
		return
	var rb: RigidBody3D = body as RigidBody3D
	var local_p: Vector3 = to_local(rb.global_position)
	# Only accept entries inside the valid full-height goal mouth (prevents outer-net false triggers)
	if absf(local_p.x) <= GOAL_HALF_WIDTH and local_p.y >= -0.05 and local_p.y <= GOAL_MAX_HEIGHT and local_p.z <= -BALL_ENTRY_DEPTH + 0.04:
		_register_goal_entry(rb, rb.global_position)


func _on_body_exited(body: Node3D) -> void:
	if body is RigidBody3D:
		var rb: RigidBody3D = body as RigidBody3D
		_tracked_balls.erase(rb)


func _update_net_shaders() -> void:
	var goal_line_z_val: float = global_position.z
	var inward_dir_world: Vector3 = (global_basis * Vector3(0.0, 0.0, -1.0)).normalized()
	var inward_z_sign: float = -1.0 if inward_dir_world.z <= 0.0 else 1.0
	for mesh_inst: MeshInstance3D in net_meshes:
		if not is_instance_valid(mesh_inst):
			continue
		var mat: Material = mesh_inst.material_override
		if mat == null:
			mat = mesh_inst.get_active_material(0)
		if mat is ShaderMaterial:
			var smat: ShaderMaterial = mat as ShaderMaterial
			smat.set_shader_parameter("goal_line_z", goal_line_z_val)
			smat.set_shader_parameter("goal_inward_z_sign", inward_z_sign)
			smat.set_shader_parameter("impact_world_pos", _last_impact_pos)
			smat.set_shader_parameter("impact_dir_world", _last_impact_dir)
			smat.set_shader_parameter("impact_strength", _ripple_strength)
			smat.set_shader_parameter("impact_speed", _last_impact_speed_mps)
			smat.set_shader_parameter("impact_time", _ripple_timer)


func capture_replay_state() -> Dictionary:
	return {
		"active": _ripple_active,
		"timer": _ripple_timer,
		"strength": _ripple_strength,
		"speed": _last_impact_speed_mps,
		"pos": _last_impact_pos,
		"dir": _last_impact_dir,
	}


func apply_replay_state(state_a: Dictionary, state_b: Dictionary, alpha: float) -> void:
	var t: float = clampf(alpha, 0.0, 1.0)
	var act_a: bool = bool(state_a.get("active", false))
	var act_b: bool = bool(state_b.get("active", false))
	if not act_a and not act_b:
		_ripple_active = false
		_ripple_strength = 0.0
		_ripple_timer = 0.0
		_last_impact_speed_mps = 0.0
		_update_net_shaders()
		return
	var src: Dictionary = state_b if act_b else state_a
	_ripple_active = true
	_last_impact_pos = src.get("pos", Vector3.ZERO) as Vector3
	_last_impact_dir = src.get("dir", Vector3(0.0, 0.0, -1.0)) as Vector3
	_last_impact_speed_mps = float(src.get("speed", 0.0))
	var ta: float = float(state_a.get("timer", 0.0)) if act_a else 0.0
	var tb: float = float(state_b.get("timer", ta)) if act_b else ta
	var sa: float = float(state_a.get("strength", 0.0)) if act_a else float(src.get("strength", 0.0))
	var sb: float = float(state_b.get("strength", sa)) if act_b else sa
	_ripple_timer = lerpf(ta, tb, t)
	_ripple_strength = lerpf(sa, sb, t)
	_update_net_shaders()


func get_peak_displacement_m() -> float:
	return _peak_displacement_m


func get_last_goal_msec() -> int:
	return _last_goal_msec


func is_strict_edge_pin_enabled() -> bool:
	return true
