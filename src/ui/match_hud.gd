class_name MatchHUD
extends CanvasLayer
## Broadcast TV scoreboard, dynamic match banners (¡ATAJADA!/SAQUE INICIAL), cinematic Main Menu, and Full-Time summary overlay.

signal play_match_3v3_pressed()
signal play_free_training_pressed()
signal rematch_pressed()
signal return_to_menu_pressed()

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


func _ready() -> void:
	if _match_3v3_btn != null:
		_match_3v3_btn.pressed.connect(func() -> void: play_match_3v3_pressed.emit())
	if _free_train_btn != null:
		_free_train_btn.pressed.connect(func() -> void: play_free_training_pressed.emit())
	if _rematch_btn != null:
		_rematch_btn.pressed.connect(func() -> void: rematch_pressed.emit())
	if _menu_btn != null:
		_menu_btn.pressed.connect(func() -> void: return_to_menu_pressed.emit())

	if _scoreboard_panel != null:
		_scoreboard_panel.visible = false
	if _event_banner != null:
		_event_banner.visible = false
	if _main_menu_overlay != null:
		_main_menu_overlay.visible = false
	if _fulltime_overlay != null:
		_fulltime_overlay.visible = false


func _process(delta: float) -> void:
	if _event_banner_timer > 0.0 and _event_banner != null:
		_event_banner_timer = maxf(0.0, _event_banner_timer - delta)
		if _event_banner_timer <= 0.0:
			_event_banner.visible = false
		elif _event_banner_timer < 0.45:
			_event_banner.modulate.a = clampf(_event_banner_timer / 0.45, 0.0, 1.0)
		else:
			_event_banner.modulate.a = 1.0


func on_mode_changed(mode_name: String) -> void:
	if _main_menu_overlay != null:
		_main_menu_overlay.visible = (mode_name == "MENU")
	if _scoreboard_panel != null:
		_scoreboard_panel.visible = (mode_name == "MATCH_3V3")
	if _fulltime_overlay != null:
		_fulltime_overlay.visible = false
	if mode_name != "MATCH_3V3" and _event_banner != null:
		_event_banner.visible = false
		_event_banner_timer = 0.0


func on_score_changed(blue_score: int, red_score: int) -> void:
	if _blue_score_label != null:
		_blue_score_label.text = str(blue_score)
	if _red_score_label != null:
		_red_score_label.text = str(red_score)


func on_clock_updated(seconds_remaining: float) -> void:
	if _clock_label == null:
		return
	var total_sec: int = maxi(0, int(ceil(seconds_remaining)))
	var mins: int = total_sec / 60
	var secs: int = total_sec % 60
	_clock_label.text = "%02d:%02d" % [mins, secs]


func show_event_banner(title: String, subtitle: String, accent_color: Color = Color(1.0, 0.86, 0.22, 1.0)) -> void:
	if _event_banner == null:
		return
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


func show_full_time(blue_score: int, red_score: int, stats: Dictionary) -> void:
	if _fulltime_overlay == null:
		return
	hide_event_banner()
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
		var bs: int = int(stats.get("blue_shots", 0))
		var rs: int = int(stats.get("red_shots", 0))
		var bsv: int = int(stats.get("blue_saves", 0))
		var rsv: int = int(stats.get("red_saves", 0))
		_ft_stats_label.text = "TIROS: %d - %d   |   ATAJADAS: %d - %d" % [bs, rs, bsv, rsv]

	_fulltime_overlay.visible = true
