extends CharacterBody3D
## 主角兰斯 3D 魔武控制器（正式 Blender GLB 模型 + 三渲二 + 关节动作与斩击特效）：
## - 第三人称自由视角 + 锁定
## - 即时武技（轻斩+E / 重劈+G / 蚀刺+W / 完美弹反+S / 完美闪避+W）
## - 长按 Q 原地专注引导（1/2/3/4 切换四力）
## - 满阈值（100）按 R 展开配比炼金魔法阵

const MAGIC_CIRCLE_SCENE: PackedScene = preload("res://scenes/combat/alchemy/magic_circle_3d.tscn")
const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const LANCE_GLB_PATH := "res://assets/models/lance.glb"

const GRAVITY_ACCEL := 26.0
const FALL_GRAVITY_MULT := 1.28
const JUMP_VELOCITY := 10.6
const COYOTE_TIME := 0.12
const JUMP_BUFFER_TIME := 0.16
const JUMP_STAMINA_COST := 10.0
const BASE_MOVE_SPEED := 6.6
const CHANNEL_MOVE_SPEED := 2.2
const DODGE_SPEED := 14.5
const AIR_DODGE_SPEED := 12.5
const DODGE_DURATION := 0.34
const PARRY_WINDOW := 0.28
const FORCE_THRESHOLD := 100.0
const CHANNEL_RATE_PER_SEC := 38.0

@onready var visual_root: Node3D = $VisualRoot
@onready var slash_arc: MeshInstance3D = $VisualRoot/SlashArc
@onready var foot_ring: MeshInstance3D = $FootForceRing
@onready var channel_particles: GPUParticles3D = $ChannelParticles
@onready var channel_light: OmniLight3D = $ChannelLight
@onready var camera_rig: Node3D = $CameraRig

var max_hp: float = 120.0
var hp: float = 120.0
var max_stamina: float = 100.0
var stamina: float = 100.0

var forces: Dictionary = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
var selected_element: String = "G"
var circles_cast_count: int = 0
var used_grand_unification: bool = false

var boss_target: Node3D = null
var enemy_targets: Array[Node3D] = []
var is_locked_on: bool = false
var combat_active: bool = true
var encounter_id: String = "ch0_boss_warden"

# 动作状态计时器
var _attack_timer: float = 0.0
var _attack_duration: float = 0.34
var _attack_hit_applied: bool = false
var _current_attack_type: String = ""
var _light_combo_step: int = 0 # 1=右横斩, 2=反手左挑, 3=回旋终结斩
var _combo_window_timer: float = 0.0
var _attack_lunge_vel: Vector3 = Vector3.ZERO
var _buffered_action: String = ""
var _buffer_timer: float = 0.0
var _hurt_invuln_timer: float = 0.0
var _knockback_vel: Vector3 = Vector3.ZERO
var _dodge_timer: float = 0.0
var _dodge_dir: Vector3 = Vector3.ZERO
var _post_dodge_window: float = 0.0
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _air_hang_timer: float = 0.0
var _air_slash_count: int = 0
var _air_dodge_used: bool = false
var _is_plunging: bool = false
var _plunge_fall_time: float = 0.0
var _was_on_floor: bool = true
var _parry_timer: float = 0.0
var _is_guarding: bool = false
var _is_channeling: bool = false
var _hit_flash: float = 0.0
var _slash_vfx_timer: float = 0.0
var _ult_cast_timer: float = 0.0
var _ult_cast_duration: float = 0.36
var _weapon_buff_timer: float = 0.0
var _weapon_damage_mult: float = 1.0
var _speed_boost_timer: float = 0.0
var _speed_boost_mult: float = 1.0
var _stamina_regen_delay: float = 0.0
var _run_cycle: float = 0.0

# 首次机制教学台词标记
var _barked_first_force := false
var _barked_first_channel := false
var _barked_first_fusion := false

# GLB 模型骨骼动作系统、真剑尖流光带与兼容关节引用
var _model_root: Node3D = null
var _motion: HumanoidMotionController = null
var _sword_trail: SwordRibbonTrail = null
var _torso_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _weapon_pivot: Node3D = null
var _cape_pivot: Node3D = null
var _left_leg_pivot: Node3D = null
var _right_leg_pivot: Node3D = null
var _toon_mats: Array[ShaderMaterial] = []
var _parry_anim_timer: float = 0.0
var _hit_react_timer: float = 0.0
var _plunge_land_timer: float = 0.0
var _active_trail_color: Color = Color(0.28, 0.86, 1.0, 1.0)

var _foot_ring_mat: ShaderMaterial = null
var _slash_shader_mat: ShaderMaterial = null
var _was_vessel_ready: bool = false


func _ready() -> void:
	_mount_lance_model()
	if foot_ring != null and foot_ring.material_override is ShaderMaterial:
		_foot_ring_mat = (foot_ring.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		var vor_tex := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
		var cld_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
		if vor_tex != null:
			_foot_ring_mat.set_shader_parameter("voronoi_tex", vor_tex)
		if cld_tex != null:
			_foot_ring_mat.set_shader_parameter("cloud_tex", cld_tex)
		foot_ring.material_override = _foot_ring_mat
	if slash_arc != null and slash_arc.material_override is ShaderMaterial:
		slash_arc.mesh = VfxMeshFactory.get_curved_slash_mesh()
		_slash_shader_mat = (slash_arc.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		var sb_tex := VfxMeshFactory.get_vfx_texture("vfx_slash_brush")
		var sc_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
		if sb_tex != null:
			_slash_shader_mat.set_shader_parameter("slash_brush_tex", sb_tex)
		if sc_tex != null:
			_slash_shader_mat.set_shader_parameter("cloud_tex", sc_tex)
		_slash_shader_mat.set_shader_parameter("hdr_intensity", 1.95)
		_slash_shader_mat.set_shader_parameter("distortion_strength", 0.026)
		slash_arc.material_override = _slash_shader_mat
		slash_arc.visible = false


func _exit_tree() -> void:
	AudioManager.set_channeling_hum(false)


func _mount_lance_model() -> void:
	_model_root = ModelLoader.instantiate_glb(LANCE_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(0.42, 0.78, 1.0, 1.0), 0.58)
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_weapon_pivot = _model_root.find_child("WeaponPivot", true, false) as Node3D
	_cape_pivot = _model_root.find_child("CapePivot", true, false) as Node3D
	_left_leg_pivot = _model_root.find_child("LeftLegPivot", true, false) as Node3D
	_right_leg_pivot = _model_root.find_child("RightLegPivot", true, false) as Node3D

	_motion = HumanoidMotionController.new()
	_motion.name = "HumanoidMotionController"
	add_child(_motion)
	_motion.setup(_model_root)

	_sword_trail = SwordRibbonTrail.new()
	_sword_trail.name = "SwordRibbonTrail"
	add_child(_sword_trail)
	_sword_trail.bind_blade_sockets(_model_root)


func initialize_combat(targets_arg: Variant, start_force: Dictionary, enc_id: String = "ch0_boss_warden") -> void:
	encounter_id = enc_id
	enemy_targets.clear()
	if targets_arg is Array:
		for t in targets_arg:
			if t is Node3D and is_instance_valid(t):
				enemy_targets.append(t as Node3D)
	elif targets_arg is Node3D and is_instance_valid(targets_arg):
		enemy_targets.append(targets_arg as Node3D)

	hp = max_hp
	stamina = max_stamina
	circles_cast_count = 0
	used_grand_unification = false
	_barked_first_force = (enc_id != "ch0_boss_warden")
	_barked_first_channel = (enc_id != "ch0_boss_warden")
	_barked_first_fusion = (enc_id != "ch0_boss_warden")
	forces = {
		"G": float(start_force.get("G", 0.0)),
		"E": float(start_force.get("E", 0.0)),
		"S": float(start_force.get("S", 0.0)),
		"W": float(start_force.get("W", 0.0)),
	}
	is_locked_on = true
	_set_focus_target(enemy_targets[0] if enemy_targets.size() > 0 else null, true)
	_emit_vitals()
	_emit_force_state()


func _get_alive_enemies() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for e in enemy_targets:
		if e == null or not is_instance_valid(e):
			continue
		if e.has_method("is_alive"):
			if bool(e.call("is_alive")):
				alive.append(e)
		elif float(e.get("hp")) > 0.0:
			alive.append(e)
	return alive


func _set_focus_target(new_target: Node3D, locked: bool) -> void:
	boss_target = new_target
	is_locked_on = locked and (new_target != null and is_instance_valid(new_target))
	for e in enemy_targets:
		if e != null and is_instance_valid(e) and e.has_method("set_lock_highlighted"):
			e.call("set_lock_highlighted", is_locked_on and e == boss_target)
	camera_rig.call("set_lock_target", boss_target, is_locked_on)
	var tname := String(boss_target.get("boss_name")) if (boss_target != null and is_instance_valid(boss_target)) else ""
	EventBus.lock_on_changed.emit(is_locked_on, tname if is_locked_on else "")


func _cycle_lock_target() -> void:
	var alive := _get_alive_enemies()
	if alive.is_empty():
		_set_focus_target(null, false)
		return
	var cur_idx := alive.find(boss_target)
	var next_idx := (cur_idx + 1) % alive.size()
	AudioManager.play_sfx("ui_click", -10.0, 1.25)
	_set_focus_target(alive[next_idx], true)


func _ensure_valid_target() -> void:
	var alive := _get_alive_enemies()
	if alive.is_empty():
		if boss_target != null:
			_set_focus_target(null, false)
		return
	if boss_target == null or not is_instance_valid(boss_target) or not alive.has(boss_target):
		# 自动切换锁定到最近的存活敌人
		var best: Node3D = alive[0]
		var best_d := global_position.distance_squared_to(best.global_position)
		for e in alive:
			var d := global_position.distance_squared_to(e.global_position)
			if d < best_d:
				best_d = d
				best = e
		_set_focus_target(best, is_locked_on)


func _unhandled_input(event: InputEvent) -> void:
	if not combat_active:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_rig.call("handle_mouse_motion", event.relative)

	if event.is_action_pressed("lock_on"):
		var alive := _get_alive_enemies()
		if is_locked_on:
			_set_focus_target(boss_target, false)
		elif alive.size() > 0:
			var tgt: Node3D = boss_target if alive.has(boss_target) else alive[0]
			_set_focus_target(tgt, true)
	elif event.is_action_pressed("switch_target"):
		_cycle_lock_target()
	elif event.is_action_pressed("select_g"):
		_select_element("G")
	elif event.is_action_pressed("select_e"):
		_select_element("E")
	elif event.is_action_pressed("select_s"):
		_select_element("S")
	elif event.is_action_pressed("select_w"):
		_select_element("W")
	elif event.is_action_pressed("jump"):
		_jump_buffer_timer = JUMP_BUFFER_TIME
		_try_jump()
	elif event.is_action_pressed("dodge"):
		_try_dodge()
	elif event.is_action_pressed("light_attack"):
		_try_attack("light")
	elif event.is_action_pressed("heavy_attack"):
		_try_attack("heavy")
	elif event.is_action_pressed("decay_thrust"):
		_try_attack("decay")
	elif event.is_action_pressed("parry"):
		_parry_timer = PARRY_WINDOW
		_is_guarding = true
	elif event.is_action_released("parry"):
		_is_guarding = false
	elif event.is_action_pressed("cast_circle"):
		_try_cast_magic_circle()


func _physics_process(delta: float) -> void:
	if not combat_active:
		return

	_ensure_valid_target()
	_update_timers(delta)
	_handle_channeling(delta)
	_handle_movement(delta)
	_update_attack_hitbox()
	_update_visuals(delta)


func _update_timers(delta: float) -> void:
	if _attack_timer > 0.0:
		_attack_timer = maxf(0.0, _attack_timer - delta)
		if _attack_timer <= 0.0:
			_current_attack_type = ""
	if _combo_window_timer > 0.0:
		_combo_window_timer = maxf(0.0, _combo_window_timer - delta)
		if _combo_window_timer <= 0.0:
			_light_combo_step = 0
	if _buffer_timer > 0.0:
		_buffer_timer = maxf(0.0, _buffer_timer - delta)
		if _buffer_timer <= 0.0:
			_buffered_action = ""
	if _hurt_invuln_timer > 0.0:
		_hurt_invuln_timer = maxf(0.0, _hurt_invuln_timer - delta)
	_attack_lunge_vel = _attack_lunge_vel.lerp(Vector3.ZERO, clampf(delta * 10.5, 0.0, 1.0))
	_knockback_vel = _knockback_vel.lerp(Vector3.ZERO, clampf(delta * 11.0, 0.0, 1.0))
	if _dodge_timer > 0.0:
		_dodge_timer = maxf(0.0, _dodge_timer - delta)
	if _post_dodge_window > 0.0:
		_post_dodge_window = maxf(0.0, _post_dodge_window - delta)
	if _coyote_timer > 0.0:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
	if _jump_buffer_timer > 0.0:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)
	if _air_hang_timer > 0.0:
		_air_hang_timer = maxf(0.0, _air_hang_timer - delta)
	if _parry_timer > 0.0:
		_parry_timer = maxf(0.0, _parry_timer - delta)
	if _weapon_buff_timer > 0.0:
		_weapon_buff_timer = maxf(0.0, _weapon_buff_timer - delta)
		if _weapon_buff_timer <= 0.0:
			_weapon_damage_mult = 1.0
	if _speed_boost_timer > 0.0:
		_speed_boost_timer = maxf(0.0, _speed_boost_timer - delta)
		if _speed_boost_timer <= 0.0:
			_speed_boost_mult = 1.0
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 4.5)
	if _slash_vfx_timer > 0.0:
		_slash_vfx_timer = maxf(0.0, _slash_vfx_timer - delta)

	# 消费输入缓冲：动作结束瞬间或连招可衔接窗自动派生，手感丝滑
	if _jump_buffer_timer > 0.0 and (is_on_floor() or _coyote_timer > 0.0):
		_try_jump()
	if not _buffered_action.is_empty() and _dodge_timer <= 0.0 and not _is_plunging:
		var can_chain_light := (_buffered_action == "light" and _attack_hit_applied and _attack_timer <= 0.08)
		if _attack_timer <= 0.0 or can_chain_light:
			var act := _buffered_action
			_buffered_action = ""
			_buffer_timer = 0.0
			if act == "dodge":
				_try_dodge()
			else:
				_try_attack(act)

	if _stamina_regen_delay > 0.0:
		_stamina_regen_delay -= delta
	elif not _is_guarding and _dodge_timer <= 0.0:
		var old_st := stamina
		stamina = minf(max_stamina, stamina + 28.0 * delta)
		if absf(stamina - old_st) > 0.1:
			_emit_vitals()


func _handle_channeling(delta: float) -> void:
	var wants_channel := Input.is_action_pressed("channel_force") and is_on_floor() and _dodge_timer <= 0.0 and _attack_timer <= 0.0 and not _is_guarding and not _is_plunging
	_is_channeling = wants_channel
	AudioManager.set_channeling_hum(_is_channeling, selected_element)
	if channel_particles != null:
		channel_particles.emitting = _is_channeling
		if _is_channeling and channel_particles.draw_pass_1 is QuadMesh:
			var sel_c: Color = AlchemyResolver.ELEMENT_META[selected_element]["color"]
			var smat := (channel_particles.draw_pass_1 as QuadMesh).material as ShaderMaterial
			if smat != null:
				smat.set_shader_parameter("tint_color", Color(sel_c.r, sel_c.g, sel_c.b, 0.96))
	if channel_light != null:
		channel_light.visible = _is_channeling
		if _is_channeling:
			channel_light.light_color = AlchemyResolver.ELEMENT_META[selected_element]["color"]
			channel_light.light_energy = 2.3 + sin(Time.get_ticks_msec() * 0.015) * 0.55
	if _is_channeling:
		if not _barked_first_channel:
			_barked_first_channel = true
			EventBus.combat_bark_triggered.emit("卡西乌斯", "cassius", "“没有圣徽，也没有炼金阵盘，你竟然能凭肉身直接引导原质？！快停下，你会走火入魔的！”", 4.5)
		_add_force(selected_element, CHANNEL_RATE_PER_SEC * delta, false)


func _handle_movement(delta: float) -> void:
	var on_floor_now := is_on_floor()
	if on_floor_now:
		_coyote_timer = COYOTE_TIME
		if velocity.y < 0.0:
			velocity.y = 0.0
	else:
		if _is_plunging:
			_plunge_fall_time += delta
			velocity.y = minf(velocity.y - GRAVITY_ACCEL * 1.85 * delta, -20.5)
		elif _air_hang_timer > 0.0 or _dodge_timer > 0.0:
			velocity.y -= GRAVITY_ACCEL * 0.22 * delta
		else:
			var g_mult := FALL_GRAVITY_MULT if velocity.y < 0.0 else 1.0
			velocity.y -= GRAVITY_ACCEL * g_mult * delta

	var input_dir := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	)

	var cam_fwd: Vector3 = camera_rig.call("get_forward_flat")
	var cam_right: Vector3 = camera_rig.call("get_right_flat")
	var move_vec := (cam_fwd * input_dir.y + cam_right * input_dir.x)
	if move_vec.length() > 1.0:
		move_vec = move_vec.normalized()

	if _dodge_timer > 0.0:
		var dspd := DODGE_SPEED if on_floor_now else AIR_DODGE_SPEED
		velocity.x = _dodge_dir.x * dspd
		velocity.z = _dodge_dir.z * dspd
	else:
		var speed := BASE_MOVE_SPEED * _speed_boost_mult
		if _is_plunging:
			speed = BASE_MOVE_SPEED * 0.42
		elif _is_channeling:
			speed = CHANNEL_MOVE_SPEED
		elif _is_guarding:
			speed = BASE_MOVE_SPEED * 0.45
		elif _attack_timer > 0.0:
			speed = BASE_MOVE_SPEED * (0.55 if not on_floor_now else 0.35)

		var accel := 13.0 if on_floor_now else 7.2
		velocity.x = lerpf(velocity.x, move_vec.x * speed + _attack_lunge_vel.x + _knockback_vel.x, clampf(delta * accel, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, move_vec.z * speed + _attack_lunge_vel.z + _knockback_vel.z, clampf(delta * accel, 0.0, 1.0))

	move_and_slide()

	# 落地事件检测：重置空中连斩/瞬步次数，若处于星陨坠击状态则立即引爆重渊冲击波！
	var landed_now := is_on_floor()
	if landed_now and not _was_on_floor:
		_air_slash_count = 0
		_air_dodge_used = false
		_air_hang_timer = 0.0
		if _is_plunging:
			_execute_plunge_impact()
	_was_on_floor = landed_now

	var flat_pos := Vector2(global_position.x, global_position.z)
	if flat_pos.length() > 15.2:
		flat_pos = flat_pos.normalized() * 15.2
		global_position.x = flat_pos.x
		global_position.z = flat_pos.y

	var desired_dir := Vector3.ZERO
	if (is_locked_on or _attack_timer > 0.0) and boss_target != null and is_instance_valid(boss_target):
		desired_dir = boss_target.global_position - global_position
		desired_dir.y = 0.0
	elif move_vec.length_squared() > 0.04:
		desired_dir = move_vec

	if desired_dir.length_squared() > 0.001:
		var target_yaw := atan2(desired_dir.x, desired_dir.z)
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 14.0, 0.0, 1.0))


func _try_jump() -> void:
	if _is_plunging:
		return
	if not (is_on_floor() or _coyote_timer > 0.0):
		return
	if _attack_timer > 0.0 and not _attack_hit_applied:
		return
	if stamina < JUMP_STAMINA_COST:
		return

	stamina = maxf(0.0, stamina - JUMP_STAMINA_COST)
	_stamina_regen_delay = 0.35
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_dodge_timer = 0.0
	_attack_timer = 0.0
	_current_attack_type = ""
	_attack_lunge_vel = Vector3.ZERO
	_is_channeling = false
	_is_guarding = false
	_air_slash_count = 0
	_air_dodge_used = false
	_was_on_floor = false
	velocity.y = JUMP_VELOCITY

	AudioManager.play_sfx("jump_whoosh", -6.5, 1.04, 0.04)
	EventBus.combat_vfx_requested.emit("force_inject", global_position + Vector3(0.0, 0.12, 0.0), Color(0.72, 0.88, 1.0), 0.58)
	_emit_vitals()


func _try_dodge() -> void:
	if _is_plunging:
		return
	if _dodge_timer > 0.0:
		_buffered_action = "dodge"
		_buffer_timer = 0.22
		return
	var airborne := not is_on_floor()
	if airborne and _air_dodge_used:
		return
	# 攻击前摇未出刀前不可硬切，但一旦判定命中后可立刻闪避取消后摇！
	if _attack_timer > 0.0 and not _attack_hit_applied:
		_buffered_action = "dodge"
		_buffer_timer = 0.22
		return
	if stamina < 20.0:
		return
	stamina = maxf(0.0, stamina - 20.0)
	_stamina_regen_delay = 0.55
	_attack_timer = 0.0
	_current_attack_type = ""
	_attack_lunge_vel = Vector3.ZERO
	_is_channeling = false

	var input_dir := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	)
	var cam_fwd: Vector3 = camera_rig.call("get_forward_flat")
	var cam_right: Vector3 = camera_rig.call("get_right_flat")
	var dir := cam_fwd * input_dir.y + cam_right * input_dir.x
	if dir.length_squared() < 0.05:
		dir = visual_root.global_transform.basis.z
	_dodge_dir = dir.normalized()
	_dodge_timer = 0.24 if airborne else DODGE_DURATION
	if _motion != null and _motion.is_rig_ready():
		_motion.play_state("dodge_dash", 0.06, 1.48, true)
	if airborne:
		_air_dodge_used = true
		velocity.y = maxf(velocity.y, 1.2)
	_post_dodge_window = 0.85
	AudioManager.play_sfx("dodge_whoosh", -6.0, 1.18 if airborne else 1.0)
	_emit_vitals()


func _is_airborne() -> bool:
	return (not is_on_floor()) or global_position.y > 0.25 or velocity.y > 0.5


func _try_attack(attack_type: String) -> void:
	if _is_plunging:
		return
	var airborne := _is_airborne()
	var resolved_type := attack_type
	if airborne:
		if attack_type == "light":
			if _air_slash_count >= 2:
				return
			resolved_type = "air_light"
		elif attack_type == "heavy":
			resolved_type = "plunge"
		elif attack_type == "decay":
			resolved_type = "air_decay"

	var can_cancel_into_combo := (
		(resolved_type == "light" and _current_attack_type == "light" and _attack_hit_applied and _attack_timer <= 0.09)
		or (resolved_type == "air_light" and _current_attack_type == "air_light" and _attack_hit_applied and _attack_timer <= 0.10)
		or (resolved_type == "plunge" and _current_attack_type == "air_light" and _attack_hit_applied)
	)
	if (_attack_timer > 0.0 and not can_cancel_into_combo) or _dodge_timer > 0.0:
		_buffered_action = attack_type
		_buffer_timer = 0.22
		return

	var cost := 11.0
	match resolved_type:
		"light": cost = 11.0
		"air_light": cost = 10.0
		"heavy": cost = 22.0
		"plunge": cost = 18.0
		"decay": cost = 16.0
		"air_decay": cost = 15.0
	if stamina < cost:
		return
	stamina = maxf(0.0, stamina - cost)
	_stamina_regen_delay = 0.48
	_is_channeling = false
	_current_attack_type = resolved_type
	_attack_hit_applied = false

	var fwd := visual_root.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		fwd = fwd.normalized()

	match resolved_type:
		"light":
			if _combo_window_timer > 0.0 and _light_combo_step > 0:
				_light_combo_step = (_light_combo_step % 3) + 1
			else:
				_light_combo_step = 1
			_combo_window_timer = 0.90
			match _light_combo_step:
				1:
					_attack_duration = 0.30
					_attack_timer = 0.30
					_attack_lunge_vel = fwd * 3.4
					_active_trail_color = AlchemyResolver.ELEMENT_META["E"]["color"]
					if _motion != null and _motion.is_rig_ready():
						_motion.play_state("attack_light_1", 0.06, 1.65, true)
					_trigger_slash_vfx("E", Vector3(0.0, 0.0, 0.22))
					AudioManager.play_sfx("slash_light", -5.5, 1.00, 0.03)
				2:
					_attack_duration = 0.32
					_attack_timer = 0.32
					_attack_lunge_vel = fwd * 4.2
					_active_trail_color = AlchemyResolver.ELEMENT_META["E"]["color"]
					if _motion != null and _motion.is_rig_ready():
						_motion.play_state("attack_light_2", 0.06, 1.60, true)
					_trigger_slash_vfx("E", Vector3(0.18, 0.0, -0.52))
					AudioManager.play_sfx("slash_light", -5.0, 1.16, 0.03)
				_:
					_attack_duration = 0.42
					_attack_timer = 0.42
					_attack_lunge_vel = fwd * 6.4
					_active_trail_color = Color(0.45, 0.94, 1.0, 1.0)
					if _motion != null and _motion.is_rig_ready():
						_motion.play_state("attack_light_3", 0.06, 1.72, true)
					_trigger_slash_vfx("E", Vector3(0.06, 0.0, 0.05))
					AudioManager.play_sfx("slash_combo_finisher", -3.0, 0.96, 0.02)
		"air_light":
			_air_slash_count += 1
			_light_combo_step = 0
			_combo_window_timer = 0.0
			_attack_duration = 0.28
			_attack_timer = 0.28
			_air_hang_timer = 0.24
			velocity.y = maxf(velocity.y, 4.1)
			_attack_lunge_vel = fwd * 4.8
			_active_trail_color = AlchemyResolver.ELEMENT_META["E"]["color"]
			if _motion != null and _motion.is_rig_ready():
				_motion.play_state("air_slash_1" if _air_slash_count == 1 else "air_slash_2", 0.05, 1.55, true)
			var tilt := Vector3(0.28, 0.0, 0.48) if _air_slash_count == 1 else Vector3(-0.24, 0.0, -0.58)
			_trigger_slash_vfx("E", tilt)
			AudioManager.play_sfx("slash_light", -4.8, 1.18 if _air_slash_count == 1 else 1.30, 0.03)
		"heavy":
			_light_combo_step = 0
			_combo_window_timer = 0.0
			_attack_duration = 0.56
			_attack_timer = 0.56
			_attack_lunge_vel = fwd * 4.6
			_active_trail_color = AlchemyResolver.ELEMENT_META["G"]["color"]
			if _motion != null and _motion.is_rig_ready():
				_motion.play_state("attack_heavy", 0.08, 1.48, true)
			_trigger_slash_vfx("G", Vector3(0.0, 0.0, 1.48))
			AudioManager.play_sfx("slash_heavy", -3.5)
		"plunge":
			# 星陨坠击：空中下劈高速俯冲，落地触发 4.8m 范围重渊震爆与 +32 G！
			_light_combo_step = 0
			_combo_window_timer = 0.0
			_is_plunging = true
			_plunge_fall_time = 0.0
			_attack_duration = 0.85
			_attack_timer = 0.85
			_air_hang_timer = 0.0
			_attack_lunge_vel = fwd * 5.2
			velocity.y = -19.5
			_active_trail_color = AlchemyResolver.ELEMENT_META["G"]["color"]
			if _motion != null and _motion.is_rig_ready():
				_motion.play_state("plunge_fall", 0.06, 1.2, true)
			_trigger_slash_vfx("G", Vector3(0.15, 0.0, 1.54))
			AudioManager.play_sfx("slash_heavy", -3.0, 1.22, 0.03)
		"decay":
			_light_combo_step = 0
			_combo_window_timer = 0.0
			var dur := 0.35 if _post_dodge_window > 0.0 else 0.43
			_attack_duration = dur
			_attack_timer = dur
			_attack_lunge_vel = fwd * (6.2 if _post_dodge_window > 0.0 else 4.4)
			_active_trail_color = AlchemyResolver.ELEMENT_META["W"]["color"]
			if _motion != null and _motion.is_rig_ready():
				_motion.play_state("attack_decay", 0.06, 1.65, true)
			_trigger_slash_vfx("W", Vector3(0.28, 0.0, -0.35))
			AudioManager.play_sfx("slash_decay", -4.5)
		"air_decay":
			# 凌空蚀刺：空中高速斜向穿甲突进
			_light_combo_step = 0
			_combo_window_timer = 0.0
			_attack_duration = 0.34
			_attack_timer = 0.34
			_air_hang_timer = 0.14
			_attack_lunge_vel = fwd * 12.2
			velocity.y = -4.2
			_active_trail_color = AlchemyResolver.ELEMENT_META["W"]["color"]
			if _motion != null and _motion.is_rig_ready():
				_motion.play_state("attack_decay", 0.05, 1.75, true)
			_trigger_slash_vfx("W", Vector3(0.36, 0.0, -0.42))
			AudioManager.play_sfx("slash_decay", -3.8, 1.16, 0.03)
	_emit_vitals()


func _execute_plunge_impact() -> void:
	_is_plunging = false
	_attack_hit_applied = true
	_attack_timer = 0.24
	_plunge_land_timer = 0.36
	_attack_lunge_vel = Vector3.ZERO
	_current_attack_type = "plunge"
	if _motion != null and _motion.is_rig_ready():
		_motion.play_state("plunge_land", 0.05, 1.65, true)

	var col: Color = AlchemyResolver.ELEMENT_META["G"]["color"]
	var impact_pos := global_position + Vector3(0.0, 0.12, 0.0)
	EventBus.combat_vfx_requested.emit("heavy_slam", impact_pos, col, 1.32)
	AudioManager.play_sfx("plunge_slam", -2.0, 1.0, 0.03)
	EventBus.camera_shake_requested.emit(0.46)

	var dmg := (36.0 + minf(_plunge_fall_time * 18.0, 10.0)) * _weapon_damage_mult
	var hits := 0
	for tgt in _get_alive_enemies():
		var flat_d := Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if flat_d > 4.8:
			continue
		if tgt.has_method("receive_martial_hit"):
			tgt.call("receive_martial_hit", dmg, 0.25, "G")
		var hit_pos := tgt.global_position + Vector3(0.0, 1.25, 0.0)
		EventBus.combat_vfx_requested.emit("hit_sparks", hit_pos, col, 1.45)
		hits += 1

	if hits > 0:
		var total_gain := 32.0 * (1.0 + float(hits - 1) * 0.40)
		_add_force("G", total_gain, true)
		EventBus.floating_callout_requested.emit(global_position + Vector3(0.0, 2.05, 0.0), "星陨坠击！+%d G" % int(round(total_gain)), Color(0.76, 0.50, 1.0), 1.15)
		EventBus.combat_hitstop_requested.emit(0.058, 0.28)
	else:
		# 即使空砸也顺势震出少量重渊余波
		_add_force("G", 8.0, true)


func _trigger_slash_vfx(elem: String, rot: Vector3) -> void:
	var col: Color = AlchemyResolver.ELEMENT_META[elem]["color"]
	if slash_arc != null and _slash_shader_mat != null:
		_slash_shader_mat.set_shader_parameter("slash_color", col)
		_slash_shader_mat.set_shader_parameter("progress", 0.0)
		_slash_shader_mat.set_shader_parameter("alpha_scale", 1.0)
		slash_arc.rotation = rot
		slash_arc.visible = true
		_slash_vfx_timer = 0.26

	# 在三段终结斩、重劈与闪避派生蚀刺时，额外在世界空间释放脱手多层剑气斩波！
	var vfx_mgr := get_parent().get_node_or_null("CombatVFXManager")
	if vfx_mgr != null and vfx_mgr.has_method("spawn_world_slash"):
		var world_slash_pos := global_position + visual_root.global_transform.basis.z * 1.15 + Vector3(0.0, 1.15, 0.0)
		if _current_attack_type == "light" and _light_combo_step == 3:
			vfx_mgr.call("spawn_world_slash", world_slash_pos, visual_root.rotation.y, Vector3(0.18, 0.0, 0.25), col, 1.38, 0.34)
			vfx_mgr.call("spawn_world_slash", world_slash_pos + Vector3(0, 0.12, 0), visual_root.rotation.y, Vector3(-0.22, 0.0, -0.35), col.lightened(0.35), 1.25, 0.32)
		elif _current_attack_type == "heavy" or _current_attack_type == "plunge":
			vfx_mgr.call("spawn_world_slash", world_slash_pos, visual_root.rotation.y, Vector3(0.0, 0.0, 1.50), col, 1.42, 0.36)
		elif _current_attack_type == "air_light":
			vfx_mgr.call("spawn_world_slash", world_slash_pos, visual_root.rotation.y, rot, col, 1.24, 0.28)
		elif (_current_attack_type == "decay" and _post_dodge_window > 0.0) or _current_attack_type == "air_decay":
			vfx_mgr.call("spawn_world_slash", world_slash_pos, visual_root.rotation.y, Vector3(0.30, 0.0, -0.40), col, 1.28, 0.30)


func _update_attack_hitbox() -> void:
	if _attack_timer <= 0.0 or _attack_hit_applied or _current_attack_type == "plunge":
		return
	var hit_moment := 0.15
	if _current_attack_type == "light":
		hit_moment = 0.21 if _light_combo_step == 3 else 0.15
	elif _current_attack_type == "air_light":
		hit_moment = 0.16
	elif _current_attack_type == "heavy":
		hit_moment = 0.27
	else:
		hit_moment = 0.18
	if _attack_timer > hit_moment:
		return
	_attack_hit_applied = true

	var is_combo_finisher := (_current_attack_type == "light" and _light_combo_step == 3)
	var is_aerial_hit := (_current_attack_type == "air_light" or _current_attack_type == "air_decay")
	var max_range := 3.75 if (_current_attack_type == "heavy" or is_combo_finisher or is_aerial_hit) else 3.2
	var dmg := 16.0
	var elem := "E"
	var force_gain := 15.0
	var pierce := 0.0
	match _current_attack_type:
		"light":
			if _light_combo_step == 1:
				dmg = 14.0 * _weapon_damage_mult
				force_gain = 14.0
			elif _light_combo_step == 2:
				dmg = 17.0 * _weapon_damage_mult
				force_gain = 17.0
			else:
				dmg = 26.0 * _weapon_damage_mult
				force_gain = 24.0
				pierce = 0.20
			elem = "E"
		"air_light":
			dmg = 19.0 * _weapon_damage_mult
			elem = "E"
			force_gain = 18.0
			pierce = 0.15
		"heavy":
			dmg = 28.0 * _weapon_damage_mult
			elem = "G"
			force_gain = 24.0
		"decay":
			var dodge_bonus := _post_dodge_window > 0.0
			dmg = (24.0 if dodge_bonus else 18.0) * _weapon_damage_mult
			elem = "W"
			force_gain = 28.0 if dodge_bonus else 20.0
			pierce = 0.45
		"air_decay":
			dmg = 25.0 * _weapon_damage_mult
			elem = "W"
			force_gain = 28.0
			pierce = 0.55

	var hit_col: Color = AlchemyResolver.ELEMENT_META[elem]["color"]
	var facing := visual_root.global_transform.basis.z
	facing.y = 0.0
	if facing.length_squared() > 0.001:
		facing = facing.normalized()
	var hits := 0
	var hit_armor := false
	for tgt in _get_alive_enemies():
		var to_e := tgt.global_position - global_position
		to_e.y = 0.0
		var dist := to_e.length()
		if dist > max_range:
			continue
		# 贴身 1.8m 内全向命中；更远处要求在前方 165° 扇形横扫区内
		if dist > 1.8 and to_e.normalized().dot(facing) < -0.15:
			continue
		if tgt.has_method("receive_martial_hit"):
			tgt.call("receive_martial_hit", dmg, pierce, elem)
		var hit_pos := tgt.global_position + Vector3(0.0, 1.25, 0.0)
		var spark_scale := 1.55 if is_combo_finisher else (1.35 if _current_attack_type == "heavy" else 1.0)
		EventBus.combat_vfx_requested.emit("hit_sparks", hit_pos, hit_col, spark_scale)
		if is_combo_finisher and hits == 0:
			EventBus.floating_callout_requested.emit(hit_pos + Vector3(0.0, 0.55, 0.0), "★ 三段终结斩！", Color(0.36, 0.92, 1.0), 1.05)
		if bool(tgt.get("armor_intact")):
			hit_armor = true
		hits += 1

	if hits == 0:
		return

	EventBus.camera_shake_requested.emit(0.34 if is_combo_finisher else (0.28 if _current_attack_type == "heavy" else 0.15))
	AudioManager.play_sfx("hit_armor" if hit_armor else "hit_flesh", -3.0, 1.08 if is_combo_finisher else 1.0)
	# 多敌横扫命中时，每多命中一个敌人额外叠加 40% 基本力！
	var total_gain := force_gain * (1.0 + float(hits - 1) * 0.40)
	_add_force(elem, total_gain, true)
	var hitstop_dur := 0.052 if is_combo_finisher else (0.042 if _current_attack_type == "heavy" else 0.026)
	EventBus.combat_hitstop_requested.emit(hitstop_dur, 0.34 if is_combo_finisher else 0.42)


func _try_cast_magic_circle() -> void:
	var recipe := AlchemyResolver.resolve(forces, FORCE_THRESHOLD)
	if not bool(recipe.get("ready", false)):
		return

	forces = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
	circles_cast_count += 1
	var recipe_id := String(recipe.get("id", ""))
	if recipe_id == "grand_unification":
		used_grand_unification = true
	GameBlackboard.record_discovered_formation(recipe_id)

	var spawn_pos := global_position + visual_root.global_transform.basis.z * 3.2
	if is_locked_on and boss_target != null and is_instance_valid(boss_target):
		spawn_pos = boss_target.global_position
	spawn_pos.y = 0.0

	var circle := MAGIC_CIRCLE_SCENE.instantiate()
	get_parent().add_child(circle)
	circle.global_position = spawn_pos
	circle.call("setup", recipe, enemy_targets, self)

	# 触发 0.36s 英雄级无敌施法起手姿态（高举符文长剑引律 -> 爆发顿帧挥斩）+ 面向施法点
	_ult_cast_timer = _ult_cast_duration
	_hurt_invuln_timer = maxf(_hurt_invuln_timer, 0.55)
	_hit_flash = 0.65
	_active_trail_color = recipe.get("primary_color", Color(0.56, 0.24, 0.96))
	if _motion != null and _motion.is_rig_ready():
		_motion.play_state("ult_cast", 0.07, 1.45, true)
	var to_spell := spawn_pos - global_position
	to_spell.y = 0.0
	if to_spell.length_squared() > 0.04 and visual_root != null:
		visual_root.rotation.y = atan2(to_spell.x, to_spell.z)
	var pc: Color = recipe.get("primary_color", Color(0.56, 0.24, 0.96))
	EventBus.combat_vfx_requested.emit("force_inject", global_position + Vector3(0.0, 1.45, 0.0), pc, 1.55)

	EventBus.magic_circle_deployed.emit(recipe, spawn_pos)
	_emit_force_state()

	var cat := String(recipe.get("category", ""))
	if not _barked_first_fusion and (cat == "dual" or cat == "unification"):
		_barked_first_fusion = true
		EventBus.combat_bark_triggered.emit("卡西乌斯", "cassius", "“把两种截然相反的神律揉进同一座阵图？！神学院说过双律同调必会炸膛！你到底是什么怪物？！”", 4.6)


func receive_enemy_attack(raw_damage: float, attacker_node: Node3D, is_ground_attack: bool = false) -> void:
	receive_boss_attack(raw_damage, attacker_node, is_ground_attack)


func receive_boss_attack(raw_damage: float, boss_node: Node3D, is_ground_attack: bool = false) -> void:
	if not combat_active or hp <= 0.0:
		return

	# 凌空跃避：起跳跨越 Boss 地面震波 / 重力井冲击，0 伤 + 顺势滞空蓄能 +20 G（完美衔接星陨坠击！）
	if is_ground_attack and (global_position.y >= 0.62 or (not is_on_floor() and global_position.y >= 0.40)):
		_add_force("G", 20.0, true)
		stamina = minf(max_stamina, stamina + 12.0)
		velocity.y = maxf(velocity.y, 4.8)
		AudioManager.play_sfx("perfect_dodge", -3.0, 1.16)
		EventBus.combat_vfx_requested.emit("perfect_dodge", global_position + Vector3(0, 0.35, 0), AlchemyResolver.ELEMENT_META["G"]["color"], 1.05)
		EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.0, 0), "凌空跃避！+20 G", Color(0.76, 0.50, 1.0), 1.18)
		EventBus.combat_hitstop_requested.emit(0.036, 0.38)
		_emit_vitals()
		return

	if _dodge_timer > 0.05:
		_add_force("W", 22.0, true)
		AudioManager.play_sfx("perfect_dodge", -3.5)
		EventBus.combat_vfx_requested.emit("perfect_dodge", global_position + Vector3(0, 1.0, 0), AlchemyResolver.ELEMENT_META["W"]["color"], 1.1)
		EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.05, 0), "◆ 完美闪避！+22 W", Color(0.36, 0.98, 0.62), 1.12)
		EventBus.combat_hitstop_requested.emit(0.042, 0.34)
		return

	if _parry_timer > 0.0:
		_add_force("S", 28.0, true)
		stamina = minf(max_stamina, stamina + 20.0)
		_parry_anim_timer = 0.32
		if _motion != null and _motion.is_rig_ready():
			_motion.play_state("parry_deflect", 0.04, 1.50, true)
		AudioManager.play_sfx("perfect_parry", -1.5, 1.0, 0.03)
		var clash_pos := global_position.lerp(boss_node.global_position, 0.5) + Vector3(0, 1.25, 0) if boss_node != null else global_position + Vector3(0, 1.25, 0)
		EventBus.combat_vfx_requested.emit("parry_clash", clash_pos, Color(1.0, 0.88, 0.45), 1.2)
		EventBus.floating_callout_requested.emit(clash_pos + Vector3(0, 0.85, 0), "★ 完美弹反！+28 S", Color(1.0, 0.90, 0.42), 1.32)
		EventBus.camera_shake_requested.emit(0.45)
		if boss_node != null and boss_node.has_method("on_parried"):
			boss_node.call("on_parried")
		EventBus.combat_hitstop_requested.emit(0.072, 0.24)
		_emit_vitals()
		return

	# 受击短暂无敌帧保护，防止多敌/多段延迟区同帧瞬间叠伤
	if _hurt_invuln_timer > 0.0:
		return

	var final_dmg := raw_damage
	if _is_guarding and stamina >= 15.0:
		final_dmg *= 0.32
		stamina = maxf(0.0, stamina - 18.0)
		_hurt_invuln_timer = 0.24
		AudioManager.play_sfx("guard_block", -3.5)
		EventBus.combat_vfx_requested.emit("hit_sparks", global_position + Vector3(0, 1.2, 0), Color(1.0, 0.5, 0.25), 0.9)
		EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.0, 0), "格挡 -68% (+10 S)", Color(1.0, 0.72, 0.38), 0.96)
		EventBus.camera_shake_requested.emit(0.22)
		_add_force("S", 10.0, true)
	else:
		_hurt_invuln_timer = 0.42
		if _is_channeling:
			final_dmg *= 1.30
			_is_channeling = false
		if boss_node != null and is_instance_valid(boss_node):
			var away := global_position - boss_node.global_position
			away.y = 0.0
			if away.length_squared() > 0.001:
				_knockback_vel = away.normalized() * 6.5
		AudioManager.play_sfx("player_hurt", -2.5)
		_hit_react_timer = 0.28
		if _motion != null and _motion.is_rig_ready():
			_motion.play_state("hit_react", 0.05, 1.35, true)
		EventBus.combat_vfx_requested.emit("hit_sparks", global_position + Vector3(0, 1.15, 0), Color(1.0, 0.25, 0.2), 1.1)
		EventBus.camera_shake_requested.emit(0.38)

	hp = maxf(0.0, hp - final_dmg)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 1.85, 0), final_dmg, "player_hurt", false, true)
	_hit_flash = 1.0
	_emit_vitals()


func apply_weapon_buff(duration: float, mult: float) -> void:
	_weapon_buff_timer = maxf(_weapon_buff_timer, duration)
	_weapon_damage_mult = maxf(_weapon_damage_mult, mult)


func apply_speed_boost(duration: float, mult: float) -> void:
	_speed_boost_timer = maxf(_speed_boost_timer, duration)
	_speed_boost_mult = maxf(_speed_boost_mult, mult)


func receive_companion_resonance(
	elem: String,
	force_gain: float,
	heal_hp: float = 0.0,
	restore_stamina: float = 0.0,
	weapon_buff_dur: float = 0.0,
	speed_buff_dur: float = 0.0
) -> void:
	if not combat_active or hp <= 0.0:
		return
	if elem in ["G", "E", "S", "W"] and force_gain > 0.0:
		_add_force(elem, force_gain, false)
	if heal_hp > 0.0:
		hp = minf(max_hp, hp + heal_hp)
	if restore_stamina > 0.0:
		stamina = minf(max_stamina, stamina + restore_stamina)
	if weapon_buff_dur > 0.0:
		apply_weapon_buff(weapon_buff_dur, 1.35)
	if speed_buff_dur > 0.0:
		apply_speed_boost(speed_buff_dur, 1.28)
	var col: Color = AlchemyResolver.ELEMENT_META.get(elem, {}).get("color", Color(0.75, 0.92, 1.0))
	EventBus.combat_vfx_requested.emit("perfect_dodge", global_position + Vector3(0.0, 1.1, 0.0), col, 1.4)
	EventBus.combat_vfx_requested.emit("force_inject", global_position + Vector3(0.0, 1.3, 0.0), col, 1.3)
	var elem_cn := String(AlchemyResolver.ELEMENT_META.get(elem, {}).get("name", elem))
	EventBus.floating_callout_requested.emit(global_position + Vector3(0.0, 2.25, 0.0), "◆ 同伴共鸣 +%d %s(%s)" % [int(force_gain), elem_cn, elem], col, 1.18)
	_emit_vitals()


func _select_element(elem: String) -> void:
	if elem in ["G", "E", "S", "W"]:
		selected_element = elem
		_emit_force_state()


func _add_force(elem: String, amount: float, from_martial: bool) -> void:
	var current_total := float(forces["G"]) + float(forces["E"]) + float(forces["S"]) + float(forces["W"])
	var allowed := maxf(0.0, 130.0 - current_total)
	if allowed <= 0.0:
		forces[elem] = float(forces[elem]) + amount * 0.35
		var new_total := float(forces["G"]) + float(forces["E"]) + float(forces["S"]) + float(forces["W"])
		var scale_back := 130.0 / maxf(new_total, 1.0)
		for k in ["G", "E", "S", "W"]:
			forces[k] = float(forces[k]) * scale_back
	else:
		forces[elem] = float(forces[elem]) + minf(amount, allowed)

	if from_martial and not _barked_first_force:
		_barked_first_force = true
		EventBus.combat_bark_triggered.emit("兰斯", "lance", "“啧，挥剑时掌心那块石头在跟着发烫……每一刀都在把周围的律令吸进剑里？！”", 4.2)

	_emit_force_state()


func _update_visuals(delta: float) -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var airborne := not is_on_floor()

	if _ult_cast_timer > 0.0:
		_ult_cast_timer = maxf(0.0, _ult_cast_timer - delta)
	if _parry_anim_timer > 0.0:
		_parry_anim_timer = maxf(0.0, _parry_anim_timer - delta)
	if _hit_react_timer > 0.0:
		_hit_react_timer = maxf(0.0, _hit_react_timer - delta)
	if _plunge_land_timer > 0.0:
		_plunge_land_timer = maxf(0.0, _plunge_land_timer - delta)

	# 2026 现代骨骼动作状态机 + 4 骨弹簧披风物理 + 真剑尖流光带（彻底告别刚体木偶！）
	if _motion != null and _motion.is_rig_ready():
		var in_one_shot := (
			_ult_cast_timer > 0.0
			or _attack_timer > 0.0
			or _dodge_timer > 0.0
			or _parry_anim_timer > 0.0
			or _hit_react_timer > 0.0
			or _plunge_land_timer > 0.0
		)
		if _is_plunging:
			_motion.play_state("plunge_fall", 0.08, 1.15, false)
		elif not in_one_shot:
			if airborne:
				_motion.play_state("jump_rise" if velocity.y > 0.5 else "jump_fall", 0.12, 1.0, false)
			elif _is_guarding:
				_motion.play_state("guard", 0.10, 1.0, false)
			elif _is_channeling:
				_motion.play_state("channel", 0.12, 1.0, false)
			elif horiz_speed > 0.45:
				var run_spd := clampf(horiz_speed / BASE_MOVE_SPEED, 0.72, 1.45)
				_motion.play_state("run", 0.12, run_spd, false)
			else:
				_motion.play_state("idle", 0.16, 1.0, false)

		var wind_boost := (1.35 if _ult_cast_timer > 0.0 else 0.0) + (0.45 if _is_channeling else 0.0) + (0.65 if _attack_timer > 0.0 else 0.0)
		_motion.step_motion(delta, visual_root, velocity, airborne, wind_boost)

		if _sword_trail != null:
			var swinging := (_attack_timer > 0.04) or (_ult_cast_timer > 0.02 and _ult_cast_timer < 0.14) or (_parry_anim_timer > 0.12)
			_sword_trail.set_trail_active(swinging, _active_trail_color)

	# 新月刀光扫光推进
	if slash_arc != null and _slash_shader_mat != null:
		if _slash_vfx_timer > 0.0:
			var prog := 1.0 - (_slash_vfx_timer / 0.24)
			_slash_shader_mat.set_shader_parameter("progress", prog)
			slash_arc.scale = Vector3.ONE * (1.0 + prog * 0.28)
		else:
			slash_arc.visible = false

	# 统一受击闪光 / 刃域附魔边缘光
	for sm in _toon_mats:
		sm.set_shader_parameter("flash_amount", _hit_flash)
		if _weapon_buff_timer > 0.0:
			sm.set_shader_parameter("rim_color", Color(0.28, 0.90, 1.0, 1.0))
			sm.set_shader_parameter("rim_strength", 1.15)
		else:
			sm.set_shader_parameter("rim_color", Color(0.42, 0.78, 1.0, 1.0))
			sm.set_shader_parameter("rim_strength", 0.58)

	# 脚下动态四力炼金环反馈
	if _foot_ring_mat != null:
		var preview := AlchemyResolver.resolve(forces, FORCE_THRESHOLD)
		var total := float(preview.get("total", 0.0))
		var fill := clampf(total / FORCE_THRESHOLD, 0.0, 1.0)
		var ready := bool(preview.get("ready", false))
		_foot_ring_mat.set_shader_parameter("fill_progress", maxf(fill, 0.08 if _is_channeling else 0.0))
		if _is_channeling:
			var sel_col: Color = AlchemyResolver.ELEMENT_META[selected_element]["color"]
			_foot_ring_mat.set_shader_parameter("primary_color", sel_col)
			_foot_ring_mat.set_shader_parameter("secondary_color", sel_col.lightened(0.3))
			_foot_ring_mat.set_shader_parameter("intensity", 1.35)
		else:
			_foot_ring_mat.set_shader_parameter("primary_color", preview.get("primary_color", Color(0.4, 0.5, 0.7)))
			_foot_ring_mat.set_shader_parameter("secondary_color", preview.get("secondary_color", Color(0.3, 0.4, 0.6)))
			_foot_ring_mat.set_shader_parameter("intensity", 1.55 if ready else 0.95)
		foot_ring.visible = total > 1.0 or _is_channeling
		var ring_scale := 2.9 if ready else (2.4 if _is_channeling else 2.0)
		foot_ring.scale = foot_ring.scale.lerp(Vector3(ring_scale, 1.0, ring_scale), clampf(delta * 8.0, 0.0, 1.0))


func _emit_vitals() -> void:
	EventBus.player_vitals_changed.emit(hp, max_hp, stamina, max_stamina)


func _emit_force_state() -> void:
	var preview := AlchemyResolver.resolve(forces, FORCE_THRESHOLD)
	var now_ready := bool(preview.get("ready", false))
	if now_ready and not _was_vessel_ready:
		AudioManager.play_sfx("vessel_ready", -4.0)
	_was_vessel_ready = now_ready
	EventBus.force_vessel_changed.emit(forces.duplicate(), float(preview.get("total", 0.0)), FORCE_THRESHOLD, selected_element, preview)
