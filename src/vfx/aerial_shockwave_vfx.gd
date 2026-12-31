class_name AerialShockwaveVFX
extends Node3D
## Mid-air 3D expanding shockwave ring (0.25s) and glowing golden sparks triggered on Volley / Chilena impacts.

const SHOCKWAVE_SHADER_PATH: String = "res://assets/materials/aerial_shockwave.gdshader"

@export_range(0.15, 0.50, 0.01) var shockwave_duration: float = 0.25
@export_range(1.2, 4.5, 0.1) var shockwave_max_scale: float = 2.95

var _ring_primary: MeshInstance3D = null
var _ring_secondary: MeshInstance3D = null
var _ring_material: ShaderMaterial = null
var _sparks: GPUParticles3D = null
var _sparks_process: ParticleProcessMaterial = null

var _ring_active: bool = false
var _ring_elapsed: float = 0.0
var _active_max_scale: float = 2.95


func _ready() -> void:
	top_level = true
	_ensure_nodes()
	_hide_rings()


func _make_scale_curve() -> CurveTexture:
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, 1.1))
	curve.add_point(Vector2(0.45, 0.85))
	curve.add_point(Vector2(1.0, 0.05))
	var tex: CurveTexture = CurveTexture.new()
	tex.curve = curve
	return tex


func _ensure_nodes() -> void:
	if _ring_primary != null:
		return

	_ring_material = ShaderMaterial.new()
	_ring_material.shader = load(SHOCKWAVE_SHADER_PATH) as Shader

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(1.0, 1.0)

	_ring_primary = MeshInstance3D.new()
	_ring_primary.name = "ShockwaveRingPrimary"
	_ring_primary.mesh = plane
	_ring_primary.material_override = _ring_material
	_ring_primary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_primary)

	# Slightly tilted cross-plane gives crisp 3D volume from both rear & side camera angles
	_ring_secondary = MeshInstance3D.new()
	_ring_secondary.name = "ShockwaveRingSecondary"
	_ring_secondary.mesh = plane
	_ring_secondary.material_override = _ring_material
	_ring_secondary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_secondary)

	# Radial golden impact sparks burst in mid-air
	_sparks_process = ParticleProcessMaterial.new()
	_sparks_process.particle_flag_align_y = true
	_sparks_process.direction = Vector3(0.0, 0.25, -1.0)
	_sparks_process.spread = 115.0
	_sparks_process.initial_velocity_min = 4.5
	_sparks_process.initial_velocity_max = 11.5
	_sparks_process.gravity = Vector3(0.0, -7.5, 0.0)
	_sparks_process.damping_min = 2.5
	_sparks_process.damping_max = 4.5
	_sparks_process.scale_min = 0.75
	_sparks_process.scale_max = 1.45
	_sparks_process.scale_curve = _make_scale_curve()

	var spark_mesh: BoxMesh = BoxMesh.new()
	spark_mesh.size = Vector3(0.032, 0.24, 0.032)
	var spark_mat: StandardMaterial3D = StandardMaterial3D.new()
	spark_mat.albedo_color = Color(1.0, 0.90, 0.32, 1.0)
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.86, 0.22)
	spark_mat.emission_energy_multiplier = 2.6
	spark_mesh.material = spark_mat

	_sparks = GPUParticles3D.new()
	_sparks.name = "AerialSparks"
	_sparks.amount = 36
	_sparks.lifetime = 0.42
	_sparks.one_shot = true
	_sparks.explosiveness = 0.95
	_sparks.emitting = false
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sparks.process_material = _sparks_process
	_sparks.draw_pass_1 = spark_mesh
	add_child(_sparks)


func play_aerial_impact(
	mode_name: String,
	impact_position: Vector3,
	launch_velocity: Vector3,
	quality_mult: float = 1.0
) -> void:
	_ensure_nodes()
	global_position = impact_position

	var dir: Vector3 = launch_velocity.normalized() if launch_velocity.length_squared() > 0.01 else Vector3.FORWARD
	var ref_up: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var x_axis: Vector3 = dir.cross(ref_up).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	# PlaneMesh lies in XZ with +Y normal -> align +Y with strike velocity direction
	var ring_basis: Basis = Basis(x_axis, dir, z_axis)

	var is_bicycle: bool = (mode_name == "CHILENA")
	var is_header: bool = (mode_name == "CABEZA")
	# Phase 4: PERFECT contacts bloom a noticeably bigger, brighter shockwave.
	var scale_mult: float = clampf(quality_mult, 0.6, 1.6) * (1.15 if is_bicycle else (1.02 if is_header else 0.92))
	_active_max_scale = shockwave_max_scale * scale_mult
	if _ring_material != null:
		var ring_col: Color = Color(1.0, 0.80, 0.16) if is_bicycle else (Color(0.95, 0.55, 0.10) if is_header else Color(0.45, 0.92, 1.0))
		_ring_material.set_shader_parameter("ring_color", ring_col)
		_ring_material.set_shader_parameter("progress", 0.0)

	if _ring_primary != null:
		_ring_primary.basis = ring_basis
		_ring_primary.scale = Vector3.ONE * 0.45
		_ring_primary.visible = true
	if _ring_secondary != null:
		_ring_secondary.basis = ring_basis.rotated(x_axis, deg_to_rad(52.0))
		_ring_secondary.scale = Vector3.ONE * 0.38
		_ring_secondary.visible = true

	if _sparks != null:
		var yaw: float = atan2(-dir.x, -dir.z)
		_sparks.rotation = Vector3(0.0, yaw, 0.0)
		_sparks.restart()
		_sparks.emitting = true

	_ring_elapsed = 0.0
	_ring_active = true


func _process(delta: float) -> void:
	if not _ring_active:
		return

	# Advance smoothly with a tiny floor during hitstop so the initial impact burst reads crisply
	var effective_dt: float = maxf(delta, 0.0035)
	_ring_elapsed += effective_dt
	var t: float = clampf(_ring_elapsed / maxf(shockwave_duration, 0.05), 0.0, 1.0)

	if _ring_material != null:
		_ring_material.set_shader_parameter("progress", t)

	var eased: float = 1.0 - pow(1.0 - t, 2.4)
	var cur_scale: float = lerpf(0.45, _active_max_scale, eased)
	if _ring_primary != null:
		_ring_primary.scale = Vector3.ONE * cur_scale
	if _ring_secondary != null:
		_ring_secondary.scale = Vector3.ONE * (cur_scale * 0.82)

	if t >= 1.0:
		_ring_active = false
		_hide_rings()


func _hide_rings() -> void:
	if _ring_primary != null:
		_ring_primary.visible = false
	if _ring_secondary != null:
		_ring_secondary.visible = false
