extends Control
## 次世代暗黑奇幻 3D 战斗飘字与战术铭文横幅层（FloatingCombatText v2.0）：
## - 告别廉价默认无衬线大黑框文字：采用编辑级衬线/宋体排版 + 专属金属竖向渐变流光着色器（combat_text_metallic.gdshader）
## - 伤害数字：斜体雕琢数字 + 抛物线弹道物理 + 暴击/破甲横斩微芒与菱形徽记
## - 战术提示：羽化墨色丝绸底带 + 中心展开极细鎏金铭文双线 + 几何炼金菱徽 + 主副双行排版
## - 零分配对象池：24 个伤害数字槽 + 6 个战术横幅槽全场复用，高频连招/群伤零 GC 卡顿

const TEXT_SHADER: Shader = preload("res://shaders/combat_text_metallic.gdshader")

const DAMAGE_POOL_SIZE := 24
const CALLOUT_POOL_SIZE := 6

# 每种力量的三段金属炼金渐变色板（top 高光 / mid 主色 / bottom 沉底 / accent 铭文细线）
const ELEMENT_PALETTES: Dictionary = {
	"G": {
		"top": Color(0.95, 0.88, 1.0, 1.0),
		"mid": Color(0.72, 0.44, 0.98, 1.0),
		"bot": Color(0.36, 0.16, 0.62, 1.0),
		"accent": Color(0.78, 0.56, 1.0, 1.0),
	},
	"E": {
		"top": Color(0.92, 0.99, 1.0, 1.0),
		"mid": Color(0.32, 0.86, 0.98, 1.0),
		"bot": Color(0.10, 0.44, 0.68, 1.0),
		"accent": Color(0.46, 0.92, 1.0, 1.0),
	},
	"S": {
		"top": Color(1.0, 0.95, 0.82, 1.0),
		"mid": Color(0.98, 0.46, 0.24, 1.0),
		"bot": Color(0.58, 0.16, 0.08, 1.0),
		"accent": Color(1.0, 0.64, 0.34, 1.0),
	},
	"W": {
		"top": Color(0.90, 1.0, 0.94, 1.0),
		"mid": Color(0.30, 0.92, 0.58, 1.0),
		"bot": Color(0.10, 0.48, 0.28, 1.0),
		"accent": Color(0.44, 0.98, 0.68, 1.0),
	},
	"unification": {
		"top": Color(1.0, 0.99, 0.92, 1.0),
		"mid": Color(0.94, 0.84, 0.54, 1.0),
		"bot": Color(0.54, 0.42, 0.20, 1.0),
		"accent": Color(1.0, 0.92, 0.64, 1.0),
	},
	"physical": {
		"top": Color(0.98, 0.97, 0.94, 1.0),
		"mid": Color(0.82, 0.80, 0.75, 1.0),
		"bot": Color(0.48, 0.46, 0.44, 1.0),
		"accent": Color(0.88, 0.84, 0.74, 1.0),
	},
	"player_hurt": {
		"top": Color(1.0, 0.82, 0.82, 1.0),
		"mid": Color(0.94, 0.26, 0.28, 1.0),
		"bot": Color(0.48, 0.08, 0.12, 1.0),
		"accent": Color(0.96, 0.34, 0.34, 1.0),
	},
}

var _num_font: FontVariation = null
var _title_font: FontVariation = null
var _sub_font: FontVariation = null

var _dmg_pool: Array[Dictionary] = []
var _callout_pool: Array[Dictionary] = []
var _dmg_cursor: int = 0
var _callout_cursor: int = 0
var _scatter_index: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_typography_fonts()
	_build_pools()
	EventBus.floating_damage_requested.connect(_on_floating_damage)
	EventBus.floating_callout_requested.connect(_on_floating_callout)


func _build_typography_fonts() -> void:
	# 1. 伤害数字字体：锐利衬线数字 + 微倾动势 + 轻度加粗
	var base_num := SystemFont.new()
	base_num.font_names = PackedStringArray([
		"Georgia", "Cambria", "Palatino Linotype", "Times New Roman", "Microsoft YaHei UI"
	])
	base_num.font_weight = 700
	base_num.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	base_num.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO

	_num_font = FontVariation.new()
	_num_font.base_font = base_num
	_num_font.variation_embolden = 0.20
	_num_font.variation_transform = Transform2D(Vector2(0.96, 0.0), Vector2(-0.10, 1.0), Vector2.ZERO)
	_num_font.spacing_glyph = 1

	# 2. 战术铭文主标题字体：古典宋体/明朝衬线 + 宽字距（暗黑奇幻高级铭文感）
	var base_title := SystemFont.new()
	base_title.font_names = PackedStringArray([
		"Source Han Serif SC", "Noto Serif SC", "STZhongsong", "FZShuSong-Z01", "SimSun", "Georgia", "Microsoft YaHei UI"
	])
	base_title.font_weight = 700
	base_title.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

	_title_font = FontVariation.new()
	_title_font.base_font = base_title
	_title_font.variation_embolden = 0.24
	_title_font.spacing_glyph = 4

	# 3. 战术副标签字体：克制细雅字距
	var base_sub := SystemFont.new()
	base_sub.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Segoe UI", "PingFang SC"
	])
	base_sub.font_weight = 600

	_sub_font = FontVariation.new()
	_sub_font.base_font = base_sub
	_sub_font.spacing_glyph = 2


func _make_metallic_label(font_res: Font, outline_px: int) -> Dictionary:
	var lbl := Label.new()
	lbl.visible = false
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", font_res)
	# 主色固定纯白，由着色器绘制金属三段渐变；描边与投影保持极暗炭黑，着色器自动放行不染色
	lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.055, 0.92))
	lbl.add_theme_constant_override("outline_size", outline_px)
	lbl.add_theme_color_override("font_shadow_color", Color(0.01, 0.01, 0.025, 0.78))
	lbl.add_theme_constant_override("shadow_offset_x", 0)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
	lbl.add_theme_constant_override("shadow_outline_size", 3)

	var mat := ShaderMaterial.new()
	mat.shader = TEXT_SHADER
	lbl.material = mat
	add_child(lbl)
	return {"label": lbl, "mat": mat}


func _build_pools() -> void:
	for _i in range(DAMAGE_POOL_SIZE):
		var pack := _make_metallic_label(_num_font, 3)
		_dmg_pool.append({
			"active": false,
			"label": pack["label"],
			"mat": pack["mat"],
			"world_pos": Vector3.ZERO,
			"elapsed": 0.0,
			"duration": 0.95,
			"screen_pos": Vector2.ZERO,
			"offset": Vector2.ZERO,
			"vel": Vector2.ZERO,
			"gravity": 220.0,
			"is_crit": false,
			"is_player_hurt": false,
			"accent": Color.WHITE,
			"alpha": 0.0,
			"scale": 1.0,
		})

	for _i in range(CALLOUT_POOL_SIZE):
		var title_pack := _make_metallic_label(_title_font, 3)
		var sub_lbl := Label.new()
		sub_lbl.visible = false
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sub_lbl.add_theme_font_override("font", _sub_font)
		sub_lbl.add_theme_font_size_override("font_size", 12)
		sub_lbl.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78, 0.96))
		sub_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.90))
		sub_lbl.add_theme_constant_override("outline_size", 2)
		add_child(sub_lbl)

		_callout_pool.append({
			"active": false,
			"title_label": title_pack["label"],
			"title_mat": title_pack["mat"],
			"sub_label": sub_lbl,
			"has_sub": false,
			"world_pos": Vector3.ZERO,
			"elapsed": 0.0,
			"duration": 1.40,
			"screen_pos": Vector2.ZERO,
			"banner_half_w": 96.0,
			"banner_half_h": 22.0,
			"accent": Color(0.95, 0.84, 0.48, 1.0),
			"alpha": 0.0,
			"expand": 0.0,
			"y_stack": 0.0,
		})


func get_active_count() -> int:
	var c := 0
	for it in _dmg_pool:
		if bool(it["active"]):
			c += 1
	for it in _callout_pool:
		if bool(it["active"]):
			c += 1
	return c


func _apply_palette(mat: ShaderMaterial, pal: Dictionary, sheen_str: float) -> void:
	mat.set_shader_parameter("top_color", pal["top"])
	mat.set_shader_parameter("mid_color", pal["mid"])
	mat.set_shader_parameter("bottom_color", pal["bot"])
	mat.set_shader_parameter("sheen_color", Color(1.0, 0.99, 0.94, 1.0))
	mat.set_shader_parameter("sheen_strength", sheen_str)
	mat.set_shader_parameter("sheen_progress", -0.45)


func _on_floating_damage(world_pos: Vector3, amount: float, element: String, is_crit: bool, is_player_hurt: bool) -> void:
	var slot: Dictionary = _dmg_pool[_dmg_cursor]
	_dmg_cursor = (_dmg_cursor + 1) % DAMAGE_POOL_SIZE

	var val := maxi(1, int(round(amount)))
	var pal_key := "player_hurt" if is_player_hurt else (element if ELEMENT_PALETTES.has(element) else "physical")
	var pal: Dictionary = ELEMENT_PALETTES[pal_key]

	var lbl := slot["label"] as Label
	var mat := slot["mat"] as ShaderMaterial
	var font_size := 25 if is_player_hurt else (31 if is_crit else 21)
	lbl.text = "-%d" % val if is_player_hurt else "%d" % val
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_constant_override("outline_size", 3 if (is_crit or is_player_hurt) else 2)
	lbl.reset_size()
	var sz := lbl.get_minimum_size()
	lbl.size = sz
	lbl.pivot_offset = sz * 0.5

	_apply_palette(mat, pal, 0.72 if is_crit else 0.28)
	mat.set_shader_parameter("label_size", Vector2(maxf(sz.x, 12.0), maxf(sz.y, 12.0)))

	# 确定性交错弹道散射，避免高频连段/DoT 重叠成一团
	_scatter_index = (_scatter_index + 1) % 7
	var side_sign := -1.0 if (_scatter_index % 2 == 0) else 1.0
	var spread_x := float(_scatter_index - 3) * 14.0 + randf_range(-6.0, 6.0)
	var vx := side_sign * randf_range(26.0, 54.0) if not is_player_hurt else randf_range(-16.0, 16.0)
	var vy := -128.0 if is_crit else (-96.0 if not is_player_hurt else -36.0)

	slot["active"] = true
	slot["world_pos"] = world_pos
	slot["elapsed"] = 0.0
	slot["duration"] = 1.12 if is_crit else (0.96 if is_player_hurt else 0.88)
	slot["offset"] = Vector2(spread_x, randf_range(-8.0, 4.0))
	slot["vel"] = Vector2(vx, vy)
	slot["gravity"] = 195.0 if not is_player_hurt else 110.0
	slot["is_crit"] = is_crit
	slot["is_player_hurt"] = is_player_hurt
	slot["accent"] = pal["accent"]
	_update_damage_slot(slot, 0.0)
	queue_redraw()


func _parse_callout_text(raw: String) -> Dictionary:
	# 剥离粗放 ASCII 装饰符号，优雅拆分主标题与副标签
	var clean := raw.strip_edges()
	for sym in ["★", "◆", "☆", "◇", "✦"]:
		clean = clean.replace(sym, "")
	clean = clean.strip_edges()

	var title := clean
	var sub := ""
	if clean.contains("！"):
		var parts := clean.split("！", false, 1)
		title = parts[0].strip_edges()
		if parts.size() > 1:
			sub = parts[1].strip_edges()
	elif clean.contains("·"):
		var parts := clean.split("·", false, 1)
		title = parts[0].strip_edges()
		if parts.size() > 1:
			sub = parts[1].strip_edges()
	elif clean.contains("+"):
		var idx := clean.find("+")
		if idx > 1:
			title = clean.substr(0, idx).strip_edges()
			sub = clean.substr(idx).strip_edges()
	elif clean.contains(" "):
		var parts := clean.split(" ", false, 1)
		title = parts[0].strip_edges()
		if parts.size() > 1:
			sub = parts[1].strip_edges()

	if sub.begins_with("(") and sub.ends_with(")"):
		sub = sub.substr(1, sub.length() - 2)
	return {"title": title, "sub": sub}


func _on_floating_callout(world_pos: Vector3, text: String, color: Color, scale_mult: float) -> void:
	# 错开同时出现的战术横幅高度，避免重叠
	var stack_level := 0
	for existing in _callout_pool:
		if bool(existing["active"]) and float(existing["elapsed"]) < 0.75:
			stack_level += 1

	var slot: Dictionary = _callout_pool[_callout_cursor]
	_callout_cursor = (_callout_cursor + 1) % CALLOUT_POOL_SIZE

	var parsed := _parse_callout_text(text)
	var title_txt := String(parsed["title"])
	var sub_txt := String(parsed["sub"])

	var t_lbl := slot["title_label"] as Label
	var t_mat := slot["title_mat"] as ShaderMaterial
	var s_lbl := slot["sub_label"] as Label

	var title_size := int(round(20.0 * clampf(scale_mult, 0.92, 1.32)))
	t_lbl.text = title_txt
	t_lbl.add_theme_font_size_override("font_size", title_size)
	t_lbl.reset_size()
	var t_sz := t_lbl.get_minimum_size()
	t_lbl.size = t_sz
	t_lbl.pivot_offset = t_sz * 0.5

	var has_sub := not sub_txt.is_empty()
	s_lbl.text = sub_txt
	var s_sz := Vector2.ZERO
	if has_sub:
		s_lbl.reset_size()
		s_sz = s_lbl.get_minimum_size()
		s_lbl.size = s_sz
		s_lbl.pivot_offset = s_sz * 0.5

	var pal := {
		"top": color.lightened(0.62),
		"mid": color.lightened(0.10),
		"bot": color.darkened(0.36),
	}
	_apply_palette(t_mat, pal, 0.85)
	t_mat.set_shader_parameter("label_size", Vector2(maxf(t_sz.x, 24.0), maxf(t_sz.y, 18.0)))

	slot["active"] = true
	slot["has_sub"] = has_sub
	slot["world_pos"] = world_pos
	slot["elapsed"] = 0.0
	slot["duration"] = 1.48 if scale_mult >= 1.25 else 1.26
	slot["accent"] = color.lightened(0.20)
	slot["banner_half_w"] = maxf(maxf(t_sz.x, s_sz.x) * 0.5 + 34.0, 82.0)
	slot["banner_half_h"] = (t_sz.y + (s_sz.y + 4.0 if has_sub else 0.0)) * 0.5 + 8.0
	slot["y_stack"] = -float(stack_level) * 44.0
	_update_callout_slot(slot, 0.0)
	queue_redraw()


func _process(delta: float) -> void:
	var any_active := false
	for slot in _dmg_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		if float(slot["elapsed"]) >= float(slot["duration"]):
			slot["active"] = false
			(slot["label"] as Label).visible = false
			continue
		_update_damage_slot(slot, delta)
		any_active = true

	for slot in _callout_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		if float(slot["elapsed"]) >= float(slot["duration"]):
			slot["active"] = false
			(slot["title_label"] as Label).visible = false
			(slot["sub_label"] as Label).visible = false
			continue
		_update_callout_slot(slot, delta)
		any_active = true

	if any_active:
		queue_redraw()


func _update_damage_slot(slot: Dictionary, delta: float) -> void:
	var lbl := slot["label"] as Label
	var mat := slot["mat"] as ShaderMaterial
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		lbl.visible = false
		slot["alpha"] = 0.0
		return

	var wpos: Vector3 = slot["world_pos"]
	if cam.is_position_behind(wpos):
		lbl.visible = false
		slot["alpha"] = 0.0
		return

	var elapsed := float(slot["elapsed"])
	var dur := maxf(float(slot["duration"]), 0.01)
	var t := clampf(elapsed / dur, 0.0, 1.0)

	# 抛物线弹道位移：起手干脆跃起，最高点短暂悬停清晰可读，随后轻缓散去
	var vel: Vector2 = slot["vel"]
	var off: Vector2 = slot["offset"]
	if delta > 0.0:
		vel.x = lerpf(vel.x, 0.0, clampf(delta * 4.2, 0.0, 1.0))
		vel.y = minf(vel.y + float(slot["gravity"]) * delta, 24.0 if bool(slot["is_player_hurt"]) else -6.0)
		off += vel * delta
		slot["vel"] = vel
		slot["offset"] = off

	var screen_pos := cam.unproject_position(wpos) + off
	if bool(slot["is_player_hurt"]) and t < 0.25:
		screen_pos.x += sin(elapsed * 58.0) * (1.0 - t / 0.25) * 4.5

	# 干脆弹性缩放（不做廉价过度膨胀）
	var pop_scale := 1.0
	if bool(slot["is_crit"]):
		if t < 0.11:
			pop_scale = lerpf(1.48, 0.96, t / 0.11)
		elif t < 0.22:
			pop_scale = lerpf(0.96, 1.06, (t - 0.11) / 0.11)
		else:
			pop_scale = lerpf(1.06, 0.94, (t - 0.22) / 0.78)
	else:
		if t < 0.10:
			pop_scale = lerpf(1.24, 1.0, t / 0.10)
		else:
			pop_scale = lerpf(1.0, 0.90, (t - 0.10) / 0.90)

	var alpha := 1.0
	if t < 0.06:
		alpha = t / 0.06
	elif t > 0.68:
		alpha = clampf(1.0 - (t - 0.68) / 0.32, 0.0, 1.0)

	# 金属扫光进度
	var sheen := lerpf(-0.35, 1.55, clampf(t / 0.42, 0.0, 1.0))
	mat.set_shader_parameter("sheen_progress", sheen)

	lbl.visible = true
	lbl.scale = Vector2.ONE * pop_scale
	lbl.modulate.a = alpha
	lbl.position = screen_pos - lbl.size * 0.5

	slot["screen_pos"] = screen_pos
	slot["alpha"] = alpha
	slot["scale"] = pop_scale


func _update_callout_slot(slot: Dictionary, _delta: float) -> void:
	var t_lbl := slot["title_label"] as Label
	var t_mat := slot["title_mat"] as ShaderMaterial
	var s_lbl := slot["sub_label"] as Label
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		t_lbl.visible = false
		s_lbl.visible = false
		slot["alpha"] = 0.0
		return

	var wpos: Vector3 = slot["world_pos"]
	if cam.is_position_behind(wpos):
		t_lbl.visible = false
		s_lbl.visible = false
		slot["alpha"] = 0.0
		return

	var elapsed := float(slot["elapsed"])
	var dur := maxf(float(slot["duration"]), 0.01)
	var t := clampf(elapsed / dur, 0.0, 1.0)

	var base_screen := cam.unproject_position(wpos)
	# 限制在屏幕可视安全区内，防止角色贴边跳跃或近身时战术铭文裁出画外
	var vp_size := get_viewport_rect().size
	var half_w := float(slot["banner_half_w"])
	var lift := 36.0 * (1.0 - pow(1.0 - t, 2.6))
	var center := Vector2(
		clampf(base_screen.x, half_w + 18.0, maxf(half_w + 18.0, vp_size.x - half_w - 18.0)),
		clampf(base_screen.y - 34.0 + float(slot["y_stack"]) - lift, 96.0, maxf(96.0, vp_size.y - 140.0))
	)

	var expand := 1.0 - pow(1.0 - clampf(t / 0.16, 0.0, 1.0), 3.0)
	var alpha := 1.0
	if t < 0.10:
		alpha = t / 0.10
	elif t > 0.72:
		alpha = clampf(1.0 - (t - 0.72) / 0.28, 0.0, 1.0)

	var title_scale := lerpf(1.12, 1.0, clampf(t / 0.16, 0.0, 1.0))
	var sheen := lerpf(-0.35, 1.65, clampf((t - 0.04) / 0.44, 0.0, 1.0))
	t_mat.set_shader_parameter("sheen_progress", sheen)

	var has_sub := bool(slot["has_sub"])
	var title_y := center.y - (7.0 if has_sub else 0.0)
	t_lbl.visible = true
	t_lbl.scale = Vector2.ONE * title_scale
	t_lbl.modulate.a = alpha
	t_lbl.position = Vector2(center.x, title_y) - t_lbl.size * 0.5

	if has_sub:
		s_lbl.visible = true
		s_lbl.modulate.a = alpha * clampf((t - 0.06) / 0.12, 0.0, 1.0)
		s_lbl.position = Vector2(center.x, center.y + t_lbl.size.y * 0.44 + 3.0) - s_lbl.size * 0.5
	else:
		s_lbl.visible = false

	slot["screen_pos"] = center
	slot["alpha"] = alpha
	slot["expand"] = expand


func _draw() -> void:
	# 1. 暴击 / 破甲 / 魔法爆发伤害背后的极细横斩微芒与菱形徽记（瞬闪即逝，不堆砌杂乱感）
	for slot in _dmg_pool:
		if not bool(slot["active"]) or not bool(slot["is_crit"]):
			continue
		var t := clampf(float(slot["elapsed"]) / maxf(float(slot["duration"]), 0.01), 0.0, 1.0)
		if t > 0.34:
			continue
		var alpha := float(slot["alpha"]) * (1.0 - t / 0.34)
		if alpha <= 0.01:
			continue
		var p: Vector2 = slot["screen_pos"]
		var acc: Color = slot["accent"]
		var flare_w := lerpf(26.0, 56.0, t / 0.34)
		var c_mid := Color(acc.r, acc.g, acc.b, alpha * 0.62)
		var c_tip := Color(acc.r, acc.g, acc.b, 0.0)
		# 左右渐隐极细锐利剑芒
		var pts := PackedVector2Array([
			p + Vector2(-flare_w, 0.0),
			p + Vector2(0.0, -2.0),
			p + Vector2(flare_w, 0.0),
			p + Vector2(0.0, 2.0),
		])
		var cols := PackedColorArray([c_tip, c_mid, c_tip, c_mid])
		draw_polygon(pts, cols)
		_draw_alchemy_diamond(p + Vector2(-26.0, 0.0), 3.6, Color(1.0, 0.96, 0.84, alpha * 0.85))

	# 2. 战术铭文横幅：羽化暗墨丝绸底带 + 中心展开极细鎏金双线 + 两侧炼金菱徽
	for slot in _callout_pool:
		if not bool(slot["active"]):
			continue
		var alpha := float(slot["alpha"])
		if alpha <= 0.01:
			continue
		var c: Vector2 = slot["screen_pos"]
		var exp_k := float(slot["expand"])
		var hw := float(slot["banner_half_w"]) * lerpf(0.35, 1.0, exp_k)
		var hh := float(slot["banner_half_h"])
		var acc: Color = slot["accent"]

		# 羽化暗墨底带（中段深邃，左右渐隐融入场景，彻底告别僵硬方块）
		var inner_w := hw * 0.56
		var bg_center := Color(0.03, 0.035, 0.06, alpha * 0.72)
		var bg_edge := Color(0.03, 0.035, 0.06, 0.0)
		var strip_pts := PackedVector2Array([
			c + Vector2(-hw, -hh), c + Vector2(-inner_w, -hh), c + Vector2(-inner_w, hh), c + Vector2(-hw, hh),
		])
		draw_polygon(strip_pts, PackedColorArray([bg_edge, bg_center, bg_center, bg_edge]))
		var mid_pts := PackedVector2Array([
			c + Vector2(-inner_w, -hh), c + Vector2(inner_w, -hh), c + Vector2(inner_w, hh), c + Vector2(-inner_w, hh),
		])
		draw_polygon(mid_pts, PackedColorArray([bg_center, bg_center, bg_center, bg_center]))
		var right_pts := PackedVector2Array([
			c + Vector2(inner_w, -hh), c + Vector2(hw, -hh), c + Vector2(hw, hh), c + Vector2(inner_w, hh),
		])
		draw_polygon(right_pts, PackedColorArray([bg_center, bg_edge, bg_edge, bg_center]))

		# 上下极细渐隐鎏金/元素铭文细线
		var line_w := hw * 0.96
		var line_mid := Color(acc.r, acc.g, acc.b, alpha * 0.85)
		var line_tip := Color(acc.r, acc.g, acc.b, 0.0)
		for y_sign in [-1.0, 1.0]:
			var ly: float = c.y + float(y_sign) * (hh - 1.0)
			var lpts := PackedVector2Array([
				Vector2(c.x - line_w, ly),
				Vector2(c.x, ly - 0.85),
				Vector2(c.x + line_w, ly),
				Vector2(c.x, ly + 0.85),
			])
			draw_polygon(lpts, PackedColorArray([line_tip, line_mid, line_tip, line_mid]))

		# 左右极细几何炼金菱徽
		var dia_x := maxf(hw - 18.0, 32.0)
		var dia_col := Color(acc.r, acc.g, acc.b, alpha * 0.90)
		_draw_alchemy_diamond(c + Vector2(-dia_x, 0.0), 4.2, dia_col)
		_draw_alchemy_diamond(c + Vector2(dia_x, 0.0), 4.2, dia_col)


func _draw_alchemy_diamond(center: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0.0, -r),
		center + Vector2(r * 0.85, 0.0),
		center + Vector2(0.0, r),
		center + Vector2(-r * 0.85, 0.0),
	])
	draw_colored_polygon(pts, col)
