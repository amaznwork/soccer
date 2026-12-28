class_name GoalNetDamper
extends Area3D
## Detects goal-line crossings (Trigger layer), cushions the ball in the net, and drives reactive net ripples.

signal goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float)

@export var goal_id: String = "NorthGoal"
@export_range(1.0, 20.0, 0.5) var linear_damping_rate: float = 7.5
@export_range(1.0, 20.0, 0.5) var angular_damping_rate: float = 5.0
@export_range(0.5, 5.0, 0.1) var goal_retrigger_cooldown: float = 2.0
@export var net_meshes: Array[MeshInstance3D] = []

var _tracked_balls: Array[RigidBody3D] = []
var _ripple_timer: float = 0.0
var _ripple_strength: float = 0.0
var _last_impact_pos: Vector3 = Vector3.ZERO
var _goal_cooldown_timer: float = 0.0
var _secondary_net_hit_done: bool = false


func _ready() -> void:
	add_to_group("goal_trigger")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	if _goal_cooldown_timer > 0.0:
		_goal_cooldown_timer = maxf(0.0, _goal_cooldown_timer - delta)

	var lin_decay: float = exp(-linear_damping_rate * delta)
	var ang_decay: float = exp(-angular_damping_rate * delta)
	for ball: RigidBody3D in _tracked_balls:
		if not is_instance_valid(ball):
			continue
		# Trigger crisp net-surface ripple when ball reaches the back/side/top net panels
		if not _secondary_net_hit_done:
			var local_p: Vector3 = to_local(ball.global_position)
			if local_p.z <= -1.75 or absf(local_p.x) >= 3.25 or local_p.y >= 2.15:
				_secondary_net_hit_done = true
				_last_impact_pos = ball.global_position
				_ripple_timer = 0.0
				_ripple_strength = maxf(_ripple_strength, clampf(ball.linear_velocity.length() / 12.0, 0.55, 1.65))
				_update_net_shaders()

		ball.linear_velocity *= lin_decay
		ball.angular_velocity *= ang_decay

	if _ripple_strength > 0.001:
		_ripple_timer += delta
		_ripple_strength *= exp(-2.2 * delta)
		_update_net_shaders()


func _on_body_entered(body: Node3D) -> void:
	if not (body is RigidBody3D):
		return
	var rb: RigidBody3D = body as RigidBody3D
	if not _tracked_balls.has(rb):
		_tracked_balls.append(rb)

	var entry_speed_mps: float = rb.linear_velocity.length()
	var reported_kmh: float = entry_speed_mps * 3.6
	if rb is SoccerBall:
		var sb: SoccerBall = rb as SoccerBall
		var kick_kmh: float = sb.get_last_kick_speed_kmh()
		if kick_kmh > reported_kmh:
			reported_kmh = kick_kmh

	# Project ripple origin toward the back net so the net immediately begins responding
	var local_entry: Vector3 = to_local(rb.global_position)
	var projected_local: Vector3 = Vector3(
		clampf(local_entry.x, -3.55, 3.55),
		clampf(local_entry.y, 0.25, 2.35),
		-2.15
	)
	_last_impact_pos = to_global(projected_local)
	_ripple_timer = 0.0
	_ripple_strength = clampf(entry_speed_mps / 14.0, 0.45, 1.55)
	_secondary_net_hit_done = false
	_update_net_shaders()

	if _goal_cooldown_timer <= 0.0:
		_goal_cooldown_timer = goal_retrigger_cooldown
		goal_scored.emit(goal_id, rb.global_position, reported_kmh)


func _on_body_exited(body: Node3D) -> void:
	if body is RigidBody3D:
		var rb: RigidBody3D = body as RigidBody3D
		_tracked_balls.erase(rb)


func _update_net_shaders() -> void:
	for mesh_inst: MeshInstance3D in net_meshes:
		if not is_instance_valid(mesh_inst):
			continue
		var mat: Material = mesh_inst.get_active_material(0)
		if mat is ShaderMaterial:
			var smat: ShaderMaterial = mat as ShaderMaterial
			smat.set_shader_parameter("impact_world_pos", _last_impact_pos)
			smat.set_shader_parameter("impact_strength", _ripple_strength)
			smat.set_shader_parameter("impact_time", _ripple_timer)
