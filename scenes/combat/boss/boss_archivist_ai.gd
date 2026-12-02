extends CharacterBody3D
## 第三幕终极 Boss：沉默司铎 · 大统一残响（640 HP · 四力全招式 + 三阶段校准 + 同伴协战共鸣）：
## - 融合四大基本力全招式：
##   1. 引力坍缩井 (G)：延迟深紫重力圆盘坍缩（三阶段 3 连阵），可触发完美闪避 +W
##   2. 苍穹连雷 (E)：苍蓝电弧追踪落雷（2~3 段延迟雷柱）
##   3. 弱核衰变斩 (W)：幽绿衰变弧光突进斩，可按右键完美弹反 +S 并打断震晕！
##   4. 核契晶格爆破 (S)：炽红大范围晶格震爆圈 + 长后摇反攻窗口
## - 三阶段演化：
##   - 一阶（100% ~ 68% HP）：【四力审度】展示四力交替攻势
##   - 二阶（68% ~ 35% HP）：【残响护幕】展开四色星环护幕，命中任意双力融合阵或大统一奇点即可破幕
##   - 三阶（<= 35% HP）：【终局临界】展开大统一校准场，以「大统一奇点」一键校准或「2 次双力融合共鸣」震碎银面具（5.5s 大硬直 + 1.45x 易伤 + 记录真校准标记）

enum State {
	ORBIT_FLOAT,
	WINDUP_GRAVITY_WELL,
	CAST_GRAVITY_WELL,
	WINDUP_ARC_LIGHTNING,
	CAST_ARC_LIGHTNING,
	WINDUP_DECAY_SLASH,
	DECAY_SLASH,
	WINDUP_STRONG_NOVA,
	STRONG_NOVA,
	RECOVER,
	STAGGERED,
	DEFEATED,
}

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const PILLAR_SHADER: Shader = preload("res://shaders/energy_vortex_pillar.gdshader")
const ARCHIVIST_GLB_PATH := "res://assets/models/archivist_boss.glb"
const GRAVITY_ACCEL := 26.0
const BASE_MOVE_SPEED := 4.5

@onready var visual_root: Node3D = $VisualRoot
@onready var lock_marker: MeshInstance3D = $LockMarker
@onready var telegraph_ring: MeshInstance3D = $TelegraphRing
@onready var burst_particles: GPUParticles3D = $UnificationBurstParticles

var boss_name: String = "沉默司铎 · 大统一残响 [一阶·四力审度]"
var base_title: String = "沉默司铎 · 大统一残响"
var max_hp: float = 640.0
var hp: float = 640.0
var armor_intact: bool = false
var armor_multiplier: float = 1.0
var broken_by_weakness_circle: bool = false
var combat_active: bool = true
var phase_index: int = 1 # 1=四力审度, 2=残响护幕, 3=终局临界

var player_ref: Node3D = null
var _state: State = State.ORBIT_FLOAT
var _state_timer: float = 0.0
var _attack_cooldown: float = 1.35
var _hit_applied: bool = false
var _attack_counter: int = 0
var _orbit_dir: float = 1.0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _hit_flash: float = 0.0
var _external_pull: Vector3 = Vector3.ZERO
var _anim_time: float = 0.0
var _is_focused_target: bool = true
var _p3_dual_resonance_hits: int = 0
var _mask_shattered: bool = false

# 延迟法术区域（引力坍缩井 + 苍穹连雷）与共享网格缓存
var _pending_hazards: Array[Dictionary] = []
var _shared_unit_plane: PlaneMesh = null
var _shared_guide_cyl: CylinderMesh = null

# 同伴协战共鸣触发标记（82% 艾琳 / 62% 卡西乌斯 / 42% 雷恩 / 22% 薇拉）
var _triggered_allies: Dictionary = {
	"erin": false,
	"cassius": false,
	"rhein": false,
	"vera": false,
}

# GLB 节点引用
var _model_root: Node3D = null
var _torso_pivot: Node3D = null
var _head_pivot: Node3D = null
var _mask_shell: Node3D = null
var _cape_pivot: Node3D = null
var _left_arm_pivot: Node3D = null
var _right_arm_pivot: Node3D = null
var _chest_armillary: Node3D = null
var _halo_pivot: Node3D = null
var _orbs_pivot: Node3D = null
var _barrier_shell: Node3D = null
var _toon_mats: Array[ShaderMaterial] = []
var _telegraph_mat: ShaderMaterial = null


func _ready() -> void:
	_mount_model()
	if lock_marker != null:
		lock_marker.visible = false
	if telegraph_ring != null:
		_telegraph_mat = ShaderMaterial.new()
		_telegraph_mat.shader = TELEGRAPH_SHADER
		_telegraph_mat.set_shader_parameter("danger_color", Color(0.96, 0.24, 0.14, 1.0))
		_telegraph_mat.set_shader_parameter("accent_color", Color(1.0, 0.82, 0.38, 1.0))
		_telegraph_mat.set_shader_parameter("intensity", 1.42)
		_telegraph_mat.set_shader_parameter("fill_progress", 0.0)
		telegraph_ring.material_override = _telegraph_mat
		telegraph_ring.visible = false


func _exit_tree() -> void:
	_clear_pending_hazards()


func _mount_model() -> void:
	_model_root = ModelLoader.instantiate_glb(ARCHIVIST_GLB_PATH)
	if _model_root == null:
		return
	visual_root.add_child(_model_root)
	_toon_mats = ModelLoader.apply_cel_shading(_model_root, Color(0.56, 0.90, 1.0, 1.0), 0.72, Color(0.06, 0.08, 0.16, 1.0))
	_torso_pivot = _model_root.find_child("TorsoPivot", true, false) as Node3D
	_head_pivot = _model_root.find_child("HeadPivot", true, false) as Node3D
	_mask_shell = _model_root.find_child("MaskShell", true, false) as Node3D
	_cape_pivot = _model_root.find_child("CapePivot", true, false) as Node3D
	_left_arm_pivot = _model_root.find_child("LeftArmPivot", true, false) as Node3D
	_right_arm_pivot = _model_root.find_child("RightArmPivot", true, false) as Node3D
	_chest_armillary = _model_root.find_child("ChestArmillaryPivot", true, false) as Node3D
	_halo_pivot = _model_root.find_child("UnificationHaloPivot", true, false) as Node3D
	_orbs_pivot = _model_root.find_child("FourForceOrbsPivot", true, false) as Node3D
	_barrier_shell = _model_root.find_child("BarrierShell", true, false) as Node3D
	if _barrier_shell != null:
		_barrier_shell.visible = false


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
	armor_intact = false
	armor_multiplier = clampf(start_armor_mult, 0.65, 1.0)
	broken_by_weakness_circle = false
	_p3_dual_resonance_hits = 0
	_mask_shattered = false
	_triggered_allies = {"erin": false, "cassius": false, "rhein": false, "vera": false}
	_state = State.ORBIT_FLOAT
	_attack_cooldown = 1.35
	_clear_pending_hazards()
	if _mask_shell != null:
		_mask_shell.visible = true
	if _barrier_shell != null:
		_barrier_shell.visible = false
	_sync_phase_name()
	if _is_focused_target:
		_emit_vitals()


func _sync_phase_name() -> void:
	match phase_index:
		1:
			boss_name = "%s [一阶·四力审度]" % base_title
		2:
			boss_name = "%s [二阶·残响护幕]" % base_title
		_:
			boss_name = "%s [三阶·终局临界]" % base_title


func _clear_pending_hazards() -> void:
	for h in _pending_hazards:
		var node: Variant = h.get("node", null)
		if node is Node3D and is_instance_valid(node):
			(node as Node3D).queue_free()
	_pending_hazards.clear()


func _physics_process(delta: float) -> void:
	if not combat_active or _state == State.DEFEATED:
		return

	_anim_time += delta
	_update_pending_hazards(delta)

	if lock_marker != null and lock_marker.visible:
		lock_marker.rotation.y += delta * 2.8
		lock_marker.position.y = 3.15 + sin(_anim_time * 5.0) * 0.12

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

	var spd := BASE_MOVE_SPEED * (1.16 if phase_index == 3 else 1.0) * _slow_factor
	match _state:
		State.ORBIT_FLOAT:
			_attack_cooldown -= delta * _slow_factor
			if to_player.length_squared() > 0.01:
				var fwd := to_player.normalized()
				var side := Vector3(-fwd.z, 0.0, fwd.x) * _orbit_dir
				var radial := Vector3.ZERO
				if dist < 4.5:
					radial = -fwd * 0.55
				elif dist > 8.8:
					radial = fwd * 0.72
				var desired := (side * 0.80 + radial).normalized()
				velocity.x = lerpf(velocity.x, desired.x * spd, clampf(delta * 6.5, 0.0, 1.0))
				velocity.z = lerpf(velocity.z, desired.z * spd, clampf(delta * 6.5, 0.0, 1.0))
				_face_dir(fwd, delta * 9.0)

			if _attack_cooldown <= 0.0:
				_attack_counter += 1
				_hit_applied = false
				var slot := _attack_counter % 4
				if slot == 1:
					_state = State.WINDUP_GRAVITY_WELL
					_state_timer = 0.65
					AudioManager.play_sfx("boss_windup", -4.5, 0.86)
				elif slot == 2:
					_state = State.WINDUP_ARC_LIGHTNING
					_state_timer = 0.62
					AudioManager.play_sfx("boss_windup", -4.5, 1.32)
				elif slot == 3:
					_state = State.WINDUP_DECAY_SLASH
					_state_timer = 0.66
					AudioManager.play_sfx("boss_windup", -4.2, 1.08)
				else:
					_state = State.WINDUP_STRONG_NOVA
					_state_timer = 1.05
					AudioManager.play_sfx("boss_windup", -3.0, 0.74)

		State.WINDUP_GRAVITY_WELL:
			velocity.x *= 0.84
			velocity.z *= 0.84
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 10.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.CAST_GRAVITY_WELL
				_state_timer = 0.42
				_spawn_gravity_wells()

		State.CAST_GRAVITY_WELL:
			velocity.x *= 0.86
			velocity.z *= 0.86
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.80 if phase_index == 3 else 1.0

		State.WINDUP_ARC_LIGHTNING:
			velocity.x *= 0.82
			velocity.z *= 0.82
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 12.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.CAST_ARC_LIGHTNING
				_state_timer = 0.48
				_spawn_arc_lightning_chain()
				_orbit_dir *= -1.0

		State.CAST_ARC_LIGHTNING:
			velocity.x *= 0.86
			velocity.z *= 0.86
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.78 if phase_index == 3 else 0.96

		State.WINDUP_DECAY_SLASH:
			velocity.x *= 0.82
			velocity.z *= 0.82
			if to_player.length_squared() > 0.01:
				_face_dir(to_player.normalized(), delta * 12.0)
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.DECAY_SLASH
				_state_timer = 0.34
				AudioManager.play_sfx("slash_decay", -2.5, 0.92)

		State.DECAY_SLASH:
			var fwd := visual_root.global_transform.basis.z
			velocity.x = fwd.x * 13.8 * _slow_factor
			velocity.z = fwd.z * 13.8 * _slow_factor
			if not _hit_applied and _state_timer <= 0.22:
				_hit_applied = true
				EventBus.combat_vfx_requested.emit("hit_sparks", global_position + fwd * 1.6 + Vector3(0, 1.1, 0), Color(0.28, 0.96, 0.54), 1.45)
				if dist <= 4.1 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 24.0, self)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 0.92

		State.WINDUP_STRONG_NOVA:
			velocity.x *= 0.80
			velocity.z *= 0.80
			_state_timer -= delta * _slow_factor
			if _state_timer <= 0.0:
				_state = State.STRONG_NOVA
				_state_timer = 0.38
				EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.5, 0), Color(1.0, 0.34, 0.18), 1.85)
				AudioManager.play_sfx("spell_strong_burst", -1.5, 0.88)
				EventBus.camera_shake_requested.emit(0.72)
				if dist <= 5.5 and player_ref != null and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", 32.0, self, true)

		State.STRONG_NOVA:
			velocity.x *= 0.85
			velocity.z *= 0.85
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.RECOVER
				_state_timer = 1.75

		State.RECOVER:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.ORBIT_FLOAT
				_attack_cooldown = 0.95 if phase_index == 3 else (1.15 if phase_index == 2 else 1.35)

		State.STAGGERED:
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			_state_timer -= delta
			if _state_timer <= 0.0:
				_state = State.ORBIT_FLOAT
				_attack_cooldown = 1.05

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


func _spawn_gravity_wells() -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var count := phase_index # 1 / 2 / 3 座引力井
	var positions: Array[Vector3] = [Vector3(player_ref.global_position.x, 0.05, player_ref.global_position.z)]
	for i in range(1, count):
		var ang := randf_range(0.0, TAU)
		var rad := randf_range(3.0, 5.2)
		var p := player_ref.global_position + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		positions.append(Vector3(clampf(p.x, -12.5, 12.5), 0.05, clampf(p.z, -12.5, 12.5)))

	for pos in positions:
		_add_delayed_hazard(pos, 5.2, 2.75, 1.05, Color(0.64, 0.26, 1.0, 0.45), "gravity", 23.0)


func _spawn_arc_lightning_chain() -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var bolts := 3 if phase_index == 3 else 2
	var base_p := player_ref.global_position
	var vel_hint := Vector3.ZERO
	if player_ref is CharacterBody3D:
		vel_hint = (player_ref as CharacterBody3D).velocity
		vel_hint.y = 0.0
	for i in range(bolts):
		var lead := base_p + vel_hint * (0.28 * float(i)) + Vector3(randf_range(-1.6, 1.6) * float(i), 0.0, randf_range(-1.6, 1.6) * float(i))
		var pos := Vector3(clampf(lead.x, -12.5, 12.5), 0.05, clampf(lead.z, -12.5, 12.5))
		_add_delayed_hazard(pos, 3.8, 2.15, 0.72 + float(i) * 0.34, Color(0.22, 0.86, 1.0, 0.50), "lightning", 20.0)


func _add_delayed_hazard(pos: Vector3, visual_size: float, hit_radius: float, delay: float, col: Color, kind: String, dmg: float) -> void:
	var holder := Node3D.new()
	get_parent().add_child(holder)
	holder.global_position = pos

	if _shared_unit_plane == null:
		_shared_unit_plane = PlaneMesh.new()
		_shared_unit_plane.size = Vector2(1.0, 1.0)

	var disc := MeshInstance3D.new()
	disc.mesh = _shared_unit_plane
	disc.scale = Vector3(visual_size, 1.0, visual_size)
	var mat := ShaderMaterial.new()
	mat.shader = TELEGRAPH_SHADER
	mat.set_shader_parameter("danger_color", Color(col.r, col.g, col.b, 1.0))
	mat.set_shader_parameter("accent_color", Color(0.92, 0.96, 1.0, 1.0) if kind == "lightning" else Color(0.90, 0.70, 1.0, 1.0))
	mat.set_shader_parameter("intensity", 1.42)
	mat.set_shader_parameter("spin_speed", 2.4 if kind == "lightning" else -1.8)
	mat.set_shader_parameter("fill_progress", 0.0)
	disc.material_override = mat
	holder.add_child(disc)

	# 苍穹落雷额外叠加克制的垂直瞄准离子细光柱预警
	if kind == "lightning":
		if _shared_guide_cyl == null:
			_shared_guide_cyl = CylinderMesh.new()
			_shared_guide_cyl.top_radius = 0.05
			_shared_guide_cyl.bottom_radius = 0.14
			_shared_guide_cyl.height = 13.0
			_shared_guide_cyl.radial_segments = 10
		var guide := MeshInstance3D.new()
		guide.mesh = _shared_guide_cyl
		var gmat := ShaderMaterial.new()
		gmat.shader = PILLAR_SHADER
		gmat.set_shader_parameter("primary_color", Color(0.20, 0.82, 1.0, 1.0))
		gmat.set_shader_parameter("secondary_color", Color(0.88, 0.96, 1.0, 1.0))
		gmat.set_shader_parameter("intensity", 1.15)
		gmat.set_shader_parameter("scroll_speed", -4.0)
		gmat.set_shader_parameter("alpha_scale", 0.30)
		guide.material_override = gmat
		guide.position = Vector3(0.0, 7.0, 0.0)
		holder.add_child(guide)

	_pending_hazards.append({
		"node": holder,
		"mat": mat,
		"pos": pos,
		"timer": delay,
		"max_timer": delay,
		"radius": hit_radius,
		"kind": kind,
		"dmg": dmg,
		"color": col,
	})


func _update_pending_hazards(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for h in _pending_hazards:
		h["timer"] = float(h["timer"]) - delta
		var holder: Node3D = h["node"] as Node3D
		var mat: ShaderMaterial = h["mat"] as ShaderMaterial
		if is_instance_valid(holder):
			var t := clampf(1.0 - float(h["timer"]) / maxf(float(h["max_timer"]), 0.1), 0.0, 1.0)
			if mat != null:
				mat.set_shader_parameter("fill_progress", t)
		if float(h["timer"]) <= 0.0:
			var pos: Vector3 = h["pos"]
			var rad := float(h["radius"])
			var kind := String(h["kind"])
			var col: Color = h["color"]
			if kind == "lightning":
				EventBus.combat_vfx_requested.emit("lightning_strike", pos, Color(0.24, 0.90, 1.0), 1.35)
				AudioManager.play_sfx("spell_electric", -3.5, 1.08)
				EventBus.camera_shake_requested.emit(0.36)
			else:
				EventBus.combat_vfx_requested.emit("heavy_slam", pos + Vector3(0, 0.2, 0), col, 1.15)
				AudioManager.play_sfx("spell_gravity", -3.5, 0.90)
				EventBus.camera_shake_requested.emit(0.42)
			if player_ref != null and is_instance_valid(player_ref):
				var d := Vector2(player_ref.global_position.x - pos.x, player_ref.global_position.z - pos.z).length()
				if d <= rad and player_ref.has_method("receive_enemy_attack"):
					player_ref.call("receive_enemy_attack", float(h["dmg"]), self, kind == "gravity")
			if is_instance_valid(holder):
				holder.queue_free()
		else:
			keep.append(h)
	_pending_hazards = keep


func _face_dir(dir: Vector3, weight: float) -> void:
	var target_yaw := atan2(dir.x, dir.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _phase_rim_color() -> Color:
	match phase_index:
		1: return Color(0.56, 0.90, 1.0, 1.0)
		2: return Color(0.76, 0.50, 1.0, 1.0)
		_: return Color(0.96, 0.86, 0.56, 1.0)


func _update_visuals(delta: float) -> void:
	var hover_y := 0.28 + sin(_anim_time * 2.4) * 0.13 if _state != State.STAGGERED else -0.22
	visual_root.position.y = lerpf(visual_root.position.y, hover_y, clampf(delta * 8.0, 0.0, 1.0))

	var spin_mult := 2.6 if phase_index == 3 else (1.7 if phase_index == 2 else 1.0)
	if _halo_pivot != null:
		_halo_pivot.rotation.z += delta * 0.95 * spin_mult
		_halo_pivot.rotation.y = sin(_anim_time * 1.2) * 0.25
	if _orbs_pivot != null:
		_orbs_pivot.rotation.y += delta * 1.55 * spin_mult
		_orbs_pivot.rotation.x = sin(_anim_time * 1.1) * 0.18
	if _chest_armillary != null:
		_chest_armillary.rotation.y -= delta * 2.2 * spin_mult
		_chest_armillary.rotation.x += delta * 1.3 * spin_mult
	if _barrier_shell != null:
		_barrier_shell.visible = armor_intact
		if armor_intact:
			_barrier_shell.rotation.y -= delta * 1.8 * spin_mult
			_barrier_shell.rotation.z += delta * 0.9 * spin_mult
	if _mask_shell != null:
		_mask_shell.visible = not _mask_shattered

	var r_arm := Vector3(-0.32, 0.0, -0.08)
	var l_arm := Vector3(-0.28, 0.0, 0.12)
	var is_windup := false
	var show_nova := false
	match _state:
		State.WINDUP_GRAVITY_WELL:
			r_arm = Vector3(-1.80, 0.0, -0.25)
			l_arm = Vector3(-1.45, 0.20, 0.28)
			is_windup = true
		State.WINDUP_ARC_LIGHTNING:
			r_arm = Vector3(-2.15, -0.30, -0.40)
			l_arm = Vector3(-0.90, 0.35, 0.15)
			is_windup = true
		State.WINDUP_DECAY_SLASH:
			r_arm = Vector3(-1.50, -0.85, -0.45)
			l_arm = Vector3(-0.60, 0.40, 0.25)
			is_windup = true
		State.DECAY_SLASH:
			r_arm = Vector3(-0.20, 1.15, 0.35)
		State.WINDUP_STRONG_NOVA:
			r_arm = Vector3(-2.35, 0.0, -0.60)
			l_arm = Vector3(-2.35, 0.0, 0.60)
			is_windup = true
			show_nova = true
		State.STAGGERED:
			r_arm = Vector3(0.45, 0.0, -0.50)
			l_arm = Vector3(0.45, 0.0, 0.50)

	var k := clampf(delta * 12.0, 0.0, 1.0)
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(r_arm, k)
	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(l_arm, k)
	if _cape_pivot != null:
		_cape_pivot.rotation.x = lerpf(_cape_pivot.rotation.x, 0.14 + sin(_anim_time * 2.8) * 0.08, k)

	if telegraph_ring != null:
		telegraph_ring.visible = show_nova
		if show_nova:
			telegraph_ring.scale = Vector3(11.2, 1.0, 11.2)
			if _telegraph_mat != null:
				var prog := clampf(1.0 - _state_timer / 1.05, 0.0, 1.0)
				_telegraph_mat.set_shader_parameter("fill_progress", prog)

	var rim_c := _phase_rim_color()
	var flash := maxf(_hit_flash, 0.45 if is_windup else 0.0)
	var fcol := Color(1.0, 0.90, 0.56, 1.0) if is_windup else rim_c
	for sm in _toon_mats:
		sm.set_shader_parameter("flash_amount", flash)
		sm.set_shader_parameter("flash_color", fcol)
		sm.set_shader_parameter("rim_color", rim_c)


func receive_martial_hit(raw_damage: float, armor_pierce: float, elem: String) -> void:
	if not is_alive():
		return
	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce)
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.05, 0), dmg, elem, broken_by_weakness_circle, false)
	_apply_damage(dmg)


func receive_magic_circle_hit(recipe: Dictionary, raw_damage: float, armor_pierce: float, _breaks_armor: bool, convert_bonus: float, is_burst: bool) -> void:
	if not is_alive():
		return
	var rid := String(recipe.get("id", ""))
	var cat := String(recipe.get("category", ""))

	if armor_intact:
		if phase_index == 2 and (cat == "dual" or cat == "unification"):
			_trigger_barrier_break(false, rid == "grand_unification")
		elif phase_index == 3:
			if rid == "grand_unification":
				_trigger_barrier_break(true, true)
			elif cat == "dual" and is_burst:
				_p3_dual_resonance_hits += 1
				if _p3_dual_resonance_hits >= 2:
					_trigger_barrier_break(true, false)
				else:
					EventBus.combat_vfx_requested.emit("parry_clash", global_position + Vector3(0, 1.6, 0), Color(0.82, 0.94, 1.0), 1.4)
					EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.75, 0), "◆ 校准共鸣 1 / 2！", Color(0.76, 0.94, 1.0), 1.25)
					AudioManager.play_sfx("perfect_parry", -2.5, 0.92)
					EventBus.combat_bark_triggered.emit(
						"沉默司铎",
						"archivist",
						"“第一重双力共鸣已切入校准面……再来一次双力融合，或是直接展开『大统一奇点』震碎这副面具吧！”",
						4.4
					)

	var bonus := convert_bonus if (armor_intact and is_burst and convert_bonus > 0.0) else 0.0
	var dmg := _compute_mitigated_damage(raw_damage, armor_pierce) + bonus
	var elem_tag := "unification" if rid == "grand_unification" else String(recipe.get("dominant", "G"))
	EventBus.floating_damage_requested.emit(global_position + Vector3(0, 2.25, 0), dmg, elem_tag, is_burst or rid == "grand_unification", false)
	_apply_damage(dmg)


func _trigger_barrier_break(is_final_calibration: bool, used_unification: bool) -> void:
	armor_intact = false
	_state = State.STAGGERED
	_state_timer = 5.5 if is_final_calibration else 3.8
	_hit_flash = 1.0
	if _barrier_shell != null:
		_barrier_shell.visible = false
	if burst_particles != null:
		burst_particles.restart()
		burst_particles.emitting = true
	AudioManager.play_sfx("armor_shatter", -0.5, 0.95 if is_final_calibration else 1.12)
	EventBus.combat_vfx_requested.emit("parry_clash", global_position + Vector3(0, 1.6, 0), Color(0.95, 0.92, 0.72), 2.1)
	var btxt := "★ 终局破防！银白面具碎裂！" if is_final_calibration else "★ 破防！残响星环护幕瓦解！"
	EventBus.floating_callout_requested.emit(global_position + Vector3(0, 2.95, 0), btxt, Color(1.0, 0.92, 0.56), 1.48 if is_final_calibration else 1.35)
	EventBus.camera_shake_requested.emit(0.92 if is_final_calibration else 0.75)
	EventBus.combat_hitstop_requested.emit(0.095 if is_final_calibration else 0.085, 0.22)

	if is_final_calibration:
		_mask_shattered = true
		if _mask_shell != null:
			_mask_shell.visible = false
		broken_by_weakness_circle = true
		EventBus.boss_armor_shattered.emit(true)
		var msg := "“『大统一奇点』……我的银面具与百年残响竟在一瞬间同时瓦解了！来吧，调律者，由你书写下个纪元的答案！”" if used_unification else "“连续双力共鸣精准切开了大统一校准面……百年的孤守，终于迎来能接过星环的人了！”"
		EventBus.combat_bark_triggered.emit("沉默司铎", "archivist", msg, 5.2)
	else:
		EventBus.combat_bark_triggered.emit(
			"沉默司铎",
			"archivist",
			"“干得漂亮！你的融合阵法撕裂了我的残响护幕——这一代调律者，比一百年前走得更远。”",
			4.4
		)
	if _is_focused_target:
		_emit_vitals()


func _compute_mitigated_damage(raw_damage: float, armor_pierce: float) -> float:
	if broken_by_weakness_circle:
		return raw_damage * 1.45
	if not armor_intact:
		return raw_damage * (1.28 if phase_index == 2 else 1.0)
	var base_red := (0.54 if phase_index == 3 else 0.50) * armor_multiplier
	var eff_red := base_red * (1.0 - clampf(armor_pierce, 0.0, 1.0))
	return raw_damage * (1.0 - eff_red)


func _apply_damage(amount: float) -> void:
	hp = maxf(0.0, hp - amount)
	_hit_flash = 0.85

	var ratio := hp / maxf(max_hp, 1.0)
	_check_companion_resonances(ratio)

	if phase_index == 1 and hp > 0.0 and ratio <= 0.68:
		phase_index = 2
		armor_intact = true
		if _barrier_shell != null:
			_barrier_shell.visible = true
		_sync_phase_name()
		AudioManager.play_sfx("spell_unification", -2.5, 0.95)
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 1.1, 0), Color(0.68, 0.44, 1.0), 1.8)
		EventBus.combat_bark_triggered.emit(
			"沉默司铎",
			"archivist",
			"“二阶·残响护幕展开！让我见识一下，你与同伴的融合法阵能否撼动上个纪元的星环！”",
			4.6
		)
	elif phase_index == 2 and hp > 0.0 and ratio <= 0.35:
		phase_index = 3
		armor_intact = true
		_p3_dual_resonance_hits = 0
		if _barrier_shell != null:
			_barrier_shell.visible = true
		_sync_phase_name()
		AudioManager.play_sfx("spell_unification", -1.5, 1.08)
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 1.2, 0), Color(0.95, 0.86, 0.56), 2.1)
		EventBus.combat_bark_triggered.emit(
			"沉默司铎",
			"archivist",
			"“三阶·终局临界！以『大统一奇点』或两重双力融合共鸣直击核心——证明人类已准备好直面真正的宇宙法则！”",
			5.4
		)

	if _is_focused_target:
		_emit_vitals()
	if hp <= 0.0:
		_state = State.DEFEATED
		_clear_pending_hazards()
		if telegraph_ring != null:
			telegraph_ring.visible = false
		if lock_marker != null:
			lock_marker.visible = false
		var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
		if col_shape != null:
			col_shape.disabled = true


func _check_companion_resonances(hp_ratio: float) -> void:
	if player_ref == null or not is_instance_valid(player_ref) or hp <= 0.0:
		return
	if not _triggered_allies["erin"] and hp_ratio <= 0.82:
		_triggered_allies["erin"] = true
		var aff := int(GameBlackboard.character_affinity.get("erin", 1))
		var gain := 32.0 if aff >= 2 else 24.0
		var heal := 22.0 if aff >= 2 else 15.0
		_invoke_companion_assist("艾琳", "erin", "W", gain, heal, 0.0, 0.0, 0.0,
			"“【同伴协战·蚀变共鸣】兰斯！我把杂货铺攒了三年的衰变余烬全导进你的法池了（+W / 回血），别输给百年前的老古董！”" if aff >= 2
			else "“【同伴协战·蚀变共鸣】兰斯接着！这是蚀变弱核共振（+W / 回血），找准护幕节奏再砸法阵！”"
		)
	if not _triggered_allies["cassius"] and hp_ratio <= 0.64:
		_triggered_allies["cassius"] = true
		var aff := int(GameBlackboard.character_affinity.get("cassius", 0))
		var gain := 32.0 if aff >= 2 else 24.0
		var heal := 18.0 if aff >= 2 else 12.0
		_invoke_companion_assist("卡西乌斯", "cassius", "S", gain, heal, 100.0, 0.0, 0.0,
			"“【同伴协战·核契共鸣】我不再祈求虚假的神谕——这一次，以我亲手铸就的核契之力为你守住后背！（+S / 耐力全满）”" if aff >= 2
			else "“【同伴协战·核契共鸣】接住我的核契之力，兰斯！稳住架势，击穿他的残响护幕！（+S / 耐力回复）”"
		)
	if not _triggered_allies["rhein"] and hp_ratio <= 0.46:
		_triggered_allies["rhein"] = true
		var aff := int(GameBlackboard.character_affinity.get("rhein", 0))
		var gain := 32.0 if aff >= 2 else 24.0
		var spd_dur := 9.0 if aff >= 2 else 7.0
		_invoke_companion_assist("雷恩", "rhein", "E", gain, 0.0, 0.0, 0.0, spd_dur,
			"“【同伴协战·曜弧共鸣】哈哈，这才是工坊梦寐以求的实证实验！高压曜弧直供法池（+E / 疾行加速），冲上去拆了他的星环！”" if aff >= 2
			else "“【同伴协战·曜弧共鸣】替你把电磁回路超频了（+E / 移速提升），别被他的连雷追上！”"
		)
	if not _triggered_allies["vera"] and hp_ratio <= 0.32:
		_triggered_allies["vera"] = true
		var aff := int(GameBlackboard.character_affinity.get("vera", 0))
		var gain := 32.0 if aff >= 2 else 24.0
		var wpn_dur := 10.0 if aff >= 2 else 8.0
		apply_slow_modifier(0.58, 4.8)
		_invoke_companion_assist("薇拉", "vera", "G", gain, 15.0, 50.0, wpn_dur, 0.0,
			"“【同伴协战·重渊共鸣】星轨已为你锁定司铎！四力皆已齐备（+G / 武器共鸣增伤 / Boss减速）——展开『大统一奇点』吧，兰斯！”" if aff >= 2
			else "“【同伴协战·重渊共鸣】我用重渊引力为你压住他的步调（+G / 武器增伤）——请完成最后的校准！”"
		)


func _invoke_companion_assist(
	cname: String,
	cid: String,
	elem: String,
	force_gain: float,
	heal_hp: float,
	restore_stamina: float,
	weapon_buff_dur: float,
	speed_buff_dur: float,
	bark_line: String
) -> void:
	if player_ref != null and player_ref.has_method("receive_companion_resonance"):
		player_ref.call("receive_companion_resonance", elem, force_gain, heal_hp, restore_stamina, weapon_buff_dur, speed_buff_dur)
	AudioManager.play_sfx("companion_resonance", -2.0, 1.0, 0.02)
	EventBus.combat_bark_triggered.emit(cname, cid, bark_line, 5.2)


func on_parried() -> void:
	if not is_alive():
		return
	_state = State.STAGGERED
	_state_timer = 1.7
	_hit_flash = 0.9


func apply_external_pull(offset: Vector3) -> void:
	if is_alive():
		_external_pull += offset


func apply_slow_modifier(factor: float, duration: float) -> void:
	_slow_factor = minf(_slow_factor, clampf(factor, 0.35, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func _emit_vitals() -> void:
	EventBus.boss_vitals_changed.emit(boss_name, hp, max_hp, armor_intact, armor_multiplier)
