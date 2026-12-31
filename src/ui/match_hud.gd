class_name MatchHUD
extends CanvasLayer
## Broadcast TV HUD: EA FC scoreboard, tactical minimap radar, CAM toggle, active player nameplate,
## weather selector in Main Menu, subtle cinematic vignette, FC REPLAY wipe & 0.4x overlay, and Full-Time summary.

signal play_match_3v3_pressed()
signal play_free_training_pressed()
signal play_penalty_shootout_pressed()
signal penalty_keeper_dive_pressed(side_sign: float)
signal rematch_pressed()
signal return_to_menu_pressed()
signal camera_toggle_pressed()
signal weather_toggle_pressed()
signal skip_replay_pressed()

@onready var _root: Control = $Root as Control
@onready var _scoreboard_panel: PanelContainer = $Root/ScoreboardPanel as PanelContainer
@onready var _blue_score_label: Label = $Root/ScoreboardPanel/Margin/HBox/BlueScore as Label
@onready var _clock_label: Label = $Root/ScoreboardPanel/Margin/HBox/ClockLabel as Label
@onready var _red_score_label: Label = $Root/ScoreboardPanel/Margin/HBox/RedScore as Label

@onready var _event_banner: PanelContainer = $Root/EventBanner as PanelContainer
@onready var _event_title: Label = $Root/EventBanner/Margin/VBox/EventTitle as Label
@onready var _event_subtitle: Label = $Root/EventBanner/Margin/VBox/EventSubtitle as Label

@onready var _main_menu_overlay: Control = $Root/MainMenuOverlay as Control
@onready var _match_3v3_btn: Button = $Root/MainMenuOverlay/MenuCard/Margin/VBox/ButtonsVBox/Match3v3Button as Button
@onready var _free_train_btn: Button = $Root/MainMenuOverlay/MenuCard/Margin/VBox/ButtonsVBox/FreeTrainingButton as Button

@onready var _fulltime_overlay: Control = $Root/FullTimeOverlay as Control
@onready var _ft_result_label: Label = $Root/FullTimeOverlay/ResultCard/Margin/VBox/ResultHeadline as Label
@onready var _ft_score_label: Label = $Root/FullTimeOverlay/ResultCard/Margin/VBox/FinalScore as Label
@onready var _ft_stats_label: Label = $Root/FullTimeOverlay/ResultCard/Margin/VBox/StatsLabel as Label
@onready var _rematch_btn: Button = $Root/FullTimeOverlay/ResultCard/Margin/VBox/ButtonsHBox/RematchButton as Button
@onready var _menu_btn: Button = $Root/FullTimeOverlay/ResultCard/Margin/VBox/ButtonsHBox/MenuButton as Button

var _event_banner_timer: float = 0.0
var _current_mode: String = "MENU"
var _replay_active: bool = false
var _intro_active: bool = false
var _use_external_menu_and_summary: bool = false
var _external_summary_visible: bool = false

# Broadcast TV HUD widgets (EA FC style)
var _vignette_rect: ColorRect = null
var _tactical_radar: TacticalRadar = null
var _cam_toggle_btn: Button = null
var _weather_menu_btn: Button = null
var _penalty_menu_btn: Button = null
var _player_plate_panel: PanelContainer = null
var _player_dorsal_label: Label = null
var _player_plate_label: Label = null
var _player_shot_tag_panel: PanelContainer = null
var _player_shot_tag_label: Label = null
var _player_plate_bar_fill: ColorRect = null

# Sprint 9B Broadcast Disciplinary Card Plate & Penalty Shootout HUD
var _card_plate_panel: PanelContainer = null
var _card_icon_rect: ColorRect = null
var _card_plate_title: Label = null
var _card_plate_sub: Label = null
var _card_plate_timer: float = 0.0
var _last_card_plate_text: String = ""

var _shootout_panel: PanelContainer = null
var _shootout_blue_dots: Label = null
var _shootout_score_lbl: Label = null
var _shootout_red_dots: Label = null
var _shootout_turn_lbl: Label = null

var _penalty_meter_panel: PanelContainer = null
var _penalty_meter_fill: ColorRect = null
var _penalty_meter_hint: Label = null
var _keeper_dive_panel: PanelContainer = null

var _intro_plate_panel: PanelContainer = null
var _intro_subtitle_label: Label = null

var _replay_badge_panel: PanelContainer = null
var _replay_dot: ColorRect = null
var _replay_badge_label: Label = null
var _skip_replay_btn: Button = null
var _wipe_root: Control = null
var _wipe_band: ColorRect = null
var _wipe_label: Label = null
var _wipe_active: bool = false
var _wipe_elapsed: float = 0.0
var _wipe_duration: float = 0.34
var _wipe_dir: String = "IN"
var _pulse_clock: float = 0.0

# Phase 4: FC 27 Broadcast Scorebug, GOAL lower-third, curved power gauge & strike flash
var _vignette_material: ShaderMaterial = null
var _strike_flash_strength: float = 0.0
var _scorebug_tag_label: Label = null
var _clock_base_text: String = "03:00"
var _clock_urgent: bool = false
var _shot_power_gauge: ShotPowerGauge = null
var _gauge_fade_timer: float = 0.0
var _goal_banner_panel: PanelContainer = null
var _goal_banner_title: Label = null
var _goal_banner_sub: Label = null


func _ready() -> void:
	if _match_3v3_btn != null:
		_match_3v3_btn.pressed.connect(func() -> void: play_match_3v3_pressed.emit())
	if _free_train_btn != null:
		_free_train_btn.pressed.connect(func() -> void: play_free_training_pressed.emit())
	if _rematch_btn != null:
		_rematch_btn.pressed.connect(func() -> void: rematch_pressed.emit())
	if _menu_btn != null:
		_menu_btn.pressed.connect(func() -> void: return_to_menu_pressed.emit())

	_build_broadcast_vignette()
	_build_tactical_radar()
	_build_camera_toggle_button()
	_build_active_player_plate()
	_build_broadcast_intro_plate()
	_build_menu_penalty_and_weather_buttons()
	_build_disciplinary_card_plate()
	_build_penalty_shootout_hud()
	_build_replay_tv_overlays()
	_build_fc27_scorebug()
	_build_shot_power_gauge()
	_build_goal_banner()

	if _scoreboard_panel != null:
		_scoreboard_panel.visible = false
	if _event_banner != null:
		_event_banner.visible = false
	if _main_menu_overlay != null:
		_main_menu_overlay.visible = false
	if _fulltime_overlay != null:
		_fulltime_overlay.visible = false


func _build_broadcast_vignette() -> void:
	if _root == null:
		return
	_vignette_rect = ColorRect.new()
	_vignette_rect.name = "BroadcastVignette"
	_vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var vig_shader: Shader = Shader.new()
	vig_shader.code = """
shader_type canvas_item;
uniform float vignette_strength : hint_range(0.0, 0.8) = 0.28;
uniform float vignette_softness : hint_range(0.2, 1.0) = 0.60;
uniform float flash_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.45, 0.18, 1.0);
void fragment() {
	vec2 uv = UV - vec2(0.5);
	float dist = length(uv * vec2(1.22, 1.0));
	float vig = smoothstep(vignette_softness, 0.92, dist) * vignette_strength;
	float edge = smoothstep(0.42, 0.95, dist);
	vec3 col = vec3(0.015, 0.025, 0.045);
	col += flash_color.rgb * edge * flash_strength;
	COLOR = vec4(col, vig);
}
"""
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = vig_shader
	_vignette_rect.material = smat
	_vignette_material = smat
	_root.add_child(_vignette_rect)
	_root.move_child(_vignette_rect, 0)


func _build_tactical_radar() -> void:
	if _root == null:
		return
	_tactical_radar = TacticalRadar.new()
	_tactical_radar.name = "TacticalRadar"
	_tactical_radar.anchor_left = 0.0
	_tactical_radar.anchor_right = 0.0
	_tactical_radar.anchor_top = 1.0
	_tactical_radar.anchor_bottom = 1.0
	_tactical_radar.offset_left = 242.0
	_tactical_radar.offset_right = 474.0
	_tactical_radar.offset_top = -138.0
	_tactical_radar.offset_bottom = -16.0
	_tactical_radar.visible = false
	_root.add_child(_tactical_radar)


func _build_camera_toggle_button() -> void:
	if _root == null:
		return
	_cam_toggle_btn = Button.new()
	_cam_toggle_btn.name = "CameraToggleButton"
	_cam_toggle_btn.text = "CAM: PRO [V]"
	_cam_toggle_btn.anchor_left = 1.0
	_cam_toggle_btn.anchor_right = 1.0
	_cam_toggle_btn.anchor_top = 0.0
	_cam_toggle_btn.anchor_bottom = 0.0
	_cam_toggle_btn.offset_left = -214.0
	_cam_toggle_btn.offset_right = -68.0
	_cam_toggle_btn.offset_top = 14.0
	_cam_toggle_btn.offset_bottom = 48.0
	_cam_toggle_btn.focus_mode = Control.FOCUS_NONE
	_cam_toggle_btn.add_theme_font_size_override("font_size", 13)
	_cam_toggle_btn.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 1.0))

	var sb_n: StyleBoxFlat = _make_pill_style(Color(0.05, 0.09, 0.17, 0.84), Color(0.35, 0.78, 1.0, 0.82), 10)
	var sb_h: StyleBoxFlat = _make_pill_style(Color(0.10, 0.22, 0.38, 0.92), Color(1.0, 0.84, 0.24, 0.96), 10)
	var sb_p: StyleBoxFlat = _make_pill_style(Color(0.96, 0.76, 0.16, 0.95), Color(1.0, 0.98, 0.85, 1.0), 10)
	_cam_toggle_btn.add_theme_stylebox_override("normal", sb_n)
	_cam_toggle_btn.add_theme_stylebox_override("hover", sb_h)
	_cam_toggle_btn.add_theme_stylebox_override("pressed", sb_p)
	_cam_toggle_btn.visible = false
	_cam_toggle_btn.pressed.connect(func() -> void: camera_toggle_pressed.emit())
	_root.add_child(_cam_toggle_btn)


func _build_active_player_plate() -> void:
	if _root == null:
		return
	# EA FC Broadcast Active Player Card cleanly seated in top-left corner (debug telemetry hidden behind F3!)
	_player_plate_panel = PanelContainer.new()
	_player_plate_panel.name = "ActivePlayerPlate"
	_player_plate_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_plate_panel.anchor_left = 0.0
	_player_plate_panel.anchor_right = 0.0
	_player_plate_panel.anchor_top = 0.0
	_player_plate_panel.anchor_bottom = 0.0
	_player_plate_panel.offset_left = 18.0
	_player_plate_panel.offset_right = 278.0
	_player_plate_panel.offset_top = 70.0
	_player_plate_panel.offset_bottom = 122.0
	var card_sb: StyleBoxFlat = _make_pill_style(Color(0.035, 0.06, 0.125, 0.88), Color(0.24, 0.68, 1.0, 0.72), 8)
	card_sb.border_width_left = 4
	card_sb.border_color = Color(0.14, 0.56, 1.0, 0.95)
	_player_plate_panel.add_theme_stylebox_override("panel", card_sb)
	_player_plate_panel.visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	_player_plate_panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 5)
	margin.add_child(vbox)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	# Bold blue dorsal badge ("10")
	var dorsal_box: PanelContainer = PanelContainer.new()
	dorsal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d_sb: StyleBoxFlat = _make_pill_style(Color(0.09, 0.34, 0.88, 0.98), Color(0.98, 0.82, 0.18, 0.92), 5)
	d_sb.border_width_left = 1
	d_sb.border_width_right = 1
	d_sb.border_width_top = 1
	d_sb.border_width_bottom = 1
	d_sb.content_margin_left = 6
	d_sb.content_margin_right = 6
	d_sb.content_margin_top = 1
	d_sb.content_margin_bottom = 1
	dorsal_box.add_theme_stylebox_override("panel", d_sb)
	top_row.add_child(dorsal_box)

	_player_dorsal_label = Label.new()
	_player_dorsal_label.text = "#10"
	_player_dorsal_label.add_theme_font_size_override("font_size", 13)
	_player_dorsal_label.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92, 1.0))
	dorsal_box.add_child(_player_dorsal_label)

	_player_plate_label = Label.new()
	_player_plate_label.text = "MARQUÉ"
	_player_plate_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_plate_label.add_theme_font_size_override("font_size", 14)
	_player_plate_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0, 0.98))
	top_row.add_child(_player_plate_label)

	# Dynamic shot-profile tag pill ("COLOCADO" / "POTENTE" / "CHILENA") shown while charging or aerial
	_player_shot_tag_panel = PanelContainer.new()
	_player_shot_tag_panel.name = "ShotTagPill"
	_player_shot_tag_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tag_sb: StyleBoxFlat = _make_pill_style(Color(0.92, 0.30, 0.10, 0.94), Color(1.0, 0.86, 0.35, 0.95), 5)
	tag_sb.border_width_left = 1
	tag_sb.border_width_right = 1
	tag_sb.border_width_top = 1
	tag_sb.border_width_bottom = 1
	tag_sb.content_margin_left = 6
	tag_sb.content_margin_right = 6
	tag_sb.content_margin_top = 1
	tag_sb.content_margin_bottom = 1
	_player_shot_tag_panel.add_theme_stylebox_override("panel", tag_sb)
	_player_shot_tag_panel.visible = false
	top_row.add_child(_player_shot_tag_panel)

	_player_shot_tag_label = Label.new()
	_player_shot_tag_label.text = "POTENTE"
	_player_shot_tag_label.add_theme_font_size_override("font_size", 11)
	_player_shot_tag_label.add_theme_color_override("font_color", Color(1.0, 0.98, 0.94, 1.0))
	_player_shot_tag_panel.add_child(_player_shot_tag_label)

	var bar_bg: ColorRect = ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(226.0, 5.0)
	bar_bg.color = Color(0.14, 0.20, 0.30, 0.90)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bar_bg)

	_player_plate_bar_fill = ColorRect.new()
	_player_plate_bar_fill.anchor_left = 0.0
	_player_plate_bar_fill.anchor_top = 0.0
	_player_plate_bar_fill.anchor_bottom = 1.0
	_player_plate_bar_fill.anchor_right = 1.0
	_player_plate_bar_fill.color = Color(0.24, 0.94, 0.56, 1.0)
	_player_plate_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(_player_plate_bar_fill)

	_root.add_child(_player_plate_panel)


func _build_broadcast_intro_plate() -> void:
	if _root == null:
		return
	# EA FC Pre-Match Broadcast Lower-Third Banner: "AZUL FC  vs  ROJO FC  •  NOCHE DE ESTADIO"
	_intro_plate_panel = PanelContainer.new()
	_intro_plate_panel.name = "BroadcastIntroPlate"
	_intro_plate_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_plate_panel.anchor_left = 0.5
	_intro_plate_panel.anchor_right = 0.5
	_intro_plate_panel.anchor_top = 1.0
	_intro_plate_panel.anchor_bottom = 1.0
	_intro_plate_panel.offset_left = -310.0
	_intro_plate_panel.offset_right = 310.0
	_intro_plate_panel.offset_top = -132.0
	_intro_plate_panel.offset_bottom = -34.0
	var sb: StyleBoxFlat = _make_pill_style(Color(0.03, 0.055, 0.125, 0.92), Color(1.0, 0.82, 0.20, 0.92), 12)
	sb.border_width_top = 3
	sb.border_width_bottom = 2
	_intro_plate_panel.add_theme_stylebox_override("panel", sb)
	_intro_plate_panel.visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_intro_plate_panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 4)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(vbox)

	var match_row: HBoxContainer = HBoxContainer.new()
	match_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	match_row.add_theme_constant_override("separation", 16)
	match_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(match_row)

	var blue_lbl: Label = Label.new()
	blue_lbl.text = "AZUL FC"
	blue_lbl.add_theme_font_size_override("font_size", 26)
	blue_lbl.add_theme_color_override("font_color", Color(0.32, 0.76, 1.0, 1.0))
	match_row.add_child(blue_lbl)

	var vs_lbl: Label = Label.new()
	vs_lbl.text = "vs"
	vs_lbl.add_theme_font_size_override("font_size", 18)
	vs_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24, 1.0))
	match_row.add_child(vs_lbl)

	var red_lbl: Label = Label.new()
	red_lbl.text = "ROJO FC"
	red_lbl.add_theme_font_size_override("font_size", 26)
	red_lbl.add_theme_color_override("font_color", Color(1.0, 0.34, 0.34, 1.0))
	match_row.add_child(red_lbl)

	_intro_subtitle_label = Label.new()
	_intro_subtitle_label.text = "NOCHE DE ESTADIO  •  PARTIDO 3v3"
	_intro_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_subtitle_label.add_theme_font_size_override("font_size", 13)
	_intro_subtitle_label.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0, 0.92))
	vbox.add_child(_intro_subtitle_label)

	var skip_hint: Label = Label.new()
	skip_hint.text = "OMITIR  [ESPACIO]"
	skip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skip_hint.add_theme_font_size_override("font_size", 11)
	skip_hint.add_theme_color_override("font_color", Color(0.68, 0.76, 0.88, 0.76))
	vbox.add_child(skip_hint)

	_root.add_child(_intro_plate_panel)


func _build_menu_penalty_and_weather_buttons() -> void:
	if _main_menu_overlay == null:
		return
	var menu_card: Control = _main_menu_overlay.get_node_or_null("MenuCard") as Control
	if menu_card != null:
		menu_card.offset_top = -232.0
		menu_card.offset_bottom = 232.0
	var btn_box: Node = _main_menu_overlay.get_node_or_null("MenuCard/Margin/VBox/ButtonsVBox")
	if btn_box == null:
		return

	# Direct quick-launch button for 5-round alternating Penalty Shootout ("TANDA DE PENALES")
	_penalty_menu_btn = Button.new()
	_penalty_menu_btn.name = "PenaltyShootoutButton"
	_penalty_menu_btn.custom_minimum_size = Vector2(0.0, 48.0)
	_penalty_menu_btn.text = "TANDA DE PENALES"
	_penalty_menu_btn.focus_mode = Control.FOCUS_NONE
	_penalty_menu_btn.add_theme_font_size_override("font_size", 18)
	_penalty_menu_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90, 1.0))
	_penalty_menu_btn.add_theme_stylebox_override("normal", _make_pill_style(Color(0.62, 0.34, 0.06, 0.94), Color(1.0, 0.84, 0.22, 0.96), 12))
	_penalty_menu_btn.add_theme_stylebox_override("hover", _make_pill_style(Color(0.78, 0.46, 0.08, 0.98), Color(1.0, 0.94, 0.45, 1.0), 12))
	_penalty_menu_btn.add_theme_stylebox_override("pressed", _make_pill_style(Color(0.98, 0.76, 0.14, 1.0), Color(1.0, 1.0, 1.0, 1.0), 12))
	_penalty_menu_btn.pressed.connect(func() -> void: play_penalty_shootout_pressed.emit())
	btn_box.add_child(_penalty_menu_btn)
	if btn_box.get_child_count() >= 2:
		btn_box.move_child(_penalty_menu_btn, 1)

	_weather_menu_btn = Button.new()
	_weather_menu_btn.name = "WeatherToggleButton"
	_weather_menu_btn.custom_minimum_size = Vector2(0.0, 44.0)
	_weather_menu_btn.text = "CLIMA: NOCHE DESPEJADA"
	_weather_menu_btn.focus_mode = Control.FOCUS_NONE
	_weather_menu_btn.add_theme_font_size_override("font_size", 16)
	_weather_menu_btn.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0, 1.0))
	_weather_menu_btn.add_theme_stylebox_override("normal", _make_pill_style(Color(0.08, 0.14, 0.26, 0.92), Color(0.42, 0.78, 1.0, 0.88), 12))
	_weather_menu_btn.add_theme_stylebox_override("hover", _make_pill_style(Color(0.14, 0.24, 0.42, 0.96), Color(1.0, 0.86, 0.24, 0.95), 12))
	_weather_menu_btn.add_theme_stylebox_override("pressed", _make_pill_style(Color(0.20, 0.52, 0.86, 1.0), Color(1.0, 1.0, 1.0, 1.0), 12))
	_weather_menu_btn.pressed.connect(func() -> void: weather_toggle_pressed.emit())
	btn_box.add_child(_weather_menu_btn)


func _build_disciplinary_card_plate() -> void:
	if _root == null:
		return
	# Compact TV broadcast disciplinary graphic: "[█] TARJETA AMARILLA  •  #4 ROJO FC"
	_card_plate_panel = PanelContainer.new()
	_card_plate_panel.name = "DisciplinaryCardPlate"
	_card_plate_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_plate_panel.anchor_left = 0.5
	_card_plate_panel.anchor_right = 0.5
	_card_plate_panel.anchor_top = 0.0
	_card_plate_panel.anchor_bottom = 0.0
	_card_plate_panel.offset_left = -228.0
	_card_plate_panel.offset_right = 228.0
	_card_plate_panel.offset_top = 74.0
	_card_plate_panel.offset_bottom = 132.0
	var sb: StyleBoxFlat = _make_pill_style(Color(0.04, 0.06, 0.13, 0.94), Color(1.0, 0.86, 0.14, 0.98), 10)
	sb.border_width_left = 5
	_card_plate_panel.add_theme_stylebox_override("panel", sb)
	_card_plate_panel.visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	_card_plate_panel.add_child(margin)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 12)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(hbox)

	_card_icon_rect = ColorRect.new()
	_card_icon_rect.custom_minimum_size = Vector2(18.0, 26.0)
	_card_icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_card_icon_rect.color = Color(1.0, 0.86, 0.10, 1.0)
	_card_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_card_icon_rect)

	var tvbox: VBoxContainer = VBoxContainer.new()
	tvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tvbox.add_theme_constant_override("separation", 1)
	hbox.add_child(tvbox)

	_card_plate_title = Label.new()
	_card_plate_title.text = "TARJETA AMARILLA  •  #4 ROJO FC"
	_card_plate_title.add_theme_font_size_override("font_size", 17)
	_card_plate_title.add_theme_color_override("font_color", Color(1.0, 0.94, 0.45, 1.0))
	tvbox.add_child(_card_plate_title)

	_card_plate_sub = Label.new()
	_card_plate_sub.text = "BARRIDA TEMERARIA"
	_card_plate_sub.add_theme_font_size_override("font_size", 11)
	_card_plate_sub.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98, 0.88))
	tvbox.add_child(_card_plate_sub)

	_root.add_child(_card_plate_panel)


func _build_penalty_shootout_hud() -> void:
	if _root == null:
		return

	# 1. Compact Broadcast Shootout Scoreboard: "AZUL FC  ● ● ○ · ·   2 - 1   ● ○ · · ·  ROJO FC"
	_shootout_panel = PanelContainer.new()
	_shootout_panel.name = "PenaltyShootoutScoreboard"
	_shootout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shootout_panel.anchor_left = 0.5
	_shootout_panel.anchor_right = 0.5
	_shootout_panel.anchor_top = 0.0
	_shootout_panel.anchor_bottom = 0.0
	_shootout_panel.offset_left = -280.0
	_shootout_panel.offset_right = 280.0
	_shootout_panel.offset_top = 14.0
	_shootout_panel.offset_bottom = 82.0
	_shootout_panel.add_theme_stylebox_override("panel", _make_pill_style(Color(0.035, 0.06, 0.13, 0.92), Color(1.0, 0.82, 0.22, 0.92), 12))
	_shootout_panel.visible = false

	var sm: MarginContainer = MarginContainer.new()
	sm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sm.add_theme_constant_override("margin_left", 16)
	sm.add_theme_constant_override("margin_right", 16)
	sm.add_theme_constant_override("margin_top", 6)
	sm.add_theme_constant_override("margin_bottom", 6)
	_shootout_panel.add_child(sm)

	var sv: VBoxContainer = VBoxContainer.new()
	sv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_theme_constant_override("separation", 3)
	sm.add_child(sv)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	sv.add_child(row)

	var b_name: Label = Label.new()
	b_name.text = "AZUL FC"
	b_name.add_theme_font_size_override("font_size", 15)
	b_name.add_theme_color_override("font_color", Color(0.32, 0.78, 1.0, 1.0))
	row.add_child(b_name)

	_shootout_blue_dots = Label.new()
	_shootout_blue_dots.text = "· · · · ·"
	_shootout_blue_dots.add_theme_font_size_override("font_size", 18)
	_shootout_blue_dots.add_theme_color_override("font_color", Color(0.28, 0.96, 0.56, 1.0))
	row.add_child(_shootout_blue_dots)

	_shootout_score_lbl = Label.new()
	_shootout_score_lbl.text = "0 - 0"
	_shootout_score_lbl.add_theme_font_size_override("font_size", 22)
	_shootout_score_lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.84, 1.0))
	row.add_child(_shootout_score_lbl)

	_shootout_red_dots = Label.new()
	_shootout_red_dots.text = "· · · · ·"
	_shootout_red_dots.add_theme_font_size_override("font_size", 18)
	_shootout_red_dots.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36, 1.0))
	row.add_child(_shootout_red_dots)

	var r_name: Label = Label.new()
	r_name.text = "ROJO FC"
	r_name.add_theme_font_size_override("font_size", 15)
	r_name.add_theme_color_override("font_color", Color(1.0, 0.38, 0.36, 1.0))
	row.add_child(r_name)

	_shootout_turn_lbl = Label.new()
	_shootout_turn_lbl.text = "TANDA DE PENALES  •  RONDA 1"
	_shootout_turn_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shootout_turn_lbl.add_theme_font_size_override("font_size", 11)
	_shootout_turn_lbl.add_theme_color_override("font_color", Color(0.84, 0.92, 1.0, 0.90))
	sv.add_child(_shootout_turn_lbl)

	_root.add_child(_shootout_panel)

	# 2. Clean Bottom-Center Penalty Precision & Power Gauge
	_penalty_meter_panel = PanelContainer.new()
	_penalty_meter_panel.name = "PenaltyPowerMeter"
	_penalty_meter_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_penalty_meter_panel.anchor_left = 0.5
	_penalty_meter_panel.anchor_right = 0.5
	_penalty_meter_panel.anchor_top = 1.0
	_penalty_meter_panel.anchor_bottom = 1.0
	_penalty_meter_panel.offset_left = -210.0
	_penalty_meter_panel.offset_right = 210.0
	_penalty_meter_panel.offset_top = -86.0
	_penalty_meter_panel.offset_bottom = -22.0
	_penalty_meter_panel.add_theme_stylebox_override("panel", _make_pill_style(Color(0.035, 0.06, 0.125, 0.90), Color(0.30, 0.88, 1.0, 0.84), 10))
	_penalty_meter_panel.visible = false

	var pm: MarginContainer = MarginContainer.new()
	pm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pm.add_theme_constant_override("margin_left", 14)
	pm.add_theme_constant_override("margin_right", 14)
	pm.add_theme_constant_override("margin_top", 8)
	pm.add_theme_constant_override("margin_bottom", 8)
	_penalty_meter_panel.add_child(pm)

	var pv: VBoxContainer = VBoxContainer.new()
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_theme_constant_override("separation", 6)
	pm.add_child(pv)

	var track: ColorRect = ColorRect.new()
	track.custom_minimum_size = Vector2(380.0, 14.0)
	track.color = Color(0.10, 0.15, 0.24, 0.95)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_child(track)

	# Green precision sweet-spot band (52%..86%)
	var sweet: ColorRect = ColorRect.new()
	sweet.anchor_left = 0.52
	sweet.anchor_right = 0.86
	sweet.anchor_top = 0.0
	sweet.anchor_bottom = 1.0
	sweet.color = Color(0.16, 0.72, 0.36, 0.38)
	sweet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(sweet)

	# Red overcharge danger zone (>90%)
	var danger: ColorRect = ColorRect.new()
	danger.anchor_left = 0.90
	danger.anchor_right = 1.0
	danger.anchor_top = 0.0
	danger.anchor_bottom = 1.0
	danger.color = Color(0.92, 0.18, 0.16, 0.42)
	danger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(danger)

	_penalty_meter_fill = ColorRect.new()
	_penalty_meter_fill.anchor_left = 0.0
	_penalty_meter_fill.anchor_right = 0.0
	_penalty_meter_fill.anchor_top = 0.0
	_penalty_meter_fill.anchor_bottom = 1.0
	_penalty_meter_fill.color = Color(0.24, 0.96, 0.56, 1.0)
	_penalty_meter_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_penalty_meter_fill)

	_penalty_meter_hint = Label.new()
	_penalty_meter_hint.text = "WASD APUNTAR  •  MANTÉN [ESPACIO / CLIC] POTENCIA Y PRECISIÓN"
	_penalty_meter_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_penalty_meter_hint.add_theme_font_size_override("font_size", 11)
	_penalty_meter_hint.add_theme_color_override("font_color", Color(0.88, 0.94, 1.0, 0.92))
	pv.add_child(_penalty_meter_hint)

	_root.add_child(_penalty_meter_panel)

	# 3. Keeper Dive Selection Panel (when player acts as Goalkeeper in Penalty Shootout)
	_keeper_dive_panel = PanelContainer.new()
	_keeper_dive_panel.name = "KeeperDiveChoicePanel"
	_keeper_dive_panel.anchor_left = 0.5
	_keeper_dive_panel.anchor_right = 0.5
	_keeper_dive_panel.anchor_top = 1.0
	_keeper_dive_panel.anchor_bottom = 1.0
	_keeper_dive_panel.offset_left = -245.0
	_keeper_dive_panel.offset_right = 245.0
	_keeper_dive_panel.offset_top = -94.0
	_keeper_dive_panel.offset_bottom = -24.0
	_keeper_dive_panel.add_theme_stylebox_override("panel", _make_pill_style(Color(0.035, 0.06, 0.13, 0.92), Color(0.26, 0.94, 0.78, 0.92), 12))
	_keeper_dive_panel.visible = false

	var km: MarginContainer = MarginContainer.new()
	km.add_theme_constant_override("margin_left", 12)
	km.add_theme_constant_override("margin_right", 12)
	km.add_theme_constant_override("margin_top", 10)
	km.add_theme_constant_override("margin_bottom", 10)
	_keeper_dive_panel.add_child(km)

	var kh: HBoxContainer = HBoxContainer.new()
	kh.add_theme_constant_override("separation", 12)
	kh.alignment = BoxContainer.ALIGNMENT_CENTER
	km.add_child(kh)

	var labels: PackedStringArray = PackedStringArray(["◄ IZQUIERDA [A]", "▲ CENTRO [W]", "DERECHA [D] ►"])
	var sides: Array[float] = [-1.0, 0.0, 1.0]
	for idx: int in range(3):
		var btn: Button = Button.new()
		btn.text = labels[idx]
		btn.custom_minimum_size = Vector2(142.0, 42.0)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 13)
		btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))
		btn.add_theme_stylebox_override("normal", _make_pill_style(Color(0.09, 0.24, 0.36, 0.94), Color(0.32, 0.92, 0.88, 0.90), 10))
		btn.add_theme_stylebox_override("hover", _make_pill_style(Color(0.14, 0.42, 0.56, 0.98), Color(1.0, 0.86, 0.22, 1.0), 10))
		var side_val: float = sides[idx]
		btn.pressed.connect(func() -> void: penalty_keeper_dive_pressed.emit(side_val))
		kh.add_child(btn)

	_root.add_child(_keeper_dive_panel)


func _build_replay_tv_overlays() -> void:
	if _root == null:
		return

	# 1. Discrete Top-Right Broadcast Badge: "● REPLAY • 0.4x"
	_replay_badge_panel = PanelContainer.new()
	_replay_badge_panel.name = "ReplayBadge"
	_replay_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_replay_badge_panel.anchor_left = 1.0
	_replay_badge_panel.anchor_right = 1.0
	_replay_badge_panel.anchor_top = 0.0
	_replay_badge_panel.anchor_bottom = 0.0
	_replay_badge_panel.offset_left = -204.0
	_replay_badge_panel.offset_right = -18.0
	_replay_badge_panel.offset_top = 16.0
	_replay_badge_panel.offset_bottom = 52.0
	_replay_badge_panel.add_theme_stylebox_override("panel", _make_pill_style(Color(0.05, 0.07, 0.13, 0.88), Color(1.0, 0.82, 0.20, 0.92), 10))
	_replay_badge_panel.visible = false

	var r_margin: MarginContainer = MarginContainer.new()
	r_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r_margin.add_theme_constant_override("margin_left", 12)
	r_margin.add_theme_constant_override("margin_right", 12)
	r_margin.add_theme_constant_override("margin_top", 5)
	r_margin.add_theme_constant_override("margin_bottom", 5)
	_replay_badge_panel.add_child(r_margin)

	var r_hbox: HBoxContainer = HBoxContainer.new()
	r_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r_hbox.add_theme_constant_override("separation", 8)
	r_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	r_margin.add_child(r_hbox)

	_replay_dot = ColorRect.new()
	_replay_dot.custom_minimum_size = Vector2(10.0, 10.0)
	_replay_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_replay_dot.color = Color(1.0, 0.22, 0.22, 1.0)
	_replay_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r_hbox.add_child(_replay_dot)

	_replay_badge_label = Label.new()
	_replay_badge_label.text = "REPLAY • 0.35x"
	_replay_badge_label.add_theme_font_size_override("font_size", 15)
	_replay_badge_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86, 1.0))
	r_hbox.add_child(_replay_badge_label)
	_root.add_child(_replay_badge_panel)

	# 2. Clean Bottom-Right Skip Button: "OMITIR [ESPACIO]"
	_skip_replay_btn = Button.new()
	_skip_replay_btn.name = "SkipReplayButton"
	_skip_replay_btn.text = "OMITIR  [ESPACIO]"
	_skip_replay_btn.anchor_left = 1.0
	_skip_replay_btn.anchor_right = 1.0
	_skip_replay_btn.anchor_top = 1.0
	_skip_replay_btn.anchor_bottom = 1.0
	_skip_replay_btn.offset_left = -208.0
	_skip_replay_btn.offset_right = -24.0
	_skip_replay_btn.offset_top = -64.0
	_skip_replay_btn.offset_bottom = -22.0
	_skip_replay_btn.focus_mode = Control.FOCUS_NONE
	_skip_replay_btn.add_theme_font_size_override("font_size", 14)
	_skip_replay_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90, 1.0))
	_skip_replay_btn.add_theme_stylebox_override("normal", _make_pill_style(Color(0.06, 0.09, 0.16, 0.86), Color(0.96, 0.82, 0.24, 0.90), 12))
	_skip_replay_btn.add_theme_stylebox_override("hover", _make_pill_style(Color(0.14, 0.24, 0.42, 0.94), Color(1.0, 0.90, 0.34, 1.0), 12))
	_skip_replay_btn.add_theme_stylebox_override("pressed", _make_pill_style(Color(0.96, 0.78, 0.16, 1.0), Color(1.0, 1.0, 1.0, 1.0), 12))
	_skip_replay_btn.visible = false
	_skip_replay_btn.pressed.connect(func() -> void: skip_replay_pressed.emit())
	_root.add_child(_skip_replay_btn)

	# 3. Fast Broadcast Wipe Stinger ("FC REPLAY") sweeping across screen
	_wipe_root = Control.new()
	_wipe_root.name = "ReplayWipeOverlay"
	_wipe_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wipe_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_root.visible = false

	_wipe_band = ColorRect.new()
	_wipe_band.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wipe_band.color = Color(0.04, 0.10, 0.24, 0.95)
	_wipe_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_root.add_child(_wipe_band)

	var top_stripe: ColorRect = ColorRect.new()
	top_stripe.anchor_left = 0.0
	top_stripe.anchor_right = 1.0
	top_stripe.anchor_top = 0.5
	top_stripe.anchor_bottom = 0.5
	top_stripe.offset_top = -54.0
	top_stripe.offset_bottom = -48.0
	top_stripe.color = Color(1.0, 0.82, 0.18, 1.0)
	top_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_band.add_child(top_stripe)

	var bot_stripe: ColorRect = ColorRect.new()
	bot_stripe.anchor_left = 0.0
	bot_stripe.anchor_right = 1.0
	bot_stripe.anchor_top = 0.5
	bot_stripe.anchor_bottom = 0.5
	bot_stripe.offset_top = 48.0
	bot_stripe.offset_bottom = 54.0
	bot_stripe.color = Color(0.24, 0.82, 1.0, 1.0)
	bot_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_band.add_child(bot_stripe)

	_wipe_label = Label.new()
	_wipe_label.set_anchors_preset(Control.PRESET_CENTER)
	_wipe_label.offset_left = -240.0
	_wipe_label.offset_right = 240.0
	_wipe_label.offset_top = -36.0
	_wipe_label.offset_bottom = 36.0
	_wipe_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wipe_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_wipe_label.text = "FC REPLAY"
	_wipe_label.add_theme_font_size_override("font_size", 46)
	_wipe_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72, 1.0))
	_wipe_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_band.add_child(_wipe_label)

	_root.add_child(_wipe_root)


func _build_fc27_scorebug() -> void:
	if _root == null or _scoreboard_panel == null:
		return
	# Phase 4: FC 27 TV broadcast scorebug — top-left corner block with team color badges.
	_scoreboard_panel.anchor_left = 0.0
	_scoreboard_panel.anchor_right = 0.0
	_scoreboard_panel.anchor_top = 0.0
	_scoreboard_panel.anchor_bottom = 0.0
	_scoreboard_panel.offset_left = 18.0
	_scoreboard_panel.offset_top = 14.0
	_scoreboard_panel.offset_right = 356.0
	_scoreboard_panel.offset_bottom = 62.0
	var sb: StyleBoxFlat = _make_pill_style(Color(0.035, 0.06, 0.125, 0.92), Color(1.0, 0.82, 0.20, 0.92), 8)
	_scoreboard_panel.add_theme_stylebox_override("panel", sb)

	var margin_node: MarginContainer = _scoreboard_panel.get_node("Margin") as MarginContainer
	if margin_node != null:
		margin_node.add_theme_constant_override("margin_left", 12)
		margin_node.add_theme_constant_override("margin_right", 12)
		margin_node.add_theme_constant_override("margin_top", 5)
		margin_node.add_theme_constant_override("margin_bottom", 5)

	var hbox: HBoxContainer = _scoreboard_panel.get_node_or_null("Margin/HBox") as HBoxContainer
	if hbox != null:
		hbox.alignment = BoxContainer.ALIGNMENT_BEGIN
		hbox.add_theme_constant_override("separation", 10)

		# Blue team color badge at the very start of the row.
		var blue_badge: ColorRect = ColorRect.new()
		blue_badge.name = "BlueTeamBadge"
		blue_badge.color = Color(0.12, 0.38, 0.91, 1.0)
		blue_badge.custom_minimum_size = Vector2(8.0, 26.0)
		blue_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		blue_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(blue_badge)
		hbox.move_child(blue_badge, 0)

		# Red team color badge at the very end of the row.
		var red_badge: ColorRect = ColorRect.new()
		red_badge.name = "RedTeamBadge"
		red_badge.color = Color(0.89, 0.23, 0.23, 1.0)
		red_badge.custom_minimum_size = Vector2(8.0, 26.0)
		red_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		red_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(red_badge)

	if _blue_score_label != null:
		_blue_score_label.add_theme_font_size_override("font_size", 22)
	if _red_score_label != null:
		_red_score_label.add_theme_font_size_override("font_size", 22)
	if _clock_label != null:
		_clock_label.add_theme_font_size_override("font_size", 20)
		_clock_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.28, 1.0))

	# Competition tag strip tucked right under the scorebug.
	_scorebug_tag_label = Label.new()
	_scorebug_tag_label.name = "CompetitionTag"
	_scorebug_tag_label.text = "ESTADIO ARENA  •  3v3"
	_scorebug_tag_label.anchor_left = 0.0
	_scorebug_tag_label.anchor_right = 0.0
	_scorebug_tag_label.anchor_top = 0.0
	_scorebug_tag_label.anchor_bottom = 0.0
	_scorebug_tag_label.offset_left = 20.0
	_scorebug_tag_label.offset_top = 66.0
	_scorebug_tag_label.offset_right = 240.0
	_scorebug_tag_label.offset_bottom = 82.0
	_scorebug_tag_label.add_theme_font_size_override("font_size", 10)
	_scorebug_tag_label.add_theme_color_override("font_color", Color(0.68, 0.76, 0.88, 0.70))
	_scorebug_tag_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scorebug_tag_label.visible = false
	_root.add_child(_scorebug_tag_label)


func _scorebug_slide_in() -> void:
	if _scoreboard_panel == null:
		return
	if _scorebug_tag_label != null:
		_scorebug_tag_label.visible = true
		_scorebug_tag_label.offset_left = -432.0
	_scoreboard_panel.offset_left = -430.0
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(_scoreboard_panel, "offset_left", 18.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _scorebug_tag_label != null:
		tw.tween_property(_scorebug_tag_label, "offset_left", 20.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _scorebug_reset_position() -> void:
	if _scoreboard_panel != null:
		_scoreboard_panel.offset_left = 18.0
	if _scorebug_tag_label != null:
		_scorebug_tag_label.offset_left = 20.0


func _build_shot_power_gauge() -> void:
	if _root == null:
		return
	_shot_power_gauge = ShotPowerGauge.new()
	_shot_power_gauge.name = "ShotPowerGauge"
	_shot_power_gauge.anchor_left = 0.5
	_shot_power_gauge.anchor_right = 0.5
	_shot_power_gauge.anchor_top = 1.0
	_shot_power_gauge.anchor_bottom = 1.0
	_shot_power_gauge.offset_left = -64.0
	_shot_power_gauge.offset_right = 64.0
	_shot_power_gauge.offset_top = -170.0
	_shot_power_gauge.offset_bottom = -42.0
	_shot_power_gauge.visible = false
	_root.add_child(_shot_power_gauge)


func _build_goal_banner() -> void:
	if _root == null:
		return
	# Phase 4: FC 27 animated "GOOOL!" broadcast lower-third, synced with the Instant Replay.
	_goal_banner_panel = PanelContainer.new()
	_goal_banner_panel.name = "GoalLowerThird"
	_goal_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goal_banner_panel.anchor_left = 0.5
	_goal_banner_panel.anchor_right = 0.5
	_goal_banner_panel.anchor_top = 1.0
	_goal_banner_panel.anchor_bottom = 1.0
	_goal_banner_panel.offset_left = -330.0
	_goal_banner_panel.offset_right = 330.0
	_goal_banner_panel.offset_top = -148.0
	_goal_banner_panel.offset_bottom = -46.0
	var sb: StyleBoxFlat = _make_pill_style(Color(0.96, 0.78, 0.12, 0.96), Color(0.12, 0.38, 0.91, 1.0), 10)
	sb.border_width_left = 10
	_goal_banner_panel.add_theme_stylebox_override("panel", sb)
	_goal_banner_panel.visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_goal_banner_panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 2)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(vbox)

	_goal_banner_title = Label.new()
	_goal_banner_title.text = "¡GOOOL!"
	_goal_banner_title.add_theme_font_size_override("font_size", 40)
	_goal_banner_title.add_theme_color_override("font_color", Color(0.05, 0.08, 0.16, 1.0))
	_goal_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_goal_banner_title)

	_goal_banner_sub = Label.new()
	_goal_banner_sub.text = "AZUL FC  •  GOLAZO  •  87 KM/H"
	_goal_banner_sub.add_theme_font_size_override("font_size", 14)
	_goal_banner_sub.add_theme_color_override("font_color", Color(0.05, 0.08, 0.16, 0.85))
	_goal_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_goal_banner_sub)

	_root.add_child(_goal_banner_panel)


func _make_pill_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = border
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_right = radius
	sb.corner_radius_bottom_left = radius
	return sb


func _process(delta: float) -> void:
	_pulse_clock += delta

	# Phase 4: FC scorebug animated match clock — blinking colon + urgency red under 30s.
	if _clock_label != null and _current_mode == "MATCH_3V3" and not _replay_active:
		var blink_on: bool = fmod(_pulse_clock, 1.0) < 0.55
		if blink_on:
			_clock_label.text = _clock_base_text
		else:
			_clock_label.text = _clock_base_text.replace(":", " ")

	# Phase 4: hold the curved power gauge 0.4s after release, then hide it.
	if _gauge_fade_timer > 0.0:
		_gauge_fade_timer = maxf(0.0, _gauge_fade_timer - delta)
		if _gauge_fade_timer <= 0.0 and _shot_power_gauge != null and not _shot_power_gauge.is_charging:
			_shot_power_gauge.visible = false

	# Phase 4: screen-edge strike flash decays exponentially (~0.35s) on powerful shots.
	if _strike_flash_strength > 0.0:
		_strike_flash_strength *= exp(-5.7 * delta)
		if _strike_flash_strength < 0.01:
			_strike_flash_strength = 0.0
		if _vignette_material != null:
			_vignette_material.set_shader_parameter("flash_strength", _strike_flash_strength)
			_vignette_material.set_shader_parameter("vignette_strength", 0.28 + _strike_flash_strength * 0.22)

	if _event_banner_timer > 0.0 and _event_banner != null:
		_event_banner_timer = maxf(0.0, _event_banner_timer - delta)
		if _event_banner_timer <= 0.0:
			_event_banner.visible = false
		elif _event_banner_timer < 0.45:
			_event_banner.modulate.a = clampf(_event_banner_timer / 0.45, 0.0, 1.0)
		else:
			_event_banner.modulate.a = 1.0

	if _card_plate_timer > 0.0 and _card_plate_panel != null:
		_card_plate_timer = maxf(0.0, _card_plate_timer - delta)
		if _card_plate_timer <= 0.0:
			_card_plate_panel.visible = false
		elif _card_plate_timer < 0.45:
			_card_plate_panel.modulate.a = clampf(_card_plate_timer / 0.45, 0.0, 1.0)
		else:
			_card_plate_panel.modulate.a = 1.0

	if _replay_active and _replay_dot != null:
		var blink: float = 0.55 + 0.45 * sin(_pulse_clock * 6.5)
		_replay_dot.modulate.a = blink

	if _wipe_active and _wipe_root != null and _wipe_band != null:
		_wipe_elapsed += delta
		var u: float = clampf(_wipe_elapsed / maxf(_wipe_duration, 0.05), 0.0, 1.0)
		var vp_w: float = get_viewport().get_visible_rect().size.x
		if vp_w < 100.0:
			vp_w = 1280.0
		# Fast broadcast slide sweep across viewport (-W -> 0 -> +W)
		var x_pos: float = 0.0
		if u < 0.5:
			var t_in: float = smoothstep(0.0, 1.0, u * 2.0)
			x_pos = lerpf(-vp_w, 0.0, t_in) if _wipe_dir == "IN" else lerpf(vp_w, 0.0, t_in)
		else:
			var t_out: float = smoothstep(0.0, 1.0, (u - 0.5) * 2.0)
			x_pos = lerpf(0.0, vp_w, t_out) if _wipe_dir == "IN" else lerpf(0.0, -vp_w, t_out)
		_wipe_band.position.x = x_pos
		if u >= 1.0:
			_wipe_active = false
			_wipe_root.visible = false


func show_card_plate(card_type: String, team_id: String, jersey_num: int, reason_text: String = "") -> void:
	if _card_plate_panel == null or _replay_active:
		return
	var is_red: bool = (card_type.to_lower() == "red")
	var card_label: String = "TARJETA ROJA" if is_red else "TARJETA AMARILLA"
	var team_label: String = "ROJO FC" if team_id == "RED" else "AZUL FC"
	var full_text: String = "%s  •  #%d %s" % [card_label, jersey_num, team_label]
	_last_card_plate_text = full_text

	var accent: Color = Color(0.98, 0.18, 0.20, 1.0) if is_red else Color(1.0, 0.86, 0.10, 1.0)
	var sb: StyleBoxFlat = _make_pill_style(Color(0.04, 0.06, 0.13, 0.94), accent, 10)
	sb.border_width_left = 5
	_card_plate_panel.add_theme_stylebox_override("panel", sb)

	if _card_icon_rect != null:
		_card_icon_rect.color = accent
	if _card_plate_title != null:
		_card_plate_title.text = full_text
		_card_plate_title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.82, 1.0) if is_red else Color(1.0, 0.94, 0.45, 1.0))
	if _card_plate_sub != null:
		_card_plate_sub.text = reason_text
		_card_plate_sub.visible = not reason_text.is_empty()

	hide_event_banner()
	_card_plate_panel.visible = true
	_card_plate_panel.modulate.a = 1.0
	_card_plate_timer = 2.65


func hide_card_plate() -> void:
	_card_plate_timer = 0.0
	if _card_plate_panel != null:
		_card_plate_panel.visible = false


func is_card_plate_visible() -> bool:
	return _card_plate_panel != null and _card_plate_panel.visible


func get_last_card_plate_text() -> String:
	return _last_card_plate_text


func set_shootout_board_visible(enabled: bool) -> void:
	if _shootout_panel != null:
		_shootout_panel.visible = enabled and not _replay_active


func is_shootout_board_visible() -> bool:
	return _shootout_panel != null and _shootout_panel.visible


func update_shootout_board(blue_results: Array[int], red_results: Array[int], round_num: int, turn_hint: String) -> void:
	if _shootout_blue_dots != null:
		_shootout_blue_dots.text = _format_shootout_dots(blue_results)
	if _shootout_red_dots != null:
		_shootout_red_dots.text = _format_shootout_dots(red_results)
	var bg: int = 0
	for v: int in blue_results:
		if v == 1:
			bg += 1
	var rg: int = 0
	for v: int in red_results:
		if v == 1:
			rg += 1
	if _shootout_score_lbl != null:
		_shootout_score_lbl.text = "%d - %d" % [bg, rg]
	if _shootout_turn_lbl != null:
		_shootout_turn_lbl.text = "RONDA %d  •  %s" % [round_num, turn_hint]


func _format_shootout_dots(results: Array[int]) -> String:
	var slots: int = maxi(5, results.size())
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range(slots):
		if i < results.size():
			parts.append("●" if results[i] == 1 else "○")
		else:
			parts.append("·")
	return " ".join(parts)


func set_penalty_hud_state(active: bool, player_is_keeper: bool) -> void:
	if _penalty_meter_panel != null:
		_penalty_meter_panel.visible = active and not player_is_keeper and not _replay_active
	if _keeper_dive_panel != null:
		_keeper_dive_panel.visible = active and player_is_keeper and not _replay_active


func update_penalty_meter(power_ratio: float, is_charging: bool) -> void:
	if _penalty_meter_fill == null:
		return
	var p: float = clampf(power_ratio, 0.0, 1.0)
	_penalty_meter_fill.anchor_right = p
	if not is_charging and p <= 0.01:
		_penalty_meter_fill.color = Color(0.24, 0.96, 0.56, 0.85)
	elif p > 0.90:
		_penalty_meter_fill.color = Color(1.0, 0.24, 0.20, 1.0)
	elif p >= 0.52:
		_penalty_meter_fill.color = Color(0.20, 0.98, 0.52, 1.0)
	else:
		_penalty_meter_fill.color = Color(1.0, 0.82, 0.20, 1.0)


func set_radar_entities(
	user_player: PlayerController,
	ai_players: Array[FieldPlayerAI],
	goalkeepers: Array[GoalkeeperAI],
	ball: SoccerBall
) -> void:
	if _tactical_radar != null:
		_tactical_radar.set_tracked_entities(user_player, ai_players, goalkeepers, ball)


func get_tactical_radar() -> TacticalRadar:
	return _tactical_radar


func update_camera_mode_label(mode_name: String) -> void:
	if _cam_toggle_btn == null:
		return
	if mode_name == "TV_BROADCAST":
		_cam_toggle_btn.text = "CAM: TV [V]"
	else:
		_cam_toggle_btn.text = "CAM: PRO [V]"


func update_weather_label(display_name: String) -> void:
	if _weather_menu_btn != null:
		_weather_menu_btn.text = "CLIMA: %s" % display_name


func update_active_player_indicator(
	jersey_num: int,
	player_name: String,
	stamina_ratio: float,
	is_exhausted: bool
) -> void:
	if _player_dorsal_label != null:
		_player_dorsal_label.text = "#%d" % jersey_num
	if _player_plate_label != null:
		_player_plate_label.text = player_name
	if _player_plate_bar_fill != null:
		var r: float = clampf(stamina_ratio, 0.0, 1.0)
		_player_plate_bar_fill.anchor_right = r
		if is_exhausted or r < 0.22:
			_player_plate_bar_fill.color = Color(1.0, 0.26, 0.24, 1.0)
		elif r < 0.48:
			_player_plate_bar_fill.color = Color(1.0, 0.80, 0.16, 1.0)
		else:
			_player_plate_bar_fill.color = Color(0.24, 0.94, 0.56, 1.0)


func set_active_shot_tag(tag_text: String, bg_color: Color = Color(0.92, 0.30, 0.10, 0.94)) -> void:
	if _player_shot_tag_panel == null or _player_shot_tag_label == null:
		return
	var clean: String = tag_text.strip_edges().to_upper()
	if clean.is_empty():
		_player_shot_tag_panel.visible = false
		return
	_player_shot_tag_label.text = clean
	var sb: StyleBoxFlat = _make_pill_style(bg_color, Color(1.0, 0.96, 0.82, 0.92), 5)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	_player_shot_tag_panel.add_theme_stylebox_override("panel", sb)
	_player_shot_tag_panel.visible = true


func set_intro_plate_visible(active: bool, subtitle_text: String = "NOCHE DE ESTADIO") -> void:
	_intro_active = active
	if _intro_plate_panel != null:
		_intro_plate_panel.visible = active
	if _intro_subtitle_label != null and not subtitle_text.is_empty():
		_intro_subtitle_label.text = "%s  •  PARTIDO 3v3" % subtitle_text
	if active:
		hide_event_banner()
		hide_card_plate()
	_refresh_gameplay_chrome_visibility()


func is_intro_plate_visible() -> bool:
	return _intro_active and (_intro_plate_panel != null and _intro_plate_panel.visible)


func play_replay_wipe(direction: String = "IN") -> void:
	if _wipe_root == null or _wipe_band == null:
		return
	_wipe_dir = direction
	_wipe_duration = 0.36 if direction == "IN" else 0.28
	_wipe_elapsed = 0.0
	_wipe_active = true
	if _wipe_label != null:
		_wipe_label.text = "FC REPLAY" if direction == "IN" else "EN VIVO"
	_wipe_root.visible = true


func set_replay_overlay_visible(active: bool, speed_scale: float = 0.35) -> void:
	_replay_active = active
	if _replay_badge_panel != null:
		_replay_badge_panel.visible = active
	if _replay_badge_label != null:
		_replay_badge_label.text = "REPLAY • %.1fx" % speed_scale
	if _skip_replay_btn != null:
		_skip_replay_btn.visible = active

	# Clean 100% TV Replay frame: keep ONLY "REPLAY • 0.4x", compact scoreboard, and "OMITIR"!
	_refresh_gameplay_chrome_visibility()
	if active:
		hide_event_banner()
		hide_card_plate()
		set_active_shot_tag("")
		set_penalty_hud_state(false, false)
		# Phase 4: the curved power gauge has no place in a clean FC replay frame.
		on_shot_gauge_charge_cancelled()


func is_replay_overlay_visible() -> bool:
	return _replay_active


func are_replay_chrome_overlays_clean() -> bool:
	if not _replay_active:
		return false
	var radar_off: bool = _tactical_radar == null or not _tactical_radar.visible
	var plate_off: bool = _player_plate_panel == null or not _player_plate_panel.visible
	var cam_off: bool = _cam_toggle_btn == null or not _cam_toggle_btn.visible
	var card_off: bool = _card_plate_panel == null or not _card_plate_panel.visible
	var badge_on: bool = _replay_badge_panel != null and _replay_badge_panel.visible
	var skip_on: bool = _skip_replay_btn != null and _skip_replay_btn.visible
	return radar_off and plate_off and cam_off and card_off and badge_on and skip_on


func set_use_external_menu_and_summary(enabled: bool) -> void:
	_use_external_menu_and_summary = enabled
	if enabled:
		if _main_menu_overlay != null:
			_main_menu_overlay.visible = false
		if _fulltime_overlay != null:
			_fulltime_overlay.visible = false
	_refresh_gameplay_chrome_visibility()


func set_external_summary_visible(summary_vis: bool) -> void:
	_external_summary_visible = summary_vis
	if summary_vis:
		hide_event_banner()
		hide_card_plate()
		set_penalty_hud_state(false, false)
	_refresh_gameplay_chrome_visibility()


func _refresh_gameplay_chrome_visibility() -> void:
	var in_live_match: bool = (_current_mode == "MATCH_3V3") and not _replay_active and not _intro_active
	var in_live_play: bool = (_current_mode == "MATCH_3V3" or _current_mode == "FREE_TRAINING") and not _replay_active and not _intro_active
	var ft_vis: bool = _external_summary_visible or (_fulltime_overlay != null and _fulltime_overlay.visible)
	if _scoreboard_panel != null:
		# Keep compact scoreboard during FC Replay alongside REPLAY badge & OMITIR!
		_scoreboard_panel.visible = (_current_mode == "MATCH_3V3") and not ft_vis and not _intro_active
		_scoreboard_panel.pivot_offset = Vector2(_scoreboard_panel.size.x * 0.5, 0.0)
		_scoreboard_panel.scale = Vector2(0.86, 0.86) if _replay_active else Vector2.ONE
	# Phase 4: the FC competition tag follows the scorebug visibility 1:1.
	if _scorebug_tag_label != null and _scoreboard_panel != null:
		_scorebug_tag_label.visible = _scoreboard_panel.visible
	if _tactical_radar != null:
		_tactical_radar.visible = in_live_match and not ft_vis
	if _cam_toggle_btn != null:
		_cam_toggle_btn.visible = in_live_play and not ft_vis
	if _player_plate_panel != null:
		_player_plate_panel.visible = in_live_play and not ft_vis
	if _shootout_panel != null and _current_mode != "PENALTY_SHOOTOUT":
		if ft_vis or _current_mode == "MENU":
			_shootout_panel.visible = false
	elif _shootout_panel != null and ft_vis:
		_shootout_panel.visible = false


func on_mode_changed(mode_name: String) -> void:
	_current_mode = mode_name
	_external_summary_visible = false
	if _main_menu_overlay != null:
		_main_menu_overlay.visible = (mode_name == "MENU") and not _use_external_menu_and_summary
	if _fulltime_overlay != null:
		_fulltime_overlay.visible = false
	if mode_name != "MATCH_3V3" and _event_banner != null:
		_event_banner.visible = false
		_event_banner_timer = 0.0
	if mode_name == "MENU" or mode_name == "FREE_TRAINING":
		hide_card_plate()
		set_shootout_board_visible(false)
		set_penalty_hud_state(false, false)
	elif mode_name == "PENALTY_SHOOTOUT":
		set_shootout_board_visible(true)
	# Phase 4: FC 27 scorebug slide-in on match start; reset + clean overlays otherwise.
	if mode_name == "MATCH_3V3":
		hide_goal_banner()
		if _scorebug_tag_label != null:
			_scorebug_tag_label.visible = true
		_scorebug_slide_in()
	else:
		hide_goal_banner()
		_scorebug_reset_position()
		if _scorebug_tag_label != null:
			_scorebug_tag_label.visible = (mode_name == "PENALTY_SHOOTOUT")
		if _shot_power_gauge != null:
			_shot_power_gauge.visible = false
		_gauge_fade_timer = 0.0
	_refresh_gameplay_chrome_visibility()


func on_score_changed(blue_score: int, red_score: int) -> void:
	if _blue_score_label != null:
		_blue_score_label.text = str(blue_score)
		_pop_score_label(_blue_score_label)
	if _red_score_label != null:
		_red_score_label.text = str(red_score)
		_pop_score_label(_red_score_label)


func _pop_score_label(lbl: Label) -> void:
	# Phase 4: crisp FC broadcast score "pop" punch on every goal.
	if lbl == null:
		return
	lbl.pivot_offset = lbl.size * 0.5
	lbl.scale = Vector2.ONE
	var tw: Tween = create_tween()
	tw.tween_property(lbl, "scale", Vector2(1.35, 1.35), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "scale", Vector2.ONE, 0.19).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func on_clock_updated(seconds_remaining: float) -> void:
	if _clock_label == null:
		return
	_clock_urgent = seconds_remaining <= 30.0
	var total_sec: int = maxi(0, int(ceil(seconds_remaining)))
	var mins: int = total_sec / 60
	var secs: int = total_sec % 60
	_clock_base_text = "%02d:%02d" % [mins, secs]
	_clock_label.text = _clock_base_text
	_clock_label.add_theme_color_override(
		"font_color",
		Color(1.0, 0.30, 0.24, 1.0) if _clock_urgent else Color(1.0, 0.88, 0.28, 1.0)
	)


func show_event_banner(title: String, subtitle: String, accent_color: Color = Color(1.0, 0.86, 0.22, 1.0)) -> void:
	if _event_banner == null or _replay_active:
		return
	var shootout_on: bool = (_shootout_panel != null and _shootout_panel.visible)
	_event_banner.offset_top = 94.0 if shootout_on else 76.0
	_event_banner.offset_bottom = 166.0 if shootout_on else 148.0
	if _event_title != null:
		_event_title.text = title
		_event_title.add_theme_color_override("font_color", accent_color)
	if _event_subtitle != null:
		_event_subtitle.text = subtitle
		_event_subtitle.visible = not subtitle.is_empty()
	_event_banner.visible = true
	_event_banner.modulate.a = 1.0
	_event_banner_timer = 1.85


func hide_event_banner() -> void:
	_event_banner_timer = 0.0
	if _event_banner != null:
		_event_banner.visible = false


func show_goal_banner(goal_id: String, speed_kmh: float, style_tag: String = "") -> void:
	# Phase 4: animated FC broadcast "GOOOL!" lower-third — persists through the Instant Replay.
	if _goal_banner_panel == null:
		return
	var is_blue: bool = (goal_id == "NorthGoal")
	var team_name: String = "AZUL FC" if is_blue else "ROJO FC"
	var team_accent: Color = Color(0.12, 0.38, 0.91, 1.0) if is_blue else Color(0.89, 0.23, 0.23, 1.0)
	var sb: StyleBoxFlat = _make_pill_style(Color(0.96, 0.78, 0.12, 0.96), team_accent, 10)
	sb.border_width_left = 10
	_goal_banner_panel.add_theme_stylebox_override("panel", sb)
	if _goal_banner_title != null:
		_goal_banner_title.text = "¡GOOOL!"
		_goal_banner_title.scale = Vector2(0.6, 0.6)
	if _goal_banner_sub != null:
		var clean_tag: String = style_tag.strip_edges().to_upper()
		var tag_txt: String = clean_tag if not clean_tag.is_empty() else "GOLAZO"
		_goal_banner_sub.text = "%s  •  %s  •  %.0f KM/H" % [team_name, tag_txt, maxf(speed_kmh, 1.0)]

	hide_event_banner()
	_goal_banner_panel.visible = true
	_goal_banner_panel.modulate.a = 1.0
	_goal_banner_panel.offset_left = -1280.0
	_goal_banner_panel.offset_right = -620.0
	var tw: Tween = create_tween()
	tw.tween_property(_goal_banner_panel, "offset_left", -330.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_goal_banner_panel, "offset_right", 330.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _goal_banner_title != null:
		var tw2: Tween = create_tween()
		tw2.tween_interval(0.10)
		tw2.tween_property(_goal_banner_title, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_goal_banner() -> void:
	if _goal_banner_panel == null or not _goal_banner_panel.visible:
		return
	var panel: PanelContainer = _goal_banner_panel
	var tw: Tween = create_tween()
	tw.tween_property(panel, "offset_left", 1380.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(panel, "offset_right", 2040.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: panel.visible = false)


func is_goal_banner_visible() -> bool:
	return _goal_banner_panel != null and _goal_banner_panel.visible


func trigger_strike_flash(power_ratio: float) -> void:
	# Phase 4: screen-edge orange vignette flash on powerful strikes (>= 75% power).
	if _vignette_material == null:
		return
	var p: float = clampf(power_ratio, 0.0, 1.0)
	if p < 0.75:
		return
	_strike_flash_strength = lerpf(0.30, 0.55, (p - 0.75) / 0.25)
	_vignette_material.set_shader_parameter("flash_color", Color(1.0, 0.45, 0.18, 1.0))
	_vignette_material.set_shader_parameter("flash_strength", _strike_flash_strength)
	_vignette_material.set_shader_parameter("vignette_strength", 0.28 + _strike_flash_strength * 0.22)


func get_strike_flash_strength() -> float:
	return _strike_flash_strength


func on_shot_gauge_charge_started() -> void:
	if _shot_power_gauge == null:
		return
	if _replay_active or _intro_active or _current_mode == "PENALTY_SHOOTOUT":
		return
	_gauge_fade_timer = 0.0
	_shot_power_gauge.set_power(0.0, true)
	_shot_power_gauge.visible = true


func on_shot_gauge_charge_updated(power_ratio: float) -> void:
	if _shot_power_gauge == null or not _shot_power_gauge.visible:
		return
	_shot_power_gauge.set_power(power_ratio, true)


func on_shot_gauge_shot_released(power_ratio: float) -> void:
	if _shot_power_gauge == null or not _shot_power_gauge.visible:
		return
	_shot_power_gauge.set_power(power_ratio, false)
	_gauge_fade_timer = 0.4


func on_shot_gauge_charge_cancelled() -> void:
	_gauge_fade_timer = 0.0
	if _shot_power_gauge != null:
		_shot_power_gauge.visible = false


func is_shot_power_gauge_visible() -> bool:
	return _shot_power_gauge != null and _shot_power_gauge.visible


func show_full_time(blue_score: int, red_score: int, stats: Dictionary) -> void:
	if _use_external_menu_and_summary:
		set_external_summary_visible(true)
		return
	if _fulltime_overlay == null:
		return
	hide_event_banner()
	hide_card_plate()
	set_penalty_hud_state(false, false)
	var headline: String = "EMPATE"
	var head_col: Color = Color(0.92, 0.95, 1.0, 1.0)
	if blue_score > red_score:
		headline = "¡VICTORIA AZUL!"
		head_col = Color(0.32, 0.78, 1.0, 1.0)
	elif red_score > blue_score:
		headline = "VICTORIA ROJA"
		head_col = Color(1.0, 0.36, 0.34, 1.0)

	if _ft_result_label != null:
		_ft_result_label.text = headline
		_ft_result_label.add_theme_color_override("font_color", head_col)
	if _ft_score_label != null:
		_ft_score_label.text = "AZUL  %d  -  %d  ROJO" % [blue_score, red_score]
	if _ft_stats_label != null:
		if bool(stats.get("is_shootout", false)):
			var b_dots: String = str(stats.get("blue_dots", ""))
			var r_dots: String = str(stats.get("red_dots", ""))
			_ft_stats_label.text = "TANDA DE PENALES   |   AZUL %s  •  ROJO %s" % [b_dots, r_dots]
		else:
			var bs: int = int(stats.get("blue_shots", 0))
			var rs: int = int(stats.get("red_shots", 0))
			var bsv: int = int(stats.get("blue_saves", 0))
			var rsv: int = int(stats.get("red_saves", 0))
			_ft_stats_label.text = "TIROS: %d - %d   |   ATAJADAS: %d - %d" % [bs, rs, bsv, rsv]

	_fulltime_overlay.visible = true
	_refresh_gameplay_chrome_visibility()
