class_name TouchControls
extends CanvasLayer
## Hybrid mobile/desktop HUD with floating virtual joystick, multitouch sprint & camera drag, and speed/state HUD.

signal camera_drag_delta(delta_pixels: Vector2)
signal reset_ball_pressed()

@export_range(40.0, 140.0, 2.0) var joystick_radius: float = 68.0
@export_range(0.05, 0.35, 0.01) var joystick_deadzone: float = 0.12

@onready var _state_badge_label: Label = $RootControl/TopLeftPanel/Margin/HBox/StateBadge as Label
@onready var _speed_label: Label = $RootControl/TopLeftPanel/Margin/HBox/SpeedLabel as Label
@onready var _dribble_label: Label = $RootControl/TopLeftPanel/Margin/HBox/DribbleLabel as Label
@onready var _reset_button: Button = $RootControl/TopRightBar/ResetBallButton as Button
@onready var _sprint_button: Button = $RootControl/SprintButton as Button
@onready var _joystick_base: Control = $RootControl/JoystickBase as Control
@onready var _joystick_knob: Control = $RootControl/JoystickBase/JoystickKnob as Control

var _joystick_default_center: Vector2 = Vector2(130.0, 580.0)
var _joystick_finger_id: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _joystick_vector: Vector2 = Vector2.ZERO
var _joystick_active_actions: bool = false

var _camera_finger_id: int = -1
var _camera_last_pos: Vector2 = Vector2.ZERO

var _sprint_touch_active: bool = false
var _mouse_joystick_active: bool = false


func _ready() -> void:
	if _joystick_base != null:
		_joystick_default_center = _joystick_base.position + _joystick_base.size * 0.5

	if _reset_button != null:
		_reset_button.pressed.connect(_on_reset_pressed)

	if _sprint_button != null:
		_sprint_button.button_down.connect(_on_sprint_button_down)
		_sprint_button.button_up.connect(_on_sprint_button_up)

	_reset_joystick_visual()


func _exit_tree() -> void:
	if _joystick_active_actions:
		_release_joystick_actions()
	if _sprint_touch_active:
		Input.action_release("sprint")


func on_player_movement_state(state_name: String, speed_mps: float, is_sprinting: bool) -> void:
	if _state_badge_label != null:
		_state_badge_label.text = state_name
		if is_sprinting:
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


func _on_reset_pressed() -> void:
	reset_ball_pressed.emit()


func _on_sprint_button_down() -> void:
	_sprint_touch_active = true
	Input.action_press("sprint")


func _on_sprint_button_up() -> void:
	_sprint_touch_active = false
	Input.action_release("sprint")


func _input(event: InputEvent) -> void:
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
			elif _mouse_joystick_active:
				_mouse_joystick_active = false
				_end_joystick()
	elif event is InputEventMouseMotion and _mouse_joystick_active:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_update_joystick_from_pos(mm.position)


func _handle_screen_touch(touch: InputEventScreenTouch, half_x: float, viewport_size: Vector2) -> void:
	if touch.pressed:
		# Ignore touches on HUD action buttons (handled directly by Button controls)
		if _is_point_in_control(_reset_button, touch.position) or _is_point_in_control(_sprint_button, touch.position):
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
