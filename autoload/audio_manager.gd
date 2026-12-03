extends Node
## 全局程序化配乐、音效与三轨混音管理器（AudioManager v2.0）：
## - 独立「主音量 / BGM / 音效」三轨调节 + 静音开关 + JSON 持久化配置（user://theforce_audio.json）
## - 7 首差异化暗黑古典奇幻无缝循环程序化 BGM（双轨平滑 Crossfade 交叉淡化）
## - 16 通道不抢音程序化 16-bit PCM 音效池（含三段连招终结斩、同伴共鸣和弦与四大基本力专属音效）

const MIX_RATE := 22050
const BGM_MIX_RATE := 16000
const SFX_POOL_SIZE := 16
const AUDIO_CONFIG_PATH := "user://theforce_audio.json"

const BGM_TRACK_IDS: Array[String] = [
	"bgm_title",
	"bgm_vn_daily",
	"bgm_vn_mystery",
	"bgm_boss_warden",
	"bgm_boss_vera",
	"bgm_boss_calibrator",
	"bgm_boss_archivist",
]

var _sfx_bank: Dictionary = {}
var _bgm_bank: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _pool_index: int = 0

var _bgm_player_a: AudioStreamPlayer = null
var _bgm_player_b: AudioStreamPlayer = null
var _bgm_active_is_a: bool = true
var _current_bgm_id: String = ""
var _bgm_base_db: float = -10.0

var _rain_player: AudioStreamPlayer = null
var _drone_player: AudioStreamPlayer = null
var _channel_player: AudioStreamPlayer = null
var _rain_base_db: float = -18.0
var _drone_base_db: float = -48.0
var _channel_base_db: float = -14.0

var _tick_cooldown: float = 0.0
var _master_volume: float = 0.85
var _bgm_volume: float = 0.78
var _sfx_volume: float = 0.88
var _is_muted: bool = false
var _bgm_tween: Tween = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_audio_players()
	_synthesize_all_sounds()
	load_audio_settings()
	_apply_all_volumes()
	_start_ambient_rain()


# =====================================================================
# 三轨独立音量控制与持久化
# =====================================================================
func set_master_volume_linear(linear_val: float, save: bool = true) -> void:
	_master_volume = clampf(linear_val, 0.0, 1.0)
	_apply_all_volumes()
	if save:
		save_audio_settings()


func get_master_volume_linear() -> float:
	return _master_volume


func set_bgm_volume_linear(linear_val: float, save: bool = true) -> void:
	_bgm_volume = clampf(linear_val, 0.0, 1.0)
	_apply_all_volumes()
	if save:
		save_audio_settings()


func get_bgm_volume_linear() -> float:
	return _bgm_volume


func set_sfx_volume_linear(linear_val: float, save: bool = true) -> void:
	_sfx_volume = clampf(linear_val, 0.0, 1.0)
	_apply_all_volumes()
	if save:
		save_audio_settings()


func get_sfx_volume_linear() -> float:
	return _sfx_volume


func set_muted(muted: bool, save: bool = true) -> void:
	_is_muted = muted
	_apply_all_volumes()
	if save:
		save_audio_settings()


func is_muted() -> bool:
	return _is_muted


func _bgm_gain_db() -> float:
	if _bgm_volume <= 0.001:
		return -80.0
	return linear_to_db(_bgm_volume)


func _sfx_gain_db() -> float:
	if _sfx_volume <= 0.001:
		return -80.0
	return linear_to_db(_sfx_volume)


func _apply_all_volumes() -> void:
	if AudioServer.bus_count > 0:
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(_master_volume, 0.0001)))
		AudioServer.set_bus_mute(0, _is_muted or _master_volume <= 0.001)
	var bgm_off := _bgm_gain_db()
	var sfx_off := _sfx_gain_db()
	if _rain_player != null:
		_rain_player.volume_db = _rain_base_db + bgm_off
	if _drone_player != null:
		_drone_player.volume_db = _drone_base_db + bgm_off
	if _channel_player != null:
		_channel_player.volume_db = _channel_base_db + sfx_off
	var active_bgm := _bgm_player_a if _bgm_active_is_a else _bgm_player_b
	if active_bgm != null and active_bgm.playing and (_bgm_tween == null or not _bgm_tween.is_valid()):
		active_bgm.volume_db = _bgm_base_db + bgm_off


func save_audio_settings(path: String = AUDIO_CONFIG_PATH) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var data := {
		"master_volume": _master_volume,
		"bgm_volume": _bgm_volume,
		"sfx_volume": _sfx_volume,
		"is_muted": _is_muted,
	}
	f.store_string(JSON.stringify(data, "\t"))
	return OK


func load_audio_settings(path: String = AUDIO_CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return false
	var d := parsed as Dictionary
	_master_volume = clampf(float(d.get("master_volume", 0.85)), 0.0, 1.0)
	_bgm_volume = clampf(float(d.get("bgm_volume", 0.78)), 0.0, 1.0)
	_sfx_volume = clampf(float(d.get("sfx_volume", 0.88)), 0.0, 1.0)
	_is_muted = bool(d.get("is_muted", false))
	_apply_all_volumes()
	return true


func _process(delta: float) -> void:
	if _tick_cooldown > 0.0:
		_tick_cooldown = maxf(0.0, _tick_cooldown - delta)


func _build_audio_players() -> void:
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SfxPlayer_%d" % i
		add_child(p)
		_sfx_players.append(p)

	_bgm_player_a = AudioStreamPlayer.new()
	_bgm_player_a.name = "BgmPlayerA"
	_bgm_player_a.volume_db = -60.0
	add_child(_bgm_player_a)

	_bgm_player_b = AudioStreamPlayer.new()
	_bgm_player_b.name = "BgmPlayerB"
	_bgm_player_b.volume_db = -60.0
	add_child(_bgm_player_b)

	_rain_player = AudioStreamPlayer.new()
	_rain_player.name = "RainAmbience"
	_rain_player.volume_db = -18.0
	add_child(_rain_player)

	_drone_player = AudioStreamPlayer.new()
	_drone_player.name = "CombatDrone"
	_drone_player.volume_db = -48.0
	add_child(_drone_player)

	_channel_player = AudioStreamPlayer.new()
	_channel_player.name = "ChannelHum"
	_channel_player.volume_db = -14.0
	add_child(_channel_player)


func _start_ambient_rain() -> void:
	if _sfx_bank.has("amb_rain"):
		_rain_player.stream = _sfx_bank["amb_rain"]
		_rain_player.play()


# =====================================================================
# 场景氛围与差异化章节 / Boss 战配乐切换（平滑 Crossfade）
# =====================================================================
func set_scene_mood(mode: String) -> void:
	var target_rain_db := -20.0
	var target_drone_db := -52.0
	var target_bgm := "bgm_title"
	var target_bgm_db := -10.5

	match mode:
		"title":
			target_rain_db = -19.0
			target_drone_db = -36.0
			target_bgm = "bgm_title"
			target_bgm_db = -9.5
		"vn_shop":
			target_rain_db = -21.0
			target_drone_db = -56.0
			target_bgm = "bgm_vn_daily"
			target_bgm_db = -10.5
		"vn_mine", "vn_bridge", "vn_mystery":
			target_rain_db = -16.5 if mode == "vn_mine" else -22.0
			target_drone_db = -32.0
			target_bgm = "bgm_vn_mystery"
			target_bgm_db = -10.0
		"vn_apex":
			target_rain_db = -56.0
			target_drone_db = -30.0
			target_bgm = "bgm_title"
			target_bgm_db = -9.0
		"combat", "combat_warden", "combat_bridge":
			target_rain_db = -16.5 if mode != "combat_bridge" else -24.0
			target_drone_db = -24.0
			target_bgm = "bgm_boss_warden"
			target_bgm_db = -8.5
		"combat_vera":
			target_rain_db = -56.0
			target_drone_db = -26.0
			target_bgm = "bgm_boss_vera"
			target_bgm_db = -8.5
		"combat_calibrator":
			target_rain_db = -56.0
			target_drone_db = -24.0
			target_bgm = "bgm_boss_calibrator"
			target_bgm_db = -8.5
		"combat_archivist":
			target_rain_db = -56.0
			target_drone_db = -22.0
			target_bgm = "bgm_boss_archivist"
			target_bgm_db = -7.8

	_rain_base_db = target_rain_db
	_drone_base_db = target_drone_db
	var bgm_off := _bgm_gain_db()

	var tw := create_tween().set_parallel(true)
	tw.tween_property(_rain_player, "volume_db", _rain_base_db + bgm_off, 0.9)
	if target_drone_db > -50.0:
		if not _drone_player.playing and _sfx_bank.has("amb_drone"):
			_drone_player.stream = _sfx_bank["amb_drone"]
			_drone_player.play()
		tw.tween_property(_drone_player, "volume_db", _drone_base_db + bgm_off, 1.0)
	else:
		tw.tween_property(_drone_player, "volume_db", -64.0, 0.8)

	play_bgm(target_bgm, target_bgm_db, 1.1)


func play_bgm(track_id: String, base_db: float = -9.5, fade_sec: float = 1.0) -> void:
	_bgm_base_db = base_db
	var bgm_off := _bgm_gain_db()
	if track_id == _current_bgm_id:
		var cur := _bgm_player_a if _bgm_active_is_a else _bgm_player_b
		if cur != null and cur.playing:
			cur.volume_db = _bgm_base_db + bgm_off
			return

	var stream := _ensure_bgm_track(track_id)
	if stream == null:
		return
	_current_bgm_id = track_id

	var old_player := _bgm_player_a if _bgm_active_is_a else _bgm_player_b
	var new_player := _bgm_player_b if _bgm_active_is_a else _bgm_player_a
	_bgm_active_is_a = not _bgm_active_is_a

	new_player.stream = stream
	new_player.volume_db = -52.0
	new_player.play()

	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
	_bgm_tween = create_tween().set_parallel(true)
	_bgm_tween.tween_property(new_player, "volume_db", _bgm_base_db + bgm_off, fade_sec)
	if old_player != null and old_player.playing:
		_bgm_tween.tween_property(old_player, "volume_db", -60.0, fade_sec)
		_bgm_tween.chain().tween_callback(old_player.stop)


func get_current_bgm_id() -> String:
	return _current_bgm_id


func play_sfx(sfx_name: String, volume_db: float = -4.0, pitch_scale: float = 1.0, pitch_jitter: float = 0.05) -> void:
	if not _sfx_bank.has(sfx_name):
		return
	var p: AudioStreamPlayer = _sfx_players[_pool_index]
	_pool_index = (_pool_index + 1) % SFX_POOL_SIZE
	p.stream = _sfx_bank[sfx_name]
	p.volume_db = volume_db + _sfx_gain_db()
	p.pitch_scale = maxf(0.25, pitch_scale + randf_range(-pitch_jitter, pitch_jitter))
	p.play()


func play_vn_tick() -> void:
	if _tick_cooldown > 0.0:
		return
	_tick_cooldown = 0.055
	play_sfx("vn_tick", -16.0, 1.05, 0.08)


func set_channeling_hum(active: bool, elem: String = "G") -> void:
	if _channel_player == null:
		return
	if active:
		var target_pitch := 1.0
		match elem:
			"G": target_pitch = 0.72
			"E": target_pitch = 1.32
			"S": target_pitch = 0.94
			"W": target_pitch = 1.15
		_channel_player.pitch_scale = lerpf(_channel_player.pitch_scale, target_pitch, 0.18)
		_channel_player.volume_db = _channel_base_db + _sfx_gain_db()
		if not _channel_player.playing and _sfx_bank.has("channel_hum"):
			_channel_player.stream = _sfx_bank["channel_hum"]
			_channel_player.play()
	else:
		if _channel_player.playing:
			_channel_player.stop()


func play_spell_cast(recipe: Dictionary) -> void:
	var id := String(recipe.get("id", ""))
	if id == "grand_unification":
		play_sfx("spell_unification", -1.0, 1.0, 0.02)
		play_sfx("spell_gravity", -3.0, 0.88, 0.02)
		return

	var dom := String(recipe.get("dominant", "G"))
	var sec := String(recipe.get("secondary", ""))
	match dom:
		"G": play_sfx("spell_gravity", -2.5, 1.0, 0.04)
		"E": play_sfx("spell_electric", -2.5, 1.0, 0.06)
		"S": play_sfx("spell_strong_charge", -3.0, 1.0, 0.04)
		"W": play_sfx("spell_weak", -2.5, 1.0, 0.05)

	if String(recipe.get("category", "")) == "dual" and sec != dom:
		match sec:
			"G": play_sfx("spell_gravity", -7.5, 1.12, 0.04)
			"E": play_sfx("spell_electric", -6.5, 1.18, 0.06)
			"S": play_sfx("spell_strong_burst", -7.0, 1.08, 0.04)
			"W": play_sfx("spell_weak", -5.5, 1.10, 0.05)


# =====================================================================
# 差异化章节 / Boss 战程序化无缝循环 BGM 合成引擎（按需生成并缓存）
# =====================================================================
func _ensure_bgm_track(track_id: String) -> AudioStreamWAV:
	if _bgm_bank.has(track_id):
		return _bgm_bank[track_id] as AudioStreamWAV
	var wav: AudioStreamWAV = null
	match track_id:
		"bgm_title":
			# D Dorian 苍凉星空竖琴 + 弦乐五度垫底（8.0s）
			wav = _compose_bgm(8.0, 16, [
				[73.42, 146.83, 220.0, 329.63],  # Dm9
				[65.41, 130.81, 196.0, 293.66],  # Cmaj9
				[58.27, 116.54, 174.61, 261.63], # Bbmaj7
				[55.00, 110.00, 164.81, 246.94], # A7sus4
			], [
				293.66, 329.63, 349.23, 440.0,
				392.00, 329.63, 293.66, 261.63,
				293.66, 349.23, 440.0, 523.25,
				440.00, 392.00, 329.63, 293.66,
			], 0.0, 0.22, false, false)
		"bgm_vn_daily":
			# 灰岩镇杂货铺暮色日常：温暖木质拨弦 + 炉火暖和声（8.0s）
			wav = _compose_bgm(8.0, 16, [
				[87.31, 174.61, 220.0, 261.63],  # Fmaj7
				[73.42, 146.83, 220.0, 261.63],  # Dm7
				[58.27, 116.54, 174.61, 220.0],  # Bbmaj7
				[65.41, 130.81, 196.0, 261.63],  # Csus4
			], [
				349.23, 440.0, 523.25, 440.0,
				349.23, 329.63, 293.66, 220.0,
				233.08, 293.66, 349.23, 440.0,
				392.00, 349.23, 329.63, 261.63,
			], 0.0, 0.16, false, false)
		"bgm_vn_mystery":
			# 矿坑 / 铁桥 / 壁炉密室悬疑：E Phrygian 低音脉冲 + 晶莹钟点（8.0s）
			wav = _compose_bgm(8.0, 16, [
				[82.41, 123.47, 164.81, 246.94], # Em
				[87.31, 130.81, 174.61, 261.63], # F/E
				[73.42, 110.00, 146.83, 220.00], # Dm
				[61.74, 123.47, 155.56, 246.94], # B7
			], [
				329.63, 0.0, 349.23, 329.63,
				261.63, 0.0, 246.94, 196.00,
				293.66, 0.0, 329.63, 293.66,
				246.94, 0.0, 196.00, 164.81,
			], 0.18, 0.30, false, false)
		"bgm_boss_warden":
			# 卡西乌斯 & 铁桥突围：D Minor 骑士团战鼓行进 + 铜管主旋律（6.4s）
			wav = _compose_bgm(6.4, 16, [
				[73.42, 146.83, 220.00, 293.66], # Dm
				[58.27, 116.54, 174.61, 233.08], # Bb
				[98.00, 146.83, 196.00, 293.66], # Gm
				[55.00, 110.00, 164.81, 220.00], # A
			], [
				293.66, 293.66, 349.23, 440.00,
				466.16, 440.00, 349.23, 293.66,
				392.00, 392.00, 440.00, 466.16,
				440.00, 392.00, 329.63, 220.00,
			], 0.55, 0.32, true, false)
		"bgm_boss_vera":
			# 王都占星院薇拉：优雅 3/4 拍星轨华尔兹 + 引力低频涌动（7.2s，18 步 = 6 小节 3/4）
			wav = _compose_bgm(7.2, 18, [
				[55.00, 110.00, 164.81, 261.63], # Am
				[87.31, 130.81, 174.61, 261.63], # F
				[73.42, 146.83, 220.00, 293.66], # Dm
				[82.41, 123.47, 164.81, 246.94], # E7
			], [
				440.00, 523.25, 659.25, 587.33, 523.25, 440.00,
				349.23, 440.00, 523.25, 493.88, 440.00, 392.00,
				329.63, 392.00, 493.88, 523.25, 493.88, 329.63,
			], 0.36, 0.42, false, true)
		"bgm_boss_calibrator":
			# 黑曜石尖塔四律仲裁者·零号：C Minor 精密机械十六分切分 + 钟琴对位（6.4s）
			wav = _compose_bgm(6.4, 16, [
				[65.41, 130.81, 196.00, 261.63], # Cm
				[51.91, 103.83, 155.56, 207.65], # Ab
				[87.31, 130.81, 174.61, 261.63], # Fm
				[49.00, 98.00, 146.83, 196.00],  # G
			], [
				523.25, 392.00, 622.25, 392.00,
				415.30, 311.13, 523.25, 311.13,
				349.23, 523.25, 415.30, 349.23,
				392.00, 493.88, 587.33, 493.88,
			], 0.62, 0.52, true, false)
		"bgm_boss_archivist":
			# 第三幕终极战沉默司铎《大统一之声》：宏大四声部史诗主题 + 星穹钟声（8.0s）
			wav = _compose_bgm(8.0, 16, [
				[73.42, 146.83, 220.00, 349.23], # Dm
				[58.27, 116.54, 174.61, 293.66], # Bb
				[65.41, 130.81, 196.00, 329.63], # C
				[55.00, 110.00, 164.81, 277.18], # A7
			], [
				587.33, 440.00, 523.25, 587.33,
				698.46, 587.33, 523.25, 440.00,
				523.25, 659.25, 783.99, 659.25,
				587.33, 554.37, 440.00, 554.37,
			], 0.68, 0.48, true, true)
	if wav != null:
		_bgm_bank[track_id] = wav
	return wav


func _compose_bgm(
	dur: float,
	steps: int,
	chords: Array,
	melody: Array,
	drum_amp: float,
	chime_amp: float,
	aggressive_bass: bool,
	epic_layer: bool
) -> AudioStreamWAV:
	var sr := BGM_MIX_RATE
	var count := int(round(sr * dur))
	var out := PackedFloat32Array()
	out.resize(count)
	var step_dur := dur / float(steps)
	var chord_count := chords.size()
	var mel_count := melody.size()
	var lp_state := 0.0

	for i in range(count):
		var t := float(i) / float(sr)
		var step_f := t / step_dur
		var step_idx := int(step_f) % steps
		var local_t := fmod(t, step_dur)
		var local_u := local_t / step_dur

		var chord_idx := mini(chord_count - 1, int(float(step_idx) * float(chord_count) / float(steps)))
		var ch: Array = chords[chord_idx]

		# 1. 温暖弦乐和声垫底（平滑循环包络）
		var pad := 0.0
		var swell := 0.80 + 0.20 * sin(TAU * t / dur * 2.0)
		for ci in range(ch.size()):
			var f := float(ch[ci])
			pad += sin(TAU * f * t) * (0.28 if ci == 0 else 0.16)
		if epic_layer:
			pad += sin(TAU * float(ch[2]) * 2.0 * t) * 0.08
		pad *= swell

		# 2. 低音贝斯律动
		var bass_f := float(ch[0])
		var bass_env := exp(-local_u * (3.6 if aggressive_bass else 2.2))
		var bass := (sin(TAU * bass_f * t) * 0.65 + sin(TAU * bass_f * 2.0 * t) * (0.30 if aggressive_bass else 0.12)) * bass_env * (0.42 if aggressive_bass else 0.24)

		# 3. 拨弦/竖琴/铜管主旋律
		var mel := 0.0
		var mf := float(melody[step_idx % mel_count])
		if mf > 1.0:
			var att := minf(1.0, local_u * 22.0)
			var dec := exp(-local_u * (2.6 if epic_layer else 3.4))
			mel = (sin(TAU * mf * t) * 0.68 + sin(TAU * mf * 2.0 * t) * 0.22 + sin(TAU * mf * 3.0 * t) * 0.08) * att * dec * 0.36
			if chime_amp > 0.01 and (step_idx % 2 == 0):
				mel += sin(TAU * mf * 2.0 * t) * exp(-local_u * 6.5) * chime_amp * 0.22

		# 4. 定音鼓/战鼓节拍（战斗曲）
		var drum := 0.0
		if drum_amp > 0.01:
			var is_downbeat := (step_idx % 4 == 0) or (epic_layer and step_idx % 4 == 2)
			var is_pulse := (step_idx % 2 == 0)
			if is_downbeat or is_pulse:
				var df := lerpf(118.0 if is_downbeat else 165.0, 44.0, minf(1.0, local_u * 2.5))
				var denv := exp(-local_u * (7.5 if is_downbeat else 11.5))
				drum = sin(TAU * df * local_t) * denv * drum_amp * (0.48 if is_downbeat else 0.24)

		var mixed := pad * 0.56 + bass + mel + drum
		# 柔和低通平滑，赋予乐器复古温暖质感
		lp_state = lp_state * 0.35 + mixed * 0.65
		out[i] = tanh(lp_state * 1.15) * 0.72

	# 首尾 0.08s 交叉淡化，确保绝对无缝循环
	var fade := mini(int(sr * 0.08), count / 10)
	for i in range(fade):
		var u := float(i) / float(fade)
		out[i] = lerpf(out[count - fade + i], out[i], u)

	return _pack_wav_rate(out, sr, true)


# =====================================================================
# PCM 音效波形合成器
# =====================================================================
func _synthesize_all_sounds() -> void:
	_sfx_bank["amb_rain"] = _make_rain_loop(2.6)
	_sfx_bank["amb_drone"] = _make_drone_loop(3.2)
	_sfx_bank["channel_hum"] = _make_channel_loop(1.4)

	_sfx_bank["vn_tick"] = _make_tone_burst(0.032, 820.0, 520.0, 0.35, 0.15)
	_sfx_bank["ui_click"] = _make_tone_burst(0.065, 620.0, 920.0, 0.55, 0.08)
	_sfx_bank["vn_toast"] = _make_chord_chime(0.65, PackedFloat32Array([523.25, 659.25, 783.99, 1046.5]), 0.45)
	_sfx_bank["vn_four_force"] = _make_chord_chime(1.15, PackedFloat32Array([220.0, 329.63, 440.0, 587.33, 659.25]), 0.60)

	_sfx_bank["slash_light"] = _make_whoosh(0.18, 1200.0, 420.0, 0.65, true)
	_sfx_bank["slash_combo_finisher"] = _make_whoosh(0.28, 1520.0, 240.0, 0.88, true)
	_sfx_bank["slash_heavy"] = _make_whoosh(0.32, 420.0, 110.0, 0.85, false)
	_sfx_bank["slash_decay"] = _make_whoosh(0.24, 1650.0, 620.0, 0.72, true)
	_sfx_bank["dodge_whoosh"] = _make_whoosh(0.22, 680.0, 260.0, 0.55, false)
	_sfx_bank["jump_whoosh"] = _make_whoosh(0.18, 340.0, 980.0, 0.58, false)
	_sfx_bank["plunge_slam"] = _make_impact_boom(0.54, 185.0, 32.0, 0.94)
	_sfx_bank["perfect_dodge"] = _make_chord_chime(0.42, PackedFloat32Array([440.0, 659.25, 987.77]), 0.65)
	_sfx_bank["companion_resonance"] = _make_chord_chime(0.92, PackedFloat32Array([293.66, 440.0, 587.33, 739.99, 880.0]), 0.72)

	_sfx_bank["hit_armor"] = _make_metallic_clang(0.26, 540.0, 0.78, false)
	_sfx_bank["hit_flesh"] = _make_impact_boom(0.22, 165.0, 45.0, 0.82)
	_sfx_bank["guard_block"] = _make_metallic_clang(0.24, 340.0, 0.80, false)
	_sfx_bank["perfect_parry"] = _make_metallic_clang(0.75, 1180.0, 0.95, true)
	_sfx_bank["player_hurt"] = _make_impact_boom(0.28, 125.0, 38.0, 0.88)

	_sfx_bank["boss_windup"] = _make_tone_burst(0.38, 240.0, 660.0, 0.52, 0.12)
	_sfx_bank["boss_slam"] = _make_impact_boom(0.68, 130.0, 28.0, 0.95)
	_sfx_bank["vessel_ready"] = _make_chord_chime(0.55, PackedFloat32Array([587.33, 880.0, 1174.66]), 0.55)

	_sfx_bank["spell_gravity"] = _make_gravity_drop(1.05)
	_sfx_bank["spell_electric"] = _make_lightning_crack(0.58)
	_sfx_bank["spell_strong_charge"] = _make_tone_burst(0.95, 110.0, 520.0, 0.68, 0.22)
	_sfx_bank["spell_strong_burst"] = _make_impact_boom(0.95, 220.0, 32.0, 0.98)
	_sfx_bank["spell_weak"] = _make_decay_shimmer(0.88)
	_sfx_bank["spell_unification"] = _make_chord_chime(1.55, PackedFloat32Array([146.83, 220.0, 293.66, 440.0, 587.33, 880.0]), 0.85)
	_sfx_bank["armor_shatter"] = _make_armor_shatter(1.10)
	_sfx_bank["ult_vacuum_suction"] = _make_ult_vacuum_suction(0.38)
	_sfx_bank["ult_impact_boom"] = _make_ult_impact_boom(1.28)
	_sfx_bank["ult_implosion_collapse"] = _make_ult_implosion(1.12)


func _pack_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	return _pack_wav_rate(samples, MIX_RATE, loop)


func _pack_wav_rate(samples: PackedFloat32Array, rate: int, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v := clampi(int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _make_rain_loop(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7711
	var lp := 0.0
	var lp2 := 0.0
	for i in range(count):
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.82 + white * 0.18
		lp2 = lp2 * 0.96 + white * 0.04
		var drop := 0.0
		if rng.randf() < 0.003:
			drop = rng.randf_range(-0.35, 0.35)
		out[i] = (lp * 0.48 + lp2 * 0.42 + drop * 0.25) * 0.65
	var fade := mini(2200, count / 8)
	for i in range(fade):
		var t := float(i) / float(fade)
		out[i] = lerpf(out[count - fade + i], out[i], t)
	return _pack_wav(out, true)


func _make_drone_loop(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var f1 := roundf(73.42 * dur) / dur
	var f2 := roundf(110.0 * dur) / dur
	var f3 := roundf(146.83 * dur) / dur
	var lfo_f := 2.0 / dur
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var lfo := 0.72 + 0.28 * sin(TAU * lfo_f * t)
		var s := sin(TAU * f1 * t) * 0.45 + sin(TAU * f2 * t) * 0.28 + sin(TAU * f3 * t + 0.5) * 0.14
		out[i] = tanh(s * 1.3) * 0.42 * lfo
	return _pack_wav(out, true)


func _make_channel_loop(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var base := roundf(196.0 * dur) / dur
	var mod_f := roundf(6.0 * dur) / dur
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var vib := sin(TAU * mod_f * t) * 3.5
		var s := sin(TAU * base * t + vib * 0.15) * 0.45 + sin(TAU * base * 1.5 * t) * 0.25 + sin(TAU * base * 3.0 * t) * 0.10
		out[i] = s * 0.52
	return _pack_wav(out, true)


func _make_tone_burst(dur: float, f_start: float, f_end: float, amp: float, noise_mix: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f_start * 13.0)
	var phase := 0.0
	for i in range(count):
		var u := float(i) / float(count)
		var freq := lerpf(f_start, f_end, u)
		phase += TAU * freq / float(MIX_RATE)
		var env := sin(PI * pow(u, 0.65))
		var s := sin(phase) * (1.0 - noise_mix) + rng.randf_range(-1.0, 1.0) * noise_mix
		out[i] = s * env * amp
	return _pack_wav(out, false)


func _make_whoosh(dur: float, f_start: float, f_end: float, amp: float, sharp: bool) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f_start)
	var lp := 0.0
	var phase := 0.0
	for i in range(count):
		var u := float(i) / float(count)
		var env := pow(sin(PI * u), 0.75) * (1.0 - u * 0.35)
		var white := rng.randf_range(-1.0, 1.0)
		var alpha := clampf(lerpf(f_start, f_end, u) / 4000.0, 0.04, 0.65)
		lp = lp * (1.0 - alpha) + white * alpha
		phase += TAU * lerpf(f_start * 0.45, f_end * 0.45, u) / float(MIX_RATE)
		var blade := sin(phase) * (0.28 if sharp else 0.16)
		out[i] = clampf((lp * 1.35 + blade) * env * amp, -1.0, 1.0)
	return _pack_wav(out, false)


func _make_metallic_clang(dur: float, base_freq: float, amp: float, ring_bell: bool) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(base_freq)
	var ratios := [1.0, 1.414, 2.32, 3.18, 4.71] if ring_bell else [1.0, 1.56, 2.41, 3.85]
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var env := exp(-u * (3.6 if ring_bell else 7.5))
		var s := 0.0
		for r in ratios:
			s += sin(TAU * base_freq * r * t) / float(ratios.size())
		var hit_noise := rng.randf_range(-1.0, 1.0) * exp(-u * 26.0) * 0.65
		out[i] = tanh((s * 1.45 + hit_noise) * env * amp * 1.6)
	return _pack_wav(out, false)


func _make_impact_boom(dur: float, f_start: float, f_end: float, amp: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var phase := 0.0
	var lp := 0.0
	for i in range(count):
		var u := float(i) / float(count)
		var freq := lerpf(f_start, f_end, pow(u, 0.45))
		phase += TAU * freq / float(MIX_RATE)
		var env := exp(-u * 4.5)
		lp = lp * 0.78 + rng.randf_range(-1.0, 1.0) * 0.22
		var crack := lp * exp(-u * 9.0) * 0.85
		out[i] = tanh((sin(phase) * 0.95 + crack) * env * amp * 1.65)
	return _pack_wav(out, false)


func _make_chord_chime(dur: float, freqs: PackedFloat32Array, amp: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var attack := minf(1.0, u * 18.0)
		var decay := exp(-u * 3.4)
		var s := 0.0
		for f in freqs:
			s += (sin(TAU * f * t) * 0.7 + sin(TAU * f * 2.0 * t) * 0.25)
		out[i] = (s / maxf(float(freqs.size()), 1.0)) * attack * decay * amp
	return _pack_wav(out, false)


func _make_gravity_drop(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var phase := 0.0
	for i in range(count):
		var u := float(i) / float(count)
		var freq := lerpf(155.0, 34.0, pow(u, 0.55))
		phase += TAU * freq / float(MIX_RATE)
		var attack := minf(1.0, u * 14.0)
		var env := attack * exp(-u * 2.6)
		var sub := sin(phase) * 0.75 + sin(phase * 2.0) * 0.35 + sin(phase * 0.5) * 0.25
		out[i] = tanh(sub * 1.7) * env * 0.92
	return _pack_wav(out, false)


func _make_lightning_crack(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4040
	var lp := 0.0
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var crack_env := exp(-u * 14.0) + exp(-absf(u - 0.16) * 28.0) * 0.65
		var sizzle_env := exp(-u * 3.8)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.65 + white * 0.35
		var zap := sin(TAU * (920.0 - u * 550.0) * t + white * 2.2) * 0.35
		out[i] = tanh((white * crack_env * 1.1 + lp * sizzle_env * 0.6 + zap * sizzle_env) * 1.4) * 0.85
	return _pack_wav(out, false)


func _make_decay_shimmer(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5151
	var lp := 0.0
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var env := sin(PI * pow(u, 0.55)) * exp(-u * 1.4)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.55 + white * 0.45
		var eerie := sin(TAU * (380.0 + sin(t * 28.0) * 90.0) * t) * 0.45 + sin(TAU * 710.0 * t) * 0.25
		out[i] = clampf((eerie + (white - lp) * 0.85) * env * 0.80, -1.0, 1.0)
	return _pack_wav(out, false)


func _make_armor_shatter(dur: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8888
	var freqs := [980.0, 1420.0, 1890.0, 2410.0, 3120.0]
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var boom := sin(TAU * lerpf(160.0, 38.0, u) * t) * exp(-u * 4.5) * 0.75
		var glass := 0.0
		for idx in range(freqs.size()):
			var delay_u := maxf(0.0, u - idx * 0.035)
			if delay_u > 0.0:
				glass += sin(TAU * freqs[idx] * t) * exp(-delay_u * 8.5) * 0.24
		var crunch := rng.randf_range(-1.0, 1.0) * exp(-u * 6.0) * 0.55
		out[i] = tanh((boom + glass + crunch) * 1.45) * 0.95
	return _pack_wav(out, false)


func _make_ult_vacuum_suction(dur: float) -> AudioStreamWAV:
	## 反向包络空气抽吸 + 高压收束啸叫（大招第一幕聚势核心听觉反差）。
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9101
	var phase := 0.0
	var lp := 0.0
	for i in range(count):
		var u := float(i) / float(count)
		# Reverse crescendo ending with crisp cutoff right before impact drop
		var env := pow(u, 2.2) * (1.0 - smoothstep(0.92, 1.0, u))
		var freq := lerpf(55.0, 520.0, pow(u, 1.8))
		phase += TAU * freq / float(MIX_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * (0.94 - u * 0.45) + white * (0.06 + u * 0.45)
		var whine := sin(phase) * 0.48 + sin(phase * 1.5) * 0.28
		out[i] = tanh((lp * 1.35 + whine * 0.85) * env * 1.65) * 0.88
	return _pack_wav(out, false)


func _make_ult_impact_boom(dur: float) -> AudioStreamWAV:
	## 影院级 30Hz 次声波爆发 + 青铜古钟共鸣泛音 + 撕裂爆轰（大招第二幕临爆冲击）。
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9202
	var phase := 0.0
	var lp := 0.0
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var freq := lerpf(185.0, 29.0, pow(u, 0.38))
		phase += TAU * freq / float(MIX_RATE)
		var sub_env := minf(1.0, u * 65.0) * exp(-u * 2.4)
		var sub := sin(phase) * 0.95 + sin(phase * 0.5) * 0.45
		var gong := (sin(TAU * 146.83 * t) * 0.40 + sin(TAU * 293.66 * t) * 0.25 + sin(TAU * 439.2 * t) * 0.16) * exp(-u * 3.6)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.80 + white * 0.20
		var blast := lp * exp(-u * 5.2) * 1.15
		out[i] = tanh((sub * sub_env * 1.35 + gong + blast) * 1.45) * 0.96
	return _pack_wav(out, false)


func _make_ult_implosion(dur: float) -> AudioStreamWAV:
	## 引力真空骤缩 + 刹那寂静 + 超新星炸裂（大招第三幕终局收尾二段爆破）。
	var count := int(MIX_RATE * dur)
	var out := PackedFloat32Array()
	out.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9303
	var phase := 0.0
	var lp := 0.0
	for i in range(count):
		var t := float(i) / float(MIX_RATE)
		var u := float(i) / float(count)
		var s := 0.0
		if u < 0.34:
			var p := u / 0.34
			var f := lerpf(320.0, 52.0, pow(p, 1.5))
			phase += TAU * f / float(MIX_RATE)
			s = sin(phase) * pow(p, 1.4) * 0.72
		elif u < 0.40:
			# 0.06s vacuum silence before supernova burst!
			s = 0.0
		else:
			var p := (u - 0.40) / 0.60
			var f := lerpf(160.0, 32.0, pow(p, 0.42))
			phase += TAU * f / float(MIX_RATE)
			var white := rng.randf_range(-1.0, 1.0)
			lp = lp * 0.76 + white * 0.24
			var crack := sin(TAU * 1120.0 * t) * exp(-p * 14.0) * 0.35
			s = (sin(phase) * 0.95 + lp * 1.10 + crack) * exp(-p * 3.1)
		out[i] = tanh(s * 1.55) * 0.95
	return _pack_wav(out, false)
