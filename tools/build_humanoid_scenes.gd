extends SceneTree
## Headless builder that updates player.tscn, ai_player.tscn, and goalkeeper.tscn
## to instantiate the REAL sculpted Mixamo footballer_human.glb (1.80m outfield, 1.88m GK,
## feet grounded at y=0.0, facing -Z via rotation.y = PI) with reinforced contact shadows
## and real mocap PlayerAnimator while preserving all colliders and APIs.

const FOOTBALLER_GLB: String = "res://assets/models/characters/footballer_human.glb"
const PLAYER_ANIMATOR_SCRIPT: String = "res://src/animation/player_animator.gd"
const SELECTION_RING_SHADER: String = "res://assets/materials/selection_ring.gdshader"
const CONTACT_SHADOW_SHADER: String = "res://assets/materials/contact_shadow.gdshader"
const OUTFIELD_SCALE: float = 1.0          # 1.80 m physical height
const GOALKEEPER_SCALE: float = 1.044444   # 1.88 m physical height (1.88 / 1.80)


func _initialize() -> void:
	var ok_p: bool = _build_player_scene()
	var ok_ai: bool = _build_ai_player_scene()
	var ok_gk: bool = _build_goalkeeper_scene()
	if ok_p and ok_ai and ok_gk:
		print("[build_humanoid_scenes] All 3 real Mixamo humanoid entity scenes built and verified cleanly.")
		quit(0)
	else:
		push_error("[build_humanoid_scenes] One or more scenes failed validation.")
		quit(1)


func _set_owner_recursive(node: Node, root: Node) -> void:
	for child: Node in node.get_children():
		child.owner = root
		# Never recurse into instanced .glb / .tscn subscenes (prevents mesh inlining bloat!)
		if child.scene_file_path.is_empty():
			_set_owner_recursive(child, root)


func _count_nodes(node: Node) -> int:
	var total: int = 1
	for child: Node in node.get_children():
		total += _count_nodes(child)
	return total


func _pack_and_save(root: Node, save_path: String) -> bool:
	_set_owner_recursive(root, root)
	var expected: int = _count_nodes(root)
	var packed: PackedScene = PackedScene.new()
	var err: Error = packed.pack(root)
	if err != OK:
		push_error("[build_humanoid_scenes] Failed to pack %s: err=%d" % [save_path, int(err)])
		root.free()
		return false

	var test_inst: Node = packed.instantiate()
	var got: int = _count_nodes(test_inst)
	test_inst.free()
	root.free()

	if got < expected:
		push_error("[build_humanoid_scenes] Silent node drop on %s: expected=%d got=%d" % [save_path, expected, got])
		return false

	var save_err: Error = ResourceSaver.save(packed, save_path)
	if save_err != OK:
		push_error("[build_humanoid_scenes] Failed to save %s: err=%d" % [save_path, int(save_err)])
		return false
	print("[build_humanoid_scenes] Saved %s (nodes=%d)" % [save_path, got])
	return true


func _add_boot_contact_shadow(
	visual_root: Node3D,
	diameter_m: float = 1.36,
	opacity: float = 0.84,
	core_opacity: float = 0.90
) -> void:
	var shadow: MeshInstance3D = MeshInstance3D.new()
	shadow.name = "ContactShadowMesh"
	shadow.position = Vector3(0.0, 0.015, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var smesh: PlaneMesh = PlaneMesh.new()
	smesh.size = Vector2(diameter_m, diameter_m)
	shadow.mesh = smesh
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = load(CONTACT_SHADOW_SHADER) as Shader
	smat.render_priority = -1
	smat.set_shader_parameter("shadow_opacity", opacity)
	smat.set_shader_parameter("core_opacity", core_opacity)
	smat.set_shader_parameter("core_radius", 0.34)
	smat.set_shader_parameter("ellipse_scale", Vector2(1.0, 1.12))
	smat.set_shader_parameter("shadow_color", Color(0.010, 0.022, 0.016, 1.0))
	shadow.material_override = smat
	visual_root.add_child(shadow)


func _instantiate_real_footballer(scale_mult: float) -> Node3D:
	var glb_scene: PackedScene = load(FOOTBALLER_GLB) as PackedScene
	var human_model: Node3D = glb_scene.instantiate() as Node3D
	human_model.name = "HumanModel"
	# Real Mixamo footballer_human.glb faces +Z locally and has feet at y = 0.000 -> rotate PI to face -Z!
	human_model.position = Vector3.ZERO
	human_model.rotation = Vector3(0.0, PI, 0.0)
	human_model.scale = Vector3.ONE * scale_mult
	return human_model


func _build_player_scene() -> bool:
	var root: CharacterBody3D = CharacterBody3D.new()
	root.name = "Player"
	root.collision_layer = 2
	root.collision_mask = 27
	root.floor_snap_length = 0.2
	root.set_script(load("res://src/gameplay/player_controller.gd"))
	root.set("config", load("res://resources/tuning/default_player_movement.tres"))
	root.set("camera_rig_path", NodePath(""))
	root.set("ball_path", NodePath(""))
	root.set("jersey_number", 10)

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "PlayerCollider"
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.80
	col.shape = cap
	col.position = Vector3(0.0, 0.90, 0.0)
	root.add_child(col)

	var visual_root: Node3D = Node3D.new()
	visual_root.name = "VisualRoot"
	root.add_child(visual_root)

	_add_boot_contact_shadow(visual_root, 1.38, 0.86, 0.92)

	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.name = "SelectionRingMesh"
	ring.position = Vector3(0.0, 0.032, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring_mesh: PlaneMesh = PlaneMesh.new()
	ring_mesh.size = Vector2(1.48, 1.48)
	ring.mesh = ring_mesh
	var ring_mat: ShaderMaterial = ShaderMaterial.new()
	ring_mat.shader = load(SELECTION_RING_SHADER) as Shader
	ring.material_override = ring_mat
	visual_root.add_child(ring)

	visual_root.add_child(_instantiate_real_footballer(OUTFIELD_SCALE))

	var anim_node: Node = Node.new()
	anim_node.name = "PlayerAnimator"
	anim_node.set_script(load(PLAYER_ANIMATOR_SCRIPT))
	anim_node.set("model_root_path", NodePath("../VisualRoot/HumanModel"))
	anim_node.set("is_goalkeeper", false)
	root.add_child(anim_node)

	return _pack_and_save(root, "res://scenes/entities/player.tscn")


func _build_ai_player_scene() -> bool:
	var root: CharacterBody3D = CharacterBody3D.new()
	root.name = "AIPlayer"
	root.collision_layer = 2
	root.collision_mask = 27
	root.floor_snap_length = 0.2
	root.set_script(load("res://src/ai/field_player_ai.gd"))
	root.set("config", load("res://resources/tuning/default_ai_config.tres"))
	root.set("team_id", "RED")
	root.set("role_name", "PRESSER")
	root.set("jersey_number", 4)
	root.set("home_position", Vector3(0.0, 0.0, -10.0))
	root.set("attack_dir_z", 1.0)

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "AIPlayerCollider"
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.80
	col.shape = cap
	col.position = Vector3(0.0, 0.90, 0.0)
	root.add_child(col)

	var nav: NavigationAgent3D = NavigationAgent3D.new()
	nav.name = "NavigationAgent3D"
	nav.path_desired_distance = 0.65
	nav.target_desired_distance = 0.60
	nav.radius = 0.48
	nav.max_speed = 8.4
	root.add_child(nav)

	var visual_root: Node3D = Node3D.new()
	visual_root.name = "VisualRoot"
	root.add_child(visual_root)

	_add_boot_contact_shadow(visual_root, 1.38, 0.86, 0.92)
	visual_root.add_child(_instantiate_real_footballer(OUTFIELD_SCALE))

	var anim_node: Node = Node.new()
	anim_node.name = "PlayerAnimator"
	anim_node.set_script(load(PLAYER_ANIMATOR_SCRIPT))
	anim_node.set("model_root_path", NodePath("../VisualRoot/HumanModel"))
	anim_node.set("is_goalkeeper", false)
	root.add_child(anim_node)

	return _pack_and_save(root, "res://scenes/entities/ai_player.tscn")


func _build_goalkeeper_scene() -> bool:
	var root: CharacterBody3D = CharacterBody3D.new()
	root.name = "Goalkeeper"
	root.collision_layer = 2
	root.collision_mask = 27
	root.floor_snap_length = 0.2
	root.set_script(load("res://src/ai/goalkeeper_ai.gd"))
	root.set("config", load("res://resources/tuning/default_ai_config.tres"))
	root.set("team_id", "RED")
	root.set("jersey_number", 1)
	root.set("goal_line_z", -42.0)
	root.set("defend_dir_z", 1.0)

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "GKCollider"
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.88
	col.shape = cap
	col.position = Vector3(0.0, 0.94, 0.0)
	root.add_child(col)

	var visual_root: Node3D = Node3D.new()
	visual_root.name = "VisualRoot"
	root.add_child(visual_root)

	_add_boot_contact_shadow(visual_root, 1.48, 0.88, 0.94)
	visual_root.add_child(_instantiate_real_footballer(GOALKEEPER_SCALE))

	var anim_node: Node = Node.new()
	anim_node.name = "PlayerAnimator"
	anim_node.set_script(load(PLAYER_ANIMATOR_SCRIPT))
	anim_node.set("model_root_path", NodePath("../VisualRoot/HumanModel"))
	anim_node.set("is_goalkeeper", true)
	root.add_child(anim_node)

	return _pack_and_save(root, "res://scenes/entities/goalkeeper.tscn")
