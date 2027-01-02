class_name TouchControls
extends CanvasLayer
## Hybrid mobile/desktop sports HUD: floating joystick, multitouch camera, contextual DISPARAR/BARRIDA, AMAGUE, FILTRADO, discreet stamina bar, Height bar, Spin selector, FC shot profiles, and Goal banner.

signal camera_drag_delta(delta_pixels: Vector2)
signal reset_ball_pressed()
signal shoot_charge_pressed()
signal shoot_charge_released()
signal tackle_button_pressed()
signal tackle_button_released()
signal skill_button_pressed()
signal through_pass_pressed()
signal aerial_action_pressed()
signal pass_or_switch_pressed()
signal height_changed(value: float)
signal spin_changed(spin_vec: Vector2)

@export_range(40.0, 140.0, 2.0) var joystick_radius: float = 68.0
@export_range(0.05, 0.35, 0.01) var joystick_deadzone: float = 0.12

@onready var _root_control: Control = $RootControl as Control
@onready var _debug_panel: PanelContainer = $RootControl/TopLeftPanel as PanelContainer
@onready var _state_badge_label: Label = $RootControl/TopLeftPanel/Margin/VBox/HBox/StateBadge as Label
@onready var _speed_label: Label = $RootControl/TopLeftPanel/Margin/VBox/HBox/SpeedLabel as Label
@onready var _dribble_label: Label = $RootControl/TopLeftPanel/Margin/VBox/HBox/DribbleLabel as Label
@onready var _stamina_bar: ProgressBar = $RootControl/TopLeftPanel/Margin/VBox/StaminaRow/StaminaBar as ProgressBar
@onready var _stamina_pct_label: Label = $RootControl/TopLeftPanel/Margin/VBox/StaminaRow/StaminaPctLabel as Label
@onready var _reset_button: Button = $RootControl/TopRightBar/ResetBallButton as Button
@onready var _sprint_button: Button = $RootControl/SprintButton as Button
@onready var _shoot_button: Button = $RootControl/ShootButton as Button
@onready var _aerial_button: Button = $RootControl/AerialButton as Button
@onready var _pass_button: Button = $RootControl/PassButton as Button
@onready var _skill_button: Button = $RootControl/SkillButton as Button
@onready var _through_button: Button = $RootControl/ThroughButton as Button
@onready var _joystick_base: Control = $RootControl/JoystickBase as Control
@onready var _joystick_knob: Control = $RootControl/JoystickBase/JoystickKnob as Control

@onready var _height_slider: HeightSliderControl = $RootControl/HeightPanel/VBox/HeightSlider as HeightSliderControl
@onready var _height_value_label: Label = $RootControl/HeightPanel/VBox/HeightValueLabel as Label
@onready var _spin_selector: SpinSelectorControl = $RootControl/SpinPanel/VBox/SpinSelector as SpinSelectorControl
@onready var _spin_label: Label = $RootControl/SpinPanel/VBox/SpinLabel as Label

@onready var _power_badge: PanelContainer = $RootControl/PowerBadge as PanelContainer
@onready var _power_label: Label = $RootControl/PowerBadge/PowerLabel as Label

@onready var _aerial_prompt_badge: PanelContainer = $RootControl/AerialPromptBadge as PanelContainer
@onready var _aerial_prompt_title: Label = $RootControl/AerialPromptBadge/Margin/VBox/AerialTitle as Label
@onready var _aerial_prompt_hint: Label = $RootControl/AerialPromptBadge/Margin/VBox/AerialHint as Label

@onready var _goal_banner: PanelContainer = $RootControl/GoalBanner as PanelContainer
@onready var _goal_title_label: Label = $RootControl/GoalBanner/Margin/VBox/GoalTitle as Label
@onready var _goal_style_label: Label = $RootControl/GoalBanner/Margin/VBox/GoalStyle as Label
@onready var _goal_speed_label: Label = $RootControl/GoalBanner/Margin/VBox/GoalSpeed as Label

var _debug_hud_visible: bool = false
var _legacy_touch_widgets_visible: bool = true
var _joystick_default_center: Vector2 = Vector2(130.0, 580.0)
var _joystick_finger_id: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _joystick_vector: Vector2 = Vector2.ZERO
var _joystick_active_actions: bool = false

var _camera_finger_id: int = -1
var _camera_last_pos: Vector2 = Vector2.ZERO

var _sprint_touch_active: bool = false
var _shoot_touch_active: bool = false
var _tackle_touch_active: bool = false
var _mouse_joystick_active: bool = false

var _player_ref: Node3D = null
var _camera_ref: FollowCamera = null
var _is_charging_visual: bool = false
var _active_shot_profile: String = "STANDARD"
var _is_defense_context: bool = false
var _goal_banner_timer: float = 0.0
var _aerial_window_mode: String = "NONE"
var _aerial_pulse_time: float = 0.0

var _stamina_fill_style: StyleBoxFlat = null
var _shoot_normal_style: StyleBox = null
var _shoot_pressed_style: StyleBox = null
var _shoot_hover_style: StyleBox = null
var _tackle_normal_style: StyleBoxFlat = null
var _tackle_pressed_style: StyleBoxFlat = null
var _tackle_hover_style: StyleBoxFlat = null


func _ready() -> void:
	# Hide debug telemetry ("IDLE 0.0 m/s | BALL: FREE") by default for clean Broadcast TV HUD (toggle with F3)
	set_debug_hud_visible(false)

	if _joystick_base != null:
		_joystick_default_center = _joystick_base.position + _joystick_base.size * 0.5

	if _stamina_bar != null:
		var base_fill: StyleBox = _stamina_bar.get_theme_stylebox("fill")
		if base_fill is StyleBoxFlat:
			_stamina_fill_style = (base_fill as StyleBoxFlat).duplicate() as StyleBoxFlat
			_stamina_bar.add_theme_stylebox_override("fill", _stamina_fill_style)

	_init_contextual_shoot_styles()

	if _reset_button != null:
		_reset_button.pressed.connect(_on_reset_pressed)

	if _sprint_button != null:
		_sprint_button.button_down.connect(_on_sprint_button_down)
		_sprint_button.button_up.connect(_on_sprint_button_up)

	if _shoot_button != null:
		_shoot_button.button_down.connect(_on_shoot_button_down)
		_shoot_button.button_up.connect(_on_shoot_button_up)

	if _aerial_button != null:
		_aerial_button.button_down.connect(_on_aerial_button_down)

	if _pass_button != null:
		_pass_button.button_down.connect(_on_pass_button_down)

	if _skill_button != null:
		_skill_button.button_down.connect(_on_skill_button_down)

	if _through_button != null:
		_through_button.button_down.connect(_on_through_button_down)

	if _height_slider != null:
		_height_slider.height_changed.connect(_on_height_slider_changed)
		_update_height_readout(_height_slider.value)

	if _spin_selector != null:
		_spin_selector.spin_changed.connect(_on_spin_selector_changed)
		_update_spin_readout(_spin_selector.spin_value)

	if _power_badge != null:
		_power_badge.visible = false

	if _aerial_prompt_badge != null:
		_aerial_prompt_badge.visible = false

	if _goal_banner != null:
		_goal_banner.visible = false
	if _goal_style_label != null:
		_goal_style_label.visible = false

	_reset_joystick_visual()


func set_debug_hud_visible(enabled: bool) -> void:
	_debug_hud_visible = enabled
	if _debug_panel != null:
		_debug_panel.visible = enabled


func is_debug_hud_visible() -> bool:
	return _debug_hud_visible and (_debug_panel != null and _debug_panel.visible)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.physical_keycode == KEY_F3:
			set_debug_hud_visible(not _debug_hud_visible)
			get_viewport().set_input_as_handled()


func _init_contextual_shoot_styles() -> void:
	if _shoot_button == null:
		return
	_shoot_normal_style = _shoot_button.get_theme_stylebox("normal")
	_shoot_pressed_style = _shoot_button.get_theme_stylebox("pressed")
	_shoot_hover_style = _shoot_button.get_theme_stylebox("hover")

	_tackle_normal_style = _make_circle_style(Color(0.68, 0.14, 0.22, 0.88), Color(1.0, 0.46, 0.48, 0.96), 62)
	_tackle_pressed_style = _make_circle_style(Color(0.92, 0.22, 0.28, 0.98), Color(1.0, 0.92, 0.92, 1.0), 62)
	_tackle_hover_style = _make_circle_style(Color(0.80, 0.18, 0.26, 0.94), Color(1.0, 0.64, 0.62, 1.0), 62)


func _make_circle_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 3
	sb.border_width_top = 3
	sb.border_width_right = 3
	sb.border_width_bottom = 3
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_right = radius
	sb.corner_radius_bottom_left = radius
	return sb


func _exit_tree() -> void:
	if _joystick_active_actions:
		_release_joystick_actions()
	if _sprint_touch_active:
		Input.action_release("sprint")


func set_world_references(player: Node3D, follow_camera: FollowCamera) -> void:
	_player_ref = player
	_camera_ref = follow_camera


func _process(delta: float) -> void:
	if _is_charging_visual:
		_position_power_badge()

	if _goal_banner_timer > 0.0 and _goal_banner != null:
		_goal_banner_timer = maxf(0.0, _goal_banner_timer - delta)
		if _goal_banner_timer <= 0.0:
			_goal_banner.visible = false
		elif _goal_banner_timer < 0.65:
			_goal_banner.modulate.a = clampf(_goal_banner_timer / 0.65, 0.0, 1.0)
		else:
			_goal_banner.modulate.a = 1.0

	if _aerial_prompt_badge != null and _aerial_window_mode != "NONE":
		var hide_for_goal: bool = _goal_banner != null and _goal_banner.visible
		_aerial_prompt_badge.visible = not hide_for_goal
		if not hide_for_goal:
			_aerial_pulse_time += maxf(delta, 0.004)
			var pulse: float = 1.0 + 0.055 * sin(_aerial_pulse_time * 8.5)
			_aerial_prompt_badge.pivot_offset = _aerial_prompt_badge.size * 0.5
			_aerial_prompt_badge.scale = Vector2(pulse, pulse)
			_aerial_prompt_badge.modulate.a = lerpf(0.90, 1.0, 0.5 + 0.5 * sin(_aerial_pulse_time * 8.5))


func on_player_movement_state(state_name: String, speed_mps: float, is_sprinting: bool) -> void:
	if _state_badge_label != null:
		_state_badge_label.text = state_name
		if state_name == "CHILENA" or state_name == "STEPOVER" or state_name == "ROULETTE":
			_state_badge_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.16, 1.0))
		elif state_name == "SLIDE_TACKLE" or state_name == "TACKLE":
			_state_badge_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42, 1.0))
		elif state_name == "VOLEA":
			_state_badge_label.add_theme_color_override("font_color", Color(0.32, 0.96, 1.0, 1.0))
		elif state_name == "AIM":
			_state_badge_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.22, 1.0))
		elif is_sprinting:
			_state_badge_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.18, 1.0))
		elif state_name == "RUN":
			_state_badge_label.add_theme_color_override("font_color", Color(0.35, 0.88, 1.0, 1.0))
		else:
			_state_badge_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.92, 1.0))

	if _speed_label != null:
		_speed_label.text = "%.1f m/s" % speed_mps


func on_player_dribble_state(is_dribbling: bool, _ball_distance: float) -> void:
	if _dribble_label != null:
		_dribble_label.text = "BALL: LOCKED" if is_dribbling else "BALL: FREE"
		var col: Color = Color(0.32, 0.96, 0.56, 1.0) if is_dribbling else Color(0.62, 0.68, 0.76, 1.0)
		_dribble_label.add_theme_color_override("font_color", col)


# Phase 6 (Sprint 17): skill-move feedback state (cooldown dimming + success flash)
var _skill_feedback_can_use: bool = true
var _skill_flash_tween: Tween = null


func on_stamina_changed(ratio: float, is_exhausted: bool) -> void:
	var r: float = clampf(ratio, 0.0, 1.0)
	if _stamina_bar != null:
		_stamina_bar.value = r * 100.0
	if _stamina_pct_label != null:
		_stamina_pct_label.text = "%d%%" % int(round(r * 100.0))
	var fill_col: Color
	if is_exhausted or r < 0.20:
		fill_col = Color(0.98, 0.22, 0.20, 0.98)
	elif r < 0.55:
		var t: float = clampf((r - 0.20) / 0.35, 0.0, 1.0)
		fill_col = Color(0.98, 0.68, 0.14, 0.96).lerp(Color(0.28, 0.94, 0.56, 0.96), t)
	else:
		var t_hi: float = clampf((r - 0.55) / 0.45, 0.0, 1.0)
		fill_col = Color(0.28, 0.94, 0.56, 0.96).lerp(Color(0.88, 0.99, 0.94, 0.98), t_hi * 0.45)

	if _stamina_fill_style != null:
		_stamina_fill_style.bg_color = fill_col
	if _stamina_pct_label != null:
		_stamina_pct_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.40, 1.0) if is_exhausted else Color(0.86, 0.96, 0.92, 0.95))


## Phase 6 (Sprint 17): skill-move availability feedback — dim the REGATE button while
## the skill cooldown runs or stamina is exhausted; flash a bright accent on success.
func update_skill_feedback(can_use: bool, _cooldown_ratio: float = 1.0) -> void:
	_skill_feedback_can_use = can_use
	_apply_skill_button_feedback()


func flash_skill_move_success() -> void:
	if _skill_button == null:
		return
	_skill_button.modulate = Color(1.35, 1.18, 0.45, 1.0)
	if _skill_flash_tween != null and _skill_flash_tween.is_valid():
		_skill_flash_tween.kill()
	_skill_flash_tween = create_tween()
	_skill_flash_tween.tween_property(
		_skill_button,
		"modulate",
		Color(1.0, 1.0, 1.0, 0.45 if not _skill_feedback_can_use else 1.0),
		0.3
	)


func _apply_skill_button_feedback() -> void:
	if _skill_button == null:
		return
	_skill_button.modulate = Color(1.0, 1.0, 1.0, 0.45 if not _skill_feedback_can_use else 1.0)


func set_legacy_touch_widgets_visible(enabled: bool) -> void:
	_legacy_touch_widgets_visible = enabled
	if _joystick_base != null:
		_joystick_base.visible = enabled
	if _sprint_button != null:
		_sprint_button.visible = enabled
	if _shoot_button != null:
		_shoot_button.visible = enabled
	if _aerial_button != null:
		_aerial_button.visible = enabled
	if _pass_button != null and not enabled:
		_pass_button.visible = false
	if _skill_button != null and not enabled:
		_skill_button.visible = false
	if _through_button != null and not enabled:
		_through_button.visible = false
	if not enabled and _joystick_active_actions:
		_release_joystick_actions()


func set_tactical_context(is_defense: bool, has_ball: bool, is_match_3v3: bool) -> void:
	if _skill_button != null:
		_skill_button.visible = _legacy_touch_widgets_visible and has_ball
	if _through_button != null:
		_through_button.visible = _legacy_touch_widgets_visible and is_match_3v3 and has_ball

	if is_defense != _is_defense_context:
		_is_defense_context = is_defense
		if _shoot_button != null:
			if _is_defense_context:
				_shoot_button.text = "BARRIDA"
				if _tackle_normal_style != null:
					_shoot_button.add_theme_stylebox_override("normal", _tackle_normal_style)
				if _tackle_pressed_style != null:
					_shoot_button.add_theme_stylebox_override("pressed", _tackle_pressed_style)
				if _tackle_hover_style != null:
					_shoot_button.add_theme_stylebox_override("hover", _tackle_hover_style)
			else:
				_shoot_button.text = "DISPARAR"
				if _shoot_normal_style != null:
					_shoot_button.add_theme_stylebox_override("normal", _shoot_normal_style)
				if _shoot_pressed_style != null:
					_shoot_button.add_theme_stylebox_override("pressed", _shoot_pressed_style)
				if _shoot_hover_style != null:
					_shoot_button.add_theme_stylebox_override("hover", _shoot_hover_style)


func on_aerial_window_changed(mode_name: String, _ball_height: float = 0.0, _distance: float = 0.0) -> void:
	_aerial_window_mode = mode_name
	_aerial_pulse_time = 0.0

	var is_active: bool = (mode_name == "VOLEA" or mode_name == "CHILENA")
	var is_bicycle: bool = (mode_name == "CHILENA")

	if _aerial_prompt_badge != null:
		_aerial_prompt_badge.visible = is_active and not (_goal_banner != null and _goal_banner.visible)
		_aerial_prompt_badge.scale = Vector2.ONE
		_aerial_prompt_badge.modulate.a = 1.0

	if _aerial_prompt_title != null and is_active:
		_aerial_prompt_title.text = "¡CHILENA!" if is_bicycle else "¡VOLEA!"
		var accent: Color = Color(1.0, 0.86, 0.20, 1.0) if is_bicycle else Color(0.38, 0.96, 1.0, 1.0)
		_aerial_prompt_title.add_theme_color_override("font_color", accent)

	if _aerial_prompt_hint != null and is_active:
		_aerial_prompt_hint.text = "[E] / DISPARAR"

	if _aerial_button != null:
		if is_bicycle:
			_aerial_button.text = "¡CHILENA!"
		elif mode_name == "VOLEA":
			_aerial_button.text = "¡VOLEA!"
		else:
			_aerial_button.text = "ELEVAR"


func on_shot_profile_changed(profile_name: String) -> void:
	_active_shot_profile = profile_name


func on_shot_charge_started() -> void:
	_is_charging_visual = true
	if _power_badge != null:
		_power_badge.visible = true
	_position_power_badge()


func on_shot_charge_updated(power_ratio: float, height_ratio: float, spin_vec: Vector2) -> void:
	_is_charging_visual = true
	var pct: int = int(round(clampf(power_ratio, 0.0, 1.0) * 100.0))
	if _power_badge != null:
		_power_badge.visible = true
	if _power_label != null:
		if _active_shot_profile == "FINESSE":
			_power_label.text = "%d%% COLOCADO" % pct
			_power_label.add_theme_color_override("font_color", Color(0.45, 0.98, 0.72, 1.0))
		elif _active_shot_profile == "POWER":
			_power_label.text = "%d%% POTENTE" % pct
			_power_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.14, 1.0))
		else:
			_power_label.text = "%d%%" % pct
			if power_ratio >= 0.75:
				var hot: float = clampf((power_ratio - 0.75) / 0.25, 0.0, 1.0)
				var col: Color = Color(1.0, lerpf(0.58, 0.22, hot), lerpf(0.14, 0.12, hot), 1.0)
				_power_label.add_theme_color_override("font_color", col)
			else:
				var col_low: Color = Color(0.98, 0.98, 1.0, 1.0).lerp(Color(1.0, 0.88, 0.20, 1.0), clampf(power_ratio / 0.75, 0.0, 1.0))
				_power_label.add_theme_color_override("font_color", col_low)
	_position_power_badge()
	on_height_synced(height_ratio)
	on_spin_synced(spin_vec)


func on_shot_charge_ended(_p1: Variant = null, _p2: Variant = null, _p3: Variant = null, _p4: Variant = null) -> void:
	_is_charging_visual = false
	_active_shot_profile = "STANDARD"
	if _power_badge != null:
		_power_badge.visible = false


func on_height_synced(height_ratio: float) -> void:
	if _height_slider != null:
		_height_slider.set_value_silent(height_ratio)
	_update_height_readout(height_ratio)


func on_spin_synced(spin_vec: Vector2) -> void:
	if _spin_selector != null:
		_spin_selector.set_spin_silent(spin_vec)
	_update_spin_readout(spin_vec)


func show_goal_banner(_goal_id: String, _impact_pos: Vector3, speed_kmh: float, style_tag: String = "") -> void:
	if _goal_banner == null:
		return
	if _goal_title_label != null:
		_goal_title_label.text = "¡GOL!"
	if _goal_style_label != null:
		var clean_tag: String = style_tag.strip_edges().to_upper()
		if clean_tag.is_empty():
			_goal_style_label.visible = false
		else:
			_goal_style_label.visible = true
			_goal_style_label.text = clean_tag
			var tag_col: Color = Color(0.38, 0.95, 1.0, 1.0)
			if clean_tag == "CHILENA":
				tag_col = Color(1.0, 0.82, 0.18, 1.0)
			elif clean_tag == "DISPARO POTENTE":
				tag_col = Color(1.0, 0.42, 0.16, 1.0)
			elif clean_tag == "TIRO COLOCADO":
				tag_col = Color(0.42, 0.98, 0.72, 1.0)
			_goal_style_label.add_theme_color_override("font_color", tag_col)
	if _goal_speed_label != null:
		_goal_speed_label.text = "%.0f km/h" % maxf(speed_kmh, 1.0)
	if _aerial_prompt_badge != null:
		_aerial_prompt_badge.visible = false
	_goal_banner.visible = true
	_goal_banner.modulate.a = 1.0
	_goal_banner_timer = 3.6


func hide_goal_banner() -> void:
	_goal_banner_timer = 0.0
	if _goal_banner != null:
		_goal_banner.visible = false


func _position_power_badge() -> void:
	if _power_badge == null:
		return
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var target_screen: Vector2 = Vector2(vp_size.x * 0.5 + 58.0, vp_size.y * 0.44)

	if _player_ref != null and _camera_ref != null:
		var cam: Camera3D = _camera_ref.get_camera()
		if cam != null:
			var world_anchor: Vector3 = _player_ref.global_position + Vector3(0.0, 2.25, 0.0)
			if not cam.is_position_behind(world_anchor):
				var projected: Vector2 = cam.unproject_position(world_anchor)
				target_screen = projected + Vector2(54.0, -24.0)

	var badge_size: Vector2 = _power_badge.size
	target_screen.x = clampf(target_screen.x, 24.0, maxf(24.0, vp_size.x - badge_size.x - 110.0))
	target_screen.y = clampf(target_screen.y, 76.0, maxf(76.0, vp_size.y - badge_size.y - 170.0))
	_power_badge.position = target_screen


func _update_height_readout(value: float) -> void:
	if _height_value_label != null:
		_height_value_label.text = "%d%%" % int(round(clampf(value, 0.0, 1.0) * 100.0))


func _update_spin_readout(spin_vec: Vector2) -> void:
	if _spin_label == null:
		return
	if spin_vec.length() < 0.12:
		_spin_label.text = "SPIN: CENTER"
		return
	var parts: PackedStringArray = PackedStringArray()
	if spin_vec.x <= -0.15:
		parts.append("CURVE L")
	elif spin_vec.x >= 0.15:
		parts.append("CURVE R")
	if spin_vec.y >= 0.15:
		parts.append("DIP")
	elif spin_vec.y <= -0.15:
		parts.append("FLOAT")
	_spin_label.text = " + ".join(parts) if parts.size() > 0 else "SPIN: CENTER"


func _on_height_slider_changed(val: float) -> void:
	_update_height_readout(val)
	height_changed.emit(val)


func _on_spin_selector_changed(spin_vec: Vector2) -> void:
	_update_spin_readout(spin_vec)
	spin_changed.emit(spin_vec)


func _on_reset_pressed() -> void:
	reset_ball_pressed.emit()


func _on_sprint_button_down() -> void:
	_sprint_touch_active = true
	Input.action_press("sprint")


func _on_sprint_button_up() -> void:
	_sprint_touch_active = false
	Input.action_release("sprint")


func _on_shoot_button_down() -> void:
	if _is_defense_context:
		_tackle_touch_active = true
		tackle_button_pressed.emit()
	else:
		_shoot_touch_active = true
		shoot_charge_pressed.emit()


func _on_shoot_button_up() -> void:
	if _tackle_touch_active:
		_tackle_touch_active = false
		tackle_button_released.emit()
	if _shoot_touch_active:
		_shoot_touch_active = false
		shoot_charge_released.emit()


func _on_aerial_button_down() -> void:
	aerial_action_pressed.emit()


func _on_pass_button_down() -> void:
	pass_or_switch_pressed.emit()


func _on_skill_button_down() -> void:
	skill_button_pressed.emit()


func _on_through_button_down() -> void:
	through_pass_pressed.emit()


func set_hud_visible(enabled: bool) -> void:
	visible = enabled
	if _root_control != null:
		_root_control.visible = enabled
	if not enabled and _joystick_active_actions:
		_release_joystick_actions()


func set_match_mode_layout(is_match_3v3: bool) -> void:
	if _pass_button != null:
		_pass_button.visible = _legacy_touch_widgets_visible and is_match_3v3
	if _through_button != null and not is_match_3v3:
		_through_button.visible = false
	if _reset_button != null:
		_reset_button.visible = not is_match_3v3
	if _goal_banner != null:
		_goal_banner.offset_top = 70.0 if is_match_3v3 else 24.0
		_goal_banner.offset_bottom = 182.0 if is_match_3v3 else 136.0
	if _aerial_prompt_badge != null:
		_aerial_prompt_badge.offset_top = 74.0 if is_match_3v3 else 52.0
		_aerial_prompt_badge.offset_bottom = 150.0 if is_match_3v3 else 128.0


func update_pass_button_label(label_text: String) -> void:
	if _pass_button != null:
		_pass_button.text = label_text


func _input(event: InputEvent) -> void:
	if not visible or not _legacy_touch_widgets_visible:
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var half_x: float = viewport_size.x * 0.5

	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		_handle_screen_touch(touch, half_x, viewport_size)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		_handle_screen_drag(drag)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _is_point_in_control(_joystick_base, mb.position):
					_mouse_joystick_active = true
					_joystick_origin = _joystick_base.global_position + _joystick_base.size * 0.5
					_update_joystick_from_pos(mb.position)
					get_viewport().set_input_as_handled()
			elif _mouse_joystick_active:
				_mouse_joystick_active = false
				_end_joystick()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _mouse_joystick_active:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_update_joystick_from_pos(mm.position)
		get_viewport().set_input_as_handled()


func _is_point_on_interactive_hud(point: Vector2) -> bool:
	return (
		_is_point_in_control(_reset_button, point)
		or _is_point_in_control(_sprint_button, point)
		or _is_point_in_control(_shoot_button, point)
		or _is_point_in_control(_aerial_button, point)
		or _is_point_in_control(_pass_button, point)
		or _is_point_in_control(_skill_button, point)
		or _is_point_in_control(_through_button, point)
		or _is_point_in_control(_height_slider, point)
		or _is_point_in_control(_spin_selector, point)
	)


func _handle_screen_touch(touch: InputEventScreenTouch, half_x: float, viewport_size: Vector2) -> void:
	if touch.pressed:
		if _is_point_on_interactive_hud(touch.position):
			return

		# Left lower-to-mid zone activates floating joystick
		if touch.position.x < half_x and touch.position.y > viewport_size.y * 0.22 and _joystick_finger_id == -1:
			_joystick_finger_id = touch.index
			_joystick_origin = Vector2(
				clampf(touch.position.x, joystick_radius + 18.0, half_x - joystick_radius),
				clampf(touch.position.y, viewport_size.y * 0.35, viewport_size.y - joystick_radius - 18.0)
			)
			if _joystick_base != null:
				_joystick_base.position = _joystick_origin - _joystick_base.size * 0.5
				_joystick_base.modulate.a = 0.95
			_update_joystick_from_pos(touch.position)
		# Right half activates touch camera orbit
		elif touch.position.x >= half_x and _camera_finger_id == -1:
			_camera_finger_id = touch.index
			_camera_last_pos = touch.position
	else:
		if touch.index == _joystick_finger_id:
			_joystick_finger_id = -1
			_end_joystick()
		elif touch.index == _camera_finger_id:
			_camera_finger_id = -1


func _handle_screen_drag(drag: InputEventScreenDrag) -> void:
	if drag.index == _joystick_finger_id:
		_update_joystick_from_pos(drag.position)
	elif drag.index == _camera_finger_id:
		var delta_px: Vector2 = drag.position - _camera_last_pos
		_camera_last_pos = drag.position
		camera_drag_delta.emit(delta_px)


func _update_joystick_from_pos(screen_pos: Vector2) -> void:
	var offset: Vector2 = screen_pos - _joystick_origin
	var dist: float = offset.length()
	if dist > joystick_radius:
		offset = offset.normalized() * joystick_radius

	var normalized_vec: Vector2 = offset / maxf(joystick_radius, 1.0)
	if normalized_vec.length() < joystick_deadzone:
		_joystick_vector = Vector2.ZERO
	else:
		_joystick_vector = normalized_vec

	if _joystick_knob != null and _joystick_base != null:
		var base_center: Vector2 = _joystick_base.size * 0.5
		_joystick_knob.position = base_center + offset - _joystick_knob.size * 0.5

	_sync_joystick_to_input_map()


func _end_joystick() -> void:
	_joystick_vector = Vector2.ZERO
	_release_joystick_actions()
	_reset_joystick_visual()


func _reset_joystick_visual() -> void:
	if _joystick_base != null:
		var vp_size: Vector2 = get_viewport().get_visible_rect().size
		_joystick_default_center = Vector2(130.0, maxf(130.0, vp_size.y - 130.0))
		_joystick_base.position = _joystick_default_center - _joystick_base.size * 0.5
		_joystick_base.modulate.a = 0.62
		if _joystick_knob != null:
			_joystick_knob.position = _joystick_base.size * 0.5 - _joystick_knob.size * 0.5


func _sync_joystick_to_input_map() -> void:
	_joystick_active_actions = true
	_set_action_strength("move_right", maxf(0.0, _joystick_vector.x))
	_set_action_strength("move_left", maxf(0.0, -_joystick_vector.x))
	_set_action_strength("move_back", maxf(0.0, _joystick_vector.y))
	_set_action_strength("move_forward", maxf(0.0, -_joystick_vector.y))


func _set_action_strength(action_name: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action_name, clampf(strength, 0.0, 1.0))
	else:
		Input.action_release(action_name)


func _release_joystick_actions() -> void:
	_joystick_active_actions = false
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	Input.action_release("move_back")


func _is_point_in_control(ctrl: Control, point: Vector2) -> bool:
	if ctrl == null or not ctrl.visible:
		return false
	return ctrl.get_global_rect().has_point(point)
