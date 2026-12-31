class_name BallTrail3D
extends Node3D
## Dynamic luminous ribbon trail behind SoccerBall activated by high speed or Magnus spin.

const TRAIL_SHADER_PATH: String = "res://assets/materials/ball_trail.gdshader"

@export var ball_path: NodePath
@export var camera_rig_path: NodePath
@export_range(8, 48, 1) var max_points: int = 26
@export_range(0.15, 0.55, 0.01) var point_lifetime: float = 0.32
@export_range(6.0, 25.0, 0.5) var activation_speed_mps: float = 11.5
@export_range(5.0, 35.0, 0.5) var activation_spin_rad_s: float = 12.0
@export_range(0.0, 1.0, 0.02) var kick_power_threshold: float = 0.40
@export_range(0.06, 0.35, 0.005) var max_half_width: float = 0.19

var _ball: SoccerBall = null
var _camera_rig: FollowCamera = null
var _mesh_instance: MeshInstance3D = null
var _immediate_mesh: ImmediateMesh = null
var _trail_material: ShaderMaterial = null

var _positions: Array[Vector3] = []
var _ages: Array[float] = []
var _spin_intensities: Array[float] = []
var _trail_intensity: float = 0.0
var _kick_glow_timer: float = 0.0
var _kick_glow_strength: float = 0.0
var _aerial_boost_timer: float = 0.0
var _power_blaze_timer: float = 0.0
var _finesse_glow_timer: float = 0.0
var _high_speed_hot: float = 0.0

# Phase 3: brief electric-blue hue flicker while a knuckleball POWER shot tumbles in flight
var _knuckle_shimmer_timer: float = 0.0
var _knuckle_shimmer_phase: float = 0.0

# Brief golden-orange kinetic flash right on the goal net at impact so ball never gets lost on white netting
var _net_flash_mesh: MeshInstance3D = null
var _net_flash_mat: StandardMaterial3D = null
var _net_flash_timer: float = 0.0
var _net_flash_duration: float = 0.24
var _replay_mode: bool = false

# Sprint 12: desktop base values captured at spawn so quality scaling never drifts
var _base_max_points: int = 26
var _base_lifetime: float = 0.32


func _ready() -> void:
	top_level = true
	add_to_group("ball_trail")
	global_transform = Transform3D.IDENTITY
	_base_max_points = max_points
	_base_lifetime = point_lifetime
	_ensure_mesh()
	_resolve_references()


## Sprint 12: mobile quality scaling for gl_compatibility / Android (fewer ribbon points, shorter life).
func set_quality_scale(scale: float) -> void:
	var s: float = clampf(scale, 0.40, 1.0)
	max_points = maxi(8, int(round(float(_base_max_points) * s)))
	point_lifetime = clampf(_base_lifetime * (0.78 + 0.22 * s), 0.15, 0.55)


func get_trail_intensity() -> float:
	return _trail_intensity


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	clear_trail()


func push_replay_sample(world_pos: Vector3, speed_mps: float, delta_sim: float) -> void:
	if not _replay_mode:
		return
	var idx: int = _ages.size() - 1
	while idx >= 0:
		_ages[idx] += delta_sim
		if _ages[idx] >= point_lifetime:
			_positions.remove_at(idx)
			_ages.remove_at(idx)
			_spin_intensities.remove_at(idx)
		idx -= 1

	var speed_kmh: float = speed_mps * 3.6
	var wants_hot: float = clampf((speed_kmh - 68.0) / 18.0, 0.0, 1.0)
	_high_speed_hot = lerpf(_high_speed_hot, wants_hot, 1.0 - exp(-14.0 * maxf(delta_sim, 0.004)))
	var target_i: float = clampf((speed_mps - activation_speed_mps) / 10.0, 0.0, 1.0)
	_trail_intensity = lerpf(_trail_intensity, target_i, 1.0 - exp(-22.0 * maxf(delta_sim, 0.004)))

	if _trail_intensity > 0.06:
		if _positions.is_empty() or _positions[_positions.size() - 1].distance_to(world_pos) >= 0.08:
			_positions.append(world_pos)
			_ages.append(0.0)
			_spin_intensities.append(clampf(target_i, 0.35, 1.0))
			if _positions.size() > max_points:
				_positions.remove_at(0)
				_ages.remove_at(0)
				_spin_intensities.remove_at(0)

	_rebuild_mesh()


func _ensure_mesh() -> void:
	if _mesh_instance != null:
		return
	_immediate_mesh = ImmediateMesh.new()
	_trail_material = ShaderMaterial.new()
	_trail_material.shader = load(TRAIL_SHADER_PATH) as Shader

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "BallTrailMesh"
	_mesh_instance.mesh = _immediate_mesh
	_mesh_instance.material_override = _trail_material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)

	# Lightweight emissive impact flash sphere for net collisions
	var flash_sphere: SphereMesh = SphereMesh.new()
	flash_sphere.radius = 0.34
	flash_sphere.height = 0.68
	flash_sphere.radial_segments = 14
	flash_sphere.rings = 7
	_net_flash_mat = StandardMaterial3D.new()
	_net_flash_mat.albedo_color = Color(1.0, 0.72, 0.14, 0.92)
	_net_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_net_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_net_flash_mat.emission_enabled = true
	_net_flash_mat.emission = Color(1.0, 0.56, 0.08)
	_net_flash_mat.emission_energy_multiplier = 3.2
	_net_flash_mat.no_depth_test = false

	_net_flash_mesh = MeshInstance3D.new()
	_net_flash_mesh.name = "NetImpactFlash"
	_net_flash_mesh.mesh = flash_sphere
	_net_flash_mesh.material_override = _net_flash_mat
	_net_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_net_flash_mesh.visible = false
	add_child(_net_flash_mesh)


func _resolve_references() -> void:
	if not ball_path.is_empty():
		var b: Node = get_node_or_null(ball_path)
		if b is SoccerBall:
			set_ball(b as SoccerBall)
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			set_ball(balls[0] as SoccerBall)

	if not camera_rig_path.is_empty():
		var c: Node = get_node_or_null(camera_rig_path)
		if c is FollowCamera:
			_camera_rig = c as FollowCamera
	if _camera_rig == null:
		var cams: Array[Node] = get_tree().get_nodes_in_group("follow_camera")
		if cams.size() > 0 and cams[0] is FollowCamera:
			_camera_rig = cams[0] as FollowCamera


func set_ball(ball: SoccerBall) -> void:
	if _ball == ball:
		return
	if _ball != null:
		if _ball.ball_reset.is_connected(_on_ball_reset):
			_ball.ball_reset.disconnect(_on_ball_reset)
		if _ball.kicked.is_connected(_on_ball_kicked):
			_ball.kicked.disconnect(_on_ball_kicked)
	_ball = ball
	if _ball != null:
		if not _ball.ball_reset.is_connected(_on_ball_reset):
			_ball.ball_reset.connect(_on_ball_reset)
		if not _ball.kicked.is_connected(_on_ball_kicked):
			_ball.kicked.connect(_on_ball_kicked)


func set_camera_rig(cam: FollowCamera) -> void:
	_camera_rig = cam


func trigger_aerial_boost(duration_sec: float = 1.25) -> void:
	_aerial_boost_timer = maxf(_aerial_boost_timer, duration_sec)
	_kick_glow_timer = maxf(_kick_glow_timer, duration_sec)
	_kick_glow_strength = 1.0
	_trail_intensity = 1.0
	_high_speed_hot = 1.0


func trigger_power_shot_boost(duration_sec: float = 1.45) -> void:
	_power_blaze_timer = maxf(_power_blaze_timer, duration_sec)
	_kick_glow_timer = maxf(_kick_glow_timer, duration_sec)
	_kick_glow_strength = 1.0
	_trail_intensity = 1.0
	_high_speed_hot = 1.0


func trigger_finesse_trail(duration_sec: float = 1.25) -> void:
	_finesse_glow_timer = maxf(_finesse_glow_timer, duration_sec)
	_kick_glow_timer = maxf(_kick_glow_timer, duration_sec)
	_kick_glow_strength = maxf(_kick_glow_strength, 0.88)
	_trail_intensity = maxf(_trail_intensity, 0.90)


## Phase 3: knuckleball shimmer — subtle electric-blue flicker on the ribbon while the ball
## wobbles unpredictably through the air after a low-spin POWER strike.
func trigger_knuckleball_shimmer(duration_sec: float = 1.2) -> void:
	_knuckle_shimmer_timer = maxf(_knuckle_shimmer_timer, duration_sec)
	_knuckle_shimmer_phase = 0.0


func play_net_impact_flash(impact_world_pos: Vector3) -> void:
	_ensure_mesh()
	if _net_flash_mesh == null:
		return
	_net_flash_mesh.global_position = impact_world_pos
	_net_flash_mesh.scale = Vector3.ONE * 0.55
	_net_flash_mesh.visible = true
	_net_flash_timer = _net_flash_duration
	if _net_flash_mat != null:
		_net_flash_mat.albedo_color = Color(1.0, 0.78, 0.22, 0.94)


func _on_ball_kicked(power_ratio: float, impact_pos: Vector3) -> void:
	if power_ratio < kick_power_threshold:
		return
	clear_trail()
	_kick_glow_timer = 1.35
	_kick_glow_strength = clampf((power_ratio - kick_power_threshold) / maxf(1.0 - kick_power_threshold, 0.1), 0.55, 1.0)
	_trail_intensity = maxf(_trail_intensity, _kick_glow_strength)
	if _ball != null and _ball.get_last_kick_speed_kmh() >= 85.0:
		_high_speed_hot = 1.0
	_positions.append(impact_pos)
	_ages.append(0.0)
	_spin_intensities.append(0.85)


func _on_ball_reset(_new_pos: Vector3) -> void:
	clear_trail()


func clear_trail() -> void:
	_positions.clear()
	_ages.clear()
	_spin_intensities.clear()
	_trail_intensity = 0.0
	_kick_glow_timer = 0.0
	_kick_glow_strength = 0.0
	_aerial_boost_timer = 0.0
	_power_blaze_timer = 0.0
	_finesse_glow_timer = 0.0
	_high_speed_hot = 0.0
	_knuckle_shimmer_timer = 0.0
	if _immediate_mesh != null:
		_immediate_mesh.clear_surfaces()
	if _mesh_instance != null:
		_mesh_instance.visible = false


func _physics_process(delta: float) -> void:
	if _replay_mode:
		return
	if _ball == null:
		_resolve_references()
		if _ball == null:
			return

	var speed: float = _ball.linear_velocity.length()
	var speed_kmh: float = speed * 3.6
	var spin_mag: float = _ball.angular_velocity.length()

	if _aerial_boost_timer > 0.0:
		_aerial_boost_timer = maxf(0.0, _aerial_boost_timer - delta)
	if _power_blaze_timer > 0.0:
		_power_blaze_timer = maxf(0.0, _power_blaze_timer - delta)
	if _finesse_glow_timer > 0.0:
		_finesse_glow_timer = maxf(0.0, _finesse_glow_timer - delta)
	if _knuckle_shimmer_timer > 0.0:
		_knuckle_shimmer_timer = maxf(0.0, _knuckle_shimmer_timer - delta)
		_knuckle_shimmer_phase += delta * 26.0

	if _kick_glow_timer > 0.0:
		_kick_glow_timer = maxf(0.0, _kick_glow_timer - delta)
		if speed < 3.5:
			_kick_glow_timer = minf(_kick_glow_timer, 0.14)

	# Shots >85 km/h, aerial strikes, or Power Shots ignite blazing emissive trail
	var wants_hot: float = 0.0
	if _aerial_boost_timer > 0.0 or _power_blaze_timer > 0.0 or speed_kmh >= 85.0 or (_kick_glow_timer > 0.2 and _ball.get_last_kick_speed_kmh() >= 85.0):
		wants_hot = 1.0
	elif speed_kmh >= 72.0:
		wants_hot = clampf((speed_kmh - 72.0) / 13.0, 0.0, 1.0)
	var hot_rate: float = 18.0 if wants_hot > _high_speed_hot else 4.5
	_high_speed_hot = lerpf(_high_speed_hot, wants_hot, 1.0 - exp(-hot_rate * delta))

	var kick_factor: float = 0.0
	if _kick_glow_timer > 0.0:
		kick_factor = _kick_glow_strength * clampf(_kick_glow_timer / 0.35, 0.0, 1.0)

	var airborne: bool = not _ball.is_grounded()
	var speed_factor: float = clampf((speed - activation_speed_mps) / 10.5, 0.0, 1.0) if (airborne or speed > activation_speed_mps + 2.5) else 0.0
	var spin_factor: float = clampf((spin_mag - activation_spin_rad_s) / 18.0, 0.0, 1.0) if (airborne and speed > 9.5) else 0.0
	var target_intensity: float = maxf(kick_factor, maxf(speed_factor, spin_factor))

	var rate: float = 24.0 if target_intensity > _trail_intensity else 8.0
	var blend: float = 1.0 - exp(-rate * delta)
	_trail_intensity = lerpf(_trail_intensity, target_intensity, blend)

	# Age and prune old trail points strictly within 0.30s-0.35s so the ribbon stays crisp and short
	var idx: int = _ages.size() - 1
	while idx >= 0:
		_ages[idx] += delta
		if _ages[idx] >= point_lifetime:
			_positions.remove_at(idx)
			_ages.remove_at(idx)
			_spin_intensities.remove_at(idx)
		idx -= 1

	# Record point every physics tick while ball is flying with energy
	if _trail_intensity > 0.08 and speed > 3.5:
		var pos: Vector3 = _ball.global_position
		if _positions.is_empty() or _positions[_positions.size() - 1].distance_squared_to(pos) > 0.002:
			_positions.append(pos)
			_ages.append(0.0)
			var spin_ratio: float = 1.0 if (_aerial_boost_timer > 0.0 or _power_blaze_timer > 0.0 or _high_speed_hot > 0.65) else clampf(spin_mag / 28.0, 0.0, 1.0)
			_spin_intensities.append(spin_ratio)
			while _positions.size() > max_points:
				_positions.remove_at(0)
				_ages.remove_at(0)
				_spin_intensities.remove_at(0)


func _process(delta: float) -> void:
	_rebuild_mesh()
	if _net_flash_timer > 0.0 and _net_flash_mesh != null:
		_net_flash_timer = maxf(0.0, _net_flash_timer - delta)
		var t: float = 1.0 - (_net_flash_timer / maxf(_net_flash_duration, 0.01))
		var sc: float = lerpf(0.55, 2.35, 1.0 - pow(1.0 - t, 2.2))
		_net_flash_mesh.scale = Vector3.ONE * sc
		if _net_flash_mat != null:
			var a: float = clampf((1.0 - t) * (1.0 - t) * 0.94, 0.0, 1.0)
			_net_flash_mat.albedo_color = Color(1.0, lerpf(0.84, 0.42, t), lerpf(0.24, 0.05, t), a)
		if _net_flash_timer <= 0.0:
			_net_flash_mesh.visible = false


func _rebuild_mesh() -> void:
	if _immediate_mesh == null or _mesh_instance == null:
		return
	_immediate_mesh.clear_surfaces()
	var count: int = _positions.size()
	if count < 2 or _trail_intensity < 0.04:
		_mesh_instance.visible = false
		return

	var cam: Camera3D = _camera_rig.get_camera() if _camera_rig != null else null
	var cam_pos: Vector3 = cam.global_position if cam != null else (_positions[count - 1] + Vector3(0.0, 3.0, 6.0))

	var hot_mix: float = maxf(clampf(_aerial_boost_timer / 0.4, 0.0, 1.0), _high_speed_hot)
	var blaze_mix: float = clampf(_power_blaze_timer / 0.45, 0.0, 1.0)
	var finesse_mix: float = clampf(_finesse_glow_timer / 0.45, 0.0, 1.0)
	var straight_col: Color = Color(1.0, 0.96, 0.80, 1.0).lerp(Color(1.0, 0.64, 0.10, 1.0), hot_mix * 0.78)
	var curve_col: Color = Color(1.0, 0.80, 0.14, 1.0).lerp(Color(1.0, 0.44, 0.04, 1.0), hot_mix * 0.88)
	if finesse_mix > 0.01 and blaze_mix < 0.1:
		curve_col = curve_col.lerp(Color(1.0, 0.88, 0.24, 1.0), finesse_mix * 0.55)
	if blaze_mix > 0.01:
		straight_col = straight_col.lerp(Color(1.0, 0.34, 0.06, 1.0), blaze_mix * 0.85)
		curve_col = curve_col.lerp(Color(1.0, 0.14, 0.04, 1.0), blaze_mix * 0.92)
	# Phase 3: knuckleball electric-blue flicker riding on top of the power blaze
	if _knuckle_shimmer_timer > 0.01:
		var knuckle_mix: float = clampf(_knuckle_shimmer_timer / 0.55, 0.0, 1.0)
		var flick: float = 0.5 + 0.5 * sin(_knuckle_shimmer_phase)
		var knuckle_col: Color = Color(0.58, 0.76, 1.0).lerp(Color(0.86, 0.93, 1.0), flick)
		straight_col = straight_col.lerp(knuckle_col, knuckle_mix * 0.42)
		curve_col = curve_col.lerp(knuckle_col, knuckle_mix * 0.36)

	if _trail_material != null:
		_trail_material.set_shader_parameter("hdr_glow", lerpf(lerpf(2.35, 3.25, hot_mix), 3.85, blaze_mix))
		_trail_material.set_shader_parameter("high_speed_hot", hot_mix)
		_trail_material.set_shader_parameter("power_shot_blaze", blaze_mix)

	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var denom: float = maxf(float(count - 1), 1.0)

	for i: int in range(count):
		var p: Vector3 = _positions[i]
		var u: float = float(i) / denom
		var life_t: float = 1.0 - clampf(_ages[i] / maxf(point_lifetime, 0.05), 0.0, 1.0)

		var tangent: Vector3
		if i == 0:
			tangent = _positions[1] - p
		elif i == count - 1:
			tangent = p - _positions[i - 1]
		else:
			tangent = _positions[i + 1] - _positions[i - 1]

		if tangent.length_squared() < 0.00001:
			tangent = Vector3.FORWARD
		else:
			tangent = tangent.normalized()

		var side: Vector3 = tangent.cross(cam_pos - p)
		if side.length_squared() < 0.0001:
			side = tangent.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized()

		# Smooth tapered silhouette: bold right behind the ball (u=1), tapering cleanly to a fine tip (u=0)
		var width_profile: float = pow(u, 1.35) * pow(life_t, 1.10)
		var boost_w: float = lerpf(1.0, 1.38, hot_mix) * lerpf(1.0, 1.18, blaze_mix)
		var half_w: float = max_half_width * width_profile * lerpf(0.82, 1.18, _trail_intensity) * boost_w
		var col: Color = straight_col.lerp(curve_col, clampf(_spin_intensities[i] * 0.92, 0.0, 1.0))
		col.a = clampf(pow(life_t, 1.12) * pow(u, 0.62) * lerpf(0.58, 0.98, maxf(_trail_intensity, maxf(hot_mix, blaze_mix) * 0.88)), 0.0, 0.98)

		_immediate_mesh.surface_set_color(col)
		_immediate_mesh.surface_set_uv(Vector2(u, 0.0))
		_immediate_mesh.surface_add_vertex(p - side * half_w)

		_immediate_mesh.surface_set_color(col)
		_immediate_mesh.surface_set_uv(Vector2(u, 1.0))
		_immediate_mesh.surface_add_vertex(p + side * half_w)

	_immediate_mesh.surface_end()
	_mesh_instance.visible = true
