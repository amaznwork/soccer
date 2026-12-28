class_name GoalNetDamper
extends Area3D
## Cushions the soccer ball inside the goal mouth and updates net shader feedback.

signal goal_scored(goal_id: String, impact_position: Vector3)

@export var goal_id: String = "NorthGoal"
@export_range(1.0, 20.0, 0.5) var linear_damping_rate: float = 7.5
@export_range(1.0, 20.0, 0.5) var angular_damping_rate: float = 5.0
@export var net_meshes: Array[MeshInstance3D] = []

var _tracked_balls: Array[RigidBody3D] = []
var _ripple_timer: float = 0.0
var _ripple_strength: float = 0.0
var _last_impact_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	var lin_decay: float = exp(-linear_damping_rate * delta)
	var ang_decay: float = exp(-angular_damping_rate * delta)
	for ball: RigidBody3D in _tracked_balls:
		if is_instance_valid(ball):
			ball.linear_velocity *= lin_decay
			ball.angular_velocity *= ang_decay

	if _ripple_strength > 0.001:
		_ripple_timer += delta
		_ripple_strength *= exp(-2.8 * delta)
		_update_net_shaders()


func _on_body_entered(body: Node3D) -> void:
	if body is RigidBody3D:
		var rb: RigidBody3D = body as RigidBody3D
		if not _tracked_balls.has(rb):
			_tracked_balls.append(rb)
		_last_impact_pos = rb.global_position
		_ripple_timer = 0.0
		_ripple_strength = clampf(rb.linear_velocity.length() / 16.0, 0.35, 1.5)
		_update_net_shaders()
		goal_scored.emit(goal_id, _last_impact_pos)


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
