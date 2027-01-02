class_name TouchControlsHUD
extends CanvasLayer
## EA FC Mobile-grade contextual multitouch HUD:
## - Auto-activates on touchscreen devices (DisplayServer.is_touchscreen_available() or first InputEventScreenTouch),
##   respects manual AUTO / ON / OFF setting, and supports touch_preview for QA validation.
## - Left zone: translucent floating virtual joystick with soft deadzone & thumb-following ring.
## - Right zone: contextual Attack (PASE, FILTRADO, TIRO w/ radial charge ring, SPRINT/REGATE),
##   Defense (CAMBIAR/PRESIONAR, BARRIDA, SPRINT), and Set-Piece (EFECTO/ALTURA, EJECUTAR w/ charge ring).
## - Auto-hides cleanly during Broadcast Intro, FC REPLAY, Main Menu, Pause, and Match Summary.

signal camera_drag_delta(delta_pixels: Vector2)
signal pass_pressed()
signal through_pass_pressed()
signal shoot_pressed()
signal shoot_released()
signal skill_move_pressed()
signal tackle_pressed()
signal tackle_released()
signal set_piece_adjust_pressed()
signal set_piece_charge_pressed()
signal set_piece_charge_released()

const JOYSTICK_RADIUS: float = 64.0
const JOYSTICK_DEADZONE: float = 0.14
const SPRINT_TAP_THRESHOLD_SEC: float = 0.19

var _root: Control = null
var _joystick_canvas: Control = null
var _right_cluster: Control = null

# Contextual button groups
var _btn_pass: Button = null
var _btn_through: Button = null
var _btn_shoot: Button = null
var _btn_sprint_skill: Button = null
var _btn_tackle: Button = null
var _btn_set_adjust: Button = null
var _btn_set_exec: Button = null
var _charge_ring: Control = null
var _context_badge_lbl: Label = null

# Activation & visibility state
var _setting_mode: String = "AUTO" # AUTO | ON | OFF
var _touch_detected: bool = false
var _touch_preview: bool = false
var _gameplay_allowed: bool = false
var _context_mode: String = "ATTACK" # ATTACK | DEFENSE | SET_PIECE

# Floating joystick state
var _joy_finger_id: int = -1
var _joy_default_center: Vector2 = Vector2(142.0, 566.0)
var _joy_origin: Vector2 = Vector2(142.0, 566.0)
var _joy_offset: Vector2 = Vector2.ZERO
var _joy_vec: Vector2 = Vector2.ZERO
var _joy_actions_active: bool = false
var _cam_finger_id: int = -1
var _cam_last_pos: Vector2 = Vector2.ZERO

# Radial charge & sprint/skill hybrid tap state
var _charge_ratio: float = 0.0
var _is_charging: bool = false
var _sprint_btn_down: bool = false
var _sprint_hold_elapsed: float = 0.0
var _sprint_action_pressed: bool = false
var _last_sprint_tap_msec: int = 0

# Skill move feedback state (cooldown dimming + 0.3s success accent flash)
var _skill_feedback_can_use: bool = true
var _skill_flash_tween: Tween = null


func _ready() -> void:
	layer = 16
	add_to_group("touch_controls_hud")
	_touch_detected = (
		DisplayServer.is_touchscreen_available()
		or OS.has_feature("mobile")
		or OS.has_feature("android")
		or OS.has_feature("ios")
	)
	_build_ui()
	_refresh_visibility()
	_apply_context_layout()


func _exit_tree() -> void:
	if _joy_actions_active:
		_release_joystick_actions()
	if _sprint_action_pressed:
		Input.action_release("sprint")


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MobileTouchRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# 1. Left Zone: Sleek translucent virtual joystick drawn cleanly via _draw()
	_joystick_canvas = Control.new()
	_joystick_canvas.name = "VirtualJoystickCanvas"
	_joystick_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joystick_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_canvas.draw.connect(_on_draw_joystick)
	_root.add_child(_joystick_canvas)

	# 2. Right Zone: Contextual EA FC Mobile button cluster (bottom-right)
	_right_cluster = Control.new()
	_right_cluster.name = "RightContextualCluster"
	_right_cluster.anchor_left = 1.0
	_right_cluster.anchor_right = 1.0
	_right_cluster.anchor_top = 1.0
	_right_cluster.anchor_bottom = 1.0
	_right_cluster.offset_left = -340.0
	_right_cluster.offset_right = -16.0
	_right_cluster.offset_top = -270.0
	_right_cluster.offset_bottom = -16.0
	_right_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_right_cluster)

	_context_badge_lbl = Label.new()
	_context_badge_lbl.name = "ContextTag"
	_context_badge_lbl.text = "ATAQUE"
	_context_badge_lbl.position = Vector2(180.0, 2.0)
	_context_badge_lbl.size = Vector2(130.0, 20.0)
	_context_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_context_badge_lbl.add_theme_font_size_override("font_size", 11)
	_context_badge_lbl.add_theme_color_override("font_color", Color(0.56, 0.90, 1.0, 0.78))
	_right_cluster.add_child(_context_badge_lbl)

	# Radial circular power progress indicator drawn around the primary TIRO / EJECUTAR button!
	_charge_ring = Control.new()
	_charge_ring.name = "ShootChargeRing"
	_charge_ring.position = Vector2(184.0, 114.0)
	_charge_ring.size = Vector2(126.0, 126.0)
	_charge_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_charge_ring.draw.connect(_on_draw_charge_ring)
	_right_cluster.add_child(_charge_ring)

	# Primary Shoot button (bottom-right hero circle)
	_btn_shoot = _make_circle_btn("TIRO", Vector2(196.0, 126.0), 102.0, Color(0.86, 0.24, 0.12, 0.76), Color(1.0, 0.84, 0.28, 0.94), 16)
	_btn_shoot.name = "MobileShootBtn"
	_btn_shoot.button_down.connect(_on_shoot_down)
	_btn_shoot.button_up.connect(_on_shoot_up)
	_right_cluster.add_child(_btn_shoot)

	# Pass / Switch button (left of Shoot)
	_btn_pass = _make_circle_btn("PASE", Vector2(96.0, 152.0), 82.0, Color(0.10, 0.44, 0.88, 0.74), Color(0.45, 0.86, 1.0, 0.92), 13)
	_btn_pass.name = "MobilePassBtn"
	_btn_pass.button_down.connect(func() -> void: pass_pressed.emit())
	_right_cluster.add_child(_btn_pass)

	# Through-ball button (upper-left arc)
	_btn_through = _make_circle_btn("FILTRADO", Vector2(114.0, 58.0), 78.0, Color(0.08, 0.56, 0.48, 0.74), Color(0.36, 0.98, 0.82, 0.92), 11)
	_btn_through.name = "MobileThroughBtn"
	_btn_through.button_down.connect(func() -> void: through_pass_pressed.emit())
	_right_cluster.add_child(_btn_through)

	# Sprint / Skill Move hybrid button (upper-right arc)
	_btn_sprint_skill = _make_circle_btn("SPRINT\nREGATE", Vector2(212.0, 32.0), 82.0, Color(0.12, 0.22, 0.42, 0.74), Color(0.98, 0.82, 0.22, 0.92), 11)
	_btn_sprint_skill.name = "MobileSprintSkillBtn"
	_btn_sprint_skill.button_down.connect(_on_sprint_skill_down)
	_btn_sprint_skill.button_up.connect(_on_sprint_skill_up)
	_right_cluster.add_child(_btn_sprint_skill)

	# Defense Tackle button (occupies hero circle in Defense context)
	_btn_tackle = _make_circle_btn("BARRIDA", Vector2(196.0, 126.0), 102.0, Color(0.76, 0.14, 0.24, 0.78), Color(1.0, 0.50, 0.52, 0.95), 15)
	_btn_tackle.name = "MobileTackleBtn"
	_btn_tackle.button_down.connect(func() -> void: tackle_pressed.emit())
	_btn_tackle.button_up.connect(func() -> void: tackle_released.emit())
	_right_cluster.add_child(_btn_tackle)

	# Set Piece dedicated buttons (EFECTO / ALTURA + EJECUTAR)
	_btn_set_adjust = _make_circle_btn("EFECTO\nALTURA", Vector2(96.0, 142.0), 88.0, Color(0.12, 0.34, 0.64, 0.78), Color(0.42, 0.88, 1.0, 0.94), 12)
	_btn_set_adjust.name = "MobileSetAdjustBtn"
	_btn_set_adjust.button_down.connect(func() -> void: set_piece_adjust_pressed.emit())
	_right_cluster.add_child(_btn_set_adjust)

	_btn_set_exec = _make_circle_btn("EJECUTAR", Vector2(196.0, 126.0), 102.0, Color(0.84, 0.42, 0.06, 0.82), Color(1.0, 0.88, 0.26, 0.98), 14)
	_btn_set_exec.name = "MobileSetExecBtn"
	_btn_set_exec.button_down.connect(_on_set_exec_down)
	_btn_set_exec.button_up.connect(_on_set_exec_up)
	_right_cluster.add_child(_btn_set_exec)


func _make_circle_btn(txt: String, pos: Vector2, diameter: float, bg: Color, border: Color, font_sz: int) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.position = pos
	b.size = Vector2(diameter, diameter)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 0.98))
	var r: int = int(diameter * 0.5)
	b.add_theme_stylebox_override("normal", _make_circle_style(bg, border, r))
	b.add_theme_stylebox_override("hover", _make_circle_style(bg.lightened(0.12), Color(1.0, 0.96, 0.65, 1.0), r))
	b.add_theme_stylebox_override("pressed", _make_circle_style(border, Color(1.0, 1.0, 1.0, 1.0), r))
	return b


func _make_circle_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = border
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_right = radius
	sb.corner_radius_bottom_left = radius
	return sb


func _process(delta: float) -> void:
	if _sprint_btn_down:
		_sprint_hold_elapsed += delta
		if _sprint_hold_elapsed >= SPRINT_TAP_THRESHOLD_SEC and not _sprint_action_pressed:
			_sprint_action_pressed = true
			Input.action_press("sprint")

	if _joystick_canvas != null and _joystick_canvas.visible:
		var vp: Vector2 = get_viewport().get_visible_rect().size
		if vp.x > 100.0 and vp.y > 100.0:
			_joy_default_center = Vector2(126.0, vp.y - 126.0)
			if _joy_finger_id == -1:
				_joy_origin = _joy_default_center
		_joystick_canvas.queue_redraw()
	if _charge_ring != null and _charge_ring.visible:
		_charge_ring.queue_redraw()


func _on_draw_joystick() -> void:
	if _joystick_canvas == null:
		return
	var center: Vector2 = _joy_origin
	var active_a: float = 0.88 if _joy_finger_id != -1 else 0.48
	# Translucent outer ring + subtle inner deadzone circle + thumb puck
	_joystick_canvas.draw_circle(center, JOYSTICK_RADIUS, Color(0.03, 0.06, 0.14, 0.24 * active_a))
	_joystick_canvas.draw_arc(center, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(0.54, 0.88, 1.0, 0.68 * active_a), 2.5, true)
	_joystick_canvas.draw_arc(center, JOYSTICK_RADIUS * JOYSTICK_DEADZONE * 1.4, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.24 * active_a), 1.5, true)
	var puck_pos: Vector2 = center + _joy_offset
	_joystick_canvas.draw_circle(puck_pos, 24.0, Color(0.28, 0.82, 1.0, 0.56 * active_a))
	_joystick_canvas.draw_arc(puck_pos, 24.0, 0.0, TAU, 32, Color(0.95, 0.99, 1.0, 0.88 * active_a), 2.2, true)


func _on_draw_charge_ring() -> void:
	if _charge_ring == null or not _is_charging or _charge_ratio <= 0.01:
		return
	var c: Vector2 = _charge_ring.size * 0.5
	var rad: float = 57.0
	var sweep: float = TAU * clampf(_charge_ratio, 0.0, 1.0)
	var ring_col: Color = Color(0.26, 0.98, 0.56, 0.96)
	if _charge_ratio > 0.85:
		ring_col = Color(1.0, 0.28, 0.16, 0.98)
	elif _charge_ratio > 0.55:
		ring_col = Color(1.0, 0.84, 0.18, 0.96)
	_charge_ring.draw_arc(c, rad, -PI * 0.5, -PI * 0.5 + sweep, 40, ring_col, 6.0, true)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if not _touch_detected:
			_touch_detected = true
			_refresh_visibility()
		if not is_touch_hud_active():
			return
		var st: InputEventScreenTouch = event as InputEventScreenTouch
		_handle_touch_event(st)
	elif event is InputEventScreenDrag:
		if not is_touch_hud_active():
			return
		var sd: InputEventScreenDrag = event as InputEventScreenDrag
		if sd.index == _joy_finger_id:
			_update_joystick(sd.position)
		elif sd.index == _cam_finger_id:
			var d: Vector2 = sd.position - _cam_last_pos
			_cam_last_pos = sd.position
			camera_drag_delta.emit(d)


func _handle_touch_event(st: InputEventScreenTouch) -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if st.pressed:
		if _is_point_on_buttons(st.position):
			return
		if st.position.x < vp.x * 0.46 and st.position.y > vp.y * 0.24 and _joy_finger_id == -1:
			_joy_finger_id = st.index
			_joy_origin = Vector2(
				clampf(st.position.x, JOYSTICK_RADIUS + 20.0, vp.x * 0.42),
				clampf(st.position.y, vp.y * 0.34, vp.y - JOYSTICK_RADIUS - 20.0)
			)
			_update_joystick(st.position)
		elif st.position.x >= vp.x * 0.46 and _cam_finger_id == -1:
			_cam_finger_id = st.index
			_cam_last_pos = st.position
	else:
		if st.index == _joy_finger_id:
			_joy_finger_id = -1
			_joy_offset = Vector2.ZERO
			_joy_vec = Vector2.ZERO
			_release_joystick_actions()
		elif st.index == _cam_finger_id:
			_cam_finger_id = -1


func _is_point_on_buttons(pt: Vector2) -> bool:
	var btns: Array[Button] = [_btn_pass, _btn_through, _btn_shoot, _btn_sprint_skill, _btn_tackle, _btn_set_adjust, _btn_set_exec]
	for b: Button in btns:
		if b != null and b.visible and b.get_global_rect().has_point(pt):
			return true
	return false


func _update_joystick(screen_pos: Vector2) -> void:
	var off: Vector2 = screen_pos - _joy_origin
	if off.length() > JOYSTICK_RADIUS:
		off = off.normalized() * JOYSTICK_RADIUS
	_joy_offset = off
	var norm: Vector2 = off / maxf(JOYSTICK_RADIUS, 1.0)
	if norm.length() < JOYSTICK_DEADZONE:
		_joy_vec = Vector2.ZERO
	else:
		var scaled_mag: float = clampf((norm.length() - JOYSTICK_DEADZONE) / maxf(1.0 - JOYSTICK_DEADZONE, 0.01), 0.0, 1.0)
		_joy_vec = norm.normalized() * scaled_mag
	_joy_actions_active = true
	_set_action("move_right", maxf(0.0, _joy_vec.x))
	_set_action("move_left", maxf(0.0, -_joy_vec.x))
	_set_action("move_back", maxf(0.0, _joy_vec.y))
	_set_action("move_forward", maxf(0.0, -_joy_vec.y))


func _set_action(action_name: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action_name, clampf(strength, 0.0, 1.0))
	else:
		Input.action_release(action_name)


func _release_joystick_actions() -> void:
	_joy_actions_active = false
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	Input.action_release("move_back")


func _on_shoot_down() -> void:
	_is_charging = true
	_charge_ratio = 0.10
	shoot_pressed.emit()


func _on_shoot_up() -> void:
	_is_charging = false
	_charge_ratio = 0.0
	shoot_released.emit()


func _on_set_exec_down() -> void:
	_is_charging = true
	_charge_ratio = 0.14
	set_piece_charge_pressed.emit()


func _on_set_exec_up() -> void:
	_is_charging = false
	_charge_ratio = 0.0
	set_piece_charge_released.emit()


func _on_sprint_skill_down() -> void:
	_sprint_btn_down = true
	_sprint_hold_elapsed = 0.0
	if _context_mode == "DEFENSE":
		_sprint_action_pressed = true
		Input.action_press("sprint")


func _on_sprint_skill_up() -> void:
	var was_short_tap: bool = (_sprint_btn_down and _sprint_hold_elapsed < SPRINT_TAP_THRESHOLD_SEC)
	_sprint_btn_down = false
	_sprint_hold_elapsed = 0.0
	if _sprint_action_pressed:
		_sprint_action_pressed = false
		Input.action_release("sprint")
	if was_short_tap and _context_mode == "ATTACK":
		var now_ms: int = Time.get_ticks_msec()
		_last_sprint_tap_msec = now_ms
		skill_move_pressed.emit()


# ==============================================================================
# PUBLIC API FOR MAINCONTROLLER, SETTINGS & QA
# ==============================================================================

func set_touch_setting_mode(mode_name: String) -> void:
	var m: String = mode_name.to_upper()
	if m == "ON" or m == "OFF" or m == "AUTO":
		_setting_mode = m
	_refresh_visibility()


func get_touch_setting_mode() -> String:
	return _setting_mode


func set_touch_preview(enabled: bool) -> void:
	_touch_preview = enabled
	_refresh_visibility()


func is_touch_preview_active() -> bool:
	return _touch_preview


func set_gameplay_visible(allowed: bool) -> void:
	_gameplay_allowed = allowed
	if not allowed:
		_is_charging = false
		_charge_ratio = 0.0
		if _joy_actions_active:
			_release_joystick_actions()
		if _sprint_action_pressed:
			_sprint_action_pressed = false
			Input.action_release("sprint")
	_refresh_visibility()


func is_touch_hud_active() -> bool:
	if not _gameplay_allowed:
		return false
	if _touch_preview:
		return true
	if _setting_mode == "ON":
		return true
	if _setting_mode == "OFF":
		return false
	return _touch_detected


func _refresh_visibility() -> void:
	var show_now: bool = is_touch_hud_active()
	visible = show_now
	if _root != null:
		_root.visible = show_now


func set_context(context_name: String) -> void:
	var norm: String = context_name.to_upper()
	if norm != "ATTACK" and norm != "DEFENSE" and norm != "SET_PIECE":
		norm = "ATTACK"
	if _context_mode != norm:
		_context_mode = norm
		_apply_context_layout()


func get_context() -> String:
	return _context_mode


func update_charge_progress(power_ratio: float, charging: bool) -> void:
	_is_charging = charging
	_charge_ratio = clampf(power_ratio, 0.0, 1.0) if charging else 0.0


## Phase 6 (Sprint 17): skill-move availability feedback — dim SPRINT/REGATE while the
## skill cooldown runs or stamina is exhausted; flash a bright accent on success.
func update_skill_feedback(can_use: bool, _cooldown_ratio: float = 1.0) -> void:
	_skill_feedback_can_use = can_use
	_apply_skill_button_feedback()


func flash_skill_move_success() -> void:
	if _btn_sprint_skill == null:
		return
	_btn_sprint_skill.modulate = Color(1.35, 1.18, 0.45, 1.0)
	if _skill_flash_tween != null and _skill_flash_tween.is_valid():
		_skill_flash_tween.kill()
	_skill_flash_tween = create_tween()
	_skill_flash_tween.tween_property(
		_btn_sprint_skill,
		"modulate",
		Color(1.0, 1.0, 1.0, 0.45 if not _skill_feedback_can_use else 1.0),
		0.3
	)


func _apply_skill_button_feedback() -> void:
	if _btn_sprint_skill == null:
		return
	if _context_mode != "ATTACK":
		_btn_sprint_skill.modulate = Color(1.0, 1.0, 1.0, 1.0)
		return
	_btn_sprint_skill.modulate = Color(1.0, 1.0, 1.0, 0.45 if not _skill_feedback_can_use else 1.0)


func _apply_context_layout() -> void:
	var is_atk: bool = (_context_mode == "ATTACK")
	var is_def: bool = (_context_mode == "DEFENSE")
	var is_sp: bool = (_context_mode == "SET_PIECE")

	if _btn_pass != null:
		_btn_pass.visible = is_atk or is_def
		_btn_pass.text = "PASE" if is_atk else "CAMBIAR\nPRESIONAR"
	if _btn_through != null:
		_btn_through.visible = is_atk
	if _btn_shoot != null:
		_btn_shoot.visible = is_atk
	if _btn_sprint_skill != null:
		_btn_sprint_skill.visible = is_atk or is_def
		_btn_sprint_skill.text = "SPRINT\nREGATE" if is_atk else "SPRINT"
	if _btn_tackle != null:
		_btn_tackle.visible = is_def
	if _btn_set_adjust != null:
		_btn_set_adjust.visible = is_sp
	if _btn_set_exec != null:
		_btn_set_exec.visible = is_sp
	if _context_badge_lbl != null:
		if is_sp:
			_context_badge_lbl.text = "BALÓN PARADO"
		elif is_def:
			_context_badge_lbl.text = "DEFENSA"
		else:
			_context_badge_lbl.text = "ATAQUE"
	_apply_skill_button_feedback()
