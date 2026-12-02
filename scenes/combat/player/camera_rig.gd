extends Node3D
## 第三人称越肩自由视角 + 目标锁定（Target Lock-On）+ 打击感镜头微震动相机臂。

@export var mouse_sensitivity: float = 0.0028
@export var min_pitch: float = -0.75
@export var max_pitch: float = 0.42

@onready var spring_arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D

var yaw: float = 0.0
var pitch: float = -0.22
var lock_target: Node3D = null
var is_locked_on: bool = false
var _shake_trauma: float = 0.0


func _ready() -> void:
	top_level = false
	rotation = Vector3(pitch, yaw, 0.0)
	EventBus.camera_shake_requested.connect(_on_camera_shake_requested)


func _on_camera_shake_requested(trauma: float) -> void:
	_shake_trauma = minf(1.0, maxf(_shake_trauma, trauma))


func set_lock_target(target: Node3D, locked: bool) -> void:
	lock_target = target
	is_locked_on = locked and (target != null and is_instance_valid(target))


func handle_mouse_motion(rel: Vector2) -> void:
	if is_locked_on:
		return
	yaw -= rel.x * mouse_sensitivity
	pitch = clampf(pitch - rel.y * mouse_sensitivity, min_pitch, max_pitch)


func _process(delta: float) -> void:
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

	global_rotation = Vector3(pitch, yaw, 0.0)

	# 跳跃/坠击时平滑拉远镜头臂，保证地面 Boss 预警环与空中身位一目了然
	if spring_arm != null and get_parent() is Node3D:
		var parent_y := (get_parent() as Node3D).global_position.y
		var target_len := 6.05 if parent_y > 0.45 else 5.4
		spring_arm.spring_length = lerpf(spring_arm.spring_length, target_len, clampf(delta * 6.5, 0.0, 1.0))

	# 打击感与法术爆发镜头微震动
	if camera != null:
		if _shake_trauma > 0.001:
			var mag := _shake_trauma * _shake_trauma * 0.28
			camera.h_offset = randf_range(-mag, mag)
			camera.v_offset = randf_range(-mag, mag)
			_shake_trauma = maxf(0.0, _shake_trauma - delta * 2.4)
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
