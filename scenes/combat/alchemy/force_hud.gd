extends CanvasLayer
## 3D 魔武战斗 HUD：管理 Boss/多敌目标血条与 2D 情报弱点提示、主角血耐条、四力法池、战斗语音字幕、法典与音量暂停菜单。

@onready var boss_name_label: Label = $Root/TopBossBox/BossNameRow/BossNameLabel
@onready var enemy_count_badge: Label = $Root/TopBossBox/BossNameRow/EnemyCountBadge
@onready var boss_armor_badge: Label = $Root/TopBossBox/BossNameRow/ArmorBadge
@onready var boss_hp_bar: ProgressBar = $Root/TopBossBox/BossHPBar
@onready var intel_hint_label: Label = $Root/TopBossBox/IntelHintLabel

@onready var player_hp_bar: ProgressBar = $Root/BottomLeftVitals/HPBar
@onready var player_stamina_bar: ProgressBar = $Root/BottomLeftVitals/StaminaBar
@onready var lock_status_label: Label = $Root/BottomLeftVitals/LockStatusLabel

@onready var vessel_bar: Control = $Root/BottomRightAlchemy/VesselBar
@onready var vessel_header: Label = $Root/BottomRightAlchemy/VesselHeader
@onready var element_row_label: Label = $Root/BottomRightAlchemy/ElementRowLabel
@onready var preview_label: Label = $Root/BottomRightAlchemy/PreviewLabel

@onready var bark_panel: PanelContainer = $Root/BarkPanel
@onready var bark_speaker: Label = $Root/BarkPanel/BarkVBox/BarkSpeaker
@onready var bark_text: Label = $Root/BarkPanel/BarkVBox/BarkText

@onready var help_panel: PanelContainer = $Root/HelpPanel
@onready var pause_overlay: CenterContainer = $Root/PauseOverlay
@onready var resume_btn: Button = $Root/PauseOverlay/PausePanel/VBox/ResumeButton
@onready var codex_btn: Button = $Root/PauseOverlay/PausePanel/VBox/CodexButton
@onready var rematch_btn: Button = $Root/PauseOverlay/PausePanel/VBox/RematchButton
@onready var volume_slider: HSlider = $Root/PauseOverlay/PausePanel/VBox/VolumeRow/VolumeSlider
@onready var mute_btn: Button = $Root/PauseOverlay/PausePanel/VBox/VolumeRow/MuteButton
@onready var bgm_slider: HSlider = $Root/PauseOverlay/PausePanel/VBox/BgmRow/BgmSlider
@onready var sfx_slider: HSlider = $Root/PauseOverlay/PausePanel/VBox/SfxRow/SfxSlider
@onready var quality_btn: Button = $Root/PauseOverlay/PausePanel/VBox/QualityRow/QualityButton
@onready var restart_btn: Button = $Root/PauseOverlay/PausePanel/VBox/RestartButton

const GRAPHICS_CONFIG_PATH := "user://theforce_graphics.json"
const QUALITY_ORDER := ["balanced", "high", "ultra"]
const QUALITY_DESC := {
	"balanced": "性能平衡（SSAO + 深度雾 · 流畅优先）",
	"high": "高画质（SSAO/SSIL/SSR/体积雾 · 推荐）",
	"ultra": "极致电影（全特效 + 48步镜面反射）",
}

var _encounter_id: String = "ch0_boss_warden"
var _total_enemies: int = 1
var _bark_timer: float = 0.0
var _bark_queue: Array[Dictionary] = []
var _quality_preset: String = "high"


func _ready() -> void:
	bark_panel.visible = false
	pause_overlay.visible = false

	EventBus.player_vitals_changed.connect(_on_player_vitals)
	EventBus.force_vessel_changed.connect(_on_force_vessel_changed)
	EventBus.boss_vitals_changed.connect(_on_boss_vitals)
	EventBus.enemies_status_changed.connect(_on_enemies_status_changed)
	EventBus.lock_on_changed.connect(_on_lock_on_changed)
	EventBus.combat_bark_triggered.connect(_on_combat_bark)

	resume_btn.pressed.connect(func() -> void: set_pause_visible(false))
	codex_btn.pressed.connect(func() -> void: EventBus.codex_open_requested.emit(0))
	rematch_btn.pressed.connect(func() -> void:
		get_tree().paused = false
		EventBus.rematch_combat_requested.emit()
	)
	restart_btn.pressed.connect(func() -> void:
		get_tree().paused = false
		EventBus.title_screen_requested.emit()
	)
	_sync_audio_controls()
	volume_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_master_volume_linear(v / 100.0)
	)
	bgm_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_bgm_volume_linear(v / 100.0)
	)
	sfx_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_sfx_volume_linear(v / 100.0)
	)
	mute_btn.pressed.connect(func() -> void:
		AudioManager.set_muted(not AudioManager.is_muted())
		_sync_audio_controls()
	)
	_load_quality_preset()
	_sync_quality_control()
	quality_btn.pressed.connect(func() -> void:
		var idx := QUALITY_ORDER.find(_quality_preset)
		_quality_preset = QUALITY_ORDER[(idx + 1) % QUALITY_ORDER.size()] if idx >= 0 else "high"
		_sync_quality_control()
		EventBus.graphics_quality_changed.emit(_quality_preset)
	)

	_refresh_intel_hint()


func configure_for_encounter(enc_id: String, enemy_total: int) -> void:
	_encounter_id = enc_id
	_total_enemies = enemy_total
	enemy_count_badge.visible = enemy_total > 1
	_refresh_intel_hint()


func _refresh_intel_hint() -> void:
	if _encounter_id == "ch3_boss_archivist":
		var knows_arch := bool(GameBlackboard.get_intel("ch3_archivist_protocol_known", false))
		intel_hint_label.visible = knows_arch
		if knows_arch:
			intel_hint_label.text = "★ 终局校准协议：二阶用任意双力融合阵破护幕 → 三阶以「大统一奇点」或 2 次双力融合共鸣震碎银面具！同伴将在战中注入四力共鸣！"
	elif _encounter_id == "ch2_boss_calibrator":
		var knows_cal := bool(GameBlackboard.get_intel("ch2_calibrator_protocol_known", false))
		intel_hint_label.visible = knows_cal
		if knows_cal:
			intel_hint_label.text = "★ 校准协议：一阶(曜弧)用含 G 法阵镇压 → 二阶(核契)用 G+W/S+W 破盾 → 三阶(四律临界)用任意双力融合或大统一触发同步破防！"
	elif _encounter_id == "ch1_boss_vera":
		var knows_vera := bool(GameBlackboard.get_intel("ch1_vera_weakness_known", false))
		intel_hint_label.visible = knows_vera
		if knows_vera:
			intel_hint_label.text = "★ 星图破绽：薇拉二阶段展开「重渊星环护幕」时，用「曜弧(E)+蚀变(W) 裂变弧光」或「核契(S)+蚀变(W) 禁忌炼成」可瞬间瓦解！"
	elif _encounter_id == "ch1_bridge_ambush":
		var knows_tactic := bool(GameBlackboard.get_intel("ch1_bridge_tactic_known", false))
		intel_hint_label.visible = knows_tactic
		if knows_tactic:
			intel_hint_label.text = "★ 艾琳情报：多敌巡逻队阵型密集，推荐使用「重渊(G) + 曜弧(E) · 磁暴漩涡」聚怪感电清场，按 [C] 切换锁定！"
	else:
		var knows := bool(GameBlackboard.get_intel("boss_warden_weakness_known", false))
		intel_hint_label.visible = knows
		if knows:
			intel_hint_label.text = "★ 艾琳情报：圣甲惧怕「重渊(G) + 蚀变(W) · 熵寂深渊」——重劈[F]叠G，蚀刺[E]/闪避叠W，或按[1]/[4]+长按[Q]速咏！"


func _sync_audio_controls() -> void:
	volume_slider.set_value_no_signal(AudioManager.get_master_volume_linear() * 100.0)
	bgm_slider.set_value_no_signal(AudioManager.get_bgm_volume_linear() * 100.0)
	sfx_slider.set_value_no_signal(AudioManager.get_sfx_volume_linear() * 100.0)
	mute_btn.text = "已静音" if AudioManager.is_muted() else "声音开"


func _load_quality_preset() -> void:
	if FileAccess.file_exists(GRAPHICS_CONFIG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GRAPHICS_CONFIG_PATH))
		if parsed is Dictionary:
			var p := String((parsed as Dictionary).get("quality_preset", "high"))
			if QUALITY_ORDER.has(p):
				_quality_preset = p


func _sync_quality_control() -> void:
	if quality_btn != null:
		quality_btn.text = String(QUALITY_DESC.get(_quality_preset, QUALITY_DESC["high"]))


func set_pause_visible(show_pause: bool) -> void:
	pause_overlay.visible = show_pause
	get_tree().paused = show_pause
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if show_pause else Input.MOUSE_MODE_CAPTURED
	if show_pause:
		_sync_audio_controls()
		_load_quality_preset()
		_sync_quality_control()


func toggle_help() -> void:
	help_panel.visible = not help_panel.visible


func _process(delta: float) -> void:
	if _bark_timer > 0.0:
		_bark_timer -= delta
		if _bark_timer <= 0.0:
			if _bark_queue.size() > 0:
				_display_bark(_bark_queue.pop_front())
			else:
				bark_panel.visible = false


func _on_player_vitals(hp: float, max_hp: float, stamina: float, max_stamina: float) -> void:
	player_hp_bar.max_value = max_hp
	player_hp_bar.value = hp
	player_stamina_bar.max_value = max_stamina
	player_stamina_bar.value = stamina


func _on_boss_vitals(bname: String, hp: float, max_hp: float, armor_intact: bool, armor_mult: float) -> void:
	boss_name_label.text = bname
	boss_hp_bar.max_value = max_hp
	boss_hp_bar.value = hp
	if bname.contains("沉默司铎"):
		if armor_intact:
			boss_armor_badge.text = "大统一残响护幕：展开中（双力融合 / 大统一奇点破防）"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.96, 0.86, 0.56))
		else:
			boss_armor_badge.text = "大统一残响：开放态 / 银面具已震碎"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.54, 0.96, 1.0))
	elif bname.contains("仲裁者"):
		if armor_intact:
			boss_armor_badge.text = "校准力场护盾：充能中（按阶段弱点破防）"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.32, 0.90, 1.0))
		else:
			boss_armor_badge.text = "校准核心：已同步破防（巨幅易伤！）"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.46, 0.98, 0.68))
	elif bname.contains("薇拉"):
		if armor_intact:
			boss_armor_badge.text = "重渊星环护幕：展开中（惧 E+W / S+W）"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.80, 0.48, 1.0))
		else:
			boss_armor_badge.text = "重渊星环：常规态 / 已失谐"
			boss_armor_badge.add_theme_color_override("font_color", Color(0.45, 0.96, 0.85))
	elif armor_intact:
		var pct := int(round(armor_mult * 100.0))
		boss_armor_badge.text = "核契圣甲：完好 (%d%%)" % pct
		boss_armor_badge.add_theme_color_override("font_color", Color(1.0, 0.42, 0.30))
	elif bname.contains("巡哨"):
		boss_armor_badge.text = "轻装高速（易被引力聚怪）"
		boss_armor_badge.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0))
	else:
		boss_armor_badge.text = "核契圣甲：已风化崩裂（易伤！）"
		boss_armor_badge.add_theme_color_override("font_color", Color(0.45, 0.96, 0.68))


func _on_enemies_status_changed(alive_count: int, total_count: int, _focused_name: String) -> void:
	_total_enemies = total_count
	enemy_count_badge.visible = total_count > 1
	if total_count > 1:
		enemy_count_badge.text = "剩余敌人：%d / %d  |  " % [alive_count, total_count]


func _on_lock_on_changed(locked: bool, target_name: String) -> void:
	if locked:
		var suffix := " [Tab 解锁 / C 切换]" if _total_enemies > 1 else " [Tab 解锁]"
		lock_status_label.text = "锁定目标：%s%s" % [target_name, suffix]
	else:
		lock_status_label.text = "自由视角 [Tab 锁定目标]"


func _on_force_vessel_changed(forces: Dictionary, total: float, threshold: float, selected: String, preview: Dictionary) -> void:
	vessel_bar.call("update_values", forces, total, threshold)
	var ready := bool(preview.get("ready", false))
	vessel_header.text = "四力炼金法池：%d / %d %s" % [int(round(total)), int(threshold), "【可按 R 展开魔法阵！】" if ready else ""]
	vessel_header.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45) if ready else Color(0.90, 0.92, 0.98))

	var ratios: Dictionary = preview.get("ratios", {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0})
	var parts: PackedStringArray = []
	for idx in range(4):
		var elem: String = AlchemyResolver.ELEMENTS[idx]
		var name_cn: String = String(AlchemyResolver.ELEMENT_META[elem]["name"])
		var pct := int(round(float(ratios.get(elem, 0.0)) * 100.0))
		var tag := "▶[%d]%s(%s):%d%%" % [idx + 1, name_cn, elem, pct] if elem == selected else "[%d]%s(%s):%d%%" % [idx + 1, name_cn, elem, pct]
		parts.append(tag)
	element_row_label.text = "  ".join(parts)

	var fname := String(preview.get("name", "未充能"))
	var fsub := String(preview.get("subtitle", ""))
	if ready:
		preview_label.text = "★ [R] 展开：%s — %s" % [fname, fsub]
		preview_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.46))
	else:
		preview_label.text = "当前配比预览：%s（%s）" % [fname, fsub]
		preview_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.94))


func _on_combat_bark(speaker: String, speaker_id: String, text: String, duration: float) -> void:
	var item := {"speaker": speaker, "speaker_id": speaker_id, "text": text, "duration": duration}
	if _bark_timer > 0.4:
		_bark_queue.append(item)
	else:
		_display_bark(item)


func _display_bark(item: Dictionary) -> void:
	bark_panel.visible = true
	bark_speaker.text = String(item["speaker"])
	bark_text.text = String(item["text"])
	var sid := String(item["speaker_id"])
	if sid == "lance":
		bark_speaker.add_theme_color_override("font_color", Color(0.45, 0.82, 1.0))
	elif sid == "cassius":
		bark_speaker.add_theme_color_override("font_color", Color(1.0, 0.46, 0.34))
	elif sid == "rhein":
		bark_speaker.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
	elif sid == "vera":
		bark_speaker.add_theme_color_override("font_color", Color(0.80, 0.56, 1.0))
	elif sid == "archivist":
		bark_speaker.add_theme_color_override("font_color", Color(0.76, 0.92, 1.0))
	else:
		bark_speaker.add_theme_color_override("font_color", Color(0.45, 0.94, 0.65))
	_bark_timer = float(item["duration"])
