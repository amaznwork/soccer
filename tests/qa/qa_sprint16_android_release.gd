class_name QASprint16AndroidRelease
extends Node3D
## Automated Sprint 16 Phase 5 QA: AAA Stadium Atmosphere Polish + Android Release Readiness.
## Fully deterministic & headless-safe (no audio hardware, no GPU-dependent asserts):
##  1. CLEAR_NIGHT applies the gentle breeze corner flag uniforms (wind_speed ~ 3.2).
##  2. Weather toggle to RAIN_NIGHT raises corner flag wind_speed & wave_amp uniforms.
##  3. Instanced MultiMesh crowd exists (> 500 spectators) and goal celebration lifts celebration_intensity.
##  4. Analytical net impact arms the goal_net.gdshader vertex ripple (impact_strength >= 0.8).
##  5. MOBILE quality preset caps rain density (0.38) and halves floodlight mist halo quads (22m -> 12m),
##     and HIGH preset restores both.
## Run: godot --headless tests/qa/qa_sprint16_android_release.tscn --fixed-fps 30

@export var test_duration_sec: float = 16.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _weather: WeatherManager = null
var _quality: GraphicsQualityManager = null
var _ball: SoccerBall = null
var _atm: StadiumAtmosphereController = null
var _damper: GoalNetDamper = null
var _flag_mat: ShaderMaterial = null
var _net_mat: ShaderMaterial = null
var _halo: MeshInstance3D = null

var _elapsed: float = 0.0
var _finished: bool = false
var _state: String = "WAIT_SETTLE"
var _phase_t: float = -1.0

var _clear_wind: float = -1.0
var _clear_amp: float = -1.0

var _clear_wind_ok: bool = false
var _flag_rain_ok: bool = false
var _crowd_count_ok: bool = false
var _celebration_ok: bool = false
var _net_ripple_ok: bool = false
var _mobile_quality_ok: bool = false
var _mist_mobile_ok: bool = false
var _quality_restored_ok: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 16 AR] MainController child not found.")
		_fail_quit()
		return

	_weather = _main.get_weather_manager()
	_quality = _main.get_graphics_quality_manager()
	_ball = _main.get_ball()
	if _weather == null or _quality == null or _ball == null:
		push_error("[QA Sprint 16 AR] Missing required references.")
		_fail_quit()
		return

	var stadium: Node = _main.get_node_or_null("Stadium")
	if stadium == null:
		push_error("[QA Sprint 16 AR] Stadium node not found.")
		_fail_quit()
		return

	# Corner flag cloth material (shared ShaderMaterial across all 4 WavingCloth meshes)
	var flag_mesh: MeshInstance3D = stadium.get_node_or_null("CornerFlags/CornerFlag_0/WavingCloth") as MeshInstance3D
	if flag_mesh != null:
		_flag_mat = flag_mesh.material_override as ShaderMaterial

	# Atmosphere controller (instanced MultiMesh crowd + goal celebration)
	var atm_nodes: Array[Node] = get_tree().get_nodes_in_group("stadium_atmosphere")
	if atm_nodes.size() > 0:
		_atm = atm_nodes[0] as StadiumAtmosphereController

	# First GoalNetDamper with actual net meshes (vertex ripple driver)
	var dampers: Array[Node] = get_tree().get_nodes_in_group("goal_trigger")
	for node: Node in dampers:
		var d: GoalNetDamper = node as GoalNetDamper
		if d != null and d.net_meshes.size() > 0:
			_damper = d
			break
	if _damper != null:
		var nm: MeshInstance3D = _damper.net_meshes[0] as MeshInstance3D
		if nm != null:
			_net_mat = nm.material_override as ShaderMaterial

	# Floodlight mist halo quad (WeatherManager child)
	_halo = _weather.get_node_or_null("FloodlightRainMist_0") as MeshInstance3D

	if _flag_mat == null or _atm == null or _damper == null or _net_mat == null or _halo == null:
		push_error("[QA Sprint 16 AR] Stadium atmosphere/weather nodes not found.")
		_fail_quit()
		return

	# Clean live match (same baseline as QA15) so goal handling runs the full chain
	var intro_dir: MatchIntroDirector = _main.get_intro_director()
	if intro_dir != null and intro_dir.is_intro_active():
		intro_dir.skip_intro()
	_main.start_match_3v3(true)

	print("[QA Sprint 16 AR] === START: Stadium Atmosphere Polish + Android Release Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _physics_process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta

	match _state:
		"WAIT_SETTLE":
			# Let deferred weather/material discovery settle, then pin a known CLEAR_NIGHT baseline.
			if _phase_t < 0.0:
				_phase_t = _elapsed
			if _elapsed >= _phase_t + 1.0:
				_weather.set_weather(WeatherManager.MODE_CLEAR_NIGHT)
				_phase_t = _elapsed
				_state = "CLEAR_CHECK"
		"CLEAR_CHECK":
			if _elapsed >= _phase_t + 0.4:
				_clear_wind = float(_flag_mat.get_shader_parameter("wind_speed"))
				_clear_amp = float(_flag_mat.get_shader_parameter("wave_amp"))
				_clear_wind_ok = absf(_clear_wind - 3.2) < 0.35
				_weather.set_weather(WeatherManager.MODE_RAIN_NIGHT)
				_phase_t = _elapsed
				_state = "RAIN_CHECK"
		"RAIN_CHECK":
			if _elapsed >= _phase_t + 0.4:
				var rain_wind: float = float(_flag_mat.get_shader_parameter("wind_speed"))
				var rain_amp: float = float(_flag_mat.get_shader_parameter("wave_amp"))
				_flag_rain_ok = (
					_weather.is_raining()
					and rain_wind >= _clear_wind + 3.0
					and rain_amp >= _clear_amp + 0.05
				)
				# Goal euphoria wave through the instanced 3D crowd
				_atm.trigger_goal_celebration(2.5)
				_phase_t = _elapsed
				_state = "CELEB_CHECK"
		"CELEB_CHECK":
			if _elapsed >= _phase_t + 0.4:
				_crowd_count_ok = _atm.get_spectator_count() > 500
				_celebration_ok = _atm.get_crowd_celebration_intensity() > 0.2
				# Synthetic analytical goal-line + back-net segment through the damper
				var prev_w: Vector3 = _damper.to_global(Vector3(0.0, 1.2, -0.05))
				var curr_w: Vector3 = _damper.to_global(Vector3(0.0, 1.2, -2.15))
				_damper.evaluate_ball_segment(_ball, prev_w, curr_w)
				_phase_t = _elapsed
				_state = "NET_CHECK"
		"NET_CHECK":
			if _elapsed >= _phase_t + 0.35:
				var strength: float = float(_net_mat.get_shader_parameter("impact_strength"))
				_net_ripple_ok = strength >= 0.75 and _damper.get_peak_displacement_m() >= 0.75
				_damper.reset_goal_state()
				_quality.apply_preset("MOBILE")
				_phase_t = _elapsed
				_state = "MOBILE_CHECK"
		"MOBILE_CHECK":
			if _elapsed >= _phase_t + 0.25:
				_mobile_quality_ok = (
					_quality.get_effective_preset() == "MOBILE"
					and _weather.get_rain_density_scale() <= 0.40
				)
				var qm: QuadMesh = _halo.mesh as QuadMesh
				_mist_mobile_ok = qm != null and absf(qm.size.x - 12.0) < 0.01
				_quality.apply_preset("HIGH")
				_phase_t = _elapsed
				_state = "RESTORE_CHECK"
		"RESTORE_CHECK":
			if _elapsed >= _phase_t + 0.25:
				var qm2: QuadMesh = _halo.mesh as QuadMesh
				_quality_restored_ok = (
					_weather.get_rain_density_scale() >= 0.99
					and qm2 != null
					and absf(qm2.size.x - 22.0) < 0.01
				)
				_state = "DONE"
		"DONE":
			_finish_test()

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	var pass_ok: bool = (
		_clear_wind_ok
		and _flag_rain_ok
		and _crowd_count_ok
		and _celebration_ok
		and _net_ripple_ok
		and _mobile_quality_ok
		and _mist_mobile_ok
		and _quality_restored_ok
	)
	print("[QA Sprint 16 AR] Corner flag clear breeze (wind ~ 3.2) -> %s" % str(_clear_wind_ok))
	print("[QA Sprint 16 AR] Corner flag storm gusts on RAIN_NIGHT -> %s" % str(_flag_rain_ok))
	print("[QA Sprint 16 AR] Instanced MultiMesh crowd (%d spectators) -> %s" % [
		_atm.get_spectator_count() if _atm != null else 0, str(_crowd_count_ok)
	])
	print("[QA Sprint 16 AR] Goal celebration crowd bounce -> %s" % str(_celebration_ok))
	print("[QA Sprint 16 AR] Goal net vertex ripple armed (impact_strength) -> %s" % str(_net_ripple_ok))
	print("[QA Sprint 16 AR] MOBILE preset rain density cap + mist halo scale -> %s | %s" % [
		str(_mobile_quality_ok), str(_mist_mobile_ok)
	])
	print("[QA Sprint 16 AR] HIGH preset restores rain + mist -> %s" % str(_quality_restored_ok))
	print("[QA Sprint 16 AR] === RESULT: %s ===" % ("PASS" if pass_ok else "FAIL"))
	if auto_quit:
		get_tree().quit(0 if pass_ok else 1)

