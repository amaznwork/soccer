class_name KickImpactVFX
extends Node3D
## Lightweight GPUParticles3D burst of turf blades and chalk dust triggered on forceful kicks (>35% power).

@export_range(0.0, 1.0, 0.01) var min_power_threshold: float = 0.35

var _turf_particles: GPUParticles3D = null
var _dirt_particles: GPUParticles3D = null
var _dust_particles: GPUParticles3D = null
var _turf_process: ParticleProcessMaterial = null
var _dirt_process: ParticleProcessMaterial = null
var _dust_process: ParticleProcessMaterial = null


func _ready() -> void:
	top_level = true
	_ensure_emitters()


func _make_scale_curve(start_v: float, peak_t: float, peak_v: float, end_v: float) -> CurveTexture:
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, start_v))
	curve.add_point(Vector2(peak_t, peak_v))
	curve.add_point(Vector2(1.0, end_v))
	var tex: CurveTexture = CurveTexture.new()
	tex.curve = curve
	return tex


func _ensure_emitters() -> void:
	if _turf_particles != null:
		return

	# 1. Vibrant emerald-lime grass blades spray aligned along motion arcs (~0.50s)
	_turf_process = ParticleProcessMaterial.new()
	_turf_process.particle_flag_align_y = true
	_turf_process.direction = Vector3(0.0, 0.72, -0.92)
	_turf_process.spread = 48.0
	_turf_process.initial_velocity_min = 3.8
	_turf_process.initial_velocity_max = 8.4
	_turf_process.gravity = Vector3(0.0, -14.0, 0.0)
	_turf_process.damping_min = 1.4
	_turf_process.damping_max = 2.8
	_turf_process.scale_min = 0.75
	_turf_process.scale_max = 1.40
	_turf_process.scale_curve = _make_scale_curve(1.0, 0.60, 0.90, 0.12)

	var blade_mesh: BoxMesh = BoxMesh.new()
	blade_mesh.size = Vector3(0.036, 0.155, 0.022)
	var blade_mat: StandardMaterial3D = StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.18, 0.62, 0.16, 1.0)
	blade_mat.roughness = 0.78
	blade_mesh.material = blade_mat

	_turf_particles = GPUParticles3D.new()
	_turf_particles.name = "TurfParticles"
	_turf_particles.amount = 34
	_turf_particles.lifetime = 0.50
	_turf_particles.one_shot = true
	_turf_particles.explosiveness = 0.90
	_turf_particles.emitting = false
	_turf_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_turf_particles.process_material = _turf_process
	_turf_particles.draw_pass_1 = blade_mesh
	add_child(_turf_particles)

	# 2. High-contrast warm tan earth / soil clods (~0.48s)
	_dirt_process = ParticleProcessMaterial.new()
	_dirt_process.direction = Vector3(0.0, 0.84, -0.78)
	_dirt_process.spread = 54.0
	_dirt_process.initial_velocity_min = 3.0
	_dirt_process.initial_velocity_max = 7.2
	_dirt_process.gravity = Vector3(0.0, -15.5, 0.0)
	_dirt_process.damping_min = 1.0
	_dirt_process.damping_max = 2.2
	_dirt_process.scale_min = 0.70
	_dirt_process.scale_max = 1.35
	_dirt_process.scale_curve = _make_scale_curve(1.0, 0.65, 0.88, 0.18)

	var dirt_mesh: BoxMesh = BoxMesh.new()
	dirt_mesh.size = Vector3(0.064, 0.052, 0.064)
	var dirt_mat: StandardMaterial3D = StandardMaterial3D.new()
	dirt_mat.albedo_color = Color(0.58, 0.41, 0.24, 1.0)
	dirt_mat.roughness = 0.92
	dirt_mesh.material = dirt_mat

	_dirt_particles = GPUParticles3D.new()
	_dirt_particles.name = "DirtParticles"
	_dirt_particles.amount = 24
	_dirt_particles.lifetime = 0.48
	_dirt_particles.one_shot = true
	_dirt_particles.explosiveness = 0.92
	_dirt_particles.emitting = false
	_dirt_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dirt_particles.process_material = _dirt_process
	_dirt_particles.draw_pass_1 = dirt_mesh
	add_child(_dirt_particles)

	# 3. Crisp billowing white chalk & kinetic impact dust cloud (~0.46s)
	_dust_process = ParticleProcessMaterial.new()
	_dust_process.direction = Vector3(0.0, 0.55, -0.82)
	_dust_process.spread = 66.0
	_dust_process.initial_velocity_min = 2.2
	_dust_process.initial_velocity_max = 5.6
	_dust_process.gravity = Vector3(0.0, -2.0, 0.0)
	_dust_process.damping_min = 3.8
	_dust_process.damping_max = 6.0
	_dust_process.scale_min = 0.80
	_dust_process.scale_max = 1.65
	_dust_process.scale_curve = _make_scale_curve(0.55, 0.35, 1.30, 0.05)

	var dust_mesh: SphereMesh = SphereMesh.new()
	dust_mesh.radius = 0.105
	dust_mesh.height = 0.21
	dust_mesh.radial_segments = 10
	dust_mesh.rings = 5
	var dust_mat: StandardMaterial3D = StandardMaterial3D.new()
	dust_mat.albedo_color = Color(0.98, 0.97, 0.90, 0.80)
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mesh.material = dust_mat

	_dust_particles = GPUParticles3D.new()
	_dust_particles.name = "DustParticles"
	_dust_particles.amount = 28
	_dust_particles.lifetime = 0.46
	_dust_particles.one_shot = true
	_dust_particles.explosiveness = 0.92
	_dust_particles.emitting = false
	_dust_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

	var ground_pos: Vector3 = Vector3(impact_position.x, maxf(0.07, impact_position.y - 0.04), impact_position.z)
	global_position = ground_pos
	var yaw: float = atan2(-flat_dir.x, -flat_dir.z)
	global_rotation = Vector3(0.0, yaw, 0.0)

	var norm_p: float = clampf((power_ratio - min_power_threshold) / maxf(1.0 - min_power_threshold, 0.1), 0.0, 1.0)
	var power_scale: float = lerpf(0.95, 1.55, norm_p)
	if _turf_process != null:
		_turf_process.initial_velocity_min = 3.8 * power_scale
		_turf_process.initial_velocity_max = 8.4 * power_scale
	if _dirt_process != null:
		_dirt_process.initial_velocity_min = 3.0 * power_scale
		_dirt_process.initial_velocity_max = 7.2 * power_scale
	if _dust_process != null:
		_dust_process.initial_velocity_min = 2.2 * power_scale
		_dust_process.initial_velocity_max = 5.8 * power_scale

	if _turf_particles != null:
		_turf_particles.restart()
		_turf_particles.emitting = true
	if _dirt_particles != null:
		_dirt_particles.restart()
		_dirt_particles.emitting = true
	if _dust_particles != null:
		_dust_particles.restart()
		_dust_particles.emitting = true


func play_slide_turf_spray(world_pos: Vector3, slide_dir: Vector3) -> void:
	_ensure_emitters()
	var flat_dir: Vector3 = Vector3(slide_dir.x, 0.0, slide_dir.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	global_position = Vector3(world_pos.x, 0.06, world_pos.z)
	global_rotation = Vector3(0.0, atan2(-flat_dir.x, -flat_dir.z), 0.0)

	if _turf_process != null:
		_turf_process.initial_velocity_min = 3.2
		_turf_process.initial_velocity_max = 7.4
	if _dirt_process != null:
		_dirt_process.initial_velocity_min = 2.6
		_dirt_process.initial_velocity_max = 6.2
	if _dust_process != null:
		_dust_process.initial_velocity_min = 1.8
		_dust_process.initial_velocity_max = 4.6

	if _turf_particles != null:
		_turf_particles.restart()
		_turf_particles.emitting = true
	if _dirt_particles != null:
		_dirt_particles.restart()
		_dirt_particles.emitting = true
	if _dust_particles != null:
		_dust_particles.restart()
		_dust_particles.emitting = true
