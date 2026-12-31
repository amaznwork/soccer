class_name KickImpactVFX
extends Node3D
## Photorealistic GPUParticles3D impact VFX: fine elongated dark-emerald grass blades, damp earth flecks,
## low-opacity feathered billboard mist (zero bubble spheres), and wet-turf water spray splashes.

@export_range(0.0, 1.0, 0.01) var min_power_threshold: float = 0.35

# Sprint 12: desktop base emitter budgets so mobile quality scaling never drifts (132 total on HIGH)
const BASE_TURF_AMOUNT: int = 44
const BASE_DIRT_AMOUNT: int = 28
const BASE_MIST_AMOUNT: int = 18
const BASE_WATER_AMOUNT: int = 42

var _turf_particles: GPUParticles3D = null
var _dirt_particles: GPUParticles3D = null
var _mist_particles: GPUParticles3D = null
var _water_particles: GPUParticles3D = null

var _turf_process: ParticleProcessMaterial = null
var _dirt_process: ParticleProcessMaterial = null
var _mist_process: ParticleProcessMaterial = null
var _water_process: ParticleProcessMaterial = null

var _blade_mat: StandardMaterial3D = null
var _mist_mat: ShaderMaterial = null
var _wetness: float = 0.0
var _water_splash_events: int = 0
var _kick_vfx_events: int = 0
var _slide_vfx_events: int = 0


## Sprint 12: mobile quality scaling for gl_compatibility / Android.
## MOBILE (0.55): 44->24 turf, 28->16 dirt, 18->8 mist, 42->20 water (68 total, ~half the HIGH budget).
func set_quality_scale(scale: float) -> void:
	if _turf_particles == null:
		_ensure_emitters()
		if _turf_particles == null:
			return
	var s: float = clampf(scale, 0.40, 1.0)
	_turf_particles.amount = maxi(6, int(round(float(BASE_TURF_AMOUNT) * s)))
	_dirt_particles.amount = maxi(6, int(round(float(BASE_DIRT_AMOUNT) * s)))
	_mist_particles.amount = maxi(4, int(round(float(BASE_MIST_AMOUNT) * s)))
	_water_particles.amount = maxi(8, int(round(float(BASE_WATER_AMOUNT) * s)))


func get_total_particle_budget() -> int:
	if _turf_particles == null or _dirt_particles == null or _mist_particles == null or _water_particles == null:
		return 0
	return _turf_particles.amount + _dirt_particles.amount + _mist_particles.amount + _water_particles.amount


func _ready() -> void:
	top_level = true
	add_to_group("kick_impact_vfx")
	_ensure_emitters()


func _make_scale_curve(start_v: float, peak_t: float, peak_v: float, end_v: float) -> CurveTexture:
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, start_v))
	curve.add_point(Vector2(peak_t, peak_v))
	curve.add_point(Vector2(1.0, end_v))
	var tex: CurveTexture = CurveTexture.new()
	tex.curve = curve
	return tex


func _make_tapered_blade_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = 0.0085
	var mw: float = 0.0055
	var mh: float = 0.052
	var th: float = 0.102
	var b0: Vector3 = Vector3(-hw, 0.0, 0.0)
	var b1: Vector3 = Vector3(hw, 0.0, 0.0)
	var m0: Vector3 = Vector3(-mw, mh, 0.004)
	var m1: Vector3 = Vector3(mw, mh, 0.004)
	var tip: Vector3 = Vector3(0.0, th, 0.011)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b0)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b1)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m1)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b0)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m1)
	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m0)
	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m0)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m1)
	st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()


func _make_mist_shader_material() -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec3 mist_color : source_color = vec3(0.84, 0.87, 0.85);
uniform float mist_opacity : hint_range(0.0, 0.45) = 0.20;

void vertex() {
	// Camera-facing billboard preserving particle scale cleanly in GL Compatibility
	vec3 scale_v = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * scale_v.x, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * scale_v.y, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * scale_v.z, 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float soft = 1.0 - smoothstep(0.08, 0.96, r);
	float wisp = 0.78 + 0.22 * sin(p.x * 5.2 + p.y * 4.4);
	float alpha = pow(soft, 2.35) * wisp * mist_opacity * COLOR.a;
	ALBEDO = mist_color;
	ALPHA = clamp(alpha, 0.0, 0.34);
}
"""
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = sh
	return smat


func _ensure_emitters() -> void:
	if _turf_particles != null:
		return

	# 1. Fine elongated deep-emerald grass blades aligned along ballistic flight
	_turf_process = ParticleProcessMaterial.new()
	_turf_process.particle_flag_align_y = true
	_turf_process.direction = Vector3(0.0, 0.76, -0.92)
	_turf_process.spread = 46.0
	_turf_process.initial_velocity_min = 3.6
	_turf_process.initial_velocity_max = 8.4
	_turf_process.gravity = Vector3(0.0, -15.0, 0.0)
	_turf_process.damping_min = 1.2
	_turf_process.damping_max = 2.6
	_turf_process.scale_min = 0.65
	_turf_process.scale_max = 1.32
	_turf_process.scale_curve = _make_scale_curve(1.0, 0.55, 0.92, 0.15)

	var blade_mesh: ArrayMesh = _make_tapered_blade_mesh()
	_blade_mat = StandardMaterial3D.new()
	_blade_mat.albedo_color = Color(0.055, 0.255, 0.062, 1.0)
	_blade_mat.roughness = 0.68
	_blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_turf_particles = GPUParticles3D.new()
	_turf_particles.name = "TurfBladeParticles"
	_turf_particles.amount = BASE_TURF_AMOUNT
	_turf_particles.lifetime = 0.52
	_turf_particles.one_shot = true
	_turf_particles.explosiveness = 0.92
	_turf_particles.emitting = false
	_turf_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_turf_particles.process_material = _turf_process
	_turf_particles.draw_pass_1 = blade_mesh
	_turf_particles.material_override = _blade_mat
	add_child(_turf_particles)

	# 2. Fine dark damp earth/soil flecks (small realistic turf crumbs, never chunky blocks)
	_dirt_process = ParticleProcessMaterial.new()
	_dirt_process.direction = Vector3(0.0, 0.85, -0.78)
	_dirt_process.spread = 52.0
	_dirt_process.initial_velocity_min = 2.8
	_dirt_process.initial_velocity_max = 6.8
	_dirt_process.gravity = Vector3(0.0, -16.0, 0.0)
	_dirt_process.damping_min = 1.0
	_dirt_process.damping_max = 2.2
	_dirt_process.scale_min = 0.55
	_dirt_process.scale_max = 1.15
	_dirt_process.scale_curve = _make_scale_curve(1.0, 0.60, 0.85, 0.15)

	var dirt_mesh: BoxMesh = BoxMesh.new()
	dirt_mesh.size = Vector3(0.022, 0.015, 0.020)
	var dirt_mat: StandardMaterial3D = StandardMaterial3D.new()
	dirt_mat.albedo_color = Color(0.24, 0.17, 0.10, 1.0)
	dirt_mat.roughness = 0.94
	dirt_mesh.material = dirt_mat

	_dirt_particles = GPUParticles3D.new()
	_dirt_particles.name = "DirtFleckParticles"
	_dirt_particles.amount = BASE_DIRT_AMOUNT
	_dirt_particles.lifetime = 0.48
	_dirt_particles.one_shot = true
	_dirt_particles.explosiveness = 0.92
	_dirt_particles.emitting = false
	_dirt_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dirt_particles.process_material = _dirt_process
	_dirt_particles.draw_pass_1 = dirt_mesh
	add_child(_dirt_particles)

	# 3. Subtle low-opacity feathered dust/water-vapor mist billboard quads (ZERO round bubble spheres!)
	_mist_process = ParticleProcessMaterial.new()
	_mist_process.direction = Vector3(0.0, 0.52, -0.82)
	_mist_process.spread = 62.0
	_mist_process.initial_velocity_min = 1.6
	_mist_process.initial_velocity_max = 4.4
	_mist_process.gravity = Vector3(0.0, -1.2, 0.0)
	_mist_process.damping_min = 4.2
	_mist_process.damping_max = 6.8
	_mist_process.scale_min = 0.70
	_mist_process.scale_max = 1.55
	_mist_process.scale_curve = _make_scale_curve(0.45, 0.35, 1.25, 1.70)
	var mist_grad: Gradient = Gradient.new()
	mist_grad.set_offset(0, 0.0)
	mist_grad.set_color(0, Color(1.0, 1.0, 1.0, 0.90))
	mist_grad.add_point(0.35, Color(1.0, 1.0, 1.0, 0.72))
	mist_grad.set_offset(mist_grad.get_point_count() - 1, 1.0)
	mist_grad.set_color(mist_grad.get_point_count() - 1, Color(1.0, 1.0, 1.0, 0.0))
	var mist_ramp: GradientTexture1D = GradientTexture1D.new()
	mist_ramp.gradient = mist_grad
	_mist_process.color_ramp = mist_ramp

	var mist_quad: QuadMesh = QuadMesh.new()
	mist_quad.size = Vector2(0.32, 0.32)
	_mist_mat = _make_mist_shader_material()

	_mist_particles = GPUParticles3D.new()
	_mist_particles.name = "SubtleMistParticles"
	_mist_particles.amount = BASE_MIST_AMOUNT
	_mist_particles.lifetime = 0.44
	_mist_particles.one_shot = true
	_mist_particles.explosiveness = 0.90
	_mist_particles.emitting = false
	_mist_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mist_particles.process_material = _mist_process
	_mist_particles.draw_pass_1 = mist_quad
	_mist_particles.material_override = _mist_mat
	add_child(_mist_particles)

	# 4. Fine glistening water-spray droplets for rainy/wet turf kicks, passes, slides & knee slides
	_water_process = ParticleProcessMaterial.new()
	_water_process.particle_flag_align_y = true
	_water_process.direction = Vector3(0.0, 0.78, -0.88)
	_water_process.spread = 54.0
	_water_process.initial_velocity_min = 3.2
	_water_process.initial_velocity_max = 8.6
	_water_process.gravity = Vector3(0.0, -14.2, 0.0)
	_water_process.damping_min = 0.8
	_water_process.damping_max = 2.0
	_water_process.scale_min = 0.65
	_water_process.scale_max = 1.45
	_water_process.scale_curve = _make_scale_curve(0.95, 0.45, 1.0, 0.12)

	var drop_mesh: BoxMesh = BoxMesh.new()
	drop_mesh.size = Vector3(0.007, 0.088, 0.007)
	var drop_mat: StandardMaterial3D = StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.80, 0.90, 1.0, 0.58)
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.roughness = 0.12
	drop_mat.metallic = 0.05
	drop_mat.emission_enabled = true
	drop_mat.emission = Color(0.55, 0.74, 0.96)
	drop_mat.emission_energy_multiplier = 0.55
	drop_mesh.material = drop_mat

	_water_particles = GPUParticles3D.new()
	_water_particles.name = "WaterSprayParticles"
	_water_particles.amount = BASE_WATER_AMOUNT
	_water_particles.lifetime = 0.48
	_water_particles.one_shot = true
	_water_particles.explosiveness = 0.88
	_water_particles.emitting = false
	_water_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_water_particles.process_material = _water_process
	_water_particles.draw_pass_1 = drop_mesh
	add_child(_water_particles)

	set_wetness(_wetness)


func set_wetness(wetness: float) -> void:
	_wetness = clampf(wetness, 0.0, 1.0)
	if _blade_mat != null:
		_blade_mat.albedo_color = Color(0.055, 0.255, 0.062, 1.0).lerp(Color(0.032, 0.185, 0.045, 1.0), _wetness)
		_blade_mat.roughness = lerpf(0.68, 0.34, _wetness)
	if _mist_mat != null:
		var dry_col: Color = Color(0.84, 0.85, 0.80)
		var wet_col: Color = Color(0.76, 0.86, 0.96)
		_mist_mat.set_shader_parameter("mist_color", dry_col.lerp(wet_col, _wetness))
		_mist_mat.set_shader_parameter("mist_opacity", lerpf(0.18, 0.24, _wetness))


func play_impact(impact_position: Vector3, launch_velocity: Vector3, power_ratio: float) -> void:
	if power_ratio < min_power_threshold:
		if _wetness >= 0.25 and launch_velocity.length() >= 8.0:
			play_water_splash(impact_position, launch_velocity, 0.55)
		return
	_ensure_emitters()
	_kick_vfx_events += 1

	var flat_dir: Vector3 = Vector3(launch_velocity.x, 0.0, launch_velocity.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	var ground_pos: Vector3 = Vector3(impact_position.x, maxf(0.06, impact_position.y - 0.04), impact_position.z)
	global_position = ground_pos
	global_rotation = Vector3(0.0, atan2(-flat_dir.x, -flat_dir.z), 0.0)

	var norm_p: float = clampf((power_ratio - min_power_threshold) / maxf(1.0 - min_power_threshold, 0.1), 0.0, 1.0)
	var power_scale: float = lerpf(0.92, 1.52, norm_p)
	if _turf_process != null:
		_turf_process.initial_velocity_min = 3.6 * power_scale
		_turf_process.initial_velocity_max = 8.2 * power_scale
	if _dirt_process != null:
		_dirt_process.initial_velocity_min = 2.8 * power_scale
		_dirt_process.initial_velocity_max = 6.6 * power_scale
	if _mist_process != null:
		_mist_process.initial_velocity_min = 1.6 * power_scale
		_mist_process.initial_velocity_max = 4.2 * power_scale

	if _turf_particles != null:
		_turf_particles.restart()
		_turf_particles.emitting = true
	if _dirt_particles != null:
		_dirt_particles.restart()
		_dirt_particles.emitting = true
	if _mist_particles != null:
		_mist_particles.restart()
		_mist_particles.emitting = true

	if _wetness >= 0.15 and _water_particles != null:
		if _water_process != null:
			_water_process.initial_velocity_min = 3.6 * power_scale
			_water_process.initial_velocity_max = 8.8 * power_scale
		_water_particles.restart()
		_water_particles.emitting = true
		_water_splash_events += 1


func play_slide_turf_spray(world_pos: Vector3, slide_dir: Vector3) -> void:
	_ensure_emitters()
	_slide_vfx_events += 1
	var flat_dir: Vector3 = Vector3(slide_dir.x, 0.0, slide_dir.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	global_position = Vector3(world_pos.x, 0.05, world_pos.z)
	global_rotation = Vector3(0.0, atan2(-flat_dir.x, -flat_dir.z), 0.0)

	if _turf_process != null:
		_turf_process.initial_velocity_min = 3.0
		_turf_process.initial_velocity_max = 7.0
	if _dirt_process != null:
		_dirt_process.initial_velocity_min = 2.4
		_dirt_process.initial_velocity_max = 5.6
	if _mist_process != null:
		_mist_process.initial_velocity_min = 1.5
		_mist_process.initial_velocity_max = 3.8

	if _turf_particles != null:
		_turf_particles.restart()
		_turf_particles.emitting = true
	if _dirt_particles != null:
		_dirt_particles.restart()
		_dirt_particles.emitting = true
	if _mist_particles != null:
		_mist_particles.restart()
		_mist_particles.emitting = true

	if _wetness >= 0.15 and _water_particles != null:
		if _water_process != null:
			_water_process.initial_velocity_min = 3.2
			_water_process.initial_velocity_max = 7.6
		_water_particles.restart()
		_water_particles.emitting = true
		_water_splash_events += 1


func play_water_splash(world_pos: Vector3, motion_vec: Vector3, intensity: float = 0.75) -> void:
	if _wetness < 0.15:
		return
	_ensure_emitters()
	var flat_dir: Vector3 = Vector3(motion_vec.x, 0.0, motion_vec.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	global_position = Vector3(world_pos.x, 0.05, world_pos.z)
	global_rotation = Vector3(0.0, atan2(-flat_dir.x, -flat_dir.z), 0.0)
	var k: float = clampf(intensity, 0.35, 1.45) * lerpf(0.65, 1.15, _wetness)
	if _water_process != null:
		_water_process.initial_velocity_min = 2.4 * k
		_water_process.initial_velocity_max = 6.2 * k
	if _mist_process != null:
		_mist_process.initial_velocity_min = 1.2 * k
		_mist_process.initial_velocity_max = 3.0 * k
	if _water_particles != null:
		_water_particles.restart()
		_water_particles.emitting = true
		_water_splash_events += 1
	if _mist_particles != null:
		_mist_particles.restart()
		_mist_particles.emitting = true


func uses_bubble_spheres() -> bool:
	return false


func get_water_splash_events() -> int:
	return _water_splash_events


func get_kick_vfx_events() -> int:
	return _kick_vfx_events


func get_slide_vfx_events() -> int:
	return _slide_vfx_events
