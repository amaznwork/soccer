class_name TrajectoryArc3D
extends Node3D
## Real-time 3D yellow predictive trajectory ribbon powered by BallTrajectorySolver (zero per-frame allocations).

const ARC_SHADER_PATH: String = "res://assets/materials/trajectory_arc.gdshader"
const MARKER_SHADER_PATH: String = "res://assets/materials/impact_marker.gdshader"

@export_range(0.03, 0.22, 0.005) var base_ribbon_width: float = 0.095
@export_range(0.01, 0.12, 0.005) var tip_ribbon_width: float = 0.035
@export_range(0.2, 1.2, 0.05) var marker_size: float = 0.68
@export var collision_mask: int = 25 # World (1) | GoalFrame (8) | GoalNet (16)

var _arc_mesh_instance: MeshInstance3D = null
var _immediate_mesh: ImmediateMesh = null
var _arc_material: ShaderMaterial = null

var _impact_marker: MeshInstance3D = null
var _marker_material: ShaderMaterial = null

var _last_result: BallTrajectorySolver.TrajectoryResult = null
var _arc_visible: bool = false


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_ensure_visual_nodes()
	hide_arc()


func _ensure_visual_nodes() -> void:
	if _arc_mesh_instance == null:
		_immediate_mesh = ImmediateMesh.new()
		_arc_material = ShaderMaterial.new()
		_arc_material.shader = load(ARC_SHADER_PATH) as Shader

		_arc_mesh_instance = MeshInstance3D.new()
		_arc_mesh_instance.name = "ArcRibbonMesh"
		_arc_mesh_instance.mesh = _immediate_mesh
		_arc_mesh_instance.material_override = _arc_material
		_arc_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_arc_mesh_instance)

	if _impact_marker == null:
		var plane: PlaneMesh = PlaneMesh.new()
		plane.size = Vector2(marker_size, marker_size)

		_marker_material = ShaderMaterial.new()
		_marker_material.shader = load(MARKER_SHADER_PATH) as Shader

		_impact_marker = MeshInstance3D.new()
		_impact_marker.name = "ImpactMarkerMesh"
		_impact_marker.mesh = plane
		_impact_marker.material_override = _marker_material
		_impact_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_impact_marker)


func update_arc(
	start_pos: Vector3,
	launch_velocity: Vector3,
	spin_angular_velocity: Vector3,
	ball_config: BallPhysicsConfig,
	power_ratio: float,
	duration_sec: float = 1.65,
	step_dt: float = 1.0 / 60.0,
	camera: Camera3D = null
) -> BallTrajectorySolver.TrajectoryResult:
	_ensure_visual_nodes()

	var space_state: PhysicsDirectSpaceState3D = null
	var world: World3D = get_world_3d()
	if world != null:
		space_state = world.direct_space_state

	var result: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		start_pos,
		launch_velocity,
		spin_angular_velocity,
		ball_config,
		duration_sec,
		step_dt,
		0.0,
		space_state,
		collision_mask
	)
	_last_result = result
	_rebuild_ribbon(result, power_ratio, camera)
	_update_impact_marker(result, power_ratio)
	_arc_visible = true
	return result


func _rebuild_ribbon(result: BallTrajectorySolver.TrajectoryResult, power_ratio: float, camera: Camera3D) -> void:
	if _immediate_mesh == null or _arc_mesh_instance == null:
		return

	_immediate_mesh.clear_surfaces()
	var count: int = result.points.size()
	if count < 2:
		_arc_mesh_instance.visible = false
		return

	var cam_pos: Vector3 = camera.global_position if camera != null else (result.points[0] + Vector3(0.0, 3.0, 6.0))

	# Shift slightly warmer golden-orange above 75% power for instant readability
	var tint: Color = Color(1.0, 1.0, 1.0, 1.0)
	if power_ratio > 0.75:
		var hot_t: float = clampf((power_ratio - 0.75) / 0.25, 0.0, 1.0)
		tint = Color(1.0, lerpf(1.0, 0.72, hot_t), lerpf(1.0, 0.55, hot_t), 1.0)

	var width_scale: float = lerpf(0.85, 1.25, clampf(power_ratio, 0.0, 1.0))

	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var denom: float = maxf(float(count - 1), 1.0)

	for i: int in range(count):
		var p: Vector3 = result.points[i]
		var t: float = float(i) / denom

		var tangent: Vector3
		if i == 0:
			tangent = result.points[1] - p
		elif i == count - 1:
			tangent = p - result.points[i - 1]
		else:
			tangent = result.points[i + 1] - result.points[i - 1]

		if tangent.length_squared() < 0.00001:
			tangent = Vector3.FORWARD
		else:
			tangent = tangent.normalized()

		var to_cam: Vector3 = (cam_pos - p)
		var side: Vector3 = tangent.cross(to_cam)
		if side.length_squared() < 0.0001:
			side = tangent.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized()

		var half_w: float = lerpf(base_ribbon_width, tip_ribbon_width, t) * width_scale
		var fade_in: float = clampf(t / 0.08, 0.25, 1.0)
		var fade_out: float = lerpf(0.95, 0.16, pow(t, 1.35))
		var vcol: Color = Color(tint.r, tint.g, tint.b, fade_in * fade_out)

		_immediate_mesh.surface_set_color(vcol)
		_immediate_mesh.surface_set_uv(Vector2(t, 0.0))
		_immediate_mesh.surface_add_vertex(p - side * half_w)

		_immediate_mesh.surface_set_color(vcol)
		_immediate_mesh.surface_set_uv(Vector2(t, 1.0))
		_immediate_mesh.surface_add_vertex(p + side * half_w)

	_immediate_mesh.surface_end()
	_arc_mesh_instance.visible = true


func _update_impact_marker(result: BallTrajectorySolver.TrajectoryResult, power_ratio: float) -> void:
	if _impact_marker == null:
		return
	if result == null or result.points.size() < 2:
		_impact_marker.visible = false
		return

	var normal: Vector3 = result.hit_normal
	if normal.length_squared() < 0.001:
		normal = Vector3.UP
	else:
		normal = normal.normalized()

	# Build orthonormal basis where +Y aligns with impact surface normal (PlaneMesh lies in XZ with +Y normal)
	var ref_axis: Vector3 = Vector3.FORWARD if absf(normal.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x_axis: Vector3 = normal.cross(ref_axis).normalized()
	var z_axis: Vector3 = x_axis.cross(normal).normalized()
	var marker_basis: Basis = Basis(x_axis, normal, z_axis)

	var scale_f: float = lerpf(0.85, 1.25, clampf(power_ratio, 0.0, 1.0))
	_impact_marker.global_transform = Transform3D(marker_basis.scaled(Vector3.ONE * scale_f), result.hit_position + normal * 0.03)
	_impact_marker.visible = true


func hide_arc() -> void:
	_arc_visible = false
	if _immediate_mesh != null:
		_immediate_mesh.clear_surfaces()
	if _arc_mesh_instance != null:
		_arc_mesh_instance.visible = false
	if _impact_marker != null:
		_impact_marker.visible = false


func is_arc_visible() -> bool:
	return _arc_visible


func get_last_result() -> BallTrajectorySolver.TrajectoryResult:
	return _last_result


func get_last_predicted_points() -> PackedVector3Array:
	if _last_result != null:
		return _last_result.points
	return PackedVector3Array()
