extends Node
## 标题界面、2D AVG 剧情与 3D 魔武战斗的场景流转中枢，同时负责在运行时确保完整 InputMap 可用。

const TITLE_SCENE_PATH := "res://scenes/ui/title_screen.tscn"
const VN_SCENE_PATH := "res://scenes/vn/vn_scene.tscn"
const COMBAT_SCENE_PATH := "res://scenes/combat/combat_arena.tscn"
const STORY_INTRO_PATH := "res://data/stories/ch0_intro.json"
const STORY_AFTERMATH_PATH := "res://data/stories/ch0_aftermath.json"
const STORY_CH1_INTRO_PATH := "res://data/stories/ch1_compass_intro.json"
const STORY_CH1_AFTERMATH_PATH := "res://data/stories/ch1_compass_aftermath.json"
const STORY_CH1_FINALE_INTRO_PATH := "res://data/stories/ch1_observatory_intro.json"
const STORY_CH1_FINALE_AFTERMATH_PATH := "res://data/stories/ch1_observatory_aftermath.json"
const STORY_CH2_INTRO_PATH := "res://data/stories/ch2_spire_intro.json"
const STORY_CH2_AFTERMATH_PATH := "res://data/stories/ch2_spire_aftermath.json"
const STORY_CH3_INTRO_PATH := "res://data/stories/ch3_apex_intro.json"
const STORY_CH3_AFTERMATH_PATH := "res://data/stories/ch3_apex_aftermath.json"

var _stage_root: Node = null
var _fade_rect: ColorRect = null
var _transition_label: Label = null
var _current_scene: Node = null
var _is_transitioning := false


func _ready() -> void:
	_ensure_input_map()
	EventBus.combat_requested.connect(_on_combat_requested)
	EventBus.combat_finished.connect(_on_combat_finished)
	EventBus.restart_prologue_requested.connect(_on_restart_prologue_requested)
	EventBus.new_game_plus_requested.connect(start_new_game_plus)
	EventBus.rematch_combat_requested.connect(_on_rematch_combat_requested)
	EventBus.title_screen_requested.connect(show_title_screen)
	EventBus.next_chapter_requested.connect(_on_next_chapter_requested)


func register_host(stage_root: Node, fade_rect: ColorRect, transition_label: Label) -> void:
	_stage_root = stage_root
	_fade_rect = fade_rect
	_transition_label = transition_label
	if _fade_rect != null:
		_fade_rect.color.a = 0.0
		_fade_rect.visible = false


func show_title_screen() -> void:
	if _is_transitioning:
		return
	get_tree().paused = false
	Engine.time_scale = 1.0
	AudioManager.set_channeling_hum(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.set_scene_mood("title")
	await _transition_to_scene(TITLE_SCENE_PATH, "", Callable())


func start_prologue() -> void:
	var keep_codex := GameBlackboard.playthrough_count > 0
	GameBlackboard.reset_prologue(keep_codex)
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_INTRO_PATH, "n1_1", "序章 · 灰岩镇的异常委托")


func start_new_game_plus() -> void:
	GameBlackboard.start_new_game_plus()
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_INTRO_PATH, "n1_1", "多周目 (NG+) · 序章 灰岩镇的异常委托")


func start_act1(from_prologue: bool = true) -> void:
	GameBlackboard.prepare_act1_transition(from_prologue)
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_CH1_INTRO_PATH, "c1_entry", "第一幕 · 失准的罗盘")


func start_act1_finale(from_part1: bool = true) -> void:
	GameBlackboard.prepare_act1_finale_transition(from_part1)
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_CH1_FINALE_INTRO_PATH, "c1f_entry", "第一幕终章 · 王都占星院")


func start_act2(from_act1: bool = true) -> void:
	GameBlackboard.prepare_act2_transition(from_act1)
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_CH2_INTRO_PATH, "c2_entry", "第二幕 · 黑曜石试炼")


func start_act3(from_act2: bool = true) -> void:
	GameBlackboard.prepare_act3_transition(from_act2)
	GameBlackboard.save_snapshot()
	load_vn_story(STORY_CH3_INTRO_PATH, "c3_entry", "第三幕终章 · 大统一之声")


func continue_from_save() -> bool:
	if not GameBlackboard.load_snapshot():
		return false
	var story_path := String(GameBlackboard.progress.get("story_path", STORY_INTRO_PATH))
	var node_id := String(GameBlackboard.progress.get("node_id", ""))
	var banner := String(GameBlackboard.progress.get("location_label", "继续旅程"))
	if not FileAccess.file_exists(story_path):
		story_path = STORY_INTRO_PATH
		node_id = "n1_1"
	load_vn_story(story_path, node_id, banner)
	return true


func load_vn_story(story_path: String, start_node_id: String = "", banner_text: String = "") -> void:
	if _is_transitioning:
		return
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _transition_to_scene(VN_SCENE_PATH, banner_text, func(scene: Node) -> void:
		if scene.has_method("start_story"):
			scene.call("start_story", story_path, start_node_id)
	)


func load_combat(encounter_id: String, banner_text: String = "北坡旧矿坑 · 初试魔武法阵") -> void:
	if _is_transitioning:
		return
	get_tree().paused = false
	await _transition_to_scene(COMBAT_SCENE_PATH, banner_text, func(scene: Node) -> void:
		if scene.has_method("start_encounter"):
			scene.call("start_encounter", encounter_id)
	)


func _on_combat_requested(encounter_id: String, routing: Dictionary) -> void:
	GameBlackboard.pending_combat_routing = routing.duplicate(true)
	var banner := String(routing.get("banner", ""))
	if banner.is_empty():
		if encounter_id == "ch3_boss_archivist":
			banner = "第三幕最终决战 · 沉默司铎（大统一残响）"
		elif encounter_id == "ch2_boss_calibrator":
			banner = "黑曜石尖塔校准大厅 · 四律仲裁者·零号"
		elif encounter_id == "ch1_boss_vera":
			banner = "王都占星院观测台 · 星轨引力试炼（薇拉）"
		elif encounter_id == "ch1_bridge_ambush":
			banner = "灰岩镇锈蚀铁桥 · 迎战教会先遣巡逻队"
		else:
			banner = "北坡旧矿坑 · 对阵见习圣骑士卡西乌斯"
	load_combat(encounter_id, banner)


func _on_combat_finished(outcome: Dictionary) -> void:
	GameBlackboard.record_battle_outcome(outcome)
	GameBlackboard.save_snapshot()

	var routing: Dictionary = GameBlackboard.pending_combat_routing
	var result := String(outcome.get("result", "defeat"))
	var broken := bool(outcome.get("broken_by_weakness_circle", false))
	var encounter_id := String(outcome.get("last_battle_id", "ch0_boss_warden"))

	var aftermath_story := String(routing.get("aftermath_story", ""))
	if aftermath_story.is_empty():
		if encounter_id == "ch3_boss_archivist":
			aftermath_story = STORY_CH3_AFTERMATH_PATH
		elif encounter_id == "ch2_boss_calibrator":
			aftermath_story = STORY_CH2_AFTERMATH_PATH
		elif encounter_id == "ch1_boss_vera":
			aftermath_story = STORY_CH1_FINALE_AFTERMATH_PATH
		elif encounter_id.begins_with("ch1_"):
			aftermath_story = STORY_CH1_AFTERMATH_PATH
		else:
			aftermath_story = STORY_AFTERMATH_PATH

	var target_node := ""
	var banner := ""
	if result == "victory" and broken and routing.has("on_victory_weakness"):
		target_node = String(routing.get("on_victory_weakness", "n4a_1"))
		banner = String(routing.get("banner_victory_weakness", "结局 A · 裂痕初现"))
	elif result == "victory":
		target_node = String(routing.get("on_victory_normal", "n4b_1"))
		banner = String(routing.get("banner_victory_normal", "战后收束 · 凯旋"))
	else:
		target_node = String(routing.get("on_defeat", "n4c_1"))
		banner = String(routing.get("banner_defeat", "战后收束 · 突围撤退"))

	load_vn_story(aftermath_story, target_node, banner)


func _on_restart_prologue_requested() -> void:
	start_prologue()


func _on_next_chapter_requested(chapter_id: String) -> void:
	if chapter_id == "ch1":
		start_act1(true)
	elif chapter_id == "ch1_finale":
		start_act1_finale(true)
	elif chapter_id == "ch2":
		start_act2(true)
	elif chapter_id == "ch3":
		start_act3(true)
	elif chapter_id == "ng_plus":
		start_new_game_plus()
	else:
		show_title_screen()


func _on_rematch_combat_requested() -> void:
	var encounter_id := String(GameBlackboard.battle_outcomes.get("last_battle_id", "ch0_boss_warden"))
	if encounter_id.is_empty():
		encounter_id = "ch0_boss_warden"
	if GameBlackboard.pending_combat_routing.is_empty():
		if encounter_id == "ch3_boss_archivist":
			GameBlackboard.pending_combat_routing = {
				"aftermath_story": STORY_CH3_AFTERMATH_PATH,
				"on_victory_weakness": "c3a_sync_1",
				"on_victory_normal": "c3a_win_1",
				"on_defeat": "c3a_defeat_1",
				"banner_victory_weakness": "终章 · 银面碎裂与大统一之声",
				"banner_victory_normal": "终章 · 百年残响落幕",
				"banner_defeat": "塔顶边缘 · 四力屏障暂退",
			}
		elif encounter_id == "ch2_boss_calibrator":
			GameBlackboard.pending_combat_routing = {
				"aftermath_story": STORY_CH2_AFTERMATH_PATH,
				"on_victory_weakness": "c2a_sync_1",
				"on_victory_normal": "c2a_win_1",
				"on_defeat": "c2a_defeat_1",
				"banner_victory_weakness": "第二幕真结局 · 沉默司铎现身",
				"banner_victory_normal": "第二幕终章 · 强行突破核心",
				"banner_defeat": "校准大厅 · 退守壁炉休整",
			}
		elif encounter_id == "ch1_boss_vera":
			GameBlackboard.pending_combat_routing = {
				"aftermath_story": STORY_CH1_FINALE_AFTERMATH_PATH,
				"on_victory_weakness": "c1fa_sync_1",
				"on_victory_normal": "c1fa_win_1",
				"on_defeat": "c1fa_defeat_1",
				"banner_victory_weakness": "第一幕真结局 · 尖塔百年钟鸣",
				"banner_victory_normal": "第一幕终章 · 观测长的认可",
				"banner_defeat": "星轨试炼 · 暂歇复盘",
			}
		elif encounter_id == "ch1_bridge_ambush":
			GameBlackboard.pending_combat_routing = {
				"aftermath_story": STORY_CH1_AFTERMATH_PATH,
				"on_victory_weakness": "c1a_win_1",
				"on_victory_normal": "c1a_win_1",
				"on_defeat": "c1a_retreat_1",
				"banner_victory_normal": "铁桥突围 · 电磁剑士现身",
				"banner_defeat": "河道脱身 · 意外援手",
			}
		else:
			GameBlackboard.pending_combat_routing = {
				"aftermath_story": STORY_AFTERMATH_PATH,
				"on_victory_weakness": "n4a_1",
				"on_victory_normal": "n4b_1",
				"on_defeat": "n4c_1",
				"banner_victory_weakness": "结局 A · 裂痕初现",
				"banner_victory_normal": "结局 B · 利刃立威",
				"banner_defeat": "结局 C · 夜雨脱身",
			}
	var banner := "重返北坡矿坑 · 再战卡西乌斯"
	if encounter_id == "ch3_boss_archivist":
		banner = "重返塔顶大统一核心 · 再战沉默司铎"
	elif encounter_id == "ch2_boss_calibrator":
		banner = "重返校准大厅 · 再战四律仲裁者·零号"
	elif encounter_id == "ch1_boss_vera":
		banner = "重返占星院观测台 · 再战薇拉"
	elif encounter_id == "ch1_bridge_ambush":
		banner = "重返锈蚀铁桥 · 再战先遣巡逻队"
	load_combat(encounter_id, banner)


func _transition_to_scene(scene_path: String, banner_text: String, on_ready_callback: Callable) -> void:
	if _stage_root == null:
		push_error("SceneRouter host not registered!")
		return
	_is_transitioning = true

	if _fade_rect != null:
		_fade_rect.visible = true
		if _transition_label != null:
			_transition_label.text = banner_text
		var tw_in := create_tween()
		tw_in.tween_property(_fade_rect, "color:a", 1.0, 0.30)
		await tw_in.finished

	if _current_scene != null and is_instance_valid(_current_scene):
		_current_scene.queue_free()
		await get_tree().process_frame

	var packed: PackedScene = load(scene_path)
	if packed == null:
		push_error("Failed to load scene: " + scene_path)
		_is_transitioning = false
		return

	_current_scene = packed.instantiate()
	_stage_root.add_child(_current_scene)
	if on_ready_callback.is_valid():
		on_ready_callback.call(_current_scene)

	if not banner_text.is_empty():
		await get_tree().create_timer(0.30).timeout

	if _fade_rect != null:
		var tw_out := create_tween()
		tw_out.tween_property(_fade_rect, "color:a", 0.0, 0.40)
		await tw_out.finished
		_fade_rect.visible = false

	_is_transitioning = false


func _ensure_input_map() -> void:
	_bind_key("move_forward", KEY_W)
	_bind_key("move_back", KEY_S)
	_bind_key("move_left", KEY_A)
	_bind_key("move_right", KEY_D)
	_bind_key("jump", KEY_SPACE)
	_bind_key("dodge", KEY_SHIFT)
	_bind_mouse("light_attack", MOUSE_BUTTON_LEFT)
	_bind_key("heavy_attack", KEY_F)
	_bind_key("decay_thrust", KEY_E)
	_bind_mouse("parry", MOUSE_BUTTON_RIGHT)
	_bind_key("channel_force", KEY_Q)
	_bind_key("cast_circle", KEY_R)
	_bind_key("lock_on", KEY_TAB)
	_bind_mouse("lock_on", MOUSE_BUTTON_MIDDLE)
	_bind_key("switch_target", KEY_C)
	_bind_key("select_g", KEY_1)
	_bind_key("select_e", KEY_2)
	_bind_key("select_s", KEY_3)
	_bind_key("select_w", KEY_4)
	_bind_key("toggle_help", KEY_H)
	_bind_key("pause_menu", KEY_ESCAPE)
	_bind_key("vn_advance", KEY_SPACE)
	_bind_key("vn_advance", KEY_ENTER)


func _bind_key(action: StringName, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and ev.physical_keycode == keycode:
			return
	var k := InputEventKey.new()
	k.physical_keycode = keycode
	InputMap.action_add_event(action, k)


func _bind_mouse(action: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for ev in InputMap.action_get_events(action):
		if ev is InputEventMouseButton and ev.button_index == button:
			return
	var m := InputEventMouseButton.new()
	m.button_index = button
	InputMap.action_add_event(action, m)
