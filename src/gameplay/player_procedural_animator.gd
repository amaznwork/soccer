class_name PlayerProceduralAnimator
extends Node
## Procedural Roblox-style athletic animation for Idle, Run, Sprint, and Kick (AnimationTree-ready for Sprint 3).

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

var _kick_timer: float = 0.0
var _kick_duration: float = 0.36
var _kick_power: float = 0.5
var _kick_spin_x: float = 0.0
var _charge_windup_ratio: float = 0.0
var _charge_spin_x: float = 0.0


func _ready() -> void:
	if pelvis_pivot != null:
		_pelvis_base_y = pelvis_pivot.position.y


func set_charge_windup(power_ratio: float, spin_x: float = 0.0) -> void:
	_charge_windup_ratio = clampf(power_ratio, 0.0, 1.0)
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)


func trigger_kick(power_ratio: float, spin_x: float = 0.0) -> void:
	_kick_power = clampf(power_ratio, 0.15, 1.0)
	_kick_spin_x = clampf(spin_x, -1.0, 1.0)
	_kick_duration = lerpf(0.34, 0.42, _kick_power)
	_kick_timer = _kick_duration
	_charge_windup_ratio = 0.0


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

	# Progressive athletic wind-up curve (clear even at 50% charge, fully coiled at 100%)
	var kick_active: bool = _kick_timer > 0.0
	var windup: float = 0.0
	if _charge_windup_ratio > 0.01 and not kick_active:
		windup = clampf(pow(_charge_windup_ratio, 0.68), 0.0, 1.0)

	# Compute continuous 3-phase kick whip + follow-through + smooth recovery (~0.35-0.42s)
	var kick_progress: float = 0.0
	var kick_whip_env: float = 0.0
	var kick_follow_env: float = 0.0
	if kick_active:
		_kick_timer = maxf(0.0, _kick_timer - delta)
		kick_progress = clampf(1.0 - (_kick_timer / maxf(_kick_duration, 0.01)), 0.0, 1.0)
		if kick_progress < 0.24:
			# Explosive whip forward from coiled wind-up into impact
			kick_whip_env = smoothstep(0.0, 0.24, kick_progress)
			kick_follow_env = kick_whip_env * 0.85
		elif kick_progress < 0.62:
			# Athletic follow-through hold with leg sweeping across and torso rotating into curve
			kick_whip_env = 1.0
			kick_follow_env = 1.0
		else:
			# Smooth eased recovery back to IDLE / RUN
			var rec_t: float = 1.0 - smoothstep(0.62, 1.0, kick_progress)
			kick_whip_env = rec_t
			kick_follow_env = rec_t

	# Positive curve_follow for left curve (spin_x < 0), negative for right curve (spin_x > 0)
	var curve_follow: float = clampf(-_kick_spin_x, -1.0, 1.0)
	var kick_amp: float = lerpf(0.75, 1.15, _kick_power)

	# 1. Pelvis bounce, hip opening & athletic drop
	if pelvis_pivot != null:
		var idle_bob: float = sin(_idle_phase) * 0.018
		var run_bob: float = absf(s) * lerpf(0.055, 0.095, sprint_ratio)
		var target_y: float = _pelvis_base_y + lerpf(idle_bob, run_bob - 0.02, move_ratio)
		var target_pelvis_yaw: float = 0.0
		var target_pelvis_roll: float = turn_bank

		if windup > 0.001:
			target_y = _pelvis_base_y - 0.085 * windup
			target_pelvis_yaw = -0.24 * windup
			target_pelvis_roll = 0.10 * windup
		elif kick_active:
			target_y = lerpf(target_y, _pelvis_base_y - 0.04, kick_follow_env)
			target_pelvis_yaw = lerpf(0.0, (0.30 + 0.14 * curve_follow) * kick_amp, kick_follow_env)
			target_pelvis_roll = lerpf(turn_bank, (0.14 + 0.08 * curve_follow) * kick_amp, kick_follow_env)

		pelvis_pivot.position.y = lerpf(pelvis_pivot.position.y, target_y, blend)
		pelvis_pivot.rotation.y = lerpf(pelvis_pivot.rotation.y, target_pelvis_yaw, blend)
		pelvis_pivot.rotation.z = lerpf(pelvis_pivot.rotation.z, clampf(target_pelvis_roll, -0.32, 0.32), blend)

	# 2. Torso athletic lean, shoulder wind-up coil & curve-aware follow-through twist
	if torso_pivot != null:
		var target_lean: float = -lerpf(0.02, lerpf(0.16, 0.30, sprint_ratio), move_ratio)
		var target_twist: float = -s * lerpf(0.10, 0.20, sprint_ratio) * move_ratio
		var target_side_lean: float = 0.0

		if windup > 0.001:
			# Negative Y twist drives opposite (left) shoulder forward & pulls striking (right) shoulder back
			target_lean = lerpf(target_lean, -0.22 * windup, 0.88)
			target_twist = lerpf(target_twist, -0.60 * windup, 0.92)
			target_side_lean = 0.15 * windup
		elif kick_active:
			# Positive Y twist drives right shoulder through toward the curve direction
			target_lean = lerpf(target_lean, 0.16 * kick_amp, kick_follow_env)
			target_twist = lerpf(target_twist, (0.58 + 0.24 * curve_follow) * kick_amp, kick_follow_env)
			target_side_lean = lerpf(0.0, (0.20 + 0.12 * curve_follow) * kick_amp, kick_follow_env)

		var torso_blend: float = 1.0 - exp(-22.0 * delta) if kick_active else blend
		torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, target_lean, torso_blend)
		torso_pivot.rotation.y = lerpf(torso_pivot.rotation.y, target_twist, torso_blend)
		torso_pivot.rotation.z = lerpf(torso_pivot.rotation.z, target_side_lean, torso_blend)

	# 3. Head stays locked onto target/goal against torso twist
	if head_pivot != null:
		var target_head_pitch: float = lerpf(0.0, lerpf(0.10, 0.18, sprint_ratio), move_ratio)
		var target_head_yaw: float = clampf(-turn_bank * 0.7, -0.25, 0.25)
		if windup > 0.001:
			target_head_pitch = 0.16 * windup
			target_head_yaw = 0.62 * windup
		elif kick_active:
			target_head_pitch = lerpf(target_head_pitch, -0.08 * kick_amp, kick_follow_env)
			target_head_yaw = lerpf(target_head_yaw, -0.42 * kick_amp, kick_follow_env)
		head_pivot.rotation.x = lerpf(head_pivot.rotation.x, target_head_pitch, blend)
		head_pivot.rotation.y = lerpf(head_pivot.rotation.y, target_head_yaw, blend)

	# 4. Legs: +X swings leg FORWARD (-Z), -X swings leg BACKWARD (+Z), -X bends knee BACKWARD naturally
	var leg_amp: float = lerpf(0.62, 0.98, sprint_ratio) * move_ratio
	var l_hip_x: float = s * leg_amp
	var r_hip_x: float = -s * leg_amp
	var l_hip_z: float = -0.03
	var r_hip_z: float = 0.03

	var l_knee_x: float = -clampf((-c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)
	var r_knee_x: float = -clampf((c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)

	if windup > 0.001:
		# Striking right leg coils boldly backward with bent knee; left plant foot braces forward
		r_hip_x = lerpf(r_hip_x, -0.94 * windup, 0.92)
		r_knee_x = lerpf(r_knee_x, -1.28 * windup, 0.92)
		r_hip_z = lerpf(r_hip_z, 0.20 * windup, 0.90)
		l_hip_x = lerpf(l_hip_x, 0.26 * windup, 0.85)
		l_knee_x = lerpf(l_knee_x, -0.34 * windup, 0.85)
		l_hip_z = lerpf(l_hip_z, -0.08 * windup, 0.85)
	elif kick_active:
		# Smooth whip forward + cross-body curve follow-through
		var whip_hip: float = lerpf(0.95, 1.38, _kick_power)
		var cross_sweep_z: float = -(0.22 + 0.24 * curve_follow) * kick_amp
		r_hip_x = lerpf(r_hip_x, whip_hip, kick_whip_env)
		r_knee_x = lerpf(r_knee_x, -0.14, kick_whip_env)
		r_hip_z = lerpf(r_hip_z, cross_sweep_z, kick_follow_env)
		l_hip_x = lerpf(l_hip_x, -0.24 * kick_amp, kick_follow_env)
		l_knee_x = lerpf(l_knee_x, -0.26 * kick_amp, kick_follow_env)
		l_hip_z = lerpf(l_hip_z, -0.06, kick_follow_env)

	var leg_blend: float = 1.0 - exp(-26.0 * delta) if kick_active else blend
	if left_leg_pivot != null:
		left_leg_pivot.rotation.x = lerpf(left_leg_pivot.rotation.x, l_hip_x, leg_blend)
		left_leg_pivot.rotation.z = lerpf(left_leg_pivot.rotation.z, l_hip_z, leg_blend)
	if right_leg_pivot != null:
		right_leg_pivot.rotation.x = lerpf(right_leg_pivot.rotation.x, r_hip_x, leg_blend)
		right_leg_pivot.rotation.z = lerpf(right_leg_pivot.rotation.z, r_hip_z, leg_blend)
	if left_knee_pivot != null:
		left_knee_pivot.rotation.x = lerpf(left_knee_pivot.rotation.x, l_knee_x, leg_blend)
	if right_knee_pivot != null:
		right_knee_pivot.rotation.x = lerpf(right_knee_pivot.rotation.x, r_knee_x, leg_blend)

	# 5. Arms: left outward is -Z, right outward is +Z, natural forward elbow bend is +X
	var arm_amp: float = lerpf(0.55, 0.95, sprint_ratio) * move_ratio
	var idle_arm_sway: float = sin(_idle_phase * 0.75) * 0.04
	var l_arm_x: float = lerpf(idle_arm_sway, -s * arm_amp, move_ratio)
	var r_arm_x: float = lerpf(-idle_arm_sway, s * arm_amp, move_ratio)
	var l_arm_z: float = -(0.12 + 0.08 * move_ratio)
	var r_arm_z: float = (0.12 + 0.08 * move_ratio)
	var l_elbow_x: float = lerpf(0.18, lerpf(0.65, 1.08, sprint_ratio), move_ratio)
	var r_elbow_x: float = l_elbow_x

	if windup > 0.001:
		# Athletic open-arm counterbalance: left arm forward & wide, right arm back & wide
		l_arm_x = lerpf(l_arm_x, 0.54 * windup, 0.92)
		l_arm_z = lerpf(l_arm_z, -0.82 * windup, 0.92)
		l_elbow_x = lerpf(l_elbow_x, 0.38, 0.85)
		r_arm_x = lerpf(r_arm_x, -0.48 * windup, 0.92)
		r_arm_z = lerpf(r_arm_z, 0.66 * windup, 0.92)
		r_elbow_x = lerpf(r_elbow_x, 0.56, 0.85)
	elif kick_active:
		# Counter-swing balance arms on follow-through
		l_arm_x = lerpf(l_arm_x, -0.68 * kick_amp, kick_follow_env)
		l_arm_z = lerpf(l_arm_z, -0.78 * kick_amp, kick_follow_env)
		l_elbow_x = lerpf(l_elbow_x, 0.42, kick_follow_env)
		r_arm_x = lerpf(r_arm_x, 0.62 * kick_amp, kick_follow_env)
		r_arm_z = lerpf(r_arm_z, 0.44 * kick_amp, kick_follow_env)
		r_elbow_x = lerpf(r_elbow_x, 0.58, kick_follow_env)

	if left_arm_pivot != null:
		left_arm_pivot.rotation.x = lerpf(left_arm_pivot.rotation.x, l_arm_x, leg_blend)
		left_arm_pivot.rotation.z = lerpf(left_arm_pivot.rotation.z, l_arm_z, leg_blend)
	if right_arm_pivot != null:
		right_arm_pivot.rotation.x = lerpf(right_arm_pivot.rotation.x, r_arm_x, leg_blend)
		right_arm_pivot.rotation.z = lerpf(right_arm_pivot.rotation.z, r_arm_z, leg_blend)
	if left_forearm_pivot != null:
		left_forearm_pivot.rotation.x = lerpf(left_forearm_pivot.rotation.x, l_elbow_x, blend)
	if right_forearm_pivot != null:
		right_forearm_pivot.rotation.x = lerpf(right_forearm_pivot.rotation.x, r_elbow_x, blend)
