class_name PlayerAnimator
extends Node
## Real Mixamo Mocap Skeleton3D + AnimationPlayer controller driving the sculpted 24-bone footballer GLB.
## Supports smooth crossfade (0.12s-0.18s) locomotion with velocity-matched speed_scale (zero foot sliding),
## authentic one-shot soccer actions (pass, strike, bicycle kick, tackle, celebration, GK dives),
## dynamic PBR team kits + player skin/hair variety, curved Spine01 back dorsal badge, rain wetness,
## and exact frame-by-frame mocap clip/time recording & scrubbing for 0.4x FC Replay.

const CHARACTER_KIT_SHADER_PATH: String = "res://assets/materials/character_kit.gdshader"
const DORSAL_BADGE_SHADER_PATH: String = "res://assets/materials/dorsal_badge.gdshader"
const REGION_MASK_TEX_PATH: String = "res://assets/textures/characters/footballer_region_mask_1024.png"
const DORSAL_DIGITS_TEX_PATH: String = "res://assets/textures/characters/dorsal_digits_atlas_1024.png"

# Real Mixamo clips verified inside assets/models/characters/footballer_human.glb
const CLIP_IDLE: String = "goalkeeper_idle_2"
const CLIP_GK_IDLE: String = "goalkeeper_idle_2"
const CLIP_JOG_FWD: String = "jog_forward_diagonal"
const CLIP_JOG_ALT: String = "jog_forward_diagonal_2"
const CLIP_JOG_BACK: String = "jog_backward"
const CLIP_KICK_POWER: String = "kick_soccerball"
const CLIP_KICK_PASS: String = "kick_soccerball_2"
const CLIP_BICYCLE: String = "flying_bicycle_kick"
const CLIP_HEADER: String = "header_soccerball"
const CLIP_SLIDE_TACKLE: String = "soccer_tackle_2"
const CLIP_STAND_TACKLE: String = "kick_soccerball_2"
const CLIP_CELEBRATE_RUN: String = "jog_forward_diagonal"
const CLIP_CELEBRATE_ALT: String = "jog_forward_diagonal_2"
const CLIP_STUNNED: String = "fallen_idle"
const CLIP_DEFEAT: String = "header_soccerball_2"
const CLIP_GK_DIVE_LEFT: String = "goalkeeper_body_block"
const CLIP_GK_DIVE_RIGHT: String = "goalkeeper_body_block_2"
const CLIP_GK_DIVE_HIGH_LEFT: String = "goalkeeper_body_block_3"
const CLIP_GK_DIVE_HIGH_RIGHT: String = "goalkeeper_catch_2"
const CLIP_GK_DIVE_HIGH_REACH: String = "goalkeeper_catch_3"
const CLIP_REF_RAISE_CARD: String = "goalkeeper_overhand_throw"

const GK_HIGH_DIVE_THRESHOLD_M: float = 1.15
const GK_MID_DIVE_THRESHOLD_M: float = 0.75

static var FORBIDDEN_CELEBRATION_TOKENS: PackedStringArray = PackedStringArray([
	"fallen",
	"fall",
	"trip",
	"hurt",
	"ground",
	"dive",
	"tackle",
	"body_block",
	"catch",
])

var _looping_clips: PackedStringArray = PackedStringArray([
	"goalkeeper_idle_2",
	"jog_forward_diagonal",
	"jog_forward_diagonal_2",
	"jog_backward",
	"jog_backward_diagonal",
	"jog_backward_diagonal_2",
	"fallen_idle",
])

@export var model_root_path: NodePath
@export var is_goalkeeper: bool = false
@export_range(0.08, 0.25, 0.01) var default_xfade_sec: float = 0.14

# Sprint 12 Phase 2 (player fluidity): locomotion crossfades sit in the smooth 0.15s-0.25s band,
# while one-shot actions blend faster so the contact frame of kicks/tackles stays crisp (FC-style).
@export_range(0.15, 0.25, 0.01) var locomotion_xfade_sec: float = 0.20
@export_range(0.08, 0.18, 0.01) var action_xfade_sec: float = 0.13
@export_range(0.06, 0.16, 0.01) var kick_contact_xfade_sec: float = 0.10
@export_range(0.06, 0.20, 0.01) var gk_dive_xfade_sec: float = 0.12
@export_range(6.0, 24.0, 0.5) var bank_lerp_rate: float = 12.0

# Stride sync (velocity-matched playback so Mixamo feet never slide on the turf).
# PlayerController syncs these from PlayerMovementConfig so tuning stays data-driven.
@export_range(1.2, 3.5, 0.05) var anim_walk_speed_threshold: float = 2.10
@export_range(2.5, 5.5, 0.05) var anim_ref_stride_speed: float = 3.65
@export_range(0.45, 0.80, 0.01) var anim_walk_play_speed_floor: float = 0.58
@export_range(1.8, 3.0, 0.05) var anim_sprint_play_speed_cap: float = 2.40

var _model_root: Node3D = null
var _armature: Node3D = null
var _skeleton: Skeleton3D = null
var _body_mesh: MeshInstance3D = null
var _anim_player: AnimationPlayer = null

var _model_base_yaw: float = PI
var _armature_scale: float = 0.010588236
var _hips_idx: int = -1
var _hips_rest_pos: Vector3 = Vector3(0.0, 96.961, 1.432)

# BoneAttachment3D sockets for gameplay (gloves, feet, head, chest, dorsal badge)
var _head_socket: BoneAttachment3D = null
var _chest_socket: BoneAttachment3D = null
var _left_foot_socket: BoneAttachment3D = null
var _right_foot_socket: BoneAttachment3D = null
var _left_hand_socket: BoneAttachment3D = null
var _right_hand_socket: BoneAttachment3D = null
var _dorsal_socket: BoneAttachment3D = null
var _dorsal_mesh: MeshInstance3D = null
var _dorsal_mat: ShaderMaterial = null

# Cached shaders, textures, and live material instance
var _kit_shader: Shader = null
var _dorsal_shader: Shader = null
var _base_albedo_tex: Texture2D = null
var _region_mask_tex: Texture2D = null
var _dorsal_digits_tex: Texture2D = null
var _kit_material: ShaderMaterial = null
var _appearance_initialized: bool = false
var _is_referee_kit: bool = false
var _current_wetness: float = 0.0
var _loaded_clips: PackedStringArray = PackedStringArray()

# Active gameplay animation state
var _anim_state: String = "Idle"
var _current_clip_name: String = ""
var _last_celebration_clip: String = ""
var _last_kick_clip: String = ""
var _last_gk_dive_clip: String = ""
var _last_gk_dive_height_band: String = "LOW"
var _kick_timer: float = 0.0
var _flick_timer: float = 0.0
var _tackle_timer: float = 0.0
var _skill_timer: float = 0.0
var _skill_move_name: String = "NONE"
var _skill_cut_side: float = 1.0
var _skill_elapsed: float = 0.0
var _skill_duration: float = 0.44
var _stun_timer: float = 0.0
var _header_timer: float = 0.0
var _wall_jump_timer: float = 0.0
var _ref_card_timer: float = 0.0
var _charge_windup_ratio: float = 0.0
var _charge_spin_x: float = 0.0
var _aerial_mode: String = "NONE"
var _aerial_timer: float = 0.0
var _celebration_timer: float = 0.0
var _celebrate_state_name: String = "Celebrate"
var _disappointment_timer: float = 0.0
var _current_bank_rad: float = 0.0
var _locomotion_walk_band: bool = false
var _gk_dive_active: bool = false
var _gk_dive_clip_playing: String = ""
var _replay_mode: bool = false


func _ready() -> void:
	add_to_group("character_animator")
	_kit_shader = load(CHARACTER_KIT_SHADER_PATH) as Shader
	_dorsal_shader = load(DORSAL_BADGE_SHADER_PATH) as Shader
	_region_mask_tex = load(REGION_MASK_TEX_PATH) as Texture2D
	_dorsal_digits_tex = load(DORSAL_DIGITS_TEX_PATH) as Texture2D
	_bind_skeleton_and_setup()
	_sync_initial_wetness()


func _sync_initial_wetness() -> void:
	var w_nodes: Array[Node] = get_tree().get_nodes_in_group("weather_manager")
	if w_nodes.size() > 0 and w_nodes[0].has_method("get_wetness"):
		var w_val: float = float(w_nodes[0].call("get_wetness"))
		set_wetness(w_val)


func set_wetness(wet: float) -> void:
	_current_wetness = clampf(wet, 0.0, 1.0)
	if _kit_material != null:
		_kit_material.set_shader_parameter("wetness", _current_wetness)
	if _dorsal_mat != null:
		_dorsal_mat.set_shader_parameter("wetness", _current_wetness)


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

	_model_base_yaw = _model_root.rotation.y
	_armature = _model_root.get_node_or_null("Armature") as Node3D
	if _armature != null:
		_armature_scale = maxf(_armature.scale.y, 0.001)

	_skeleton = _find_skeleton(_model_root)
	_body_mesh = _find_body_mesh(_model_root)
	_anim_player = _find_animation_player(_model_root)

	if _body_mesh != null:
		_body_mesh.extra_cull_margin = 2.4
		_extract_base_albedo_texture()

	if _skeleton == null:
		push_warning("[PlayerAnimator] Skeleton3D not found under HumanModel.")
		return

	_hips_idx = _skeleton.find_bone("Hips")
	if _hips_idx >= 0:
		_hips_rest_pos = _skeleton.get_bone_rest(_hips_idx).origin

	_create_bone_sockets()
	_build_dorsal_badge()
	_sanitize_and_configure_mocap_library()


func _extract_base_albedo_texture() -> void:
	if _base_albedo_tex != null or _body_mesh == null or _body_mesh.mesh == null:
		return
	if _body_mesh.mesh.get_surface_count() <= 0:
		return
	var orig_mat: Material = _body_mesh.mesh.surface_get_material(0)
	if orig_mat is BaseMaterial3D:
		_base_albedo_tex = (orig_mat as BaseMaterial3D).albedo_texture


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
		if mi.mesh != null and mi.mesh.get_surface_count() >= 1 and mi.name != "DorsalBadgeMesh":
			return mi
	for child: Node in node.get_children():
		var found: MeshInstance3D = _find_body_mesh(child)
		if found != null:
			return found
	return null


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child: Node in node.get_children():
		var found: AnimationPlayer = _find_animation_player(child)
		if found != null:
			return found
	return null


func _find_first_existing_bone(candidates: PackedStringArray) -> String:
	if _skeleton == null:
		return ""
	for bname: String in candidates:
		if _skeleton.find_bone(bname) >= 0:
			return bname
	return ""


func _create_bone_sockets() -> void:
	if _skeleton == null:
		return
	var inv_s: float = 1.0 / maxf(_armature_scale, 0.001)
	var b_head: String = _find_first_existing_bone(PackedStringArray(["Head", "mixamorig_Head"]))
	var b_chest: String = _find_first_existing_bone(PackedStringArray(["Spine01", "Spine", "Spine02", "Chest"]))
	var b_lfoot: String = _find_first_existing_bone(PackedStringArray(["LeftFoot", "Foot_L"]))
	var b_rfoot: String = _find_first_existing_bone(PackedStringArray(["RightFoot", "Foot_R"]))
	var b_lhand: String = _find_first_existing_bone(PackedStringArray(["LeftHand", "Hand_L"]))
	var b_rhand: String = _find_first_existing_bone(PackedStringArray(["RightHand", "Hand_R"]))

	if not b_head.is_empty():
		_head_socket = _ensure_socket("HeadSocket", b_head, Vector3(0.0, 0.10 * inv_s, 0.0))
	if not b_chest.is_empty():
		_chest_socket = _ensure_socket("ChestSocket", b_chest, Vector3(0.0, 0.05 * inv_s, 0.0))
	if not b_lfoot.is_empty():
		_left_foot_socket = _ensure_socket("LeftFootSocket", b_lfoot, Vector3(0.0, 0.08 * inv_s, 0.0))
	if not b_rfoot.is_empty():
		_right_foot_socket = _ensure_socket("RightFootSocket", b_rfoot, Vector3(0.0, 0.08 * inv_s, 0.0))
	if not b_lhand.is_empty():
		_left_hand_socket = _ensure_socket("LeftGloveAnchor", b_lhand, Vector3(0.0, 0.09 * inv_s, 0.0))
	if not b_rhand.is_empty():
		_right_hand_socket = _ensure_socket("RightGloveAnchor", b_rhand, Vector3(0.0, 0.09 * inv_s, 0.0))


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
	marker.position = tip_offset
	att.add_child(marker)
	return att


func _build_dorsal_badge() -> void:
	if _skeleton == null or _dorsal_shader == null:
		return
	# Attach dorsal strictly to mid-upper spine bone (Spine01 at Y=1.29m, or Spine02 fallback)
	var b_spine: String = _find_first_existing_bone(PackedStringArray(["Spine01", "Spine02", "Spine"]))
	if b_spine.is_empty():
		return

	var existing_sock: Node = _skeleton.get_node_or_null("DorsalBadgeSocket")
	if existing_sock is BoneAttachment3D:
		_dorsal_socket = existing_sock as BoneAttachment3D
		_dorsal_mesh = _dorsal_socket.get_node_or_null("DorsalBadgeMesh") as MeshInstance3D
		if _dorsal_mesh != null and _dorsal_mesh.material_override is ShaderMaterial:
			_dorsal_mat = _dorsal_mesh.material_override as ShaderMaterial
		return

	_dorsal_socket = BoneAttachment3D.new()
	_dorsal_socket.name = "DorsalBadgeSocket"
	_dorsal_socket.bone_name = b_spine
	_skeleton.add_child(_dorsal_socket)

	# Build subtly contoured 6x4 back patch in Armature units so it hugs the sculpted back jersey with zero clipping or float!
	var inv_s: float = 1.0 / maxf(_armature_scale, 0.001)
	var half_w: float = 0.112 * inv_s
	var half_h: float = 0.122 * inv_s
	var y_center: float = 0.015 * inv_s
	var z_back: float = -0.157 * inv_s  # ~7mm clear of back shoulder blades & spine surface (-0.145..-0.152m)

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols: int = 6
	var rows: int = 4
	var grid_v: Array[Vector3] = []
	var grid_uv: Array[Vector2] = []
	for r: int in range(rows + 1):
		var v_f: float = float(r) / float(rows)
		var py: float = y_center + lerpf(half_h, -half_h, v_f)
		for c: int in range(cols + 1):
			var u_f: float = float(c) / float(cols)
			# Viewed from behind (-Z looking toward +Z): +X (left shoulder) maps to u=0, -X (right shoulder) maps to u=1
			var px: float = lerpf(half_w, -half_w, u_f)
			# Subtle anatomical back contour: slightly recessed along center spine, curving cleanly over shoulder blades
			var edge_x: float = (u_f - 0.5) * 2.0
			var edge_y: float = (v_f - 0.5) * 2.0
			var z_curve: float = z_back - (edge_x * edge_x) * (0.007 * inv_s) + (edge_y * 0.006 * inv_s)
			grid_v.append(Vector3(px, py, z_curve))
			grid_uv.append(Vector2(u_f, v_f))

	var stride: int = cols + 1
	for r: int in range(rows):
		for c: int in range(cols):
			var i00: int = r * stride + c
			var i10: int = r * stride + (c + 1)
			var i01: int = (r + 1) * stride + c
			var i11: int = (r + 1) * stride + (c + 1)
			# Clockwise from -Z viewpoint -> normal points outward toward -Z!
			st.set_normal(Vector3(0.0, 0.0, -1.0))
			st.set_uv(grid_uv[i00])
			st.add_vertex(grid_v[i00])
			st.set_uv(grid_uv[i10])
			st.add_vertex(grid_v[i10])
			st.set_uv(grid_uv[i11])
			st.add_vertex(grid_v[i11])

			st.set_uv(grid_uv[i00])
			st.add_vertex(grid_v[i00])
			st.set_uv(grid_uv[i11])
			st.add_vertex(grid_v[i11])
			st.set_uv(grid_uv[i01])
			st.add_vertex(grid_v[i01])

	st.generate_normals()
	var badge_mesh: ArrayMesh = st.commit()

	_dorsal_mat = ShaderMaterial.new()
	_dorsal_mat.shader = _dorsal_shader
	if _dorsal_digits_tex != null:
		_dorsal_mat.set_shader_parameter("digits_atlas_tex", _dorsal_digits_tex)
	_dorsal_mat.set_shader_parameter("jersey_number", 10)
	_dorsal_mat.set_shader_parameter("wetness", _current_wetness)

	_dorsal_mesh = MeshInstance3D.new()
	_dorsal_mesh.name = "DorsalBadgeMesh"
	_dorsal_mesh.mesh = badge_mesh
	_dorsal_mesh.material_override = _dorsal_mat
	_dorsal_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dorsal_socket.add_child(_dorsal_mesh)


func _sanitize_and_configure_mocap_library() -> void:
	if _anim_player == null:
		push_warning("[PlayerAnimator] AnimationPlayer not found in real footballer GLB.")
		return

	var orig_list: PackedStringArray = _anim_player.get_animation_list()
	if orig_list.is_empty():
		return

	# Duplicate animations into a clean per-instance library so stripping XZ root motion never mutates shared resources
	var new_lib: AnimationLibrary = AnimationLibrary.new()
	_loaded_clips = PackedStringArray()

	for raw_name: String in orig_list:
		var src_anim: Animation = _anim_player.get_animation(raw_name)
		if src_anim == null:
			continue
		var anim_copy: Animation = src_anim.duplicate(true) as Animation
		if anim_copy == null:
			continue

		var is_loop: bool = _looping_clips.has(raw_name)
		anim_copy.loop_mode = Animation.LOOP_LINEAR if is_loop else Animation.LOOP_NONE

		# Strip horizontal XZ root drift on Hips while preserving authentic vertical Y motion (bounce, crouch, dive drop)!
		var track_count: int = anim_copy.get_track_count()
		for ti: int in range(track_count):
			if anim_copy.track_get_type(ti) != Animation.TYPE_POSITION_3D:
				continue
			var tpath: String = String(anim_copy.track_get_path(ti))
			if tpath.ends_with(":Hips"):
				var key_count: int = anim_copy.track_get_key_count(ti)
				for ki: int in range(key_count):
					var kv: Variant = anim_copy.track_get_key_value(ti, ki)
					if kv is Vector3:
						var v: Vector3 = kv as Vector3
						anim_copy.track_set_key_value(ti, ki, Vector3(0.0, v.y, _hips_rest_pos.z))
				break

		new_lib.add_animation(StringName(raw_name), anim_copy)
		_loaded_clips.append(raw_name)

	if _anim_player.has_animation_library(""):
		_anim_player.remove_animation_library("")
	_anim_player.add_animation_library("", new_lib)
	_anim_player.playback_default_blend_time = locomotion_xfade_sec

	var init_clip: String = _resolve_clip(CLIP_GK_IDLE if is_goalkeeper else CLIP_IDLE)
	_anim_state = "GoalkeeperIdle" if is_goalkeeper else "Idle"
	if not init_clip.is_empty():
		_play_clip(init_clip, 0.0, 1.0 if is_goalkeeper else 0.70, 0.0, true)


func _resolve_clip(preferred: String, fallbacks: PackedStringArray = PackedStringArray()) -> String:
	if _anim_player == null:
		return ""
	if not preferred.is_empty() and _anim_player.has_animation(preferred):
		return preferred
	for fb: String in fallbacks:
		if _anim_player.has_animation(fb):
			return fb
	if _anim_player.has_animation(CLIP_IDLE):
		return CLIP_IDLE
	if _anim_player.has_animation(CLIP_JOG_FWD):
		return CLIP_JOG_FWD
	for clip: String in _loaded_clips:
		if not is_forbidden_celebration_clip(clip):
			return clip
	if _loaded_clips.size() > 0:
		return _loaded_clips[0]
	return ""


static func is_forbidden_celebration_clip(clip_name: String) -> bool:
	var low: String = clip_name.to_lower()
	for tok: String in FORBIDDEN_CELEBRATION_TOKENS:
		if low.contains(tok):
			return true
	return false


func select_safe_celebration_clip(use_alternate: bool = false) -> String:
	# 1. Prefer genuine victory/cheer clip if GLB ever provides one (strictly excluding fall/ground/dive clips)
	var preferred_tokens: PackedStringArray = PackedStringArray(["victory", "cheer", "celebrat"])
	for clip: String in _loaded_clips:
		var low: String = clip.to_lower()
		if is_forbidden_celebration_clip(low):
			continue
		for ptok: String in preferred_tokens:
			if low.contains(ptok):
				return clip
	# 2. Athletic curved celebration run toward sideline/camera (guaranteed upright, zero falling!)
	var run_primary: String = CLIP_CELEBRATE_ALT if use_alternate else CLIP_CELEBRATE_RUN
	var run_secondary: String = CLIP_CELEBRATE_RUN if use_alternate else CLIP_CELEBRATE_ALT
	var resolved: String = _resolve_clip(run_primary, PackedStringArray([run_secondary, CLIP_JOG_FWD, CLIP_IDLE]))
	if is_forbidden_celebration_clip(resolved):
		return CLIP_IDLE
	return resolved


func select_kick_clip(shot_profile: String, power_ratio: float) -> String:
	var prefer_pass_or_finesse: bool = (
		shot_profile == "FINESSE"
		or shot_profile == "PASS"
		or shot_profile == "CROSS"
		or (shot_profile == "STANDARD" and power_ratio < 0.45)
	)
	var search_tokens: PackedStringArray = PackedStringArray(["kick", "strike", "penalty", "pass"])
	if shot_profile == "PENALTY":
		search_tokens = PackedStringArray(["penalty", "kick", "strike"])
	elif prefer_pass_or_finesse:
		if _anim_player != null and _anim_player.has_animation(CLIP_KICK_PASS):
			return CLIP_KICK_PASS
	else:
		if _anim_player != null and _anim_player.has_animation(CLIP_KICK_POWER):
			return CLIP_KICK_POWER

	for tok: String in search_tokens:
		for clip: String in _loaded_clips:
			var low: String = clip.to_lower()
			if low.contains(tok) and not low.contains("bicycle") and not low.contains("drop"):
				return clip
	return _resolve_clip(CLIP_KICK_POWER, PackedStringArray([CLIP_KICK_PASS]))


func _play_clip(
	clip_name: String,
	xfade_sec: float = -1.0,
	speed: float = 1.0,
	seek_time: float = -1.0,
	force_restart: bool = false
) -> void:
	if _anim_player == null or clip_name.is_empty():
		return
	var resolved: String = _resolve_clip(clip_name)
	if resolved.is_empty():
		return
	var blend: float = default_xfade_sec if xfade_sec < 0.0 else xfade_sec
	if force_restart or _current_clip_name != resolved or not _anim_player.is_playing():
		_current_clip_name = resolved
		_anim_player.play(resolved, blend, speed)
		if seek_time >= 0.0:
			_anim_player.seek(seek_time, true)
			if _skeleton != null:
				_skeleton.force_update_all_bone_transforms()
	else:
		_anim_player.speed_scale = speed


func get_loaded_animation_names() -> PackedStringArray:
	return _loaded_clips


func get_active_clip_name() -> String:
	return _current_clip_name


func get_active_clip_time() -> float:
	if _anim_player != null and not _anim_player.current_animation.is_empty():
		return _anim_player.current_animation_position
	return 0.0


func get_last_celebration_clip() -> String:
	return _last_celebration_clip


func get_last_kick_clip() -> String:
	return _last_kick_clip


func get_last_gk_dive_clip() -> String:
	return _last_gk_dive_clip


func get_last_gk_dive_height_band() -> String:
	return _last_gk_dive_height_band


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_bone_count() -> int:
	return _skeleton.get_bone_count() if _skeleton != null else 0


func get_right_hand_socket() -> BoneAttachment3D:
	return _right_hand_socket


func get_left_hand_socket() -> BoneAttachment3D:
	return _left_hand_socket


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

	if not _appearance_initialized or _kit_material == null:
		_extract_base_albedo_texture()
		_kit_material = ShaderMaterial.new()
		_kit_material.shader = _kit_shader
		if _base_albedo_tex != null:
			_kit_material.set_shader_parameter("base_albedo_tex", _base_albedo_tex)
		if _region_mask_tex != null:
			_kit_material.set_shader_parameter("region_mask_tex", _region_mask_tex)
		_kit_material.set_shader_parameter("wetness", _current_wetness)
		_body_mesh.set_surface_override_material(0, _kit_material)
		_appearance_initialized = true

	var is_red: bool = (team_id == "RED")
	var jersey_col: Color
	var accent_col: Color
	var shorts_col: Color
	var socks_col: Color
	var glove_col: Color
	var dorsal_fill_col: Color = Color(0.98, 0.99, 1.0)
	var dorsal_out_col: Color = Color(0.04, 0.06, 0.14)

	if is_gk:
		if is_red:
			# High-contrast Electric Fluo Yellow-Lime GK kit + dark shorts + neon orange gloves
			jersey_col = Color(0.94, 0.88, 0.08)
			accent_col = Color(0.10, 0.12, 0.18)
			shorts_col = Color(0.09, 0.11, 0.16)
			socks_col = Color(0.92, 0.84, 0.10)
			glove_col = Color(1.0, 0.42, 0.10)
			dorsal_fill_col = Color(0.08, 0.10, 0.15)
			dorsal_out_col = Color(0.98, 0.98, 0.98)
		else:
			# High-contrast Neon Emerald Green GK kit + dark shorts + bright cyan gloves
			jersey_col = Color(0.10, 0.88, 0.36)
			accent_col = Color(0.98, 0.98, 1.0)
			shorts_col = Color(0.09, 0.11, 0.16)
			socks_col = Color(0.10, 0.84, 0.34)
			glove_col = Color(0.16, 0.96, 1.0)
			dorsal_fill_col = Color(0.98, 0.99, 1.0)
			dorsal_out_col = Color(0.04, 0.12, 0.08)
	else:
		if is_red:
			# Rojo FC: intense crimson jersey, crisp dark navy shorts, red socks
			jersey_col = Color(0.84, 0.11, 0.16)
			accent_col = Color(0.98, 0.98, 1.0)
			shorts_col = Color(0.10, 0.13, 0.20)
			socks_col = Color(0.80, 0.10, 0.15)
			glove_col = Color(0.88, 0.94, 1.0)
		else:
			# Azul FC: deep electric royal blue jersey, clean white shorts, blue socks
			jersey_col = Color(0.08, 0.30, 0.88)
			accent_col = Color(0.98, 0.80, 0.16)
			shorts_col = Color(0.95, 0.96, 0.99)
			socks_col = Color(0.08, 0.30, 0.88)
			glove_col = Color(0.88, 0.94, 1.0)

	# Individual realistic skin, hair & cleat accents per player dorsal so all 6 players + 2 GKs feel distinct!
	var profile_id: int = custom_profile_seed if custom_profile_seed >= 0 else jersey_number
	var skin_mult: Color = Color(1.0, 1.0, 1.0)
	var skin_dark: float = 0.04
	var hair_col: Color = Color(0.08, 0.06, 0.05)
	var hair_str: float = 0.18
	var boot_col: Color = Color(0.98, 0.56, 0.08)

	if is_gk:
		if is_red:
			skin_mult = Color(1.03, 0.99, 0.95)
			skin_dark = 0.05
			hair_col = Color(0.24, 0.16, 0.10)
			hair_str = 0.45
			boot_col = Color(0.98, 0.84, 0.12)
		else:
			skin_mult = Color(0.96, 0.88, 0.80)
			skin_dark = 0.34
			hair_col = Color(0.05, 0.05, 0.06)
			hair_str = 0.30
			boot_col = Color(0.14, 0.92, 0.46)
	else:
		match profile_id:
			10:
				skin_mult = Color(1.00, 0.96, 0.91)  # Warm Mediterranean / Latino
				skin_dark = 0.08
				hair_col = Color(0.07, 0.05, 0.05)   # Jet espresso
				hair_str = 0.15
				boot_col = Color(1.00, 0.62, 0.06)   # Electric gold-orange
			7:
				skin_mult = Color(0.94, 0.84, 0.76)  # Rich deep brown
				skin_dark = 0.42
				hair_col = Color(0.04, 0.04, 0.05)   # Deep black
				hair_str = 0.25
				boot_col = Color(0.10, 0.86, 1.00)   # Neon cyan
			9:
				skin_mult = Color(1.06, 1.03, 1.01)  # Light fair athletic tone
				skin_dark = 0.00
				hair_col = Color(0.46, 0.34, 0.18)   # Warm sandy blonde-brown
				hair_str = 0.62
				boot_col = Color(0.96, 0.97, 1.00)   # Pearl white
			4:
				skin_mult = Color(0.98, 0.91, 0.84)  # Tanned olive
				skin_dark = 0.18
				hair_col = Color(0.22, 0.14, 0.09)   # Chestnut brown
				hair_str = 0.42
				boot_col = Color(0.92, 0.14, 0.18)   # Crimson
			8:
				skin_mult = Color(0.95, 0.86, 0.78)  # Warm medium-deep brown
				skin_dark = 0.32
				hair_col = Color(0.05, 0.05, 0.06)   # Jet black
				hair_str = 0.22
				boot_col = Color(0.76, 0.98, 0.14)   # Volt lime
			11:
				skin_mult = Color(1.04, 1.00, 0.96)  # Warm light
				skin_dark = 0.02
				hair_col = Color(0.32, 0.18, 0.10)   # Dark auburn
				hair_str = 0.50
				boot_col = Color(0.16, 0.20, 0.28)   # Carbon stealth
			_:
				skin_mult = Color(1.0, 0.96, 0.92)
				skin_dark = float(absi(profile_id) % 3) * 0.14
				hair_col = Color(0.10, 0.08, 0.06)
				hair_str = 0.25
				boot_col = Color(0.94, 0.18, 0.20) if is_red else Color(0.10, 0.76, 1.0)

	_kit_material.set_shader_parameter("jersey_color", jersey_col)
	_kit_material.set_shader_parameter("jersey_accent_color", accent_col)
	_kit_material.set_shader_parameter("shorts_color", shorts_col)
	_kit_material.set_shader_parameter("socks_color", socks_col)
	_kit_material.set_shader_parameter("glove_color", glove_col)
	_kit_material.set_shader_parameter("boot_accent_color", boot_col)
	_kit_material.set_shader_parameter("is_goalkeeper", is_gk)
	_kit_material.set_shader_parameter("is_referee", false)
	_kit_material.set_shader_parameter("skin_tint_mult", skin_mult)
	_kit_material.set_shader_parameter("skin_darkness", skin_dark)
	_kit_material.set_shader_parameter("hair_tint_color", hair_col)
	_kit_material.set_shader_parameter("hair_tint_strength", hair_str)
	_kit_material.set_shader_parameter("wetness", _current_wetness)
	_is_referee_kit = false

	set_dorsal_visible(true)
	if _dorsal_mat != null:
		_dorsal_mat.set_shader_parameter("jersey_number", clampi(jersey_number, 1, 99))
		_dorsal_mat.set_shader_parameter("digit_color", dorsal_fill_col)
		_dorsal_mat.set_shader_parameter("outline_color", dorsal_out_col)
		_dorsal_mat.set_shader_parameter("wetness", _current_wetness)


func apply_referee_appearance() -> void:
	if _body_mesh == null:
		_bind_skeleton_and_setup()
	if _body_mesh == null or _kit_shader == null:
		return

	if not _appearance_initialized or _kit_material == null:
		_extract_base_albedo_texture()
		_kit_material = ShaderMaterial.new()
		_kit_material.shader = _kit_shader
		if _base_albedo_tex != null:
			_kit_material.set_shader_parameter("base_albedo_tex", _base_albedo_tex)
		if _region_mask_tex != null:
			_kit_material.set_shader_parameter("region_mask_tex", _region_mask_tex)
		_body_mesh.set_surface_override_material(0, _kit_material)
		_appearance_initialized = true

	_is_referee_kit = true
	# High-contrast FIFA referee yellow/black kit, black shorts, black socks, classic black boots, ZERO dorsal!
	_kit_material.set_shader_parameter("jersey_color", Color(0.98, 0.84, 0.08))
	_kit_material.set_shader_parameter("jersey_accent_color", Color(0.06, 0.07, 0.09))
	_kit_material.set_shader_parameter("shorts_color", Color(0.06, 0.07, 0.10))
	_kit_material.set_shader_parameter("socks_color", Color(0.06, 0.07, 0.10))
	_kit_material.set_shader_parameter("glove_color", Color(0.10, 0.10, 0.12))
	_kit_material.set_shader_parameter("boot_accent_color", Color(0.10, 0.11, 0.14))
	_kit_material.set_shader_parameter("is_goalkeeper", false)
	_kit_material.set_shader_parameter("is_referee", true)
	_kit_material.set_shader_parameter("skin_tint_mult", Color(0.99, 0.94, 0.89))
	_kit_material.set_shader_parameter("skin_darkness", 0.10)
	_kit_material.set_shader_parameter("hair_tint_color", Color(0.16, 0.14, 0.13))
	_kit_material.set_shader_parameter("hair_tint_strength", 0.35)
	_kit_material.set_shader_parameter("wetness", _current_wetness)

	set_dorsal_visible(false)


func set_dorsal_visible(enabled: bool) -> void:
	if _dorsal_mesh != null:
		_dorsal_mesh.visible = enabled


func is_dorsal_visible() -> bool:
	return _dorsal_mesh != null and _dorsal_mesh.visible


func set_jersey_number(num: int) -> void:
	if _dorsal_mat != null:
		_dorsal_mat.set_shader_parameter("jersey_number", clampi(num, 1, 99))


# ==============================================================================
# PUBLIC GAMEPLAY ANIMATION API (100% COMPATIBLE WITH SPRINTS 1-9A)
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
	_header_timer = 0.0
	_wall_jump_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)

	var target_state: String = "KickFollowThrough"
	var clip: String = select_kick_clip(shot_profile, power_ratio)
	var spd: float = 1.12
	var dur: float = lerpf(0.52, 0.64, clampf(power_ratio, 0.0, 1.0))

	if shot_profile == "FINESSE" or shot_profile == "FREE_KICK":
		target_state = "KickFinesse"
		spd = 1.08
		dur = 0.60
	elif shot_profile == "PENALTY":
		target_state = "KickPenalty"
		spd = 1.12
		dur = 0.62
	elif shot_profile == "POWER":
		target_state = "KickPower"
		spd = 1.18
		dur = 0.62
	elif shot_profile == "PASS" or shot_profile == "CROSS" or power_ratio < 0.45:
		target_state = "KickPass"
		spd = 1.14
		dur = 0.52

	_anim_state = target_state
	_kick_timer = dur
	_last_kick_clip = clip
	# Sprint 12: crisp 0.10s strike crossfade keeps mocap contact readable live and in 0.4x FC Replay.
	_play_clip(clip, kick_contact_xfade_sec, spd, 0.0, true)


func trigger_header(duration_sec: float = 0.65) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_wall_jump_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_header_timer = maxf(duration_sec, 0.45)
	_anim_state = "Header"
	_last_kick_clip = CLIP_HEADER
	_play_clip(CLIP_HEADER, kick_contact_xfade_sec, 1.45, 0.18, true)


func trigger_wall_jump(duration_sec: float = 0.62) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_tackle_timer = 0.0
	_stun_timer = 0.0
	_wall_jump_timer = maxf(duration_sec, 0.45)
	_anim_state = "WallJump"
	_play_clip(CLIP_HEADER, action_xfade_sec, 1.35, 0.25, true)


func trigger_referee_card(duration_sec: float = 1.85) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_tackle_timer = 0.0
	_stun_timer = 0.0
	_celebration_timer = 0.0
	_ref_card_timer = maxf(duration_sec, 0.65)
	_anim_state = "RefereeCard"
	# Play overhand throw clip slowed cleanly through its overhead right-hand peak (t=1.44..1.52, RightHandY=1.78m > HeadY=1.43m)!
	_play_clip(CLIP_REF_RAISE_CARD, action_xfade_sec, 0.06, 1.44, true)


func stop_referee_card() -> void:
	_ref_card_timer = 0.0
	if _anim_state == "RefereeCard":
		_anim_state = "Idle"
		_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.72)


func trigger_standing_tackle(duration_sec: float = 0.38) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_charge_windup_ratio = 0.0
	_tackle_timer = maxf(duration_sec, 0.28)
	_anim_state = "StandingTackle"
	_play_clip(CLIP_STAND_TACKLE, action_xfade_sec, 1.30, 0.05, true)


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
		_model_root.rotation.y = _model_base_yaw
		_model_root.rotation.z = 0.0
	_anim_state = "SlideTackle"
	# Start at 0.24s right as the athlete drops cleanly into the ground slide!
	_play_clip(CLIP_SLIDE_TACKLE, action_xfade_sec, 1.35, 0.24, true)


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
	if move_name == "ROULETTE":
		_anim_state = "Roulette"
	elif move_name == "ELASTICO":
		_anim_state = "Elastico"
	else:
		_anim_state = "Stepover"
	_play_clip(CLIP_JOG_ALT, action_xfade_sec, 1.75, 0.0, true)


func trigger_stunned(duration_sec: float = 0.45) -> void:
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_charge_windup_ratio = 0.0
	_stun_timer = maxf(duration_sec, 0.25)
	_anim_state = "Stunned"
	_play_clip(CLIP_STUNNED, action_xfade_sec, 1.0, 0.0, true)


func trigger_flick_up() -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_flick_timer = 0.34
	_anim_state = "FlickUp"
	_play_clip(CLIP_KICK_PASS, kick_contact_xfade_sec, 1.35, 0.04, true)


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
	if mode_name == "CHILENA":
		_aerial_timer = 0.84
		_anim_state = "BicycleKick"
		_last_kick_clip = CLIP_BICYCLE
		_play_clip(CLIP_BICYCLE, kick_contact_xfade_sec, 0.92, 0.0, true)
	elif mode_name == "CABEZA":
		# Phase 4: jumping HEADER redirect on falling crosses (same mocap pipeline as AI corner headers)
		_aerial_timer = 0.70
		_anim_state = "Header"
		_last_kick_clip = CLIP_HEADER
		_play_clip(CLIP_HEADER, kick_contact_xfade_sec, 1.30, 0.14, true)
	else:
		_aerial_timer = 0.64
		_anim_state = "Volley"
		_last_kick_clip = CLIP_KICK_POWER
		_play_clip(CLIP_KICK_POWER, kick_contact_xfade_sec, 1.15, 0.0, true)


func trigger_celebration(duration_sec: float = 2.2, use_alternate_stride: bool = false) -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_stun_timer = 0.0
	_header_timer = 0.0
	_wall_jump_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_current_bank_rad = 0.0
	if _model_root != null:
		_model_root.rotation.z = 0.0
		_model_root.rotation.y = _model_base_yaw
	_celebration_timer = maxf(duration_sec, 0.6)
	_celebrate_state_name = "CelebrateRun"
	_anim_state = _celebrate_state_name

	# Strictly forbid any fallen/fall/trip/hurt/ground/dive/tackle clips -> upright athletic celebration run!
	var safe_clip: String = select_safe_celebration_clip(use_alternate_stride)
	_last_celebration_clip = safe_clip
	_play_clip(safe_clip, action_xfade_sec, 1.48, 0.0, true)


func stop_celebration() -> void:
	_celebration_timer = 0.0
	if _anim_state == "Celebrate" or _anim_state == "CelebrateRun" or _anim_state == "CelebrateKneeSlide":
		_anim_state = "Idle"
		_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)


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
		_model_root.rotation.y = _model_base_yaw
	_disappointment_timer = maxf(duration_sec, 0.6)
	_anim_state = "Defeat"
	_play_clip(CLIP_DEFEAT, locomotion_xfade_sec, 0.65, 0.0, true)


func stop_disappointment() -> void:
	_disappointment_timer = 0.0
	if _anim_state == "Defeat":
		_anim_state = "Idle"
		_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)


func trigger_goalkeeper_dive(dive_dir_local_x: float, target_height_m: float = 1.2) -> void:
	_gk_dive_active = true
	var is_right: bool = dive_dir_local_x >= 0.0
	var is_high: bool = target_height_m >= GK_HIGH_DIVE_THRESHOLD_M
	var is_mid: bool = (not is_high) and target_height_m >= GK_MID_DIVE_THRESHOLD_M
	_last_gk_dive_height_band = "HIGH" if is_high else ("MID" if is_mid else "LOW")
	if is_high:
		_anim_state = "GoalkeeperDiveHighR" if is_right else "GoalkeeperDiveHighL"
	elif is_mid:
		_anim_state = "GoalkeeperDiveMidR" if is_right else "GoalkeeperDiveMidL"
	else:
		_anim_state = "GoalkeeperDiveR" if is_right else "GoalkeeperDiveL"

	# Height-banded GK dive clip selection (Phase 3 adds an explicit MID band):
	# LOW  (< 0.75m): crisp ground stretch body_block (left) / body_block_2 (right)
	# MID  (0.75-1.15m): full-effort ground stretch, deeper seek + slower playback for reach
	# HIGH (>= 1.15m): elevated reach body_block_3 (left) / catch_2 or catch_3 (right / upper-90)
	var seek_t: float = 0.16
	var play_spd: float = 1.50
	if is_high:
		if target_height_m >= 1.65 and absf(dive_dir_local_x) <= 0.65:
			_gk_dive_clip_playing = _resolve_clip(CLIP_GK_DIVE_HIGH_REACH, PackedStringArray([CLIP_GK_DIVE_HIGH_RIGHT, CLIP_GK_DIVE_RIGHT]))
			seek_t = 0.30
			play_spd = 1.32
		elif is_right:
			if target_height_m >= 1.62:
				_gk_dive_clip_playing = _resolve_clip(CLIP_GK_DIVE_HIGH_REACH, PackedStringArray([CLIP_GK_DIVE_HIGH_RIGHT, CLIP_GK_DIVE_RIGHT]))
				seek_t = 0.28
				play_spd = 1.35
			else:
				_gk_dive_clip_playing = _resolve_clip(CLIP_GK_DIVE_HIGH_RIGHT, PackedStringArray([CLIP_GK_DIVE_RIGHT]))
				seek_t = 0.08
				play_spd = 1.20
		else:
			_gk_dive_clip_playing = _resolve_clip(CLIP_GK_DIVE_HIGH_LEFT, PackedStringArray([CLIP_GK_DIVE_LEFT]))
			seek_t = 0.20
			play_spd = 1.48
	else:
		_gk_dive_clip_playing = _resolve_clip(CLIP_GK_DIVE_RIGHT if is_right else CLIP_GK_DIVE_LEFT)
		if is_mid:
			# Phase 3 MID band: deeper stretch into the same ground clip for half-height strikes
			seek_t = 0.22
			play_spd = 1.38
		else:
			seek_t = 0.18
			play_spd = 1.55

	_last_gk_dive_clip = _gk_dive_clip_playing
	_play_clip(_gk_dive_clip_playing, gk_dive_xfade_sec, play_spd, seek_t, true)


func hold_goalkeeper_turf_pose() -> void:
	_anim_state = "GoalkeeperTurfHold"
	if _anim_player != null and not _gk_dive_clip_playing.is_empty() and _anim_player.current_animation == _gk_dive_clip_playing:
		_anim_player.speed_scale = 0.25


func trigger_goalkeeper_recover() -> void:
	_gk_dive_active = false
	_anim_state = "GoalkeeperRecover"
	# Smooth 0.28s crossfade from grounded dive pose back to upright goalkeeper stance (zero sudden snap!)
	_play_clip(CLIP_GK_IDLE, 0.28, 0.92, 0.0, false)


func trigger_goalkeeper_idle() -> void:
	_gk_dive_active = false
	_gk_dive_clip_playing = ""
	_anim_state = "GoalkeeperIdle"
	_play_clip(CLIP_GK_IDLE, 0.26, 1.0)


func force_idle_instant() -> void:
	_aerial_mode = "NONE"
	_aerial_timer = 0.0
	_kick_timer = 0.0
	_flick_timer = 0.0
	_tackle_timer = 0.0
	_skill_timer = 0.0
	_skill_move_name = "NONE"
	_stun_timer = 0.0
	_header_timer = 0.0
	_wall_jump_timer = 0.0
	_ref_card_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_current_bank_rad = 0.0
	_gk_dive_active = false
	_gk_dive_clip_playing = ""
	if _model_root != null:
		_model_root.rotation = Vector3(0.0, _model_base_yaw, 0.0)
	_anim_state = "GoalkeeperIdle" if is_goalkeeper else "Idle"
	_play_clip(CLIP_GK_IDLE if is_goalkeeper else CLIP_IDLE, 0.0, 1.0 if is_goalkeeper else 0.70, 0.0, true)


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


func is_referee_showing_card() -> bool:
	return _ref_card_timer > 0.0


func get_animation_state() -> String:
	return _anim_state


# ==============================================================================
# LIVE LOCOMOTION & GOALKEEPER UPDATE (ZERO FOOT SLIDING + SMOOTH CROSSFADES)
# ==============================================================================

func update_locomotion(
	delta: float,
	horizontal_speed: float,
	base_speed: float,
	sprint_speed: float,
	is_sprinting: bool,
	turn_bank: float,
	body_pitch: float = 0.0
) -> void:
	if _replay_mode or _anim_player == null:
		return

	# Subtle cornering banking on HumanModel while strictly preserving base forward orientation (_model_base_yaw = PI).
	# Sprint 12: body_pitch adds a gentle forward inertia lean on sprint launches; both smoothly decay on actions.
	var target_bank: float = clampf(turn_bank, -0.22, 0.22)
	var target_pitch: float = clampf(body_pitch, -0.09, 0.09)
	if (
		_aerial_timer > 0.0
		or _gk_dive_active
		or _celebration_timer > 0.0
		or _tackle_timer > 0.0
		or _stun_timer > 0.0
		or _wall_jump_timer > 0.0
		or _header_timer > 0.0
		or _ref_card_timer > 0.0
		or _kick_timer > 0.0
		or _flick_timer > 0.0
		or _disappointment_timer > 0.0
	):
		target_bank = 0.0
		target_pitch = 0.0
	elif _skill_timer > 0.0 and (_skill_move_name == "STEPOVER" or _skill_move_name == "ELASTICO"):
		var u_sk: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
		if _skill_move_name == "ELASTICO":
			# Phase 6 (Sprint 17): elastico body feint — counter-lean ~22 deg toward the
			# fake side (0 -> 0.5 phase), then snap the roll into the real exit side (0.5 -> 1).
			var u_feint: float = clampf(u_sk / 0.5, 0.0, 1.0)
			var u_exit: float = clampf((u_sk - 0.5) / 0.5, 0.0, 1.0)
			target_bank = _skill_cut_side * sin(u_feint * PI * 0.5) * 0.38
			target_bank += -_skill_cut_side * sin(u_exit * PI) * 0.30
		else:
			target_bank = -_skill_cut_side * sin(u_sk * PI) * 0.26
		target_pitch = 0.0
	_current_bank_rad = lerpf(_current_bank_rad, target_bank, 1.0 - exp(-bank_lerp_rate * delta))
	if _model_root != null:
		_model_root.rotation.z = _current_bank_rad
		_model_root.rotation.x = lerpf(_model_root.rotation.x, target_pitch, 1.0 - exp(-bank_lerp_rate * delta))
		if _skill_timer > 0.0 and _skill_move_name == "ROULETTE":
			var u_r: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
			var ease_r: float = u_r * u_r * (3.0 - 2.0 * u_r)
			_model_root.rotation.y = _model_base_yaw + _skill_cut_side * TAU * ease_r
		else:
			_model_root.rotation.y = lerp_angle(_model_root.rotation.y, _model_base_yaw, 1.0 - exp(-18.0 * delta))

	# Priority 0: Referee Card Hold
	if _ref_card_timer > 0.0:
		_ref_card_timer = maxf(0.0, _ref_card_timer - delta)
		if _ref_card_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.72)
		return

	# Priority 1: Aerial acrobatics (Volley / BicycleKick)
	if _aerial_timer > 0.0:
		_aerial_timer = maxf(0.0, _aerial_timer - delta)
		if _aerial_timer <= 0.0:
			_aerial_mode = "NONE"
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 1B: Header / Wall Jump
	if _header_timer > 0.0:
		_header_timer = maxf(0.0, _header_timer - delta)
		if _header_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	if _wall_jump_timer > 0.0:
		_wall_jump_timer = maxf(0.0, _wall_jump_timer - delta)
		if _wall_jump_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 2: Goal Celebration (upright athletic run, velocity-matched stride, zero falling!)
	if _celebration_timer > 0.0:
		_celebration_timer = maxf(0.0, _celebration_timer - delta)
		if _anim_player != null and _current_clip_name == _last_celebration_clip:
			var cel_spd_scale: float = clampf(horizontal_speed / 3.4, 0.95, 1.78)
			_anim_player.speed_scale = cel_spd_scale
		if _celebration_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 3: Conceded Goal Disappointment
	if _disappointment_timer > 0.0:
		_disappointment_timer = maxf(0.0, _disappointment_timer - delta)
		if _disappointment_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 4: Stunned / Wrong-foot knocked off balance
	if _stun_timer > 0.0:
		_stun_timer = maxf(0.0, _stun_timer - delta)
		if _stun_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 5: Standing / Slide Tackle
	if _tackle_timer > 0.0:
		_tackle_timer = maxf(0.0, _tackle_timer - delta)
		if _tackle_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 6: Skill Move (Stepover / Marseille Roulette)
	if _skill_timer > 0.0:
		_skill_elapsed += delta
		_skill_timer = maxf(0.0, _skill_timer - delta)
		if _skill_timer <= 0.0:
			_skill_move_name = "NONE"
			_anim_state = "Locomotion"
		return

	# Priority 7: Kick follow-through
	if _kick_timer > 0.0:
		_kick_timer = maxf(0.0, _kick_timer - delta)
		if _kick_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 8: Flick-Up
	if _flick_timer > 0.0:
		_flick_timer = maxf(0.0, _flick_timer - delta)
		if _flick_timer <= 0.0:
			_anim_state = "Idle"
			_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)
		return

	# Priority 9: Shot Charge AimWindUp (live pose progress coupled to power_ratio!)
	if _charge_windup_ratio > 0.01:
		_anim_state = "AimWindUp"
		var clip_w: String = _resolve_clip(CLIP_KICK_POWER)
		if not clip_w.is_empty():
			if _current_clip_name != clip_w:
				_current_clip_name = clip_w
				_anim_player.play(clip_w, 0.08, 0.0)
			_anim_player.speed_scale = 0.0
			var windup_t: float = lerpf(0.04, 0.18, _charge_windup_ratio)
			_anim_player.seek(windup_t, true)
		return

	# Priority 10: Locomotion (Walk / Dribble / Run / Sprint) vs Breathing Idle
	if horizontal_speed > 0.42:
		_anim_state = "Locomotion"
		# Velocity-matched mocap playback: stride length calibrated to real ground speed so feet NEVER slide!
		var ref_stride: float = maxf(anim_ref_stride_speed, 1.2)
		var play_spd: float = clampf(
			pow(horizontal_speed / ref_stride, 0.85) * (1.06 if is_sprinting else 1.02),
			anim_walk_play_speed_floor,
			anim_sprint_play_speed_cap
		)
		if horizontal_speed > maxf(sprint_speed * 0.78, 6.6):
			play_spd = clampf(play_spd, 1.55, anim_sprint_play_speed_cap)
		# Short-stride walk band uses the alternate diagonal jog (hysteresis avoids crossfade flicker)
		if horizontal_speed < anim_walk_speed_threshold:
			_locomotion_walk_band = true
		elif horizontal_speed > anim_walk_speed_threshold * 1.25:
			_locomotion_walk_band = false
		var run_clip: String = CLIP_JOG_ALT if _locomotion_walk_band else CLIP_JOG_FWD
		_play_clip(run_clip, locomotion_xfade_sec, play_spd)
	else:
		_anim_state = "Idle"
		_play_clip(CLIP_IDLE, locomotion_xfade_sec, 0.70)


func update_goalkeeper_state(
	delta: float,
	gk_state: String,
	horizontal_speed: float,
	_dive_dir_local_x: float
) -> void:
	if _replay_mode or _anim_player == null:
		return
	if _model_root != null:
		_model_root.rotation.z = lerpf(_model_root.rotation.z, 0.0, 1.0 - exp(-12.0 * delta))
		_model_root.rotation.y = lerp_angle(_model_root.rotation.y, _model_base_yaw, 1.0 - exp(-14.0 * delta))

	if gk_state == "DIVING" or gk_state == "RECOVER":
		return

	# Agile goal-line shuffle vs ready athletic idle stance
	if horizontal_speed > 0.95:
		_anim_state = "GoalkeeperIdle"
		_play_clip(CLIP_JOG_ALT, locomotion_xfade_sec, clampf(horizontal_speed / 2.9, 0.62, 1.55))
	else:
		_anim_state = "GoalkeeperIdle"
		_play_clip(CLIP_GK_IDLE, 0.16, 1.0)


# ==============================================================================
# INSTANT REPLAY RING-BUFFER RECORDING & EXACT 0.4x MOCAP PLAYBACK
# ==============================================================================

# --- Sprint 12 QA / telemetry accessors ---------------------------------------
func get_current_speed_scale() -> float:
	if _anim_player != null and not _anim_player.current_animation.is_empty():
		return _anim_player.speed_scale
	return 1.0


func get_locomotion_blend_sec() -> float:
	return locomotion_xfade_sec


func get_body_bank_rad() -> float:
	return _current_bank_rad


func get_body_pitch_rad() -> float:
	return _model_root.rotation.x if _model_root != null else 0.0


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if _anim_player != null:
		if enabled:
			_anim_player.speed_scale = 0.0
		else:
			_anim_player.speed_scale = 1.0
			if not _current_clip_name.is_empty() and _anim_player.has_animation(_current_clip_name):
				_anim_player.play(_current_clip_name, 0.08, 1.0)


func capture_skeleton_pose() -> Dictionary:
	var rots: Array[Quaternion] = []
	var hips_pos: Vector3 = _hips_rest_pos
	if _skeleton != null:
		var bcount: int = _skeleton.get_bone_count()
		rots.resize(bcount)
		for i: int in range(bcount):
			rots[i] = _skeleton.get_bone_pose_rotation(i)
		if _hips_idx >= 0:
			hips_pos = _skeleton.get_bone_pose_position(_hips_idx)
	var mrot: Vector3 = _model_root.rotation if _model_root != null else Vector3(0.0, _model_base_yaw, 0.0)
	return {
		"anim_name": _current_clip_name,
		"anim_time": get_active_clip_time(),
		"anim_state": _anim_state,
		"hips_pos": hips_pos,
		"bone_rots": rots,
		"model_rot": mrot,
	}


func apply_replay_pose(
	pose_a: Dictionary,
	pose_b: Dictionary,
	alpha: float,
	override_clip_a: String = "",
	override_time_a: float = -1.0,
	override_clip_b: String = "",
	override_time_b: float = -1.0
) -> void:
	if _skeleton == null:
		return
	var t: float = clampf(alpha, 0.0, 1.0)
	var clip_a: String = override_clip_a if not override_clip_a.is_empty() else str(pose_a.get("anim_name", ""))
	var clip_b: String = override_clip_b if not override_clip_b.is_empty() else str(pose_b.get("anim_name", clip_a))
	var ta: float = override_time_a if override_time_a >= 0.0 else float(pose_a.get("anim_time", 0.0))
	var tb: float = override_time_b if override_time_b >= 0.0 else float(pose_b.get("anim_time", ta))

	# When both keyframes belong to the same continuous mocap clip, scrub AnimationPlayer directly for exact native curve playback!
	var used_direct_clip: bool = false
	if _anim_player != null and not clip_a.is_empty() and clip_a == clip_b and _anim_player.has_animation(clip_a):
		var anim_res: Animation = _anim_player.get_animation(clip_a)
		var dt_clip: float = tb - ta
		if anim_res != null and absf(dt_clip) <= 0.55:
			var interp_t: float = clampf(lerpf(ta, tb, t), 0.0, maxf(anim_res.length - 0.001, 0.0))
			if _anim_player.current_animation != clip_a:
				_anim_player.play(clip_a, 0.0)
			_anim_player.speed_scale = 0.0
			_anim_player.seek(interp_t, true)
			_skeleton.force_update_all_bone_transforms()
			_current_clip_name = clip_a
			used_direct_clip = true

	# Across clip boundaries or loop wraps, smoothly SLERP exact 24-bone quaternions + Hips Y while keeping active clip synced!
	if not used_direct_clip:
		var hips_a: Vector3 = pose_a.get("hips_pos", _hips_rest_pos) as Vector3
		var hips_b: Vector3 = pose_b.get("hips_pos", hips_a) as Vector3
		if _hips_idx >= 0:
			_skeleton.set_bone_pose_position(_hips_idx, hips_a.lerp(hips_b, t))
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
		_skeleton.force_update_all_bone_transforms()
		_current_clip_name = clip_b if (t >= 0.45 and not clip_b.is_empty()) else clip_a

	if _model_root != null:
		var mra: Vector3 = pose_a.get("model_rot", Vector3(0.0, _model_base_yaw, 0.0)) as Vector3
		var mrb: Vector3 = pose_b.get("model_rot", mra) as Vector3
		_model_root.rotation = Vector3(
			lerp_angle(mra.x, mrb.x, t),
			lerp_angle(mra.y, mrb.y, t),
			lerp_angle(mra.z, mrb.z, t)
		)
