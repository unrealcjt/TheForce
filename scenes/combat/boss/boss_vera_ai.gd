extends CharacterBody3D
## 第一幕终战 Boss：王都占星院观测长 · 薇拉（引力 G 掌控者）：
## 与重甲近战卡西乌斯截然不同的远程/中距悬浮法系 Boss：
## - 优雅悬浮游走、引力斥波闪步拉距
## - 招式1：星环坠击（在主角脚下召唤延迟紫光重力井坍缩，闪避可触发完美闪避+W）
## - 招式2：引力潮汐斩（将主角微弱拉近后挥出星辉弧斩，可完美弹反+S并打断！）
## - 招式3：双星陨落（二阶段大范围重力星环冲击）
## - 二阶段机制（HP <= 65%）：展开「重渊星环护幕」（大幅减免常规伤害），
##   被 E+W（裂变弧光）、S+W（禁忌炼成）、E+S（磁约束刃域）或 大统一奇点 命中时瞬间瓦解，进入 4.5s 大硬直并记录破幕真结局！

enum State {
	ORBIT_FLOAT,
	WINDUP_GRAVITY_WELL,
	CAST_GRAVITY_WELL,
	WINDUP_TIDAL_SWEEP,
	TIDAL_SWEEP,
	REPULSE_BLINK,
	RECOVER,
	STAGGERED,
	DEFEATED,
}

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const VERA_GLB_PATH := "res://assets/models/vera.glb"
const GRAVITY_ACCEL := 26.0
const BASE_MOVE_SPEED := 4.4

@onready var visual_root: Node3D = $VisualRoot
@onready var lock_marker: MeshInstance3D = $LockMarker
@onready var shatter_particles: GPUParticles3D = $BarrierShatterParticles

var boss_name: String = "占星院观测长 · 薇拉"
var max_hp: float = 460.0
var hp: float = 460.0
var armor_intact: bool = false # 重渊星环护幕状态（复用统一 HUD 字段名以便无缝显示）
var armor_multiplier: float = 1.0
var broken_by_weakness_circle: bool = false
var combat_active: bool = true

var player_ref: Node3D = null
var _state: State = State.ORBIT_FLOAT
var _state_timer: float = 0.0
var _attack_cooldown: float = 1.4
var _phase2_triggered: bool = false
var _hit_applied: bool = false
var _attack_counter: int = 0
var _orbit_dir: float = 1.0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _hit_flash: float = 0.0
var _external_pull: Vector3 = Vector3.ZERO
var _float_time: float = 0.0
var _is_focused_target: bool = true
var _barked_barrier_hint: bool = false

# 延迟星环坠击区列表与共享平面网格
var _pending_wells: Array[Dictionary] = []
var _shared_well_plane: PlaneMesh = null

# GLB 节点引用
var _model_root: Node3D = null
var _torso_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _cape_pivot: Node3D = null
var _halo_pivot: Node3D = null
var _barrier_mesh: Node3D = null
var _motion: HumanoidMotionController = null
var _toon_mats: Array[ShaderMaterial] = []


func _ready() -> void:
	_mount_vera_model()
	if lock_marker != null:
		lock_marker.visible = false


func _mount_vera_model() -> void:
	_model_root = ModelLoader.instantiate_glb(VERA_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(0.68, 0.36, 1.0, 1.0), 0.70, Color(0.11, 0.08, 0.20, 1.0))
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_cape_pivot = _model_root.find_child("CapePivot", true, false) as Node3D
	_halo_pivot = _model_root.find_child("AstrolabeHaloPivot", true, false) as Node3D
	_barrier_mesh = _model_root.find_child("GravityBarrierMesh", true, false) as Node3D
	if _barrier_mesh != null:
		_barrier_mesh.visible = false

	_motion = HumanoidMotionController.new()
	_motion.name = "HumanoidMotionController"
	add_child(_motion)
	_motion.setup(_model_root)


func configure_profile(display_name: String, hp_val: float, _has_armor: bool, _extra: bool = false) -> void:
	boss_name = display_name
	max_hp = hp_val
	hp = hp_val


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
	armor_intact = false
	armor_multiplier = clampf(start_armor_mult, 0.65, 1.0)
	broken_by_weakness_circle = false
	_phase2_triggered = false
	_barked_barrier_hint = false
	_state = State.ORBIT_FLOAT
	_attack_cooldown = 1.4
	_clear_pending_wells()
	if _barrier_mesh != null:
		_barrier_mesh.visible = false
	if _is_focused_target:
		_emit_vitals()


func _exit_tree() -> void:
	_clear_pending_wells()


func _clear_pending_wells() -> void:
	for w in _pending_wells:
		var node: Variant = w.get("node", null)
		if node is Node3D and is_instance_valid(node):
			(node as Node3D).queue_free()
	_pending_wells.clear()


func _physics_process(delta: float) -> void:
	if not combat_active or _state == State.DEFEATED:
		return

	_float_time += delta
	_update_pending_wells(delta)

	if lock_marker != null and lock_marker.visible:
		lock_marker.rotation.y += delta * 2.8
		lock_marker.position.y = 2.65 + sin(_float_time * 5.0) * 0.12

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
		State.ORBIT_FLOAT:
			_attack_cooldown -= delta * _slow_factor
			if to_player.length_squared() > 0.01:
				var fwd := to_player.normalized()
				var side := Vector3(-fwd.z, 0.0, fwd.x) * _orbit_dir
				var radial := Vector3.ZERO
				if dist < 5.2:
					radial = -fwd * 0.65
				elif dist > 9.5:
					radial = fwd * 0.65
				var desired := (side * 0.85 + radial).normalized()
				velocity.x = lerpf(velocity.x, desired.x * spd, clampf(delta * 6.0, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, desired.z * spd, clampf(delta * 6.0, 0.0, 1.0))
				_face_dir(fwd, delta * 8.0)

			if _attack_cooldown <= 0.0:
				_attack_counter += 1
				_hit_applied = false
				if dist < 3.6 and _attack_counter % 2 == 0:
					_state = State.REPULSE_BLINK
					_state_timer = 0.55
					AudioManager.play_sfx("spell_gravity", -4.5, 1.15)
				elif _attack_counter % 3 == 0:
					_state = State.WINDUP_TIDAL_SWEEP
					_state_timer = 0.78
					AudioManager.play_sfx("boss_windup", -4.5, 1.15)
				else:
					_state = State.WINDUP_GRAVITY_WELL
					_state_timer = 0.68
					AudioManager.play_sfx("boss_windup", -5.5, 0.90)

		State.WINDUP_GRAVITY_WELL:
			velocity.x *= 0.85
			velocity.z *= 0.85
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 10.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.CAST_GRAVITY_WELL
				_state_timer = 0.45
				_spawn_orbital_gravity_wells()

		State.CAST_GRAVITY_WELL:
			velocity.x *= 0.88
			velocity.z *= 0.88
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.75 if _phase2_triggered else 0.95

		State.WINDUP_TIDAL_SWEEP:
			velocity.x *= 0.84
			velocity.z *= 0.84
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 12.0)
				# 潮汐引力：轻度将主角牵向薇拉身边
				if dist > 2.6 and dist < 11.0 and player_ref != null:
					player_ref.global_position += (-to_player.normalized()) * (3.2 * delta)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.TIDAL_SWEEP
				_state_timer = 0.34
				AudioManager.play_sfx("slash_heavy", -3.0, 1.25)

		State.TIDAL_SWEEP:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 7.5 * _slow_factor
			velocity.z = fwd.z * 7.5 * _slow_factor
			if not _hit_applied and _state_timer <= 0.22:
				_hit_applied = true
				EventBus.combat_vfx_requested.emit("heavy_slam", global_position + fwd * 1.8 + Vector3(0, 0.5, 0), Color(0.68, 0.34, 1.0), 1.1)
				if dist <= 4.3 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 24.0, self)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 1.05

		State.REPULSE_BLINK:
			if not _hit_applied and _state_timer <= 0.34:
				_hit_applied = true
				EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.6, 0), Color(0.62, 0.30, 1.0), 1.35)
				EventBus.camera_shake_requested.emit(0.32)
				if dist <= 3.9 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 16.0, self, true)
				# 优雅后撤滑步到中距离
				if to_player.length_squared() > 0.01:
					var retreat := (-to_player.normalized()) * 11.5
					velocity.x = retreat.x
					velocity.z = retreat.z
				_orbit_dir *= -1.0
			else:
				velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 5.0, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 5.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.60

		State.RECOVER:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.ORBIT_FLOAT
				_attack_cooldown = 1.05 if _phase2_triggered else 1.45

		State.STAGGERED:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.ORBIT_FLOAT
				_attack_cooldown = 1.1

	if _external_pull.length_squared() > 0.0001:
		global_position += _external_pull * 0.75
		_external_pull = Vector3.ZERO

	move_and_slide()

	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > 14.5:
		flat = flat.normalized() * 14.5
		global_position.x = flat.x
		global_position.z = flat.y

	_update_visuals(delta)


func _spawn_orbital_gravity_wells() -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var positions: Array[Vector3] = [Vector3(player_ref.global_position.x, 0.05, player_ref.global_position.z)]
	if _phase2_triggered:
		var offset := Vector3(randf_range(-3.8, 3.8), 0.0, randf_range(-3.8, 3.8))
		var p2 := player_ref.global_position + offset
		positions.append(Vector3(clampf(p2.x, -12.0, 12.0), 0.05, clampf(p2.z, -12.0, 12.0)))

	if _shared_well_plane == null:
		_shared_well_plane = PlaneMesh.new()
		_shared_well_plane.size = Vector2(5.5, 5.5)

	for pos in positions:
		var disc := MeshInstance3D.new()
		disc.mesh = _shared_well_plane
		var mat := ShaderMaterial.new()
		mat.shader = TELEGRAPH_SHADER
		mat.set_shader_parameter("danger_color", Color(0.62, 0.24, 0.96, 1.0))
		mat.set_shader_parameter("accent_color", Color(0.90, 0.72, 1.0, 1.0))
		mat.set_shader_parameter("intensity", 1.42)
		mat.set_shader_parameter("spin_speed", -2.0)
		mat.set_shader_parameter("fill_progress", 0.0)
		var vor_t := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
		if vor_t != null:
			mat.set_shader_parameter("voronoi_tex", vor_t)
		disc.material_override = mat
		get_parent().add_child(disc)
		disc.global_position = pos
		_pending_wells.append({"node": disc, "mat": mat, "pos": pos, "timer": 1.05, "radius": 2.75})


func _update_pending_wells(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for w in _pending_wells:
		w["timer"] = float(w["timer"]) - delta
		var disc: Node3D = w["node"] as Node3D
		var mat: ShaderMaterial = w["mat"] as ShaderMaterial
		if is_instance_valid(disc):
			var t := clampf(1.0 - float(w["timer"]) / 1.05, 0.0, 1.0)
			if mat != null:
				mat.set_shader_parameter("fill_progress", t)
		if float(w["timer"]) <= 0.0:
			var pos: Vector3 = w["pos"]
			var rad := float(w["radius"])
			EventBus.combat_vfx_requested.emit("heavy_slam", pos + Vector3(0, 0.25, 0), Color(0.66, 0.28, 1.0), 1.15)
			AudioManager.play_sfx("spell_gravity", -3.5, 0.92)
			EventBus.camera_shake_requested.emit(0.42)
			if player_ref != null and is_instance_valid(player_ref):
				var d := Vector2(player_ref.global_position.x - pos.x, player_ref.global_position.z - pos.z).length()
				if d <= rad and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 22.0, self, true)
			if is_instance_valid(disc):
				disc.queue_free()
		else:
			keep.append(w)
	_pending_wells = keep


func _face_dir(dir: Vector3, weight: float) -> void:
	var target_yaw := atan2(dir.x, dir.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _update_visuals(delta: float) -> void:
	if _model_root != null:
		# 占星师轻微离地悬浮感
		var hover_y := 0.14 + sin(_float_time * 2.8) * 0.09 if _state != State.STAGGERED else -0.18
		visual_root.position.y = lerpf(visual_root.position.y, hover_y, clampf(delta * 8.0, 0.0, 1.0))

	if _halo_pivot != null:
		_halo_pivot.rotation.z += delta * (2.6 if armor_intact else 1.2)
		_halo_pivot.rotation.y = sin(_float_time * 1.4) * 0.35

	if _barrier_mesh != null:
		_barrier_mesh.visible = armor_intact
		if armor_intact:
			_barrier_mesh.rotation.y += delta * 2.2
			_barrier_mesh.rotation.x = sin(_float_time * 2.0) * 0.25

	var is_windup := false
	var anim_state := "idle"
	match _state:
		State.WINDUP_GRAVITY_WELL:
			anim_state = "cast_windup"
			is_windup = true
		State.CAST_GRAVITY_WELL:
			anim_state = "cast_release"
		State.WINDUP_TIDAL_SWEEP:
			anim_state = "cast_windup"
			is_windup = true
		State.TIDAL_SWEEP:
			anim_state = "slash"
		State.STAGGERED:
			anim_state = "staggered"

	if _motion != null and _motion.is_rig_ready():
		_motion.play_state(anim_state, 0.12, 1.25 if anim_state == "slash" else 1.0, false)
		_motion.step_motion(delta, visual_root, velocity, true, 0.65 if is_windup else 0.25)

	var flash := maxf(_hit_flash, 0.45 if is_windup else 0.0)
	var fcol := Color(0.76, 0.44, 1.0, 1.0) if is_windup else Color(0.45, 0.90, 1.0, 1.0)
	for sm in _toon_mats:
		sm.set_shader_parameter("flash_amount", flash)
		sm.set_shader_parameter("flash_color", fcol)


func receive_martial_hit(raw_damage: float, armor_pierce: float, elem: String) -> void:
	if not is_alive():
		return
	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 1.9, 0), dmg, elem, broken_by_weakness_circle, false)
	_apply_damage(dmg)


func receive_magic_circle_hit(recipe: Dictionary, raw_damage: float, armor_pierce: float, _breaks_armor: bool, convert_bonus: float, is_burst: bool) -> void:
	if not is_alive():
		return
	var rid := String(recipe.get("id", ""))
	# 薇拉的重渊星环护幕惧怕：E+W 裂变弧光 / S+W 禁忌炼成 / E+S 磁约束刃域 / 大统一奇点
	var breaks_gravity_barrier := rid in ["dual_E_W", "dual_S_W", "dual_E_S", "grand_unification"]
	var bonus := 0.0
	if armor_intact and is_burst and convert_bonus > 0.0:
		bonus = convert_bonus

	if armor_intact and breaks_gravity_barrier:
		_shatter_gravity_barrier()
	elif armor_intact and is_burst and not _barked_barrier_hint:
		_barked_barrier_hint = true
		EventBus.combat_bark_triggered.emit(
			"薇拉",
			"vera",
			"“单靠引力对抗引力是徒劳的。若想撕开我的星环护幕，试着用『曜弧(E)』或『核契(S)』与『蚀变(W)』打破它的共振频率吧。”",
			4.6
		)

	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce) + bonus
	var elem_tag := "unification" if rid == "grand_unification" else String(recipe.get("dominant", "G"))
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.1, 0), dmg, elem_tag, is_burst or bonus > 0.0, false)
	_apply_damage(dmg)


func _shatter_gravity_barrier() -> void:
	armor_intact = false
	broken_by_weakness_circle = true
	_state = State.STAGGERED
	_state_timer = 4.5
	_hit_flash = 1.0
	if _barrier_mesh != null:
		_barrier_mesh.visible = false
	if shatter_particles != null:
		shatter_particles.restart()
		shatter_particles.emitting = true
	AudioManager.play_sfx("armor_shatter", -1.0, 1.18)
	EventBus.combat_vfx_requested.emit("hit_sparks", global_position + Vector3(0, 1.4, 0), Color(0.38, 0.96, 0.90), 1.8)
	EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.6, 0), "★ 破防！星环护幕失谐！", Color(0.76, 0.54, 1.0), 1.40)
	EventBus.camera_shake_requested.emit(0.82)
	EventBus.boss_armor_shattered.emit(true)
	EventBus.combat_hitstop_requested.emit(0.088, 0.24)
	EventBus.combat_bark_triggered.emit(
		"薇拉",
		"vera",
		"“……星环重力幕竟在一瞬间彻底失谐了？！不仅如此——远方的黑曜石尖塔，正在回应你的共振频率！”",
		5.0
	)
	if _is_focused_target:
		_emit_vitals()


func _compute_mitigated_damage(raw_damage: float, armor_pierce: float) -> float:
	if broken_by_weakness_circle:
		return raw_damage * 1.32
	if not armor_intact:
		return raw_damage
	var base_red := 0.52 * armor_multiplier
	var eff_red := base_red * (1.0 - clampf(armor_pierce, 0.0, 1.0))
	return raw_damage * (1.0 - eff_red)


func _apply_damage(amount: float) -> void:
	hp = maxf(0.0, hp - amount)
	_hit_flash = 0.85
	# HP <= 65% 触发二阶段重渊星环护幕！
	if not _phase2_triggered and hp > 0.0 and hp <= max_hp * 0.65:
		_phase2_triggered = true
		armor_intact = true
		if _barrier_mesh != null:
			_barrier_mesh.visible = true
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 1.0, 0), Color(0.68, 0.30, 1.0), 1.6)
		AudioManager.play_sfx("spell_gravity", -2.0, 0.82)
		EventBus.combat_bark_triggered.emit(
			"薇拉",
			"vera",
			"“不错的剑路。那么——请让我看看你如何拆解占星院的『重渊星环护幕』吧！”",
			4.4
		)
	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_state = State.DEFEATED
		_clear_pending_wells()
		if lock_marker != null:
			lock_marker.visible = false
		var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
		if col_shape != null:
			col_shape.disabled = true


func on_parried() -> void:
	if not is_alive():
		return
	_state = State.STAGGERED
	_state_timer = 1.65
	_hit_flash = 0.9


func apply_external_pull(offset: Vector3) -> void:
	if is_alive():
		_external_pull += offset


func apply_slow_modifier(factor: float, duration: float) -> void:
	_slow_factor = minf(_slow_factor, clampf(factor, 0.35, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func _emit_vitals() -> void:
	EventBus.boss_vitals_changed.emit(boss_name, hp, max_hp, armor_intact, armor_multiplier)
