class_name SpinSelectorControl
extends Control
## Interactive circular soccer-ball strike-point selector for 3D Magnus sidespin (X) and topspin/backspin (Y).

signal spin_changed(spin_vec: Vector2)

@export var spin_value: Vector2 = Vector2.ZERO

var _active_finger_id: int = -1
var _mouse_dragging: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


func set_spin_silent(new_spin: Vector2) -> void:
	var clamped: Vector2 = new_spin
	if clamped.length() > 1.0:
		clamped = clamped.normalized()
	if not clamped.is_equal_approx(spin_value):
		spin_value = clamped
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed and _active_finger_id == -1:
			_active_finger_id = touch.index
			_update_from_local_pos(touch.position)
			accept_event()
		elif not touch.pressed and touch.index == _active_finger_id:
			_active_finger_id = -1
			accept_event()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _active_finger_id:
			_update_from_local_pos(drag.position)
			accept_event()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.double_click:
				_set_and_emit(Vector2.ZERO)
				_mouse_dragging = false
				accept_event()
				return
			_mouse_dragging = mb.pressed
			if mb.pressed:
				_update_from_local_pos(mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_set_and_emit(Vector2.ZERO)
			accept_event()
	elif event is InputEventMouseMotion and _mouse_dragging:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_update_from_local_pos(mm.position)
		accept_event()


func _update_from_local_pos(local_pos: Vector2) -> void:
	var center: Vector2 = size * 0.5
	var radius: float = maxf(minf(size.x, size.y) * 0.42, 8.0)
	var offset: Vector2 = local_pos - center
	var norm: Vector2 = Vector2(offset.x / radius, -offset.y / radius)
	if norm.length() > 1.0:
		norm = norm.normalized()
	if norm.length() < 0.08:
		norm = Vector2.ZERO
	_set_and_emit(norm)


func _set_and_emit(next_spin: Vector2) -> void:
	if not next_spin.is_equal_approx(spin_value):
		spin_value = next_spin
		queue_redraw()
		spin_changed.emit(spin_value)


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var outer_r: float = minf(size.x, size.y) * 0.46
	var ball_r: float = outer_r * 0.92
	var spin_mag: float = spin_value.length()

	# Dark athletic backdrop ring
	draw_circle(center, outer_r + 3.0, Color(0.05, 0.09, 0.16, 0.82))
	var ring_col: Color = Color(0.35, 0.78, 1.0, 0.65).lerp(Color(1.0, 0.78, 0.16, 0.95), spin_mag)
	draw_arc(center, outer_r + 1.0, 0.0, TAU, 48, ring_col, 2.5, true)

	# Classic white soccer ball disc
	draw_circle(center, ball_r, Color(0.92, 0.94, 0.97, 0.94))
	draw_arc(center, ball_r, 0.0, TAU, 48, Color(0.16, 0.20, 0.28, 0.85), 2.0, true)

	# Stylized central pentagon + 5 radial panel seams
	var pent_r: float = ball_r * 0.34
	var pent_pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(5):
		var ang: float = -PI * 0.5 + float(i) * (TAU / 5.0)
		var pt: Vector2 = center + Vector2(cos(ang), sin(ang)) * pent_r
		pent_pts.append(pt)
		var outer_pt: Vector2 = center + Vector2(cos(ang), sin(ang)) * (ball_r * 0.96)
		draw_line(pt, outer_pt, Color(0.24, 0.28, 0.36, 0.42), 1.6, true)

	draw_colored_polygon(pent_pts, Color(0.12, 0.15, 0.22, 0.86))

	# Subtle crosshair guides
	draw_line(center + Vector2(-ball_r * 0.78, 0.0), center + Vector2(ball_r * 0.78, 0.0), Color(0.18, 0.24, 0.34, 0.25), 1.0)
	draw_line(center + Vector2(0.0, -ball_r * 0.78), center + Vector2(0.0, ball_r * 0.78), Color(0.18, 0.24, 0.34, 0.25), 1.0)

	# Active strike-point dot (screen Y is inverted relative to +Y topspin)
	var dot_pos: Vector2 = center + Vector2(spin_value.x, -spin_value.y) * (ball_r * 0.84)
	if spin_mag > 0.06:
		draw_line(center, dot_pos, Color(1.0, 0.38, 0.16, 0.72), 2.2, true)

	draw_circle(dot_pos, 11.5, Color(1.0, 0.30, 0.12, 0.32))
	draw_circle(dot_pos, 7.8, Color(1.0, 0.28, 0.14, 1.0))
	draw_circle(dot_pos, 3.6, Color(1.0, 0.94, 0.56, 1.0))
