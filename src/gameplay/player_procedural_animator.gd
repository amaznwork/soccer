class_name PlayerProceduralAnimator
extends Node
## Procedural Roblox-style athletic animation for Idle, Run, and Sprint (AnimationTree-ready for Sprint 3).

@export var procedural_enabled: bool = true

@export var pelvis_pivot: Node3D
@export var torso_pivot: Node3D
@export var head_pivot: Node3D
@export var left_arm_pivot: Node3D
@export var right_arm_pivot: Node3D
@export var left_forearm_pivot: Node3D
@export var right_forearm_pivot: Node3D
@export var left_leg_pivot: Node3D
@export var right_leg_pivot: Node3D
@export var left_knee_pivot: Node3D
@export var right_knee_pivot: Node3D

var _cycle_phase: float = 0.0
var _idle_phase: float = 0.0
var _pelvis_base_y: float = 0.88


func _ready() -> void:
	if pelvis_pivot != null:
		_pelvis_base_y = pelvis_pivot.position.y


func update_locomotion(delta: float, horizontal_speed: float, base_speed: float, sprint_speed: float, is_sprinting: bool, turn_bank: float) -> void:
	if not procedural_enabled:
		return

	var move_ratio: float = clampf(horizontal_speed / maxf(base_speed, 0.1), 0.0, 1.0)
	var sprint_ratio: float = 0.0
	if is_sprinting and horizontal_speed > base_speed * 0.65:
		sprint_ratio = clampf((horizontal_speed - base_speed * 0.5) / maxf(sprint_speed - base_speed * 0.5, 0.1), 0.0, 1.0)

	_idle_phase += delta * 2.4
	var stride_freq: float = lerpf(6.5, 13.8, clampf(horizontal_speed / maxf(sprint_speed, 0.1), 0.0, 1.0))
	if move_ratio > 0.05:
		_cycle_phase = fmod(_cycle_phase + delta * stride_freq, TAU)

	var s: float = sin(_cycle_phase)
	var c: float = cos(_cycle_phase)
	var blend: float = 1.0 - exp(-14.0 * delta)

	# Pelvis vertical bounce & subtle roll
	if pelvis_pivot != null:
		var idle_bob: float = sin(_idle_phase) * 0.018
		var run_bob: float = absf(s) * lerpf(0.055, 0.095, sprint_ratio)
		var target_y: float = _pelvis_base_y + lerpf(idle_bob, run_bob - 0.02, move_ratio)
		pelvis_pivot.position.y = lerpf(pelvis_pivot.position.y, target_y, blend)
		pelvis_pivot.rotation.z = lerpf(pelvis_pivot.rotation.z, clampf(turn_bank, -0.22, 0.22), blend)

	# Torso forward lean & athletic counter-twist
	if torso_pivot != null:
		var target_lean: float = -lerpf(0.02, lerpf(0.16, 0.30, sprint_ratio), move_ratio)
		var target_twist: float = -s * lerpf(0.10, 0.20, sprint_ratio) * move_ratio
		torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, target_lean, blend)
		torso_pivot.rotation.y = lerpf(torso_pivot.rotation.y, target_twist, blend)

	# Head stabilizes slightly against torso lean
	if head_pivot != null:
		var target_head_pitch: float = lerpf(0.0, lerpf(0.10, 0.20, sprint_ratio), move_ratio)
		var target_head_yaw: float = clampf(-turn_bank * 0.7, -0.25, 0.25)
		head_pivot.rotation.x = lerpf(head_pivot.rotation.x, target_head_pitch, blend)
		head_pivot.rotation.y = lerpf(head_pivot.rotation.y, target_head_yaw, blend)

	# Leg swing & knee flexion
	var leg_amp: float = lerpf(0.62, 0.98, sprint_ratio) * move_ratio
	var l_hip_x: float = s * leg_amp
	var r_hip_x: float = -s * leg_amp

	# Bend knee backward (+X rotation since forward is -Z) mostly on lift/recovery phase
	var l_knee_x: float = clampf((-c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)
	var r_knee_x: float = clampf((c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)

	if left_leg_pivot != null:
		left_leg_pivot.rotation.x = lerpf(left_leg_pivot.rotation.x, l_hip_x, blend)
	if right_leg_pivot != null:
		right_leg_pivot.rotation.x = lerpf(right_leg_pivot.rotation.x, r_hip_x, blend)
	if left_knee_pivot != null:
		left_knee_pivot.rotation.x = lerpf(left_knee_pivot.rotation.x, l_knee_x, blend)
	if right_knee_pivot != null:
		right_knee_pivot.rotation.x = lerpf(right_knee_pivot.rotation.x, r_knee_x, blend)

	# Opposite arm drive & elbow tuck
	var arm_amp: float = lerpf(0.55, 0.95, sprint_ratio) * move_ratio
	var idle_arm_sway: float = sin(_idle_phase * 0.75) * 0.04
	var l_arm_x: float = lerpf(idle_arm_sway, -s * arm_amp, move_ratio)
	var r_arm_x: float = lerpf(-idle_arm_sway, s * arm_amp, move_ratio)
	var elbow_bend: float = -lerpf(0.14, lerpf(0.65, 1.15, sprint_ratio), move_ratio)

	if left_arm_pivot != null:
		left_arm_pivot.rotation.x = lerpf(left_arm_pivot.rotation.x, l_arm_x, blend)
		left_arm_pivot.rotation.z = lerpf(left_arm_pivot.rotation.z, 0.10 + 0.06 * move_ratio, blend)
	if right_arm_pivot != null:
		right_arm_pivot.rotation.x = lerpf(right_arm_pivot.rotation.x, r_arm_x, blend)
		right_arm_pivot.rotation.z = lerpf(right_arm_pivot.rotation.z, -(0.10 + 0.06 * move_ratio), blend)
	if left_forearm_pivot != null:
		left_forearm_pivot.rotation.x = lerpf(left_forearm_pivot.rotation.x, elbow_bend, blend)
	if right_forearm_pivot != null:
		right_forearm_pivot.rotation.x = lerpf(right_forearm_pivot.rotation.x, elbow_bend, blend)
