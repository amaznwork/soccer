class_name MatchIntroDirector
extends Node
## Broadcast TV Pre-Match Intro Director (2.4s skippable stadium crane sweep -> seamless blend to live camera).
## Displays the EA FC broadcast match plate ("AZUL FC vs ROJO FC • NOCHE DE ESTADIO") and hands off cleanly to kickoff.

signal intro_started()
signal intro_finished(skipped: bool)

@export_range(1.0, 4.0, 0.1) var default_duration_sec: float = 2.4

var _camera_rig: FollowCamera = null
var _match_hud: MatchHUD = null
var _touch_hud: TouchControls = null
var _weather_manager: WeatherManager = null

var _active: bool = false
var _elapsed: float = 0.0
var _duration: float = 2.4
var _skipped: bool = false
var _played_count: int = 0

var _crane_start_pos: Vector3 = Vector3(16.5, 11.6, 15.8)
var _crane_end_pos: Vector3 = Vector3(4.6, 3.25, 8.1)
var _crane_start_look: Vector3 = Vector3(0.0, 1.20, -2.5)
var _crane_end_look: Vector3 = Vector3(0.0, 1.15, 0.6)


func _ready() -> void:
	add_to_group("match_intro_director")


func set_references(
	camera_rig: FollowCamera,
	match_hud: MatchHUD,
	touch_hud: TouchControls,
	weather_manager: WeatherManager
) -> void:
	_camera_rig = camera_rig
	_match_hud = match_hud
	_touch_hud = touch_hud
	_weather_manager = weather_manager


func is_intro_active() -> bool:
	return _active


func get_played_count() -> int:
	return _played_count


func start_intro(duration_override_sec: float = -1.0) -> void:
	_duration = duration_override_sec if duration_override_sec > 0.4 else default_duration_sec
	_elapsed = 0.0
	_skipped = false
	_active = true
	_played_count += 1

	var subtitle: String = "NOCHE DE ESTADIO"
	if _weather_manager != null and _weather_manager.is_raining():
		subtitle = "NOCHE DE LLUVIA  •  NOCHE DE ESTADIO"

	if _touch_hud != null:
		_touch_hud.set_hud_visible(false)
	if _match_hud != null:
		_match_hud.hide_event_banner()
		_match_hud.set_intro_plate_visible(true, subtitle)

	if _camera_rig != null:
		_camera_rig.enter_cinematic_override(_crane_start_pos, _crane_start_look, 46.0)

	intro_started.emit()


func skip_intro() -> void:
	if not _active:
		return
	_skipped = true
	_finish_intro()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and (ek.physical_keycode == KEY_SPACE or ek.physical_keycode == KEY_ENTER or ek.physical_keycode == KEY_ESCAPE):
			get_viewport().set_input_as_handled()
			skip_intro()
	elif event is InputEventScreenTouch:
		var et: InputEventScreenTouch = event as InputEventScreenTouch
		if et.pressed:
			get_viewport().set_input_as_handled()
			skip_intro()


func _physics_process(delta: float) -> void:
	if not _active:
		return

	_elapsed += delta
	var u: float = clampf(_elapsed / maxf(_duration, 0.2), 0.0, 1.0)

	if _camera_rig != null:
		# Phase 1 (0%..76%): Sweeping broadcast crane descent toward center circle
		# Phase 2 (76%..100%): Smoothstep blend straight into live gameplay camera transform & FOV!
		var crane_u: float = clampf(u / 0.78, 0.0, 1.0)
		var ease_c: float = crane_u * crane_u * (3.0 - 2.0 * crane_u)
		var sweep_angle: float = lerpf(0.28, 0.0, ease_c)
		var base_pos: Vector3 = _crane_start_pos.lerp(_crane_end_pos, ease_c)
		var crane_pos: Vector3 = Vector3(
			base_pos.x * cos(sweep_angle) + base_pos.z * sin(sweep_angle) * 0.22,
			base_pos.y + sin(crane_u * PI) * 0.45,
			base_pos.z
		)
		var crane_look: Vector3 = _crane_start_look.lerp(_crane_end_look, ease_c)
		var crane_fov: float = lerpf(46.0, 52.0, ease_c)

		if u <= 0.76:
			_camera_rig.update_cinematic_override(crane_pos, crane_look, crane_fov)
		else:
			var blend_u: float = clampf((u - 0.76) / 0.24, 0.0, 1.0)
			var smooth_b: float = blend_u * blend_u * (3.0 - 2.0 * blend_u)
			var crane_xform: Transform3D = Transform3D(Basis.looking_at((crane_look - crane_pos).normalized(), Vector3.UP), crane_pos)
			var live_xform: Transform3D = _camera_rig.get_live_gameplay_camera_transform()
			var live_fov: float = _camera_rig.get_live_gameplay_fov()
			var out_pos: Vector3 = crane_xform.origin.lerp(live_xform.origin, smooth_b)
			var out_q: Quaternion = crane_xform.basis.get_rotation_quaternion().slerp(live_xform.basis.get_rotation_quaternion(), smooth_b)
			var out_fov: float = lerpf(crane_fov, live_fov, smooth_b)
			_camera_rig.update_cinematic_transform(Transform3D(Basis(out_q), out_pos), out_fov)

	if u >= 1.0:
		_finish_intro()


func _finish_intro() -> void:
	if not _active:
		return
	_active = false
	if _camera_rig != null:
		_camera_rig.exit_cinematic_override()
	if _match_hud != null:
		_match_hud.set_intro_plate_visible(false)
	if _touch_hud != null:
		_touch_hud.set_hud_visible(true)
	intro_finished.emit(_skipped)
