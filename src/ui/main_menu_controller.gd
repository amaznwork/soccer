class_name MainMenuController
extends CanvasLayer
## Broadcast 3D Live-Stadium Main Menu, Settings Drawer (Clima, Cámara, Gráficos, Controles Táctiles, Volumen),
## and Always-Active Pause Menu (ESC / compact '||' button) freezing simulation cleanly via get_tree().paused.

signal play_quick_match_pressed()
signal play_penalty_shootout_pressed()
signal play_free_kick_practice_pressed()
signal weather_setting_changed(weather_id: String)
signal camera_setting_changed(camera_mode: String)
signal graphics_setting_changed(preset_mode: String)
signal touch_setting_changed(touch_mode: String)
signal master_volume_changed(volume_linear: float)
signal pause_resume_pressed()
signal pause_toggle_camera_pressed()
signal pause_restart_pressed()
signal pause_main_menu_pressed()
signal pause_state_changed(is_paused: bool)

var _root: Control = null
var _menu_container: Control = null
var _settings_panel: PanelContainer = null
var _pause_button: Button = null
var _pause_overlay: ColorRect = null
var _pause_cam_btn: Button = null

# Settings controls
var _weather_btn: Button = null
var _camera_btn: Button = null
var _graphics_btn: Button = null
var _touch_btn: Button = null
var _volume_slider: HSlider = null
var _volume_val_lbl: Label = null

# Current settings state
var _weather_mode: String = "CLEAR_NIGHT" # CLEAR_NIGHT | RAIN_NIGHT
var _camera_mode: String = "PRO_CAM" # PRO_CAM | TV_BROADCAST
var _graphics_mode: String = "AUTO" # AUTO | MOBILE | HIGH
var _touch_mode: String = "AUTO" # AUTO | ON | OFF
var _master_volume: float = 0.85

var _menu_visible: bool = false
var _pause_allowed: bool = false
var _is_paused: bool = false


func _ready() -> void:
	layer = 22
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("main_menu_controller")
	_build_ui()
	set_menu_visible(false)
	set_pause_button_allowed(false)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MainMenuRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_broadcast_main_menu()
	_build_pause_button()
	_build_pause_overlay()


func _build_broadcast_main_menu() -> void:
	_menu_container = Control.new()
	_menu_container.name = "BroadcastMainMenu"
	_menu_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_menu_container)

	# Subtle left broadcast gradient backdrop (preserves 100% live 3D night stadium & #10 orbit!)
	var grad: Gradient = Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.015, 0.030, 0.075, 0.82),
		Color(0.015, 0.030, 0.075, 0.42),
		Color(0.015, 0.030, 0.075, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.44, 0.72])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 512
	gtex.height = 64
	gtex.fill_from = Vector2(0.0, 0.5)
	gtex.fill_to = Vector2(1.0, 0.5)

	var left_veil: TextureRect = TextureRect.new()
	left_veil.name = "BroadcastLeftVeil"
	left_veil.texture = gtex
	left_veil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_veil.stretch_mode = TextureRect.STRETCH_SCALE
	left_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_container.add_child(left_veil)

	# Left Broadcast Navigation Rail (floating sports typography, crisp accent borders, zero gray card)
	var rail: VBoxContainer = VBoxContainer.new()
	rail.name = "BroadcastMenuRail"
	rail.anchor_left = 0.0
	rail.anchor_right = 0.0
	rail.anchor_top = 0.5
	rail.anchor_bottom = 0.5
	rail.offset_left = 54.0
	rail.offset_right = 438.0
	rail.offset_top = -236.0
	rail.offset_bottom = 248.0
	rail.add_theme_constant_override("separation", 12)
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_container.add_child(rail)

	# Broadcast League Tag
	var tag_row: HBoxContainer = HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 10)
	tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(tag_row)

	var accent_bar: ColorRect = ColorRect.new()
	accent_bar.custom_minimum_size = Vector2(6.0, 22.0)
	accent_bar.color = Color(0.22, 0.88, 1.0, 1.0)
	accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_row.add_child(accent_bar)

	var tag_lbl: Label = Label.new()
	tag_lbl.text = "FC PRO  //  NIGHT STADIUM EDITION"
	tag_lbl.add_theme_font_size_override("font_size", 13)
	tag_lbl.add_theme_color_override("font_color", Color(0.56, 0.90, 1.0, 0.96))
	tag_row.add_child(tag_lbl)

	# Bold Hero Sports Title
	var title_lbl: Label = Label.new()
	title_lbl.text = "SOCCER 3D"
	title_lbl.add_theme_font_size_override("font_size", 52)
	title_lbl.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))
	title_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.10, 0.90))
	title_lbl.add_theme_constant_override("outline_size", 6)
	rail.add_child(title_lbl)

	var sub_lbl: Label = Label.new()
	sub_lbl.text = "MAGNUS 3D  •  ÁRBITRO & BALÓN PARADO  •  60 HZ"
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.28, 0.94))
	rail.add_child(sub_lbl)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 10.0)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(spacer)

	# 4 High-Contrast Broadcast Navigation Buttons
	var btn_3v3: Button = _make_broadcast_button(
		"PARTIDO RÁPIDO 3v3",
		Color(0.08, 0.36, 0.86, 0.94),
		Color(0.14, 0.50, 0.98, 0.98),
		Color(1.0, 0.86, 0.24, 1.0),
		56.0,
		19
	)
	btn_3v3.name = "QuickMatchButton"
	btn_3v3.pressed.connect(func() -> void: play_quick_match_pressed.emit())
	rail.add_child(btn_3v3)

	var btn_pen: Button = _make_broadcast_button(
		"TANDA DE PENALES",
		Color(0.62, 0.32, 0.05, 0.92),
		Color(0.80, 0.44, 0.08, 0.98),
		Color(1.0, 0.82, 0.20, 0.98),
		52.0,
		18
	)
	btn_pen.name = "PenaltyShootoutButton"
	btn_pen.pressed.connect(func() -> void: play_penalty_shootout_pressed.emit())
	rail.add_child(btn_pen)

	var btn_fk: Button = _make_broadcast_button(
		"TIROS LIBRES / PRÁCTICA",
		Color(0.05, 0.30, 0.34, 0.90),
		Color(0.08, 0.44, 0.48, 0.96),
		Color(0.28, 0.94, 0.88, 0.95),
		50.0,
		17
	)
	btn_fk.name = "FreeKickPracticeButton"
	btn_fk.pressed.connect(func() -> void: play_free_kick_practice_pressed.emit())
	rail.add_child(btn_fk)

	var btn_set: Button = _make_broadcast_button(
		"AJUSTES",
		Color(0.05, 0.09, 0.18, 0.90),
		Color(0.10, 0.16, 0.30, 0.96),
		Color(0.42, 0.78, 1.0, 0.90),
		46.0,
		16
	)
	btn_set.name = "SettingsButton"
	btn_set.pressed.connect(_toggle_settings_drawer)
	rail.add_child(btn_set)

	var hint_lbl: Label = Label.new()
	hint_lbl.text = "WASD Mover • Shift Sprint • Espacio/Clic Disparo • Q Pase • T Filtrado • ESC Pausa"
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.96, 0.80))
	rail.add_child(hint_lbl)

	# Sleek Broadcast Settings Drawer (appears cleanly next to rail when AJUSTES is clicked)
	_build_settings_drawer()


func _build_settings_drawer() -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.name = "SettingsDrawer"
	_settings_panel.anchor_left = 0.0
	_settings_panel.anchor_right = 0.0
	_settings_panel.anchor_top = 0.5
	_settings_panel.anchor_bottom = 0.5
	_settings_panel.offset_left = 460.0
	_settings_panel.offset_right = 840.0
	_settings_panel.offset_top = -182.0
	_settings_panel.offset_bottom = 198.0
	_settings_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.055, 0.125, 0.94), Color(0.32, 0.82, 1.0, 0.90), 14))
	_settings_panel.visible = false
	_menu_container.add_child(_settings_panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 20)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_settings_panel.add_child(m)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	m.add_child(vb)

	var hdr: Label = Label.new()
	hdr.text = "AJUSTES DE TRANSMISIÓN Y RENDIMIENTO"
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.88, 0.28, 1.0))
	vb.add_child(hdr)

	_weather_btn = _make_setting_cycle_button("CLIMA: NOCHE DE ESTADIO", _on_cycle_weather)
	vb.add_child(_weather_btn)

	_camera_btn = _make_setting_cycle_button("CÁMARA: PRO", _on_cycle_camera)
	vb.add_child(_camera_btn)

	_graphics_btn = _make_setting_cycle_button("GRÁFICOS: AUTO", _on_cycle_graphics)
	vb.add_child(_graphics_btn)

	_touch_btn = _make_setting_cycle_button("CONTROLES TÁCTILES: AUTO", _on_cycle_touch)
	vb.add_child(_touch_btn)

	# Master Volume Slider Row
	var vol_row: HBoxContainer = HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 10)
	vb.add_child(vol_row)

	var vol_lbl: Label = Label.new()
	vol_lbl.text = "VOLUMEN MAESTRO"
	vol_lbl.add_theme_font_size_override("font_size", 13)
	vol_lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0, 0.95))
	vol_row.add_child(vol_lbl)

	_volume_val_lbl = Label.new()
	_volume_val_lbl.text = "85%"
	_volume_val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_volume_val_lbl.add_theme_font_size_override("font_size", 13)
	_volume_val_lbl.add_theme_color_override("font_color", Color(0.32, 0.94, 0.72, 1.0))
	vol_row.add_child(_volume_val_lbl)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 1.0
	_volume_slider.step = 0.05
	_volume_slider.value = _master_volume
	_volume_slider.focus_mode = Control.FOCUS_NONE
	_volume_slider.value_changed.connect(_on_volume_slider_changed)
	vb.add_child(_volume_slider)

	var close_btn: Button = _make_broadcast_button(
		"CERRAR AJUSTES",
		Color(0.10, 0.16, 0.28, 0.92),
		Color(0.16, 0.26, 0.44, 0.98),
		Color(0.45, 0.80, 1.0, 0.85),
		38.0,
		13
	)
	close_btn.pressed.connect(func() -> void: _settings_panel.visible = false)
	vb.add_child(close_btn)


func _build_pause_button() -> void:
	_pause_button = Button.new()
	_pause_button.name = "PauseCornerButton"
	_pause_button.text = "||"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.anchor_left = 1.0
	_pause_button.anchor_right = 1.0
	_pause_button.anchor_top = 0.0
	_pause_button.anchor_bottom = 0.0
	_pause_button.offset_left = -60.0
	_pause_button.offset_right = -14.0
	_pause_button.offset_top = 14.0
	_pause_button.offset_bottom = 50.0
	_pause_button.add_theme_font_size_override("font_size", 16)
	_pause_button.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 1.0))
	_pause_button.add_theme_stylebox_override("normal", _make_panel_style(Color(0.035, 0.06, 0.13, 0.86), Color(0.32, 0.78, 1.0, 0.88), 9))
	_pause_button.add_theme_stylebox_override("hover", _make_panel_style(Color(0.09, 0.16, 0.30, 0.95), Color(1.0, 0.86, 0.24, 0.96), 9))
	_pause_button.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.16, 0.34, 0.60, 1.0), Color(1.0, 1.0, 1.0, 1.0), 9))
	_pause_button.pressed.connect(toggle_pause)
	_pause_button.visible = false
	_root.add_child(_pause_button)


func _build_pause_overlay() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.color = Color(0.015, 0.028, 0.072, 0.76)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_root.add_child(_pause_overlay)

	var card: PanelContainer = PanelContainer.new()
	card.name = "PauseCard"
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -210.0
	card.offset_right = 210.0
	card.offset_top = -176.0
	card.offset_bottom = 176.0
	card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.055, 0.125, 0.96), Color(1.0, 0.84, 0.24, 0.95), 16))
	_pause_overlay.add_child(card)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	card.add_child(m)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	m.add_child(vb)

	var title: Label = Label.new()
	title.text = "PAUSA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	vb.add_child(title)

	var resume_btn: Button = _make_broadcast_button(
		"REANUDAR",
		Color(0.08, 0.42, 0.88, 0.96),
		Color(0.14, 0.54, 0.98, 1.0),
		Color(1.0, 0.86, 0.24, 1.0),
		48.0,
		17
	)
	resume_btn.pressed.connect(func() -> void:
		set_paused(false)
		pause_resume_pressed.emit()
	)
	vb.add_child(resume_btn)

	_pause_cam_btn = _make_broadcast_button(
		"CAMBIAR CÁMARA: PRO",
		Color(0.06, 0.18, 0.34, 0.92),
		Color(0.12, 0.28, 0.50, 0.98),
		Color(0.32, 0.84, 1.0, 0.94),
		44.0,
		15
	)
	_pause_cam_btn.pressed.connect(func() -> void: pause_toggle_camera_pressed.emit())
	vb.add_child(_pause_cam_btn)

	var restart_btn: Button = _make_broadcast_button(
		"REINICIAR",
		Color(0.06, 0.32, 0.32, 0.92),
		Color(0.10, 0.46, 0.44, 0.98),
		Color(0.28, 0.96, 0.80, 0.94),
		44.0,
		15
	)
	restart_btn.pressed.connect(func() -> void:
		set_paused(false)
		pause_restart_pressed.emit()
	)
	vb.add_child(restart_btn)

	var menu_btn: Button = _make_broadcast_button(
		"MENÚ PRINCIPAL",
		Color(0.22, 0.08, 0.12, 0.92),
		Color(0.36, 0.12, 0.18, 0.98),
		Color(1.0, 0.46, 0.46, 0.92),
		44.0,
		15
	)
	menu_btn.pressed.connect(func() -> void:
		set_paused(false)
		pause_main_menu_pressed.emit()
	)
	vb.add_child(menu_btn)


func _make_broadcast_button(
	label_text: String,
	bg_norm: Color,
	bg_hover: Color,
	border_col: Color,
	min_h: float,
	font_sz: int
) -> Button:
	var btn: Button = Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0.0, min_h)
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))

	var sb_n: StyleBoxFlat = _make_panel_style(bg_norm, border_col, 10)
	sb_n.border_width_left = 6
	sb_n.content_margin_left = 18
	sb_n.content_margin_right = 16

	var sb_h: StyleBoxFlat = _make_panel_style(bg_hover, Color(1.0, 0.95, 0.60, 1.0), 10)
	sb_h.border_width_left = 8
	sb_h.content_margin_left = 20
	sb_h.content_margin_right = 16

	var sb_p: StyleBoxFlat = _make_panel_style(border_col, Color(1.0, 1.0, 1.0, 1.0), 10)
	sb_p.border_width_left = 8
	sb_p.content_margin_left = 20
	sb_p.content_margin_right = 16

	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_p)
	return btn


func _make_setting_cycle_button(label_text: String, cb: Callable) -> Button:
	var btn: Button = _make_broadcast_button(
		label_text,
		Color(0.06, 0.12, 0.24, 0.92),
		Color(0.11, 0.20, 0.38, 0.98),
		Color(0.36, 0.78, 1.0, 0.88),
		40.0,
		13
	)
	btn.pressed.connect(cb)
	return btn


func _make_panel_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_color = border
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_right = radius
	sb.corner_radius_bottom_left = radius
	return sb


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.physical_keycode == KEY_ESCAPE:
			if _is_paused:
				set_paused(false)
				pause_resume_pressed.emit()
				get_viewport().set_input_as_handled()
			elif _pause_allowed and not _menu_visible:
				set_paused(true)
				get_viewport().set_input_as_handled()


func _toggle_settings_drawer() -> void:
	if _settings_panel != null:
		_settings_panel.visible = not _settings_panel.visible


func _on_cycle_weather() -> void:
	_weather_mode = "RAIN_NIGHT" if _weather_mode == "CLEAR_NIGHT" else "CLEAR_NIGHT"
	sync_weather_label(_weather_mode)
	weather_setting_changed.emit(_weather_mode)


func _on_cycle_camera() -> void:
	_camera_mode = "TV_BROADCAST" if _camera_mode == "PRO_CAM" else "PRO_CAM"
	sync_camera_label(_camera_mode)
	camera_setting_changed.emit(_camera_mode)


func _on_cycle_graphics() -> void:
	if _graphics_mode == "AUTO":
		_graphics_mode = "MOBILE"
	elif _graphics_mode == "MOBILE":
		_graphics_mode = "HIGH"
	else:
		_graphics_mode = "AUTO"
	sync_graphics_label(_graphics_mode)
	graphics_setting_changed.emit(_graphics_mode)


func _on_cycle_touch() -> void:
	if _touch_mode == "AUTO":
		_touch_mode = "ON"
	elif _touch_mode == "ON":
		_touch_mode = "OFF"
	else:
		_touch_mode = "AUTO"
	sync_touch_label(_touch_mode)
	touch_setting_changed.emit(_touch_mode)


func _on_volume_slider_changed(val: float) -> void:
	_master_volume = clampf(val, 0.0, 1.0)
	if _volume_val_lbl != null:
		_volume_val_lbl.text = "%d%%" % int(round(_master_volume * 100.0))
	master_volume_changed.emit(_master_volume)


func sync_weather_label(weather_id: String) -> void:
	_weather_mode = "RAIN_NIGHT" if weather_id == "RAIN_NIGHT" else "CLEAR_NIGHT"
	if _weather_btn != null:
		_weather_btn.text = "CLIMA: NOCHE DE LLUVIA" if _weather_mode == "RAIN_NIGHT" else "CLIMA: NOCHE DE ESTADIO"


func sync_camera_label(cam_mode: String) -> void:
	_camera_mode = "TV_BROADCAST" if cam_mode == "TV_BROADCAST" else "PRO_CAM"
	var short_name: String = "TV" if _camera_mode == "TV_BROADCAST" else "PRO"
	if _camera_btn != null:
		_camera_btn.text = "CÁMARA: %s" % short_name
	if _pause_cam_btn != null:
		_pause_cam_btn.text = "CAMBIAR CÁMARA: %s" % short_name


func sync_graphics_label(preset_mode: String, effective_label: String = "") -> void:
	_graphics_mode = preset_mode.to_upper()
	var disp: String = "AUTO"
	if _graphics_mode == "MOBILE":
		disp = "MÓVIL"
	elif _graphics_mode == "HIGH":
		disp = "ALTO"
	elif not effective_label.is_empty():
		disp = "AUTO (%s)" % ("MÓVIL" if effective_label == "MOBILE" else "ALTO")
	if _graphics_btn != null:
		_graphics_btn.text = "GRÁFICOS: %s" % disp


func sync_touch_label(touch_mode: String) -> void:
	_touch_mode = touch_mode.to_upper()
	var disp: String = "AUTO"
	if _touch_mode == "ON":
		disp = "SÍ"
	elif _touch_mode == "OFF":
		disp = "NO"
	if _touch_btn != null:
		_touch_btn.text = "CONTROLES TÁCTILES: %s" % disp


func set_menu_visible(enabled: bool) -> void:
	_menu_visible = enabled
	if _menu_container != null:
		_menu_container.visible = enabled
	if _settings_panel != null and not enabled:
		_settings_panel.visible = false
	if enabled and _is_paused:
		set_paused(false)
	_refresh_pause_button()


func is_menu_visible() -> bool:
	return _menu_visible


func set_pause_button_allowed(allowed: bool) -> void:
	_pause_allowed = allowed
	if not allowed and _is_paused:
		set_paused(false)
	_refresh_pause_button()


func _refresh_pause_button() -> void:
	if _pause_button != null:
		_pause_button.visible = _pause_allowed and not _menu_visible and not _is_paused


func toggle_pause() -> void:
	if _menu_visible or not _pause_allowed:
		return
	set_paused(not _is_paused)


func set_paused(paused_state: bool) -> void:
	if _is_paused == paused_state:
		return
	_is_paused = paused_state
	get_tree().paused = _is_paused
	if _pause_overlay != null:
		_pause_overlay.visible = _is_paused
	_refresh_pause_button()
	pause_state_changed.emit(_is_paused)


func is_paused() -> bool:
	return _is_paused
