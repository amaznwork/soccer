class_name PlayerProceduralAnimator
extends Node
## Procedural Roblox-style athletic animation for Idle, Run, Sprint, and Kick (AnimationTree-ready for Sprint 3).

@export var procedural_enabled: bool = true
@export var animation_tree: AnimationTree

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

var _flick_timer: float = 0.0
var _flick_duration: float = 0.28

# Acrobatic aerial state (VOLEA or CHILENA)
var _aerial_mode: String = "NONE"
var _aerial_elapsed: float = 0.0
var _aerial_duration: float = 0.88
var _aerial_contact_time: float = 0.18
var _aerial_target_height: float = 1.90
var _aerial_spin_x: float = 0.0

var _anim_state: String = "Locomotion"
var _celebration_timer: float = 0.0
var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 2.2
var _disappointment_timer: float = 0.0
var _disappointment_elapsed: float = 0.0


func _ready() -> void:
	if pelvis_pivot != null:
		_pelvis_base_y = pelvis_pivot.position.y


func set_charge_windup(power_ratio: float, spin_x: float = 0.0) -> void:
	_charge_windup_ratio = clampf(power_ratio, 0.0, 1.0)
	_charge_spin_x = clampf(spin_x, -1.0, 1.0)


func trigger_kick(power_ratio: float, spin_x: float = 0.0) -> void:
	_aerial_mode = "NONE"
	_flick_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_kick_power = clampf(power_ratio, 0.15, 1.0)
	_kick_spin_x = clampf(spin_x, -1.0, 1.0)
	_kick_duration = lerpf(0.34, 0.42, _kick_power)
	_kick_timer = _kick_duration
	_charge_windup_ratio = 0.0
	_anim_state = "KickGround"


func trigger_flick_up() -> void:
	_aerial_mode = "NONE"
	_kick_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_flick_duration = 0.28
	_flick_timer = _flick_duration
	_anim_state = "FlickUp"


func trigger_aerial_kick(mode_name: String, contact_time: float, target_height: float, spin_x: float = 0.0) -> void:
	_kick_timer = 0.0
	_flick_timer = 0.0
	_celebration_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_aerial_mode = mode_name
	_aerial_elapsed = 0.0
	_aerial_contact_time = clampf(contact_time, 0.10, 0.28)
	_aerial_target_height = clampf(target_height, 0.70, 2.60)
	_aerial_spin_x = clampf(spin_x, -1.0, 1.0)
	_aerial_duration = 0.90 if mode_name == "CHILENA" else 0.72
	_anim_state = "KickBicycle" if mode_name == "CHILENA" else "KickVolley"


func trigger_celebration(duration_sec: float = 2.2) -> void:
	_aerial_mode = "NONE"
	_kick_timer = 0.0
	_flick_timer = 0.0
	_disappointment_timer = 0.0
	_charge_windup_ratio = 0.0
	_celebration_duration = maxf(duration_sec, 0.6)
	_celebration_timer = _celebration_duration
	_celebration_elapsed = 0.0
	_anim_state = "Celebrate"


func stop_celebration() -> void:
	_celebration_timer = 0.0
	if _anim_state == "Celebrate":
		_anim_state = "Locomotion"


func trigger_disappointment(duration_sec: float = 2.2) -> void:
	_aerial_mode = "NONE"
	_kick_timer = 0.0
	_flick_timer = 0.0
	_celebration_timer = 0.0
	_charge_windup_ratio = 0.0
	_disappointment_timer = maxf(duration_sec, 0.6)
	_disappointment_elapsed = 0.0
	_anim_state = "Disappointed"


func stop_disappointment() -> void:
	_disappointment_timer = 0.0
	if _anim_state == "Disappointed":
		_anim_state = "Locomotion"


func is_aerial_animating() -> bool:
	return _aerial_mode != "NONE"


func is_celebrating() -> bool:
	return _celebration_timer > 0.0


func is_disappointed() -> bool:
	return _disappointment_timer > 0.0


func get_animation_state() -> String:
	return _anim_state


func update_locomotion(delta: float, horizontal_speed: float, base_speed: float, sprint_speed: float, is_sprinting: bool, turn_bank: float) -> void:
	if not procedural_enabled:
		return

	if _aerial_mode != "NONE":
		_update_aerial_animation(delta)
		return

	if _celebration_timer > 0.0:
		_update_celebration_animation(delta, horizontal_speed, base_speed)
		return

	if _disappointment_timer > 0.0:
		_update_disappointment_animation(delta, horizontal_speed, base_speed)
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

	# Flick-up envelope
	var flick_active: bool = _flick_timer > 0.0
	var flick_env: float = 0.0
	if flick_active:
		_flick_timer = maxf(0.0, _flick_timer - delta)
		var fp: float = 1.0 - (_flick_timer / maxf(_flick_duration, 0.01))
		flick_env = sin(clampf(fp, 0.0, 1.0) * PI)
		if _flick_timer <= 0.0:
			_anim_state = "Locomotion"

	# Progressive athletic wind-up curve (clear even at 50% charge, fully coiled at 100%)
	var kick_active: bool = _kick_timer > 0.0
	var windup: float = 0.0
	if _charge_windup_ratio > 0.01 and not kick_active and not flick_active:
		windup = clampf(pow(_charge_windup_ratio, 0.68), 0.0, 1.0)

	# Compute continuous 3-phase kick whip + follow-through + smooth recovery (~0.35-0.42s)
	var kick_progress: float = 0.0
	var kick_whip_env: float = 0.0
	var kick_follow_env: float = 0.0
	if kick_active:
		_kick_timer = maxf(0.0, _kick_timer - delta)
		kick_progress = clampf(1.0 - (_kick_timer / maxf(_kick_duration, 0.01)), 0.0, 1.0)
		if kick_progress < 0.24:
			kick_whip_env = smoothstep(0.0, 0.24, kick_progress)
			kick_follow_env = kick_whip_env * 0.85
		elif kick_progress < 0.62:
			kick_whip_env = 1.0
			kick_follow_env = 1.0
		else:
			var rec_t: float = 1.0 - smoothstep(0.62, 1.0, kick_progress)
			kick_whip_env = rec_t
			kick_follow_env = rec_t
		if _kick_timer <= 0.0:
			_anim_state = "Locomotion"
	elif not flick_active:
		_anim_state = "Locomotion"

	var curve_follow: float = clampf(-_kick_spin_x, -1.0, 1.0)
	var kick_amp: float = lerpf(0.75, 1.15, _kick_power)

	# 1. Pelvis bounce, hip opening & athletic drop (always recovers pitch X cleanly to 0)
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
		elif flick_active:
			target_y = _pelvis_base_y + 0.04 * flick_env

		pelvis_pivot.position.y = lerpf(pelvis_pivot.position.y, target_y, blend)
		pelvis_pivot.rotation.x = lerpf(pelvis_pivot.rotation.x, 0.0, blend)
		pelvis_pivot.rotation.y = lerpf(pelvis_pivot.rotation.y, target_pelvis_yaw, blend)
		pelvis_pivot.rotation.z = lerpf(pelvis_pivot.rotation.z, clampf(target_pelvis_roll, -0.32, 0.32), blend)

	# 2. Torso athletic lean, shoulder wind-up coil & curve-aware follow-through twist
	if torso_pivot != null:
		var target_lean: float = -lerpf(0.02, lerpf(0.16, 0.30, sprint_ratio), move_ratio)
		var target_twist: float = -s * lerpf(0.10, 0.20, sprint_ratio) * move_ratio
		var target_side_lean: float = 0.0

		if windup > 0.001:
			target_lean = lerpf(target_lean, -0.22 * windup, 0.88)
			target_twist = lerpf(target_twist, -0.60 * windup, 0.92)
			target_side_lean = 0.15 * windup
		elif kick_active:
			target_lean = lerpf(target_lean, 0.16 * kick_amp, kick_follow_env)
			target_twist = lerpf(target_twist, (0.58 + 0.24 * curve_follow) * kick_amp, kick_follow_env)
			target_side_lean = lerpf(0.0, (0.20 + 0.12 * curve_follow) * kick_amp, kick_follow_env)
		elif flick_active:
			target_lean = lerpf(target_lean, 0.18, flick_env)

		var torso_blend: float = 1.0 - exp(-22.0 * delta) if (kick_active or flick_active) else blend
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

	# 4. Legs: +X swings leg FORWARD (-Z), -X swings leg BACKWARD (+Z), -X bends knee BACKWARD
	var leg_amp: float = lerpf(0.62, 0.98, sprint_ratio) * move_ratio
	var l_hip_x: float = s * leg_amp
	var r_hip_x: float = -s * leg_amp
	var l_hip_z: float = -0.03
	var r_hip_z: float = 0.03

	var l_knee_x: float = -clampf((-c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)
	var r_knee_x: float = -clampf((c * 0.5 + 0.5) * lerpf(0.55, 1.05, sprint_ratio) * move_ratio, 0.04, 1.25)

	if windup > 0.001:
		r_hip_x = lerpf(r_hip_x, -0.94 * windup, 0.92)
		r_knee_x = lerpf(r_knee_x, -1.28 * windup, 0.92)
		r_hip_z = lerpf(r_hip_z, 0.20 * windup, 0.90)
		l_hip_x = lerpf(l_hip_x, 0.26 * windup, 0.85)
		l_knee_x = lerpf(l_knee_x, -0.34 * windup, 0.85)
		l_hip_z = lerpf(l_hip_z, -0.08 * windup, 0.85)
	elif kick_active:
		var whip_hip: float = lerpf(0.95, 1.38, _kick_power)
		var cross_sweep_z: float = -(0.22 + 0.24 * curve_follow) * kick_amp
		r_hip_x = lerpf(r_hip_x, whip_hip, kick_whip_env)
		r_knee_x = lerpf(r_knee_x, -0.14, kick_whip_env)
		r_hip_z = lerpf(r_hip_z, cross_sweep_z, kick_follow_env)
		l_hip_x = lerpf(l_hip_x, -0.24 * kick_amp, kick_follow_env)
		l_knee_x = lerpf(l_knee_x, -0.26 * kick_amp, kick_follow_env)
		l_hip_z = lerpf(l_hip_z, -0.06, kick_follow_env)
	elif flick_active:
		r_hip_x = lerpf(r_hip_x, 0.92, flick_env)
		r_knee_x = lerpf(r_knee_x, -0.18, flick_env)
		l_knee_x = lerpf(l_knee_x, -0.22, flick_env)

	var leg_blend: float = 1.0 - exp(-26.0 * delta) if (kick_active or flick_active) else blend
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

	# 5. Arms
	var arm_amp: float = lerpf(0.55, 0.95, sprint_ratio) * move_ratio
	var idle_arm_sway: float = sin(_idle_phase * 0.75) * 0.04
	var l_arm_x: float = lerpf(idle_arm_sway, -s * arm_amp, move_ratio)
	var r_arm_x: float = lerpf(-idle_arm_sway, s * arm_amp, move_ratio)
	var l_arm_z: float = -(0.12 + 0.08 * move_ratio)
	var r_arm_z: float = (0.12 + 0.08 * move_ratio)
	var l_elbow_x: float = lerpf(0.18, lerpf(0.65, 1.08, sprint_ratio), move_ratio)
	var r_elbow_x: float = l_elbow_x

	if windup > 0.001:
		l_arm_x = lerpf(l_arm_x, 0.54 * windup, 0.92)
		l_arm_z = lerpf(l_arm_z, -0.82 * windup, 0.92)
		l_elbow_x = lerpf(l_elbow_x, 0.38, 0.85)
		r_arm_x = lerpf(r_arm_x, -0.48 * windup, 0.92)
		r_arm_z = lerpf(r_arm_z, 0.66 * windup, 0.92)
		r_elbow_x = lerpf(r_elbow_x, 0.56, 0.85)
	elif kick_active:
		l_arm_x = lerpf(l_arm_x, -0.68 * kick_amp, kick_follow_env)
		l_arm_z = lerpf(l_arm_z, -0.78 * kick_amp, kick_follow_env)
		l_elbow_x = lerpf(l_elbow_x, 0.42, kick_follow_env)
		r_arm_x = lerpf(r_arm_x, 0.62 * kick_amp, kick_follow_env)
		r_arm_z = lerpf(r_arm_z, 0.44 * kick_amp, kick_follow_env)
		r_elbow_x = lerpf(r_elbow_x, 0.58, kick_follow_env)
	elif flick_active:
		l_arm_z = lerpf(l_arm_z, -0.48, flick_env)
		r_arm_z = lerpf(r_arm_z, 0.48, flick_env)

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


func _update_aerial_animation(delta: float) -> void:
	_aerial_elapsed += delta
	var t: float = _aerial_elapsed
	var dur: float = maxf(_aerial_duration, 0.35)
	if t >= dur:
		_aerial_mode = "NONE"
		_anim_state = "Locomotion"
		return

	var hit_t: float = _aerial_contact_time
	var sharp_blend: float = 1.0 - exp(-30.0 * delta)
	var curve_follow: float = clampf(-_aerial_spin_x, -1.0, 1.0)

	if _aerial_mode == "CHILENA":
		# --- ACROBATIC BICYCLE KICK (CHILENA): vertical jump + 163 deg overhead inversion + scissor kick + +0.20m head-safe recovery ---
		var peak_pelvis_y: float = clampf(_aerial_target_height - 0.36, 1.38, 1.76)
		var recovery_mid_y: float = _pelvis_base_y + 0.34
		var p_y: float = _pelvis_base_y
		var p_rot_x: float = 0.0
		var p_rot_y: float = 0.0
		var p_rot_z: float = 0.0
		var torso_x: float = 0.0
		var torso_y: float = 0.0
		var head_x: float = 0.0
		var l_hip_x: float = 0.0
		var l_hip_z: float = -0.06
		var l_knee_x: float = -0.15
		var r_hip_x: float = 0.0
		var r_hip_z: float = 0.06
		var r_knee_x: float = -0.15
		var l_arm_x: float = 0.0
		var l_arm_z: float = -0.25
		var r_arm_x: float = 0.0
		var r_arm_z: float = 0.25
		var elbow_x: float = 0.35

		if t < hit_t:
			# Phase 1: Explosive leap into ~163 deg backward inversion & scissor pump
			var u: float = clampf(t / maxf(hit_t, 0.05), 0.0, 1.0)
			var leap: float = sin(u * PI * 0.5)
			var invert_e: float = smoothstep(0.0, 0.92, u)
			p_y = lerpf(_pelvis_base_y, peak_pelvis_y, leap)
			p_rot_x = lerpf(0.0, 2.84, invert_e) # +163 degrees full upside-down overhead inversion
			p_rot_z = lerpf(0.0, 0.26, invert_e)
			p_rot_y = lerpf(0.0, -0.18, invert_e)
			torso_x = lerpf(0.0, 0.22, invert_e)
			torso_y = lerpf(0.0, -0.24, invert_e)
			head_x = lerpf(0.0, -0.35, invert_e)

			# Scissor: left leg kicks high first (0..0.55) then drops as right leg rockets straight up overhead!
			if u < 0.55:
				var s1: float = u / 0.55
				l_hip_x = lerpf(0.0, 0.95, s1)
				l_knee_x = lerpf(-0.15, -0.22, s1)
				r_hip_x = lerpf(0.0, -0.58, s1)
				r_knee_x = lerpf(-0.15, -1.05, s1)
			else:
				var s2: float = (u - 0.55) / 0.45
				l_hip_x = lerpf(0.95, -0.96, s2)
				l_knee_x = lerpf(-0.22, -0.55, s2)
				r_hip_x = lerpf(-0.58, 0.42, s2)
				r_knee_x = lerpf(-1.05, -0.05, s2)

			l_arm_z = lerpf(-0.25, -1.18, invert_e)
			r_arm_z = lerpf(0.25, 1.08, invert_e)
			l_arm_x = lerpf(0.0, -0.45, invert_e)
			r_arm_x = lerpf(0.0, 0.35, invert_e)
		elif t < 0.48:
			# Phase 2: Overhead impact follow-through kept elevated (+0.20m clearance) so head stays well above grass
			var u2: float = clampf((t - hit_t) / maxf(0.48 - hit_t, 0.05), 0.0, 1.0)
			var drop_e: float = smoothstep(0.18, 1.0, u2)
			p_y = lerpf(peak_pelvis_y, recovery_mid_y, drop_e * drop_e)
			p_rot_x = lerpf(2.84, 1.15, drop_e)
			p_rot_z = lerpf(0.26, 0.16, drop_e)
			p_rot_y = lerpf(-0.18, 0.25 * curve_follow, u2)
			torso_x = lerpf(0.22, -0.12, drop_e)
			torso_y = lerpf(-0.24, 0.38 + 0.18 * curve_follow, u2)
			head_x = lerpf(-0.35, 0.20, drop_e)

			# Right leg sweeps powerfully through overhead; left leg braces down toward turf
			r_hip_x = lerpf(0.42, 1.12, smoothstep(0.0, 0.45, u2))
			r_hip_z = lerpf(0.06, -0.26 * curve_follow, u2)
			r_knee_x = lerpf(-0.05, -0.35, drop_e)
			l_hip_x = lerpf(-0.96, 0.22, drop_e)
			l_knee_x = lerpf(-0.55, -0.62, drop_e)

			l_arm_z = lerpf(-1.18, -0.78, drop_e)
			r_arm_z = lerpf(1.08, 0.72, drop_e)
			l_arm_x = lerpf(-0.45, 0.55, drop_e)
			r_arm_x = lerpf(0.35, 0.65, drop_e)
		else:
			# Phase 3: Controlled athletic turf catch & snappy upright recovery (+0.20m clearance until upright)
			var u3: float = clampf((t - 0.48) / maxf(dur - 0.48, 0.05), 0.0, 1.0)
			var catch_dip: float = sin(clampf(u3 / 0.55, 0.0, 1.0) * PI)
			var upright: float = smoothstep(0.0, 0.88, u3)
			p_y = lerpf(recovery_mid_y, _pelvis_base_y, upright) - catch_dip * 0.08
			p_rot_x = lerpf(1.15, 0.0, smoothstep(0.0, 0.68, u3))
			p_rot_z = lerpf(0.16, 0.0, upright)
			p_rot_y = lerpf(0.25 * curve_follow, 0.0, upright)
			torso_x = lerpf(-0.12, -0.24 * catch_dip, 1.0 - upright)
			torso_y = lerpf(0.38, 0.0, upright)
			head_x = lerpf(0.20, 0.0, upright)

			r_hip_x = lerpf(1.12, 0.35 * catch_dip, upright)
			r_knee_x = lerpf(-0.35, -0.64 * catch_dip, smoothstep(0.0, 0.45, u3)) * (1.0 - smoothstep(0.55, 1.0, u3))
			l_hip_x = lerpf(0.22, 0.32 * catch_dip, upright)
			l_knee_x = lerpf(-0.62, -0.64 * catch_dip, smoothstep(0.0, 0.45, u3)) * (1.0 - smoothstep(0.55, 1.0, u3))

			l_arm_z = lerpf(-0.78, -0.12, upright)
			r_arm_z = lerpf(0.72, 0.12, upright)
			l_arm_x = lerpf(0.55, 0.0, upright)
			r_arm_x = lerpf(0.65, 0.0, upright)

		_apply_pose(
			p_y, p_rot_x, p_rot_y, p_rot_z,
			torso_x, torso_y, 0.0, head_x, 0.0,
			l_hip_x, l_hip_z, l_knee_x,
			r_hip_x, r_hip_z, r_knee_x,
			l_arm_x, l_arm_z, r_arm_x, r_arm_z,
			elbow_x, elbow_x, sharp_blend
		)
	else:
		# --- SIDE VOLLEY (VOLEA): lateral leap + ~45 deg sideways torso tilt + full horizontal leg whip ---
		var peak_y: float = clampf(_aerial_target_height * 0.82, 0.98, 1.34)
		var p_y: float = _pelvis_base_y
		var p_rot_x: float = 0.0
		var p_rot_y: float = 0.0
		var p_rot_z: float = 0.0
		var torso_x: float = 0.0
		var torso_y: float = 0.0
		var torso_z: float = 0.0
		var l_hip_x: float = 0.0
		var l_hip_z: float = -0.06
		var l_knee_x: float = -0.15
		var r_hip_x: float = 0.0
		var r_hip_z: float = 0.06
		var r_knee_x: float = -0.15
		var l_arm_x: float = 0.0
		var l_arm_z: float = -0.25
		var r_arm_x: float = 0.0
		var r_arm_z: float = 0.25

		if t < hit_t:
			var u: float = clampf(t / maxf(hit_t, 0.05), 0.0, 1.0)
			var e: float = sin(u * PI * 0.5)
			p_y = lerpf(_pelvis_base_y, peak_y, e)
			p_rot_z = lerpf(0.0, 0.80, e) # ~46 deg athletic lateral lean
			p_rot_y = lerpf(0.0, -0.35, e)
			torso_y = lerpf(0.0, -0.52, e)
			torso_z = lerpf(0.0, 0.16, e)
			r_hip_x = lerpf(0.0, -0.82, e)
			r_hip_z = lerpf(0.06, 0.58, e)
			r_knee_x = lerpf(-0.15, -0.95, e)
			l_hip_x = lerpf(0.0, 0.22, e)
			l_knee_x = lerpf(-0.15, -0.68, e)
			l_arm_z = lerpf(-0.25, -1.05, e)
			r_arm_z = lerpf(0.25, 0.85, e)
		elif t < 0.44:
			var u2: float = clampf((t - hit_t) / maxf(0.44 - hit_t, 0.05), 0.0, 1.0)
			var whip: float = smoothstep(0.0, 0.35, u2)
			p_y = lerpf(peak_y, _pelvis_base_y + 0.05, u2 * u2)
			p_rot_z = lerpf(0.80, 0.48, u2)
			p_rot_y = lerpf(-0.35, 0.45, whip)
			torso_y = lerpf(-0.52, 0.65 + 0.20 * curve_follow, whip)
			torso_x = lerpf(0.0, 0.14, whip)
			r_hip_x = lerpf(-0.82, 1.38, whip)
			r_hip_z = lerpf(0.58, -0.32, whip)
			r_knee_x = lerpf(-0.95, -0.05, whip)
			l_hip_x = lerpf(0.22, -0.25, whip)
			l_knee_x = lerpf(-0.68, -0.45, u2)
			l_arm_z = lerpf(-1.05, -0.82, u2)
			l_arm_x = lerpf(0.0, -0.65, whip)
			r_arm_z = lerpf(0.85, 0.45, u2)
			r_arm_x = lerpf(0.0, 0.55, whip)
		else:
			var u3: float = clampf((t - 0.44) / maxf(dur - 0.44, 0.05), 0.0, 1.0)
			var rec: float = smoothstep(0.0, 1.0, u3)
			var dip: float = sin(u3 * PI) * 0.10
			p_y = _pelvis_base_y - dip
			p_rot_z = lerpf(0.48, 0.0, rec)
			p_rot_y = lerpf(0.45, 0.0, rec)
			torso_y = lerpf(0.65, 0.0, rec)
			torso_x = lerpf(0.14, 0.0, rec)
			r_hip_x = lerpf(1.38, 0.0, rec)
			r_hip_z = lerpf(-0.32, 0.03, rec)
			r_knee_x = lerpf(-0.05, -0.28 * (1.0 - rec), rec)
			l_hip_x = lerpf(-0.25, 0.0, rec)
			l_knee_x = lerpf(-0.45, -0.05, rec)
			l_arm_z = lerpf(-0.82, -0.12, rec)
			r_arm_z = lerpf(0.45, 0.12, rec)

		_apply_pose(
			p_y, p_rot_x, p_rot_y, p_rot_z,
			torso_x, torso_y, torso_z, 0.0, 0.0,
			l_hip_x, l_hip_z, l_knee_x,
			r_hip_x, r_hip_z, r_knee_x,
			l_arm_x, l_arm_z, r_arm_x, r_arm_z,
			0.35, 0.35, sharp_blend
		)


func _update_celebration_animation(delta: float, horizontal_speed: float, base_speed: float) -> void:
	_celebration_timer = maxf(0.0, _celebration_timer - delta)
	_celebration_elapsed += delta
	if _celebration_timer <= 0.0:
		_anim_state = "Locomotion"
		return

	var t: float = _celebration_elapsed
	var dur: float = maxf(_celebration_duration, 1.0)
	var u: float = clampf(t / dur, 0.0, 1.0)
	var alpha: float = 1.0 - exp(-18.0 * delta)
	var move_r: float = clampf(horizontal_speed / maxf(base_speed, 0.1), 0.0, 1.0)

	# Continuous stride phase for the opening celebratory run
	_cycle_phase = fmod(_cycle_phase + delta * lerpf(8.5, 12.2, move_r), TAU)
	var s: float = sin(_cycle_phase)
	var c: float = cos(_cycle_phase)

	if u < 0.44:
		# Beat 1 (0.0s - ~0.95s): Energetic celebratory jog/run with high pumping right fist & airplane left arm
		var pump: float = 0.5 + 0.5 * sin(t * 11.0)
		var p_y: float = _pelvis_base_y + absf(s) * 0.085
		var torso_x: float = 0.08 + 0.06 * pump
		var torso_y: float = -s * 0.18 + 0.16 * sin(t * 4.2)
		var l_hip_x: float = s * (0.72 * maxf(move_r, 0.45))
		var r_hip_x: float = -s * (0.72 * maxf(move_r, 0.45))
		var l_knee_x: float = -clampf((-c * 0.5 + 0.5) * 0.82, 0.08, 1.0)
		var r_knee_x: float = -clampf((c * 0.5 + 0.5) * 0.82, 0.08, 1.0)
		var r_arm_x: float = lerpf(2.05, 2.78, pump)
		var r_arm_z: float = 0.34 + 0.18 * pump
		var l_arm_x: float = lerpf(-0.15, 0.45, 1.0 - pump)
		var l_arm_z: float = -1.18 - 0.18 * sin(t * 7.0)
		_apply_pose(
			p_y, 0.0, torso_y * 0.45, sin(t * 5.0) * 0.08,
			torso_x, torso_y, 0.0, -0.14, sin(t * 3.8) * 0.28,
			l_hip_x, -0.06, l_knee_x,
			r_hip_x, 0.06, r_knee_x,
			l_arm_x, l_arm_z, r_arm_x, r_arm_z,
			0.35, lerpf(0.25, 0.85, 1.0 - pump), alpha
		)
	elif u < 0.72:
		# Beat 2 (~0.95s - 1.58s): Explosive celebratory jump + knee tuck + double fist-pump & twist toward stands
		var ju: float = clampf((u - 0.44) / 0.28, 0.0, 1.0)
		var jump_arc: float = sin(ju * PI)
		var spin_accent: float = sin(ju * PI * 1.5) * 0.42
		var p_y: float = _pelvis_base_y + jump_arc * 0.52
		var p_ry: float = spin_accent
		var torso_x: float = 0.20 * jump_arc
		var torso_y: float = spin_accent * 0.75
		var l_hip_x: float = 0.52 * jump_arc
		var r_hip_x: float = -0.34 * jump_arc
		var l_knee_x: float = -1.15 * jump_arc - 0.12
		var r_knee_x: float = -0.92 * jump_arc - 0.12
		var r_arm_x: float = lerpf(2.20, 2.95, jump_arc)
		var l_arm_x: float = lerpf(2.05, 2.85, jump_arc)
		var r_arm_z: float = lerpf(0.32, 0.68, jump_arc)
		var l_arm_z: float = -lerpf(0.32, 0.68, jump_arc)
		_apply_pose(
			p_y, 0.0, p_ry, 0.08 * jump_arc,
			torso_x, torso_y, 0.0, -0.24 * jump_arc, spin_accent * 0.35,
			l_hip_x, -0.14, l_knee_x,
			r_hip_x, 0.14, r_knee_x,
			l_arm_x, l_arm_z, r_arm_x, r_arm_z,
			0.35, 0.35, alpha
		)
	else:
		# Beat 3 (~1.58s - 2.20s): Dynamic crowd-facing fist-pump rhythm & bounce
		var ru: float = clampf((u - 0.72) / 0.28, 0.0, 1.0)
		var bounce: float = absf(sin(t * 9.2)) * 0.14
		var alt_pump: float = sin(t * 13.5)
		var p_y: float = _pelvis_base_y + bounce - 0.03
		var crowd_twist: float = sin(ru * PI) * 0.34
		var r_arm_x: float = 2.35 + 0.45 * maxf(0.0, alt_pump)
		var l_arm_x: float = 2.25 + 0.45 * maxf(0.0, -alt_pump)
		var r_arm_z: float = 0.46 + 0.16 * alt_pump
		var l_arm_z: float = -(0.46 - 0.16 * alt_pump)
		var r_elbow: float = lerpf(0.28, 0.95, 0.5 - 0.5 * alt_pump)
		var l_elbow: float = lerpf(0.28, 0.95, 0.5 + 0.5 * alt_pump)
		_apply_pose(
			p_y, 0.0, crowd_twist, 0.05 * alt_pump,
			0.10, crowd_twist * 0.7, 0.0, -0.16, crowd_twist * 0.4,
			0.14 * bounce, -0.10, -0.28 - bounce * 1.2,
			-0.10 * bounce, 0.10, -0.24 - bounce * 1.2,
			l_arm_x, l_arm_z, r_arm_x, r_arm_z,
			l_elbow, r_elbow, alpha
		)


func _update_disappointment_animation(delta: float, horizontal_speed: float, base_speed: float) -> void:
	_disappointment_timer = maxf(0.0, _disappointment_timer - delta)
	_disappointment_elapsed += delta
	if _disappointment_timer <= 0.0:
		_anim_state = "Locomotion"
		return

	var alpha: float = 1.0 - exp(-10.0 * delta)
	var walk_r: float = clampf(horizontal_speed / maxf(base_speed * 0.45, 0.1), 0.0, 1.0)
	if walk_r > 0.05:
		_cycle_phase = fmod(_cycle_phase + delta * lerpf(4.2, 6.2, walk_r), TAU)
	var s: float = sin(_cycle_phase)
	var c: float = cos(_cycle_phase)

	# Slumped shoulders, bowed head shaking subtly, heavy slow steps toward center
	var head_shake: float = sin(_disappointment_elapsed * 4.6) * 0.18
	var p_y: float = _pelvis_base_y - 0.055 + absf(s) * 0.025 * walk_r
	var l_hip_x: float = s * 0.34 * walk_r
	var r_hip_x: float = -s * 0.34 * walk_r
	var l_knee_x: float = -clampf((-c * 0.5 + 0.5) * 0.38 * walk_r, 0.08, 0.55)
	var r_knee_x: float = -clampf((c * 0.5 + 0.5) * 0.38 * walk_r, 0.08, 0.55)

	# Arms dropped low / resting toward hips in frustration
	var l_arm_x: float = -0.14 - s * 0.12 * walk_r
	var r_arm_x: float = -0.14 + s * 0.12 * walk_r
	var l_arm_z: float = -0.22
	var r_arm_z: float = 0.22

	_apply_pose(
		p_y, 0.0, 0.0, 0.0,
		-0.24, 0.0, 0.0, -0.42, head_shake,
		l_hip_x, -0.05, l_knee_x,
		r_hip_x, 0.05, r_knee_x,
		l_arm_x, l_arm_z, r_arm_x, r_arm_z,
		0.48, 0.48, alpha
	)


func _apply_pose(
	p_y: float, p_rx: float, p_ry: float, p_rz: float,
	t_rx: float, t_ry: float, t_rz: float, h_rx: float, h_ry: float,
	lh_x: float, lh_z: float, lk_x: float,
	rh_x: float, rh_z: float, rk_x: float,
	la_x: float, la_z: float, ra_x: float, ra_z: float,
	le_x: float, re_x: float, alpha: float
) -> void:
	if pelvis_pivot != null:
		pelvis_pivot.position.y = lerpf(pelvis_pivot.position.y, p_y, alpha)
		pelvis_pivot.rotation.x = lerpf(pelvis_pivot.rotation.x, p_rx, alpha)
		pelvis_pivot.rotation.y = lerpf(pelvis_pivot.rotation.y, p_ry, alpha)
		pelvis_pivot.rotation.z = lerpf(pelvis_pivot.rotation.z, p_rz, alpha)
	if torso_pivot != null:
		torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, t_rx, alpha)
		torso_pivot.rotation.y = lerpf(torso_pivot.rotation.y, t_ry, alpha)
		torso_pivot.rotation.z = lerpf(torso_pivot.rotation.z, t_rz, alpha)
	if head_pivot != null:
		head_pivot.rotation.x = lerpf(head_pivot.rotation.x, h_rx, alpha)
		head_pivot.rotation.y = lerpf(head_pivot.rotation.y, h_ry, alpha)
	if left_leg_pivot != null:
		left_leg_pivot.rotation.x = lerpf(left_leg_pivot.rotation.x, lh_x, alpha)
		left_leg_pivot.rotation.z = lerpf(left_leg_pivot.rotation.z, lh_z, alpha)
	if right_leg_pivot != null:
		right_leg_pivot.rotation.x = lerpf(right_leg_pivot.rotation.x, rh_x, alpha)
		right_leg_pivot.rotation.z = lerpf(right_leg_pivot.rotation.z, rh_z, alpha)
	if left_knee_pivot != null:
		left_knee_pivot.rotation.x = lerpf(left_knee_pivot.rotation.x, lk_x, alpha)
	if right_knee_pivot != null:
		right_knee_pivot.rotation.x = lerpf(right_knee_pivot.rotation.x, rk_x, alpha)
	if left_arm_pivot != null:
		left_arm_pivot.rotation.x = lerpf(left_arm_pivot.rotation.x, la_x, alpha)
		left_arm_pivot.rotation.z = lerpf(left_arm_pivot.rotation.z, la_z, alpha)
	if right_arm_pivot != null:
		right_arm_pivot.rotation.x = lerpf(right_arm_pivot.rotation.x, ra_x, alpha)
		right_arm_pivot.rotation.z = lerpf(right_arm_pivot.rotation.z, ra_z, alpha)
	if left_forearm_pivot != null:
		left_forearm_pivot.rotation.x = lerpf(left_forearm_pivot.rotation.x, le_x, alpha)
	if right_forearm_pivot != null:
		right_forearm_pivot.rotation.x = lerpf(right_forearm_pivot.rotation.x, re_x, alpha)
