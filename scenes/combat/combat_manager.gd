extends Node3D
## 数据驱动 3D 战斗场地与多敌/Boss 战局调度器：
## 读取 data/combat/encounters.json，动态挂载对应 Blender 实景场地（北坡矿坑 / 灰岩镇锈蚀铁桥）与敌人编队，
## 读取 GameBlackboard 战前修正，驱动开局/破甲/多敌台词演出，并在全灭敌人或主角倒下时写回战果切回 2D 剧本。

const ModelLoader := preload("res://scenes/combat/gltf_model_loader.gd")
const BOSS_WARDEN_SCENE: PackedScene = preload("res://scenes/combat/boss/boss_warden.tscn")
const BOSS_VERA_SCENE: PackedScene = preload("res://scenes/combat/boss/boss_vera.tscn")
const BOSS_CALIBRATOR_SCENE: PackedScene = preload("res://scenes/combat/boss/boss_calibrator.tscn")
const BOSS_ARCHIVIST_SCENE: PackedScene = preload("res://scenes/combat/boss/boss_archivist.tscn")
const PATROL_SCOUT_SCENE: PackedScene = preload("res://scenes/combat/enemies/patrol_scout.tscn")
const ENCOUNTERS_JSON_PATH := "res://data/combat/encounters.json"
const DEFAULT_ARENA_GLB := "res://assets/models/mine_arena.glb"

@onready var arena_root: Node3D = $ArenaVisualRoot
@onready var enemies_root: Node3D = $EnemiesRoot
@onready var lighting_director: Node3D = $ArenaLightingDirector
@onready var player: CharacterBody3D = $Player
@onready var hud: CanvasLayer = $ForceHUD

var _encounter_id: String = "ch0_boss_warden"
var _enemies: Array[Node3D] = []
var _last_alive_count: int = -1
var _combat_ended: bool = false
var _hitstop_timer: float = 0.0
var _env_time: float = 0.0
var _apex_orbit_rings: Array[Node3D] = []
var _observatory_armillary: Node3D = null
var _spire_ceiling_halos: Array[Node3D] = []


func _ready() -> void:
	ModelLoader.prewarm_pbr_textures()
	EventBus.combat_hitstop_requested.connect(_on_hitstop_requested)
	EventBus.boss_armor_shattered.connect(_on_boss_armor_shattered)
	if get_parent() == get_tree().root:
		start_encounter("ch0_boss_warden")


func _load_encounter_config(encounter_id: String) -> Dictionary:
	if FileAccess.file_exists(ENCOUNTERS_JSON_PATH):
		var raw := FileAccess.get_file_as_string(ENCOUNTERS_JSON_PATH)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var encs: Dictionary = (parsed as Dictionary).get("encounters", {})
			if encs.has(encounter_id):
				return encs[encounter_id] as Dictionary
	return {
		"arena_glb": DEFAULT_ARENA_GLB,
		"arena_mood": "mine_rain",
		"player_spawn": [0.0, 0.0, 6.5],
		"enemies": [
			{
				"archetype": "boss_cassius",
				"name": "见习圣骑士 · 卡西乌斯",
				"pos": [0.0, 0.0, -5.5],
				"max_hp": 420.0,
				"has_strong_armor": true,
			}
		],
	}


func _mount_arena_model(glb_path: String, mood: String) -> void:
	for child in arena_root.get_children():
		child.queue_free()
	_apex_orbit_rings.clear()
	_observatory_armillary = null
	_spire_ceiling_halos.clear()

	var arena_inst: Node3D = ModelLoader.instantiate_glb(glb_path)
	if arena_inst == null:
		return
	arena_root.add_child(arena_inst)

	var accent_rim := Color(0.46, 0.54, 0.82, 1.0)
	if lighting_director != null and lighting_director.has_method("get_mood_accent_rim"):
		accent_rim = lighting_director.call("get_mood_accent_rim", mood) as Color
	ModelLoader.apply_pbr_arena_shading(arena_inst, mood, accent_rim)

	if lighting_director != null and lighting_director.has_method("apply_mood"):
		lighting_director.call("apply_mood", mood)

	if mood == "apex_core":
		for ring_name in ["OrbitRingG", "OrbitRingE", "OrbitRingS", "OrbitRingW"]:
			var rnode := arena_inst.find_child(ring_name, true, false) as Node3D
			if rnode != null:
				_apex_orbit_rings.append(rnode)
	elif mood == "observatory_starlight":
		_observatory_armillary = arena_inst.find_child("GrandArmillaryA", true, false) as Node3D
	elif mood == "spire_sanctum":
		for hname in ["CeilingHalo_0", "CeilingHalo_1", "CeilingHalo_2"]:
			var hnode := arena_inst.find_child(hname, true, false) as Node3D
			if hnode != null:
				_spire_ceiling_halos.append(hnode)


func start_encounter(encounter_id: String) -> void:
	_encounter_id = encounter_id
	_combat_ended = false
	_last_alive_count = -1
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	match encounter_id:
		"ch3_boss_archivist":
			AudioManager.set_scene_mood("combat_archivist")
		"ch2_boss_calibrator":
			AudioManager.set_scene_mood("combat_calibrator")
		"ch1_boss_vera":
			AudioManager.set_scene_mood("combat_vera")
		"ch1_bridge_ambush":
			AudioManager.set_scene_mood("combat_bridge")
		_:
			AudioManager.set_scene_mood("combat_warden")

	var cfg := _load_encounter_config(encounter_id)
	_mount_arena_model(String(cfg.get("arena_glb", DEFAULT_ARENA_GLB)), String(cfg.get("arena_mood", "mine_rain")))

	# 清理旧敌人并按配置生成新编队
	for child in enemies_root.get_children():
		child.queue_free()
	_enemies.clear()

	var p_spawn: Array = cfg.get("player_spawn", [0.0, 0.0, 6.5])
	player.global_position = Vector3(float(p_spawn[0]), float(p_spawn[1]), float(p_spawn[2]))

	var start_force: Dictionary = GameBlackboard.get_modifier("player_start_force", {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0})
	var boss_armor_mult := float(GameBlackboard.get_modifier("boss_start_armor_multiplier", 1.0))
	var alert_mult := float(GameBlackboard.get_modifier("enemy_alert_multiplier", 1.0))

	var enemy_defs: Array = cfg.get("enemies", [])
	for idx in range(enemy_defs.size()):
		var edef: Dictionary = enemy_defs[idx]
		var arch := String(edef.get("archetype", "boss_cassius"))
		var ename := String(edef.get("name", "敌人"))
		var epos: Array = edef.get("pos", [0.0, 0.0, -5.5])
		var ehp := float(edef.get("max_hp", 200.0))
		if encounter_id == "ch1_bridge_ambush":
			ehp = roundf(ehp * clampf(alert_mult, 0.80, 1.15))
		var has_armor := bool(edef.get("has_strong_armor", false))

		var inst: Node3D = null
		if arch == "boss_archivist":
			inst = BOSS_ARCHIVIST_SCENE.instantiate() as Node3D
			enemies_root.add_child(inst)
			inst.global_position = Vector3(float(epos[0]), float(epos[1]), float(epos[2]))
			inst.call("configure_profile", ename, ehp, has_armor, false)
			inst.call("initialize_boss", player, boss_armor_mult)
		elif arch == "boss_calibrator":
			inst = BOSS_CALIBRATOR_SCENE.instantiate() as Node3D
			enemies_root.add_child(inst)
			inst.global_position = Vector3(float(epos[0]), float(epos[1]), float(epos[2]))
			inst.call("configure_profile", ename, ehp, has_armor, false)
			inst.call("initialize_boss", player, boss_armor_mult)
		elif arch == "boss_vera":
			inst = BOSS_VERA_SCENE.instantiate() as Node3D
			enemies_root.add_child(inst)
			inst.global_position = Vector3(float(epos[0]), float(epos[1]), float(epos[2]))
			inst.call("configure_profile", ename, ehp, has_armor, false)
			inst.call("initialize_boss", player, boss_armor_mult)
		elif arch == "patrol_scout":
			inst = PATROL_SCOUT_SCENE.instantiate() as Node3D
			enemies_root.add_child(inst)
			inst.global_position = Vector3(float(epos[0]), float(epos[1]), float(epos[2]))
			inst.call("configure_profile", ename, ehp, has_armor, float(edef.get("flank_sign", 1.0)))
			inst.call("initialize_boss", player, boss_armor_mult)
		else:
			inst = BOSS_WARDEN_SCENE.instantiate() as Node3D
			enemies_root.add_child(inst)
			inst.global_position = Vector3(float(epos[0]), float(epos[1]), float(epos[2]))
			inst.call("configure_profile", ename, ehp, has_armor, arch == "boss_cassius")
			inst.call("initialize_boss", player, boss_armor_mult)

		if inst != null:
			_enemies.append(inst)

	player.call("initialize_combat", _enemies, start_force, encounter_id)
	if hud != null and hud.has_method("configure_for_encounter"):
		hud.call("configure_for_encounter", encounter_id, _enemies.size())

	_emit_enemies_status()
	_trigger_opening_barks()


func _trigger_opening_barks() -> void:
	if _encounter_id == "ch3_boss_archivist":
		if bool(GameBlackboard.get_intel("ch3_archivist_protocol_known", false)):
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“重力井、苍穹雷、核契爆破、弱核斩……四种基本力他全都会！等二三阶展开残响护幕，用双力融合阵或『大统一奇点』正面震碎他的面具！”",
				5.6
			)
		else:
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“塔顶星穹下的终局对决……艾琳、卡西乌斯、雷恩、薇拉，把你们的四力借给我，一起打穿这百年的沉默！”",
				5.0
			)
		EventBus.combat_bark_triggered.emit(
			"沉默司铎",
			"archivist",
			"“一百年的孤守终迎回响——来吧，无铭调律者！让我以大统一残响，亲自丈量你手中的四力与羁绊！”",
			4.6
		)
		return

	if _encounter_id == "ch2_boss_calibrator":
		if bool(GameBlackboard.get_intel("ch2_calibrator_protocol_known", false)):
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“三段调谐协议记牢了——一阶用含重渊(G)的法阵镇压超频，二阶用 G+W/S+W 破核契盾，三阶用任意双力融合或大统一同步核心！”",
				5.5
			)
		else:
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“好大一尊黑曜石算盘……四颗元素核都在转！看它当前亮什么颜色，用克制的基本力法阵打断它！”",
				4.8
			)
		EventBus.combat_bark_triggered.emit(
			"四律仲裁者 · 零号",
			"archivist",
			"“【警报：检测到未授权四力调律者。启动一阶曜弧超频——执行校准清除。】”",
			4.0
		)
		return

	if _encounter_id == "ch1_boss_vera":
		if bool(GameBlackboard.get_intel("ch1_vera_weakness_known", false)):
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“星图共振频率记住了——等她二阶段张开『重渊星环护幕』，立刻用『曜弧(E)+蚀变(W) 裂变弧光』或『核契(S)+蚀变(W) 禁忌炼成』撕开它！”",
				5.2
			)
		else:
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“不靠盾牌靠引力场压阵的对手吗……注意脚下紫光重力井，用完美闪避与弹反贴近她！”",
				4.5
			)
		EventBus.combat_bark_triggered.emit(
			"薇拉",
			"vera",
			"“请赐教吧，无铭调律者。若连我的星轨引力都无法驯服，便绝无资格踏入黑曜石尖塔。”",
			4.2
		)
		return

	if _encounter_id == "ch1_bridge_ambush":
		if bool(GameBlackboard.get_intel("ch1_bridge_tactic_known", false)):
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“三个教会巡哨围上来了——用重劈[F]加轻斩[左键]凑出『重渊(G)+曜弧(E) · 磁暴漩涡』把他们拽成一团电翻！[C]可随时切换锁定目标！”",
				5.2
			)
		else:
			EventBus.combat_bark_triggered.emit(
				"兰斯",
				"lance",
				"“前面一个核契重甲，两边还有快剑巡哨……用引力法阵聚怪清场，按[C]可以切换锁定！”",
				4.6
			)
		EventBus.combat_bark_triggered.emit(
			"裁决先遣队长",
			"cassius",
			"“发现无铭调律者！左右翼包抄，别让他展开双律法阵！”",
			3.8
		)
		return

	if bool(GameBlackboard.get_flag("ch0_listened_to_erin", false)) or bool(GameBlackboard.get_intel("boss_warden_weakness_known", false)):
		EventBus.combat_bark_triggered.emit(
			"兰斯",
			"lance",
			"“艾琳那丫头怎么说的来着……重劈[F]攒『重渊(G)』，蚀刺[E]/闪避攒『蚀变(W)』，合在一起就能拆了这身铁壳！”",
			4.6
		)
	elif bool(GameBlackboard.get_flag("ch0_prepared_blade", false)):
		EventBus.combat_bark_triggered.emit(
			"兰斯",
			"lance",
			"“剑上的雷鸣油和沉铁片正热着呢——趁药效没过，先给他来一下狠的！”",
			4.0
		)
	EventBus.combat_bark_triggered.emit(
		"卡西乌斯",
		"cassius",
		"“『核契』在上，赐我不可摧折之壁！束手就擒吧！”",
		3.6
	)


func _on_boss_armor_shattered(by_weakness: bool) -> void:
	if by_weakness and _encounter_id == "ch0_boss_warden":
		EventBus.combat_bark_triggered.emit(
			"兰斯",
			"lance",
			"“还真像酥饼一样裂开了！艾琳那本破笔记，回去得请她喝一顿好的！”",
			4.2
		)
	elif by_weakness and _encounter_id == "ch3_boss_archivist":
		EventBus.combat_bark_triggered.emit(
			"兰斯",
			"lance",
			"“银面具碎了！！司铎，你的百年孤守到此为止——现在，听听我们这一代人的『大统一之声』！”",
			4.8
		)


func _unhandled_input(event: InputEvent) -> void:
	if _combat_ended:
		return
	if event.is_action_pressed("pause_menu"):
		var paused_now := not get_tree().paused
		hud.call("set_pause_visible", paused_now)
	elif event.is_action_pressed("toggle_help"):
		hud.call("toggle_help")


func _process(delta: float) -> void:
	_env_time += delta
	for r_idx in range(_apex_orbit_rings.size()):
		var rnode := _apex_orbit_rings[r_idx]
		if rnode != null and is_instance_valid(rnode):
			var dir := 1.0 if r_idx % 2 == 0 else -1.0
			rnode.rotation.y += delta * (0.22 + float(r_idx) * 0.08) * dir
			rnode.rotation.x += delta * 0.06 * dir
	if _observatory_armillary != null and is_instance_valid(_observatory_armillary):
		_observatory_armillary.rotation.y += delta * 0.14
		_observatory_armillary.rotation.z = sin(_env_time * 0.35) * 0.08
	for h_idx in range(_spire_ceiling_halos.size()):
		var hnode := _spire_ceiling_halos[h_idx]
		if hnode != null and is_instance_valid(hnode):
			var hdir := 1.0 if h_idx % 2 == 0 else -1.0
			hnode.rotation.y += delta * (0.16 + float(h_idx) * 0.09) * hdir

	if _hitstop_timer > 0.0:
		_hitstop_timer -= delta / maxf(Engine.time_scale, 0.05)
		if _hitstop_timer <= 0.0:
			Engine.time_scale = 1.0

	if _combat_ended:
		return

	var alive_count := _count_alive_enemies()
	if alive_count != _last_alive_count:
		_last_alive_count = alive_count
		_emit_enemies_status()

	if _enemies.size() > 0 and alive_count == 0:
		_finish_combat("victory")
	elif float(player.get("hp")) <= 0.0:
		_finish_combat("defeat")


func _count_alive_enemies() -> int:
	var c := 0
	for e in _enemies:
		if e != null and is_instance_valid(e):
			if e.has_method("is_alive"):
				if bool(e.call("is_alive")):
					c += 1
			elif float(e.get("hp")) > 0.0:
				c += 1
	return c


func _emit_enemies_status() -> void:
	var alive := _count_alive_enemies()
	var focus_name := ""
	var focus_node: Variant = player.get("boss_target")
	if focus_node is Node3D and is_instance_valid(focus_node):
		focus_name = String((focus_node as Node3D).get("boss_name"))
	EventBus.enemies_status_changed.emit(alive, _enemies.size(), focus_name)


func _on_hitstop_requested(duration: float, scale_val: float) -> void:
	if _combat_ended:
		return
	Engine.time_scale = clampf(scale_val, 0.1, 1.0)
	_hitstop_timer = maxf(_hitstop_timer, duration)


func _finish_combat(result: String) -> void:
	_combat_ended = true
	Engine.time_scale = 1.0
	AudioManager.set_channeling_hum(false)
	player.set("combat_active", false)
	for e in _enemies:
		if e != null and is_instance_valid(e):
			e.set("combat_active", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var any_armor_broken := false
	for e in _enemies:
		if e != null and is_instance_valid(e) and bool(e.get("broken_by_weakness_circle")):
			any_armor_broken = true

	var outcome := {
		"last_battle_id": _encounter_id,
		"result": result,
		"broken_by_weakness_circle": any_armor_broken,
		"used_grand_unification": bool(player.get("used_grand_unification")),
		"player_hp_ratio": float(player.get("hp")) / maxf(float(player.get("max_hp")), 1.0),
		"circles_cast_count": int(player.get("circles_cast_count")),
		"enemies_defeated": _enemies.size() - _count_alive_enemies(),
	}

	await get_tree().create_timer(1.1).timeout
	EventBus.combat_finished.emit(outcome)
