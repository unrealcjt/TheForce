extends Control
## 2D AVG 角色立绘渲染器：
## 自动映射所有剧本差分标签到已生成的透明 RGBA 立绘，支持说话高亮放大、聆听压暗与零代码扩展更多独立表情。

const PORTRAIT_TEXTURE_MAP: Dictionary = {
	# 兰斯（轻松/常规 vs 凝重/震惊）
	"lance_normal": "res://assets/vn/portraits/lance_normal.png",
	"lance_smirk": "res://assets/vn/portraits/lance_normal.png",
	"lance_tired": "res://assets/vn/portraits/lance_serious.png",
	"lance_serious": "res://assets/vn/portraits/lance_serious.png",
	"lance_surprised": "res://assets/vn/portraits/lance_serious.png",
	"lance_shocked": "res://assets/vn/portraits/lance_serious.png",
	# 艾琳（俏皮/常规 vs 严肃/惊愕）
	"erin_normal": "res://assets/vn/portraits/erin_normal.png",
	"erin_busy": "res://assets/vn/portraits/erin_normal.png",
	"erin_smug": "res://assets/vn/portraits/erin_normal.png",
	"erin_excited": "res://assets/vn/portraits/erin_normal.png",
	"erin_annoyed": "res://assets/vn/portraits/erin_serious.png",
	"erin_flustered": "res://assets/vn/portraits/erin_serious.png",
	"erin_serious": "res://assets/vn/portraits/erin_serious.png",
	"erin_shocked": "res://assets/vn/portraits/erin_serious.png",
	# 卡西乌斯（守礼/坚定 vs 动摇/信仰崩塌）
	"cassius_polite": "res://assets/vn/portraits/cassius_polite.png",
	"cassius_serious": "res://assets/vn/portraits/cassius_polite.png",
	"cassius_stern": "res://assets/vn/portraits/cassius_polite.png",
	"cassius_surprised": "res://assets/vn/portraits/cassius_shaken.png",
	"cassius_hesitant": "res://assets/vn/portraits/cassius_shaken.png",
	"cassius_shocked": "res://assets/vn/portraits/cassius_shaken.png",
	"cassius_shaken": "res://assets/vn/portraits/cassius_shaken.png",
	# 雷恩（冷静分析/微笑 vs 严肃拔剑/电磁警戒）
	"rhein_normal": "res://assets/vn/portraits/rhein_normal.png",
	"rhein_smirk": "res://assets/vn/portraits/rhein_normal.png",
	"rhein_serious": "res://assets/vn/portraits/rhein_serious.png",
	"rhein_shocked": "res://assets/vn/portraits/rhein_serious.png",
	# 薇拉（优雅从容 vs 肃穆觉醒/引力展开）
	"vera_normal": "res://assets/vn/portraits/vera_normal.png",
	"vera_smirk": "res://assets/vn/portraits/vera_normal.png",
	"vera_serious": "res://assets/vn/portraits/vera_serious.png",
	"vera_shocked": "res://assets/vn/portraits/vera_serious.png",
	# 沉默司铎（远古面具守望者 / 面具碎裂真容）
	"archivist_normal": "res://assets/vn/portraits/archivist_normal.png",
	"archivist_serious": "res://assets/vn/portraits/archivist_normal.png",
	"archivist_unmasked": "res://assets/vn/portraits/archivist_unmasked.png",
}

var _portrait_id: String = ""
var _is_active: bool = false
var _texture: Texture2D = null
var _tex_cache: Dictionary = {}
var _tween: Tween = null
var _base_pos_y: float = 0.0
var _base_pos_initialized: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_portrait(portrait_id: String, active: bool) -> void:
	if not _base_pos_initialized:
		_base_pos_y = position.y
		_base_pos_initialized = true

	_portrait_id = portrait_id
	_is_active = active
	if portrait_id.is_empty():
		visible = false
		return

	var was_hidden := not visible
	visible = true
	_texture = _resolve_portrait_texture(portrait_id)

	var target_mod := Color(1.0, 1.0, 1.0, 1.0) if active else Color(0.56, 0.58, 0.66, 0.90)
	var target_scale := Vector2(1.04, 1.04) if active else Vector2(0.96, 0.96)
	var target_y := _base_pos_y - 10.0 if active else _base_pos_y + 4.0

	if _tween != null and _tween.is_valid():
		_tween.kill()

	if was_hidden:
		modulate = Color(target_mod.r, target_mod.g, target_mod.b, 0.0)
		scale = target_scale * 0.96
		position.y = target_y + 18.0

	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate", target_mod, 0.22)
	_tween.tween_property(self, "scale", target_scale, 0.22)
	_tween.tween_property(self, "position:y", target_y, 0.22)
	queue_redraw()


func _draw() -> void:
	if not visible or _texture == null:
		return
	var s := size
	var ts := _texture.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	# 等比缩放贴底居中绘制，确保角色自然站立在对话框后方
	var scale_f := minf(s.x / ts.x, s.y / ts.y)
	var draw_size := ts * scale_f
	var draw_pos := Vector2((s.x - draw_size.x) * 0.5, s.y - draw_size.y)
	draw_texture_rect(_texture, Rect2(draw_pos, draw_size), false)


func _resolve_portrait_texture(portrait_id: String) -> Texture2D:
	if _tex_cache.has(portrait_id):
		return _tex_cache[portrait_id] as Texture2D

	# 优先查找精确路径 res://assets/vn/portraits/<portrait_id>.png，其次查映射表
	var exact_path := "res://assets/vn/portraits/%s.png" % portrait_id
	var chosen_path := exact_path if _file_available(exact_path) else String(PORTRAIT_TEXTURE_MAP.get(portrait_id, ""))
	if chosen_path.is_empty():
		var char_prefix := portrait_id.split("_", false, 1)[0]
		chosen_path = String(PORTRAIT_TEXTURE_MAP.get(char_prefix + "_normal", PORTRAIT_TEXTURE_MAP.get(char_prefix + "_polite", "")))

	var tex := _load_texture_safe(chosen_path)
	if tex != null:
		_tex_cache[portrait_id] = tex
	return tex


func _file_available(res_path: String) -> bool:
	return ResourceLoader.exists(res_path) or FileAccess.file_exists(ProjectSettings.globalize_path(res_path))


func _load_texture_safe(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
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
