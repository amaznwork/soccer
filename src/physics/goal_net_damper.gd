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
var _peak_displacement_m: float = 0.0
var _last_impact_pos: Vector3 = Vector3.ZERO
var _last_impact_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _goal_cooldown_timer: float = 0.0
var _net_impact_fired: bool = false
var _last_goal_msec: int = 0


func _ready() -> void:
	add_to_group("goal_trigger")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	if _goal_cooldown_timer > 0.0:
		_goal_cooldown_timer = maxf(0.0, _goal_cooldown_timer - delta)

	# Continuous swept goal-line crossing check at full height [0.0..2.44m] starting 1 ball radius (-0.11m) behind goal line
	var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
	for node: Node in balls:
		if not (node is RigidBody3D):
			continue
		var rb: RigidBody3D = node as RigidBody3D
		var cur_local: Vector3 = to_local(rb.global_position)
		var id_key: int = rb.get_instance_id()
		var ball_r: float = BALL_ENTRY_DEPTH
		if rb is SoccerBall:
			ball_r = (rb as SoccerBall).get_radius()

		if _prev_ball_local_pos.has(id_key):
			var prev_local: Vector3 = _prev_ball_local_pos[id_key] as Vector3
			# Exact crossing of 1 ball radius behind goal line (z = -ball_r in local goal space)
			if prev_local.z > -ball_r and cur_local.z <= -ball_r:
				var denom: float = maxf(prev_local.z - cur_local.z, 0.0001)
				var frac: float = clampf((prev_local.z + ball_r) / denom, 0.0, 1.0)
				var cross_local: Vector3 = prev_local.lerp(cur_local, frac)
				if absf(cross_local.x) <= GOAL_HALF_WIDTH and cross_local.y >= -0.05 and cross_local.y <= GOAL_MAX_HEIGHT:
					_register_goal_entry(rb, to_global(cross_local))
			# Instant inside-goal mouth safety check only for an untracked moving ball entering high
			elif (
				_goal_cooldown_timer <= 0.0
				and not _tracked_balls.has(rb)
				and rb.linear_velocity.length() > 1.5
				and prev_local.z > -GOAL_DEPTH
				and cur_local.z <= -ball_r
				and cur_local.z >= -GOAL_DEPTH - 0.15
				and absf(cur_local.x) <= GOAL_HALF_WIDTH
				and cur_local.y >= 0.0
				and cur_local.y <= GOAL_MAX_HEIGHT
			):
				_register_goal_entry(rb, rb.global_position)
		_prev_ball_local_pos[id_key] = cur_local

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
			# Trigger bold reactive bulge & elastic vibration at exact world net impact point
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
		_update_net_shaders()


func _fire_net_impact(rb: RigidBody3D, local_p: Vector3) -> void:
	_net_impact_fired = true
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

	_last_impact_pos = to_global(impact_local)

	var vel_dir: Vector3 = rb.linear_velocity
	var outward_world: Vector3 = (global_basis * outward_local_dir).normalized()
	if vel_dir.length_squared() > 1.0:
		var vn: Vector3 = vel_dir.normalized()
		# Blend shot direction with guaranteed outward net direction so net always billows outward
		if vn.dot(outward_world) > 0.15:
			_last_impact_dir = (vn * 0.65 + outward_world * 0.35).normalized()
		else:
			_last_impact_dir = outward_world
	else:
		_last_impact_dir = outward_world

	var speed_mps: float = rb.linear_velocity.length()
	if rb is SoccerBall:
		var sb: SoccerBall = rb as SoccerBall
		speed_mps = maxf(speed_mps, sb.get_last_kick_speed_kmh() / 3.6 * 0.85)

	_ripple_timer = 0.0
	# Calibrated so vertex shader bulge reaches clearly visible 0.65m - 1.10m outward displacement
	_ripple_strength = clampf(speed_mps / 18.0, 0.72, 1.18)
	_peak_displacement_m = clampf(_ripple_strength * 0.92, 0.65, 1.10)
	_ripple_active = true
	_update_net_shaders()
	net_impacted.emit(goal_id, _last_impact_pos, speed_mps)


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
	for mesh_inst: MeshInstance3D in net_meshes:
		if not is_instance_valid(mesh_inst):
			continue
		var mat: Material = mesh_inst.material_override
		if mat == null:
			mat = mesh_inst.get_active_material(0)
		if mat is ShaderMaterial:
			var smat: ShaderMaterial = mat as ShaderMaterial
			smat.set_shader_parameter("impact_world_pos", _last_impact_pos)
			smat.set_shader_parameter("impact_dir_world", _last_impact_dir)
			smat.set_shader_parameter("impact_strength", _ripple_strength)
			smat.set_shader_parameter("impact_time", _ripple_timer)


func get_peak_displacement_m() -> float:
	return _peak_displacement_m


func get_last_goal_msec() -> int:
	return _last_goal_msec
