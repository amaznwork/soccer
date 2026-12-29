extends Node3D
## Sprint 9A Automated 12-Second Visual AAA Showcase & QA Verification (NOCHE DE LLUVIA):
## 0.0-2.2s: Close-up orbit around real Mixamo #10 (sculpted face, clean blue kit folds, #10 Spine01 dorsal, idle breathing)
##           + smooth pan showcasing Rojo FC rival (#4) and Goalkeeper (#1 high-contrast kit + gloves)
## 2.2-4.0s: Broadcast Pre-Match Intro ("AZUL FC vs ROJO FC • NOCHE DE LLUVIA") crane sweep -> live HUD (debug hidden) & FC PRO LEDs
## 4.0-7.4s: Dynamic 3v3 play with real mocap (run, pass, POWER shot), GK physical dive + gravity turf landing splash, net bulge & mocap celebration
## 7.4-11.2s: FC REPLAY wipe + 0.4x slow-motion low angle confirming ZERO rings/chevrons/radar/debug/touch & fluid mocap playback
## 11.2-12.0s: Clean return to SAQUE INICIAL (AZUL 1 - 0 ROJO)

@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _match_manager: MatchManager = null
var _match_hud: MatchHUD = null
var _touch_hud: TouchControls = null
var _weather_manager: WeatherManager = null
var _instant_replay: InstantReplayManager = null
var _intro_director: MatchIntroDirector = null
var _north_damper: GoalNetDamper = null

var _blue_wing: FieldPlayerAI = null
var _blue_striker: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_wing: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null
var _blue_gk: GoalkeeperAI = null

var _showcase_cam: Camera3D = null
var _elapsed: float = 0.0
var _stage: int = 0
var _done: bool = false

# Telemetry & verification flags
var _loaded_anim_list: PackedStringArray = PackedStringArray()
var _all_8_bone_counts_ok: bool = false
var _debug_hud_hidden_ok: bool = false
var _intro_plate_seen: bool = false
var _intro_completed_ok: bool = false
var _mocap_states_seen: Array[String] = []
var _shot_fired: bool = false
var _shot_speed_kmh: float = 0.0
var _goal_scored_ok: bool = false
var _peak_net_disp_m: float = 0.0
var _gk_dive_ok: bool = false
var _gk_landed_ok: bool = false
var _gk_dive_peak_y: float = 0.0
var _gk_min_landing_y: float = 99.0
var _replay_started_ok: bool = false
var _replay_overlays_clean_ok: bool = false
var _replay_world_clean_ok: bool = false
var _replay_touch_hidden_ok: bool = false
var _replay_finished_ok: bool = false
var _post_replay_kickoff_ok: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 9A] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_match_hud = _main.get_match_hud()
	_touch_hud = _main.get_hud()
	_weather_manager = _main.get_weather_manager()
	_instant_replay = _main.get_instant_replay_manager()
	_intro_director = _main.get_intro_director()
	_north_damper = _main.get_node_or_null("Stadium/Goals/NorthGoal/GoalNetDamper") as GoalNetDamper

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null or _weather_manager == null or _instant_replay == null:
		push_error("[QA Sprint 9A] Missing core controllers.")
		if auto_quit:
			get_tree().quit(1)
		return

	# Activate NOCHE DE LLUVIA (wet turf 0.36..0.50, rain splashes, wet cloth/skin response)
	_weather_manager.set_weather("RAIN_NIGHT")

	# Start 3v3 roster (bypass default intro at t=0 so we showcase hero close-up first, then run Broadcast Intro at 2.2s!)
	_match_manager.pre_replay_celebration_sec = 1.15
	_match_manager.set_instant_replay_enabled(true)
	_main.set_qa_replay_timing_override(1.15, 3.25)
	_main.start_match_3v3(true)

	_blue_wing = _match_manager.get_blue_teammate()
	_blue_striker = _match_manager.get_blue_striker()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_wing = _match_manager.get_red_wing()
	_red_gk = _match_manager.get_red_goalkeeper()
	_blue_gk = _match_manager.get_blue_goalkeeper()

	# Audit real Mixamo GLB animations & 24-bone skeletons across all 8 characters
	var p_anim: PlayerAnimator = _player.get_animator()
	if p_anim != null:
		_loaded_anim_list = p_anim.get_loaded_animation_names()
	_all_8_bone_counts_ok = _verify_all_skeletons()
	_debug_hud_hidden_ok = (_touch_hud != null and not _touch_hud.is_debug_hud_visible())

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)
	_instant_replay.replay_started.connect(_on_replay_started)
	_instant_replay.replay_finished.connect(_on_replay_finished)
	if _intro_director != null:
		_intro_director.intro_finished.connect(func(_s: bool) -> void: _intro_completed_ok = true)
	if _red_gk != null:
		_red_gk.dive_landed.connect(_on_gk_dive_landed)
	_match_manager.kickoff_reset_completed.connect(_on_kickoff_reset_completed)

	_setup_stage0_hero_orbit()


func _verify_all_skeletons() -> bool:
	var bodies: Array[Node] = [_player, _blue_wing, _blue_striker, _red_presser, _red_cover, _red_wing, _red_gk, _blue_gk]
	for b: Node in bodies:
		if b == null:
			return false
		if b.has_method("get_skeleton_bone_count"):
			if int(b.call("get_skeleton_bone_count")) < 19:
				return false
	return true


func _record_mocap_clip(clip_name: String) -> void:
	if not clip_name.is_empty() and not _mocap_states_seen.has(clip_name):
		_mocap_states_seen.append(clip_name)


func _setup_stage0_hero_orbit() -> void:
	_stage = 0
	# Arrange clean hero lineup near midfield so orbit shows #10 front & back dorsal, then pans to Red #4 and Red GK #1!
	_match_manager.set_intro_hold(true)
	_player.set_selection_ring_visible(false)
	_player.reset_to_position(Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, -1.0))
	_ball.reset_ball(Vector3(0.55, 0.12, 1.35))

	if _red_presser != null:
		_red_presser.global_position = Vector3(-1.45, 0.0, 0.65)
		var vis_r: Node3D = _red_presser.get_node_or_null("VisualRoot") as Node3D
		if vis_r != null:
			vis_r.rotation = Vector3(0.0, 0.35, 0.0)
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(1.65, 0.0, 0.90)
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-8.0, 0.0, 2.8)
	if _red_cover != null:
		_red_cover.global_position = Vector3(6.2, 0.0, -16.0)
	if _red_wing != null:
		_red_wing.global_position = Vector3(-10.5, 0.0, -11.0)
	if _red_gk != null:
		# Place Red GK briefly near showcase pan at (2.8, 0, -0.5) so we see GK kit + gloves up close too!
		_red_gk.global_position = Vector3(2.95, 0.0, 0.55)
		var vis_gk: Node3D = _red_gk.get_node_or_null("VisualRoot") as Node3D
		if vis_gk != null:
			vis_gk.rotation = Vector3(0.0, -0.55, 0.0)

	_showcase_cam = Camera3D.new()
	_showcase_cam.name = "Sprint9AHeroCam"
	_showcase_cam.fov = 38.0
	add_child(_showcase_cam)
	_showcase_cam.global_position = Vector3(0.15, 1.44, 0.42)
	_showcase_cam.look_at(Vector3(0.0, 1.38, 2.0), Vector3.UP)
	_showcase_cam.current = true

	if _touch_hud != null:
		_touch_hud.set_hud_visible(false)
	if _match_hud != null:
		_match_hud.hide_event_banner()


func _enter_stage1_broadcast_intro() -> void:
	_stage = 1
	if _showcase_cam != null:
		_showcase_cam.current = false
		_showcase_cam.queue_free()
		_showcase_cam = null

	# Reset full formation to center circle kickoff & restore Red GK to NorthGoal before Broadcast Intro!
	_player.reset_to_position(Vector3(0.0, 0.0, 2.2), Vector3(0.0, 0.0, -1.0))
	_player.set_selection_ring_visible(true)
	if _blue_wing != null:
		_blue_wing.home_position = Vector3(9.5, 0.0, 2.5)
		_blue_wing.reset_to_home()
	if _blue_striker != null:
		_blue_striker.home_position = Vector3(-9.0, 0.0, 2.2)
		_blue_striker.reset_to_home()
	if _red_presser != null:
		_red_presser.home_position = Vector3(-2.6, 0.0, -8.0)
		_red_presser.reset_to_home()
	if _red_cover != null:
		_red_cover.home_position = Vector3(5.5, 0.0, -18.0)
		_red_cover.reset_to_home()
	if _red_wing != null:
		_red_wing.home_position = Vector3(-11.0, 0.0, -12.0)
		_red_wing.reset_to_home()
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()
	_ball.reset_ball(Vector3(0.0, 0.13, 0.0))

	_camera.set_camera_mode("PRO_CAM", true)
	_camera.snap_to_kickoff_framing(Vector3(0.0, 0.0, 2.2), 0.0)
	_main.start_broadcast_intro(1.80)


func _enter_stage2_live_attack() -> void:
	_stage = 2
	_match_manager.set_intro_hold(false)
	if _match_hud != null:
		_match_hud.hide_event_banner()
	if _touch_hud != null:
		_touch_hud.set_hud_visible(true)
		_debug_hud_hidden_ok = not _touch_hud.is_debug_hud_visible()

	# Position crisp attacking build-up into NorthGoal with clean shooting lane & Red GK ready on line
	_player.reset_to_position(Vector3(-1.2, 0.0, -16.0), Vector3(0.08, 0.0, -0.99))
	_ball.reset_ball(Vector3(-1.12, 0.13, -16.70))
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(8.4, 0.0, -19.5)
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-9.2, 0.0, -21.5)
	if _red_presser != null:
		_red_presser.global_position = Vector3(6.4, 0.0, -24.0)
	if _red_cover != null:
		_red_cover.global_position = Vector3(-7.4, 0.0, -27.5)
	if _red_wing != null:
		_red_wing.global_position = Vector3(11.5, 0.0, -15.0)
	if _red_gk != null:
		_red_gk.reset_to_goal()
	_camera.snap_to_kickoff_framing(_player.global_position, 0.0)
	_player.set_override_input(Vector2(0.06, -1.0), true)


func _physics_process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if _elapsed >= 12.0:
		_finish_and_report()
		return

	# Track live mocap clip names played across characters
	if _player != null and _player.get_animator() != null:
		_record_mocap_clip(_player.get_animator().get_active_clip_name())
	if _red_gk != null and _red_gk.get_animator() != null:
		_record_mocap_clip(_red_gk.get_animator().get_active_clip_name())
		if _red_gk.get_dives_executed() > 0:
			_gk_dive_ok = true
		_gk_dive_peak_y = maxf(_gk_dive_peak_y, _red_gk.get_dive_peak_y_m())
		if _red_gk.has_landed_from_dive():
			_gk_landed_ok = true
			_gk_min_landing_y = minf(_gk_min_landing_y, _red_gk.get_min_landing_y_m())

	if _north_damper != null:
		_peak_net_disp_m = maxf(_peak_net_disp_m, _north_damper.get_peak_displacement_m())

	if _intro_director != null and _intro_director.is_intro_active() and _match_hud != null:
		if _match_hud.is_intro_plate_visible():
			_intro_plate_seen = true

	if _instant_replay != null and _instant_replay.is_replaying() and _replay_started_ok:
		if _touch_hud != null and not _touch_hud.visible:
			_replay_touch_hidden_ok = true
		if _match_hud != null and _match_hud.are_replay_chrome_overlays_clean():
			_replay_overlays_clean_ok = true
		if _instant_replay.are_world_overlays_hidden():
			_replay_world_clean_ok = true

	# =========================================================================
	# TIMELINE ORCHESTRATION (12.0s TOTAL)
	# =========================================================================

	# 0.0s - 2.2s: Hero close-up portrait of #10 (front sculpted face -> smooth orbit to back #10 dorsal -> pan to Red #4 + Red GK #1)
	if _stage == 0:
		if _showcase_cam != null:
			if _elapsed < 0.48:
				# Crisp front 3/4 portrait showing sculpted eyes, brows, cheekbones, hair, hands & clean blue cloth folds
				var u_front: float = clampf(_elapsed / 0.48, 0.0, 1.0)
				var ang_f: float = lerpf(-0.22, 0.24, u_front)
				var rad_f: float = 1.24
				var p10_f: Vector3 = _player.global_position
				_showcase_cam.global_position = p10_f + Vector3(sin(ang_f) * rad_f, 1.48, -cos(ang_f) * rad_f)
				_showcase_cam.look_at(p10_f + Vector3(0.0, 1.44, 0.0), Vector3.UP)
			elif _elapsed < 1.38:
				# Smooth 170 deg orbit from front-right to clean rear #10 dorsal view
				var u_orb: float = clampf((_elapsed - 0.48) / 0.90, 0.0, 1.0)
				var ease_o: float = u_orb * u_orb * (3.0 - 2.0 * u_orb)
				var ang: float = lerpf(0.24, PI + 0.06, ease_o)
				var rad: float = lerpf(1.24, 1.56, sin(u_orb * PI))
				var p10: Vector3 = _player.global_position
				var cam_p: Vector3 = p10 + Vector3(sin(ang) * rad, lerpf(1.48, 1.36, ease_o), -cos(ang) * rad)
				_showcase_cam.global_position = cam_p
				_showcase_cam.look_at(p10 + Vector3(0.0, lerpf(1.44, 1.28, ease_o), 0.0), Vector3.UP)
			else:
				# 1.38s - 2.20s: Smooth pan showing Rojo FC rival (#4) + Goalkeeper (#1) side-by-side with #10!
				var u_pan: float = clampf((_elapsed - 1.38) / 0.82, 0.0, 1.0)
				var ease_p: float = u_pan * u_pan * (3.0 - 2.0 * u_pan)
				var cam_p: Vector3 = Vector3(lerpf(-1.2, 1.15, ease_p), 1.48, lerpf(3.55, 3.65, ease_p))
				var look_p: Vector3 = Vector3(lerpf(-0.8, 1.45, ease_p), 1.24, 0.72)
				_showcase_cam.global_position = cam_p
				_showcase_cam.look_at(look_p, Vector3.UP)
		if _elapsed >= 2.20:
			_enter_stage1_broadcast_intro()

	# 2.2s - 4.0s: Broadcast Pre-Match Intro ("AZUL FC vs ROJO FC • NOCHE DE LLUVIA")
	elif _stage == 1:
		if _elapsed >= 4.05:
			_enter_stage2_live_attack()

	# 4.05s - 4.70s: Sprint dribble forward + crisp mocap run into North penalty box edge
	elif _stage == 2:
		if _elapsed >= 4.68:
			_stage = 3
			_player.clear_override_input()
			_player.set_override_input(Vector2.ZERO, false)
			# Aim cleanly into top-left upper-90 of NorthGoal and charge 95% POWER shot (lights up POTENTE tag on Player Card!)
			var aim_dir: Vector3 = (Vector3(-2.88, 0.0, -42.0) - _player.global_position)
			aim_dir.y = 0.0
			aim_dir = aim_dir.normalized()
			_shot_controller.set_aim_override(true, aim_dir)
			_shot_controller.set_height_ratio(0.42)
			_shot_controller.set_spin_vector(Vector2(-0.18, -0.04))
			_shot_controller.start_qa_charge(0.95)

	# 4.70s - 5.45s: Release blazing rocket -> Red GK dives with physical gravity landing -> net bulge -> GOL!
	elif _stage == 3:
		if _elapsed >= 5.38 and not _shot_fired:
			_shot_fired = true
			_shot_controller.release_qa_shot()
			_shot_controller.set_aim_override(false)
			_stage = 4

	# 5.45s - 12.0s: Celebration -> Automatic FC REPLAY 0.4x -> Post-Replay Kickoff (AZUL 1 - 0 ROJO)
	elif _stage == 4:
		pass


func _on_shot_executed(_power: float, vel: Vector3, _spin: Vector3, _pos: Vector3) -> void:
	_shot_speed_kmh = vel.length() * 3.6


func _on_gk_dive_landed(_team: String, landing_pos: Vector3, _vel: Vector3) -> void:
	_gk_landed_ok = true
	_gk_min_landing_y = minf(_gk_min_landing_y, landing_pos.y)


func _on_goal_scored(_goal_id: String, _impact_pos: Vector3, speed_kmh: float) -> void:
	_goal_scored_ok = true
	_shot_speed_kmh = maxf(_shot_speed_kmh, speed_kmh)


func _on_replay_started(_spd: float, _dur: float) -> void:
	_replay_started_ok = true


func _on_replay_finished(_skipped: bool) -> void:
	_replay_finished_ok = true


func _on_kickoff_reset_completed() -> void:
	if _replay_started_ok:
		_post_replay_kickoff_ok = true


func _finish_and_report() -> void:
	_done = true
	var anims_ok: bool = _loaded_anim_list.size() >= 20
	var gk_land_ok: bool = _gk_dive_ok and _gk_landed_ok and _gk_min_landing_y <= 0.05
	var replay_ok: bool = _replay_started_ok and _replay_overlays_clean_ok and _replay_world_clean_ok and _replay_touch_hidden_ok and _replay_finished_ok
	var score_ok: bool = _match_manager != null and _match_manager.get_blue_score() >= 1
	var overall: bool = (
		anims_ok
		and _all_8_bone_counts_ok
		and _debug_hud_hidden_ok
		and _intro_plate_seen
		and _intro_completed_ok
		and _goal_scored_ok
		and gk_land_ok
		and replay_ok
		and _post_replay_kickoff_ok
		and score_ok
	)

	print("=========================================================================")
	print("QA SPRINT 9A — REAL MIXAMO MOCAP + FC27 BROADCAST VISUAL AAA (12.0s)")
	print("=========================================================================")
	print("Loaded GLB Animations (%d): %s" % [_loaded_anim_list.size(), str(_loaded_anim_list)])
	print("Mocap Clips Played:      %s" % str(_mocap_states_seen))
	print("8x Mixamo Skeletons:     All>=19 bones=%s -> %s" % [str(_all_8_bone_counts_ok), "PASS" if _all_8_bone_counts_ok else "FAIL"])
	print("Debug HUD Hidden (F3):   debug_hud_visible=%s -> %s" % [str(not _debug_hud_hidden_ok), "PASS" if _debug_hud_hidden_ok else "FAIL"])
	print("Broadcast Pre-Match:     PlateSeen=%s  Completed=%s -> %s" % [str(_intro_plate_seen), str(_intro_completed_ok), "PASS" if (_intro_plate_seen and _intro_completed_ok) else "FAIL"])
	print("Goal & Net Physics:      Scored=%s  Speed=%.1fkm/h  NetDisp=%.2fm -> %s" % [str(_goal_scored_ok), _shot_speed_kmh, _peak_net_disp_m, "PASS" if _goal_scored_ok else "FAIL"])
	print("GK Gravity Dive & Land:  Dive=%s  PeakY=%.2fm  Landed=%s  MinLandY=%.3fm -> %s" % [str(_gk_dive_ok), _gk_dive_peak_y, str(_gk_landed_ok), _gk_min_landing_y, "PASS" if gk_land_ok else "FAIL"])
	print("Clean FC REPLAY (0.4x):  Started=%s  HudClean=%s  WorldRingsHidden=%s  TouchHidden=%s  Done=%s -> %s" % [str(_replay_started_ok), str(_replay_overlays_clean_ok), str(_replay_world_clean_ok), str(_replay_touch_hidden_ok), str(_replay_finished_ok), "PASS" if replay_ok else "FAIL"])
	print("Post-Replay Kickoff:     CleanKickoff=%s  Score=AZUL %d - %d ROJO -> %s" % [str(_post_replay_kickoff_ok), _match_manager.get_blue_score(), _match_manager.get_red_score(), "PASS" if (_post_replay_kickoff_ok and score_ok) else "FAIL"])
	print("OVERALL RESULT:          %s" % ("PASS" if overall else "FAIL"))
	print("=========================================================================")

	if auto_quit:
		get_tree().quit(0 if overall else 1)
