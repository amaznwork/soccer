class_name MatchSummaryOverlay
extends CanvasLayer
## Broadcast TV Post-Match Summary Plate displaying final score and real tracked match stats
## (POSESIÓN %, TIROS A PUERTA, PASES COMPLETADOS, FALTAS / TARJETAS) plus REVANCHA & MENÚ PRINCIPAL.

signal rematch_pressed()
signal main_menu_pressed()

var _backdrop: ColorRect = null
var _headline_lbl: Label = null
var _score_lbl: Label = null
var _subtitle_lbl: Label = null
var _stats_vbox: VBoxContainer = null
var _rematch_btn: Button = null
var _menu_btn: Button = null
var _visible_flag: bool = false
var _last_stats: Dictionary = {}


func _ready() -> void:
	layer = 21
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("match_summary_overlay")
	_build_ui()
	hide_summary()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.name = "SummaryBackdrop"
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.015, 0.028, 0.072, 0.78)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	var card: PanelContainer = PanelContainer.new()
	card.name = "BroadcastSummaryPlate"
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -335.0
	card.offset_right = 335.0
	card.offset_top = -238.0
	card.offset_bottom = 242.0
	card.add_theme_stylebox_override("panel", _make_style(Color(0.03, 0.055, 0.125, 0.96), Color(1.0, 0.84, 0.24, 0.95), 16))
	_backdrop.add_child(card)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 28)
	m.add_theme_constant_override("margin_right", 28)
	m.add_theme_constant_override("margin_top", 22)
	m.add_theme_constant_override("margin_bottom", 22)
	card.add_child(m)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	m.add_child(vb)

	var league_lbl: Label = Label.new()
	league_lbl.text = "FC PRO  •  ESTADÍSTICAS OFICIALES DEL PARTIDO"
	league_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	league_lbl.add_theme_font_size_override("font_size", 12)
	league_lbl.add_theme_color_override("font_color", Color(0.56, 0.88, 1.0, 0.92))
	vb.add_child(league_lbl)

	_headline_lbl = Label.new()
	_headline_lbl.text = "FINAL DEL PARTIDO"
	_headline_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_headline_lbl.add_theme_font_size_override("font_size", 32)
	_headline_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	vb.add_child(_headline_lbl)

	_score_lbl = Label.new()
	_score_lbl.text = "AZUL FC   0  -  0   ROJO FC"
	_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_lbl.add_theme_font_size_override("font_size", 28)
	_score_lbl.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))
	vb.add_child(_score_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.text = ""
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_lbl.add_theme_font_size_override("font_size", 13)
	_subtitle_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34, 0.95))
	_subtitle_lbl.visible = false
	vb.add_child(_subtitle_lbl)

	var div: ColorRect = ColorRect.new()
	div.custom_minimum_size = Vector2(0.0, 2.0)
	div.color = Color(0.32, 0.78, 1.0, 0.40)
	vb.add_child(div)

	_stats_vbox = VBoxContainer.new()
	_stats_vbox.name = "StatsRows"
	_stats_vbox.add_theme_constant_override("separation", 10)
	vb.add_child(_stats_vbox)

	var btn_spacer: Control = Control.new()
	btn_spacer.custom_minimum_size = Vector2(0.0, 6.0)
	vb.add_child(btn_spacer)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)

	_rematch_btn = _make_action_button("REVANCHA", Color(0.08, 0.42, 0.88, 0.96), Color(1.0, 0.86, 0.24, 1.0))
	_rematch_btn.name = "RematchButton"
	_rematch_btn.pressed.connect(func() -> void: rematch_pressed.emit())
	btn_row.add_child(_rematch_btn)

	_menu_btn = _make_action_button("MENÚ PRINCIPAL", Color(0.08, 0.14, 0.26, 0.94), Color(0.45, 0.80, 1.0, 0.92))
	_menu_btn.name = "MainMenuButton"
	_menu_btn.pressed.connect(func() -> void: main_menu_pressed.emit())
	btn_row.add_child(_menu_btn)


func show_summary(blue_score: int, red_score: int, stats: Dictionary) -> void:
	_last_stats = stats.duplicate(true)
	_visible_flag = true
	if _backdrop != null:
		_backdrop.visible = true

	var headline: String = "EMPATE"
	var head_col: Color = Color(0.92, 0.96, 1.0, 1.0)
	if blue_score > red_score:
		headline = "¡VICTORIA AZUL FC!"
		head_col = Color(0.32, 0.82, 1.0, 1.0)
	elif red_score > blue_score:
		headline = "VICTORIA ROJO FC"
		head_col = Color(1.0, 0.40, 0.36, 1.0)

	if _headline_lbl != null:
		_headline_lbl.text = headline
		_headline_lbl.add_theme_color_override("font_color", head_col)
	if _score_lbl != null:
		_score_lbl.text = "AZUL FC   %d  -  %d   ROJO FC" % [blue_score, red_score]

	var is_shootout: bool = bool(stats.get("is_shootout", false))
	if _subtitle_lbl != null:
		if is_shootout:
			var bd: String = str(stats.get("blue_dots", ""))
			var rd: String = str(stats.get("red_dots", ""))
			_subtitle_lbl.text = "TANDA DE PENALES  •  AZUL %s  |  ROJO %s" % [bd, rd]
			_subtitle_lbl.visible = true
		else:
			_subtitle_lbl.visible = false

	_rebuild_stat_rows(stats)


func _rebuild_stat_rows(stats: Dictionary) -> void:
	if _stats_vbox == null:
		return
	for ch: Node in _stats_vbox.get_children():
		ch.queue_free()

	var blue_pos: int = int(stats.get("blue_possession_pct", 50))
	var red_pos: int = int(stats.get("red_possession_pct", 100 - blue_pos))
	var blue_shots: int = int(stats.get("blue_shots", 0))
	var red_shots: int = int(stats.get("red_shots", 0))
	var blue_passes: int = int(stats.get("blue_passes", 0))
	var red_passes: int = int(stats.get("red_passes", 0))
	var blue_fouls: int = int(stats.get("blue_fouls", 0))
	var red_fouls: int = int(stats.get("red_fouls", 0))
	var blue_cards: int = int(stats.get("blue_yellows", 0)) + int(stats.get("blue_reds", 0))
	var red_cards: int = int(stats.get("red_yellows", 0)) + int(stats.get("red_reds", 0))

	_add_stat_row("POSESIÓN", "%d%%" % blue_pos, "%d%%" % red_pos, float(blue_pos), float(red_pos))
	_add_stat_row("TIROS A PUERTA", str(blue_shots), str(red_shots), float(blue_shots), float(red_shots))
	_add_stat_row("PASES COMPLETADOS", str(blue_passes), str(red_passes), float(blue_passes), float(red_passes))
	_add_stat_row(
		"FALTAS / TARJETAS",
		"%d / %d" % [blue_fouls, blue_cards],
		"%d / %d" % [red_fouls, red_cards],
		float(blue_fouls + blue_cards),
		float(red_fouls + red_cards)
	)


func _add_stat_row(title_txt: String, blue_txt: String, red_txt: String, blue_val: float, red_val: float) -> void:
	var row_box: VBoxContainer = VBoxContainer.new()
	row_box.add_theme_constant_override("separation", 4)
	_stats_vbox.add_child(row_box)

	var top: HBoxContainer = HBoxContainer.new()
	row_box.add_child(top)

	var b_lbl: Label = Label.new()
	b_lbl.text = blue_txt
	b_lbl.custom_minimum_size = Vector2(90.0, 0.0)
	b_lbl.add_theme_font_size_override("font_size", 16)
	b_lbl.add_theme_color_override("font_color", Color(0.36, 0.84, 1.0, 1.0))
	top.add_child(b_lbl)

	var t_lbl: Label = Label.new()
	t_lbl.text = title_txt
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t_lbl.add_theme_font_size_override("font_size", 13)
	t_lbl.add_theme_color_override("font_color", Color(0.86, 0.90, 0.98, 0.94))
	top.add_child(t_lbl)

	var r_lbl: Label = Label.new()
	r_lbl.text = red_txt
	r_lbl.custom_minimum_size = Vector2(90.0, 0.0)
	r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r_lbl.add_theme_font_size_override("font_size", 16)
	r_lbl.add_theme_color_override("font_color", Color(1.0, 0.44, 0.40, 1.0))
	top.add_child(r_lbl)

	var bar_bg: ColorRect = ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(0.0, 8.0)
	bar_bg.color = Color(0.08, 0.12, 0.22, 0.92)
	row_box.add_child(bar_bg)

	var total: float = blue_val + red_val
	var b_ratio: float = 0.5 if total <= 0.001 else clampf(blue_val / total, 0.08, 0.92)

	var b_fill: ColorRect = ColorRect.new()
	b_fill.anchor_left = 0.0
	b_fill.anchor_top = 0.0
	b_fill.anchor_bottom = 1.0
	b_fill.anchor_right = b_ratio
	b_fill.color = Color(0.20, 0.72, 1.0, 0.96)
	bar_bg.add_child(b_fill)

	var r_fill: ColorRect = ColorRect.new()
	r_fill.anchor_left = b_ratio
	r_fill.anchor_top = 0.0
	r_fill.anchor_bottom = 1.0
	r_fill.anchor_right = 1.0
	r_fill.color = Color(0.96, 0.30, 0.28, 0.96)
	bar_bg.add_child(r_fill)


func hide_summary() -> void:
	_visible_flag = false
	if _backdrop != null:
		_backdrop.visible = false


func is_summary_visible() -> bool:
	return _visible_flag and _backdrop != null and _backdrop.visible


func get_last_stats() -> Dictionary:
	return _last_stats.duplicate(true)


func _make_action_button(txt: String, bg: Color, border: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(220.0, 48.0)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0, 1.0))
	btn.add_theme_stylebox_override("normal", _make_style(bg, border, 11))
	btn.add_theme_stylebox_override("hover", _make_style(bg.lightened(0.14), Color(1.0, 0.95, 0.55, 1.0), 11))
	btn.add_theme_stylebox_override("pressed", _make_style(border, Color(1.0, 1.0, 1.0, 1.0), 11))
	return btn


func _make_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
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
