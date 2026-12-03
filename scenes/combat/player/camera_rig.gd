extends Node3D
## 第三人称越肩自由视角 + 目标锁定（Target Lock-On）+ 电影级大招动态 FOV/拉远编排与强震相机臂。

@export var mouse_sensitivity: float = 0.0028
@export var min_pitch: float = -0.75
@export var max_pitch: float = 0.42

@onready var spring_arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D

const BASE_FOV := 62.0
const BASE_ARM_LEN := 5.4

var yaw: float = 0.0
var pitch: float = -0.22
var lock_target: Node3D = null
var is_locked_on: bool = false
var _shake_trauma: float = 0.0

# 电影级大招镜头编排状态（完全非阻塞，与锁定/跳跃平滑融合）
var _ult_fov_offset: float = 0.0
var _ult_fov_target: float = 0.0
var _ult_arm_offset: float = 0.0
var _ult_arm_target: float = 0.0
var _ult_roll_deg: float = 0.0
var _ult_roll_target: float = 0.0
var _ult_hold_timer: float = 0.0
var _ult_roll_sign: float = 1.0


func _ready() -> void:
	top_level = false
	rotation = Vector3(pitch, yaw, 0.0)
	EventBus.camera_shake_requested.connect(_on_camera_shake_requested)
	EventBus.ultimate_cinematic_requested.connect(_on_ultimate_cinematic)


func _on_camera_shake_requested(trauma: float) -> void:
	_shake_trauma = minf(1.0, maxf(_shake_trauma, trauma))


func _on_ultimate_cinematic(phase: String, recipe: Dictionary, _world_pos: Vector3) -> void:
	var is_uni := String(recipe.get("id", "")) == "grand_unification"
	match phase:
		"cast":
			# 第一幕：镜头果断收紧聚力 + 轻微英雄倾角（营造倒抽压迫感）
			_ult_roll_sign = -_ult_roll_sign
			_ult_fov_target = -12.0 if is_uni else -10.0
			_ult_arm_target = -0.95
			_ult_roll_target = 2.4 * _ult_roll_sign
			_ult_hold_timer = 0.42
		"impact":
			# 第二幕：临爆瞬间猛烈炸开大广角 + 拉远镜头将 26m 冲天奇观全景尽收眼底！
			_ult_fov_target = 16.5 if is_uni else 12.5
			_ult_arm_target = 2.45 if is_uni else 1.85
			_ult_roll_target = -1.6 * _ult_roll_sign
			_ult_hold_timer = 1.25 if is_uni else 0.90
			_shake_trauma = minf(1.0, maxf(_shake_trauma, 0.92 if is_uni else 0.78))
		"collapse":
			# 第三幕：终局坍缩超新星二次呼吸冲击
			_ult_fov_target = 10.5 if is_uni else 7.5
			_ult_arm_target = 1.35
			_ult_roll_target = 1.2 * _ult_roll_sign
			_ult_hold_timer = 0.42
			_shake_trauma = minf(1.0, maxf(_shake_trauma, 0.76 if is_uni else 0.62))


func set_lock_target(target: Node3D, locked: bool) -> void:
	lock_target = target
	is_locked_on = locked and (target != null and is_instance_valid(target))


func handle_mouse_motion(rel: Vector2) -> void:
	if is_locked_on:
		return
	yaw -= rel.x * mouse_sensitivity
	pitch = clampf(pitch - rel.y * mouse_sensitivity, min_pitch, max_pitch)


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.05)

	if is_locked_on and lock_target != null and is_instance_valid(lock_target):
		var origin := global_position
		var aim_pos := lock_target.global_position + Vector3(0.0, 1.15, 0.0)
		var dir := (aim_pos - origin)
		if dir.length_squared() > 0.01:
			var target_yaw := atan2(-dir.x, -dir.z)
			yaw = lerp_angle(yaw, target_yaw, clampf(delta * 8.5, 0.0, 1.0))
			var horiz := Vector2(dir.x, dir.z).length()
			var desired_pitch := clampf(atan2(dir.y, maxf(horiz, 0.5)) - 0.16, min_pitch, max_pitch)
			pitch = lerpf(pitch, desired_pitch, clampf(delta * 7.0, 0.0, 1.0))

	# 大招电影镜头偏移平滑推进与回落
	if _ult_hold_timer > 0.0:
		_ult_hold_timer = maxf(0.0, _ult_hold_timer - real_dt)
		var snap_spd := 14.0 if _ult_fov_target > 0.0 else 10.5
		_ult_fov_offset = lerpf(_ult_fov_offset, _ult_fov_target, clampf(real_dt * snap_spd, 0.0, 1.0))
		_ult_arm_offset = lerpf(_ult_arm_offset, _ult_arm_target, clampf(real_dt * 10.0, 0.0, 1.0))
		_ult_roll_deg = lerpf(_ult_roll_deg, _ult_roll_target, clampf(real_dt * 10.0, 0.0, 1.0))
	else:
		_ult_fov_offset = lerpf(_ult_fov_offset, 0.0, clampf(real_dt * 3.4, 0.0, 1.0))
		_ult_arm_offset = lerpf(_ult_arm_offset, 0.0, clampf(real_dt * 3.0, 0.0, 1.0))
		_ult_roll_deg = lerpf(_ult_roll_deg, 0.0, clampf(real_dt * 4.5, 0.0, 1.0))

	global_rotation = Vector3(pitch, yaw, deg_to_rad(_ult_roll_deg))

	if spring_arm != null and get_parent() is Node3D:
		var parent_y := (get_parent() as Node3D).global_position.y
		var base_len := 6.05 if parent_y > 0.45 else BASE_ARM_LEN
		var target_len := clampf(base_len + _ult_arm_offset, 4.0, 8.6)
		spring_arm.spring_length = lerpf(spring_arm.spring_length, target_len, clampf(real_dt * 8.5, 0.0, 1.0))

	if camera != null:
		camera.fov = clampf(BASE_FOV + _ult_fov_offset, 46.0, 84.0)
		if _shake_trauma > 0.001:
			var mag := _shake_trauma * _shake_trauma * 0.34
			camera.h_offset = randf_range(-mag, mag)
			camera.v_offset = randf_range(-mag, mag)
			_shake_trauma = maxf(0.0, _shake_trauma - real_dt * 2.1)
		else:
			camera.h_offset = 0.0
			camera.v_offset = 0.0


func get_forward_flat() -> Vector3:
	var f := -global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > 0.001 else Vector3.FORWARD


func get_right_flat() -> Vector3:
	var r := global_transform.basis.x
	r.y = 0.0
	return r.normalized() if r.length_squared() > 0.001 else Vector3.RIGHT
