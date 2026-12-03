class_name HumanoidMotionController
extends Node
## 2026 现代动作 RPG 通用骨骼动画融合与二阶物理驱动器（HumanoidMotionController）：
## - 自动接管 .glb 内的 Skeleton3D 与 AnimationPlayer，支持平滑交叉淡入融合（0.08~0.18s）；
## - 使用 ANIMATION_CALLBACK_MODE_PROCESS_MANUAL 同步推进骨骼动画并实时叠层二阶物理：
##   1. 4 骨弹簧阻尼披风链（Cape_01 -> Cape_04）：响应冲刺速度、360° 旋斩角速度、跳跃/下坠气浪与微风波浪；
##   2. 3 片分叉风衣下摆（CoatTail_L / R / B）：随跑动步幅与风场自然扬摆；
##   3. 奔跑压弯侧倾（Banking）与轻柔锁定朝向修正，赋予角色真实的重量感与生命力。

const LOOPING_ANIMS := [
	"idle", "run", "walk", "guard", "channel", "jump_rise", "jump_fall", "plunge_fall", "staggered",
]

var skeleton: Skeleton3D = null
var anim_player: AnimationPlayer = null
var current_state: String = ""

var _cape_indices: PackedInt32Array = PackedInt32Array()
var _coattail_indices: Dictionary = {}
var _spine_idx: int = -1
var _head_idx: int = -1

var _cape_pitch: float = 0.0
var _cape_pitch_vel: float = 0.0
var _cape_sway: float = 0.0
var _cape_sway_vel: float = 0.0
var _wind_time: float = 0.0
var _run_bank: float = 0.0
var _last_yaw: float = 0.0
var _yaw_init: bool = false


func setup(model_root: Node3D) -> bool:
	skeleton = _find_node_by_class(model_root, "Skeleton3D") as Skeleton3D
	anim_player = _find_node_by_class(model_root, "AnimationPlayer") as AnimationPlayer
	_cape_indices.clear()
	_coattail_indices.clear()
	_spine_idx = -1
	_head_idx = -1

	if anim_player != null:
		anim_player.callback_mode_process = AnimationPlayer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for aname in anim_player.get_animation_list():
			if aname in LOOPING_ANIMS:
				var anim := anim_player.get_animation(aname)
				if anim != null:
					anim.loop_mode = Animation.LOOP_LINEAR

	if skeleton != null:
		for bn in ["Cape_01", "Cape_02", "Cape_03", "Cape_04"]:
			var idx := skeleton.find_bone(bn)
			if idx >= 0:
				_cape_indices.append(idx)
		for tn in ["CoatTail_L", "CoatTail_R", "CoatTail_B"]:
			var idx := skeleton.find_bone(tn)
			if idx >= 0:
				_coattail_indices[tn] = idx
		_spine_idx = skeleton.find_bone("Spine")
		_head_idx = skeleton.find_bone("Head")

	if has_anim("idle"):
		play_state("idle", 0.0, 1.0, true)
	return skeleton != null and anim_player != null


func is_rig_ready() -> bool:
	return skeleton != null and anim_player != null


func has_anim(anim_name: String) -> bool:
	return anim_player != null and anim_player.has_animation(anim_name)


func play_state(anim_name: String, blend_sec: float = 0.12, speed_scale: float = 1.0, force_restart: bool = false) -> void:
	if anim_player == null:
		return
	var target := anim_name
	if not anim_player.has_animation(target):
		if anim_player.has_animation("idle"):
			target = "idle"
		else:
			return
	if not force_restart and current_state == target and anim_player.is_playing():
		anim_player.speed_scale = speed_scale
		return
	current_state = target
	anim_player.speed_scale = speed_scale
	if force_restart and anim_player.current_animation == target:
		anim_player.seek(0.0, true)
		anim_player.play(target, maxf(blend_sec * 0.5, 0.0), speed_scale)
	else:
		anim_player.play(target, blend_sec, speed_scale)


func step_motion(
	delta: float,
	owner_node: Node3D,
	world_velocity: Vector3,
	airborne: bool = false,
	wind_boost: float = 0.0
) -> void:
	if anim_player == null or skeleton == null:
		return

	# 1. 同步推进关键帧骨骼动画（含平滑交叉融合）
	anim_player.advance(delta)

	# 2. 计算角色水平速度与转向角速度（驱动 4 骨披风波浪、360° 旋斩甩飞与跑动侧倾！）
	var horiz_spd := Vector2(world_velocity.x, world_velocity.z).length()
	var yaw_now := owner_node.rotation.y if owner_node != null else 0.0
	var yaw_rate := 0.0
	if _yaw_init and delta > 0.0005:
		yaw_rate = clampf(angle_difference(_last_yaw, yaw_now) / delta, -12.0, 12.0)
	_last_yaw = yaw_now
	_yaw_init = true

	_wind_time += delta * (3.6 + horiz_spd * 0.65 + wind_boost * 2.4)

	# 二阶弹簧阻尼布料物理目标值（静止时自然垂坠，跑动/旋斩/跳跃/大招时猎猎飞扬！）
	var fall_lift := clampf(-world_velocity.y * 0.055, -0.14, 0.56) if airborne else 0.0
	var target_pitch := clampf(horiz_spd * 0.042, 0.0, 0.34) + fall_lift + wind_boost * 0.34
	var target_sway := clampf(-yaw_rate * 0.072, -0.48, 0.48)

	var k_stiff := 26.0
	var k_damp := 7.2
	var dt := minf(delta, 0.04)
	_cape_pitch_vel += ((target_pitch - _cape_pitch) * k_stiff - _cape_pitch_vel * k_damp) * dt
	_cape_pitch = clampf(_cape_pitch + _cape_pitch_vel * dt, -0.20, 0.78)

	_cape_sway_vel += ((target_sway - _cape_sway) * 22.0 - _cape_sway_vel * 6.0) * dt
	_cape_sway = clampf(_cape_sway + _cape_sway_vel * dt, -0.62, 0.62)

	# 3. 逐节叠加到 4 骨披风链（带相位延迟波浪，彻底告别刚体木板！）
	for i in range(_cape_indices.size()):
		var bidx := _cape_indices[i]
		var wave_amp := 0.020 + 0.018 * float(i) + minf(horiz_spd * 0.010, 0.065) + wind_boost * 0.045
		var phase := _wind_time - float(i) * 0.72
		var seg_pitch := _cape_pitch * (0.20 + 0.11 * float(i)) + sin(phase) * wave_amp
		var seg_sway := _cape_sway * (0.20 + 0.14 * float(i)) + cos(phase * 0.82) * wave_amp * 0.55
		var base_q := skeleton.get_bone_pose_rotation(bidx)
		var add_q := Quaternion.from_euler(Vector3(seg_pitch, 0.0, seg_sway))
		skeleton.set_bone_pose_rotation(bidx, (base_q * add_q).normalized())

	# 4. 3 片开叉风衣下摆随奔跑与气浪自然张开
	if not _coattail_indices.is_empty():
		var tail_flare := clampf(horiz_spd * 0.038, 0.0, 0.30) + (0.28 if airborne else 0.0) + wind_boost * 0.25
		if _coattail_indices.has("CoatTail_B"):
			var bi := int(_coattail_indices["CoatTail_B"])
			var bq := skeleton.get_bone_pose_rotation(bi)
			skeleton.set_bone_pose_rotation(bi, (bq * Quaternion.from_euler(Vector3(tail_flare + sin(_wind_time) * 0.05, 0.0, _cape_sway * 0.22))).normalized())
		if _coattail_indices.has("CoatTail_L"):
			var li := int(_coattail_indices["CoatTail_L"])
			var lq := skeleton.get_bone_pose_rotation(li)
			skeleton.set_bone_pose_rotation(li, (lq * Quaternion.from_euler(Vector3(tail_flare * 0.35, 0.0, -tail_flare * 0.65))).normalized())
		if _coattail_indices.has("CoatTail_R"):
			var ri := int(_coattail_indices["CoatTail_R"])
			var rq := skeleton.get_bone_pose_rotation(ri)
			skeleton.set_bone_pose_rotation(ri, (rq * Quaternion.from_euler(Vector3(tail_flare * 0.35, 0.0, tail_flare * 0.65))).normalized())

	# 5. 奔跑转向自然压弯（Banking）
	if _spine_idx >= 0 and current_state == "run":
		var bank_target := clampf(yaw_rate * 0.055, -0.22, 0.22)
		_run_bank = lerpf(_run_bank, bank_target, clampf(delta * 10.0, 0.0, 1.0))
		var sq := skeleton.get_bone_pose_rotation(_spine_idx)
		skeleton.set_bone_pose_rotation(_spine_idx, (sq * Quaternion.from_euler(Vector3(0.0, 0.0, _run_bank))).normalized())
	else:
		_run_bank = lerpf(_run_bank, 0.0, clampf(delta * 10.0, 0.0, 1.0))


func get_bone_pose_angle_deg(bone_name: String) -> float:
	if skeleton == null:
		return 0.0
	var idx := skeleton.find_bone(bone_name)
	if idx < 0:
		return 0.0
	return rad_to_deg(skeleton.get_bone_pose_rotation(idx).get_angle())


static func _find_node_by_class(node: Node, target_class: String) -> Node:
	if node == null:
		return null
	if node.get_class() == target_class:
		return node
	for c in node.get_children():
		var hit := _find_node_by_class(c, target_class)
		if hit != null:
			return hit
	return null
