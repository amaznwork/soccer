class_name RefereeAI
extends CharacterBody3D
## 3D on-pitch Mixamo match referee with black/yellow official kit (no dorsal), diagonal positioning (>= 4.5m from ball,
## clear of pass/shot lanes), tackle foul detection, momentum-aware Advantage Rule with DEFERRED yellow cards
## (Phase 4), 3D yellow/red cards in hand, and 3D whistle audio.

signal foul_called(
	fouled_team: String,
	foul_position: Vector3,
	is_penalty: bool,
	card_type: String,
	offender_team: String,
	offender_number: int
)
signal card_issued(card_type: String, offender_team: String, offender_number: int, reason_text: String)
signal advantage_started(benefiting_team: String, foul_position: Vector3)
signal advantage_recalled(benefiting_team: String, foul_position: Vector3)
signal advantage_completed(benefiting_team: String)

const GRAVITY: float = 24.0
const MIN_BALL_CLEARANCE_M: float = 4.65
const SAFE_LANE_CLEARANCE_M: float = 3.25
const CARD_HOLD_DURATION_SEC: float = 1.85
const PITCH_HALF_W: float = 27.0
const PITCH_HALF_L: float = 42.0
const PENALTY_BOX_HALF_W: float = 16.0
const PENALTY_BOX_LINE_Z: float = 28.0 # |Z| >= 28.0 inside 14m box (hl=42 - 14)

@export_range(3.5, 7.5, 0.1) var jog_speed: float = 5.4
@export_range(5.5, 9.0, 0.1) var sprint_speed: float = 7.4

@export_group("Advantage Rule (Phase 4)")
## How long the referee lets play flow after a foul before waiving it (momentum-aware).
@export_range(1.0, 3.5, 0.05) var advantage_duration_sec: float = 2.2
## A loose ball sprinting toward the opponent goal at this speed still counts as advantage.
@export_range(2.0, 8.0, 0.1) var advantage_momentum_min_mps: float = 4.5
## Fouled team keeps advantage if its nearest player beats the opponent's nearest by this margin.
@export_range(0.3, 2.5, 0.05) var advantage_teammate_closeness_m: float = 0.8
## Ball stepping back toward own goal by this much instantly recalls the foul.
@export_range(0.5, 3.0, 0.05) var advantage_recall_backstep_m: float = 1.0

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerAnimator = $PlayerAnimator as PlayerAnimator

var _ball: SoccerBall = null
var _user_player: PlayerController = null
var _ai_players: Array[FieldPlayerAI] = []
var _audio_manager: StadiumAudioManager = null

var _active: bool = true
var _replay_mode: bool = false
var _match_frozen: bool = false
var _state: String = "FOLLOW_PLAY" # FOLLOW_PLAY | SHOW_CARD | SET_PIECE_WATCH
var _facing_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _watch_position: Vector3 = Vector3(8.5, 0.0, -14.0)
var _watch_look_target: Vector3 = Vector3(0.0, 0.0, -24.0)

# 3D Card prop attached to RightHand BoneAttachment3D
var _card_mesh: MeshInstance3D = null
var _card_world_size: Vector3 = Vector3(0.098, 0.138, 0.005)
var _yellow_card_mat: StandardMaterial3D = null
var _red_card_mat: StandardMaterial3D = null
var _card_timer: float = 0.0
var _card_focus_node: Node3D = null
var _card_focus_pos: Vector3 = Vector3.ZERO

# Advantage rule (Phase 4: momentum-aware + deferred booking)
var _advantage_active: bool = false
var _advantage_timer: float = 0.0
var _pending_foul: Dictionary = {}
# Yellow card promised during a completed advantage — booked at the next natural stoppage.
var _deferred_card: Dictionary = {}
# Brief play-on gesture: referee leans toward the attack while waving play forward.
var _play_on_timer: float = 0.0
var _play_on_dir: Vector3 = Vector3.FORWARD

# Disciplinary ledger & telemetry
var _yellow_cards: Dictionary = {} # key "TEAM_NUM" -> int count
var _red_cards: Dictionary = {} # key "TEAM_NUM" -> bool
var _foul_cooldown: float = 0.0
var _fouls_called_count: int = 0
var _yellow_cards_total: int = 0
var _red_cards_total: int = 0
var _last_card_shown: String = "none" # "none" | "yellow" | "red"
var _ever_showed_card_mesh: bool = false
var _min_ball_dist_seen: float = 999.0


func _ready() -> void:
	add_to_group("referee")
	# Collide only with World floor so the official never deflects passes, shots, or players
	collision_layer = 0
	collision_mask = 1
	_apply_referee_kit_and_card_prop()


func _apply_referee_kit_and_card_prop() -> void:
	if _animator != null:
		_animator.is_goalkeeper = false
		_animator.apply_referee_appearance()
		_build_3d_card_prop()


func _build_3d_card_prop() -> void:
	if _card_mesh != null or _animator == null:
		return
	var hand_sock: BoneAttachment3D = _animator.get_right_hand_socket()
	if hand_sock == null:
		return

	# Scale card cleanly from armature units (armature scale ~0.010588 -> 1/scale ~94.4)
	# Real FIFA card dimensions: ~0.098m wide x 0.138m tall x 0.005m thick
	var arm: Node3D = get_node_or_null("VisualRoot/HumanModel/Armature") as Node3D
	var arm_scale: float = maxf(arm.scale.y if arm != null else 0.010588236, 0.001)
	var inv_s: float = 1.0 / arm_scale
	_card_world_size = Vector3(0.098, 0.138, 0.005)

	var box: BoxMesh = BoxMesh.new()
	box.size = _card_world_size * inv_s

	_yellow_card_mat = StandardMaterial3D.new()
	_yellow_card_mat.albedo_color = Color(1.0, 0.86, 0.06, 1.0)
	_yellow_card_mat.emission_enabled = true
	_yellow_card_mat.emission = Color(1.0, 0.84, 0.06)
	_yellow_card_mat.emission_energy_multiplier = 0.65
	_yellow_card_mat.roughness = 0.30

	_red_card_mat = StandardMaterial3D.new()
	_red_card_mat.albedo_color = Color(0.95, 0.10, 0.14, 1.0)
	_red_card_mat.emission_enabled = true
	_red_card_mat.emission = Color(0.96, 0.12, 0.14)
	_red_card_mat.emission_energy_multiplier = 0.70
	_red_card_mat.roughness = 0.30

	_card_mesh = MeshInstance3D.new()
	_card_mesh.name = "RefereeCard3D"
	_card_mesh.mesh = box
	_card_mesh.material_override = _yellow_card_mat
	_card_mesh.position = Vector3(0.0, 0.105 * inv_s, 0.024 * inv_s)
	_card_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_card_mesh.visible = false
	hand_sock.add_child(_card_mesh)


func set_references(
	ball: SoccerBall,
	user_player: PlayerController,
	ai_players: Array[FieldPlayerAI],
	audio_mgr: StadiumAudioManager
) -> void:
	_ball = ball
	_user_player = user_player
	_ai_players = ai_players
	_audio_manager = audio_mgr


func set_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	set_physics_process(enabled)
	if not enabled and _card_mesh != null:
		_card_mesh.visible = false


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if enabled:
		velocity = Vector3.ZERO
	if _animator != null:
		_animator.set_replay_mode(enabled)


func set_match_frozen(frozen: bool) -> void:
	_match_frozen = frozen
	if frozen:
		velocity = Vector3.ZERO


func reset_for_match() -> void:
	_yellow_cards.clear()
	_red_cards.clear()
	_foul_cooldown = 0.0
	_advantage_active = false
	_advantage_timer = 0.0
	_pending_foul.clear()
	_deferred_card.clear()
	_play_on_timer = 0.0
	_card_timer = 0.0
	_state = "FOLLOW_PLAY"
	if _card_mesh != null:
		_card_mesh.visible = false
	reset_to_position(Vector3(7.2, 0.0, 1.5), Vector3(-1.0, 0.0, -0.3))


func reset_to_position(world_pos: Vector3, face_dir: Vector3 = Vector3(-1.0, 0.0, 0.0)) -> void:
	global_position = Vector3(world_pos.x, 0.0, world_pos.z)
	velocity = Vector3.ZERO
	var flat: Vector3 = Vector3(face_dir.x, 0.0, face_dir.z)
	_facing_dir = flat.normalized() if flat.length_squared() > 0.001 else Vector3.FORWARD
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.force_idle_instant()
	force_update_transform()


func set_set_piece_watch(watch_pos: Vector3, look_target: Vector3) -> void:
	_state = "SET_PIECE_WATCH"
	_watch_position = Vector3(clampf(watch_pos.x, -25.0, 25.0), 0.0, clampf(watch_pos.z, -40.0, 40.0))
	_watch_look_target = look_target
	if _card_timer <= 0.0 and _card_mesh != null:
		_card_mesh.visible = false


func resume_open_play() -> void:
	_state = "FOLLOW_PLAY"
	_advantage_active = false
	_advantage_timer = 0.0
	_pending_foul.clear()
	_play_on_timer = 0.0
	if _card_timer <= 0.0 and _card_mesh != null:
		_card_mesh.visible = false


## Phase 4: MatchManager pushes the data-driven AIConfig advantage tuning onto this referee.
func apply_ai_config(cfg: AIConfig) -> void:
	advantage_duration_sec = cfg.ref_advantage_duration_sec
	advantage_momentum_min_mps = cfg.ref_advantage_momentum_min_mps
	advantage_teammate_closeness_m = cfg.ref_advantage_teammate_closeness_m
	advantage_recall_backstep_m = cfg.ref_advantage_recall_backstep_m


func get_animator() -> PlayerAnimator:
	return _animator


func get_skeleton_bone_count() -> int:
	return _animator.get_bone_count() if _animator != null else 0


func has_dorsal_hidden() -> bool:
	return _animator != null and not _animator.is_dorsal_visible()


func _physics_process(delta: float) -> void:
	if not _active or _replay_mode:
		return

	if _foul_cooldown > 0.0:
		_foul_cooldown = maxf(0.0, _foul_cooldown - delta)

	# 1. Monitor active 1.4s Advantage Rule window
	if _advantage_active:
		_update_advantage_rule(delta)

	# 2. Card hold countdown (keeps 3D yellow/red card proudly held aloft in right hand!)
	if _card_timer > 0.0:
		_card_timer = maxf(0.0, _card_timer - delta)
		_update_show_card_state(delta)
		if _card_timer <= 0.0:
			if _card_mesh != null:
				_card_mesh.visible = false
			if _animator != null:
				_animator.stop_referee_card()
			if _state == "SHOW_CARD":
				_state = "FOLLOW_PLAY"
		return

	if _match_frozen and _state == "FOLLOW_PLAY":
		velocity.x *= exp(-12.0 * delta)
		velocity.z *= exp(-12.0 * delta)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, jog_speed, sprint_speed, false, 0.0)
		return

	if _state == "SET_PIECE_WATCH":
		_update_set_piece_watch(delta)
		return

	_update_diagonal_positioning(delta)


func _update_diagonal_positioning(delta: float) -> void:
	if _ball == null:
		return

	var bpos: Vector3 = _ball.global_position
	var b_flat: Vector3 = Vector3(bpos.x, 0.0, bpos.z)
	var b_vel: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)

	# Classic referee diagonal: operate opposite the ball's lateral side with clear sightline to play
	var open_side_x: float = -7.2 if bpos.x >= 0.0 else 7.2
	var diag_bias_x: float = lerpf(open_side_x, clampf(-bpos.x * 0.42 + open_side_x * 0.55, -18.5, 18.5), 0.55)
	var trail_z: float = clampf(bpos.z + (5.2 if bpos.z < 0.0 else -5.2), -34.5, 34.5)
	var target: Vector3 = Vector3(diag_bias_x, 0.0, trail_z)

	# Enforce >= MIN_BALL_CLEARANCE_M (4.65m) distance from the ball at all times!
	var from_ball: Vector3 = target - b_flat
	from_ball.y = 0.0
	if from_ball.length() < MIN_BALL_CLEARANCE_M + 0.6:
		var push_d: Vector3 = from_ball.normalized() if from_ball.length_squared() > 0.01 else Vector3(1.0 if open_side_x >= 0.0 else -1.0, 0.0, 0.35).normalized()
		target = b_flat + push_d * (MIN_BALL_CLEARANCE_M + 0.85)

	# Keep strictly outside active ball-to-goal shooting lane & active pass ray
	var active_goal: Vector3 = Vector3(0.0, 0.0, -PITCH_HALF_L if bpos.z <= 0.0 else PITCH_HALF_L)
	target = _push_outside_corridor(target, b_flat, active_goal, SAFE_LANE_CLEARANCE_M)
	if b_vel.length() > 3.0:
		var pass_end: Vector3 = b_flat + b_vel.normalized() * 14.0
		target = _push_outside_corridor(target, b_flat, pass_end, SAFE_LANE_CLEARANCE_M)

	target.x = clampf(target.x, -23.5, 23.5)
	target.z = clampf(target.z, -37.5, 37.5)

	# Immediate proximity avoidance if ball suddenly rolls toward the referee
	var cur_from_ball: Vector3 = Vector3(global_position.x - bpos.x, 0.0, global_position.z - bpos.z)
	var cur_ball_dist: float = cur_from_ball.length()
	_min_ball_dist_seen = minf(_min_ball_dist_seen, cur_ball_dist)
	var urgent_evade: Vector3 = Vector3.ZERO
	if cur_ball_dist < MIN_BALL_CLEARANCE_M:
		var away: Vector3 = cur_from_ball.normalized() if cur_ball_dist > 0.05 else Vector3(1.0, 0.0, 0.0)
		urgent_evade = away * lerpf(6.5, 2.0, clampf(cur_ball_dist / MIN_BALL_CLEARANCE_M, 0.0, 1.0))

	var to_t: Vector3 = target - Vector3(global_position.x, 0.0, global_position.z)
	var dist_t: float = to_t.length()
	var desired_vel: Vector3 = urgent_evade
	var wants_sprint: bool = dist_t > 8.5 or cur_ball_dist < MIN_BALL_CLEARANCE_M
	if dist_t > 0.45:
		var max_s: float = sprint_speed if wants_sprint else jog_speed
		var slow_r: float = clampf(dist_t / 2.6, 0.25, 1.0)
		desired_vel += (to_t / dist_t) * (max_s * slow_r)
		if desired_vel.length() > sprint_speed:
			desired_vel = desired_vel.normalized() * sprint_speed

	var blend: float = 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if global_position.y < 0.0:
		global_position.y = 0.0

	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_spd: float = horiz_vel.length()
	var look_dir: Vector3 = Vector3(bpos.x - global_position.x, 0.0, bpos.z - global_position.z)
	if horiz_spd > 1.8:
		look_dir = horiz_vel
	# Phase 4 play-on gesture: while the advantage flows the referee faces the attack direction
	# and waves play forward instead of staring at the old foul spot.
	if _play_on_timer > 0.0:
		_play_on_timer = maxf(0.0, _play_on_timer - delta)
		look_dir = _play_on_dir
	if look_dir.length_squared() > 0.04:
		var cur_a: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a: float = atan2(look_dir.x, look_dir.z)
		var next_a: float = cur_a + wrapf(des_a - cur_a, -PI, PI) * (1.0 - exp(-9.0 * delta))
		_facing_dir = Vector3(sin(next_a), 0.0, cos(next_a)).normalized()

	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.update_locomotion(delta, horiz_spd, jog_speed, sprint_speed, wants_sprint and horiz_spd > jog_speed * 0.9, 0.0)


func _update_set_piece_watch(delta: float) -> void:
	var to_w: Vector3 = _watch_position - Vector3(global_position.x, 0.0, global_position.z)
	var dist_w: float = to_w.length()
	var desired_vel: Vector3 = Vector3.ZERO
	if dist_w > 0.35:
		desired_vel = (to_w / dist_w) * minf(jog_speed, dist_w * 3.8)
	var blend: float = 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if global_position.y < 0.0:
		global_position.y = 0.0

	var horiz_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
	var look_v: Vector3 = Vector3(_watch_look_target.x - global_position.x, 0.0, _watch_look_target.z - global_position.z)
	if look_v.length_squared() > 0.04:
		var cur_a: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a: float = atan2(look_v.x, look_v.z)
		var next_a: float = cur_a + wrapf(des_a - cur_a, -PI, PI) * (1.0 - exp(-8.5 * delta))
		_facing_dir = Vector3(sin(next_a), 0.0, cos(next_a)).normalized()
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.update_locomotion(delta, horiz_spd, jog_speed, sprint_speed, false, 0.0)


func _update_show_card_state(delta: float) -> void:
	velocity.x *= exp(-12.0 * delta)
	velocity.z *= exp(-12.0 * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if global_position.y < 0.0:
		global_position.y = 0.0

	var target_pt: Vector3 = _card_focus_node.global_position if (_card_focus_node != null and is_instance_valid(_card_focus_node)) else _card_focus_pos
	var to_off: Vector3 = Vector3(target_pt.x - global_position.x, 0.0, target_pt.z - global_position.z)
	if to_off.length_squared() > 0.04:
		var cur_a: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a: float = atan2(to_off.x, to_off.z)
		var next_a: float = cur_a + wrapf(des_a - cur_a, -PI, PI) * (1.0 - exp(-10.0 * delta))
		_facing_dir = Vector3(sin(next_a), 0.0, cos(next_a)).normalized()
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.update_locomotion(delta, 0.0, jog_speed, sprint_speed, false, 0.0)


func _push_outside_corridor(pt: Vector3, seg_a: Vector3, seg_b: Vector3, min_clearance: float) -> Vector3:
	var ab: Vector3 = Vector3(seg_b.x - seg_a.x, 0.0, seg_b.z - seg_a.z)
	var len_sq: float = ab.length_squared()
	if len_sq < 0.05:
		return pt
	var ap: Vector3 = Vector3(pt.x - seg_a.x, 0.0, pt.z - seg_a.z)
	var t: float = clampf(ap.dot(ab) / len_sq, 0.0, 1.0)
	var closest: Vector3 = seg_a + ab * t
	var diff: Vector3 = Vector3(pt.x - closest.x, 0.0, pt.z - closest.z)
	var d: float = diff.length()
	if d < min_clearance:
		var perp: Vector3 = diff.normalized() if d > 0.05 else Vector3(-ab.z, 0.0, ab.x).normalized()
		return closest + perp * (min_clearance + 0.35)
	return pt


# ==============================================================================
# FOUL EVALUATION, ADVANTAGE RULE (1.4s) & YELLOW/RED CARDS
# ==============================================================================

static func is_inside_defending_penalty_box(foul_pos: Vector3, defending_team: String) -> bool:
	# RED defends NorthGoal (Z = -42, box Z in [-42, -28]); BLUE defends SouthGoal (Z = +42, box Z in [28, 42])
	if absf(foul_pos.x) > PENALTY_BOX_HALF_W:
		return false
	if defending_team == "RED":
		return foul_pos.z <= -PENALTY_BOX_LINE_Z and foul_pos.z >= -PITCH_HALF_L - 0.5
	return foul_pos.z >= PENALTY_BOX_LINE_Z and foul_pos.z <= PITCH_HALF_L + 0.5


func evaluate_tackle_foul(
	offender_team: String,
	offender_number: int,
	offender_node: Node3D,
	victim_team: String,
	victim_node: Node3D,
	hit_ball_first: bool,
	tackle_dir: Vector3,
	victim_facing: Vector3,
	contact_pos: Vector3,
	is_slide: bool,
	allow_advantage: bool = true,
	forced_card: String = ""
) -> Dictionary:
	if not _active or _foul_cooldown > 0.0:
		return {"foul": false}

	var from_behind: bool = tackle_dir.normalized().dot(victim_facing.normalized()) > 0.35
	var is_foul: bool = (not hit_ball_first) or (is_slide and from_behind)
	if not is_foul:
		return {"foul": false}

	var is_penalty: bool = is_inside_defending_penalty_box(contact_pos, offender_team)
	var key: String = "%s_%d" % [offender_team, offender_number]
	var prior_yellows: int = int(_yellow_cards.get(key, 0))

	var card_type: String = forced_card.to_lower()
	if card_type.is_empty():
		var is_last_man: bool = _is_last_defender_dogso(offender_team, offender_node, contact_pos)
		if is_last_man and is_slide:
			card_type = "red"
		elif prior_yellows >= 1 and (is_slide or from_behind or is_penalty):
			card_type = "red"
		elif is_slide or from_behind or is_penalty:
			card_type = "yellow"
		else:
			card_type = "none"

	var reason: String = "FALTA POR DETRÁS" if from_behind else ("BARRIDA TEMERARIA" if is_slide else "FALTA TÁCTICA")
	if is_penalty:
		reason = "PENALTI EN EL ÁREA"
	elif card_type == "red" and prior_yellows >= 1:
		reason = "DOBLE AMARILLA"
	elif card_type == "red":
		reason = "ÚLTIMO HOMBRE"

	var foul_record: Dictionary = {
		"foul": true,
		"fouled_team": victim_team,
		"offender_team": offender_team,
		"offender_number": offender_number,
		"offender_node": offender_node,
		"victim_node": victim_node,
		"foul_pos": Vector3(clampf(contact_pos.x, -25.0, 25.0), 0.0, clampf(contact_pos.z, -40.5, 40.5)),
		"is_penalty": is_penalty,
		"card_type": card_type,
		"reason": reason,
		"key": key,
	}

	# Apply the momentum-aware Advantage Rule if the fouled team is still clearly on the front
	# foot (dribbling, loose ball racing toward the opponent goal, or nearest to the loose ball).
	if allow_advantage and not is_penalty and card_type != "red" and _team_has_attacking_momentum(victim_team):
		_advantage_active = true
		_advantage_timer = advantage_duration_sec
		_pending_foul = foul_record
		_foul_cooldown = 0.45
		# Play-on gesture: briefly lean toward the attacking direction while waving play forward.
		_play_on_timer = 0.85
		_play_on_dir = Vector3(
			0.0, 0.0, -1.0 if victim_team == "BLUE" else 1.0
		)
		advantage_started.emit(victim_team, foul_record["foul_pos"] as Vector3)
		return foul_record

	_commit_foul(foul_record)
	return foul_record


func _update_advantage_rule(delta: float) -> void:
	_advantage_timer = maxf(0.0, _advantage_timer - delta)
	var team_adv: String = str(_pending_foul.get("fouled_team", "BLUE"))
	var foul_pos: Vector3 = _pending_foul.get("foul_pos", Vector3.ZERO) as Vector3

	# Phase 4: the ball retreating toward the fouled team's own goal kills the advantage instantly.
	var own_goal_z: float = 42.0 if team_adv == "BLUE" else -42.0
	var ball_moved_back: bool = (
		_ball != null
		and absf(_ball.global_position.z - own_goal_z) < absf(foul_pos.z - own_goal_z) - advantage_recall_backstep_m
	)

	if (not _team_has_attacking_momentum(team_adv)) or ball_moved_back:
		# Fouled team lost momentum during the advantage window -> whistle & pull back to foul spot!
		var rec: Dictionary = _pending_foul.duplicate()
		_advantage_active = false
		_advantage_timer = 0.0
		_pending_foul.clear()
		advantage_recalled.emit(team_adv, rec.get("foul_pos", Vector3.ZERO) as Vector3)
		_commit_foul(rec)
		return

	if _advantage_timer <= 0.0:
		_advantage_active = false
		# Phase 4 deferred booking: the promised yellow is still shown at the next natural
		# stoppage (goal / restart / next foul) — exactly like real referees wave play on.
		if str(_pending_foul.get("card_type", "none")) == "yellow":
			_deferred_card = _pending_foul.duplicate()
		_pending_foul.clear()
		advantage_completed.emit(team_adv)


## Phase 4: called by MainController at every natural stoppage (goal, throw-in/corner/goal-kick
## restart, kickoff) so a yellow promised during a completed advantage is finally booked.
func notify_stoppage_reached() -> void:
	if _deferred_card.is_empty():
		return
	var rec: Dictionary = _deferred_card
	_deferred_card.clear()
	var offender_node: Node3D = rec.get("offender_node", null) as Node3D
	var foul_pos: Vector3 = rec.get("foul_pos", Vector3.ZERO) as Vector3
	var offender_team: String = str(rec.get("offender_team", "RED"))
	var offender_number: int = int(rec.get("offender_number", 4))
	var key: String = str(rec.get("key", "%s_%d" % [offender_team, offender_number]))
	var reason: String = str(rec.get("reason", "FALTA"))
	_apply_card_ledger(key, "yellow", offender_team, offender_number, offender_node, foul_pos, reason)
	_fouls_called_count += 1


func _commit_foul(rec: Dictionary) -> void:
	_foul_cooldown = 2.0
	_fouls_called_count += 1

	var fouled_team: String = str(rec.get("fouled_team", "BLUE"))
	var offender_team: String = str(rec.get("offender_team", "RED"))
	var offender_number: int = int(rec.get("offender_number", 4))
	var foul_pos: Vector3 = rec.get("foul_pos", Vector3.ZERO) as Vector3
	var is_penalty: bool = bool(rec.get("is_penalty", false))
	var card_type: String = str(rec.get("card_type", "none"))
	var reason: String = str(rec.get("reason", "FALTA"))
	var key: String = str(rec.get("key", "%s_%d" % [offender_team, offender_number]))
	var offender_node: Node3D = rec.get("offender_node", null) as Node3D

	# 1. Procedural 3D modulated referee whistle at the referee's world position
	if _audio_manager != null:
		_audio_manager.play_referee_whistle("penalty" if is_penalty else "foul", global_position)

	# 2. Show 3D Yellow or Red card in hand and update disciplinary ledger
	if card_type == "yellow" or card_type == "red":
		_apply_card_ledger(key, card_type, offender_team, offender_number, offender_node, foul_pos, reason)

	foul_called.emit(fouled_team, foul_pos, is_penalty, card_type, offender_team, offender_number)


## Phase 4 shared disciplinary booking path (used by live fouls AND deferred advantage cards).
func _apply_card_ledger(
	key: String,
	card_type: String,
	offender_team: String,
	offender_number: int,
	offender_node: Node3D,
	foul_pos: Vector3,
	reason: String
) -> void:
	if card_type == "yellow":
		_yellow_cards[key] = int(_yellow_cards.get(key, 0)) + 1
		_yellow_cards_total += 1
	else:
		_red_cards[key] = true
		_red_cards_total += 1
	_last_card_shown = card_type
	show_card_3d(card_type, offender_node, foul_pos, CARD_HOLD_DURATION_SEC)
	card_issued.emit(card_type, offender_team, offender_number, reason)


func show_card_3d(card_type: String, focus_node: Node3D = null, fallback_pos: Vector3 = Vector3.ZERO, hold_sec: float = CARD_HOLD_DURATION_SEC) -> void:
	if _card_mesh == null:
		_build_3d_card_prop()
	_state = "SHOW_CARD"
	_card_timer = maxf(hold_sec, 0.85)
	_card_focus_node = focus_node
	_card_focus_pos = fallback_pos
	_last_card_shown = card_type.to_lower()

	if _card_mesh != null:
		_card_mesh.material_override = _red_card_mat if _last_card_shown == "red" else _yellow_card_mat
		_card_mesh.visible = true
		_ever_showed_card_mesh = true
	if _animator != null:
		_animator.trigger_referee_card(_card_timer)


func _does_team_hold_clear_possession(team_id: String) -> bool:
	if team_id == "BLUE":
		if _user_player != null and is_instance_valid(_user_player) and _user_player.is_dribbling():
			return true
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == team_id and ai.is_dribbling():
			return true
	return false


## Phase 4: momentum-aware advantage evaluation. The fouled team keeps the advantage alive if it
## is dribbling, OR the loose ball is racing toward the opponent goal, OR its nearest player is
## clearly closer to the loose ball than any opponent's.
func _team_has_attacking_momentum(team_id: String) -> bool:
	if _does_team_hold_clear_possession(team_id):
		return true
	if _ball == null:
		return false

	# Loose ball sprinting toward the opponent goal still favours the fouled team.
	var attack_z_sign: float = -1.0 if team_id == "BLUE" else 1.0
	if _ball.linear_velocity.z * attack_z_sign > advantage_momentum_min_mps:
		return true

	# Fouled team's nearest player clearly beats the opponent's nearest to the loose ball.
	var opp_id: String = "RED" if team_id == "BLUE" else "BLUE"
	var my_best: float = _closest_player_dist_to_ball(team_id)
	var opp_best: float = _closest_player_dist_to_ball(opp_id)
	return my_best + advantage_teammate_closeness_m < opp_best


func _closest_player_dist_to_ball(team_id: String) -> float:
	var best: float = 999.0
	if team_id == "BLUE" and _user_player != null and is_instance_valid(_user_player):
		best = _user_player.global_position.distance_to(_ball.global_position)
	for ai: FieldPlayerAI in _ai_players:
		if is_instance_valid(ai) and ai.is_active() and ai.team_id == team_id:
			best = minf(best, ai.global_position.distance_to(_ball.global_position))
	return best


func _is_last_defender_dogso(defending_team: String, offender_node: Node3D, foul_pos: Vector3) -> bool:
	var defend_goal_z: float = -PITCH_HALF_L if defending_team == "RED" else PITCH_HALF_L
	var attacker_dist_to_goal: float = absf(foul_pos.z - defend_goal_z)
	if attacker_dist_to_goal > 24.0:
		return false
	for ai: FieldPlayerAI in _ai_players:
		if not is_instance_valid(ai) or not ai.is_active() or ai.team_id != defending_team or ai == offender_node:
			continue
		if absf(ai.global_position.z - defend_goal_z) < attacker_dist_to_goal - 1.2:
			return false
	return true


# ==============================================================================
# TELEMETRY & INSPECTION GETTERS
# ==============================================================================

func get_last_card_shown() -> String:
	return _last_card_shown


func is_card_mesh_visible() -> bool:
	return _card_mesh != null and _card_mesh.visible


func was_card_mesh_shown() -> bool:
	return _ever_showed_card_mesh


func get_yellow_cards_total() -> int:
	return _yellow_cards_total


func get_red_cards_total() -> int:
	return _red_cards_total


func get_fouls_called_count() -> int:
	return _fouls_called_count


func get_min_ball_distance_m() -> float:
	return _min_ball_dist_seen


func is_advantage_active() -> bool:
	return _advantage_active


func get_card_world_size() -> Vector3:
	return _card_world_size


func is_card_scale_realistic() -> bool:
	return (
		_card_world_size.x >= 0.08 and _card_world_size.x <= 0.12
		and _card_world_size.y >= 0.11 and _card_world_size.y <= 0.16
	)
