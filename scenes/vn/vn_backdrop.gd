extends Control
## 2D AVG 场景背景渲染器：
## 优先加载 res://assets/vn/backgrounds/*.png 正式插画，并叠加实时动态细雨、暗角与剧情演出特效。

const BG_TEXTURE_MAP: Dictionary = {
	"bg_alchemy_shop_dusk": "res://assets/vn/backgrounds/bg_alchemy_shop_dusk.png",
	"bg_mine_entrance_nightfall": "res://assets/vn/backgrounds/bg_mine_entrance_nightfall.png",
	"bg_alchemy_shop_night": "res://assets/vn/backgrounds/bg_alchemy_shop_night.png",
	"bg_graystone_bridge_mist": "res://assets/vn/backgrounds/bg_graystone_bridge_mist.png",
	"bg_observatory_night": "res://assets/vn/backgrounds/bg_observatory_night.png",
	"bg_spire_hearth_hall": "res://assets/vn/backgrounds/bg_spire_hearth_hall.png",
	"bg_spire_apex_core": "res://assets/vn/backgrounds/bg_spire_apex_core.png",
}

var current_bg_id: String = "bg_alchemy_shop_dusk"
var _textures: Dictionary = {}
var _current_tex: Texture2D = null
var _prev_tex: Texture2D = null
var _crossfade: float = 1.0
var _time: float = 0.0
var _flash_color: Color = Color(0, 0, 0, 0)
var _flash_alpha: float = 0.0
var _four_force_pulse: float = 0.0
var _rain_seeds: Array[Vector3] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 4072
	for i in range(64):
		_rain_seeds.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.6, 1.4)))
	_current_tex = _get_bg_texture(current_bg_id)


func set_backdrop(bg_id: String) -> void:
	if bg_id.is_empty():
		return
	var next_tex := _get_bg_texture(bg_id)
	if bg_id != current_bg_id and _current_tex != null:
		_prev_tex = _current_tex
		_crossfade = 0.0
	current_bg_id = bg_id
	_current_tex = next_tex
	queue_redraw()


func trigger_fx(fx_name: String) -> void:
	match fx_name:
		"four_force_flash":
			_four_force_pulse = 1.0
		"blade_glow":
			_flash_color = Color(0.28, 0.72, 1.0, 1.0)
			_flash_alpha = 0.45
		"compass_alarm":
			_flash_color = Color(0.95, 0.32, 0.20, 1.0)
			_flash_alpha = 0.35
		"repulsion_burst":
			_flash_color = Color(0.55, 0.25, 0.92, 1.0)
			_flash_alpha = 0.65
		"battle_flash":
			_flash_color = Color(0.95, 0.45, 0.22, 1.0)
			_flash_alpha = 0.55


func _process(delta: float) -> void:
	_time += delta
	if _crossfade < 1.0:
		_crossfade = minf(1.0, _crossfade + delta * 2.2)
	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 1.6)
	if _four_force_pulse > 0.0:
		_four_force_pulse = maxf(0.0, _four_force_pulse - delta * 0.9)
	queue_redraw()


func _draw() -> void:
	var s := size
	if s.x <= 1.0 or s.y <= 1.0:
		return

	if _prev_tex != null and _crossfade < 1.0:
		_draw_cover_texture(_prev_tex, s, Color(1, 1, 1, 1.0))
	if _current_tex != null:
		_draw_cover_texture(_current_tex, s, Color(1, 1, 1, _crossfade))
	else:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.08, 0.08, 0.12, 1.0))

	# 矿坑外景叠加实时细雨；铁桥晨雾叠加衰变微尘；占星院叠加缓慢漂浮的星辉粒子
	if current_bg_id == "bg_mine_entrance_nightfall":
		_draw_rain_in_rect(Rect2(Vector2.ZERO, s), Color(0.68, 0.76, 0.92, 0.20))
	elif current_bg_id == "bg_graystone_bridge_mist":
		_draw_floating_anomalies(Rect2(Vector2.ZERO, s))
	elif current_bg_id == "bg_observatory_night" or current_bg_id == "bg_spire_hearth_hall" or current_bg_id == "bg_spire_apex_core":
		_draw_starlight_motes(Rect2(Vector2.ZERO, s))

	# 顶部状态栏压暗 + 底部对话框衬底暗角，保证字幕极高可读性
	draw_rect(Rect2(0, 0, s.x, 76), Color(0.02, 0.02, 0.04, 0.52))
	draw_rect(Rect2(0, s.y - 240, s.x, 240), Color(0.02, 0.02, 0.04, 0.42))

	# 四力流光演出
	if _four_force_pulse > 0.01:
		var cx := s.x * 0.5
		var cy := s.y * 0.42
		var colors: Array[Color] = [
			Color(0.56, 0.24, 0.92, _four_force_pulse * 0.70),
			Color(0.20, 0.78, 1.00, _four_force_pulse * 0.70),
			Color(1.00, 0.30, 0.16, _four_force_pulse * 0.70),
			Color(0.24, 0.92, 0.48, _four_force_pulse * 0.70),
		]
		for idx in range(4):
			var r := (1.0 - _four_force_pulse) * 320.0 + 48.0 + idx * 26.0
			draw_arc(Vector2(cx, cy), r, 0.0, TAU, 64, colors[idx], 3.5)

	# 闪光特效
	if _flash_alpha > 0.01:
		var fc := _flash_color
		fc.a = _flash_alpha
		draw_rect(Rect2(Vector2.ZERO, s), fc)


func _draw_cover_texture(tex: Texture2D, target_size: Vector2, tint: Color) -> void:
	var ts := tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var scale_factor := maxf(target_size.x / ts.x, target_size.y / ts.y)
	var draw_size := ts * scale_factor
	var offset := (target_size - draw_size) * 0.5
	draw_texture_rect(tex, Rect2(offset, draw_size), false, tint)


func _get_bg_texture(bg_id: String) -> Texture2D:
	if _textures.has(bg_id):
		return _textures[bg_id] as Texture2D
	if not BG_TEXTURE_MAP.has(bg_id):
		return null
	var res_path := String(BG_TEXTURE_MAP[bg_id])
	var tex := _load_texture_safe(res_path)
	if tex != null:
		_textures[bg_id] = tex
	return tex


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


func _draw_rain_in_rect(rect: Rect2, col: Color) -> void:
	for seed_v in _rain_seeds:
		var rx := rect.position.x + fmod(seed_v.x + _time * 0.06 * seed_v.z, 1.0) * rect.size.x
		var ry := rect.position.y + fmod(seed_v.y + _time * 0.85 * seed_v.z, 1.0) * rect.size.y
		draw_line(Vector2(rx, ry), Vector2(rx - 4.0, ry + 18.0), col, 1.2)


func _draw_floating_anomalies(rect: Rect2) -> void:
	for i in range(mini(34, _rain_seeds.size())):
		var sv := _rain_seeds[i]
		var px := rect.position.x + fmod(sv.x + sin(_time * 0.4 + i) * 0.015 + 1.0, 1.0) * rect.size.x
		var py := rect.position.y + fmod(sv.y - _time * 0.055 * sv.z + 10.0, 1.0) * rect.size.y
		var col := Color(0.32, 0.94, 0.62, 0.34) if i % 2 == 0 else Color(0.86, 0.44, 0.28, 0.28)
		draw_circle(Vector2(px, py), 1.8 + sv.z * 1.1, col)


func _draw_starlight_motes(rect: Rect2) -> void:
	for i in range(mini(28, _rain_seeds.size())):
		var sv := _rain_seeds[i]
		var px := rect.position.x + fmod(sv.x + cos(_time * 0.22 + i) * 0.012 + 1.0, 1.0) * rect.size.x
		var py := rect.position.y + fmod(sv.y - _time * 0.025 * sv.z + 10.0, 1.0) * rect.size.y
		var pulse := 0.22 + 0.22 * sin(_time * 2.4 + i * 0.9)
		var col := Color(0.76, 0.56, 1.0, pulse) if i % 2 == 0 else Color(0.95, 0.86, 0.58, pulse)
		draw_circle(Vector2(px, py), 1.6 + sv.z * 0.9, col)
