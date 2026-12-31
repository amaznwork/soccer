class_name ShotPowerGauge
extends Control
## FC 27 broadcast curved shot power gauge: color-graded arc (green -> yellow -> red)
## with a highlighted sweet-spot band and center percentage readout.
## Pure _draw() based, zero assets, 100% statically typed, mouse-transparent.

const ARC_START_DEG: float = 200.0
const ARC_SWEEP_DEG: float = 140.0
const ARC_THICKNESS: float = 10.0
const ARC_SEGMENTS: int = 42
const SWEET_SPOT_LOW: float = 0.62
const SWEET_SPOT_HIGH: float = 0.86

const COLOR_TRACK: Color = Color(0.10, 0.14, 0.22, 0.85)
const COLOR_GREEN: Color = Color(0.20, 0.90, 0.45, 1.0)
const COLOR_YELLOW: Color = Color(1.0, 0.84, 0.15, 1.0)
const COLOR_RED: Color = Color(1.0, 0.25, 0.18, 1.0)
const COLOR_SWEET: Color = Color(0.34, 1.0, 0.60, 0.55)
const COLOR_TEXT: Color = Color(1.0, 0.98, 0.92, 1.0)

var power_ratio: float = 0.0
var is_charging: bool = false

var _sweet_pulse_clock: float = 0.0


func _init() -> void:
	custom_minimum_size = Vector2(128.0, 128.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_sweet_pulse_clock += delta
	# Fast fade-in while charging, smooth fade-out once released (parent hides us at 0.4s).
	var target_alpha: float = 1.0 if is_charging else 0.0
	modulate.a = lerpf(modulate.a, target_alpha, 1.0 - exp(-9.0 * delta))
	if visible:
		queue_redraw()


func set_power(ratio: float, charging: bool) -> void:
	power_ratio = clampf(ratio, 0.0, 1.0)
	is_charging = charging
	if visible:
		queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = maxf(minf(center.x, center.y) - 6.0, 12.0)

	# 1. Dark track arc (full sweep).
	draw_arc(
		center, radius,
		deg_to_rad(ARC_START_DEG), deg_to_rad(ARC_START_DEG + ARC_SWEEP_DEG),
		ARC_SEGMENTS, COLOR_TRACK, ARC_THICKNESS, true
	)

	# 2. Pulsing sweet-spot highlight band (0.62..0.86).
	var pulse: float = 0.35 + 0.20 * sin(_sweet_pulse_clock * 4.0)
	var sweet_col: Color = COLOR_SWEET
	sweet_col.a = pulse
	draw_arc(
		center, radius,
		_ratio_to_angle(SWEET_SPOT_LOW), _ratio_to_angle(SWEET_SPOT_HIGH),
		12, sweet_col, ARC_THICKNESS + 3.0, true
	)

	# 3. Color-graded filled portion, one segment at a time along the power gradient.
	if power_ratio > 0.01:
		for i: int in range(ARC_SEGMENTS):
			var seg_t0: float = float(i) / float(ARC_SEGMENTS)
			if seg_t0 >= power_ratio:
				break
			var seg_t1: float = float(i + 1) / float(ARC_SEGMENTS)
			var col: Color = _color_at(clampf((seg_t0 + seg_t1) * 0.5, 0.0, 1.0))
			draw_arc(
				center, radius,
				_ratio_to_angle(seg_t0), _ratio_to_angle(minf(seg_t1, power_ratio)),
				2, col, ARC_THICKNESS, true
			)

	# 4. Center percentage readout.
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var txt: String = "%d%%" % int(round(power_ratio * 100.0))
		var txt_size: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 18)
		draw_string(
			font,
			Vector2(center.x - txt_size.x * 0.5, center.y + txt_size.y * 0.30),
			txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, _color_at(power_ratio).lerp(COLOR_TEXT, 0.55)
		)


func _ratio_to_angle(t: float) -> float:
	return deg_to_rad(ARC_START_DEG + ARC_SWEEP_DEG * clampf(t, 0.0, 1.0))


func _color_at(t: float) -> Color:
	if t < 0.55:
		return COLOR_GREEN.lerp(COLOR_YELLOW, clampf(t / 0.55, 0.0, 1.0) * 0.9)
	return COLOR_YELLOW.lerp(COLOR_RED, clampf((t - 0.55) / 0.45, 0.0, 1.0))
