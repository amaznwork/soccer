class_name PlayerAnimator
extends Node
## Skeletal AnimationTree + AnimationPlayer controller driving the 19-bone humanoid Skeleton3D.
## Supports Idle, Locomotion (BlendSpace1D Jog->Run->Sprint + turn banking), AimWindUp, KickFollowThrough,
## FlickUp, Volley, BicycleKick, GoalkeeperIdle/DiveL/DiveR/Recover, Celebrate, and Defeat with smooth cross-fades.

const CHARACTER_KIT_SHADER_PATH: String = "res://assets/materials/character_kit.gdshader"

@export var model_root_path: NodePath
@export var is_goalkeeper: bool = false
@export_range(0.08, 0.25, 0.01) var default_xfade_sec: float = 0.14

var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _body_mesh: MeshInstance3D = null
var _anim_player: AnimationPlayer = null
var _anim_tree: AnimationTree = null
var _playback: AnimationNodeStateMachinePlayback = null

var _hips_rest_pos: Vector3 = Vector3(0.0, 0.96, 0.0)
var _rig_scale: float = 1.0

# BoneAttachment3D sockets for gameplay (gloves, feet, head, chest)
var _head_socket: BoneAttachment3D = null
var _chest_socket: BoneAttachment3D = null
var _left_foot_socket: BoneAttachment3D = null
var _right_foot_socket: BoneAttachment3D = null
var _left_hand_socket: BoneAttachment3D = null
var _right_hand_socket: BoneAttachment3D = null

# Cached shader materials per surface slot for live appearance updates
var _surface_materials: Array[ShaderMaterial] = []
var _appearance_initialized: bool = false
var _kit_shader: Shader = null

# Active gameplay animation state
var _anim_state: String = "Idle"
var _kick_timer: float = 0.0
var _flick_timer: float = 0.0
var _tackle_timer: float = 0.0
var _skill_timer: float = 0.0
var _skill_move_name: String = "NONE"
var _skill_cut_side: float = 1.0
var _skill_elapsed: float = 0.0
var _skill_duration: float = 0.44
var _stun_timer: float = 0.0
var _charge_windup_ratio: float = 0.0
var _charge_spin_x: float = 0.0
var _aerial_mode: String = "NONE"
var _aerial_timer: float = 0.0
var _celebration_timer: float = 0.0
var _celebrate_state_name: String = "Celebrate"
var _disappointment_timer: float = 0.0
var _current_bank_rad: float = 0.0
var _current_loco_blend: float = 0.0
var _gk_dive_active: bool = false
var _replay_mode: bool = false


func _ready() -> void:
	_kit_shader = load(CHARACTER_KIT_SHADER_PATH) as Shader
	_bind_skeleton_and_setup()


func _bind_skeleton_and_setup() -> void:
	if not model_root_path.is_empty():
		var candidate: Node = get_node_or_null(model_root_path)
		if candidate is Node3D:
			_model_root = candidate as Node3D
	if _model_root == null:
		var parent_node: Node = get_parent()
		if parent_node != null:
			_model_root = parent_node.get_node_or_null("VisualRoot/HumanModel") as Node3D

	if _model_root == null:
		push_warning("[PlayerAnimator] HumanModel root not found.")
		return

	_skeleton = _find_skeleton(_model_root)
	_body_mesh = _find_body_mesh(_model_root)
	if _body_mesh != null:
		_body_mesh.extra_cull_margin = 2.0
	if _skeleton == null:
		push_warning("[PlayerAnimator] Skeleton3D not found under HumanModel.")
		return

	var hips_idx: int = _skeleton.find_bone("Hips")
	if hips_idx >= 0:
		_hips_rest_pos = _skeleton.get_bone_rest(hips_idx).origin
		_rig_scale = _hips_rest_pos.y / 0.96

	_create_bone_sockets()
	_build_animation_system()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child: Node in node.get_children():
		var found: Skeleton3D = _find_skeleton(child)
		if found != null:
			return found
	return null


func _find_body_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() >= 6:
			return mi
	for child: Node in node.get_children():
		var found: MeshInstance3D = _find_body_mesh(child)
		if found != null:
			return found
	return null


func _create_bone_sockets() -> void:
	if _skeleton == null:
		return
	_head_socket = _ensure_socket("HeadSocket", "Head", Vector3(0.0, 0.10, 0.0))
	_chest_socket = _ensure_socket("ChestSocket", "Chest", Vector3(0.0, 0.06, 0.0))
	_left_foot_socket = _ensure_socket("LeftFootSocket", "Foot_L", Vector3(0.0, -0.05, -0.08))
	_right_foot_socket = _ensure_socket("RightFootSocket", "Foot_R", Vector3(0.0, -0.05, -0.08))
	_left_hand_socket = _ensure_socket("LeftGloveAnchor", "Hand_L", Vector3(0.0, -0.10, 0.0))
	_right_hand_socket = _ensure_socket("RightGloveAnchor", "Hand_R", Vector3(0.0, -0.10, 0.0))


func _ensure_socket(socket_name: String, bone_name: String, tip_offset: Vector3) -> BoneAttachment3D:
	var existing: Node = _skeleton.get_node_or_null(socket_name)
	if existing is BoneAttachment3D:
		return existing as BoneAttachment3D
	var att: BoneAttachment3D = BoneAttachment3D.new()
	att.name = socket_name
	att.bone_name = bone_name
	_skeleton.add_child(att)
	var marker: Node3D = Node3D.new()
	marker.name = "Tip"
	marker.position = tip_offset * _rig_scale
	att.add_child(marker)
	return att


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_bone_count() -> int:
	return _skeleton.get_bone_count() if _skeleton != null else 0


func get_left_glove_world_pos() -> Vector3:
	if _left_hand_socket != null:
		var tip: Node3D = _left_hand_socket.get_node_or_null("Tip") as Node3D
		return tip.global_position if tip != null else _left_hand_socket.global_position
	return Vector3.ZERO


func get_right_glove_world_pos() -> Vector3:
	if _right_hand_socket != null:
		var tip: Node3D = _right_hand_socket.get_node_or_null("Tip") as Node3D
		return tip.global_position if tip != null else _right_hand_socket.global_position
	return Vector3.ZERO


func get_chest_world_pos() -> Vector3:
	if _chest_socket != null:
		return _chest_socket.global_position
	return Vector3.ZERO


func get_right_foot_world_pos() -> Vector3:
	if _right_foot_socket != null:
		return _right_foot_socket.global_position
	return Vector3.ZERO


func get_head_world_pos() -> Vector3:
	if _head_socket != null:
		return _head_socket.global_position
	return Vector3.ZERO


func apply_appearance(
	team_id: String,
	jersey_number: int,
	is_gk: bool = false,
	custom_profile_seed: int = -1
) -> void:
	if _body_mesh == null:
		_bind_skeleton_and_setup()
	if _body_mesh == null or _kit_shader == null:
		return

	var surface_count: int = _body_mesh.mesh.get_surface_count()
	if not _appearance_initialized or _surface_materials.size() != surface_count:
		_surface_materials.clear()
		for i: int in range(surface_count):
			var smat: ShaderMaterial = ShaderMaterial.new()
			smat.shader = _kit_shader
			# Surface slots: 0=Jersey, 1=Shorts, 2=Skin, 3=Hair, 4=Socks, 5=Boots, 6=Eyes(mode 7), 7=Gloves(mode 6)
			var mode_id: int = i
			if i == 6:
				mode_id = 7
			elif i == 7:
				mode_id = 6
			smat.set_shader_parameter("material_mode", mode_id)
			_body_mesh.set_surface_override_material(i, smat)
			_surface_materials.append(smat)
		_appearance_initialized = true

	var is_red: bool = (team_id == "RED")
	var primary_col: Color
	var stripe_col: Color
	var accent_col: Color
	var shorts_col: Color
	var glove_col: Color

	if is_gk:
		primary_col = Color(0.98, 0.44, 0.06) if is_red else Color(0.10, 0.80, 0.34)
		stripe_col = Color(0.14, 0.15, 0.20) if is_red else Color(0.04, 0.34, 0.16)
		accent_col = Color(0.98, 0.90, 0.20) if is_red else Color(0.86, 0.98, 1.0)
		shorts_col = Color(0.09, 0.10, 0.14)
		glove_col = Color(0.76, 1.0, 0.18) if is_red else Color(0.24, 0.96, 1.0)
	else:
		primary_col = Color(0.84, 0.12, 0.16) if is_red else Color(0.09, 0.34, 0.86)
		stripe_col = Color(0.56, 0.06, 0.10) if is_red else Color(0.05, 0.20, 0.58)
		accent_col = Color(0.98, 0.98, 1.0) if is_red else Color(0.98, 0.78, 0.14)
		shorts_col = Color(0.94, 0.95, 0.98) if is_red else Color(0.06, 0.11, 0.24)
		glove_col = Color(0.76, 1.0, 0.18)

	# Distinct realistic human skin, hair, eyes, beard/stubble & cleat profiles per player!
	var profile_id: int = custom_profile_seed if custom_profile_seed >= 0 else jersey_number
	var skin_col: Color = Color(0.84, 0.63, 0.48)
	var hair_col: Color = Color(0.10, 0.07, 0.06)
	var boot_col: Color = Color(0.98, 0.58, 0.08)
	var eye_col: Color = Color(0.26, 0.16, 0.09)
	var beard_strength: float = 0.35
	var fade_strength: float = 0.35
	var hair_variant: float = 0.25

	if is_gk:
		if is_red:
			skin_col = Color(0.86, 0.66, 0.51)
			hair_col = Color(0.18, 0.12, 0.08)
			boot_col = Color(0.12, 0.14, 0.18)
			eye_col = Color(0.22, 0.32, 0.24)
			beard_strength = 0.62
			fade_strength = 0.45
			hair_variant = 1.65
		else:
			skin_col = Color(0.45, 0.29, 0.20)
			hair_col = Color(0.05, 0.05, 0.06)
			boot_col = Color(0.12, 0.86, 0.46)
			eye_col = Color(0.15, 0.10, 0.07)
			beard_strength = 0.28
			fade_strength = 0.55
			hair_variant = 0.45
	else:
		match profile_id:
			10:
				skin_col = Color(0.84, 0.63, 0.48) # Warm Mediterranean / Latino
				hair_col = Color(0.09, 0.07, 0.06) # Dark espresso
				boot_col = Color(0.99, 0.58, 0.06) # Electric orange-gold
				eye_col = Color(0.28, 0.17, 0.09)  # Warm dark brown
				beard_strength = 0.55              # Styled short athletic beard
				fade_strength = 0.42
				hair_variant = 0.20                # Classic snug athletic crop
			7:
				skin_col = Color(0.42, 0.27, 0.18) # Rich deep brown
				hair_col = Color(0.05, 0.05, 0.06) # Jet black
				boot_col = Color(0.08, 0.84, 0.98) # Neon cyan
				eye_col = Color(0.16, 0.10, 0.07)  # Deep espresso
				beard_strength = 0.12              # Clean athletic finish
				fade_strength = 0.62
				hair_variant = 1.15                # Tight buzz fade
			9:
				skin_col = Color(0.93, 0.76, 0.65) # Light athletic skin
				hair_col = Color(0.56, 0.42, 0.24) # Sandy blonde-brown
				boot_col = Color(0.96, 0.97, 0.99) # Pearl white
				eye_col = Color(0.22, 0.38, 0.54)  # Athletic steel blue
				beard_strength = 0.32              # Subtle stubble
				fade_strength = 0.22
				hair_variant = 2.35                # Fuller rounded side-swept top
			4:
				skin_col = Color(0.75, 0.54, 0.39) # Tanned olive
				hair_col = Color(0.24, 0.15, 0.10) # Chestnut brown
				boot_col = Color(0.86, 0.10, 0.16) # Crimson red
				eye_col = Color(0.25, 0.28, 0.16)  # Hazel-olive
				beard_strength = 0.72              # Trimmed defender beard
				fade_strength = 0.38
				hair_variant = 0.85                # Short textured taper
			8:
				skin_col = Color(0.54, 0.36, 0.25) # Warm medium-deep brown
				hair_col = Color(0.06, 0.05, 0.06) # Jet black
				boot_col = Color(0.76, 0.96, 0.12) # Volt lime
				eye_col = Color(0.18, 0.11, 0.08)
				beard_strength = 0.44
				fade_strength = 0.50
				hair_variant = 2.85                # Rounded low-cut crop
			11:
				skin_col = Color(0.91, 0.72, 0.59) # Warm fair
				hair_col = Color(0.32, 0.18, 0.11) # Dark auburn
				boot_col = Color(0.16, 0.18, 0.24) # Stealth carbon
				eye_col = Color(0.22, 0.36, 0.26)  # Green-hazel
				beard_strength = 0.05              # Clean-shaven
				fade_strength = 0.18
				hair_variant = 1.90                # Soft athletic wave
			_:
				var tones: Array[Color] = [
					Color(0.84, 0.63, 0.48),
					Color(0.46, 0.30, 0.20),
					Color(0.92, 0.75, 0.64),
					Color(0.74, 0.53, 0.38),
				]
				skin_col = tones[absi(profile_id) % tones.size()]
				hair_col = Color(0.12, 0.09, 0.07)
				boot_col = Color(0.14, 0.16, 0.22) if is_red else Color(0.98, 0.62, 0.08)
				eye_col = Color(0.24, 0.15, 0.09)
				beard_strength = 0.25
				fade_strength = 0.35
				hair_variant = fmod(float(absi(profile_id)) * 0.73, 3.0)

	for i: int in range(_surface_materials.size()):
		var smat: ShaderMaterial = _surface_materials[i]
		if smat == null:
			continue
		smat.set_shader_parameter("jersey_number", clampi(jersey_number, 1, 99))
		smat.set_shader_parameter("stripe_color", stripe_col)
		smat.set_shader_parameter("accent_color", accent_col)
		smat.set_shader_parameter("number_color", Color(0.98, 0.99, 1.0))
		smat.set_shader_parameter("skin_color", skin_col)
		smat.set_shader_parameter("hair_color", hair_col)
		smat.set_shader_parameter("boot_color", boot_col)
		smat.set_shader_parameter("glove_color", glove_col)
		smat.set_shader_parameter("eye_color", eye_col)
		smat.set_shader_parameter("facial_hair_strength", beard_strength)
		smat.set_shader_parameter("hair_fade_strength", fade_strength)
		smat.set_shader_parameter("hair_style_variant", hair_variant)
		if i == 1:
			smat.set_shader_parameter("primary_color", shorts_col)
		else:
			smat.set_shader_parameter("primary_color", primary_col)


func set_jersey_number(num: int) -> void:
	if _surface_materials.size() > 0 and _surface_materials[0] != null:
		_surface_materials[0].set_shader_parameter("jersey_number", clampi(num, 1, 99))


# ==============================================================================
# SKELETAL ANIMATION LIBRARY & ANIMATION TREE STATE MACHINE CONSTRUCTION
# ==============================================================================

func _build_animation_system() -> void:
	if _skeleton == null or _model_root == null:
		return

	# Locate or create AnimationPlayer and AnimationTree directly under the model's Skeleton parent
	var skel_parent: Node = _skeleton.get_parent()
	if skel_parent == null:
		skel_parent = _model_root

	_anim_player = skel_parent.get_node_or_null("HumanoidAnimPlayer") as AnimationPlayer
	if _anim_player == null:
		_anim_player = AnimationPlayer.new()
		_anim_player.name = "HumanoidAnimPlayer"
		skel_parent.add_child(_anim_player)
	_anim_player.root_node = NodePath("..")

	var lib: AnimationLibrary = AnimationLibrary.new()
	lib.add_animation("idle", _make_idle_anim())
	lib.add_animation("jog", _make_run_cycle_anim(0.76, 0.56))
	lib.add_animation("run", _make_run_cycle_anim(0.58, 0.85))
	lib.add_animation("sprint", _make_run_cycle_anim(0.46, 1.15))
	lib.add_animation("aim_windup_low", _make_aim_windup_anim(0.32))
	lib.add_animation("aim_windup_full", _make_aim_windup_anim(1.00))
	lib.add_animation("kick_follow_through", _make_kick_follow_through_anim())
	lib.add_animation("kick_finesse", _make_kick_finesse_anim())
	lib.add_animation("kick_power", _make_kick_power_anim())
	lib.add_animation("flick_up", _make_flick_up_anim())
	lib.add_animation("volley", _make_volley_anim())
	lib.add_animation("bicycle_kick", _make_bicycle_kick_anim())
	lib.add_animation("standing_tackle", _make_standing_tackle_anim())
	lib.add_animation("slide_tackle", _make_slide_tackle_anim())
	lib.add_animation("stepover", _make_stepover_anim())
	lib.add_animation("roulette", _make_roulette_anim())
	lib.add_animation("stunned", _make_stunned_anim())
	lib.add_animation("gk_idle", _make_gk_idle_anim())
	lib.add_animation("gk_dive_l", _make_gk_dive_anim(-1.0))
	lib.add_animation("gk_dive_r", _make_gk_dive_anim(1.0))
	lib.add_animation("gk_recover", _make_gk_recover_anim())
	lib.add_animation("celebrate", _make_celebrate_anim())
	lib.add_animation("celebrate_knee_slide", _make_celebrate_knee_slide_anim())
	lib.add_animation("defeat", _make_defeat_anim())

	if _anim_player.has_animation_library(""):
		_anim_player.remove_animation_library("")
	_anim_player.add_animation_library("", lib)

	_anim_tree = skel_parent.get_node_or_null("HumanoidAnimTree") as AnimationTree
	if _anim_tree == null:
		_anim_tree = AnimationTree.new()
		_anim_tree.name = "HumanoidAnimTree"
		skel_parent.add_child(_anim_tree)

	var sm: AnimationNodeStateMachine = AnimationNodeStateMachine.new()

	# Add states
	_add_anim_node(sm, "Idle", "idle", Vector2(0, 0))

	# Locomotion BlendSpace1D (0.0 = jog, 0.52 = run, 1.0 = sprint)
	var loco_bs: AnimationNodeBlendSpace1D = AnimationNodeBlendSpace1D.new()
	loco_bs.min_space = 0.0
	loco_bs.max_space = 1.0
	loco_bs.sync = true
	var n_jog: AnimationNodeAnimation = AnimationNodeAnimation.new()
	n_jog.animation = &"jog"
	var n_run: AnimationNodeAnimation = AnimationNodeAnimation.new()
	n_run.animation = &"run"
	var n_sprint: AnimationNodeAnimation = AnimationNodeAnimation.new()
	n_sprint.animation = &"sprint"
	loco_bs.add_blend_point(n_jog, 0.0)
	loco_bs.add_blend_point(n_run, 0.52)
	loco_bs.add_blend_point(n_sprint, 1.0)
	sm.add_node(&"Locomotion", loco_bs, Vector2(220, 0))

	# AimWindUp BlendSpace1D driven by shot power_ratio [0.0..1.0]
	var windup_bs: AnimationNodeBlendSpace1D = AnimationNodeBlendSpace1D.new()
	windup_bs.min_space = 0.0
	windup_bs.max_space = 1.0
	var n_w_low: AnimationNodeAnimation = AnimationNodeAnimation.new()
	n_w_low.animation = &"aim_windup_low"
	var n_w_full: AnimationNodeAnimation = AnimationNodeAnimation.new()
	n_w_full.animation = &"aim_windup_full"
	windup_bs.add_blend_point(n_w_low, 0.0)
	windup_bs.add_blend_point(n_w_full, 1.0)
	sm.add_node(&"AimWindUp", windup_bs, Vector2(220, 140))

	_add_anim_node(sm, "KickFollowThrough", "kick_follow_through", Vector2(440, 140))
	_add_anim_node(sm, "KickFinesse", "kick_finesse", Vector2(620, 100))
	_add_anim_node(sm, "KickPower", "kick_power", Vector2(620, 180))
	_add_anim_node(sm, "FlickUp", "flick_up", Vector2(440, 240))
	_add_anim_node(sm, "Volley", "volley", Vector2(440, -120))
	_add_anim_node(sm, "BicycleKick", "bicycle_kick", Vector2(440, -220))
	_add_anim_node(sm, "StandingTackle", "standing_tackle", Vector2(220, -180))
	_add_anim_node(sm, "SlideTackle", "slide_tackle", Vector2(220, -260))
	_add_anim_node(sm, "Stepover", "stepover", Vector2(620, -40))
	_add_anim_node(sm, "Roulette", "roulette", Vector2(620, -120))
	_add_anim_node(sm, "Stunned", "stunned", Vector2(220, 260))
	_add_anim_node(sm, "GoalkeeperIdle", "gk_idle", Vector2(-220, 0))
	_add_anim_node(sm, "GoalkeeperDiveL", "gk_dive_l", Vector2(-420, -80))
	_add_anim_node(sm, "GoalkeeperDiveR", "gk_dive_r", Vector2(-420, 80))
	_add_anim_node(sm, "GoalkeeperRecover", "gk_recover", Vector2(-220, 140))
	_add_anim_node(sm, "Celebrate", "celebrate", Vector2(0, -180))
	_add_anim_node(sm, "CelebrateKneeSlide", "celebrate_knee_slide", Vector2(-180, -240))
	_add_anim_node(sm, "Defeat", "defeat", Vector2(0, 180))

	# Connect transitions with smooth cross-fades (0.09s - 0.14s)
	var all_states: PackedStringArray = PackedStringArray([
		"Idle", "Locomotion", "AimWindUp", "KickFollowThrough", "KickFinesse", "KickPower",
		"FlickUp", "Volley", "BicycleKick", "StandingTackle", "SlideTackle",
		"Stepover", "Roulette", "Stunned",
		"GoalkeeperIdle", "GoalkeeperDiveL", "GoalkeeperDiveR", "GoalkeeperRecover",
		"Celebrate", "CelebrateKneeSlide", "Defeat",
	])
	var start_tr: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
	start_tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition(&"Start", &"GoalkeeperIdle" if is_goalkeeper else &"Idle", start_tr)

	for from_s: String in all_states:
		for to_s: String in all_states:
			if from_s == to_s:
				continue
			var tr: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
			var fast_tr: bool = (
				to_s.begins_with("Kick")
				or to_s.begins_with("GoalkeeperDive")
				or to_s == "Volley"
				or to_s == "BicycleKick"
				or to_s == "StandingTackle"
				or to_s == "SlideTackle"
				or to_s == "Stepover"
				or to_s == "Roulette"
				or to_s == "Stunned"
			)
			tr.xfade_time = 0.09 if fast_tr else default_xfade_sec
			tr.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
			sm.add_transition(StringName(from_s), StringName(to_s), tr)

	_anim_tree.tree_root = sm
	_anim_tree.anim_player = _anim_tree.get_path_to(_anim_player)
	_anim_tree.root_node = NodePath("..")
	_anim_tree.active = true
	_playback = _anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	if _playback != null:
		_playback.start(&"GoalkeeperIdle" if is_goalkeeper else &"Idle")
		_anim_state = "GoalkeeperIdle" if is_goalkeeper else "Idle"


func _add_anim_node(sm: AnimationNodeStateMachine, state_name: String, anim_name: String, pos: Vector2) -> void:
	var node: AnimationNodeAnimation = AnimationNodeAnimation.new()
	node.animation = StringName(anim_name)
	sm.add_node(StringName(state_name), node, pos)


func _travel_to(target_state: String) -> void:
	if _playback == null:
		return
	if _anim_state == target_state:
		return
	_anim_state = target_state
	_playback.travel(StringName(target_state))


# ==============================================================================
# PUBLIC API (100% COMPATIBLE WITH PlayerController, FieldPlayerAI & GoalkeeperAI)
# ==============================================================================

func set_charge_windup(power_ratio: float, spin_x: float = 0.0) -> void:
	_charge_windup_ratio = clampf(power_ratio, 0.0, 1.0)
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)


func trigger_kick(power_ratio: float, spin_x: float = 0.0) -> void:
	trigger_kick_profile(power_ratio, spin_x, "STANDARD")


func trigger_kick_profile(power_ratio: float, spin_x: float = 0.0, shot_profile: String = "STANDARD") -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)

	var target_state: String = "KickFollowThrough"
	var dur: float = lerpf(0.36, 0.44, clampf(power_ratio, 0.0, 1.0))
	if shot_profile == "FINESSE":
		target_state = "KickFinesse"
		dur = 0.44
	elif shot_profile == "POWER":
		target_state = "KickPower"
		dur = 0.48
	_kick_timer = dur
	if _playback != null:
		_anim_state = target_state
		_playback.start(StringName(target_state))


func trigger_standing_tackle(duration_sec: float = 0.38) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_charge_windup_ratio = 0.0
	_tackle_timer = maxf(duration_sec, 0.25)
	if _playback != null:
		_anim_state = "StandingTackle"
		_playback.start(&"StandingTackle")


func trigger_slide_tackle(duration_sec: float = 0.78, _slide_side: float = 1.0) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_charge_windup_ratio = 0.0
	_tackle_timer = maxf(duration_sec, 0.55)
	if _model_root != null:
		_model_root.rotation.y = 0.0
		_model_root.rotation.z = 0.0
	if _playback != null:
		_anim_state = "SlideTackle"
		_playback.start(&"SlideTackle")


func trigger_skill_move(move_name: String, cut_side: float = 1.0, duration_sec: float = 0.44) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_stun_timer = 0.0
	_charge_windup_ratio = 0.0
	_skill_move_name = move_name
	_skill_cut_side = 1.0 if cut_side >= 0.0 else -1.0
	_skill_elapsed = 0.0
	_skill_duration = maxf(duration_sec, 0.30)
	_skill_timer = _skill_duration
	var target_state: String = "Roulette" if move_name == "ROULETTE" else "Stepover"
	if _playback != null:
		_anim_state = target_state
		_playback.start(StringName(target_state))


func trigger_stunned(duration_sec: float = 0.45) -> void:
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_charge_windup_ratio = 0.0
	_stun_timer = maxf(duration_sec, 0.25)
	if _playback != null:
		_anim_state = "Stunned"
		_playback.start(&"Stunned")


func trigger_flick_up() -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_flick_timer = 0.30
	if _playback != null:
		_anim_state = "FlickUp"
		_playback.start(&"FlickUp")


func trigger_aerial_kick(mode_name: String, _contact_time: float, _target_height: float, spin_x: float = 0.0) -> void:
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)
	_aerial_mode = mode_name
	_aerial_timer = 0.90 if mode_name == "CHILENA" else 0.72
	var target_s: String = "BicycleKick" if mode_name == "CHILENA" else "Volley"
	if _playback != null:
		_anim_state = target_s
		_playback.start(StringName(target_s))


func trigger_celebration(duration_sec: float = 2.2, use_knee_slide: bool = false) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_current_bank_rad = 0.0
	if _model_root != null:
		_model_root.rotation.z = 0.0
		_model_root.rotation.y = 0.0
	_celebration_timer = maxf(duration_sec, 0.6)
	_celebrate_state_name = "CelebrateKneeSlide" if use_knee_slide else "Celebrate"
	if _playback != null:
		_anim_state = _celebrate_state_name
		_playback.start(StringName(_celebrate_state_name))


func stop_celebration() -> void:
	_celebration_timer = 0.0
	if _anim_state == "Celebrate" or _anim_state == "CelebrateKneeSlide":
		_travel_to("Idle")


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if _anim_tree != null:
		_anim_tree.active = not enabled
		if not enabled:
			_anim_tree.advance(0.001)


func capture_skeleton_pose() -> Dictionary:
	var rots: Array[Quaternion] = []
	var hips_pos: Vector3 = _hips_rest_pos
	if _skeleton != null:
		var bcount: int = _skeleton.get_bone_count()
		rots.resize(bcount)
		for i: int in range(bcount):
			rots[i] = _skeleton.get_bone_pose_rotation(i)
		var hips_idx: int = _skeleton.find_bone("Hips")
		if hips_idx >= 0:
			hips_pos = _skeleton.get_bone_pose_position(hips_idx)
	var mrot: Vector3 = _model_root.rotation if _model_root != null else Vector3.ZERO
	return {
		"hips_pos": hips_pos,
		"bone_rots": rots,
		"model_rot": mrot,
	}


func apply_replay_pose(pose_a: Dictionary, pose_b: Dictionary, alpha: float) -> void:
	if _skeleton == null:
		return
	var t: float = clampf(alpha, 0.0, 1.0)
	var hips_a: Vector3 = pose_a.get("hips_pos", _hips_rest_pos) as Vector3
	var hips_b: Vector3 = pose_b.get("hips_pos", hips_a) as Vector3
	var hips_idx: int = _skeleton.find_bone("Hips")
	if hips_idx >= 0:
		_skeleton.set_bone_pose_position(hips_idx, hips_a.lerp(hips_b, t))

	var rots_a_var: Variant = pose_a.get("bone_rots", [])
	var rots_b_var: Variant = pose_b.get("bone_rots", rots_a_var)
	if rots_a_var is Array and rots_b_var is Array:
		var ra: Array = rots_a_var as Array
		var rb: Array = rots_b_var as Array
		var count: int = mini(_skeleton.get_bone_count(), mini(ra.size(), rb.size()))
		for i: int in range(count):
			var qa: Quaternion = ra[i] as Quaternion
			var qb: Quaternion = rb[i] as Quaternion
			_skeleton.set_bone_pose_rotation(i, qa.slerp(qb, t))

	if _model_root != null:
		var mra: Vector3 = pose_a.get("model_rot", Vector3.ZERO) as Vector3
		var mrb: Vector3 = pose_b.get("model_rot", mra) as Vector3
		_model_root.rotation = mra.lerp(mrb, t)


func force_idle_instant() -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_skill_move_name = "NONE"
	_stun_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_current_bank_rad = 0.0
	_current_loco_blend = 0.0
	if _model_root != null:
		_model_root.rotation = Vector3.ZERO
	if _playback != null:
		var target_idle: String = "GoalkeeperIdle" if is_goalkeeper else "Idle"
		_anim_state = target_idle
		_playback.start(StringName(target_idle))
	if _anim_tree != null:
		_anim_tree.advance(0.001)


func trigger_disappointment(duration_sec: float = 2.2) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_celebration_timer = 0.0
	_charge_windup_ratio = 0.0
	_current_bank_rad = 0.0
	if _model_root != null:
		_model_root.rotation.z = 0.0
		_model_root.rotation.y = 0.0
	_disappointment_timer = maxf(duration_sec, 0.6)
	_travel_to("Defeat")


func stop_disappointment() -> void:
	_disappointment_timer = 0.0
	if _anim_state == "Defeat":
		_travel_to("Idle")


func trigger_goalkeeper_dive(dive_dir_local_x: float) -> void:
	_gk_dive_active = true
	var state_name: String = "GoalkeeperDiveR" if dive_dir_local_x >= 0.0 else "GoalkeeperDiveL"
	if _playback != null:
		_anim_state = state_name
		_playback.start(StringName(state_name))


func trigger_goalkeeper_recover() -> void:
	_gk_dive_active = false
	_travel_to("GoalkeeperRecover")


func trigger_goalkeeper_idle() -> void:
	_gk_dive_active = false
	_travel_to("GoalkeeperIdle")


func is_aerial_animating() -> bool:
	return _aerial_mode != "NONE" and _aerial_timer > 0.0


func is_celebrating() -> bool:
	return _celebration_timer > 0.0


func is_disappointed() -> bool:
	return _disappointment_timer > 0.0


func is_tackling_animating() -> bool:
	return _tackle_timer > 0.0


func is_skill_animating() -> bool:
	return _skill_timer > 0.0


func get_animation_state() -> String:
	return _anim_state


func update_locomotion(
	delta: float,
	horizontal_speed: float,
	base_speed: float,
	sprint_speed: float,
	is_sprinting: bool,
	turn_bank: float
) -> void:
	if _replay_mode or _anim_tree == null or _playback == null:
		return

	# Smooth physical cornering banking on HumanModel root (strictly zero during Celebrate/Tackle/Aerial!)
	var target_bank: float = clampf(turn_bank, -0.24, 0.24)
	if _aerial_timer > 0.0 or _gk_dive_active or _celebration_timer > 0.0 or _tackle_timer > 0.0 or _stun_timer > 0.0:
		target_bank = 0.0
	elif _skill_timer > 0.0 and _skill_move_name == "STEPOVER":
		var u_sk: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
		target_bank = -_skill_cut_side * sin(u_sk * PI) * 0.28
	_current_bank_rad = lerpf(_current_bank_rad, target_bank, 1.0 - exp(-14.0 * delta))
	if _model_root != null:
		_model_root.rotation.z = _current_bank_rad
		if _skill_timer > 0.0 and _skill_move_name == "ROULETTE":
			var u_r: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
			# Smooth 360-degree Marseille Roulette spin on the model root!
			var ease_r: float = u_r * u_r * (3.0 - 2.0 * u_r)
			_model_root.rotation.y = _skill_cut_side * TAU * ease_r
		else:
			_model_root.rotation.y = lerpf(_model_root.rotation.y, 0.0, 1.0 - exp(-18.0 * delta))

	# Priority 1: Aerial acrobatics (Volley / BicycleKick)
	if _aerial_timer > 0.0:
		_aerial_timer = maxf(0.0, _aerial_timer - delta)
		if _aerial_timer <= 0.0:
			_aerial_mode = "NONE"
			_travel_to("Idle")
		return

	# Priority 2: Goal Celebration (fluid run or iconic double-knee slide)
	if _celebration_timer > 0.0:
		_celebration_timer = maxf(0.0, _celebration_timer - delta)
		_travel_to(_celebrate_state_name)
		if _celebration_timer <= 0.0:
			_travel_to("Idle")
		return

	# Priority 3: Rival Defeat / Disappointment
	if _disappointment_timer > 0.0:
		_disappointment_timer = maxf(0.0, _disappointment_timer - delta)
		_travel_to("Defeat")
		if _disappointment_timer <= 0.0:
			_travel_to("Idle")
		return

	# Priority 4: Slide / Standing Tackle
	if _tackle_timer > 0.0:
		_tackle_timer = maxf(0.0, _tackle_timer - delta)
		if _tackle_timer <= 0.0:
			_travel_to("Locomotion" if horizontal_speed > 0.35 else "Idle")
		return

	# Priority 5: Wrong-Footed / Stunned Defender Reaction
	if _stun_timer > 0.0:
		_stun_timer = maxf(0.0, _stun_timer - delta)
		if _stun_timer <= 0.0:
			_travel_to("Locomotion" if horizontal_speed > 0.35 else "Idle")
		return

	# Priority 6: Skill Moves (Stepover / Roulette 360)
	if _skill_timer > 0.0:
		_skill_elapsed += delta
		_skill_timer = maxf(0.0, _skill_timer - delta)
		if _skill_timer <= 0.0:
			_skill_move_name = "NONE"
			if _model_root != null:
				_model_root.rotation.y = 0.0
			_travel_to("Locomotion" if horizontal_speed > 0.35 else "Idle")
		return

	# Priority 7: Ground Kick Follow-Through & Flick-Up
	if _kick_timer > 0.0:
		_kick_timer = maxf(0.0, _kick_timer - delta)
		if _kick_timer <= 0.0:
			_travel_to("Locomotion" if horizontal_speed > 0.35 else "Idle")
		return

	if _flick_timer > 0.0:
		_flick_timer = maxf(0.0, _flick_timer - delta)
		if _flick_timer <= 0.0:
			_travel_to("Locomotion" if horizontal_speed > 0.35 else "Idle")
		return

	# Priority 8: Shot Charge Side-On Wind-Up
	if _charge_windup_ratio > 0.01:
		var wind_blend: float = clampf(pow(_charge_windup_ratio, 0.72), 0.0, 1.0)
		_anim_tree.set("parameters/AimWindUp/blend_position", wind_blend)
		_travel_to("AimWindUp")
		return

	# Priority 9: Locomotion BlendSpace1D vs Idle
	if horizontal_speed > 0.32:
		var norm_spd: float = clampf(horizontal_speed / maxf(sprint_speed, 0.1), 0.0, 1.0)
		if not is_sprinting:
			norm_spd = minf(norm_spd, clampf(horizontal_speed / maxf(base_speed, 0.1) * 0.56, 0.0, 0.62))
		_current_loco_blend = lerpf(_current_loco_blend, norm_spd, 1.0 - exp(-10.0 * delta))
		_anim_tree.set("parameters/Locomotion/blend_position", _current_loco_blend)
		_travel_to("Locomotion")
	else:
		_current_loco_blend = lerpf(_current_loco_blend, 0.0, 1.0 - exp(-10.0 * delta))
		_travel_to("Idle")


func update_goalkeeper_state(delta: float, gk_state: String, horiz_speed: float, dive_dir_local_x: float) -> void:
	if _replay_mode or _anim_tree == null or _playback == null:
		return
	if _model_root != null:
		var shuffle_lean: float = clampf(horiz_speed * 0.025, -0.08, 0.08) if gk_state == "PATROL" else 0.0
		_model_root.rotation.z = lerpf(_model_root.rotation.z, shuffle_lean, 1.0 - exp(-10.0 * delta))

	match gk_state:
		"DIVING":
			if not _gk_dive_active:
				trigger_goalkeeper_dive(dive_dir_local_x)
		"RECOVER":
			trigger_goalkeeper_recover()
		_:
			trigger_goalkeeper_idle()


# ==============================================================================
# SKELETAL KEYFRAME CLIP BUILDERS (19-BONE BIOMECHANICAL KEYFRAMES)
# ==============================================================================

func _deg_quat(rx_deg: float, ry_deg: float, rz_deg: float) -> Quaternion:
	return Quaternion.from_euler(Vector3(deg_to_rad(rx_deg), deg_to_rad(ry_deg), deg_to_rad(rz_deg)))


func _add_pose_frame(
	anim: Animation,
	tracks: Dictionary,
	time_sec: float,
	hips_offset: Vector3,
	bone_eulers_deg: Dictionary
) -> void:
	var h_track: int = int(tracks.get("Hips_pos", -1))
	if h_track >= 0:
		anim.position_track_insert_key(h_track, time_sec, _hips_rest_pos + hips_offset * _rig_scale)
	for bname: String in tracks.keys():
		if bname == "Hips_pos":
			continue
		var tidx: int = int(tracks[bname])
		var euler: Vector3 = bone_eulers_deg.get(bname, Vector3.ZERO) as Vector3
		anim.rotation_track_insert_key(tidx, time_sec, _deg_quat(euler.x, euler.y, euler.z))


func _create_clip(length_sec: float, looped: bool) -> Dictionary:
	var anim: Animation = Animation.new()
	anim.length = length_sec
	anim.loop_mode = Animation.LOOP_LINEAR if looped else Animation.LOOP_NONE
	var skel_name: String = _skeleton.name
	var tracks: Dictionary = {}

	var h_pos_idx: int = anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(h_pos_idx, NodePath("%s:Hips" % skel_name))
	anim.track_set_interpolation_type(h_pos_idx, Animation.INTERPOLATION_LINEAR)
	tracks["Hips_pos"] = h_pos_idx

	var bone_list: PackedStringArray = PackedStringArray([
		"Hips", "Spine", "Chest", "Neck", "Head",
		"UpperArm_L", "LowerArm_L", "Hand_L",
		"UpperArm_R", "LowerArm_R", "Hand_R",
		"Thigh_L", "Shin_L", "Foot_L", "Toe_L",
		"Thigh_R", "Shin_R", "Foot_R", "Toe_R",
	])
	for bname: String in bone_list:
		var r_idx: int = anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(r_idx, NodePath("%s:%s" % [skel_name, bname]))
		anim.track_set_interpolation_type(r_idx, Animation.INTERPOLATION_LINEAR)
		tracks[bname] = r_idx

	return {"anim": anim, "tracks": tracks}


func _make_idle_anim() -> Animation:
	# Relaxed athletic footballer ready stance: dropped natural shoulders, arms comfortably close to ribs,
	# gently flexed elbows & hands, soft knee flexion, subtle breathing & natural weight shift (ZERO rigid A-pose!)
	var clip: Dictionary = _create_clip(2.4, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	for step: int in range(9):
		var u: float = float(step) / 8.0
		var t: float = u * 2.4
		var phase: float = u * TAU
		var breath: float = sin(phase)
		var shift: float = cos(phase)
		var pose: Dictionary = {
			"Hips": Vector3(0.0, shift * 2.2, shift * 1.0),
			"Spine": Vector3(-3.5 + breath * 1.4, -shift * 1.8, -shift * 0.8),
			"Chest": Vector3(-2.5 + breath * 1.8, -shift * 1.2, 0.0),
			"Neck": Vector3(3.2 - breath * 1.0, 0.0, 0.0),
			"Head": Vector3(2.2 - breath * 0.8, shift * 3.0, 0.0),
			# Inward Z brings the 12-deg rest A-pose arms comfortably close to the torso with natural elbow bend!
			"UpperArm_L": Vector3(8.5 + breath * 1.8, -5.0, 9.5 - breath * 1.0),
			"LowerArm_L": Vector3(31.0 + breath * 2.5, 6.0, 7.5),
			"Hand_L": Vector3(4.0, 0.0, 6.0),
			"UpperArm_R": Vector3(10.5 - breath * 1.8, 5.0, -9.5 + breath * 1.0),
			"LowerArm_R": Vector3(33.0 + breath * 2.5, -6.0, -7.5),
			"Hand_R": Vector3(4.0, 0.0, -6.0),
			"Thigh_L": Vector3(8.5 + shift * 1.4, 0.0, -3.2),
			"Shin_L": Vector3(-16.5 - shift * 2.2, 0.0, 0.0),
			"Foot_L": Vector3(8.0, 0.0, 0.0),
			"Thigh_R": Vector3(8.5 - shift * 1.4, 0.0, 3.2),
			"Shin_R": Vector3(-16.5 + shift * 2.2, 0.0, 0.0),
			"Foot_R": Vector3(8.0, 0.0, 0.0),
		}
		_add_pose_frame(anim, tr, t, Vector3(shift * 0.010, -0.028 + breath * 0.010, 0.0), pose)
	return anim


func _make_run_cycle_anim(dur: float, intensity: float) -> Animation:
	# 8-keyframe full biomechanical stride cycle (Jog=0.56, Run=0.85, Sprint=1.15)
	var clip: Dictionary = _create_clip(dur, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	var leg_swing: float = 42.0 * intensity
	var knee_lift: float = 68.0 * clampf(intensity, 0.5, 1.18)
	var arm_swing: float = 44.0 * intensity
	var lean_fwd: float = -10.5 * intensity
	var bounce_h: float = 0.055 * intensity
	var twist_amp: float = 13.0 * intensity

	for i: int in range(9):
		var u: float = float(i) / 8.0
		var ph: float = u * TAU
		var s: float = sin(ph)
		var c: float = cos(ph)

		var l_hip: float = s * leg_swing + 6.0 * intensity
		var r_hip: float = -s * leg_swing + 6.0 * intensity
		var l_knee: float = -clampf((-c * 0.5 + 0.5) * knee_lift + 10.0, 8.0, 96.0)
		var r_knee: float = -clampf((c * 0.5 + 0.5) * knee_lift + 10.0, 8.0, 96.0)
		# Ankle dorsiflexion on strike / plantarflexion on toe-off
		var l_foot: float = clampf(-s * 18.0 * intensity + 6.0, -24.0, 22.0)
		var r_foot: float = clampf(s * 18.0 * intensity + 6.0, -24.0, 22.0)

		var hip_y: float = -0.045 * intensity + absf(s) * bounce_h
		var pose: Dictionary = {
			"Hips": Vector3(lean_fwd * 0.35, s * twist_amp * 0.65, -s * 3.0 * intensity),
			"Spine": Vector3(lean_fwd * 0.45, -s * twist_amp * 0.70, s * 2.0 * intensity),
			"Chest": Vector3(lean_fwd * 0.40, -s * twist_amp * 0.85, s * 1.5 * intensity),
			"Neck": Vector3(-lean_fwd * 0.50, s * twist_amp * 0.45, 0.0),
			"Head": Vector3(-lean_fwd * 0.50, s * twist_amp * 0.35, 0.0),
			"UpperArm_L": Vector3(-s * arm_swing + 8.0, 0.0, -10.0 - 4.0 * intensity),
			"LowerArm_L": Vector3(42.0 + 26.0 * intensity + maxf(0.0, -s) * 20.0, 0.0, 6.0),
			"UpperArm_R": Vector3(s * arm_swing + 8.0, 0.0, 10.0 + 4.0 * intensity),
			"LowerArm_R": Vector3(42.0 + 26.0 * intensity + maxf(0.0, s) * 20.0, 0.0, -6.0),
			"Thigh_L": Vector3(l_hip, 0.0, -2.5),
			"Shin_L": Vector3(l_knee, 0.0, 0.0),
			"Foot_L": Vector3(l_foot, 0.0, 0.0),
			"Toe_L": Vector3(maxf(0.0, -s) * 18.0, 0.0, 0.0),
			"Thigh_R": Vector3(r_hip, 0.0, 2.5),
			"Shin_R": Vector3(r_knee, 0.0, 0.0),
			"Foot_R": Vector3(r_foot, 0.0, 0.0),
			"Toe_R": Vector3(maxf(0.0, s) * 18.0, 0.0, 0.0),
		}
		_add_pose_frame(anim, tr, u * dur, Vector3(0.0, hip_y, 0.0), pose)
	return anim


func _make_aim_windup_anim(power: float) -> Animation:
	# Side-on coiled striking posture scaled by charge % (0.32..1.0)
	var clip: Dictionary = _create_clip(0.8, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	for i: int in range(3):
		var t: float = float(i) * 0.4
		var pulse: float = 1.0 + sin(float(i) * PI) * 0.04
		var w: float = power * pulse
		var pose: Dictionary = {
			"Hips": Vector3(-5.0 * w, -18.0 * w, 7.0 * w),
			"Spine": Vector3(-8.0 * w, -16.0 * w, 5.0 * w),
			"Chest": Vector3(-7.0 * w, -18.0 * w, 6.0 * w),
			"Neck": Vector3(8.0 * w, 22.0 * w, -4.0 * w),
			"Head": Vector3(7.0 * w, 24.0 * w, -4.0 * w),
			# Left arm thrown wide out for pro striker balance
			"UpperArm_L": Vector3(32.0 * w, 0.0, -52.0 * w - 10.0),
			"LowerArm_L": Vector3(24.0 * w + 12.0, 0.0, 0.0),
			# Right arm tucked back behind hip
			"UpperArm_R": Vector3(-28.0 * w, 0.0, 36.0 * w + 8.0),
			"LowerArm_R": Vector3(34.0 * w + 16.0, 0.0, 0.0),
			# Planted left leg flexed firmly
			"Thigh_L": Vector3(18.0 * w, 0.0, -7.0 * w),
			"Shin_L": Vector3(-28.0 * w - 8.0, 0.0, 0.0),
			"Foot_L": Vector3(12.0 * w, 0.0, 0.0),
			# Kicking right leg coiled way back with deeply bent knee
			"Thigh_R": Vector3(-56.0 * w, 0.0, 14.0 * w),
			"Shin_R": Vector3(-78.0 * w - 10.0, 0.0, 0.0),
			"Foot_R": Vector3(-24.0 * w, 0.0, 0.0),
		}
		_add_pose_frame(anim, tr, t, Vector3(0.0, -0.075 * w, 0.0), pose)
	return anim


func _make_kick_follow_through_anim() -> Animation:
	var clip: Dictionary = _create_clip(0.42, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 0.00s: Explosive uncoil contact
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.06, 0.0), {
		"Hips": Vector3(2.0, 6.0, 8.0),
		"Spine": Vector3(4.0, 10.0, 8.0),
		"Chest": Vector3(5.0, 14.0, 10.0),
		"Head": Vector3(-4.0, -14.0, -6.0),
		"UpperArm_L": Vector3(-22.0, 0.0, -48.0),
		"LowerArm_L": Vector3(26.0, 0.0, 0.0),
		"UpperArm_R": Vector3(26.0, 0.0, 28.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		"Thigh_L": Vector3(-6.0, 0.0, -5.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
		"Thigh_R": Vector3(36.0, 0.0, -6.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
		"Foot_R": Vector3(-22.0, 0.0, 0.0),
	})
	# 0.14s: Full high follow-through leg whip across body
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, -0.02, -0.04), {
		"Hips": Vector3(8.0, 24.0, 12.0),
		"Spine": Vector3(9.0, 18.0, 10.0),
		"Chest": Vector3(10.0, 22.0, 12.0),
		"Neck": Vector3(-6.0, -18.0, -6.0),
		"Head": Vector3(-6.0, -20.0, -6.0),
		"UpperArm_L": Vector3(-42.0, 0.0, -46.0),
		"LowerArm_L": Vector3(28.0, 0.0, 0.0),
		"UpperArm_R": Vector3(40.0, 0.0, 26.0),
		"LowerArm_R": Vector3(38.0, 0.0, 0.0),
		"Thigh_L": Vector3(-18.0, 0.0, -5.0),
		"Shin_L": Vector3(-20.0, 0.0, 0.0),
		"Foot_L": Vector3(10.0, 0.0, 0.0),
		"Thigh_R": Vector3(76.0, -10.0, -18.0),
		"Shin_R": Vector3(-10.0, 0.0, 0.0),
		"Foot_R": Vector3(-28.0, 0.0, 0.0),
	})
	# 0.28s: Deceleration and leg drop
	_add_pose_frame(anim, tr, 0.28, Vector3(0.0, -0.03, -0.02), {
		"Hips": Vector3(3.0, 12.0, 5.0),
		"Spine": Vector3(3.0, 10.0, 4.0),
		"Chest": Vector3(4.0, 10.0, 4.0),
		"Head": Vector3(-2.0, -10.0, 0.0),
		"UpperArm_L": Vector3(-16.0, 0.0, -24.0),
		"LowerArm_L": Vector3(22.0, 0.0, 0.0),
		"UpperArm_R": Vector3(18.0, 0.0, 16.0),
		"LowerArm_R": Vector3(26.0, 0.0, 0.0),
		"Thigh_L": Vector3(-8.0, 0.0, -4.0),
		"Shin_L": Vector3(-14.0, 0.0, 0.0),
		"Thigh_R": Vector3(38.0, -4.0, -8.0),
		"Shin_R": Vector3(-28.0, 0.0, 0.0),
		"Foot_R": Vector3(-8.0, 0.0, 0.0),
	})
	# 0.42s: Clean recovery to balanced stance
	_add_pose_frame(anim, tr, 0.42, Vector3(0.0, -0.02, 0.0), {
		"Thigh_L": Vector3(6.0, 0.0, -3.0),
		"Shin_L": Vector3(-12.0, 0.0, 0.0),
		"Thigh_R": Vector3(6.0, 0.0, 3.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
		"UpperArm_L": Vector3(4.0, 0.0, -8.0),
		"UpperArm_R": Vector3(4.0, 0.0, 8.0),
		"LowerArm_L": Vector3(16.0, 0.0, 0.0),
		"LowerArm_R": Vector3(16.0, 0.0, 0.0),
	})
	return anim


func _make_flick_up_anim() -> Animation:
	var clip: Dictionary = _create_clip(0.30, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary
	_add_pose_frame(anim, tr, 0.0, Vector3(0.0, -0.04, 0.0), {
		"Thigh_R": Vector3(-18.0, 0.0, 4.0),
		"Shin_R": Vector3(-35.0, 0.0, 0.0),
		"Thigh_L": Vector3(8.0, 0.0, -4.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, 0.04, 0.0), {
		"Spine": Vector3(8.0, 0.0, 0.0),
		"Chest": Vector3(6.0, 0.0, 0.0),
		"UpperArm_L": Vector3(10.0, 0.0, -30.0),
		"UpperArm_R": Vector3(10.0, 0.0, 30.0),
		"Thigh_R": Vector3(56.0, 0.0, 0.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
		"Foot_R": Vector3(22.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.30, Vector3(0.0, -0.02, 0.0), {
		"Thigh_L": Vector3(6.0, 0.0, -3.0),
		"Shin_L": Vector3(-12.0, 0.0, 0.0),
		"Thigh_R": Vector3(6.0, 0.0, 3.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
	})
	return anim


func _make_volley_anim() -> Animation:
	# Dynamic airborne side-volley with spine bend, 45° hip roll, horizontal leg whip & cushioned landing
	var clip: Dictionary = _create_clip(0.72, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.06, 0.0), {
		"Hips": Vector3(0.0, -14.0, 12.0),
		"Spine": Vector3(-6.0, -14.0, 6.0),
		"Thigh_R": Vector3(-34.0, 0.0, 24.0),
		"Shin_R": Vector3(-54.0, 0.0, 0.0),
		"Thigh_L": Vector3(14.0, 0.0, -8.0),
		"Shin_L": Vector3(-32.0, 0.0, 0.0),
	})
	# 0.16s: Leap peak & coiled horizontal volley wind-up
	_add_pose_frame(anim, tr, 0.16, Vector3(0.0, 0.34, 0.0), {
		"Hips": Vector3(4.0, -22.0, 46.0),
		"Spine": Vector3(4.0, -20.0, 12.0),
		"Chest": Vector3(6.0, -24.0, 10.0),
		"Head": Vector3(-4.0, 28.0, -24.0),
		"UpperArm_L": Vector3(18.0, 0.0, -64.0),
		"LowerArm_L": Vector3(26.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-16.0, 0.0, 54.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		"Thigh_L": Vector3(16.0, 0.0, -10.0),
		"Shin_L": Vector3(-52.0, 0.0, 0.0),
		"Thigh_R": Vector3(-48.0, 0.0, 38.0),
		"Shin_R": Vector3(-64.0, 0.0, 0.0),
	})
	# 0.30s: Explosive horizontal volley strike!
	_add_pose_frame(anim, tr, 0.30, Vector3(0.0, 0.28, 0.0), {
		"Hips": Vector3(8.0, 26.0, 42.0),
		"Spine": Vector3(10.0, 24.0, 10.0),
		"Chest": Vector3(10.0, 28.0, 8.0),
		"Head": Vector3(-8.0, -22.0, -18.0),
		"UpperArm_L": Vector3(-38.0, 0.0, -54.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(36.0, 0.0, 32.0),
		"LowerArm_R": Vector3(34.0, 0.0, 0.0),
		"Thigh_L": Vector3(-18.0, 0.0, -10.0),
		"Shin_L": Vector3(-36.0, 0.0, 0.0),
		"Thigh_R": Vector3(84.0, -12.0, -20.0),
		"Shin_R": Vector3(-6.0, 0.0, 0.0),
		"Foot_R": Vector3(-28.0, 0.0, 0.0),
	})
	# 0.52s: Cushioned knee-bend landing
	_add_pose_frame(anim, tr, 0.52, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(-6.0, 10.0, 10.0),
		"Spine": Vector3(-10.0, 6.0, 4.0),
		"Chest": Vector3(-8.0, 6.0, 0.0),
		"UpperArm_L": Vector3(14.0, 0.0, -28.0),
		"UpperArm_R": Vector3(14.0, 0.0, 28.0),
		"Thigh_L": Vector3(26.0, 0.0, -6.0),
		"Shin_L": Vector3(-48.0, 0.0, 0.0),
		"Thigh_R": Vector3(24.0, 0.0, 6.0),
		"Shin_R": Vector3(-44.0, 0.0, 0.0),
	})
	# 0.72s: Upright athletic stance
	_add_pose_frame(anim, tr, 0.72, Vector3(0.0, -0.02, 0.0), {
		"Thigh_L": Vector3(6.0, 0.0, -3.0),
		"Shin_L": Vector3(-12.0, 0.0, 0.0),
		"Thigh_R": Vector3(6.0, 0.0, 3.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
	})
	return anim


func _make_bicycle_kick_anim() -> Animation:
	# Acrobatic overhead Chilena with full spine arch, left-then-right scissor kick & cushioned landing
	var clip: Dictionary = _create_clip(0.90, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 0.00s: Explosive crouch launch
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(14.0, 0.0, 4.0),
		"Spine": Vector3(10.0, 0.0, 0.0),
		"Thigh_L": Vector3(44.0, 0.0, -6.0),
		"Shin_L": Vector3(-36.0, 0.0, 0.0),
		"Thigh_R": Vector3(-18.0, 0.0, 6.0),
		"Shin_R": Vector3(-42.0, 0.0, 0.0),
	})
	# 0.14s: Mid-air inversion + left scissor leg pumping high
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, 0.54, 0.0), {
		"Hips": Vector3(115.0, -8.0, 14.0),
		"Spine": Vector3(14.0, -10.0, 4.0),
		"Chest": Vector3(16.0, -12.0, 4.0),
		"Head": Vector3(-22.0, 0.0, 0.0),
		"UpperArm_L": Vector3(-24.0, 0.0, -64.0),
		"UpperArm_R": Vector3(18.0, 0.0, 60.0),
		"Thigh_L": Vector3(68.0, 0.0, -8.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
		"Thigh_R": Vector3(-42.0, 0.0, 8.0),
		"Shin_R": Vector3(-68.0, 0.0, 0.0),
	})
	# 0.24s: Full overhead ~156° inversion + explosive right leg scissor strike!
	_add_pose_frame(anim, tr, 0.24, Vector3(0.0, 0.62, 0.0), {
		"Hips": Vector3(154.0, 4.0, 16.0),
		"Spine": Vector3(14.0, 10.0, 4.0),
		"Chest": Vector3(14.0, 14.0, 4.0),
		"Head": Vector3(-24.0, 0.0, 0.0),
		"UpperArm_L": Vector3(-32.0, 0.0, -68.0),
		"LowerArm_L": Vector3(22.0, 0.0, 0.0),
		"UpperArm_R": Vector3(28.0, 0.0, 62.0),
		"LowerArm_R": Vector3(24.0, 0.0, 0.0),
		"Thigh_L": Vector3(-62.0, 0.0, -8.0),
		"Shin_L": Vector3(-36.0, 0.0, 0.0),
		"Thigh_R": Vector3(58.0, 0.0, 4.0),
		"Shin_R": Vector3(-4.0, 0.0, 0.0),
		"Foot_R": Vector3(-26.0, 0.0, 0.0),
	})
	# 0.48s: Follow-through kept elevated for head-safe rotation back upright
	_add_pose_frame(anim, tr, 0.48, Vector3(0.0, 0.28, 0.0), {
		"Hips": Vector3(64.0, 14.0, 10.0),
		"Spine": Vector3(-8.0, 14.0, 0.0),
		"Chest": Vector3(-10.0, 12.0, 0.0),
		"Head": Vector3(14.0, 0.0, 0.0),
		"UpperArm_L": Vector3(32.0, 0.0, -42.0),
		"UpperArm_R": Vector3(36.0, 0.0, 42.0),
		"Thigh_L": Vector3(18.0, 0.0, -6.0),
		"Shin_L": Vector3(-42.0, 0.0, 0.0),
		"Thigh_R": Vector3(62.0, 0.0, 6.0),
		"Shin_R": Vector3(-26.0, 0.0, 0.0),
	})
	# 0.70s: Cushioned landing absorb
	_add_pose_frame(anim, tr, 0.70, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(4.0, 4.0, 0.0),
		"Spine": Vector3(-12.0, 0.0, 0.0),
		"Chest": Vector3(-10.0, 0.0, 0.0),
		"UpperArm_L": Vector3(16.0, 0.0, -24.0),
		"UpperArm_R": Vector3(16.0, 0.0, 24.0),
		"Thigh_L": Vector3(28.0, 0.0, -6.0),
		"Shin_L": Vector3(-52.0, 0.0, 0.0),
		"Thigh_R": Vector3(28.0, 0.0, 6.0),
		"Shin_R": Vector3(-52.0, 0.0, 0.0),
	})
	# 0.90s: Clean upright recovery
	_add_pose_frame(anim, tr, 0.90, Vector3(0.0, -0.02, 0.0), {
		"Thigh_L": Vector3(6.0, 0.0, -3.0),
		"Shin_L": Vector3(-12.0, 0.0, 0.0),
		"Thigh_R": Vector3(6.0, 0.0, 3.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
	})
	return anim


func _make_gk_idle_anim() -> Animation:
	# Low wide athletic goalkeeper ready stance with bent knees and gloved hands raised in front
	var clip: Dictionary = _create_clip(1.6, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	for i: int in range(5):
		var t: float = float(i) * 0.4
		var bob: float = sin(float(i) * PI * 0.5)
		var pose: Dictionary = {
			"Hips": Vector3(-4.0, 0.0, 0.0),
			"Spine": Vector3(-12.0 + bob * 1.5, 0.0, 0.0),
			"Chest": Vector3(-10.0 + bob * 1.5, 0.0, 0.0),
			"Neck": Vector3(12.0, 0.0, 0.0),
			"Head": Vector3(10.0, 0.0, 0.0),
			"UpperArm_L": Vector3(36.0 + bob * 3.0, 0.0, -34.0),
			"LowerArm_L": Vector3(46.0, 0.0, 14.0),
			"Hand_L": Vector3(-14.0, 0.0, 0.0),
			"UpperArm_R": Vector3(36.0 + bob * 3.0, 0.0, 34.0),
			"LowerArm_R": Vector3(46.0, 0.0, -14.0),
			"Hand_R": Vector3(-14.0, 0.0, 0.0),
			"Thigh_L": Vector3(22.0, 0.0, -14.0),
			"Shin_L": Vector3(-38.0 - bob * 3.0, 0.0, 0.0),
			"Foot_L": Vector3(16.0, 0.0, 8.0),
			"Thigh_R": Vector3(22.0, 0.0, 14.0),
			"Shin_R": Vector3(-38.0 - bob * 3.0, 0.0, 0.0),
			"Foot_R": Vector3(16.0, 0.0, -8.0),
		}
		_add_pose_frame(anim, tr, t, Vector3(0.0, -0.14 + bob * 0.018, 0.0), pose)
	return anim


func _make_gk_dive_anim(side_sign: float) -> Animation:
	# Full outstretched lateral Superman dive: side_sign = +1.0 (Right dive, roll -Z), -1.0 (Left dive, roll +Z)
	var clip: Dictionary = _create_clip(0.76, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary
	var roll_s: float = -side_sign

	# 0.00s: Explosive push-off crouch
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.18, 0.0), {
		"Hips": Vector3(-4.0, 0.0, roll_s * 18.0),
		"Spine": Vector3(-10.0, 0.0, roll_s * 8.0),
		"UpperArm_L": Vector3(58.0, 0.0, -28.0),
		"UpperArm_R": Vector3(58.0, 0.0, 28.0),
		"Thigh_L": Vector3(24.0, 0.0, -14.0),
		"Shin_L": Vector3(-46.0, 0.0, 0.0),
		"Thigh_R": Vector3(24.0, 0.0, 14.0),
		"Shin_R": Vector3(-46.0, 0.0, 0.0),
	})
	# 0.22s: Full horizontal airborne Superman extension toward top corner!
	_add_pose_frame(anim, tr, 0.22, Vector3(0.0, 0.30, 0.0), {
		"Hips": Vector3(6.0, 0.0, roll_s * 78.0),
		"Spine": Vector3(5.0, 0.0, roll_s * 8.0),
		"Chest": Vector3(6.0, 0.0, roll_s * 6.0),
		"Neck": Vector3(-8.0, 0.0, -roll_s * 12.0),
		"Head": Vector3(-10.0, 0.0, -roll_s * 12.0),
		# Both arms stretched straight overhead reaching maximum wingspan!
		"UpperArm_L": Vector3(166.0, 0.0, -10.0),
		"LowerArm_L": Vector3(8.0, 0.0, 0.0),
		"UpperArm_R": Vector3(166.0, 0.0, 10.0),
		"LowerArm_R": Vector3(8.0, 0.0, 0.0),
		# Athletic trailing legs
		"Thigh_L": Vector3(-14.0 if side_sign > 0.0 else 12.0, 0.0, -8.0),
		"Shin_L": Vector3(-32.0 if side_sign > 0.0 else -14.0, 0.0, 0.0),
		"Thigh_R": Vector3(12.0 if side_sign > 0.0 else -14.0, 0.0, 8.0),
		"Shin_R": Vector3(-14.0 if side_sign > 0.0 else -32.0, 0.0, 0.0),
	})
	# 0.48s: Sustained full stretch reaching across the goalmouth
	_add_pose_frame(anim, tr, 0.48, Vector3(0.0, 0.14, 0.0), {
		"Hips": Vector3(8.0, 0.0, roll_s * 86.0),
		"Spine": Vector3(6.0, 0.0, roll_s * 6.0),
		"Chest": Vector3(6.0, 0.0, roll_s * 5.0),
		"Head": Vector3(-8.0, 0.0, -roll_s * 10.0),
		"UpperArm_L": Vector3(162.0, 0.0, -12.0),
		"LowerArm_L": Vector3(12.0, 0.0, 0.0),
		"UpperArm_R": Vector3(162.0, 0.0, 12.0),
		"LowerArm_R": Vector3(12.0, 0.0, 0.0),
		"Thigh_L": Vector3(-12.0, 0.0, -8.0),
		"Shin_L": Vector3(-28.0, 0.0, 0.0),
		"Thigh_R": Vector3(10.0, 0.0, 8.0),
		"Shin_R": Vector3(-22.0, 0.0, 0.0),
	})
	# 0.76s: Controlled side turf landing ready to push up
	_add_pose_frame(anim, tr, 0.76, Vector3(0.0, -0.52, 0.0), {
		"Hips": Vector3(6.0, 0.0, roll_s * 78.0),
		"Spine": Vector3(-6.0, 0.0, roll_s * 4.0),
		"UpperArm_L": Vector3(115.0, 0.0, -20.0),
		"LowerArm_L": Vector3(32.0, 0.0, 0.0),
		"UpperArm_R": Vector3(115.0, 0.0, 20.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		"Thigh_L": Vector3(16.0, 0.0, -8.0),
		"Shin_L": Vector3(-42.0, 0.0, 0.0),
		"Thigh_R": Vector3(16.0, 0.0, 8.0),
		"Shin_R": Vector3(-42.0, 0.0, 0.0),
	})
	return anim


func _make_gk_recover_anim() -> Animation:
	var clip: Dictionary = _create_clip(0.56, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.46, 0.0), {
		"Hips": Vector3(4.0, 0.0, 0.0),
		"Spine": Vector3(-24.0, 0.0, 0.0),
		"Chest": Vector3(-16.0, 0.0, 0.0),
		"UpperArm_L": Vector3(54.0, 0.0, -24.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(54.0, 0.0, 24.0),
		"LowerArm_R": Vector3(24.0, 0.0, 0.0),
		"Thigh_L": Vector3(48.0, 0.0, -14.0),
		"Shin_L": Vector3(-78.0, 0.0, 0.0),
		"Thigh_R": Vector3(42.0, 0.0, 14.0),
		"Shin_R": Vector3(-72.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.30, Vector3(0.0, -0.26, 0.0), {
		"Spine": Vector3(-18.0, 0.0, 0.0),
		"UpperArm_L": Vector3(42.0, 0.0, -32.0),
		"LowerArm_L": Vector3(38.0, 0.0, 0.0),
		"UpperArm_R": Vector3(42.0, 0.0, 32.0),
		"LowerArm_R": Vector3(38.0, 0.0, 0.0),
		"Thigh_L": Vector3(34.0, 0.0, -14.0),
		"Shin_L": Vector3(-56.0, 0.0, 0.0),
		"Thigh_R": Vector3(34.0, 0.0, 14.0),
		"Shin_R": Vector3(-56.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.56, Vector3(0.0, -0.14, 0.0), {
		"Spine": Vector3(-12.0, 0.0, 0.0),
		"Chest": Vector3(-10.0, 0.0, 0.0),
		"Head": Vector3(12.0, 0.0, 0.0),
		"UpperArm_L": Vector3(36.0, 0.0, -34.0),
		"LowerArm_L": Vector3(46.0, 0.0, 14.0),
		"UpperArm_R": Vector3(36.0, 0.0, 34.0),
		"LowerArm_R": Vector3(46.0, 0.0, -14.0),
		"Thigh_L": Vector3(22.0, 0.0, -14.0),
		"Shin_L": Vector3(-38.0, 0.0, 0.0),
		"Thigh_R": Vector3(22.0, 0.0, 14.0),
		"Shin_R": Vector3(-38.0, 0.0, 0.0),
	})
	return anim


func _make_celebrate_anim() -> Animation:
	# Fluid celebratory athletic trot/run for converging teammates (and scorer run-up):
	# Rhythmic fist-pump strides with natural chest/head flow — ZERO frozen "Y" arms or stiff spinning!
	var clip: Dictionary = _create_clip(1.12, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 4-beat smooth celebratory run cycle (right arm pumping high, left arm swinging energetically)
	for i: int in range(5):
		var t: float = float(i) * 0.28
		var ph: float = (float(i) / 4.0) * TAU
		var s: float = sin(ph)
		var c: float = cos(ph)
		var bounce_y: float = absf(c) * 0.045 - 0.02
		var fist_pump: float = 132.0 + 26.0 * (0.5 + 0.5 * s)
		_add_pose_frame(anim, tr, t, Vector3(0.0, bounce_y, 0.0), {
			"Hips": Vector3(-5.0, s * 8.0, 0.0),
			"Spine": Vector3(-6.0 + 3.0 * c, -s * 7.0, 0.0),
			"Chest": Vector3(-5.0 + 4.0 * c, -s * 8.0, 0.0),
			"Head": Vector3(6.0 - 4.0 * c, s * 6.0, 0.0),
			# Right fist pumping skyward with natural elbow bounce
			"UpperArm_R": Vector3(fist_pump, 0.0, 20.0 + 6.0 * s),
			"LowerArm_R": Vector3(36.0 - 16.0 * (0.5 + 0.5 * s), 0.0, -8.0),
			# Left arm pumping naturally in athletic counter-swing
			"UpperArm_L": Vector3(24.0 - s * 36.0, 0.0, -24.0),
			"LowerArm_L": Vector3(56.0 + s * 14.0, 0.0, 8.0),
			# Athletic running legs
			"Thigh_L": Vector3(s * 36.0 + 8.0, 0.0, -3.5),
			"Shin_L": Vector3(-54.0 if s < 0.0 else -16.0, 0.0, 0.0),
			"Foot_L": Vector3(12.0 if s > 0.0 else -10.0, 0.0, 0.0),
			"Thigh_R": Vector3(-s * 36.0 + 8.0, 0.0, 3.5),
			"Shin_R": Vector3(-54.0 if s > 0.0 else -16.0, 0.0, 0.0),
			"Foot_R": Vector3(12.0 if s < 0.0 else -10.0, 0.0, 0.0),
		})
	return anim


func _make_celebrate_knee_slide_anim() -> Animation:
	# Iconic EA FC Goal Celebration: explosive fist-up sprint -> smooth double-knee slide across turf -> proud fist pump!
	# 100% Skeleton3D driven (VisualRoot remains completely upright at 0 deg pitch/roll).
	var clip: Dictionary = _create_clip(1.85, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 0.00s: Explosive sprint burst right after scoring (right fist raised!)
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.02, 0.0), {
		"Hips": Vector3(-10.0, 8.0, 0.0),
		"Spine": Vector3(-12.0, -6.0, 0.0),
		"Chest": Vector3(-10.0, -8.0, 0.0),
		"Head": Vector3(12.0, 4.0, 0.0),
		"UpperArm_R": Vector3(148.0, 0.0, 20.0),
		"LowerArm_R": Vector3(26.0, 0.0, -6.0),
		"UpperArm_L": Vector3(-22.0, 0.0, -28.0),
		"LowerArm_L": Vector3(62.0, 0.0, 0.0),
		"Thigh_L": Vector3(44.0, 0.0, -4.0),
		"Shin_L": Vector3(-24.0, 0.0, 0.0),
		"Thigh_R": Vector3(-34.0, 0.0, 4.0),
		"Shin_R": Vector3(-62.0, 0.0, 0.0),
	})

	# 0.24s: Second joyful stride launching into the knee slide
	_add_pose_frame(anim, tr, 0.24, Vector3(0.0, 0.02, 0.0), {
		"Hips": Vector3(-8.0, -6.0, 0.0),
		"Spine": Vector3(-8.0, 5.0, 0.0),
		"Chest": Vector3(-6.0, 6.0, 0.0),
		"Head": Vector3(8.0, -4.0, 0.0),
		"UpperArm_R": Vector3(118.0, 0.0, 32.0),
		"LowerArm_R": Vector3(38.0, 0.0, 0.0),
		"UpperArm_L": Vector3(54.0, 0.0, -34.0),
		"LowerArm_L": Vector3(44.0, 0.0, 0.0),
		"Thigh_L": Vector3(-26.0, 0.0, -5.0),
		"Shin_L": Vector3(-68.0, 0.0, 0.0),
		"Thigh_R": Vector3(42.0, 0.0, 5.0),
		"Shin_R": Vector3(-34.0, 0.0, 0.0),
	})

	# 0.46s: Smooth athletic drop onto both knees! (Shins folded back cleanly along the grass)
	_add_pose_frame(anim, tr, 0.46, Vector3(0.0, -0.40, 0.0), {
		"Hips": Vector3(14.0, 0.0, 0.0),
		"Spine": Vector3(10.0, 0.0, 0.0),
		"Chest": Vector3(14.0, 0.0, 0.0),
		"Neck": Vector3(-6.0, 0.0, 0.0),
		"Head": Vector3(-12.0, 0.0, 0.0),
		# Arms sweep wide open in triumphant glide
		"UpperArm_R": Vector3(32.0, -18.0, 74.0),
		"LowerArm_R": Vector3(36.0, 0.0, 12.0),
		"UpperArm_L": Vector3(32.0, 18.0, -74.0),
		"LowerArm_L": Vector3(36.0, 0.0, -12.0),
		# Both knees grounded on turf, shins trailing back naturally
		"Thigh_L": Vector3(-16.0, 0.0, -7.0),
		"Shin_L": Vector3(-108.0, 0.0, 0.0),
		"Foot_L": Vector3(-48.0, 0.0, 0.0),
		"Thigh_R": Vector3(-16.0, 0.0, 7.0),
		"Shin_R": Vector3(-108.0, 0.0, 0.0),
		"Foot_R": Vector3(-48.0, 0.0, 0.0),
	})

	# 0.88s: Mid knee-slide glide — arched back, fists pumping into the stadium lights!
	_add_pose_frame(anim, tr, 0.88, Vector3(0.0, -0.43, 0.0), {
		"Hips": Vector3(18.0, 4.0, 0.0),
		"Spine": Vector3(14.0, -4.0, 0.0),
		"Chest": Vector3(16.0, -6.0, 0.0),
		"Neck": Vector3(-8.0, 0.0, 0.0),
		"Head": Vector3(-16.0, 6.0, 0.0),
		"UpperArm_R": Vector3(88.0, -10.0, 44.0),
		"LowerArm_R": Vector3(68.0, 0.0, -16.0),
		"UpperArm_L": Vector3(72.0, 10.0, -52.0),
		"LowerArm_L": Vector3(64.0, 0.0, 16.0),
		"Thigh_L": Vector3(-18.0, 0.0, -8.0),
		"Shin_L": Vector3(-114.0, 0.0, 0.0),
		"Foot_L": Vector3(-52.0, 0.0, 0.0),
		"Thigh_R": Vector3(-18.0, 0.0, 8.0),
		"Shin_R": Vector3(-114.0, 0.0, 0.0),
		"Foot_R": Vector3(-52.0, 0.0, 0.0),
	})

	# 1.28s: Decelerating knee-slide climax — powerful fist roar!
	_add_pose_frame(anim, tr, 1.28, Vector3(0.0, -0.41, 0.0), {
		"Hips": Vector3(10.0, -4.0, 0.0),
		"Spine": Vector3(10.0, 4.0, 0.0),
		"Chest": Vector3(12.0, 6.0, 0.0),
		"Head": Vector3(-12.0, -6.0, 0.0),
		"UpperArm_R": Vector3(138.0, 0.0, 26.0),
		"LowerArm_R": Vector3(44.0, 0.0, -12.0),
		"UpperArm_L": Vector3(54.0, 0.0, -44.0),
		"LowerArm_L": Vector3(62.0, 0.0, 14.0),
		"Thigh_L": Vector3(-12.0, 0.0, -7.0),
		"Shin_L": Vector3(-106.0, 0.0, 0.0),
		"Foot_L": Vector3(-44.0, 0.0, 0.0),
		"Thigh_R": Vector3(-12.0, 0.0, 7.0),
		"Shin_R": Vector3(-106.0, 0.0, 0.0),
		"Foot_R": Vector3(-44.0, 0.0, 0.0),
	})

	# 1.58s: Pushing cleanly up off the right foot
	_add_pose_frame(anim, tr, 1.58, Vector3(0.0, -0.18, 0.0), {
		"Hips": Vector3(-6.0, 0.0, 0.0),
		"Spine": Vector3(-8.0, 0.0, 0.0),
		"Chest": Vector3(-4.0, 0.0, 0.0),
		"Head": Vector3(4.0, 0.0, 0.0),
		"UpperArm_R": Vector3(146.0, 0.0, 18.0),
		"LowerArm_R": Vector3(28.0, 0.0, 0.0),
		"UpperArm_L": Vector3(36.0, 0.0, -28.0),
		"LowerArm_L": Vector3(44.0, 0.0, 0.0),
		"Thigh_L": Vector3(32.0, 0.0, -6.0),
		"Shin_L": Vector3(-68.0, 0.0, 0.0),
		"Thigh_R": Vector3(48.0, 0.0, 6.0),
		"Shin_R": Vector3(-76.0, 0.0, 0.0),
	})

	# 1.85s: Standing proud pumping right fist toward the crowd
	_add_pose_frame(anim, tr, 1.85, Vector3(0.0, -0.02, 0.0), {
		"Hips": Vector3(0.0, 4.0, 0.0),
		"Spine": Vector3(3.0, 4.0, 0.0),
		"Chest": Vector3(4.0, 4.0, 0.0),
		"Head": Vector3(-6.0, 0.0, 0.0),
		"UpperArm_R": Vector3(156.0, 0.0, 22.0),
		"LowerArm_R": Vector3(24.0, 0.0, -8.0),
		"UpperArm_L": Vector3(32.0, 0.0, -24.0),
		"LowerArm_L": Vector3(48.0, 0.0, 10.0),
		"Thigh_L": Vector3(8.0, 0.0, -5.0),
		"Shin_L": Vector3(-16.0, 0.0, 0.0),
		"Thigh_R": Vector3(8.0, 0.0, 5.0),
		"Shin_R": Vector3(-16.0, 0.0, 0.0),
	})
	return anim


func _make_defeat_anim() -> Animation:
	# Visibly disappointed rival: slumped shoulders, bowed shaking head, hands resting on hips/waist, heavy slow steps
	var clip: Dictionary = _create_clip(2.0, true)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	for i: int in range(5):
		var t: float = float(i) * 0.5
		var ph: float = float(i) * PI * 0.5
		var s: float = sin(ph)
		var head_shake: float = sin(ph * 1.5) * 14.0
		_add_pose_frame(anim, tr, t, Vector3(0.0, -0.055 + absf(s) * 0.015, 0.0), {
			"Hips": Vector3(-3.0, s * 3.0, 0.0),
			"Spine": Vector3(-11.0, 0.0, 0.0),
			"Chest": Vector3(-12.0, 0.0, 0.0),
			"Neck": Vector3(-14.0, head_shake * 0.5, 0.0),
			"Head": Vector3(-18.0, head_shake, 0.0),
			"UpperArm_L": Vector3(-12.0, 0.0, -34.0),
			"LowerArm_L": Vector3(54.0, 0.0, 44.0),
			"UpperArm_R": Vector3(-12.0, 0.0, 34.0),
			"LowerArm_R": Vector3(54.0, 0.0, -44.0),
			"Thigh_L": Vector3(s * 18.0 + 4.0, 0.0, -4.0),
			"Shin_L": Vector3(-16.0 - maxf(0.0, -s) * 14.0, 0.0, 0.0),
			"Thigh_R": Vector3(-s * 18.0 + 4.0, 0.0, 4.0),
			"Shin_R": Vector3(-16.0 - maxf(0.0, s) * 14.0, 0.0, 0.0),
		})
	return anim


func _make_kick_finesse_anim() -> Animation:
	# Pro inside-of-the-foot curling Finesse Shot: open hip sweep, angled instep whip, balanced body lean!
	var clip: Dictionary = _create_clip(0.44, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.07, 0.0), {
		"Hips": Vector3(-2.0, -24.0, 14.0),
		"Spine": Vector3(-4.0, -18.0, 12.0),
		"Chest": Vector3(-4.0, -20.0, 12.0),
		"Head": Vector3(4.0, 26.0, -8.0),
		"UpperArm_L": Vector3(18.0, 0.0, -60.0),
		"LowerArm_L": Vector3(22.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-18.0, 0.0, 38.0),
		"LowerArm_R": Vector3(28.0, 0.0, 0.0),
		"Thigh_L": Vector3(18.0, 0.0, -8.0),
		"Shin_L": Vector3(-28.0, 0.0, 0.0),
		"Thigh_R": Vector3(-26.0, -26.0, 18.0),
		"Shin_R": Vector3(-42.0, 0.0, 0.0),
		"Foot_R": Vector3(4.0, -34.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, -0.02, -0.04), {
		"Hips": Vector3(6.0, 34.0, 16.0),
		"Spine": Vector3(8.0, 24.0, 14.0),
		"Chest": Vector3(8.0, 26.0, 14.0),
		"Head": Vector3(-4.0, -26.0, -10.0),
		"UpperArm_L": Vector3(-38.0, 0.0, -56.0),
		"LowerArm_L": Vector3(26.0, 0.0, 0.0),
		"UpperArm_R": Vector3(42.0, 0.0, 24.0),
		"LowerArm_R": Vector3(36.0, 0.0, 0.0),
		"Thigh_L": Vector3(-14.0, 0.0, -6.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
		"Thigh_R": Vector3(72.0, -30.0, -26.0),
		"Shin_R": Vector3(-8.0, 0.0, 0.0),
		"Foot_R": Vector3(6.0, -38.0, 8.0),
	})
	_add_pose_frame(anim, tr, 0.30, Vector3(0.0, -0.03, -0.02), {
		"Hips": Vector3(2.0, 14.0, 6.0),
		"Spine": Vector3(2.0, 10.0, 5.0),
		"UpperArm_L": Vector3(-12.0, 0.0, -22.0),
		"UpperArm_R": Vector3(16.0, 0.0, 14.0),
		"Thigh_L": Vector3(-4.0, 0.0, -4.0),
		"Shin_L": Vector3(-14.0, 0.0, 0.0),
		"Thigh_R": Vector3(32.0, -10.0, -10.0),
		"Shin_R": Vector3(-24.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.44, Vector3(0.0, -0.025, 0.0), {
		"UpperArm_L": Vector3(8.0, 0.0, 9.0),
		"LowerArm_L": Vector3(30.0, 0.0, 7.0),
		"UpperArm_R": Vector3(10.0, 0.0, -9.0),
		"LowerArm_R": Vector3(32.0, 0.0, -7.0),
		"Thigh_L": Vector3(8.0, 0.0, -3.0),
		"Shin_L": Vector3(-16.0, 0.0, 0.0),
		"Thigh_R": Vector3(8.0, 0.0, 3.0),
		"Shin_R": Vector3(-16.0, 0.0, 0.0),
	})
	return anim


func _make_kick_power_anim() -> Animation:
	# Explosive full-laces EA FC Power Shot: deep torso torque, thunderous high follow-through lift!
	var clip: Dictionary = _create_clip(0.48, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.08, 0.0), {
		"Hips": Vector3(-6.0, -26.0, 12.0),
		"Spine": Vector3(-10.0, -20.0, 10.0),
		"Chest": Vector3(-10.0, -22.0, 10.0),
		"Head": Vector3(10.0, 28.0, -6.0),
		"UpperArm_L": Vector3(34.0, 0.0, -68.0),
		"LowerArm_L": Vector3(22.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-36.0, 0.0, 44.0),
		"LowerArm_R": Vector3(36.0, 0.0, 0.0),
		"Thigh_L": Vector3(20.0, 0.0, -7.0),
		"Shin_L": Vector3(-32.0, 0.0, 0.0),
		"Thigh_R": Vector3(-64.0, 0.0, 16.0),
		"Shin_R": Vector3(-86.0, 0.0, 0.0),
		"Foot_R": Vector3(-32.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, 0.05, -0.06), {
		"Hips": Vector3(12.0, 32.0, 16.0),
		"Spine": Vector3(12.0, 24.0, 14.0),
		"Chest": Vector3(14.0, 28.0, 14.0),
		"Head": Vector3(-10.0, -26.0, -8.0),
		"UpperArm_L": Vector3(-52.0, 0.0, -58.0),
		"LowerArm_L": Vector3(28.0, 0.0, 0.0),
		"UpperArm_R": Vector3(52.0, 0.0, 32.0),
		"LowerArm_R": Vector3(40.0, 0.0, 0.0),
		"Thigh_L": Vector3(-24.0, 0.0, -6.0),
		"Shin_L": Vector3(-22.0, 0.0, 0.0),
		"Thigh_R": Vector3(90.0, -14.0, -22.0),
		"Shin_R": Vector3(-6.0, 0.0, 0.0),
		"Foot_R": Vector3(-34.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.32, Vector3(0.0, -0.04, -0.02), {
		"Hips": Vector3(4.0, 14.0, 6.0),
		"Spine": Vector3(4.0, 10.0, 4.0),
		"UpperArm_L": Vector3(-16.0, 0.0, -26.0),
		"UpperArm_R": Vector3(18.0, 0.0, 18.0),
		"Thigh_L": Vector3(-8.0, 0.0, -4.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
		"Thigh_R": Vector3(40.0, -4.0, -8.0),
		"Shin_R": Vector3(-28.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.48, Vector3(0.0, -0.025, 0.0), {
		"UpperArm_L": Vector3(8.0, 0.0, 9.0),
		"LowerArm_L": Vector3(30.0, 0.0, 7.0),
		"UpperArm_R": Vector3(10.0, 0.0, -9.0),
		"LowerArm_R": Vector3(32.0, 0.0, -7.0),
		"Thigh_L": Vector3(8.0, 0.0, -3.0),
		"Shin_L": Vector3(-16.0, 0.0, 0.0),
		"Thigh_R": Vector3(8.0, 0.0, 3.0),
		"Shin_R": Vector3(-16.0, 0.0, 0.0),
	})
	return anim


func _make_standing_tackle_anim() -> Animation:
	# Quick athletic standing tackle lunge: low center of gravity + stretched right leg ball poke!
	var clip: Dictionary = _create_clip(0.38, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(-8.0, -10.0, 0.0),
		"Spine": Vector3(-14.0, -8.0, 0.0),
		"Chest": Vector3(-12.0, -8.0, 0.0),
		"Head": Vector3(18.0, 12.0, 0.0),
		"UpperArm_L": Vector3(18.0, 0.0, -42.0),
		"LowerArm_L": Vector3(36.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-14.0, 0.0, 34.0),
		"LowerArm_R": Vector3(34.0, 0.0, 0.0),
		"Thigh_L": Vector3(24.0, 0.0, -8.0),
		"Shin_L": Vector3(-48.0, 0.0, 0.0),
		"Thigh_R": Vector3(12.0, 0.0, 6.0),
		"Shin_R": Vector3(-36.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, -0.22, -0.14), {
		"Hips": Vector3(-10.0, 14.0, 6.0),
		"Spine": Vector3(-18.0, 10.0, 4.0),
		"Chest": Vector3(-14.0, 10.0, 4.0),
		"Head": Vector3(22.0, -12.0, 0.0),
		"UpperArm_L": Vector3(-24.0, 0.0, -56.0),
		"LowerArm_L": Vector3(32.0, 0.0, 0.0),
		"UpperArm_R": Vector3(30.0, 0.0, 48.0),
		"LowerArm_R": Vector3(28.0, 0.0, 0.0),
		"Thigh_L": Vector3(-34.0, 0.0, -10.0),
		"Shin_L": Vector3(-48.0, 0.0, 0.0),
		"Foot_L": Vector3(16.0, 0.0, 0.0),
		"Thigh_R": Vector3(74.0, -8.0, 6.0),
		"Shin_R": Vector3(-8.0, 0.0, 0.0),
		"Foot_R": Vector3(-18.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.38, Vector3(0.0, -0.04, 0.0), {
		"UpperArm_L": Vector3(8.0, 0.0, 9.0),
		"LowerArm_L": Vector3(30.0, 0.0, 7.0),
		"UpperArm_R": Vector3(10.0, 0.0, -9.0),
		"LowerArm_R": Vector3(32.0, 0.0, -7.0),
		"Thigh_L": Vector3(8.0, 0.0, -4.0),
		"Shin_L": Vector3(-16.0, 0.0, 0.0),
		"Thigh_R": Vector3(8.0, 0.0, 4.0),
		"Shin_R": Vector3(-16.0, 0.0, 0.0),
	})
	return anim


func _make_slide_tackle_anim() -> Animation:
	# Complete EA FC Slide Tackle: lateral drop onto left hip -> extended sweeping leg along turf -> smooth roll-up recovery!
	var clip: Dictionary = _create_clip(0.78, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 0.00s: Explosive drop launch
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.22, 0.0), {
		"Hips": Vector3(10.0, -14.0, 18.0),
		"Spine": Vector3(-10.0, -10.0, 10.0),
		"Chest": Vector3(-8.0, -8.0, 8.0),
		"Head": Vector3(12.0, 14.0, -14.0),
		"UpperArm_L": Vector3(44.0, 0.0, -46.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(28.0, 0.0, 52.0),
		"LowerArm_R": Vector3(34.0, 0.0, 0.0),
		"Thigh_L": Vector3(42.0, 0.0, -18.0),
		"Shin_L": Vector3(-76.0, 0.0, 0.0),
		"Thigh_R": Vector3(48.0, 0.0, 10.0),
		"Shin_R": Vector3(-22.0, 0.0, 0.0),
	})
	# 0.16s: Full lateral slide on turf — left hip down, left leg tucked under, right leg extended straight forward sweeping ball!
	_add_pose_frame(anim, tr, 0.16, Vector3(0.0, -0.68, -0.06), {
		"Hips": Vector3(58.0, -18.0, 44.0),
		"Spine": Vector3(-14.0, 12.0, -12.0),
		"Chest": Vector3(-16.0, 14.0, -14.0),
		"Neck": Vector3(-12.0, 10.0, -10.0),
		"Head": Vector3(-14.0, 12.0, -12.0),
		# Left arm bracing along turf, right arm raised cleanly for balance
		"UpperArm_L": Vector3(72.0, 0.0, -48.0),
		"LowerArm_L": Vector3(18.0, 0.0, 0.0),
		"UpperArm_R": Vector3(88.0, 0.0, 58.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		# Left leg tucked neatly underneath hip
		"Thigh_L": Vector3(46.0, 22.0, -26.0),
		"Shin_L": Vector3(-104.0, 0.0, 0.0),
		"Foot_L": Vector3(-14.0, 0.0, 0.0),
		# Right tackling leg fully stretched forward skimming the grass!
		"Thigh_R": Vector3(32.0, -8.0, 10.0),
		"Shin_R": Vector3(-6.0, 0.0, 0.0),
		"Foot_R": Vector3(-16.0, -18.0, 0.0),
	})
	# 0.44s: Sustained slide glide & follow-through sweep
	_add_pose_frame(anim, tr, 0.44, Vector3(0.0, -0.66, -0.04), {
		"Hips": Vector3(54.0, -12.0, 40.0),
		"Spine": Vector3(-18.0, 10.0, -10.0),
		"Chest": Vector3(-16.0, 10.0, -10.0),
		"Head": Vector3(-12.0, 8.0, -10.0),
		"UpperArm_L": Vector3(68.0, 0.0, -42.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(76.0, 0.0, 48.0),
		"LowerArm_R": Vector3(38.0, 0.0, 0.0),
		"Thigh_L": Vector3(52.0, 18.0, -22.0),
		"Shin_L": Vector3(-102.0, 0.0, 0.0),
		"Thigh_R": Vector3(42.0, -14.0, 4.0),
		"Shin_R": Vector3(-12.0, 0.0, 0.0),
		"Foot_R": Vector3(-10.0, -12.0, 0.0),
	})
	# 0.62s: Athletic roll-up pushing off turf back onto feet
	_add_pose_frame(anim, tr, 0.62, Vector3(0.0, -0.34, 0.0), {
		"Hips": Vector3(12.0, -4.0, 10.0),
		"Spine": Vector3(-24.0, 0.0, -4.0),
		"Chest": Vector3(-18.0, 0.0, 0.0),
		"Head": Vector3(18.0, 0.0, 0.0),
		"UpperArm_L": Vector3(56.0, 0.0, -24.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(48.0, 0.0, 26.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		"Thigh_L": Vector3(52.0, 0.0, -10.0),
		"Shin_L": Vector3(-86.0, 0.0, 0.0),
		"Thigh_R": Vector3(44.0, 0.0, 10.0),
		"Shin_R": Vector3(-74.0, 0.0, 0.0),
	})
	# 0.78s: Back up in ready athletic stance
	_add_pose_frame(anim, tr, 0.78, Vector3(0.0, -0.03, 0.0), {
		"UpperArm_L": Vector3(8.0, 0.0, 9.0),
		"LowerArm_L": Vector3(30.0, 0.0, 7.0),
		"UpperArm_R": Vector3(10.0, 0.0, -9.0),
		"LowerArm_R": Vector3(32.0, 0.0, -7.0),
		"Thigh_L": Vector3(8.0, 0.0, -3.5),
		"Shin_L": Vector3(-16.0, 0.0, 0.0),
		"Thigh_R": Vector3(8.0, 0.0, 3.5),
		"Shin_R": Vector3(-16.0, 0.0, 0.0),
	})
	return anim


func _make_stepover_anim() -> Animation:
	# Explosive Stepover / Bicicleta: quick scissors sweep around ball + dramatic low shoulder drop & 45-deg cut!
	var clip: Dictionary = _create_clip(0.44, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	# 0.00s: Drop hips low & feint shoulder left
	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(-8.0, -14.0, -10.0),
		"Spine": Vector3(-12.0, -16.0, -12.0),
		"Chest": Vector3(-10.0, -18.0, -10.0),
		"Head": Vector3(12.0, 18.0, 10.0),
		"UpperArm_L": Vector3(24.0, 0.0, -48.0),
		"LowerArm_L": Vector3(48.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-12.0, 0.0, 44.0),
		"LowerArm_R": Vector3(44.0, 0.0, 0.0),
		"Thigh_L": Vector3(24.0, 0.0, -8.0),
		"Shin_L": Vector3(-44.0, 0.0, 0.0),
		"Thigh_R": Vector3(34.0, -18.0, 18.0),
		"Shin_R": Vector3(-56.0, 0.0, 0.0),
	})
	# 0.14s: Right leg sweeps quickly over the ball (classic bicicleta scissors arc!)
	_add_pose_frame(anim, tr, 0.14, Vector3(0.0, -0.13, 0.0), {
		"Hips": Vector3(-10.0, 18.0, 14.0),
		"Spine": Vector3(-14.0, 18.0, 14.0),
		"Chest": Vector3(-12.0, 20.0, 12.0),
		"Head": Vector3(14.0, -18.0, -12.0),
		"UpperArm_L": Vector3(-14.0, 0.0, -56.0),
		"LowerArm_L": Vector3(42.0, 0.0, 0.0),
		"UpperArm_R": Vector3(30.0, 0.0, 52.0),
		"LowerArm_R": Vector3(48.0, 0.0, 0.0),
		"Thigh_L": Vector3(18.0, 0.0, -12.0),
		"Shin_L": Vector3(-42.0, 0.0, 0.0),
		"Thigh_R": Vector3(46.0, 24.0, -24.0),
		"Shin_R": Vector3(-34.0, 0.0, 0.0),
		"Foot_R": Vector3(-12.0, 18.0, 0.0),
	})
	# 0.28s: Explosive outside-foot diagonal exit burst!
	_add_pose_frame(anim, tr, 0.28, Vector3(0.0, -0.06, -0.04), {
		"Hips": Vector3(-12.0, -12.0, 12.0),
		"Spine": Vector3(-14.0, -10.0, 10.0),
		"Chest": Vector3(-12.0, -10.0, 8.0),
		"Head": Vector3(14.0, 12.0, -8.0),
		"UpperArm_L": Vector3(34.0, 0.0, -34.0),
		"LowerArm_L": Vector3(54.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-24.0, 0.0, 34.0),
		"LowerArm_R": Vector3(48.0, 0.0, 0.0),
		"Thigh_L": Vector3(48.0, 0.0, -6.0),
		"Shin_L": Vector3(-36.0, 0.0, 0.0),
		"Thigh_R": Vector3(-28.0, 0.0, 8.0),
		"Shin_R": Vector3(-48.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.44, Vector3(0.0, -0.04, 0.0), {
		"Spine": Vector3(-8.0, 0.0, 0.0),
		"UpperArm_L": Vector3(18.0, 0.0, -14.0),
		"LowerArm_L": Vector3(44.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-14.0, 0.0, 14.0),
		"LowerArm_R": Vector3(44.0, 0.0, 0.0),
		"Thigh_L": Vector3(22.0, 0.0, -3.0),
		"Shin_L": Vector3(-26.0, 0.0, 0.0),
		"Thigh_R": Vector3(-14.0, 0.0, 3.0),
		"Shin_R": Vector3(-28.0, 0.0, 0.0),
	})
	return anim


func _make_roulette_anim() -> Animation:
	# Smooth 360-degree Marseille Roulette: low centered stance + alternating sole drags while HumanModel spins 360!
	var clip: Dictionary = _create_clip(0.56, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(-6.0, 0.0, 0.0),
		"Spine": Vector3(-12.0, 0.0, 0.0),
		"Chest": Vector3(-10.0, 0.0, 0.0),
		"UpperArm_L": Vector3(16.0, 0.0, -48.0),
		"LowerArm_L": Vector3(42.0, 0.0, 0.0),
		"UpperArm_R": Vector3(16.0, 0.0, 48.0),
		"LowerArm_R": Vector3(42.0, 0.0, 0.0),
		"Thigh_L": Vector3(18.0, 0.0, -6.0),
		"Shin_L": Vector3(-36.0, 0.0, 0.0),
		"Thigh_R": Vector3(38.0, 0.0, 6.0),
		"Shin_R": Vector3(-26.0, 0.0, 0.0),
		"Foot_R": Vector3(18.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.24, Vector3(0.0, -0.12, 0.0), {
		"Hips": Vector3(-8.0, 0.0, 0.0),
		"Spine": Vector3(-14.0, 0.0, 0.0),
		"Chest": Vector3(-12.0, 0.0, 0.0),
		"UpperArm_L": Vector3(12.0, 0.0, -62.0),
		"LowerArm_L": Vector3(34.0, 0.0, 0.0),
		"UpperArm_R": Vector3(12.0, 0.0, 62.0),
		"LowerArm_R": Vector3(34.0, 0.0, 0.0),
		"Thigh_L": Vector3(42.0, 0.0, -8.0),
		"Shin_L": Vector3(-32.0, 0.0, 0.0),
		"Foot_L": Vector3(20.0, 0.0, 0.0),
		"Thigh_R": Vector3(-16.0, 0.0, 8.0),
		"Shin_R": Vector3(-52.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.42, Vector3(0.0, -0.07, 0.0), {
		"Hips": Vector3(-10.0, 0.0, 0.0),
		"Spine": Vector3(-12.0, 0.0, 0.0),
		"UpperArm_L": Vector3(26.0, 0.0, -34.0),
		"LowerArm_L": Vector3(46.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-18.0, 0.0, 34.0),
		"LowerArm_R": Vector3(46.0, 0.0, 0.0),
		"Thigh_L": Vector3(-18.0, 0.0, -4.0),
		"Shin_L": Vector3(-42.0, 0.0, 0.0),
		"Thigh_R": Vector3(44.0, 0.0, 4.0),
		"Shin_R": Vector3(-28.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.56, Vector3(0.0, -0.04, 0.0), {
		"Spine": Vector3(-8.0, 0.0, 0.0),
		"UpperArm_L": Vector3(12.0, 0.0, -14.0),
		"LowerArm_L": Vector3(40.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-12.0, 0.0, 14.0),
		"LowerArm_R": Vector3(40.0, 0.0, 0.0),
		"Thigh_L": Vector3(16.0, 0.0, -3.0),
		"Shin_L": Vector3(-22.0, 0.0, 0.0),
		"Thigh_R": Vector3(-12.0, 0.0, 3.0),
		"Shin_R": Vector3(-24.0, 0.0, 0.0),
	})
	return anim


func _make_stunned_anim() -> Animation:
	# Wrong-footed defender caught off-balance by a Stepover/Roulette: wide arms flailing, buckled knees, recovery!
	var clip: Dictionary = _create_clip(0.48, false)
	var anim: Animation = clip["anim"] as Animation
	var tr: Dictionary = clip["tracks"] as Dictionary

	_add_pose_frame(anim, tr, 0.00, Vector3(0.0, -0.10, 0.0), {
		"Hips": Vector3(8.0, -18.0, -14.0),
		"Spine": Vector3(10.0, -16.0, -10.0),
		"Chest": Vector3(10.0, -14.0, -8.0),
		"Head": Vector3(-8.0, 26.0, 12.0),
		"UpperArm_L": Vector3(26.0, 0.0, -68.0),
		"LowerArm_L": Vector3(24.0, 0.0, 0.0),
		"UpperArm_R": Vector3(-16.0, 0.0, 62.0),
		"LowerArm_R": Vector3(32.0, 0.0, 0.0),
		"Thigh_L": Vector3(26.0, 0.0, -16.0),
		"Shin_L": Vector3(-52.0, 0.0, 0.0),
		"Thigh_R": Vector3(-14.0, 0.0, 16.0),
		"Shin_R": Vector3(-38.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.22, Vector3(0.0, -0.14, 0.0), {
		"Hips": Vector3(12.0, -12.0, 10.0),
		"Spine": Vector3(8.0, -10.0, 8.0),
		"Chest": Vector3(8.0, -8.0, 6.0),
		"Head": Vector3(-10.0, 20.0, -10.0),
		"UpperArm_L": Vector3(44.0, 0.0, -54.0),
		"LowerArm_L": Vector3(36.0, 0.0, 0.0),
		"UpperArm_R": Vector3(38.0, 0.0, 58.0),
		"LowerArm_R": Vector3(34.0, 0.0, 0.0),
		"Thigh_L": Vector3(30.0, 0.0, -12.0),
		"Shin_L": Vector3(-56.0, 0.0, 0.0),
		"Thigh_R": Vector3(22.0, 0.0, 14.0),
		"Shin_R": Vector3(-44.0, 0.0, 0.0),
	})
	_add_pose_frame(anim, tr, 0.48, Vector3(0.0, -0.04, 0.0), {
		"UpperArm_L": Vector3(8.0, 0.0, 9.0),
		"LowerArm_L": Vector3(30.0, 0.0, 7.0),
		"UpperArm_R": Vector3(10.0, 0.0, -9.0),
		"LowerArm_R": Vector3(32.0, 0.0, -7.0),
		"Thigh_L": Vector3(10.0, 0.0, -4.0),
		"Shin_L": Vector3(-18.0, 0.0, 0.0),
		"Thigh_R": Vector3(10.0, 0.0, 4.0),
		"Shin_R": Vector3(-18.0, 0.0, 0.0),
	})
	return anim

