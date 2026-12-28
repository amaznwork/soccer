class_name GoalNetDamper
extends Area3D
## Detects goal-line crossings (Trigger layer), cushions the ball in the net, and drives reactive net ripples.

signal goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float)
signal net_impacted(goal_id: String, impact_position: Vector3, speed_mps: float)

@export var goal_id: String = "NorthGoal"
@export_range(1.0, 20.0, 0.5) var linear_damping_rate: float = 10.5
@export_range(1.0, 20.0, 0.5) var angular_damping_rate: float = 7.0
@export_range(0.5, 5.0, 0.1) var goal_retrigger_cooldown: float = 2.0
@export var net_meshes: Array[MeshInstance3D] = []

const GOAL_HALF_WIDTH: float = 3.60
const GOAL_MAX_HEIGHT: float = 2.40
const GOAL_DEPTH: float = 2.20
const RIPPLE_MAX_DURATION: float = 2.8

var _tracked_balls: Array[RigidBody3D] = []
var _prev_ball_local_pos: Dictionary = {}
var _ripple_active: bool = false
var _ripple_timer: float = 0.0
var _ripple_strength: float = 0.0
var _last_impact_pos: Vector3 = Vector3.ZERO
var _last_impact_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _goal_cooldown_timer: float = 0.0
var _net_impact_fired: bool = false


func _ready() -> void:
	add_to_group("goal_trigger")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	if _goal_cooldown_timer > 0.0:
		_goal_cooldown_timer = maxf(0.0, _goal_cooldown_timer - delta)

	# Continuous swept goal-line crossing check so ¡GOL! fires on the exact tick the ball crosses z = 0 local
	var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
	for node: Node in balls:
		if not (node is RigidBody3D):
			continue
		var rb: RigidBody3D = node as RigidBody3D
		var cur_local: Vector3 = to_local(rb.global_position)
		var id_key: int = rb.get_instance_id()
		if _prev_ball_local_pos.has(id_key):
			var prev_local: Vector3 = _prev_ball_local_pos[id_key] as Vector3
			if prev_local.z > 0.0 and cur_local.z <= 0.0:
				var denom: float = maxf(prev_local.z - cur_local.z, 0.0001)
				var frac: float = clampf(prev_local.z / denom, 0.0, 1.0)
				var cross_local: Vector3 = prev_local.lerp(cur_local, frac)
				if absf(cross_local.x) <= GOAL_HALF_WIDTH and cross_local.y >= 0.0 and cross_local.y <= GOAL_MAX_HEIGHT:
					_register_goal_entry(rb, to_global(cross_local))
		_prev_ball_local_pos[id_key] = cur_local

	var pocket_lin_decay: float = exp(-linear_damping_rate * delta)
	var pocket_ang_decay: float = exp(-angular_damping_rate * delta)
	var interior_lin_decay: float = exp(-0.85 * delta)

	for ball: RigidBody3D in _tracked_balls:
		if not is_instance_valid(ball):
			continue
		var local_p: Vector3 = to_local(ball.global_position)
		var near_back_net: bool = local_p.z <= -1.42
		var near_side_net: bool = absf(local_p.x) >= 3.12
		var near_top_net: bool = local_p.y >= 2.02
		var in_net_pocket: bool = near_back_net or near_side_net or near_top_net

		if in_net_pocket:
			# Trigger bold reactive ripple at exact world net impact point when ball strikes the netting
			if not _net_impact_fired:
				_fire_net_impact(ball, local_p)
			# Natural cushion braking inside the net pocket so the ball settles cleanly inside the goal
			ball.linear_velocity.x *= pocket_lin_decay
			ball.linear_velocity.z *= pocket_lin_decay
			if ball.linear_velocity.y > 0.0:
				ball.linear_velocity.y *= pocket_lin_decay
			ball.angular_velocity *= pocket_ang_decay
		else:
			# Let ball carry momentum through the goal mouth cleanly into the back net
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
		clampf(local_p.y, 0.20, 2.38),
		clampf(local_p.z, -GOAL_DEPTH, -0.35)
	)
	if local_p.z <= -1.42:
		impact_local.z = -GOAL_DEPTH
	_last_impact_pos = to_global(impact_local)

	var vel_dir: Vector3 = rb.linear_velocity
	if vel_dir.length_squared() > 0.25:
		_last_impact_dir = vel_dir.normalized()
	else:
		_last_impact_dir = (global_basis * Vector3(0.0, 0.0, -1.0)).normalized()

	var speed_mps: float = rb.linear_velocity.length()
	if rb is SoccerBall:
		var sb: SoccerBall = rb as SoccerBall
		speed_mps = maxf(speed_mps, sb.get_last_kick_speed_kmh() / 3.6 * 0.78)

	_ripple_timer = 0.0
	_ripple_strength = clampf(speed_mps / 10.5, 1.15, 2.05)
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
		goal_scored.emit(goal_id, crossing_world_pos, reported_kmh)


func _on_body_entered(body: Node3D) -> void:
	if not (body is RigidBody3D):
		return
	var rb: RigidBody3D = body as RigidBody3D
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
