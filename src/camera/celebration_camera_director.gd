class_name CelebrationCameraDirector
extends Node
## Phase 6 (Sprint 17) — Dynamic Goal Celebration Broadcast Camera.
## Close-up orbital tracking shot on the celebrating scorer, driven through
## FollowCamera's cinematic override pipeline (the same one the broadcast
## intro crane uses), so the live gameplay rig resumes cleanly on exit.

signal celebration_camera_started(scorer: Node3D)

const ORBIT_RADIUS_M: float = 4.2
const ORBIT_HEIGHT_START_M: float = 1.75
const ORBIT_HEIGHT_END_M: float = 2.35
const ORBIT_SWEEP_DEG: float = 38.0
const LOOK_HEIGHT_M: float = 1.25
const RUN_DIR_LEAD_M: float = 0.5
const CLOSEUP_FOV_DEG: float = 42.0
const POS_SMOOTH_RATE: float = 3.8

var _camera_rig: FollowCamera = null

var _target: Node3D = null
var _active: bool = false
var _elapsed: float = 0.0
var _duration: float = 2.6
var _sweep_sign: float = 1.0
var _smoothed_pos: Vector3 = Vector3.ZERO
var _has_smoothed: bool = false


func _ready() -> void:
	add_to_group("celebration_camera_director")


func set_references(camera_rig: FollowCamera) -> void:
	_camera_rig = camera_rig


func is_celebration_camera_active() -> bool:
	return _active


func start_celebration_focus(scorer: Node3D, duration_sec: float = 2.6) -> void:
	if scorer == null or not is_instance_valid(scorer) or _camera_rig == null:
		return
	_target = scorer
	_duration = maxf(duration_sec, 0.8)
	_elapsed = 0.0
	_has_smoothed = false
	# Sweep toward pitch center for a broadcast-grade orbit arc.
	_sweep_sign = 1.0 if scorer.global_position.x >= 0.0 else -1.0
	_active = true
	var facing: Vector3 = _get_target_facing()
	var start_pos: Vector3 = _target.global_position - facing * ORBIT_RADIUS_M + Vector3.UP * ORBIT_HEIGHT_START_M
	var start_look: Vector3 = _target.global_position + Vector3.UP * LOOK_HEIGHT_M + facing * RUN_DIR_LEAD_M
	_camera_rig.enter_cinematic_override(start_pos, start_look, CLOSEUP_FOV_DEG)
	celebration_camera_started.emit(scorer)


func stop_celebration_focus() -> void:
	if not _active:
		return
	_active = false
	_target = null
	if _camera_rig != null:
		_camera_rig.exit_cinematic_override()


func _physics_process(delta: float) -> void:
	if not _active or _camera_rig == null:
		return
	if _target == null or not is_instance_valid(_target):
		stop_celebration_focus()
		return

	_elapsed += delta
	var u: float = clampf(_elapsed / maxf(_duration, 0.5), 0.0, 1.0)
	var facing: Vector3 = _get_target_facing()

	# 38-degree orbital sweep behind the celebrant, rising 1.75 m -> 2.35 m.
	var sweep_rad: float = deg_to_rad(ORBIT_SWEEP_DEG)
	var angle: float = (-0.5 + u) * sweep_rad * _sweep_sign
	var back: Vector3 = (Basis(Vector3.UP, angle) * -facing).normalized()
	var height: float = lerpf(ORBIT_HEIGHT_START_M, ORBIT_HEIGHT_END_M, u)
	var desired_pos: Vector3 = _target.global_position + back * ORBIT_RADIUS_M + Vector3.UP * height
	if not _has_smoothed:
		_smoothed_pos = desired_pos
		_has_smoothed = true
	else:
		_smoothed_pos = _smoothed_pos.lerp(desired_pos, 1.0 - exp(-POS_SMOOTH_RATE * delta))

	var look_target: Vector3 = _target.global_position + Vector3.UP * LOOK_HEIGHT_M + facing * RUN_DIR_LEAD_M
	_camera_rig.update_cinematic_override(_smoothed_pos, look_target, CLOSEUP_FOV_DEG)


func _get_target_facing() -> Vector3:
	if _target == null:
		return Vector3.FORWARD
	if _target.has_method("get_facing_direction"):
		var f: Vector3 = _target.call("get_facing_direction") as Vector3
		var flat_f: Vector3 = Vector3(f.x, 0.0, f.z)
		if flat_f.length_squared() > 0.001:
			return flat_f.normalized()
	if "velocity" in _target:
		var v: Vector3 = _target.get("velocity") as Vector3
		var flat_v: Vector3 = Vector3(v.x, 0.0, v.z)
		if flat_v.length_squared() > 0.04:
			return flat_v.normalized()
	return Vector3.FORWARD
