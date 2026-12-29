class_name TurfScuffManager
extends Node3D
## Reusable pool of persistent turf scuff / slide-tackle skid marks rendered cleanly at Y=0.015 in gl_compatibility.

signal scuff_created(world_center: Vector3, length_m: float, total_created: int)

const SCUFF_SHADER_PATH: String = "res://assets/materials/turf_scuff.gdshader"

@export_range(8, 64, 1) var pool_size: int = 24
@export_range(30.0, 600.0, 10.0) var hold_duration_sec: float = 180.0
@export_range(5.0, 120.0, 5.0) var fade_duration_sec: float = 45.0
@export_range(0.008, 0.030, 0.001) var ground_y_offset: float = 0.015

var _shader: Shader = null
var _plane_mesh: PlaneMesh = null
var _scuff_nodes: Array[MeshInstance3D] = []
var _scuff_materials: Array[ShaderMaterial] = []
var _scuff_ages: PackedFloat32Array = PackedFloat32Array()
var _scuff_active: Array[bool] = []
var _next_slot: int = 0
var _total_scuffs_created: int = 0


func _ready() -> void:
	add_to_group("turf_scuff_manager")
	top_level = true
	global_transform = Transform3D.IDENTITY
	_ensure_pool()


func _ensure_pool() -> void:
	if not _scuff_nodes.is_empty():
		return
	_shader = load(SCUFF_SHADER_PATH) as Shader
	_plane_mesh = PlaneMesh.new()
	_plane_mesh.size = Vector2(1.0, 1.0)

	_scuff_ages.resize(pool_size)
	_scuff_active.clear()
	for i: int in range(pool_size):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "TurfScuff_%02d" % i
		mi.mesh = _plane_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var smat: ShaderMaterial = ShaderMaterial.new()
		if _shader != null:
			smat.shader = _shader
		smat.set_shader_parameter("fade_alpha", 1.0)
		smat.set_shader_parameter("seed_offset", float(i) * 7.31)
		mi.material_override = smat
		add_child(mi)
		_scuff_nodes.append(mi)
		_scuff_materials.append(smat)
		_scuff_ages[i] = 0.0
		_scuff_active.append(false)


func spawn_slide_scuff(
	start_world: Vector3,
	end_world: Vector3,
	slide_dir_override: Vector3 = Vector3.ZERO,
	width_m: float = 0.56
) -> MeshInstance3D:
	_ensure_pool()
	if _scuff_nodes.is_empty():
		return null

	var flat_start: Vector3 = Vector3(start_world.x, 0.0, start_world.z)
	var flat_end: Vector3 = Vector3(end_world.x, 0.0, end_world.z)
	var delta_vec: Vector3 = flat_end - flat_start
	var raw_len: float = delta_vec.length()

	var dir: Vector3 = Vector3.FORWARD
	if raw_len > 0.08:
		dir = delta_vec / raw_len
	elif slide_dir_override.length_squared() > 0.001:
		var flat_ov: Vector3 = Vector3(slide_dir_override.x, 0.0, slide_dir_override.z)
		dir = flat_ov.normalized() if flat_ov.length_squared() > 0.001 else Vector3.FORWARD

	var length_m: float = clampf(raw_len + 0.70, 1.65, 3.25)
	var center_xz: Vector3 = (flat_start + flat_end) * 0.5
	if raw_len < 0.35:
		center_xz = flat_start + dir * (length_m * 0.42)

	var slot: int = _next_slot
	_next_slot = (_next_slot + 1) % pool_size

	var mi: MeshInstance3D = _scuff_nodes[slot]
	var smat: ShaderMaterial = _scuff_materials[slot]

	# Tiny per-slot Y micro-offset prevents any Z-fighting between overlapping slide tackles
	var y_pos: float = ground_y_offset + float(slot % 8) * 0.00035
	var yaw: float = atan2(-dir.x, -dir.z)
	mi.global_position = Vector3(center_xz.x, y_pos, center_xz.z)
	mi.rotation = Vector3(0.0, yaw, 0.0)
	mi.scale = Vector3(clampf(width_m, 0.35, 0.90), 1.0, length_m)
	mi.visible = true

	_scuff_ages[slot] = 0.0
	_scuff_active[slot] = true
	_total_scuffs_created += 1

	if smat != null:
		smat.set_shader_parameter("fade_alpha", 1.0)
		smat.set_shader_parameter("seed_offset", float(_total_scuffs_created) * 11.17)

	scuff_created.emit(mi.global_position, length_m, _total_scuffs_created)
	return mi


func _process(delta: float) -> void:
	var total_life: float = hold_duration_sec + maxf(fade_duration_sec, 1.0)
	for i: int in range(_scuff_nodes.size()):
		if not _scuff_active[i]:
			continue
		_scuff_ages[i] += delta
		var age: float = _scuff_ages[i]
		if age >= total_life:
			_scuff_active[i] = false
			_scuff_nodes[i].visible = false
		elif age > hold_duration_sec:
			var fade_u: float = clampf((age - hold_duration_sec) / maxf(fade_duration_sec, 1.0), 0.0, 1.0)
			if _scuff_materials[i] != null:
				_scuff_materials[i].set_shader_parameter("fade_alpha", 1.0 - fade_u)


func clear_all_scuffs() -> void:
	for i: int in range(_scuff_nodes.size()):
		_scuff_active[i] = false
		_scuff_ages[i] = 0.0
		_scuff_nodes[i].visible = false


func get_active_scuff_count() -> int:
	var count: int = 0
	for active: bool in _scuff_active:
		if active:
			count += 1
	return count


func get_total_scuffs_created() -> int:
	return _total_scuffs_created
