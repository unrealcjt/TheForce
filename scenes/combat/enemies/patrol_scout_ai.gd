extends CharacterBody3D
## 教会先遣巡哨剑士（高机动近战杂兵 / 第一幕多敌遭遇战主力）：
## 使用 Blender 制作的 patrol_scout.glb 模型，具备侧翼包抄、高速突刺斩、可弹反硬直与被重力法阵聚怪牵引机制。

enum State {
	APPROACH,
	WINDUP_SLASH,
	SLASH,
	WINDUP_LUNGE,
	LUNGE,
	RECOVER,
	STAGGERED,
	DEFEATED,
}

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const SCOUT_GLB_PATH := "res://assets/models/patrol_scout.glb"
const GRAVITY_ACCEL := 26.0
const BASE_MOVE_SPEED := 4.8

@onready var visual_root: Node3D = $VisualRoot
@onready var lock_marker: MeshInstance3D = $LockMarker

var boss_name: String = "教会巡哨剑士"
var max_hp: float = 140.0
var hp: float = 140.0
var armor_intact: bool = false
var armor_multiplier: float = 1.0
var broken_by_weakness_circle: bool = false
var combat_active: bool = true
var flank_sign: float = 1.0

var player_ref: Node3D = null
var _state: State = State.APPROACH
var _state_timer: float = 0.0
var _attack_cooldown: float = 1.1
var _hit_applied: bool = false
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _hit_flash: float = 0.0
var _external_pull: Vector3 = Vector3.ZERO
var _walk_cycle: float = 0.0
var _is_focused_target: bool = false

var _model_root: Node3D = null
var _torso_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _cape_pivot: Node3D = null
var _left_leg_pivot: Node3D = null
var _right_leg_pivot: Node3D = null
var _toon_mats: Array[ShaderMaterial] = []


func _ready() -> void:
	_mount_scout_model()
	if lock_marker != null:
		lock_marker.visible = false


func _mount_scout_model() -> void:
	_model_root = ModelLoader.instantiate_glb(SCOUT_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(0.28, 0.80, 1.0, 1.0), 0.62, Color(0.08, 0.10, 0.16, 1.0))
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_cape_pivot = _model_root.find_child("CapePivot", true, false) as Node3D
	_left_leg_pivot = _model_root.find_child("LeftLegPivot", true, false) as Node3D
	_right_leg_pivot = _model_root.find_child("RightLegPivot", true, false) as Node3D


func configure_profile(display_name: String, hp_val: float, has_armor: bool, flank: float = 1.0) -> void:
	boss_name = display_name
	max_hp = hp_val
	hp = hp_val
	armor_intact = has_armor
	flank_sign = flank


func initialize_boss(target_player: Node3D, start_armor_mult: float) -> void:
	player_ref = target_player
	hp = max_hp
	armor_multiplier = clampf(start_armor_mult, 0.5, 1.0)
	_state = State.APPROACH
	_attack_cooldown = randf_range(0.9, 1.8)
	visible = true


func is_alive() -> bool:
	return hp > 0.0 and _state != State.DEFEATED


func set_lock_highlighted(active: bool) -> void:
	_is_focused_target = active
	if lock_marker != null:
		lock_marker.visible = active and is_alive()
	if active and is_alive():
		_emit_vitals()


func _physics_process(delta: float) -> void:
	if not combat_active or _state == State.DEFEATED:
		return

	if lock_marker != null and lock_marker.visible:
		lock_marker.rotation.y += delta * 3.0
		lock_marker.position.y = 2.25 + sin(Time.get_ticks_msec() * 0.006) * 0.10

	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			_slow_factor = 1.0
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 4.5)

	if not is_on_floor():
		velocity.y -= GRAVITY_ACCEL * delta
	else:
		velocity.y = 0.0

	var to_player := Vector3.ZERO
	var dist := 99.0
	if player_ref != null and is_instance_valid(player_ref):
		to_player = player_ref.global_position - global_position
		to_player.y = 0.0
		dist = to_player.length()

	var spd := BASE_MOVE_SPEED * _slow_factor
	match _state:
		State.APPROACH:
			_attack_cooldown -= delta * _slow_factor
			if dist > 2.4 and to_player.length_squared() > 0.01:
				var forward := to_player.normalized()
				var side := Vector3(-forward.z, 0.0, forward.x) * flank_sign
				var desired := (forward + side * (0.42 if dist < 6.5 else 0.15)).normalized()
				velocity.x = desired.x * spd
				velocity.z = desired.z * spd
				_face_dir(forward, delta)
			else:
				velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))
				if to_player.length_squared() > 0.01:
					_face_dir(to_player.normalized(), delta)

			if _attack_cooldown <= 0.0 and dist <= 6.2:
				_hit_applied = false
				if dist <= 3.0:
					_state = State.WINDUP_SLASH
					_state_timer = 0.48
				else:
					_state = State.WINDUP_LUNGE
					_state_timer = 0.56
				AudioManager.play_sfx("boss_windup", -8.0, 1.25)

		State.WINDUP_SLASH:
			velocity.x *= 0.82
			velocity.z *= 0.82
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 1.4)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.SLASH
				_state_timer = 0.24
				AudioManager.play_sfx("slash_light", -6.0, 0.92)

		State.SLASH:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 5.0 * _slow_factor
			velocity.z = fwd.z * 5.0 * _slow_factor
			if not _hit_applied and _state_timer <= 0.15:
				_hit_applied = true
				_check_hit_player(2.9, 13.0)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.65

		State.WINDUP_LUNGE:
			velocity.x *= 0.80
			velocity.z *= 0.80
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 1.6)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.LUNGE
				_state_timer = 0.30
				AudioManager.play_sfx("dodge_whoosh", -6.0, 1.15)

		State.LUNGE:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 11.5 * _slow_factor
			velocity.z = fwd.z * 11.5 * _slow_factor
			if not _hit_applied and _state_timer <= 0.20:
				_hit_applied = true
				_check_hit_player(3.1, 16.0)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.85

		State.RECOVER:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.APPROACH
				_attack_cooldown = randf_range(1.1, 1.9)

		State.STAGGERED:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.APPROACH
				_attack_cooldown = 1.0

	# 引力牵引叠加（轻装巡哨更容易被 G / G+E 磁暴漩涡拽到阵心聚怪！）
	if _external_pull.length_squared() > 0.0001:
		global_position += _external_pull * 1.45
		_external_pull = Vector3.ZERO

	move_and_slide()

	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > 14.8:
		flat = flat.normalized() * 14.8
		global_position.x = flat.x
		global_position.z = flat.y

	_update_visual_feedback(delta)


func _face_dir(dir: Vector3, delta: float) -> void:
	var target_yaw := atan2(dir.x, dir.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 9.0, 0.0, 1.0))


func _check_hit_player(hit_range: float, damage: float) -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var d := Vector2(player_ref.global_position.x - global_position.x, player_ref.global_position.z - global_position.z).length()
	if d <= hit_range and player_ref.has_method("receive_enemy_attack"):
		player_ref.call("receive_enemy_attack", damage, self)


func _update_visual_feedback(delta: float) -> void:
	var windup_t := 0.0
	if _state == State.WINDUP_SLASH or _state == State.WINDUP_LUNGE:
		windup_t = 0.72
	for mat in _toon_mats:
		mat.set_shader_parameter("flash_amount", _hit_flash)
		mat.set_shader_parameter("windup_amount", windup_t)

	if _model_root == null:
		return

	var horiz_spd := Vector2(velocity.x, velocity.z).length()
	if horiz_spd > 0.35:
		_walk_cycle += delta * horiz_spd * 2.1
	var leg_swing := sin(_walk_cycle) * 0.50 if horiz_spd > 0.35 else 0.0

	var torso_pitch := 0.0
	var torso_yaw := 0.0
	var r_arm := Vector3(0.0, 0.0, 0.0)
	var l_arm := Vector3(0.18, 0.0, 0.0)
	var cape_pitch := 0.14 + clampf(horiz_spd * 0.05, 0.0, 0.45)

	match _state:
		State.APPROACH:
			torso_pitch = 0.08
			r_arm = Vector3(0.28 + leg_swing * 0.2, 0.0, -0.08)
		State.WINDUP_SLASH:
			torso_yaw = -0.58
			r_arm = Vector3(-1.35, -0.25, -0.55)
		State.SLASH:
			torso_yaw = 0.68
			r_arm = Vector3(0.65, 0.72, 0.25)
		State.WINDUP_LUNGE:
			torso_pitch = 0.26
			r_arm = Vector3(-0.75, 0.0, -0.25)
		State.LUNGE:
			torso_pitch = 0.38
			r_arm = Vector3(1.15, 0.0, 0.0)
			cape_pitch = 0.65
		State.STAGGERED:
			torso_pitch = 0.32
			r_arm = Vector3(0.35, 0.0, -0.55)
			l_arm = Vector3(0.35, 0.0, 0.55)

	var k := clampf(delta * 14.0, 0.0, 1.0)
	if _torso_pivot != null:
		_torso_pivot.rotation.x = lerpf(_torso_pivot.rotation.x, torso_pitch, k)
		_torso_pivot.rotation.y = lerpf(_torso_pivot.rotation.y, torso_yaw, k)
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(r_arm, k)
	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(l_arm, k)
	if _cape_pivot != null:
		_cape_pivot.rotation.x = lerpf(_cape_pivot.rotation.x, cape_pitch, k)
	if _left_leg_pivot != null:
		_left_leg_pivot.rotation.x = lerpf(_left_leg_pivot.rotation.x, leg_swing, k)
	if _right_leg_pivot != null:
		_right_leg_pivot.rotation.x = lerpf(_right_leg_pivot.rotation.x, -leg_swing, k)


func receive_martial_hit(raw_damage: float, _armor_pierce: float, elem: String) -> void:
	if not is_alive():
		return
	var dmg := raw_damage * (1.25 if _state == State.STAGGERED else 1.0)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 1.65, 0), dmg, elem, _state == State.STAGGERED, false)
	hp = maxf(0.0, hp - dmg)
	_hit_flash = 1.0
	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_on_defeated()


func receive_magic_circle_hit(recipe: Dictionary, raw_damage: float, _armor_pierce: float, _breaks_armor: bool, _convert_bonus: float, is_burst: bool) -> void:
	if not is_alive():
		return
	var dmg := raw_damage * (1.25 if _state == State.STAGGERED else 1.0)
	var elem_tag := "unification" if String(recipe.get("id", "")) == "grand_unification" else String(recipe.get("dominant", "G"))
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 1.85, 0), dmg, elem_tag, is_burst, false)
	hp = maxf(0.0, hp - dmg)
	_hit_flash = 1.0
	if is_burst and _state != State.STAGGERED:
		_state = State.STAGGERED
		_state_timer = 1.35
	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_on_defeated()


func apply_external_pull(delta_vec: Vector3) -> void:
	_external_pull += delta_vec


func apply_slow_modifier(factor: float, duration: float) -> void:
	_slow_factor = minf(_slow_factor, clampf(factor, 0.30, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func on_parried() -> void:
	if not is_alive():
		return
	_state = State.STAGGERED
	_state_timer = 2.0
	_hit_flash = 1.0


func _on_defeated() -> void:
	_state = State.DEFEATED
	if lock_marker != null:
		lock_marker.visible = false
	var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col_shape != null:
		col_shape.disabled = true
	EventBus.combat_vfx_requested.emit("hit_sparks", global_position + Vector3(0, 1.1, 0), Color(0.32, 0.84, 1.0), 1.4)
	AudioManager.play_sfx("hit_flesh", -3.0, 0.78)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(visual_root, "rotation:x", -1.45, 0.42)
	tw.tween_property(visual_root, "position:y", -0.35, 0.42)
	if _is_focused_target:
		_emit_vitals()


func _emit_vitals() -> void:
	EventBus.boss_vitals_changed.emit(boss_name, hp, max_hp, armor_intact, armor_multiplier)
