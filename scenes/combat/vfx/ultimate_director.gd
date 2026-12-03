extends CanvasLayer
## 电影级大招全屏冲击与鎏金铭文横幅导演（UltimateDirector v5.0）：
## - 监听 EventBus.ultimate_cinematic_requested("cast" / "impact" / "collapse")，
##   将 3D 施法中心实时投影到屏幕 UV，同步驱动径向动态模糊、色散震波环、暗黑高对比冲击帧与影院黑边；
## - 在屏幕上沿偏左优雅切入「暗墨丝绸底带 + 展开鎏金双线 + 宽字距古典大招名」铭文横幅，丝毫不遮挡战斗中心！

const SCREEN_FX_SHADER: Shader = preload("res://shaders/ultimate_screen_fx.gdshader")
const METALLIC_TEXT_SHADER: Shader = preload("res://shaders/combat_text_metallic.gdshader")

var _fx_rect: ColorRect = null
var _fx_mat: ShaderMaterial = null

var _banner_root: Control = null
var _banner_bg_tex: TextureRect = null
var _banner_top_rule: TextureRect = null
var _banner_bot_rule: TextureRect = null
var _banner_top_grad: Gradient = null
var _banner_bot_grad: Gradient = null
var _banner_title: Label = null
var _banner_sub: Label = null
var _banner_title_mat: ShaderMaterial = null
var _banner_font_title: Font = null
var _banner_font_sub: Font = null

var _epicenter_world: Vector3 = Vector3.ZERO
var _has_active_fx: bool = false
var _radial_blur: float = 0.0
var _shock_radius: float = 0.0
var _shock_strength: float = 0.0
var _shock_active: bool = false
var _impact_punch: float = 0.0
var _vignette: float = 0.0
var _letterbox: float = 0.0
var _letterbox_target: float = 0.0
var _letterbox_hold: float = 0.0
var _banner_timer: float = 0.0
var _banner_dur: float = 1.65


func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_fonts()
	_build_screen_fx()
	_build_banner()
	EventBus.ultimate_cinematic_requested.connect(_on_ultimate_cinematic)


func _load_fonts() -> void:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Source Han Serif SC", "Noto Serif CJK SC", "STZhongsong", "SimSun", "Georgia"])
	sf.font_weight = 700
	_banner_font_title = sf

	var sub_f := SystemFont.new()
	sub_f.font_names = PackedStringArray(["Georgia", "Cambria", "Times New Roman", "Microsoft YaHei"])
	sub_f.font_italic = true
	sub_f.font_weight = 600
	_banner_font_sub = sub_f


func _build_screen_fx() -> void:
	_fx_rect = ColorRect.new()
	_fx_rect.name = "UltimateScreenFX"
	_fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = SCREEN_FX_SHADER
	_fx_rect.material = _fx_mat
	_fx_rect.visible = false
	add_child(_fx_rect)


func _build_banner() -> void:
	_banner_root = Control.new()
	_banner_root.name = "UltimateBannerRoot"
	_banner_root.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_root.offset_top = 46.0
	_banner_root.offset_bottom = 132.0
	_banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_root.visible = false
	add_child(_banner_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_root.add_child(center)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(box)

	# Feathered horizontal gold/element hairline rules (zero harsh box edges!)
	_banner_top_grad = Gradient.new()
	_banner_top_grad.offsets = PackedFloat32Array([0.0, 0.22, 0.78, 1.0])
	_banner_top_grad.colors = PackedColorArray([
		Color(0.95, 0.82, 0.46, 0.0),
		Color(0.95, 0.82, 0.46, 0.88),
		Color(0.95, 0.82, 0.46, 0.88),
		Color(0.95, 0.82, 0.46, 0.0),
	])
	var top_tex := GradientTexture2D.new()
	top_tex.gradient = _banner_top_grad
	top_tex.width = 256
	top_tex.height = 2
	top_tex.fill_from = Vector2(0.0, 0.5)
	top_tex.fill_to = Vector2(1.0, 0.5)
	_banner_top_rule = TextureRect.new()
	_banner_top_rule.texture = top_tex
	_banner_top_rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner_top_rule.custom_minimum_size = Vector2(520.0, 2.0)
	_banner_top_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_banner_top_rule)

	# Feathered ink-silk backdrop fading smoothly to zero on both left and right edges
	var bg_holder := Control.new()
	bg_holder.custom_minimum_size = Vector2(560.0, 62.0)
	bg_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(bg_holder)

	var bg_grad := Gradient.new()
	bg_grad.offsets = PackedFloat32Array([0.0, 0.20, 0.50, 0.80, 1.0])
	bg_grad.colors = PackedColorArray([
		Color(0.02, 0.022, 0.036, 0.0),
		Color(0.02, 0.022, 0.036, 0.48),
		Color(0.02, 0.022, 0.036, 0.64),
		Color(0.02, 0.022, 0.036, 0.48),
		Color(0.02, 0.022, 0.036, 0.0),
	])
	var bg_tex := GradientTexture2D.new()
	bg_tex.gradient = bg_grad
	bg_tex.width = 256
	bg_tex.height = 4
	bg_tex.fill_from = Vector2(0.0, 0.5)
	bg_tex.fill_to = Vector2(1.0, 0.5)
	_banner_bg_tex = TextureRect.new()
	_banner_bg_tex.texture = bg_tex
	_banner_bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner_bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_holder.add_child(_banner_bg_tex)

	var inner := VBoxContainer.new()
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 1)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_holder.add_child(inner)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_override("font", _banner_font_title)
	_banner_title.add_theme_font_size_override("font_size", 30)
	_banner_title.add_theme_color_override("font_color", Color.WHITE)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.02, 0.018, 0.03, 0.96))
	_banner_title.add_theme_constant_override("outline_size", 5)
	_banner_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_title_mat = ShaderMaterial.new()
	_banner_title_mat.shader = METALLIC_TEXT_SHADER
	_banner_title_mat.set_shader_parameter("top_color", Color(1.0, 0.96, 0.84, 1.0))
	_banner_title_mat.set_shader_parameter("mid_color", Color(0.92, 0.76, 0.42, 1.0))
	_banner_title_mat.set_shader_parameter("bot_color", Color(0.56, 0.36, 0.16, 1.0))
	_banner_title_mat.set_shader_parameter("sheen_strength", 0.55)
	_banner_title.material = _banner_title_mat
	inner.add_child(_banner_title)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_override("font", _banner_font_sub)
	_banner_sub.add_theme_font_size_override("font_size", 12)
	_banner_sub.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70, 0.92))
	_banner_sub.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.03, 0.96))
	_banner_sub.add_theme_constant_override("outline_size", 3)
	_banner_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(_banner_sub)

	_banner_bot_grad = Gradient.new()
	_banner_bot_grad.offsets = PackedFloat32Array([0.0, 0.22, 0.78, 1.0])
	_banner_bot_grad.colors = PackedColorArray([
		Color(0.95, 0.82, 0.46, 0.0),
		Color(0.95, 0.82, 0.46, 0.88),
		Color(0.95, 0.82, 0.46, 0.88),
		Color(0.95, 0.82, 0.46, 0.0),
	])
	var bot_tex := GradientTexture2D.new()
	bot_tex.gradient = _banner_bot_grad
	bot_tex.width = 256
	bot_tex.height = 2
	bot_tex.fill_from = Vector2(0.0, 0.5)
	bot_tex.fill_to = Vector2(1.0, 0.5)
	_banner_bot_rule = TextureRect.new()
	_banner_bot_rule.texture = bot_tex
	_banner_bot_rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner_bot_rule.custom_minimum_size = Vector2(520.0, 2.0)
	_banner_bot_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_bot_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_banner_bot_rule)


func _on_ultimate_cinematic(phase: String, recipe: Dictionary, world_pos: Vector3) -> void:
	_epicenter_world = world_pos + Vector3(0.0, 1.8, 0.0)
	var pc: Color = recipe.get("primary_color", Color(0.56, 0.24, 0.96))
	var sc: Color = recipe.get("secondary_color", Color(0.94, 0.78, 0.42))
	var is_uni := String(recipe.get("id", "")) == "grand_unification"

	_fx_mat.set_shader_parameter("tint_color", Color(pc.r, pc.g, pc.b, 1.0))
	_fx_rect.visible = true
	_has_active_fx = true

	match phase:
		"cast":
			_letterbox_target = 0.068 if is_uni else 0.044
			_letterbox_hold = 1.65 if is_uni else 1.20
			_vignette = maxf(_vignette, 0.72 if is_uni else 0.56)
			_radial_blur = maxf(_radial_blur, 0.016)
			_show_ultimate_banner(recipe, pc, sc, is_uni)
		"impact":
			_impact_punch = 0.76 if is_uni else 0.58
			_radial_blur = 0.034 if is_uni else 0.024
			_shock_radius = 0.02
			_shock_strength = 0.024 if is_uni else 0.017
			_shock_active = true
			_vignette = maxf(_vignette, 0.80 if is_uni else 0.64)
			_letterbox_hold = maxf(_letterbox_hold, 1.35 if is_uni else 0.95)
		"collapse":
			_impact_punch = 0.62 if is_uni else 0.44
			_radial_blur = 0.028 if is_uni else 0.020
			_shock_radius = 0.02
			_shock_strength = 0.020 if is_uni else 0.014
			_shock_active = true
			_vignette = maxf(_vignette, 0.54)


func _show_ultimate_banner(recipe: Dictionary, pc: Color, sc: Color, is_uni: bool) -> void:
	var raw_name := String(recipe.get("name", "炼金大阵"))
	var spaced := ""
	for i in range(raw_name.length()):
		spaced += raw_name[i]
		if i < raw_name.length() - 1:
			spaced += " "
	_banner_title.text = ("✦  %s  ✦" % spaced) if is_uni else spaced
	_banner_sub.text = String(recipe.get("subtitle", "FOUR-FORCE ALCHEMY"))
	var tc := pc.lerp(Color(0.96, 0.84, 0.48), 0.52)
	var bc := sc.lerp(Color(0.96, 0.84, 0.48), 0.52)
	_banner_top_grad.colors = PackedColorArray([
		Color(tc.r, tc.g, tc.b, 0.0),
		Color(tc.r, tc.g, tc.b, 0.90),
		Color(tc.r, tc.g, tc.b, 0.90),
		Color(tc.r, tc.g, tc.b, 0.0),
	])
	_banner_bot_grad.colors = PackedColorArray([
		Color(bc.r, bc.g, bc.b, 0.0),
		Color(bc.r, bc.g, bc.b, 0.90),
		Color(bc.r, bc.g, bc.b, 0.90),
		Color(bc.r, bc.g, bc.b, 0.0),
	])
	_banner_title_mat.set_shader_parameter("top_color", Color(1.0, 0.98, 0.92, 1.0))
	_banner_title_mat.set_shader_parameter("mid_color", pc.lerp(Color(1.0, 0.86, 0.52), 0.42))
	_banner_title_mat.set_shader_parameter("bot_color", pc.darkened(0.45))
	_banner_title_mat.set_shader_parameter("label_size", Vector2(460.0, 44.0))
	_banner_dur = 1.85 if is_uni else 1.45
	_banner_timer = _banner_dur
	_banner_root.visible = true
	_banner_root.modulate.a = 0.0


func _process(delta: float) -> void:
	# Unscaled real-time delta so screen impact frames stay crisp even during 0.16x hitstop!
	var dt := delta / maxf(Engine.time_scale, 0.05)

	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - dt)
		var u := 1.0 - (_banner_timer / maxf(_banner_dur, 0.01))
		var fade_in := clampf(u / 0.14, 0.0, 1.0)
		var fade_out := clampf((1.0 - u) / 0.24, 0.0, 1.0)
		_banner_root.modulate.a = minf(fade_in, fade_out)
		var rule_w := lerpf(80.0, 480.0, 1.0 - pow(1.0 - minf(u * 4.5, 1.0), 3.0))
		_banner_top_rule.custom_minimum_size.x = rule_w
		_banner_bot_rule.custom_minimum_size.x = rule_w
		_banner_title_mat.set_shader_parameter("sheen_pos", lerpf(-0.2, 1.25, u))
		if _banner_timer <= 0.0:
			_banner_root.visible = false

	if not _has_active_fx:
		return

	# Project 3D spell epicenter into screen UV
	var cam := get_viewport().get_camera_3d()
	if cam != null and not cam.is_position_behind(_epicenter_world):
		var vp_sz := get_viewport().get_visible_rect().size
		if vp_sz.x > 1.0 and vp_sz.y > 1.0:
			var sp := cam.unproject_position(_epicenter_world)
			var suv := Vector2(clampf(sp.x / vp_sz.x, 0.08, 0.92), clampf(sp.y / vp_sz.y, 0.10, 0.90))
			_fx_mat.set_shader_parameter("epicenter_uv", suv)
	else:
		_fx_mat.set_shader_parameter("epicenter_uv", Vector2(0.5, 0.48))

	_impact_punch = maxf(0.0, _impact_punch - dt * 6.8)
	_radial_blur = maxf(0.0, _radial_blur - dt * 0.095)
	_vignette = maxf(0.0, _vignette - dt * 0.72)

	if _shock_active:
		_shock_radius += dt * 3.1
		_shock_strength = maxf(0.0, _shock_strength - dt * 0.075)
		if _shock_radius > 1.65 or _shock_strength <= 0.0005:
			_shock_active = false
			_shock_radius = 0.0
			_shock_strength = 0.0

	if _letterbox_hold > 0.0:
		_letterbox_hold = maxf(0.0, _letterbox_hold - dt)
		_letterbox = lerpf(_letterbox, _letterbox_target, clampf(dt * 12.0, 0.0, 1.0))
	else:
		_letterbox = lerpf(_letterbox, 0.0, clampf(dt * 6.5, 0.0, 1.0))

	_fx_mat.set_shader_parameter("radial_blur_strength", _radial_blur)
	_fx_mat.set_shader_parameter("shock_radius", _shock_radius)
	_fx_mat.set_shader_parameter("shock_strength", _shock_strength)
	_fx_mat.set_shader_parameter("impact_punch", _impact_punch)
	_fx_mat.set_shader_parameter("vignette_strength", _vignette)
	_fx_mat.set_shader_parameter("letterbox_amount", _letterbox)

	if _impact_punch <= 0.001 and _radial_blur <= 0.0004 and _vignette <= 0.002 and _letterbox <= 0.0008 and not _shock_active:
		_has_active_fx = false
		_fx_rect.visible = false
