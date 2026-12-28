class_name HeightSliderControl
extends Control
## Stylized vertical touch/mouse Height elevation slider (0.0 bottom to 1.0 top).

signal height_changed(value: float)

@export_range(0.0, 1.0, 0.01) var value: float = 0.35

var _active_finger_id: int = -1
var _mouse_dragging: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


func set_value_silent(new_value: float) -> void:
	var clamped: float = clampf(new_value, 0.0, 1.0)
	if not is_equal_approx(clamped, value):
		value = clamped
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed and _active_finger_id == -1:
			_active_finger_id = touch.index
			_update_from_local_y(touch.position.y)
			accept_event()
		elif not touch.pressed and touch.index == _active_finger_id:
			_active_finger_id = -1
			accept_event()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _active_finger_id:
			_update_from_local_y(drag.position.y)
			accept_event()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse_dragging = mb.pressed
			if mb.pressed:
				_update_from_local_y(mb.position.y)
			accept_event()
	elif event is InputEventMouseMotion and _mouse_dragging:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_update_from_local_y(mm.position.y)
		accept_event()


func _update_from_local_y(local_y: float) -> void:
	var pad: float = 16.0
	var usable_h: float = maxf(size.y - pad * 2.0, 1.0)
	var ratio: float = 1.0 - clampf((local_y - pad) / usable_h, 0.0, 1.0)
	if not is_equal_approx(ratio, value):
		value = ratio
		queue_redraw()
		height_changed.emit(value)


func _draw() -> void:
	var cx: float = size.x * 0.5
	var pad: float = 16.0
	var top_y: float = pad
	var bot_y: float = maxf(size.y - pad, top_y + 10.0)
	var track_h: float = bot_y - top_y
	var track_w: float = 16.0
	var half_w: float = track_w * 0.5

	# Outer capsule track background
	var bg_rect: Rect2 = Rect2(cx - half_w - 4.0, top_y - 4.0, track_w + 8.0, track_h + 8.0)
	draw_rect(bg_rect, Color(0.05, 0.09, 0.16, 0.80), true)
	draw_rect(bg_rect, Color(0.32, 0.72, 0.98, 0.50), false, 2.0)

	# Inner empty groove
	var track_rect: Rect2 = Rect2(cx - half_w, top_y, track_w, track_h)
	draw_rect(track_rect, Color(0.10, 0.15, 0.24, 0.90), true)

	# Active fill from bottom up to current height
	var fill_y: float = lerpf(bot_y, top_y, clampf(value, 0.0, 1.0))
	var fill_h: float = maxf(bot_y - fill_y, 0.0)
	var low_col: Color = Color(0.24, 0.82, 1.0, 0.95)
	var high_col: Color = Color(1.0, 0.78, 0.14, 0.98)
	var fill_col: Color = low_col.lerp(high_col, clampf(value, 0.0, 1.0))
	if fill_h > 1.0:
		draw_rect(Rect2(cx - half_w + 2.0, fill_y, track_w - 4.0, fill_h), fill_col, true)

	# Subtle tick marks at 25%, 50%, 75%
	for step_i: int in range(1, 4):
		var ty: float = lerpf(bot_y, top_y, float(step_i) * 0.25)
		draw_line(Vector2(cx - half_w - 7.0, ty), Vector2(cx - half_w - 2.0, ty), Color(0.75, 0.84, 0.94, 0.55), 1.5)
		draw_line(Vector2(cx + half_w + 2.0, ty), Vector2(cx + half_w + 7.0, ty), Color(0.75, 0.84, 0.94, 0.55), 1.5)

	# Glowing draggable thumb circle
	var thumb_center: Vector2 = Vector2(cx, fill_y)
	draw_circle(thumb_center, 14.0, Color(fill_col.r, fill_col.g, fill_col.b, 0.30))
	draw_circle(thumb_center, 10.5, Color(0.98, 0.99, 1.0, 1.0))
	draw_circle(thumb_center, 6.5, fill_col)
