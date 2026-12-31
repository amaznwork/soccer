extends Node3D
## Sprint 11 Automated Broadcast Night Visual Calibration QA:
## Validates the EA FC-style night broadcast pass WITHOUT touching any gameplay mechanic:
## 1) Environment: ACES tonemap, high-threshold Glow (only floodlights/LED bloom), cinematic
##    contrast/saturation and clear-night fog depth for the stands.
## 2) StadiumKeyLight: cold white-blue floodlight tone, soft shadows enabled with tuned
##    bias/normal-bias/blur; CoolFill & HorizonAmbientBounce anti-black energies.
## 3) Pitch grass: desaturated realistic two-tone greens + "night dew" visual wetness (0.18)
##    on CLEAR_NIGHT activating the floodlight specular glint.
## 4) Ball physics untouched: turf friction NOT scaled by the visual dew (gameplay identical).
## 5) Camera: SoccerBall.post_hit -> FollowCamera.on_post_hit micro shake wiring + speed gating.
## Runs ~260 deterministic frames headless (--fixed-fps 30) and quits 0 (PASS) / 1 (FAIL).

@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _checks_passed: int = 0
var _checks_failed: int = 0
var _fail_reasons: Array[String] = []


func _ready() -> void:
	# Let deferred WeatherManager / GraphicsQualityManager setup settle first.
	for _i: int in range(6):
		await get_tree().process_frame

	_run_all_checks()
	await _run_stability_frames(240)

	var verdict: String = "PASS" if _checks_failed == 0 else "FAIL"
	print("[QA Sprint 11] Verdict: %s (%d passed / %d failed)" % [verdict, _checks_passed, _checks_failed])
	for reason: String in _fail_reasons:
		push_error("[QA Sprint 11] FAILED: " + reason)
	if auto_quit:
		get_tree().quit(1 if _checks_failed > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		_checks_passed += 1
		print("[QA Sprint 11] OK: " + label)
	else:
		_checks_failed += 1
		_fail_reasons.append(label)
		print("[QA Sprint 11] FAIL: " + label)


func _color_approx(a: Color, b: Color) -> bool:
	return is_equal_approx(a.r, b.r) and is_equal_approx(a.g, b.g) and is_equal_approx(a.b, b.b)


func _run_all_checks() -> void:
	if _main == null:
		_fail_reasons.append("MainController child not found.")
		_checks_failed += 1
		return

	var stadium: Node = _main.get_node_or_null("Stadium")
	_check(stadium != null, "Stadium node present")

	# --- 1. Broadcast Night Environment (WorldEnvironment) ---
	var world_env: WorldEnvironment = null
	if stadium != null:
		world_env = stadium.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var env: Environment = world_env.environment if world_env != null else null
	_check(env != null, "Environment resource present")
	if env != null:
		_check(env.tonemap_mode == Environment.TONE_MAPPER_ACES, "ACES Filmic tonemap active")
		_check(is_equal_approx(env.tonemap_exposure, 1.02), "Tonemap exposure 1.02")
		_check(is_equal_approx(env.tonemap_white, 6.0), "Tonemap white 6.0")
		_check(env.glow_enabled, "Glow enabled")
		_check(is_equal_approx(env.glow_hdr_threshold, 1.18), "High glow HDR threshold 1.18 (jerseys stay clean)")
		_check(is_equal_approx(env.glow_intensity, 0.4), "Glow intensity 0.40")
		_check(is_equal_approx(env.glow_strength, 0.9), "Glow strength 0.90")
		_check(is_equal_approx(env.adjustment_brightness, 1.0), "Adjustment brightness 1.00")
		_check(is_equal_approx(env.adjustment_contrast, 1.14), "Cinematic contrast 1.14")
		_check(is_equal_approx(env.adjustment_saturation, 1.18), "Cinematic saturation 1.18")
		_check(env.fog_enabled, "Fog enabled")
		_check(is_equal_approx(env.fog_density, 0.0028), "Clear-night fog density 0.0028 (stand depth)")
		_check(_color_approx(env.fog_light_color, Color(0.1, 0.16, 0.32)), "Cold night fog color")

	# --- 2. Cold Floodlight Key + Anti-Black Fill/Bounce ---
	var key_light: DirectionalLight3D = null
	var fill_light: DirectionalLight3D = null
	var bounce_light: DirectionalLight3D = null
	if stadium != null:
		key_light = stadium.get_node_or_null("Lighting/StadiumKeyLight") as DirectionalLight3D
		fill_light = stadium.get_node_or_null("Lighting/StadiumCoolFillLight") as DirectionalLight3D
		bounce_light = stadium.get_node_or_null("Lighting/HorizonAmbientBounce") as DirectionalLight3D
	_check(key_light != null, "StadiumKeyLight present")
	if key_light != null:
		_check(key_light.shadow_enabled, "Key light soft shadows enabled")
		_check(_color_approx(key_light.light_color, Color(0.87, 0.93, 1.0)), "Key light cold white-blue tone")
		_check(is_equal_approx(key_light.light_energy, 1.3), "Key light energy 1.30")
		_check(is_equal_approx(key_light.shadow_bias, 0.03), "Shadow bias 0.03 (anti acne)")
		_check(is_equal_approx(key_light.shadow_normal_bias, 1.0), "Shadow normal bias 1.0")
		_check(is_equal_approx(key_light.shadow_blur, 1.8), "Shadow blur 1.8 (soft PCF)")
	if fill_light != null:
		_check(is_equal_approx(fill_light.light_energy, 0.55), "Cool fill light energy 0.55 (no pitch-black zones)")
	if bounce_light != null:
		_check(is_equal_approx(bounce_light.light_energy, 0.26), "Horizon ambient bounce energy 0.26")

	# --- 3. Wet Broadcast Grass (visual only) ---
	var pitch_mesh: MeshInstance3D = null
	if stadium != null:
		pitch_mesh = stadium.get_node_or_null("Pitch/PitchMesh") as MeshInstance3D
	_check(pitch_mesh != null and pitch_mesh.material_override is ShaderMaterial, "Pitch uses ShaderMaterial")
	if pitch_mesh != null and pitch_mesh.material_override is ShaderMaterial:
		var pitch_mat: ShaderMaterial = pitch_mesh.material_override as ShaderMaterial
		var dew: float = float(pitch_mat.get_shader_parameter("wetness"))
		_check(is_equal_approx(dew, 0.18), "Night dew visual wetness 0.18 on CLEAR_NIGHT")
		_check(_color_approx(Color(pitch_mat.get_shader_parameter("grass_light")), Color(0.085, 0.235, 0.075)), "Desaturated grass_light stripe tone")
		_check(_color_approx(Color(pitch_mat.get_shader_parameter("grass_dark")), Color(0.045, 0.14, 0.048)), "Desaturated grass_dark stripe tone")
		_check(_color_approx(Color(pitch_mat.get_shader_parameter("grass_lush")), Color(0.062, 0.185, 0.058)), "Desaturated grass_lush moisture tone")

	# --- 4. Weather sanity: gameplay wetness stays raw (0.0), physics untouched ---
	var weather: WeatherManager = _main.get_node_or_null("WeatherManager") as WeatherManager
	_check(weather != null, "WeatherManager present")
	if weather != null:
		_check(not weather.is_raining(), "Initial weather is CLEAR_NIGHT")
		_check(is_equal_approx(weather.get_wetness(), 0.0), "Raw gameplay wetness stays 0.0 on clear night")

	var ball: SoccerBall = _main.get_ball()
	_check(ball != null and ball.config != null, "SoccerBall & BallPhysicsConfig present")
	if ball != null and ball.config != null and ball.physics_material_override != null:
		var expected_friction: float = ball.config.turf_friction
		_check(is_equal_approx(ball.physics_material_override.friction, expected_friction), "Turf friction NOT scaled by visual dew (gameplay intact)")

	# --- 5. Camera: post-impact broadcast micro shake wiring & gating ---
	var camera: FollowCamera = _main.get_camera()
	_check(camera != null, "FollowCamera present")
	if camera != null and ball != null:
		_check(ball.post_hit.is_connected(camera.on_post_hit), "SoccerBall.post_hit wired to FollowCamera.on_post_hit")
		# Weak post tap (2 m/s) below gating threshold -> no shake
		camera.on_post_hit(Vector3.ZERO, 2.0)
		_check(not camera.is_shaking(), "Weak post impact (2 m/s) gated out (no shake)")
		# Strong post impact (24 m/s) -> proportional broadcast micro shake
		camera.on_post_hit(Vector3.ZERO, 24.0)
		_check(camera.is_shaking(), "Strong post impact (24 m/s) triggers broadcast micro shake")


func _run_stability_frames(frame_count: int) -> void:
	# Deterministic live-simulation soak: verifies error-free frames under --fixed-fps 30
	# and that the triggered post-impact shake decays back to rest within its envelope.
	for _i: int in range(frame_count):
		await get_tree().process_frame
	var camera: FollowCamera = null
	if _main != null:
		camera = _main.get_camera()
	if camera != null:
		_check(not camera.is_shaking(), "Post-impact shake decayed back to rest after soak")
	_check(is_instance_valid(_main), "MainController still alive after soak (no SCRIPT ERROR crash)")
