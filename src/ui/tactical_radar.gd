class_name TacticalRadar
extends Control
## EA FC style semi-transparent 2D tactical pitch minimap showing real-time players, goalkeepers, active player halo, and ball.

const PITCH_HALF_W: float = 27.0 # World X in [-27, +27] -> Radar Y (top=-X West, bottom=+X East)
const PITCH_HALF_L: float = 42.0 # World Z in [-42, +42] -> Radar X (left=+Z SouthGoal, right=-Z NorthGoal)

@export var radar_padding: float = 8.0

var _user_player: PlayerController = null
var _ai_players: Array[FieldPlayerAI] = []
var _goalkeepers: Array[GoalkeeperAI] = []
var _ball: SoccerBall = null
var _pulse_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_tracked_entities(
	user_player: PlayerController,
	ai_players: Array[FieldPlayerAI],
	goalkeepers: Array[GoalkeeperAI],
	ball: SoccerBall
) -> void:
	_user_player = user_player
	_ai_players = ai_players
	_goalkeepers = goalkeepers
	_ball = ball


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_time += delta
	queue_redraw()


func _world_to_radar(world_pos: Vector3, field_rect: Rect2) -> Vector2:
	# Blue attacks South (+42) -> North (-42), mapped cleanly Left -> Right just like EA FC broadcast radar!
	var u: float = clampf((PITCH_HALF_L - world_pos.z) / (PITCH_HALF_L * 2.0), 0.0, 1.0)
	var v: float = clampf((world_pos.x + PITCH_HALF_W) / (PITCH_HALF_W * 2.0), 0.0, 1.0)
	return Vector2(
		field_rect.position.x + u * field_rect.size.x,
		field_rect.position.y + v * field_rect.size.y
	)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 24.0 or h < 24.0:
		return

	# Clean semi-transparent dark broadcast glass container
	var bg_rect: Rect2 = Rect2(Vector2.ZERO, size)
	draw_rect(bg_rect, Color(0.03, 0.06, 0.08, 0.56), true)
	draw_rect(bg_rect, Color(0.74, 0.88, 0.96, 0.24), false, 1.4)

	var pad: float = radar_padding
	var field_rect: Rect2 = Rect2(Vector2(pad, pad), Vector2(w - pad * 2.0, h - pad * 2.0))
	var fx: float = field_rect.position.x
	var fy: float = field_rect.position.y
	var fw: float = field_rect.size.x
	var fh: float = field_rect.size.y

	# Subtle emerald pitch tint with faint mower bands
	draw_rect(field_rect, Color(0.04, 0.16, 0.07, 0.44), true)
	var stripe_count: int = 8
	var stripe_w: float = fw / float(stripe_count)
	for i: int in range(stripe_count):
		if i % 2 == 0:
			draw_rect(Rect2(Vector2(fx + float(i) * stripe_w, fy), Vector2(stripe_w, fh)), Color(0.09, 0.26, 0.12, 0.16), true)

	# Faint white regulation pitch markings
	var line_col: Color = Color(0.92, 0.96, 0.98, 0.42)
	var mid_x: float = fx + fw * 0.5
	var mid_y: float = fy + fh * 0.5

	# Touchlines & goal lines
	draw_rect(field_rect, line_col, false, 1.2)
	# Halfway line
	draw_line(Vector2(mid_x, fy), Vector2(mid_x, fy + fh), line_col, 1.1)
	# Center circle & spot
	var circle_r: float = fh * (7.5 / (PITCH_HALF_W * 2.0))
	draw_arc(Vector2(mid_x, mid_y), circle_r, 0.0, TAU, 28, line_col, 1.1, true)
	draw_circle(Vector2(mid_x, mid_y), 1.8, line_col)

	# Penalty boxes (14m / 84m wide, 32m / 54m tall) & 6-yard boxes (5m / 84m, 15m / 54m)
	var pen_w: float = fw * (14.0 / 84.0)
	var pen_h: float = fh * (32.0 / 54.0)
	var six_w: float = fw * (5.0 / 84.0)
	var six_h: float = fh * (15.0 / 54.0)
	var goal_h: float = fh * (7.32 / 54.0)

	# South (left) penalty box & goal notch
	draw_rect(Rect2(Vector2(fx, mid_y - pen_h * 0.5), Vector2(pen_w, pen_h)), line_col, false, 1.1)
	draw_rect(Rect2(Vector2(fx, mid_y - six_h * 0.5), Vector2(six_w, six_h)), line_col, false, 1.0)
	draw_rect(Rect2(Vector2(fx - 3.5, mid_y - goal_h * 0.5), Vector2(3.5, goal_h)), Color(0.85, 0.92, 1.0, 0.65), false, 1.2)

	# North (right) penalty box & goal notch
	draw_rect(Rect2(Vector2(fx + fw - pen_w, mid_y - pen_h * 0.5), Vector2(pen_w, pen_h)), line_col, false, 1.1)
	draw_rect(Rect2(Vector2(fx + fw - six_w, mid_y - six_h * 0.5), Vector2(six_w, six_h)), line_col, false, 1.0)
	draw_rect(Rect2(Vector2(fx + fw, mid_y - goal_h * 0.5), Vector2(3.5, goal_h)), Color(0.85, 0.92, 1.0, 0.65), false, 1.2)

	# 1. Goalkeepers (distinct diamond markers)
	for gk: GoalkeeperAI in _goalkeepers:
		if gk == null or not is_instance_valid(gk) or not gk.visible:
			continue
		var p: Vector2 = _world_to_radar(gk.global_position, field_rect)
		var gk_col: Color = Color(0.98, 0.56, 0.14, 0.96) if gk.team_id == "RED" else Color(0.18, 0.90, 0.52, 0.96)
		var pts: PackedVector2Array = PackedVector2Array([
			p + Vector2(0.0, -4.4),
			p + Vector2(4.4, 0.0),
			p + Vector2(0.0, 4.4),
			p + Vector2(-4.4, 0.0),
		])
		draw_colored_polygon(pts, gk_col)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.05, 0.07, 0.10, 0.90), 1.0, true)

	# 2. AI Field Players (Blue teammates & Red opponents)
	for ai: FieldPlayerAI in _ai_players:
		if ai == null or not is_instance_valid(ai) or not ai.is_active():
			continue
		var p: Vector2 = _world_to_radar(ai.global_position, field_rect)
		var dot_col: Color = Color(0.95, 0.24, 0.28, 0.96) if ai.team_id == "RED" else Color(0.24, 0.62, 1.0, 0.96)
		draw_circle(p, 4.6, Color(0.04, 0.06, 0.10, 0.85))
		draw_circle(p, 3.6, dot_col)

	# 3. User-Controlled Blue Player (#10) with glowing halo & facing direction tick
	if _user_player != null and is_instance_valid(_user_player) and _user_player.visible:
		var up: Vector2 = _world_to_radar(_user_player.global_position, field_rect)
		var pulse_r: float = 6.8 + sin(_pulse_time * 5.2) * 1.0
		draw_arc(up, pulse_r, 0.0, TAU, 20, Color(1.0, 0.86, 0.24, 0.92), 1.7, true)
		draw_circle(up, 4.8, Color(0.04, 0.07, 0.12, 0.92))
		draw_circle(up, 3.9, Color(0.18, 0.72, 1.0, 1.0))
		var fdir: Vector3 = _user_player.get_facing_direction()
		# Map world facing (x, z) -> radar direction (-z, +x)
		var rdir: Vector2 = Vector2(-fdir.z, fdir.x)
		if rdir.length_squared() > 0.01:
			rdir = rdir.normalized()
			draw_line(up + rdir * 4.5, up + rdir * 8.6, Color(1.0, 0.92, 0.42, 0.95), 1.6, true)

	# 4. Soccer Ball (luminous yellow-white dot with halo so it pops immediately)
	if _ball != null and is_instance_valid(_ball) and _ball.visible:
		var bp: Vector2 = _world_to_radar(_ball.global_position, field_rect)
		draw_circle(bp, 5.2, Color(1.0, 0.92, 0.22, 0.34))
		draw_circle(bp, 3.2, Color(1.0, 0.96, 0.38, 1.0))
		draw_circle(bp, 2.0, Color(1.0, 1.0, 1.0, 1.0))
