extends CharacterBody3D
## 第二幕终战 Boss：失控尖塔校准构造体「四律仲裁者 · 零号」（540 HP · 三阶段动态力场调谐机制）：
## - 一阶段（100% ~ 66% HP）：【曜弧超频态 (E)】—— 高速雷弧冲锋 + 延迟雷电落点；用含重渊(G)法阵（G+E / G+W / G+S / 纯G / 大统一）可瞬间接地镇压！
## - 二阶段（66% ~ 33% HP）：【核契过载态 (S)】—— 炽红晶格重压护盾 + 延迟聚变震爆；用 G+W（熵寂深渊）、S+W（禁忌炼成）或大统一可撕裂过载护盾！
## - 三阶段（<= 33% HP）：【四律临界失控态】—— 四颗元素核狂暴旋绕、展开全屏脉动；命中任意双力融合阵或大统一奇点即触发「核心校准同步破防」（5.0s 大硬直 + 1.40x 易伤 + 记录真结局标记 broken_by_weakness_circle）！

enum State {
	HOVER_APPROACH,
	WINDUP_ARC_DASH,
	ARC_DASH,
	WINDUP_TWIN_CLEAVE,
	TWIN_CLEAVE,
	WINDUP_NOVA_RING,
	NOVA_RING,
	RECOVER,
	STAGGERED,
	DEFEATED,
}

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const CALIBRATOR_GLB_PATH := "res://assets/models/calibrator_automaton.glb"
const GRAVITY_ACCEL := 26.0
const BASE_MOVE_SPEED := 4.3

@onready var visual_root: Node3D = $VisualRoot
@onready var lock_marker: MeshInstance3D = $LockMarker
@onready var telegraph_ring: MeshInstance3D = $TelegraphRing
@onready var burst_particles: GPUParticles3D = $SyncBurstParticles

var boss_name: String = "四律仲裁者 · 零号 [曜弧超频态]"
var base_title: String = "四律仲裁者 · 零号"
var max_hp: float = 540.0
var hp: float = 540.0
var armor_intact: bool = true # 调谐护盾状态（阶段弱点命中可击破当前阶段护盾）
var armor_multiplier: float = 1.0
var broken_by_weakness_circle: bool = false
var combat_active: bool = true
var phase_index: int = 1 # 1=E超频, 2=S过载, 3=四律临界

var player_ref: Node3D = null
var _state: State = State.HOVER_APPROACH
var _state_timer: float = 0.0
var _attack_cooldown: float = 1.4
var _hit_applied: bool = false
var _attack_counter: int = 0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _hit_flash: float = 0.0
var _external_pull: Vector3 = Vector3.ZERO
var _anim_time: float = 0.0
var _is_focused_target: bool = true

var _model_root: Node3D = null
var _torso_pivot: Node3D = null
var _gyro_pivot: Node3D = null
var _nodes_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _toon_mats: Array[ShaderMaterial] = []
var _telegraph_mat: ShaderMaterial = null


func _ready() -> void:
	_mount_model()
	if lock_marker != null:
		lock_marker.visible = false
	if telegraph_ring != null:
		_telegraph_mat = ShaderMaterial.new()
		_telegraph_mat.shader = TELEGRAPH_SHADER
		_telegraph_mat.set_shader_parameter("danger_color", Color(0.22, 0.82, 0.98, 1.0))
		_telegraph_mat.set_shader_parameter("accent_color", Color(0.95, 0.90, 0.62, 1.0))
		_telegraph_mat.set_shader_parameter("intensity", 1.40)
		_telegraph_mat.set_shader_parameter("fill_progress", 0.0)
		telegraph_ring.material_override = _telegraph_mat
		telegraph_ring.visible = false


func _mount_model() -> void:
	_model_root = ModelLoader.instantiate_glb(CALIBRATOR_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(0.28, 0.84, 1.0, 1.0), 0.72, Color(0.07, 0.08, 0.16, 1.0))
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_gyro_pivot = _model_root.find_child("GyroOuterPivot", true, false) as Node3D
	_nodes_pivot = _model_root.find_child("ForceNodesPivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D


func configure_profile(display_name: String, hp_val: float, _has_armor: bool, _extra: bool = false) -> void:
	base_title = display_name
	max_hp = hp_val
	hp = hp_val
	_sync_phase_name()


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
	phase_index = 1
	armor_intact = true
	armor_multiplier = clampf(start_armor_mult, 0.65, 1.0)
	broken_by_weakness_circle = false
	_state = State.HOVER_APPROACH
	_attack_cooldown = 1.4
	_sync_phase_name()
	if _is_focused_target:
		_emit_vitals()


func _sync_phase_name() -> void:
	match phase_index:
		1:
			boss_name = "%s [一阶·曜弧超频]" % base_title
		2:
			boss_name = "%s [二阶·核契过载]" % base_title
		_:
			boss_name = "%s [三阶·四律临界]" % base_title


func _physics_process(delta: float) -> void:
	if not combat_active or _state == State.DEFEATED:
		return

	_anim_time += delta
	if lock_marker != null and lock_marker.visible:
		lock_marker.rotation.y += delta * 2.8
		lock_marker.position.y = 3.25 + sin(_anim_time * 5.0) * 0.14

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

	var spd := BASE_MOVE_SPEED * (1.15 if phase_index == 3 else 1.0) * _slow_factor
	match _state:
		State.HOVER_APPROACH:
			_attack_cooldown -= delta * _slow_factor
			if dist > 3.2 and to_player.length_squared() > 0.01:
				var fwd := to_player.normalized()
				velocity.x = lerpf(velocity.x, fwd.x * spd, clampf(delta * 7.0, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, fwd.z * spd, clampf(delta * 7.0, 0.0, 1.0))
				_face_dir(fwd, delta * 9.0)
			else:
				velocity.x *= 0.85
				velocity.z *= 0.85
				if to_player.length_squared() > 0.01:
					_face_dir(to_player.normalized(), delta * 9.0)

			if _attack_cooldown <= 0.0:
				_attack_counter += 1
				_hit_applied = false
				if _attack_counter % 3 == 0:
					_state = State.WINDUP_NOVA_RING
					_state_timer = 1.05
					AudioManager.play_sfx("boss_windup", -3.5, 0.78)
				elif dist > 4.6:
					_state = State.WINDUP_ARC_DASH
					_state_timer = 0.62
					AudioManager.play_sfx("boss_windup", -4.5, 1.30)
				else:
					_state = State.WINDUP_TWIN_CLEAVE
					_state_timer = 0.65
					AudioManager.play_sfx("boss_windup", -4.5, 1.05)

		State.WINDUP_ARC_DASH:
			velocity.x *= 0.82
			velocity.z *= 0.82
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 12.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.ARC_DASH
				_state_timer = 0.34
				AudioManager.play_sfx("spell_electric", -4.0, 1.15)

		State.ARC_DASH:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 13.5 * _slow_factor
			velocity.z = fwd.z * 13.5 * _slow_factor
			if not _hit_applied and _state_timer <= 0.22:
				_hit_applied = true
				if dist <= 3.6 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 21.0, self)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.88

		State.WINDUP_TWIN_CLEAVE:
			velocity.x *= 0.84
			velocity.z *= 0.84
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 10.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.TWIN_CLEAVE
				_state_timer = 0.30
				AudioManager.play_sfx("slash_heavy", -3.0, 0.90)

		State.TWIN_CLEAVE:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 5.8 * _slow_factor
			velocity.z = fwd.z * 5.8 * _slow_factor
			if not _hit_applied and _state_timer <= 0.18:
				_hit_applied = true
				if dist <= 4.0 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 23.0, self)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.95

		State.WINDUP_NOVA_RING:
			velocity.x *= 0.80
			velocity.z *= 0.80
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.NOVA_RING
				_state_timer = 0.38
				var col := _phase_color()
				EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.5, 0), col, 1.75)
				AudioManager.play_sfx("boss_slam", -1.5, 0.86)
				EventBus.camera_shake_requested.emit(0.68)
				if dist <= 5.2 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 30.0, self, true)

		State.NOVA_RING:
			velocity.x *= 0.85
			velocity.z *= 0.85
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 1.65

		State.RECOVER:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.HOVER_APPROACH
				_attack_cooldown = 1.05 if phase_index == 3 else 1.35

		State.STAGGERED:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.HOVER_APPROACH
				_attack_cooldown = 1.1

	if _external_pull.length_squared() > 0.0001:
		global_position += _external_pull * 0.55
		_external_pull = Vector3.ZERO

	move_and_slide()

	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > 14.5:
		flat = flat.normalized() * 14.5
		global_position.x = flat.x
		global_position.z = flat.y

	_update_visuals(delta)


func _phase_color() -> Color:
	match phase_index:
		1: return Color(0.24, 0.86, 1.0, 1.0)
		2: return Color(1.0, 0.34, 0.18, 1.0)
		_: return Color(0.82, 0.52, 1.0, 1.0)


func _face_dir(dir: Vector3, weight: float) -> void:
	var target_yaw := atan2(dir.x, dir.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _update_visuals(delta: float) -> void:
	var hover_y := 0.25 + sin(_anim_time * 2.5) * 0.12 if _state != State.STAGGERED else -0.35
	visual_root.position.y = lerpf(visual_root.position.y, hover_y, clampf(delta * 8.0, 0.0, 1.0))

	var spin_mult := 2.8 if phase_index == 3 else (1.8 if phase_index == 2 else 1.1)
	if _gyro_pivot != null:
		_gyro_pivot.rotation.y += delta * 1.6 * spin_mult
		_gyro_pivot.rotation.x += delta * 0.8 * spin_mult
	if _nodes_pivot != null:
		_nodes_pivot.rotation.y -= delta * 2.1 * spin_mult

	var l_arm := Vector3(-0.25, 0.0, 0.18)
	var r_arm := Vector3(-0.25, 0.0, -0.18)
	var is_windup := false
	var show_nova := false
	match _state:
		State.WINDUP_ARC_DASH:
			l_arm = Vector3(-1.35, -0.35, 0.45)
			r_arm = Vector3(-1.35, 0.35, -0.45)
			is_windup = true
		State.ARC_DASH:
			l_arm = Vector3(0.45, 0.25, 0.10)
			r_arm = Vector3(0.45, -0.25, -0.10)
		State.WINDUP_TWIN_CLEAVE:
			l_arm = Vector3(-1.85, -0.5, 0.3)
			r_arm = Vector3(-1.85, 0.5, -0.3)
			is_windup = true
		State.TWIN_CLEAVE:
			l_arm = Vector3(0.25, 0.85, -0.2)
			r_arm = Vector3(0.25, -0.85, 0.2)
		State.WINDUP_NOVA_RING:
			l_arm = Vector3(-2.4, 0.0, 0.65)
			r_arm = Vector3(-2.4, 0.0, -0.65)
			is_windup = true
			show_nova = true
		State.STAGGERED:
			l_arm = Vector3(0.65, 0.0, 0.65)
			r_arm = Vector3(0.65, 0.0, -0.65)

	var k := clampf(delta * 12.0, 0.0, 1.0)
	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(l_arm, k)
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(r_arm, k)

	if telegraph_ring != null:
		telegraph_ring.visible = show_nova
		if show_nova:
			telegraph_ring.scale = Vector3(10.6, 1.0, 10.6)
			if _telegraph_mat != null:
				var pc := _phase_color()
				var prog := clampf(1.0 - _state_timer / 1.05, 0.0, 1.0)
				_telegraph_mat.set_shader_parameter("danger_color", pc)
				_telegraph_mat.set_shader_parameter("fill_progress", prog)

	var rim_c := _phase_color()
	var flash := maxf(_hit_flash, 0.48 if is_windup else 0.0)
	var fcol := Color(1.0, 0.92, 0.55, 1.0) if is_windup else rim_c
	for sm in _toon_mats:
		sm.set_shader_parameter("flash_amount", flash)
		sm.set_shader_parameter("flash_color", fcol)
		sm.set_shader_parameter("rim_color", rim_c)


func receive_martial_hit(raw_damage: float, armor_pierce: float, elem: String) -> void:
	if not is_alive():
		return
	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.0, 0), dmg, elem, not armor_intact, false)
	_apply_damage(dmg)


func receive_magic_circle_hit(recipe: Dictionary, raw_damage: float, armor_pierce: float, _breaks_armor: bool, convert_bonus: float, is_burst: bool) -> void:
	if not is_alive():
		return
	var rid := String(recipe.get("id", ""))
	var elems: Array = recipe.get("elements", [])
	var cat := String(recipe.get("category", ""))

	var phase_matched := false
	if phase_index == 1:
		# 一阶曜弧超频：任何含引力 G 的法阵或大统一均可接地镇压！
		phase_matched = elems.has("G") or rid == "grand_unification"
	elif phase_index == 2:
		# 二阶核契过载：G+W 熵寂深渊、S+W 禁忌炼成或大统一可瓦解过载！
		phase_matched = rid in ["dual_G_W", "dual_S_W", "grand_unification"]
	else:
		# 三阶四律临界：任意双力融合阵或大统一奇点即可触发核心同步破防！
		phase_matched = (cat == "dual" or cat == "unification")

	if armor_intact and phase_matched:
		_trigger_phase_calibration_break(rid == "grand_unification")

	var bonus := convert_bonus if (armor_intact and is_burst and convert_bonus > 0.0) else 0.0
	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce) + bonus
	var elem_tag := "unification" if rid == "grand_unification" else String(recipe.get("dominant", "G"))
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.2, 0), dmg, elem_tag, is_burst or phase_matched, false)
	_apply_damage(dmg)


func _trigger_phase_calibration_break(is_unification: bool = false) -> void:
	armor_intact = false
	_state = State.STAGGERED
	_state_timer = 5.0 if (phase_index == 3 or is_unification) else 3.2
	_hit_flash = 1.0
	if burst_particles != null:
		burst_particles.restart()
		burst_particles.emitting = true
	AudioManager.play_sfx("armor_shatter", -1.0, 1.08)
	EventBus.combat_vfx_requested.emit("hit_sparks", global_position + Vector3(0, 1.6, 0), _phase_color(), 1.9)
	var break_txt := "★ 破防！核心校准同步！" if (phase_index == 3 or is_unification) else ("★ 破防！曜弧接地镇压！" if phase_index == 1 else "★ 破防！核契过载盾瓦解！")
	EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.85, 0), break_txt, _phase_color().lightened(0.25), 1.42)
	EventBus.camera_shake_requested.emit(0.88)
	EventBus.combat_hitstop_requested.emit(0.088, 0.24)

	if phase_index == 3 or is_unification:
		broken_by_weakness_circle = true
		EventBus.boss_armor_shattered.emit(true)
		EventBus.combat_bark_triggered.emit(
			"艾琳",
			"erin",
			"“成功了！！零号构造体的四律临界核心已经被你的融合法阵同步稳定——现在一举击溃它！”",
			4.6
		)
	elif phase_index == 1:
		EventBus.combat_bark_triggered.emit(
			"雷恩",
			"rhein",
			"“漂亮！重渊引力把它的曜弧超频彻底接地压住了！趁现在硬直疯狂输出！”",
			4.0
		)
	else:
		EventBus.combat_bark_triggered.emit(
			"卡西乌斯",
			"cassius",
			"“它的核契过载盾在蚀变法阵下崩解了——看来高塔守卫与圣堂铠甲果然同源！”",
			4.2
		)
	if _is_focused_target:
		_emit_vitals()


func _compute_mitigated_damage(raw_damage: float, armor_pierce: float) -> float:
	if not armor_intact:
		return raw_damage * (1.40 if phase_index == 3 else 1.28)
	var base_red := 0.50 * armor_multiplier
	var eff_red := base_red * (1.0 - clampf(armor_pierce, 0.0, 1.0))
	return raw_damage * (1.0 - eff_red)


func _apply_damage(amount: float) -> void:
	hp = maxf(0.0, hp - amount)
	_hit_flash = 0.85

	if phase_index == 1 and hp > 0.0 and hp <= max_hp * 0.66:
		phase_index = 2
		armor_intact = true
		_sync_phase_name()
		AudioManager.play_sfx("spell_strong_burst", -3.0, 0.95)
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 1.0, 0), Color(1.0, 0.34, 0.18), 1.6)
		EventBus.combat_bark_triggered.emit(
			"薇拉",
			"vera",
			"“注意！零号构造体切换至『二阶·核契过载态』了——用 G+W 熵寂深渊或 S+W 禁忌炼成破除它的炽红护盾！”",
			4.8
		)
	elif phase_index == 2 and hp > 0.0 and hp <= max_hp * 0.33:
		phase_index = 3
		armor_intact = true
		_sync_phase_name()
		AudioManager.play_sfx("spell_unification", -2.5, 1.0)
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 1.2, 0), Color(0.84, 0.54, 1.0), 1.9)
		EventBus.combat_bark_triggered.emit(
			"兰斯",
			"lance",
			"“四颗元素核同时暴走了！管它什么古代仲裁者——用双力融合阵或大统一奇点正面压回正轨！”",
			4.8
		)

	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_state = State.DEFEATED
		if telegraph_ring != null:
			telegraph_ring.visible = false
		if lock_marker != null:
			lock_marker.visible = false
		var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
		if col_shape != null:
			col_shape.disabled = true


func on_parried() -> void:
	if not is_alive():
		return
	_state = State.STAGGERED
	_state_timer = 1.6
	_hit_flash = 0.9


func apply_external_pull(offset: Vector3) -> void:
	if is_alive():
		_external_pull += offset


func apply_slow_modifier(factor: float, duration: float) -> void:
	_slow_factor = minf(_slow_factor, clampf(factor, 0.35, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func _emit_vitals() -> void:
	EventBus.boss_vitals_changed.emit(boss_name, hp, max_hp, armor_intact, armor_multiplier)
