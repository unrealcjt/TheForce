extends Control
## 自研轻量数据驱动 2D AVG 叙事控制器。
## 解析 JSON 剧本，驱动背景、立绘差分、打字机文本、条件分岔 (branch)、选项分支、Blackboard 写入、档案解锁与 3D 战斗切入。

const CHARS_PER_SEC := 42.0
const SKIP_INTERVAL := 0.085
const MAX_BACKLOG_ENTRIES := 300

@onready var backdrop: Control = $Backdrop
@onready var left_portrait: Control = $PortraitLayer/LeftPortrait
@onready var right_portrait: Control = $PortraitLayer/RightPortrait
@onready var scene_title_label: Label = $TopBar/SceneTitleLabel
@onready var intel_badge_label: Label = $TopBar/IntelBadgeLabel
@onready var codex_btn: Button = $TopBar/CodexButton
@onready var title_btn: Button = $TopBar/TitleButton
@onready var skip_combat_btn: Button = $TopBar/SkipToCombatButton
@onready var toast_panel: PanelContainer = $ToastPanel
@onready var toast_label: Label = $ToastPanel/ToastLabel
@onready var dialogue_panel: PanelContainer = $DialoguePanel
@onready var speaker_label: Label = $DialoguePanel/VBox/SpeakerLabel
@onready var body_label: RichTextLabel = $DialoguePanel/VBox/BodyLabel
@onready var backlog_btn: Button = $DialoguePanel/VBox/FooterRow/BacklogButton
@onready var auto_btn: Button = $DialoguePanel/VBox/FooterRow/AutoButton
@onready var skip_btn: Button = $DialoguePanel/VBox/FooterRow/SkipButton
@onready var mode_status_label: Label = $DialoguePanel/VBox/FooterRow/ModeStatusLabel
@onready var advance_hint: Label = $DialoguePanel/VBox/FooterRow/AdvanceHint
@onready var choice_overlay: CenterContainer = $ChoiceOverlay
@onready var choice_prompt: Label = $ChoiceOverlay/ChoicePanel/ChoiceVBox/ChoicePrompt
@onready var choice_list: VBoxContainer = $ChoiceOverlay/ChoicePanel/ChoiceVBox/ChoiceList
@onready var ending_overlay: CenterContainer = $EndingOverlay
@onready var ending_title: Label = $EndingOverlay/EndingPanel/EndingVBox/EndingTitle
@onready var ending_summary: RichTextLabel = $EndingOverlay/EndingPanel/EndingVBox/EndingSummary
@onready var next_chapter_btn: Button = $EndingOverlay/EndingPanel/EndingVBox/ActionRow/NextChapterButton
@onready var rematch_btn: Button = $EndingOverlay/EndingPanel/EndingVBox/ActionRow/RematchButton
@onready var restart_btn: Button = $EndingOverlay/EndingPanel/EndingVBox/ActionRow/RestartButton
@onready var backlog_overlay: ColorRect = $BacklogOverlay
@onready var backlog_count_label: Label = $BacklogOverlay/Center/BacklogPanel/VBox/HeaderRow/CountLabel
@onready var backlog_close_btn: Button = $BacklogOverlay/Center/BacklogPanel/VBox/HeaderRow/CloseButton
@onready var backlog_scroll: ScrollContainer = $BacklogOverlay/Center/BacklogPanel/VBox/Scroll
@onready var backlog_text: RichTextLabel = $BacklogOverlay/Center/BacklogPanel/VBox/Scroll/LogText

var _story_path: String = ""
var _chapter_id: String = "ch0"
var _story_nodes: Dictionary = {}
var _current_node: Dictionary = {}
var _full_text: String = ""
var _revealed_chars: float = 0.0
var _is_typing: bool = false
var _toast_timer: float = 0.0
var _shake_timer: float = 0.0
var _left_portrait_id: String = ""
var _right_portrait_id: String = ""
var _pending_next_chapter: String = ""

# 经典 AVG 便利功能状态：历史对话回看 / 自动播放 / 快进
var _backlog_entries: Array[Dictionary] = []
var _auto_mode: bool = false
var _auto_timer: float = 0.0
var _skip_mode: bool = false
var _skip_timer: float = 0.0
var _status_pulse: float = 0.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	toast_panel.visible = false
	choice_overlay.visible = false
	ending_overlay.visible = false
	backlog_overlay.visible = false

	codex_btn.pressed.connect(func() -> void: EventBus.codex_open_requested.emit(1))
	backlog_btn.pressed.connect(open_backlog)
	backlog_close_btn.pressed.connect(close_backlog)
	auto_btn.pressed.connect(toggle_auto)
	skip_btn.pressed.connect(toggle_skip)
	title_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		GameBlackboard.save_snapshot()
		EventBus.title_screen_requested.emit()
	)
	skip_combat_btn.pressed.connect(_on_skip_to_combat_pressed)
	next_chapter_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -4.0)
		if not _pending_next_chapter.is_empty():
			EventBus.next_chapter_requested.emit(_pending_next_chapter)
		else:
			EventBus.title_screen_requested.emit()
	)
	rematch_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		EventBus.rematch_combat_requested.emit()
	)
	restart_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		EventBus.title_screen_requested.emit()
	)
	_refresh_intel_badge()
	_sync_mode_buttons()


func start_story(story_path: String, start_node_id: String = "") -> void:
	if not FileAccess.file_exists(story_path):
		push_error("Story file not found: " + story_path)
		return
	var raw := FileAccess.get_file_as_string(story_path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_error("Invalid story JSON: " + story_path)
		return

	_story_path = story_path
	if story_path.contains("ch3_"):
		_chapter_id = "ch3"
	elif story_path.contains("ch2_"):
		_chapter_id = "ch2"
	elif story_path.contains("observatory"):
		_chapter_id = "ch1_finale"
	elif story_path.contains("ch1_"):
		_chapter_id = "ch1"
	else:
		_chapter_id = "ch0"

	var data: Dictionary = parsed
	_story_nodes.clear()
	for node_dict in data.get("nodes", []):
		if node_dict is Dictionary and node_dict.has("id"):
			_story_nodes[String(node_dict["id"])] = node_dict

	if data.has("background"):
		backdrop.call("set_backdrop", String(data["background"]))
	if data.has("title"):
		scene_title_label.text = String(data["title"])

	# 仅在战前剧本显示“跳过直达战斗”调试按钮
	skip_combat_btn.visible = story_path.contains("intro")
	if _chapter_id == "ch3":
		skip_combat_btn.text = "跳过剧情直达塔顶终战（沉默司铎）[测试]"
	elif _chapter_id == "ch2":
		skip_combat_btn.text = "跳过剧情直达校准大厅 Boss 战 [测试]"
	elif _chapter_id == "ch1_finale":
		skip_combat_btn.text = "跳过剧情直达占星台 Boss 战 [测试]"
	elif _chapter_id == "ch1":
		skip_combat_btn.text = "跳过剧情直达铁桥多敌战 [测试]"
	else:
		skip_combat_btn.text = "跳过剧情直达 3D 战斗 [测试]"

	var first_id := start_node_id
	if first_id.is_empty():
		first_id = String(data.get("start_node", ""))
	_show_node(first_id)


func _process(delta: float) -> void:
	_status_pulse += delta
	var modal_blocking := choice_overlay.visible or ending_overlay.visible or backlog_overlay.visible
	var holding_ctrl := Input.is_key_pressed(KEY_CTRL) and not modal_blocking
	var skip_active := (_skip_mode or holding_ctrl) and not modal_blocking

	if _is_typing:
		if skip_active:
			_is_typing = false
			body_label.visible_characters = -1
			advance_hint.text = "点击屏幕 / 空格 继续 ▼"
		else:
			var prev_vis := body_label.visible_characters
			_revealed_chars += delta * CHARS_PER_SEC
			var target_visible := mini(int(_revealed_chars), _full_text.length())
			body_label.visible_characters = target_visible
			if target_visible > prev_vis:
				AudioManager.play_vn_tick()
			if target_visible >= _full_text.length():
				_is_typing = false
				advance_hint.text = "点击屏幕 / 空格 继续 ▼"
				if _auto_mode:
					_auto_timer = clampf(1.05 + float(_full_text.length()) * 0.042, 1.35, 4.3)
	elif not modal_blocking:
		if skip_active:
			_skip_timer -= delta
			if _skip_timer <= 0.0:
				_skip_timer = SKIP_INTERVAL
				_handle_advance()
		elif _auto_mode:
			_auto_timer -= delta
			if _auto_timer <= 0.0:
				_handle_advance()

	if skip_active:
		mode_status_label.text = "▶▶ 快进中..."
		mode_status_label.add_theme_color_override("font_color", Color(1.0, 0.80, 0.36, 0.72 + 0.28 * sin(_status_pulse * 10.0)))
	elif _auto_mode:
		mode_status_label.text = "● 自动播放中"
		mode_status_label.add_theme_color_override("font_color", Color(0.46, 0.96, 0.70, 0.70 + 0.30 * sin(_status_pulse * 4.5)))
	else:
		mode_status_label.text = ""

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_panel.visible = false

	if _shake_timer > 0.0:
		_shake_timer -= delta
		var mag := _shake_timer * 18.0
		position = Vector2(randf_range(-mag, mag), randf_range(-mag, mag))
	elif position != Vector2.ZERO:
		position = Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if backlog_overlay.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE or event.keycode == KEY_L:
				get_viewport().set_input_as_handled()
				close_backlog()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			close_backlog()
		return

	if choice_overlay.visible or ending_overlay.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
			get_viewport().set_input_as_handled()
			open_backlog()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_L:
			get_viewport().set_input_as_handled()
			open_backlog()
			return
		elif event.keycode == KEY_A:
			get_viewport().set_input_as_handled()
			toggle_auto()
			return
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			get_viewport().set_input_as_handled()
			open_backlog()
			return

	var advance := false
	if event.is_action_pressed("vn_advance"):
		advance = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		advance = true

	if advance:
		get_viewport().set_input_as_handled()
		if _skip_mode:
			set_skip_mode(false)
		_handle_advance()


func toggle_auto() -> void:
	set_auto_mode(not _auto_mode)


func set_auto_mode(enabled: bool) -> void:
	_auto_mode = enabled
	if _auto_mode:
		_skip_mode = false
		if not _is_typing:
			_auto_timer = clampf(1.05 + float(_full_text.length()) * 0.042, 1.35, 4.3)
	AudioManager.play_sfx("ui_click", -7.0, 1.15 if enabled else 0.92)
	_sync_mode_buttons()


func toggle_skip() -> void:
	set_skip_mode(not _skip_mode)


func set_skip_mode(enabled: bool) -> void:
	_skip_mode = enabled
	if _skip_mode:
		_auto_mode = false
		_skip_timer = 0.0
	AudioManager.play_sfx("ui_click", -7.0, 1.25 if enabled else 0.90)
	_sync_mode_buttons()


func _sync_mode_buttons() -> void:
	auto_btn.text = "● 自动 [A]" if _auto_mode else "自动 [A]"
	skip_btn.text = "▶▶ 快进" if _skip_mode else "快进 [Ctrl]"


func open_backlog() -> void:
	if backlog_overlay.visible:
		return
	_auto_mode = false
	_skip_mode = false
	_sync_mode_buttons()
	_render_backlog()
	backlog_overlay.visible = true
	AudioManager.play_sfx("ui_click", -6.0)
	call_deferred("_scroll_backlog_to_bottom")


func close_backlog() -> void:
	if not backlog_overlay.visible:
		return
	backlog_overlay.visible = false
	AudioManager.play_sfx("ui_click", -8.0)


func _scroll_backlog_to_bottom() -> void:
	if backlog_scroll != null:
		var vbar := backlog_scroll.get_v_scroll_bar()
		if vbar != null:
			backlog_scroll.scroll_vertical = int(vbar.max_value)


func _append_backlog(entry_type: String, speaker: String, text: String) -> void:
	if text.is_empty():
		return
	_backlog_entries.append({
		"type": entry_type,
		"speaker": speaker,
		"text": text,
	})
	if _backlog_entries.size() > MAX_BACKLOG_ENTRIES:
		_backlog_entries.pop_front()


func _render_backlog() -> void:
	backlog_count_label.text = "共 %d 条记录  " % _backlog_entries.size()
	if _backlog_entries.is_empty():
		backlog_text.text = "[color=#8892a8]暂无历史对话记录。[/color]"
		return
	var lines: PackedStringArray = []
	for item in _backlog_entries:
		var etype := String(item["type"])
		var sp := String(item["speaker"])
		var txt := String(item["text"])
		if etype == "choice":
			lines.append("[b][color=#f6d78a]▶ 你的抉择：[/color][/b][color=#8cf5b4]%s[/color]" % txt)
		elif etype == "narration":
			lines.append("[i][color=#c9c2b2]【演出】%s[/color][/i]" % txt)
		else:
			var hex := _speaker_color(sp).to_html(false)
			lines.append("[b][color=#%s]%s[/color][/b]：%s" % [hex, sp, txt])
		lines.append("")
	backlog_text.text = "\n".join(lines)


func get_backlog_count() -> int:
	return _backlog_entries.size()


func _handle_advance() -> void:
	if _is_typing:
		_is_typing = false
		body_label.visible_characters = -1
		advance_hint.text = "点击屏幕 / 空格 继续 ▼"
		if _auto_mode:
			_auto_timer = clampf(1.05 + float(_full_text.length()) * 0.042, 1.35, 4.3)
		return

	var next_id := String(_current_node.get("next", ""))
	if not next_id.is_empty():
		_show_node(next_id)


func _show_node(node_id: String) -> void:
	if not _story_nodes.has(node_id):
		push_error("Story node not found: " + node_id)
		return
	_current_node = _story_nodes[node_id]

	# 记录可续关进度（非 branch / start_combat 节点）
	var node_type := String(_current_node.get("type", "dialogue"))
	if node_type in ["dialogue", "narration", "choice", "ending"]:
		var loc := String(_current_node.get("location", scene_title_label.text))
		GameBlackboard.update_progress(_chapter_id, _story_path, node_id, loc)

	# 切换背景与舞台标题（匹配差异化章节 BGM）
	if _current_node.has("bg"):
		var bg_id := String(_current_node["bg"])
		backdrop.call("set_backdrop", bg_id)
		if bg_id.contains("apex"):
			AudioManager.set_scene_mood("vn_apex")
		elif bg_id.contains("observatory") or bg_id.contains("spire"):
			AudioManager.set_scene_mood("vn_mystery")
		elif bg_id.contains("bridge"):
			AudioManager.set_scene_mood("vn_bridge")
		elif bg_id.contains("mine"):
			AudioManager.set_scene_mood("vn_mine")
		else:
			AudioManager.set_scene_mood("vn_shop")
	if _current_node.has("location"):
		scene_title_label.text = String(_current_node["location"])
	if _current_node.has("clear_portraits") and bool(_current_node["clear_portraits"]):
		_left_portrait_id = ""
		_right_portrait_id = ""
		left_portrait.call("set_portrait", "", false)
		right_portrait.call("set_portrait", "", false)

	# 演出特效与音效
	if _current_node.has("fx"):
		var fx_name := String(_current_node["fx"])
		backdrop.call("trigger_fx", fx_name)
		if fx_name in ["shake", "four_force_flash", "repulsion_burst", "battle_flash"]:
			_shake_timer = 0.35
		match fx_name:
			"four_force_flash": AudioManager.play_sfx("vn_four_force", -3.0)
			"blade_glow": AudioManager.play_sfx("spell_electric", -6.0)
			"compass_alarm": AudioManager.play_sfx("boss_windup", -5.0, 1.35)
			"repulsion_burst": AudioManager.play_sfx("spell_gravity", -2.0)
			"battle_flash": AudioManager.play_sfx("perfect_parry", -3.0, 0.92)

	# Blackboard 自动写入
	_apply_node_effects(_current_node)

	match node_type:
		"branch":
			_resolve_branch_node(_current_node)
		"narration":
			choice_overlay.visible = false
			ending_overlay.visible = false
			dialogue_panel.visible = true
			speaker_label.text = "【演出】"
			speaker_label.add_theme_color_override("font_color", Color(0.82, 0.76, 0.62))
			_dim_both_portraits()
			var narr_txt := String(_current_node.get("text", ""))
			_append_backlog("narration", "【演出】", narr_txt)
			_start_typewriter(narr_txt, true)
		"dialogue":
			choice_overlay.visible = false
			ending_overlay.visible = false
			dialogue_panel.visible = true
			var speaker := String(_current_node.get("speaker", ""))
			var dlg_txt := String(_current_node.get("text", ""))
			speaker_label.text = speaker
			speaker_label.add_theme_color_override("font_color", _speaker_color(speaker))
			_update_portraits(String(_current_node.get("portrait", "")), String(_current_node.get("side", "left")))
			_append_backlog("dialogue", speaker, dlg_txt)
			_start_typewriter(dlg_txt, false)
		"choice":
			_skip_mode = false
			_sync_mode_buttons()
			dialogue_panel.visible = true
			GameBlackboard.save_snapshot()
			_show_choices(_current_node)
		"start_combat":
			_auto_mode = false
			_skip_mode = false
			_sync_mode_buttons()
			dialogue_panel.visible = false
			choice_overlay.visible = false
			GameBlackboard.save_snapshot()
			var encounter_id := String(_current_node.get("encounter_id", "ch0_boss_warden"))
			var routing := {
				"aftermath_story": String(_current_node.get("aftermath_story", "")),
				"banner": String(_current_node.get("banner", "")),
				"on_victory_weakness": String(_current_node.get("on_victory_weakness", "n4a_1")),
				"on_victory_normal": String(_current_node.get("on_victory_normal", "n4b_1")),
				"on_defeat": String(_current_node.get("on_defeat", "n4c_1")),
				"banner_victory_weakness": String(_current_node.get("banner_victory_weakness", "结局 A · 裂痕初现")),
				"banner_victory_normal": String(_current_node.get("banner_victory_normal", "战后收束")),
				"banner_defeat": String(_current_node.get("banner_defeat", "战后收束 · 突围")),
			}
			EventBus.combat_requested.emit(encounter_id, routing)
		"ending":
			_auto_mode = false
			_skip_mode = false
			_sync_mode_buttons()
			dialogue_panel.visible = false
			choice_overlay.visible = false
			GameBlackboard.save_snapshot()
			_show_ending(_current_node)


func _resolve_branch_node(node_dict: Dictionary) -> void:
	for br_var in node_dict.get("branches", []):
		if not (br_var is Dictionary):
			continue
		var br: Dictionary = br_var
		if bool(br.get("default", false)):
			var def_next := String(br.get("next", ""))
			if not def_next.is_empty():
				_show_node(def_next)
			return
		var cond: Dictionary = br.get("condition", {})
		if GameBlackboard.evaluate_condition(cond):
			var next_id := String(br.get("next", ""))
			if not next_id.is_empty():
				_show_node(next_id)
			return
	var fallback := String(node_dict.get("next", ""))
	if not fallback.is_empty():
		_show_node(fallback)


func _start_typewriter(text: String, is_narration: bool) -> void:
	_full_text = text
	_revealed_chars = 0.0
	_is_typing = true
	body_label.text = ("[i][color=#d5cfbe]%s[/color][/i]" % text) if is_narration else text
	body_label.visible_characters = 0
	advance_hint.text = "点击加速显示..."


func _update_portraits(portrait_id: String, side: String) -> void:
	if portrait_id.is_empty():
		_dim_both_portraits()
		return
	if side == "right":
		_right_portrait_id = portrait_id
		right_portrait.call("set_portrait", _right_portrait_id, true)
		left_portrait.call("set_portrait", _left_portrait_id, false)
	else:
		_left_portrait_id = portrait_id
		left_portrait.call("set_portrait", _left_portrait_id, true)
		right_portrait.call("set_portrait", _right_portrait_id, false)


func _dim_both_portraits() -> void:
	left_portrait.call("set_portrait", _left_portrait_id, false)
	right_portrait.call("set_portrait", _right_portrait_id, false)


func _show_choices(node_dict: Dictionary) -> void:
	choice_overlay.visible = true
	choice_prompt.text = String(node_dict.get("prompt", "做出你的选择"))
	for child in choice_list.get_children():
		child.queue_free()

	for opt_variant in node_dict.get("options", []):
		if not (opt_variant is Dictionary):
			continue
		var opt: Dictionary = opt_variant
		if opt.has("condition") and not GameBlackboard.evaluate_condition(opt["condition"]):
			continue
		var btn := Button.new()
		btn.text = String(opt.get("text", "..."))
		btn.custom_minimum_size = Vector2(720, 56)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", -5.0)
			choice_overlay.visible = false
			_append_backlog("choice", "你的抉择", String(opt.get("text", "...")))
			_apply_node_effects(opt)
			var next_id := String(opt.get("next", ""))
			if not next_id.is_empty():
				_show_node(next_id)
		)
		choice_list.add_child(btn)


func _apply_node_effects(entry: Dictionary) -> void:
	if entry.has("set_flags") and entry["set_flags"] is Dictionary:
		for k in entry["set_flags"].keys():
			GameBlackboard.set_flag(String(k), entry["set_flags"][k])
	if entry.has("set_intel") and entry["set_intel"] is Dictionary:
		for k in entry["set_intel"].keys():
			GameBlackboard.set_intel(String(k), entry["set_intel"][k])
	if entry.has("set_modifiers") and entry["set_modifiers"] is Dictionary:
		for k in entry["set_modifiers"].keys():
			GameBlackboard.apply_modifier(String(k), entry["set_modifiers"][k])
	if entry.has("unlock_archives") and entry["unlock_archives"] is Array:
		for aid in entry["unlock_archives"]:
			GameBlackboard.unlock_archive(String(aid))
	if entry.has("add_affinity") and entry["add_affinity"] is Dictionary:
		for cid in entry["add_affinity"].keys():
			GameBlackboard.add_affinity(String(cid), int(entry["add_affinity"][cid]))
	if entry.has("record_ending"):
		GameBlackboard.record_ending(String(entry["record_ending"]))
	if entry.has("toast"):
		_show_toast(String(entry["toast"]))
	_refresh_intel_badge()


func _show_toast(msg: String) -> void:
	toast_label.text = msg
	toast_panel.visible = true
	_toast_timer = 4.2
	AudioManager.play_sfx("vn_toast", -5.0)


func _refresh_intel_badge() -> void:
	var tags: PackedStringArray = []
	if bool(GameBlackboard.get_intel("boss_warden_weakness_known", false)):
		tags.append("圣甲弱点(G+W)")
	if bool(GameBlackboard.get_intel("ch1_bridge_tactic_known", false)):
		tags.append("群控战术(G+E)")
	if bool(GameBlackboard.get_intel("ch1_vera_weakness_known", false)):
		tags.append("星环破幕(E+W/S+W)")
	if bool(GameBlackboard.get_intel("ch2_calibrator_protocol_known", false)):
		tags.append("三阶校准协议")
	if bool(GameBlackboard.get_intel("ch3_archivist_protocol_known", false)):
		tags.append("终局大统一协议")
	var start_f: Dictionary = GameBlackboard.get_modifier("player_start_force", {})
	var start_sum := float(start_f.get("G", 0)) + float(start_f.get("E", 0)) + float(start_f.get("S", 0)) + float(start_f.get("W", 0))
	if start_sum > 0.0:
		tags.append("开局法池+%d" % int(start_sum))
	if float(GameBlackboard.get_modifier("boss_start_armor_multiplier", 1.0)) < 0.99:
		tags.append("对手圣甲-15%")
	intel_badge_label.text = "联动状态：" + (" | ".join(tags) if tags.size() > 0 else "暂无战前修正")


func _show_ending(node_dict: Dictionary) -> void:
	ending_overlay.visible = true
	ending_title.text = String(node_dict.get("title", "章节完"))
	var summary := String(node_dict.get("summary", ""))
	var is_grand_finale := node_dict.has("ending_id")
	var bb_lines: PackedStringArray = []
	bb_lines.append(summary)
	bb_lines.append("")

	if is_grand_finale:
		var eid := String(node_dict.get("ending_id", ""))
		var badge_meta: Dictionary = GameBlackboard.ENDING_BADGES.get(eid, {})
		var badge_title := String(badge_meta.get("title", eid))
		bb_lines.append("[color=#f8d478]═══ 全剧通关结算统计（Grand Finale Record） ═══[/color]")
		bb_lines.append("• 本次达成终局徽章：[b][color=#6ef0a0]%s[/color][/b]（已收集结局：%d / %d）" % [
			badge_title,
			GameBlackboard.unlocked_endings.size(),
			GameBlackboard.ENDING_BADGES.size()
		])
		bb_lines.append("• 累计展开炼金魔法阵：%d 次  |  已实证四力阵型：%d / 11  |  已解锁世界档案：%d / %d" % [
			maxi(GameBlackboard.total_circles_cast, int(GameBlackboard.battle_outcomes.get("circles_cast_count", 0))),
			GameBlackboard.discovered_formations.size(),
			GameBlackboard.unlocked_archives.size(),
			GameBlackboard.ARCHIVE_CATALOG.size()
		])
		bb_lines.append("• 终局同伴信赖度：艾琳 %d  |  卡西乌斯 %d  |  雷恩 %d  |  薇拉 %d（总计 %d）" % [
			int(GameBlackboard.character_affinity.get("erin", 0)),
			int(GameBlackboard.character_affinity.get("cassius", 0)),
			int(GameBlackboard.character_affinity.get("rhein", 0)),
			int(GameBlackboard.character_affinity.get("vera", 0)),
			GameBlackboard.get_total_affinity()
		])
		bb_lines.append("• 终战大统一奇点 / 银面校准：%s  |  累计通关周目：%d" % [
			"是（完美校准震碎银面具）" if bool(GameBlackboard.get_flag("ch3_perfect_calibration", false)) else ("曾展开大统一奇点" if bool(GameBlackboard.battle_outcomes.get("used_grand_unification", false)) else "常规压制通关"),
			maxi(1, GameBlackboard.playthrough_count)
		])
	else:
		bb_lines.append("[color=#9cd2ff]— 本章联动记录（GameBlackboard）—[/color]")
		bb_lines.append("• 最近战斗结果：%s（展开炼金魔法阵 %d 次）" % [
			String(GameBlackboard.battle_outcomes.get("result", "未知")),
			int(GameBlackboard.battle_outcomes.get("circles_cast_count", 0))
		])
		bb_lines.append("• 已实证四力阵型：%d / 11  |  已解锁世界档案：%d / %d" % [
			GameBlackboard.discovered_formations.size(),
			GameBlackboard.unlocked_archives.size(),
			GameBlackboard.ARCHIVE_CATALOG.size()
		])
		if _chapter_id == "ch0":
			bb_lines.append("• 弱点破甲瓦解圣甲：%s" % ("是（已解锁真结局档案《圣甲下的刻度》）" if bool(GameBlackboard.battle_outcomes.get("broken_by_weakness_circle", false)) else "否"))
		elif _chapter_id == "ch1":
			bb_lines.append("• 第一幕新同行者：%s" % ("雷恩（炼金工坊首席电磁剑士）" if bool(GameBlackboard.get_flag("ch1_met_rhein", false)) else "未结识"))
		elif _chapter_id == "ch1_finale":
			bb_lines.append("• 破除薇拉星环护幕：%s" % ("是（黑曜石尖塔百年钟鸣已响起！）" if bool(GameBlackboard.battle_outcomes.get("broken_by_weakness_circle", false)) else "否"))
		elif _chapter_id == "ch2":
			bb_lines.append("• 三阶核心校准同步：%s" % ("是（沉默司铎亲临召唤 · 解锁终盘档案）" if bool(GameBlackboard.battle_outcomes.get("broken_by_weakness_circle", false)) else "常规压制通过"))
		else:
			bb_lines.append("• 终局协议状态：艾琳已将全部四力校准方案常驻至 HUD，随时可重战沉默司铎！")
	ending_summary.text = "\n".join(bb_lines)

	var default_next := ""
	if _chapter_id == "ch0":
		default_next = "ch1"
	elif _chapter_id == "ch1":
		default_next = "ch1_finale"
	elif _chapter_id == "ch1_finale":
		default_next = "ch2"
	elif _chapter_id == "ch2":
		default_next = "ch3"
	elif is_grand_finale:
		default_next = "ng_plus"
	_pending_next_chapter = String(node_dict.get("next_chapter", default_next))
	if _pending_next_chapter == "ch1":
		next_chapter_btn.visible = true
		next_chapter_btn.text = "推进至第一幕《失准的罗盘》 ▶"
		rematch_btn.text = "回到矿坑 · 再战卡西乌斯"
	elif _pending_next_chapter == "ch1_finale":
		next_chapter_btn.visible = true
		next_chapter_btn.text = "推进至第一幕终章《王都占星院》 ▶"
		rematch_btn.text = "重返锈蚀铁桥 · 再战巡逻队"
	elif _pending_next_chapter == "ch2":
		next_chapter_btn.visible = true
		next_chapter_btn.text = "踏入第二幕《黑曜石试炼》 ▶"
		rematch_btn.text = "重返占星院观测台 · 再战薇拉"
	elif _pending_next_chapter == "ch3":
		next_chapter_btn.visible = true
		next_chapter_btn.text = "登上第三幕终章《大统一之声》 ▶"
		rematch_btn.text = "重返校准大厅 · 再战仲裁者零号"
	elif _pending_next_chapter == "ng_plus":
		next_chapter_btn.visible = true
		next_chapter_btn.text = "开启多周目 NG+（保留图鉴与档案） ▶"
		rematch_btn.text = "重返塔顶核心 · 再战沉默司铎"
	else:
		next_chapter_btn.visible = false
		if _chapter_id == "ch3":
			rematch_btn.text = "重返塔顶核心 · 再战沉默司铎"
		elif _chapter_id == "ch2":
			rematch_btn.text = "重返校准大厅 · 再战仲裁者零号"
		else:
			rematch_btn.text = "重战本场战斗"


func _speaker_color(speaker: String) -> Color:
	if speaker.contains("兰斯"):
		return Color(0.45, 0.80, 1.0)
	if speaker.contains("艾琳"):
		return Color(0.42, 0.95, 0.65)
	if speaker.contains("卡西乌斯"):
		return Color(1.0, 0.48, 0.36)
	if speaker.contains("雷恩"):
		return Color(1.0, 0.80, 0.34)
	if speaker.contains("薇拉"):
		return Color(0.80, 0.56, 1.0)
	if speaker.contains("司铎") or speaker.contains("仲裁者"):
		return Color(0.76, 0.92, 1.0)
	return Color(0.92, 0.88, 0.80)


func _on_skip_to_combat_pressed() -> void:
	if _chapter_id == "ch3":
		var routing_c3 := {
			"aftermath_story": SceneRouter.STORY_CH3_AFTERMATH_PATH,
			"banner": "第三幕最终决战 · 沉默司铎（大统一残响）",
			"on_victory_weakness": "c3a_sync_1",
			"on_victory_normal": "c3a_win_1",
			"on_defeat": "c3a_defeat_1",
			"banner_victory_weakness": "终章 · 银面碎裂与大统一之声",
			"banner_victory_normal": "终章 · 百年残响落幕",
			"banner_defeat": "塔顶边缘 · 四力屏障暂退",
		}
		EventBus.combat_requested.emit("ch3_boss_archivist", routing_c3)
	elif _chapter_id == "ch2":
		var routing_c2 := {
			"aftermath_story": SceneRouter.STORY_CH2_AFTERMATH_PATH,
			"banner": "黑曜石尖塔校准大厅 · 四律仲裁者·零号",
			"on_victory_weakness": "c2a_sync_1",
			"on_victory_normal": "c2a_win_1",
			"on_defeat": "c2a_defeat_1",
			"banner_victory_weakness": "第二幕真结局 · 沉默司铎现身",
			"banner_victory_normal": "第二幕终章 · 强行突破核心",
			"banner_defeat": "校准大厅 · 退守壁炉休整",
		}
		EventBus.combat_requested.emit("ch2_boss_calibrator", routing_c2)
	elif _chapter_id == "ch1_finale":
		var routing_f := {
			"aftermath_story": SceneRouter.STORY_CH1_FINALE_AFTERMATH_PATH,
			"banner": "王都占星院观测台 · 星轨引力试炼（薇拉）",
			"on_victory_weakness": "c1fa_sync_1",
			"on_victory_normal": "c1fa_win_1",
			"on_defeat": "c1fa_defeat_1",
			"banner_victory_weakness": "第一幕真结局 · 尖塔百年钟鸣",
			"banner_victory_normal": "第一幕终章 · 观测长的认可",
			"banner_defeat": "星轨试炼 · 暂歇复盘",
		}
		EventBus.combat_requested.emit("ch1_boss_vera", routing_f)
	elif _chapter_id == "ch1":
		var routing_ch1 := {
			"aftermath_story": SceneRouter.STORY_CH1_AFTERMATH_PATH,
			"banner": "灰岩镇锈蚀铁桥 · 迎战教会先遣巡逻队",
			"on_victory_weakness": "c1a_win_1",
			"on_victory_normal": "c1a_win_1",
			"on_defeat": "c1a_retreat_1",
			"banner_victory_normal": "铁桥突围 · 电磁剑士现身",
			"banner_defeat": "河道脱身 · 意外援手",
		}
		EventBus.combat_requested.emit("ch1_bridge_ambush", routing_ch1)
	else:
		var routing := {
			"aftermath_story": SceneRouter.STORY_AFTERMATH_PATH,
			"banner": "北坡旧矿坑 · 对阵见习圣骑士卡西乌斯",
			"on_victory_weakness": "n4a_1",
			"on_victory_normal": "n4b_1",
			"on_defeat": "n4c_1",
			"banner_victory_weakness": "结局 A · 裂痕初现",
			"banner_victory_normal": "结局 B · 利刃立威",
			"banner_defeat": "结局 C · 夜雨脱身",
		}
		EventBus.combat_requested.emit("ch0_boss_warden", routing)
