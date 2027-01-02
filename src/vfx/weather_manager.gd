class_name WeatherManager
extends Node3D
## Dynamic stadium night weather system toggling between CLEAR_NIGHT and RAIN_NIGHT.
## Drives floodlit diagonal rain GPUParticles3D, wet mist halos, pitch/grass wetness shader uniforms,
## WorldEnvironment fog/bloom, volumetric floodlight beams, wet ball turf physics, KickImpactVFX wetness, and rain audio.

signal weather_changed(weather_id: String, wetness: float)

const DEFAULT_WEATHER_CONFIG_PATH: String = "res://resources/tuning/default_weather_config.tres"
const MODE_CLEAR_NIGHT: String = "CLEAR_NIGHT"
const MODE_RAIN_NIGHT: String = "RAIN_NIGHT"

@export var config: WeatherConfig
@export var initial_weather: String = MODE_CLEAR_NIGHT

var _current_weather: String = MODE_CLEAR_NIGHT
var _current_wetness: float = 0.0

var _stadium_node: Node = null
var _world_env: WorldEnvironment = null
var _pitch_mat: ShaderMaterial = null
var _grass_blades_mat: ShaderMaterial = null
var _beam_materials: Array[ShaderMaterial] = []
var _flag_materials: Array[ShaderMaterial] = []
var _ball: SoccerBall = null
var _kick_vfx: KickImpactVFX = null
var _audio_mgr: StadiumAudioManager = null
var _follow_target: Node3D = null

var _rain_particles: GPUParticles3D = null
var _mist_halos: Array[MeshInstance3D] = []


func _ready() -> void:
	add_to_group("weather_manager")
	if config == null:
		config = load(DEFAULT_WEATHER_CONFIG_PATH) as WeatherConfig
	_current_weather = initial_weather
	_build_rain_particles()
	_build_floodlight_mist_halos()
	call_deferred("_discover_and_apply_initial")


func _discover_and_apply_initial() -> void:
	_discover_scene_references()
	_apply_weather_state()


func set_references(
	stadium_node: Node,
	ball: SoccerBall,
	kick_vfx: KickImpactVFX,
	audio_mgr: StadiumAudioManager,
	follow_target: Node3D
) -> void:
	_stadium_node = stadium_node
	_ball = ball
	_kick_vfx = kick_vfx
	_audio_mgr = audio_mgr
	_follow_target = follow_target
	_discover_scene_references()
	_apply_weather_state()


func _discover_scene_references() -> void:
	if _stadium_node == null:
		var root: Node = get_tree().current_scene
		if root != null:
			_stadium_node = root.get_node_or_null("Stadium")
	if _stadium_node != null:
		_world_env = _stadium_node.get_node_or_null("WorldEnvironment") as WorldEnvironment
		var pitch_mesh: MeshInstance3D = _stadium_node.get_node_or_null("Pitch/PitchMesh") as MeshInstance3D
		if pitch_mesh != null and pitch_mesh.material_override is ShaderMaterial:
			_pitch_mat = pitch_mesh.material_override as ShaderMaterial
		_beam_materials.clear()
		_flag_materials.clear()
		_collect_stadium_materials(_stadium_node)

	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			_ball = balls[0] as SoccerBall
	if _audio_mgr == null:
		var auds: Array[Node] = get_tree().get_nodes_in_group("stadium_audio")
		if auds.size() > 0 and auds[0] is StadiumAudioManager:
			_audio_mgr = auds[0] as StadiumAudioManager


func _collect_stadium_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.material_override is ShaderMaterial:
			var sm: ShaderMaterial = mi.material_override as ShaderMaterial
			if sm.shader != null:
				var spath: String = sm.shader.resource_path
				if spath.ends_with("volumetric_beam.gdshader"):
					_beam_materials.append(sm)
				elif spath.ends_with("grass_blades_3d.gdshader"):
					_grass_blades_mat = sm
				elif spath.ends_with("corner_flag.gdshader"):
					# Phase 5: corner flag cloth materials get weather-reactive wind
					if not _flag_materials.has(sm):
						_flag_materials.append(sm)
	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		if mmi.material_override is ShaderMaterial:
			var sm2: ShaderMaterial = mmi.material_override as ShaderMaterial
			if sm2.shader != null and sm2.shader.resource_path.ends_with("grass_blades_3d.gdshader"):
				_grass_blades_mat = sm2
	for child: Node in node.get_children():
		_collect_stadium_materials(child)


func _build_rain_particles() -> void:
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "StadiumRainParticles"
	_rain_particles.amount = maxi(config.rain_particle_count if config != null else 1600, 1800)
	_rain_particles.lifetime = 0.78
	_rain_particles.preprocess = 1.2
	_rain_particles.local_coords = false
	_rain_particles.emitting = false
	_rain_particles.visible = false
	_rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_particles.visibility_aabb = AABB(Vector3(-42.0, -16.0, -42.0), Vector3(84.0, 32.0, 84.0))

	var wind_v: Vector3 = config.rain_wind_velocity if config != null else Vector3(-4.2, 0.0, 2.4)
	var fall_spd: float = config.rain_fall_speed if config != null else 20.0
	var box_ext: Vector3 = config.rain_box_extents if config != null else Vector3(24.0, 11.0, 24.0)
	var rain_dir: Vector3 = Vector3(wind_v.x, -fall_spd, wind_v.z).normalized()

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = box_ext
	pmat.direction = rain_dir
	pmat.spread = 3.5
	pmat.initial_velocity_min = fall_spd * 0.90
	pmat.initial_velocity_max = fall_spd * 1.15
	pmat.gravity = Vector3(wind_v.x * 0.25, -4.0, wind_v.z * 0.25)
	pmat.particle_flag_align_y = true
	pmat.scale_min = 0.90
	pmat.scale_max = 1.45
	_rain_particles.process_material = pmat

	# Crisp floodlit diagonal rain streak catching night stadium lights cleanly at broadcast resolution
	var streak_mesh: QuadMesh = QuadMesh.new()
	streak_mesh.size = Vector2(0.028, 0.88)

	var rain_shader: Shader = Shader.new()
	rain_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
void fragment() {
	float edge_x = 1.0 - smoothstep(0.0, 0.5, abs(UV.x - 0.5));
	float fade_y = smoothstep(0.0, 0.22, UV.y) * (1.0 - smoothstep(0.76, 1.0, UV.y));
	float a = edge_x * fade_y * 0.54;
	ALBEDO = vec3(0.76, 0.88, 1.0) * a;
	ALPHA = a;
}
"""
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = rain_shader
	streak_mesh.material = smat
	_rain_particles.draw_pass_1 = streak_mesh
	add_child(_rain_particles)


func _build_floodlight_mist_halos() -> void:
	# Soft atmospheric wet mist glow halos hovering directly beneath the 4 floodlight towers
	var mist_shader: Shader = Shader.new()
	mist_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
uniform float mist_alpha = 0.24;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec2 d = UV - vec2(0.5);
	float r = length(d) * 2.0;
	float glow = exp(-r * r * 3.4) * smoothstep(1.0, 0.2, r);
	float a = glow * mist_alpha;
	ALBEDO = vec3(0.68, 0.82, 1.0) * a;
	ALPHA = a;
}
"""
	var halo_positions: Array[Vector3] = [
		Vector3(-34.5, 25.0, -45.5),
		Vector3( 34.5, 25.0, -45.5),
		Vector3(-34.5, 25.0,  45.5),
		Vector3( 34.5, 25.0,  45.5),
	]
	for i: int in range(halo_positions.size()):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "FloodlightRainMist_%d" % i
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(22.0, 22.0)
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = mist_shader
		qm.material = sm
		mi.mesh = qm
		mi.position = halo_positions[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_mist_halos.append(mi)


func _process(_delta: float) -> void:
	if _rain_particles == null or not _rain_particles.visible:
		return
	# Keep rain emission box centered around active camera or ball so droplets are dense in every shot (TV, Pro, Close-up, Replay)
	var center: Vector3 = Vector3.ZERO
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		var fwd: Vector3 = -cam.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.001:
			fwd = fwd.normalized()
		center = cam.global_position + fwd * 12.0
	elif _follow_target != null and is_instance_valid(_follow_target):
		center = _follow_target.global_position
	_rain_particles.global_position = Vector3(
		clampf(center.x, -34.0, 34.0),
		12.0,
		clampf(center.z, -46.0, 46.0)
	)


func set_weather(weather_id: String) -> void:
	var norm: String = MODE_RAIN_NIGHT if weather_id == MODE_RAIN_NIGHT or weather_id == "RAIN" else MODE_CLEAR_NIGHT
	_current_weather = norm
	_apply_weather_state()


func toggle_weather() -> String:
	if _current_weather == MODE_RAIN_NIGHT:
		set_weather(MODE_CLEAR_NIGHT)
	else:
		set_weather(MODE_RAIN_NIGHT)
	return _current_weather


func _apply_weather_state() -> void:
	var is_rain: bool = (_current_weather == MODE_RAIN_NIGHT)
	if config != null:
		_current_wetness = config.rain_wetness if is_rain else config.clear_wetness
	else:
		_current_wetness = 0.92 if is_rain else 0.0

	# 1. Pitch & 3D grass wetness specular reflections
	# Broadcast "night dew" visual baseline (0.18) keeps a subtle wet specular sheen under
	# the floodlights even on CLEAR_NIGHT WITHOUT touching ball physics: the ball keeps
	# receiving the raw weather wetness (0.0 on clear nights), so gameplay stays identical.
	var visual_wetness: float = maxf(_current_wetness, 0.18)
	if _pitch_mat != null:
		_pitch_mat.set_shader_parameter("wetness", visual_wetness)
	if _grass_blades_mat != null:
		_grass_blades_mat.set_shader_parameter("wetness", visual_wetness)

	# 2. WorldEnvironment humid floodlight fog & subtle bloom lift
	if _world_env != null and _world_env.environment != null:
		var env: Environment = _world_env.environment
		if config != null:
			env.fog_density = config.rain_fog_density if is_rain else config.clear_fog_density
			env.fog_light_color = config.rain_fog_color if is_rain else config.clear_fog_color
			env.glow_bloom = config.rain_glow_bloom if is_rain else config.clear_glow_bloom
		else:
			env.fog_density = 0.0068 if is_rain else 0.0022
			env.glow_bloom = 0.25 if is_rain else 0.16

	# 3. Volumetric floodlight beams intensify subtly in rain haze
	var beam_op: float = (config.rain_beam_opacity if is_rain else config.clear_beam_opacity) if config != null else (0.24 if is_rain else 0.115)
	for bm: ShaderMaterial in _beam_materials:
		if bm != null:
			bm.set_shader_parameter("beam_opacity", beam_op)

	# 3b. Phase 5: corner flags react to weather (gentle clear-night breeze vs stormy rain gusts)
	var flag_wind: float = (config.rain_wind_speed if is_rain else config.clear_wind_speed) if config != null else (9.4 if is_rain else 3.2)
	var flag_amp: float = (config.rain_flag_wave_amp if is_rain else config.clear_flag_wave_amp) if config != null else (0.135 if is_rain else 0.042)
	for fm: ShaderMaterial in _flag_materials:
		if fm != null:
			fm.set_shader_parameter("wind_speed", flag_wind)
			fm.set_shader_parameter("wave_amp", flag_amp)

	# 4. Rain streaks & floodlight halos
	if _rain_particles != null:
		_rain_particles.visible = is_rain
		_rain_particles.emitting = is_rain
	for halo: MeshInstance3D in _mist_halos:
		if halo != null:
			halo.visible = is_rain

	# 5. Wet ball turf interaction (airborne flight stays untouched!)
	if _ball != null:
		var fric_s: float = config.wet_turf_friction_scale if config != null else 0.78
		var roll_s: float = config.wet_rolling_damping_scale if config != null else 0.80
		var skid_b: float = config.wet_bounce_skid_boost if config != null else 1.11
		_ball.set_weather_wetness(_current_wetness, fric_s, roll_s, skid_b)

	# 6. Kick/Slide water splash VFX, character moisture/sweat sheen & rain stadium ambience
	if _kick_vfx != null:
		_kick_vfx.set_wetness(_current_wetness)
	if is_inside_tree():
		var char_anims: Array[Node] = get_tree().get_nodes_in_group("character_animator")
		for ca: Node in char_anims:
			if ca.has_method("set_wetness"):
				ca.call("set_wetness", _current_wetness)
	if _audio_mgr != null:
		var rain_db: float = config.rain_ambience_volume_db if config != null else -17.5
		_audio_mgr.set_rain_ambience(is_rain, rain_db)

	weather_changed.emit(_current_weather, _current_wetness)


func get_weather_id() -> String:
	return _current_weather


func get_weather_display_name() -> String:
	return "NOCHE DE LLUVIA" if _current_weather == MODE_RAIN_NIGHT else "NOCHE DESPEJADA"


func is_raining() -> bool:
	return _current_weather == MODE_RAIN_NIGHT


func get_wetness() -> float:
	return _current_wetness


func set_rain_density_scale(density_scale: float) -> void:
	if _rain_particles != null:
		_rain_particles.amount_ratio = clampf(density_scale, 0.20, 1.0)


func get_rain_density_scale() -> float:
	return _rain_particles.amount_ratio if _rain_particles != null else 1.0


func set_quality_scale(is_mobile: bool) -> void:
	## Phase 5 mobile fill-rate guard: halve the big additive floodlight mist quads on
	## the MOBILE preset (4 x 22m add-blended quads -> 4 x 12m at reduced alpha) so
	## RAIN_NIGHT stays crisp at 60 FPS on mid-range Android GPUs without gameplay impact.
	var target_size: float = 12.0 if is_mobile else 22.0
	var target_alpha: float = 0.13 if is_mobile else 0.24
	for halo: MeshInstance3D in _mist_halos:
		if halo == null or not is_instance_valid(halo):
			continue
		var qm: QuadMesh = halo.mesh as QuadMesh
		if qm != null:
			qm.size = Vector2(target_size, target_size)
			var sm: ShaderMaterial = qm.material as ShaderMaterial
			if sm != null:
				sm.set_shader_parameter("mist_alpha", target_alpha)
