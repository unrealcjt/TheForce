extends Control
## 《TheForce》暗黑奇幻主菜单：
## 支持开始新旅程（序章）、继续上次存档、直达第一幕（多敌遭遇战）、打开四力法典、音量控制与退出。

const BG_PATH := "res://assets/vn/backgrounds/bg_mine_entrance_nightfall.png"

@onready var continue_btn: Button = $MenuMargin/VBox/ButtonBox/ContinueButton
@onready var new_game_btn: Button = $MenuMargin/VBox/ButtonBox/NewGameButton
@onready var act1_btn: Button = $MenuMargin/VBox/ButtonBox/Act1DirectButton
@onready var act1_finale_btn: Button = $MenuMargin/VBox/ButtonBox/Act1FinaleButton
@onready var act2_btn: Button = $MenuMargin/VBox/ButtonBox/Act2DirectButton
@onready var act3_btn: Button = $MenuMargin/VBox/ButtonBox/Act3DirectButton
@onready var codex_btn: Button = $MenuMargin/VBox/ButtonBox/CodexButton
@onready var quit_btn: Button = $MenuMargin/VBox/ButtonBox/QuitButton
@onready var volume_slider: HSlider = $MenuMargin/VBox/AudioBox/AudioRow/VolumeSlider
@onready var mute_btn: Button = $MenuMargin/VBox/AudioBox/AudioRow/MuteButton
@onready var bgm_slider: HSlider = $MenuMargin/VBox/AudioBox/SubAudioRow/BgmSlider
@onready var sfx_slider: HSlider = $MenuMargin/VBox/AudioBox/SubAudioRow/SfxSlider
@onready var save_hint_label: Label = $MenuMargin/VBox/SaveHintLabel

var _bg_tex: Texture2D = null
var _time: float = 0.0
var _rain_seeds: Array[Vector3] = []


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.set_scene_mood("title")
	_bg_tex = _load_texture_safe(BG_PATH)

	var rng := RandomNumberGenerator.new()
	rng.seed = 9071
	for i in range(56):
		_rain_seeds.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.6, 1.3)))

	_refresh_save_state()

	continue_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.continue_from_save()
	)
	new_game_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.start_prologue()
	)
	act1_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.start_act1(false)
	)
	act1_finale_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.start_act1_finale(false)
	)
	act2_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.start_act2(false)
	)
	act3_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", -5.0)
		SceneRouter.start_act3(false)
	)
	codex_btn.pressed.connect(func() -> void:
		EventBus.codex_open_requested.emit(0)
	)
	quit_btn.pressed.connect(func() -> void:
		get_tree().quit()
	)

	volume_slider.set_value_no_signal(AudioManager.get_master_volume_linear() * 100.0)
	bgm_slider.set_value_no_signal(AudioManager.get_bgm_volume_linear() * 100.0)
	sfx_slider.set_value_no_signal(AudioManager.get_sfx_volume_linear() * 100.0)
	volume_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_master_volume_linear(v / 100.0)
	)
	bgm_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_bgm_volume_linear(v / 100.0)
	)
	sfx_slider.value_changed.connect(func(v: float) -> void:
		AudioManager.set_sfx_volume_linear(v / 100.0)
	)
	_sync_mute_button()
	mute_btn.pressed.connect(func() -> void:
		AudioManager.set_muted(not AudioManager.is_muted())
		_sync_mute_button()
	)


func _refresh_save_state() -> void:
	GameBlackboard.load_meta_snapshot()
	var ng_suffix := ""
	if GameBlackboard.playthrough_count > 0 or GameBlackboard.unlocked_endings.size() > 0:
		new_game_btn.text = "开启多周目 NG+ · 序章（保留图鉴 %d/11 与档案 %d/%d）" % [
			GameBlackboard.discovered_formations.size(),
			GameBlackboard.unlocked_archives.size(),
			GameBlackboard.ARCHIVE_CATALOG.size()
		]
		ng_suffix = "  |  ★ 终局徽章：%d / %d" % [GameBlackboard.unlocked_endings.size(), GameBlackboard.ENDING_BADGES.size()]
	var has_s := GameBlackboard.has_save()
	continue_btn.disabled = not has_s
	if has_s:
		var preview_raw := FileAccess.get_file_as_string(GameBlackboard.SAVE_PATH)
		var parsed: Variant = JSON.parse_string(preview_raw)
		if parsed is Dictionary and (parsed as Dictionary).has("progress"):
			var prog: Dictionary = (parsed as Dictionary)["progress"]
			var loc := String(prog.get("location_label", "已保存进度"))
			save_hint_label.text = "检测到存档：%s%s" % [loc, ng_suffix]
		else:
			save_hint_label.text = "检测到本地存档，可随时继续旅程%s" % ng_suffix
	else:
		save_hint_label.text = "尚无本地存档 — 推荐从序章完整体验至第三幕终章%s" % ng_suffix


func _sync_mute_button() -> void:
	mute_btn.text = "已静音" if AudioManager.is_muted() else "声音：开"


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var s := size
	if s.x <= 1.0 or s.y <= 1.0:
		return

	if _bg_tex != null:
		var ts := _bg_tex.get_size()
		var scale_f := maxf(s.x / ts.x, s.y / ts.y) * (1.03 + sin(_time * 0.18) * 0.015)
		var draw_size := ts * scale_f
		var offset := (s - draw_size) * 0.5
		draw_texture_rect(_bg_tex, Rect2(offset, draw_size), false, Color(0.82, 0.85, 0.94, 1.0))
	else:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.055, 0.09, 1.0))

	# 细雨层 + 左侧暗角渐变遮罩，保证菜单按钮极高可读性
	for sv in _rain_seeds:
		var rx := fmod(sv.x + _time * 0.05 * sv.z, 1.0) * s.x
		var ry := fmod(sv.y + _time * 0.72 * sv.z, 1.0) * s.y
		draw_line(Vector2(rx, ry), Vector2(rx - 3.5, ry + 16.0), Color(0.65, 0.76, 0.94, 0.18), 1.2)

	draw_rect(Rect2(0, 0, s.x * 0.56, s.y), Color(0.02, 0.024, 0.045, 0.74))
	draw_rect(Rect2(s.x * 0.56, 0, s.x * 0.44, s.y), Color(0.02, 0.024, 0.045, 0.34))

	# 右侧缓慢旋转的四力炼金圣环徽记
	var cx := s.x * 0.76
	var cy := s.y * 0.50
	var cols: Array[Color] = [
		Color(0.58, 0.28, 0.96, 0.55),
		Color(0.22, 0.82, 1.00, 0.55),
		Color(1.00, 0.34, 0.20, 0.55),
		Color(0.26, 0.92, 0.52, 0.55),
	]
	for idx in range(4):
		var rad := 86.0 + idx * 32.0
		var start_a := _time * (0.28 if idx % 2 == 0 else -0.22) + idx * 1.1
		draw_arc(Vector2(cx, cy), rad, start_a, start_a + PI * 1.35, 48, cols[idx], 2.6)
	draw_arc(Vector2(cx, cy), 46.0, 0.0, TAU, 36, Color(0.95, 0.88, 0.65, 0.45), 1.8)


func _load_texture_safe(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path)
		if loaded is Texture2D:
			return loaded as Texture2D
	var abs_path := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null:
			return ImageTexture.create_from_image(img)
	return null
