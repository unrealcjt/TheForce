extends CharacterBody3D
## 序章 Boss：见习圣骑士 · 卡西乌斯（正式 Blender GLB 模型 + 可剥离核契圣甲 + 隐藏高维冷银几何合金内甲 + 破甲碎屑粒子）。

enum State {
	APPROACH,
	WINDUP_SLASH,
	SLASH,
	WINDUP_SHIELD_BASH,
	SHIELD_BASH,
	WINDUP_HEAVY_SLAM,
	HEAVY_SLAM,
	RECOVER,
	STAGGERED,
	DEFEATED,
}

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const CASSIUS_GLB_PATH := "res://assets/models/cassius.glb"
const GRAVITY_ACCEL := 26.0
const BASE_MOVE_SPEED := 3.9

@onready var visual_root: Node3D = $VisualRoot
@onready var telegraph_ring: MeshInstance3D = $TelegraphRing
@onready var shatter_particles: GPUParticles3D = $ArmorShatterParticles
@onready var lock_marker: MeshInstance3D = $LockMarker

var boss_name: String = "见习圣骑士 · 卡西乌斯"
var max_hp: float = 420.0
var hp: float = 420.0
var armor_intact: bool = true
var armor_multiplier: float = 1.0
var broken_by_weakness_circle: bool = false
var combat_active: bool = true
var is_cassius_boss: bool = true
var _is_focused_target: bool = true

var player_ref: Node3D = null
var _state: State = State.APPROACH
var _state_timer: float = 0.0
var _attack_cooldown: float = 1.35
var _hit_applied: bool = false
var _attack_counter: int = 0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _hit_flash: float = 0.0
var _external_pull: Vector3 = Vector3.ZERO
var _barked_non_weakness := false
var _walk_cycle: float = 0.0

# GLB 关节与材质引用
var _model_root: Node3D = null
var _armor_shell: Node3D = null
var _alloy_core: Node3D = null
var _torso_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _cape_pivot: Node3D = null
var _left_leg_pivot: Node3D = null
var _right_leg_pivot: Node3D = null
var _toon_mats: Array[ShaderMaterial] = []
var _telegraph_mat: ShaderMaterial = null


func _ready() -> void:
	_mount_cassius_model()
	if telegraph_ring != null:
		_telegraph_mat = ShaderMaterial.new()
		_telegraph_mat.shader = TELEGRAPH_SHADER
		_telegraph_mat.set_shader_parameter("danger_color", Color(0.95, 0.22, 0.14, 1.0))
		_telegraph_mat.set_shader_parameter("accent_color", Color(1.0, 0.78, 0.34, 1.0))
		_telegraph_mat.set_shader_parameter("intensity", 1.38)
		_telegraph_mat.set_shader_parameter("fill_progress", 0.0)
		telegraph_ring.material_override = _telegraph_mat
		telegraph_ring.visible = false


func _mount_cassius_model() -> void:
	_model_root = ModelLoader.instantiate_glb(CASSIUS_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(1.0, 0.36, 0.24, 1.0), 0.65, Color(0.14, 0.08, 0.11, 1.0))

	_armor_shell = _model_root.find_child("ArmorShell", true, false) as Node3D
	_alloy_core = _model_root.find_child("AlloyCore", true, false) as Node3D
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_cape_pivot = _model_root.find_child("CapePivot", true, false) as Node3D
	_left_leg_pivot = _model_root.find_child("LeftLegPivot", true, false) as Node3D
	_right_leg_pivot = _model_root.find_child("RightLegPivot", true, false) as Node3D

	if _armor_shell != null:
		_armor_shell.visible = true
	if _alloy_core != null:
		_alloy_core.visible = false


func configure_profile(display_name: String, hp_val: float, has_armor: bool, is_cassius: bool = true) -> void:
	boss_name = display_name
	max_hp = hp_val
	hp = hp_val
	armor_intact = has_armor
	is_cassius_boss = is_cassius


func is_alive() -> bool:
	return hp > 0.0 and _state != State.DEFEATED


func set_lock_highlighted(active: bool) -> void:
	_is_focused_target = active
	if lock_marker != null:
		lock_marker.visible = active and is_alive()
	if active and is_alive():
		_emit_vitals()


func initialize_boss(target_player: Node3D, start_armor_mult: float) -> void:
	player_ref = target_player
	hp = max_hp
	armor_intact = true
	armor_multiplier = clampf(start_armor_mult, 0.5, 1.0)
	broken_by_weakness_circle = false
	_state = State.APPROACH
	_attack_cooldown = 1.5
	_barked_non_weakness = false
	if _armor_shell != null:
		_armor_shell.visible = true
	if _alloy_core != null:
		_alloy_core.visible = false
	if _is_focused_target:
		_emit_vitals()


func _physics_process(delta: float) -> void:
	if not combat_active or _state == State.DEFEATED:
		return

	if lock_marker != null and lock_marker.visible:
		lock_marker.rotation.y += delta * 2.8
		lock_marker.position.y = 2.65 + sin(Time.get_ticks_msec() * 0.006) * 0.12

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

	_tick_state_machine(delta)

	if _external_pull.length_squared() > 0.0001:
		global_position += _external_pull
		_external_pull = Vector3.ZERO

	move_and_slide()

	var flat_pos := Vector2(global_position.x, global_position.z)
	if flat_pos.length() > 14.8:
		flat_pos = flat_pos.normalized() * 14.8
		global_position.x = flat_pos.x
		global_position.z = flat_pos.y

	_update_visuals(delta)


func _tick_state_machine(delta: float) -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return

	var to_player := player_ref.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var dir := to_player.normalized() if dist > 0.01 else Vector3.FORWARD

	match _state:
		State.APPROACH:
			_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
			_face_dir(dir, delta * 6.5)
			if dist > 2.6:
				velocity.x = dir.x * BASE_MOVE_SPEED * _slow_factor
				velocity.z = dir.z * BASE_MOVE_SPEED * _slow_factor
			else:
				velocity.x = lerpf(velocity.x, 0.0, delta * 8.0)
				velocity.z = lerpf(velocity.z, 0.0, delta * 8.0)

			if _attack_cooldown <= 0.0 and dist <= 4.4:
				_choose_next_attack(dist)

		State.WINDUP_SLASH:
			velocity.x = lerpf(velocity.x, 0.0, delta * 8.0)
			velocity.z = lerpf(velocity.z, 0.0, delta * 8.0)
			_face_dir(dir, delta * 7.5)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.SLASH
				_state_timer = 0.24
				_hit_applied = false

		State.SLASH:
			velocity.x = dir.x * 6.5
			velocity.z = dir.z * 6.5
			_state_timer -= delta
			if not _hit_applied and _state_timer <= 0.14:
				_hit_applied = true
				_try_hit_player(3.3, 18.0)
			if _state_timer <= 0.0:
				_enter_recover(1.15)

		State.WINDUP_SHIELD_BASH:
			velocity.x = lerpf(velocity.x, 0.0, delta * 8.0)
			velocity.z = lerpf(velocity.z, 0.0, delta * 8.0)
			_face_dir(dir, delta * 8.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.SHIELD_BASH
				_state_timer = 0.28
				_hit_applied = false

		State.SHIELD_BASH:
			velocity.x = dir.x * 10.5
			velocity.z = dir.z * 10.5
			_state_timer -= delta
			if not _hit_applied and _state_timer <= 0.18:
				_hit_applied = true
				_try_hit_player(3.1, 22.0)
			if _state_timer <= 0.0:
				_enter_recover(1.35)

		State.WINDUP_HEAVY_SLAM:
			velocity.x = 0.0
			velocity.z = 0.0
			_face_dir(dir, delta * 4.5)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.HEAVY_SLAM
				_state_timer = 0.30
				_hit_applied = false

		State.HEAVY_SLAM:
			velocity.x = 0.0
			velocity.z = 0.0
			_state_timer -= delta
			if not _hit_applied and _state_timer <= 0.20:
				_hit_applied = true
				AudioManager.play_sfx("boss_slam", -1.5)
				EventBus.combat_vfx_requested.emit("heavy_slam", global_position, Color(1.0, 0.35, 0.16), 1.1)
				EventBus.camera_shake_requested.emit(0.65)
				_try_hit_player(4.6, 30.0, true)
			if _state_timer <= 0.0:
				_enter_recover(1.85)

		State.RECOVER:
			velocity.x = lerpf(velocity.x, 0.0, delta * 8.0)
			velocity.z = lerpf(velocity.z, 0.0, delta * 8.0)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.APPROACH
				_attack_cooldown = 0.75

		State.STAGGERED:
			velocity.x = lerpf(velocity.x, 0.0, delta * 10.0)
			velocity.z = lerpf(velocity.z, 0.0, delta * 10.0)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.APPROACH
				_attack_cooldown = 0.9


func _choose_next_attack(dist: float) -> void:
	_attack_counter += 1
	AudioManager.play_sfx("boss_windup", -6.5, 0.85 if _attack_counter % 3 == 0 else 1.05)
	if _attack_counter % 3 == 0:
		_state = State.WINDUP_HEAVY_SLAM
		_state_timer = 1.05
	elif dist > 3.1 or _attack_counter % 2 == 0:
		_state = State.WINDUP_SHIELD_BASH
		_state_timer = 0.72
	else:
		_state = State.WINDUP_SLASH
		_state_timer = 0.65


func _enter_recover(duration: float) -> void:
	_state = State.RECOVER
	_state_timer = duration


func _try_hit_player(max_range: float, damage: float, is_ground_attack: bool = false) -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var dist := Vector2(player_ref.global_position.x - global_position.x, player_ref.global_position.z - global_position.z).length()
	if dist <= max_range and player_ref.has_method("receive_boss_attack"):
		player_ref.call("receive_boss_attack", damage, self, is_ground_attack)


func receive_martial_hit(raw_damage: float, armor_pierce: float, elem: String) -> void:
	if _state == State.DEFEATED:
		return
	var effective := _compute_mitigated_damage(raw_damage, armor_pierce)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 1.85, 0), effective, elem, not armor_intact, false)
	_apply_damage(effective)


func receive_magic_circle_hit(recipe: Dictionary, raw_damage: float, armor_pierce: float, breaks_strong_armor: bool, convert_armor_bonus: float, is_burst: bool) -> void:
	if _state == State.DEFEATED:
		return

	var extra := 0.0
	if convert_armor_bonus > 0.0 and armor_intact:
		extra = convert_armor_bonus

	if breaks_strong_armor and armor_intact:
		_shatter_strong_armor(recipe)
	elif is_burst and armor_intact and not _barked_non_weakness:
		_barked_non_weakness = true
		EventBus.combat_bark_triggered.emit("卡西乌斯", "cassius", "“好古怪的法阵威势……但只要『核契』不破，圣堂之盾就绝不会倒下！”", 4.0)

	var effective := _compute_mitigated_damage(raw_damage, armor_pierce) + extra
	var elem_tag := "unification" if String(recipe.get("id", "")) == "grand_unification" else String(recipe.get("dominant", "G"))
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.05, 0), effective, elem_tag, is_burst or extra > 0.0, false)
	_apply_damage(effective)


func _shatter_strong_armor(_recipe: Dictionary) -> void:
	armor_intact = false
	broken_by_weakness_circle = true
	if _armor_shell != null:
		_armor_shell.visible = false
	if _alloy_core != null:
		_alloy_core.visible = true
	if shatter_particles != null:
		shatter_particles.restart()
		shatter_particles.emitting = true

	_state = State.STAGGERED
	_state_timer = 5.0
	_hit_flash = 1.0
	AudioManager.play_sfx("armor_shatter", -1.0)
	EventBus.combat_vfx_requested.emit("parry_clash", global_position + Vector3(0, 1.35, 0), Color(0.55, 0.92, 1.0), 1.45)
	EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.55, 0), "★ 破防！核契圣甲崩裂！", Color(0.42, 0.98, 0.72), 1.40)
	EventBus.camera_shake_requested.emit(0.85)
	EventBus.boss_armor_shattered.emit(true)
	EventBus.combat_hitstop_requested.emit(0.088, 0.24)
	if is_cassius_boss:
		EventBus.combat_bark_triggered.emit(
			"卡西乌斯",
			"cassius",
			"“呜啊——！怎么回事？！我的『核契』圣甲……在重力下自己风化崩开了？！不，胸口里面露出来的那一层……那是什么？！”",
			5.2
		)
	else:
		EventBus.combat_bark_triggered.emit(
			boss_name,
			"cassius",
			"“不可能……圣堂锻造的核契重甲竟然被重力与蚀变同时瓦解了？！”",
			4.0
		)


func on_parried() -> void:
	if _state == State.DEFEATED:
		return
	_state = State.STAGGERED
	_state_timer = 1.45
	_hit_flash = 0.85


func apply_external_pull(offset: Vector3) -> void:
	if _state == State.DEFEATED:
		return
	_external_pull += offset


func apply_slow_modifier(factor: float, duration: float) -> void:
	_slow_factor = minf(_slow_factor, clampf(factor, 0.25, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func _compute_mitigated_damage(raw_damage: float, armor_pierce: float) -> float:
	if not armor_intact:
		return raw_damage * 1.35
	var base_reduction := 0.55 * armor_multiplier
	var effective_reduction := base_reduction * (1.0 - clampf(armor_pierce, 0.0, 1.0))
	return raw_damage * (1.0 - effective_reduction)


func _apply_damage(amount: float) -> void:
	hp = maxf(0.0, hp - amount)
	_hit_flash = 0.85
	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_state = State.DEFEATED
		telegraph_ring.visible = false
		if lock_marker != null:
			lock_marker.visible = false
		var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
		if col_shape != null:
			col_shape.disabled = true
		var tw := create_tween().set_parallel(true)
		tw.tween_property(visual_root, "rotation:x", -1.35, 0.48)
		tw.tween_property(visual_root, "position:y", -0.40, 0.48)


func _face_dir(dir: Vector3, weight: float) -> void:
	if dir.length_squared() < 0.001:
		return
	var target_yaw := atan2(dir.x, dir.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _update_visuals(delta: float) -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if horiz_speed > 0.3:
		_walk_cycle += delta * (3.5 + horiz_speed * 0.9)
	else:
		_walk_cycle = lerpf(_walk_cycle, 0.0, delta * 6.0)

	var leg_swing := sin(_walk_cycle) * minf(horiz_speed / BASE_MOVE_SPEED, 1.0) * 0.48
	if _left_leg_pivot != null:
		_left_leg_pivot.rotation.x = lerpf(_left_leg_pivot.rotation.x, leg_swing, clampf(delta * 12.0, 0.0, 1.0))
	if _right_leg_pivot != null:
		_right_leg_pivot.rotation.x = lerpf(_right_leg_pivot.rotation.x, -leg_swing, clampf(delta * 12.0, 0.0, 1.0))

	var r_arm_target := Vector3(-0.25, 0.0, 0.0)
	var l_arm_target := Vector3(-0.45, 0.25, 0.0)
	var torso_pitch := 0.0
	var is_windup := false
	var show_slam_ring := false

	match _state:
		State.WINDUP_SLASH:
			r_arm_target = Vector3(-1.85, -0.55, -0.35)
			is_windup = true
		State.SLASH:
			r_arm_target = Vector3(-0.35, 1.15, 0.35)
		State.WINDUP_SHIELD_BASH:
			l_arm_target = Vector3(-1.25, -0.35, 0.25)
			torso_pitch = 0.14
			is_windup = true
		State.SHIELD_BASH:
			l_arm_target = Vector3(-1.45, -0.65, 0.1)
			torso_pitch = 0.28
		State.WINDUP_HEAVY_SLAM:
			r_arm_target = Vector3(-2.65, 0.0, 0.0)
			l_arm_target = Vector3(-1.95, -0.3, 0.0)
			torso_pitch = -0.15
			is_windup = true
			show_slam_ring = true
		State.HEAVY_SLAM:
			r_arm_target = Vector3(0.15, 0.0, 0.0)
			torso_pitch = 0.32
		State.STAGGERED:
			r_arm_target = Vector3(0.35, -0.3, 0.25)
			l_arm_target = Vector3(0.25, 0.3, -0.25)
			torso_pitch = 0.36
			visual_root.position.y = lerpf(visual_root.position.y, -0.28, delta * 8.0)
		_:
			visual_root.position.y = lerpf(visual_root.position.y, 0.0, delta * 8.0)

	if _state != State.STAGGERED:
		visual_root.position.y = lerpf(visual_root.position.y, 0.0, delta * 8.0)

	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(r_arm_target, clampf(delta * 14.0, 0.0, 1.0))
	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(l_arm_target, clampf(delta * 12.0, 0.0, 1.0))
	if _torso_pivot != null:
		_torso_pivot.rotation.x = lerpf(_torso_pivot.rotation.x, torso_pitch, clampf(delta * 10.0, 0.0, 1.0))
	if _cape_pivot != null:
		_cape_pivot.rotation.x = lerpf(_cape_pivot.rotation.x, -clampf(horiz_speed * 0.07, 0.0, 0.42), clampf(delta * 8.0, 0.0, 1.0))

	telegraph_ring.visible = show_slam_ring
	if show_slam_ring:
		telegraph_ring.scale = Vector3(9.2, 1.0, 9.2)
		if _telegraph_mat != null:
			var prog := clampf(1.0 - _state_timer / 1.05, 0.0, 1.0)
			_telegraph_mat.set_shader_parameter("fill_progress", prog)

	var flash := maxf(_hit_flash, 0.48 if is_windup else 0.0)
	var fcol := Color(1.0, 0.80, 0.25, 1.0) if is_windup else Color(1.0, 0.35, 0.25, 1.0)
	var rim_col := Color(0.50, 0.90, 1.0, 1.0) if not armor_intact else Color(1.0, 0.36, 0.24, 1.0)
	for sm in _toon_mats:
		sm.set_shader_parameter("flash_amount", flash)
		sm.set_shader_parameter("flash_color", fcol)
		sm.set_shader_parameter("rim_color", rim_col)


func _emit_vitals() -> void:
	EventBus.boss_vitals_changed.emit(boss_name, hp, max_hp, armor_intact, armor_multiplier)
