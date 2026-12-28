class_name KickImpactVFX
extends Node3D
## Lightweight GPUParticles3D burst of turf blades and chalk dust triggered on forceful kicks (>35% power).

@export_range(0.0, 1.0, 0.01) var min_power_threshold: float = 0.35

var _turf_particles: GPUParticles3D = null
var _dust_particles: GPUParticles3D = null
var _turf_process: ParticleProcessMaterial = null
var _dust_process: ParticleProcessMaterial = null


func _ready() -> void:
	top_level = true
	_ensure_emitters()


func _ensure_emitters() -> void:
	if _turf_particles != null:
		return

	# 1. Turf grass blades spray
	_turf_process = ParticleProcessMaterial.new()
	_turf_process.direction = Vector3(0.0, 0.65, -1.0)
	_turf_process.spread = 38.0
	_turf_process.initial_velocity_min = 3.2
	_turf_process.initial_velocity_max = 7.8
	_turf_process.gravity = Vector3(0.0, -14.0, 0.0)
	_turf_process.damping_min = 1.5
	_turf_process.damping_max = 3.0
	_turf_process.scale_min = 0.65
	_turf_process.scale_max = 1.35
	_turf_process.angular_velocity_min = -180.0
	_turf_process.angular_velocity_max = 180.0

	var blade_mesh: BoxMesh = BoxMesh.new()
	blade_mesh.size = Vector3(0.025, 0.09, 0.018)
	var blade_mat: StandardMaterial3D = StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.18, 0.56, 0.16, 1.0)
	blade_mat.roughness = 0.85
	blade_mesh.material = blade_mat

	_turf_particles = GPUParticles3D.new()
	_turf_particles.name = "TurfParticles"
	_turf_particles.amount = 22
	_turf_particles.lifetime = 0.52
	_turf_particles.one_shot = true
	_turf_particles.explosiveness = 0.92
	_turf_particles.emitting = false
	_turf_particles.process_material = _turf_process
	_turf_particles.draw_pass_1 = blade_mesh
	add_child(_turf_particles)

	# 2. Chalk / impact energy dust puff
	_dust_process = ParticleProcessMaterial.new()
	_dust_process.direction = Vector3(0.0, 0.45, -1.0)
	_dust_process.spread = 52.0
	_dust_process.initial_velocity_min = 1.8
	_dust_process.initial_velocity_max = 5.2
	_dust_process.gravity = Vector3(0.0, -3.5, 0.0)
	_dust_process.damping_min = 4.0
	_dust_process.damping_max = 6.5
	_dust_process.scale_min = 0.7
	_dust_process.scale_max = 1.6

	var dust_mesh: SphereMesh = SphereMesh.new()
	dust_mesh.radius = 0.055
	dust_mesh.height = 0.11
	dust_mesh.radial_segments = 8
	dust_mesh.rings = 4
	var dust_mat: StandardMaterial3D = StandardMaterial3D.new()
	dust_mat.albedo_color = Color(0.95, 0.94, 0.82, 0.75)
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mesh.material = dust_mat

	_dust_particles = GPUParticles3D.new()
	_dust_particles.name = "DustParticles"
	_dust_particles.amount = 14
	_dust_particles.lifetime = 0.36
	_dust_particles.one_shot = true
	_dust_particles.explosiveness = 0.95
	_dust_particles.emitting = false
	_dust_particles.process_material = _dust_process
	_dust_particles.draw_pass_1 = dust_mesh
	add_child(_dust_particles)


func play_impact(impact_position: Vector3, launch_velocity: Vector3, power_ratio: float) -> void:
	if power_ratio < min_power_threshold:
		return
	_ensure_emitters()

	var flat_dir: Vector3 = Vector3(launch_velocity.x, 0.0, launch_velocity.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	var ground_pos: Vector3 = Vector3(impact_position.x, maxf(0.04, impact_position.y - 0.08), impact_position.z)
	global_position = ground_pos
	var yaw: float = atan2(-flat_dir.x, -flat_dir.z)
	global_rotation = Vector3(0.0, yaw, 0.0)

	var power_scale: float = lerpf(0.75, 1.45, clampf((power_ratio - min_power_threshold) / maxf(1.0 - min_power_threshold, 0.1), 0.0, 1.0))
	if _turf_process != null:
		_turf_process.initial_velocity_min = 3.0 * power_scale
		_turf_process.initial_velocity_max = 7.2 * power_scale
	if _dust_process != null:
		_dust_process.initial_velocity_min = 1.8 * power_scale
		_dust_process.initial_velocity_max = 4.8 * power_scale

	if _turf_particles != null:
		_turf_particles.restart()
		_turf_particles.emitting = true
	if _dust_particles != null:
		_dust_particles.restart()
		_dust_particles.emitting = true
