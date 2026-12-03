class_name GltfModelLoader
extends RefCounted
## 通用 GLB 加载与次世代 PBR 语义材质装配器：
## - 优先加载 Godot 已导入的 PackedScene；若在无头测试或首次未导入环境下运行，则自动通过 GLTFDocument 实时解析 .glb。
## - 自动按材质语义为场景与角色装配 1024px PBR 纹理组（Albedo/Normal/ORM）与次世代 Forward+ 着色器。
## - 保留 apply_cel_shading() 兼容接口（内部平滑路由至次世代英雄 PBR 着色器），确保全部 AI/玩家脚本零改动工作。

const ARENA_PBR_SHADER: Shader = preload("res://shaders/pbr_arena_surface.gdshader")
const HERO_PBR_SHADER: Shader = preload("res://shaders/pbr_hero_character.gdshader")
const PBR_TEX_ROOT := "res://assets/textures/pbr/"

static var _tex_cache: Dictionary = {}


static func instantiate_glb(res_path: String) -> Node3D:
	if ResourceLoader.exists(res_path):
		var packed := load(res_path)
		if packed is PackedScene:
			var inst := (packed as PackedScene).instantiate()
			if inst is Node3D:
				return inst as Node3D

	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		push_error("GLB file not found: " + res_path)
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_path, state)
	if err != OK:
		push_error("Failed to parse GLB (%d): %s" % [err, res_path])
		return null

	var scene_root := doc.generate_scene(state)
	if scene_root is Node3D:
		return scene_root as Node3D
	return null


static func get_pbr_texture(tex_name: String) -> Texture2D:
	if _tex_cache.has(tex_name):
		return _tex_cache[tex_name] as Texture2D

	var res_path := PBR_TEX_ROOT + tex_name + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D

	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null:
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_tex_cache[tex_name] = tex
	return tex


static func prewarm_pbr_textures() -> int:
	var families := [
		"stone_slate", "cobble_wet", "mud_rock", "dark_marble",
		"obsidian_etched", "rusted_iron", "weathered_wood", "forged_metal", "cloth_weave",
	]
	var count := 0
	for fam in families:
		for suffix in ["_albedo", "_normal", "_orm"]:
			if get_pbr_texture(fam + suffix) != null:
				count += 1
	return count


static func apply_cel_shading(root: Node, rim_color: Color, rim_strength: float = 0.52, shadow_tint: Color = Color(0.07, 0.07, 0.13, 1.0)) -> Array[ShaderMaterial]:
	return apply_pbr_hero_shading(root, rim_color, rim_strength, shadow_tint)


static func apply_pbr_hero_shading(root: Node, rim_color: Color, rim_strength: float = 0.42, shadow_tint: Color = Color(0.06, 0.07, 0.12, 1.0)) -> Array[ShaderMaterial]:
	var created_mats: Array[ShaderMaterial] = []
	_convert_hero_recursive(root, rim_color, rim_strength, shadow_tint, created_mats)
	return created_mats


static func apply_pbr_arena_shading(root: Node, mood: String, accent_rim: Color = Color(0.38, 0.46, 0.72, 1.0)) -> Array[ShaderMaterial]:
	var created_mats: Array[ShaderMaterial] = []
	_convert_arena_recursive(root, mood, accent_rim, created_mats)
	return created_mats


static func _classify_arena_material(mat_name: String, mood: String, base_col: Color, orig_metallic: float, orig_roughness: float, em_energy: float) -> Dictionary:
	var low := mat_name.to_lower()
	var is_wet_scene := (mood == "mine_rain" or mood == "bridge_mist")
	var rain_on := (mood == "mine_rain")

	var cfg := {
		"family": "stone_slate",
		"scale": 0.34,
		"normal_strength": 1.05,
		"rough_scale": 1.0,
		"rough_bias": 0.0,
		"metal_scale": 1.0,
		"metal_bias": orig_metallic,
		"tex_blend": 0.88,
		"clearcoat": 0.0,
		"clearcoat_rough": 0.14,
		"wetness": 0.55 if is_wet_scene else 0.08,
		"puddle": 0.0,
		"ripples": 0.0,
		"moss": 0.18 if is_wet_scene else 0.0,
		"rim_strength": 0.08,
		"tint": base_col,
	}

	if low.contains("puddle") or low.contains("water"):
		cfg["family"] = "mud_rock" if mood == "mine_rain" else "cobble_wet"
		cfg["scale"] = 0.42
		cfg["normal_strength"] = 0.25
		cfg["rough_scale"] = 0.18
		cfg["rough_bias"] = -0.10
		cfg["wetness"] = 1.0
		cfg["puddle"] = 1.0
		cfg["ripples"] = 1.0 if rain_on else 0.18
		cfg["clearcoat"] = 0.92
		cfg["clearcoat_rough"] = 0.04
		cfg["tint"] = Color(0.14, 0.17, 0.22, 1.0)
		return cfg

	if em_energy > 0.15 or low.contains("glow") or low.contains("lantern") or low.contains("circuit") or low.contains("rune") or low.contains("corewhite") or low.contains("ringg") or low.contains("ringe") or low.contains("rings") or low.contains("ringw") or low.contains("mote"):
		cfg["family"] = "obsidian_etched"
		cfg["scale"] = 0.65
		cfg["tex_blend"] = 0.28
		cfg["normal_strength"] = 0.45
		cfg["rough_scale"] = 0.35
		cfg["metal_bias"] = maxf(orig_metallic, 0.35)
		cfg["clearcoat"] = 0.55
		cfg["wetness"] = 0.0
		cfg["moss"] = 0.0
		return cfg

	if low.contains("cliff") or low.contains("canyon") or low.contains("mountain") or low.contains("rock") or low.contains("ore"):
		cfg["family"] = "mud_rock"
		cfg["scale"] = 0.16
		cfg["normal_strength"] = 1.45
		cfg["rough_scale"] = 1.10
		cfg["rough_bias"] = 0.12
		cfg["wetness"] = 0.36 if is_wet_scene else 0.05
		cfg["puddle"] = 0.0
		cfg["moss"] = 0.32 if is_wet_scene else 0.0
		cfg["tint"] = base_col.lerp(Color(0.32, 0.36, 0.44, 1.0), 0.38)
	elif low.contains("mud") or low.contains("ground") or low.contains("clearing") or low.contains("dirt"):
		cfg["family"] = "mud_rock"
		cfg["scale"] = 0.26
		cfg["normal_strength"] = 1.15
		cfg["wetness"] = 0.72 if rain_on else 0.36
		cfg["puddle"] = 0.68 if rain_on else 0.18
		cfg["ripples"] = 0.90 if rain_on else 0.0
		cfg["moss"] = 0.22 if rain_on else 0.10
		cfg["tint"] = Color(0.56, 0.54, 0.52, 1.0)
	elif low.contains("cobble") or low.contains("road") or low.contains("deck"):
		cfg["family"] = "cobble_wet"
		cfg["scale"] = 0.40
		cfg["normal_strength"] = 1.25
		cfg["wetness"] = 0.68 if is_wet_scene else 0.18
		cfg["puddle"] = 0.52 if is_wet_scene else 0.0
		cfg["ripples"] = 0.55 if rain_on else 0.08
		cfg["moss"] = 0.20 if mood == "bridge_mist" else 0.08
		cfg["tint"] = Color(0.68, 0.72, 0.76, 1.0)
	elif low.contains("marble"):
		cfg["family"] = "dark_marble"
		cfg["scale"] = 0.22
		cfg["normal_strength"] = 0.30
		cfg["rough_scale"] = 0.92
		cfg["rough_bias"] = 0.04
		cfg["clearcoat"] = 0.45
		cfg["clearcoat_rough"] = 0.14
		cfg["wetness"] = 0.05
		cfg["moss"] = 0.0
		cfg["tint"] = base_col.lerp(Color(0.74, 0.78, 0.90, 1.0), 0.48)
	elif low.contains("obsidian") or low.contains("obsfloor") or (low.contains("spire") and not low.contains("glow")):
		cfg["family"] = "obsidian_etched"
		cfg["scale"] = 0.24
		cfg["normal_strength"] = 0.28
		cfg["rough_scale"] = 1.12
		cfg["rough_bias"] = 0.08
		cfg["clearcoat"] = 0.58
		cfg["clearcoat_rough"] = 0.12
		cfg["wetness"] = 0.06 if is_wet_scene else 0.0
		cfg["moss"] = 0.0
		cfg["tint"] = base_col.lerp(Color(0.46, 0.50, 0.66, 1.0), 0.34)
	elif low.contains("brass") or low.contains("gold") or low.contains("silver") or low.contains("gilded"):
		cfg["family"] = "forged_metal"
		cfg["scale"] = 0.85
		cfg["normal_strength"] = 0.55
		cfg["rough_scale"] = 0.75
		cfg["rough_bias"] = -0.04
		cfg["metal_bias"] = 0.92
		cfg["clearcoat"] = 0.35
		cfg["wetness"] = 0.15 if is_wet_scene else 0.0
		cfg["moss"] = 0.0
		cfg["tex_blend"] = 0.62
	elif low.contains("iron") or low.contains("rail") or low.contains("chain") or low.contains("metal") or low.contains("steel"):
		cfg["family"] = "rusted_iron"
		cfg["scale"] = 0.58
		cfg["normal_strength"] = 1.25
		cfg["metal_scale"] = 1.05
		cfg["wetness"] = 0.45 if is_wet_scene else 0.05
		cfg["moss"] = 0.06 if is_wet_scene else 0.0
		cfg["tint"] = base_col.lerp(Color(0.76, 0.72, 0.70, 1.0), 0.42)
	elif low.contains("wood") or low.contains("plank") or low.contains("timber") or low.contains("barrel") or low.contains("crate") or low.contains("shed") or low.contains("pine"):
		cfg["family"] = "weathered_wood"
		cfg["scale"] = 0.52
		cfg["normal_strength"] = 1.25
		cfg["metal_bias"] = 0.0
		cfg["wetness"] = 0.62 if rain_on else 0.18
		cfg["moss"] = 0.25 if rain_on else 0.08
		cfg["tint"] = base_col.lerp(Color(0.72, 0.66, 0.60, 1.0), 0.38)
	elif low.contains("moss") or low.contains("roof"):
		cfg["family"] = "stone_slate"
		cfg["scale"] = 0.45
		cfg["normal_strength"] = 1.2
		cfg["moss"] = 0.68
		cfg["wetness"] = 0.65 if rain_on else 0.20
	else:
		# Stone, cliffs, carved piers, pillars
		cfg["family"] = "stone_slate"
		cfg["scale"] = 0.26 if low.contains("cliff") or low.contains("mountain") else 0.36
		cfg["normal_strength"] = 1.25
		cfg["wetness"] = 0.52 if is_wet_scene else 0.08
		cfg["moss"] = 0.26 if is_wet_scene else 0.03
		if orig_roughness < 0.38:
			cfg["rough_scale"] = 0.75
			cfg["clearcoat"] = 0.25
		cfg["tint"] = base_col.lerp(Color(0.72, 0.75, 0.82, 1.0), 0.32)

	return cfg


static func _classify_hero_material(mat_name: String, base_col: Color, orig_metallic: float, orig_roughness: float, em_energy: float) -> Dictionary:
	var low := mat_name.to_lower()
	var cfg := {
		"family": "cloth_weave",
		"uv_scale": 4.0,
		"detail_blend": 0.42,
		"normal_strength": 0.55,
		"metallic": orig_metallic,
		"roughness": orig_roughness,
		"clearcoat": 0.0,
		"clearcoat_rough": 0.18,
		"fabric_sheen": 0.0,
		"rim_mult": 1.0,
	}

	if em_energy > 0.15 or low.contains("glow") or low.contains("rune") or low.contains("circuit") or low.contains("force") or low.contains("node") or low.contains("core") or low.contains("eye") or low.contains("visor") or low.contains("barrier"):
		cfg["family"] = "forged_metal"
		cfg["detail_blend"] = 0.18
		cfg["normal_strength"] = 0.25
		cfg["metallic"] = maxf(orig_metallic, 0.25)
		cfg["roughness"] = 0.22
		cfg["clearcoat"] = 0.60
		cfg["rim_mult"] = 1.2
	elif low.contains("obsidian"):
		cfg["family"] = "obsidian_etched"
		cfg["uv_scale"] = 2.6
		cfg["detail_blend"] = 0.55
		cfg["normal_strength"] = 0.65
		cfg["metallic"] = 0.22
		cfg["roughness"] = 0.14
		cfg["clearcoat"] = 0.88
		cfg["clearcoat_rough"] = 0.07
		cfg["rim_mult"] = 1.15
	elif low.contains("plate") or low.contains("steel") or low.contains("silver") or low.contains("blade") or low.contains("alloy") or low.contains("brass") or low.contains("gold") or low.contains("bronze") or low.contains("metal") or low.contains("mask"):
		cfg["family"] = "forged_metal"
		cfg["uv_scale"] = 3.8
		cfg["detail_blend"] = 0.46
		cfg["normal_strength"] = 0.52
		cfg["metallic"] = maxf(orig_metallic, 0.90)
		cfg["roughness"] = clampf(orig_roughness, 0.16, 0.34)
		cfg["clearcoat"] = 0.42
		cfg["clearcoat_rough"] = 0.12
		cfg["rim_mult"] = 1.15
	elif low.contains("leather") or low.contains("strap") or low.contains("glove") or low.contains("boot"):
		cfg["family"] = "cloth_weave"
		cfg["uv_scale"] = 6.0
		cfg["detail_blend"] = 0.35
		cfg["normal_strength"] = 0.42
		cfg["metallic"] = 0.04
		cfg["roughness"] = 0.54
		cfg["clearcoat"] = 0.14
		cfg["clearcoat_rough"] = 0.36
		cfg["rim_mult"] = 0.85
	elif low.contains("skin"):
		cfg["family"] = "cloth_weave"
		cfg["detail_blend"] = 0.06
		cfg["normal_strength"] = 0.05
		cfg["metallic"] = 0.0
		cfg["roughness"] = 0.48
		cfg["fabric_sheen"] = 0.18
		cfg["rim_mult"] = 0.55
	elif low.contains("hair"):
		cfg["family"] = "forged_metal"
		cfg["uv_scale"] = 6.5
		cfg["detail_blend"] = 0.25
		cfg["normal_strength"] = 0.32
		cfg["metallic"] = 0.08
		cfg["roughness"] = 0.38
		cfg["clearcoat"] = 0.22
		cfg["clearcoat_rough"] = 0.28
		cfg["rim_mult"] = 0.90
	else:
		# Cloaks, velvet robes, tabards, coats, pants
		cfg["family"] = "cloth_weave"
		cfg["uv_scale"] = 5.2
		cfg["detail_blend"] = 0.52
		cfg["normal_strength"] = 0.72
		cfg["metallic"] = 0.0
		cfg["roughness"] = clampf(maxf(orig_roughness, 0.76), 0.74, 0.92)
		cfg["fabric_sheen"] = 0.65 if (low.contains("velvet") or low.contains("robe") or low.contains("cloak") or low.contains("tabard")) else 0.42
		cfg["rim_mult"] = 0.95

	if base_col.v < 0.08:
		cfg["rim_mult"] = float(cfg["rim_mult"]) * 1.15
	return cfg


static func _convert_arena_recursive(node: Node, mood: String, accent_rim: Color, out_mats: Array[ShaderMaterial]) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var surf_count := mi.mesh.get_surface_count()
			for si in range(surf_count):
				var orig_mat := mi.get_active_material(si)
				var mat_name := ""
				var base_col := Color(0.32, 0.34, 0.40, 1.0)
				var orig_metal := 0.0
				var orig_rough := 0.72
				var em_col := Color(0.0, 0.0, 0.0, 1.0)
				var em_energy := 0.0

				if orig_mat != null:
					mat_name = orig_mat.resource_name
				if mat_name.is_empty():
					mat_name = mi.name

				if orig_mat is BaseMaterial3D:
					var bm := orig_mat as BaseMaterial3D
					base_col = bm.albedo_color
					orig_metal = bm.metallic
					orig_rough = bm.roughness
					if bm.emission_enabled:
						em_col = bm.emission
						# Jewel-toned HDR energy: feeds SSIL bounce without clipping saturated colors to white
						em_energy = clampf(bm.emission_energy_multiplier * 0.56, 0.0, 2.05)

				var cfg := _classify_arena_material(mat_name, mood, base_col, orig_metal, orig_rough, em_energy)
				var fam := String(cfg["family"])

				var sm := ShaderMaterial.new()
				sm.shader = ARENA_PBR_SHADER
				var t_alb := get_pbr_texture(fam + "_albedo")
				var t_nrm := get_pbr_texture(fam + "_normal")
				var t_orm := get_pbr_texture(fam + "_orm")
				if t_alb != null:
					sm.set_shader_parameter("albedo_tex", t_alb)
				if t_nrm != null:
					sm.set_shader_parameter("normal_tex", t_nrm)
				if t_orm != null:
					sm.set_shader_parameter("orm_tex", t_orm)

				sm.set_shader_parameter("albedo_tint", cfg["tint"])
				sm.set_shader_parameter("tex_blend", float(cfg["tex_blend"]))
				sm.set_shader_parameter("triplanar_scale", float(cfg["scale"]))
				sm.set_shader_parameter("normal_strength", float(cfg["normal_strength"]))
				sm.set_shader_parameter("roughness_scale", float(cfg["rough_scale"]))
				sm.set_shader_parameter("roughness_bias", float(cfg["rough_bias"]))
				sm.set_shader_parameter("metallic_scale", float(cfg["metal_scale"]))
				sm.set_shader_parameter("metallic_bias", float(cfg["metal_bias"]))
				sm.set_shader_parameter("clearcoat_amount", float(cfg["clearcoat"]))
				sm.set_shader_parameter("clearcoat_rough", float(cfg["clearcoat_rough"]))
				sm.set_shader_parameter("wetness", float(cfg["wetness"]))
				sm.set_shader_parameter("puddle_strength", float(cfg["puddle"]))
				sm.set_shader_parameter("rain_ripples", float(cfg["ripples"]))
				sm.set_shader_parameter("moss_strength", float(cfg["moss"]))
				sm.set_shader_parameter("emission_color", Vector3(em_col.r, em_col.g, em_col.b))
				sm.set_shader_parameter("emission_energy", em_energy)
				sm.set_shader_parameter("rim_color", Vector3(accent_rim.r, accent_rim.g, accent_rim.b))
				sm.set_shader_parameter("rim_strength", float(cfg["rim_strength"]))

				mi.set_surface_override_material(si, sm)
				out_mats.append(sm)

	for child in node.get_children():
		_convert_arena_recursive(child, mood, accent_rim, out_mats)


static func _convert_hero_recursive(node: Node, rim_color: Color, rim_strength: float, shadow_tint: Color, out_mats: Array[ShaderMaterial]) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var surf_count := mi.mesh.get_surface_count()
			for si in range(surf_count):
				var orig_mat := mi.get_active_material(si)
				var mat_name := ""
				var base_col := Color(0.32, 0.34, 0.40, 1.0)
				var orig_metal := 0.12
				var orig_rough := 0.58
				var em_col := Color(0.0, 0.0, 0.0, 1.0)
				var em_energy := 0.0

				if orig_mat != null:
					mat_name = orig_mat.resource_name
				if mat_name.is_empty():
					mat_name = mi.name

				if orig_mat is BaseMaterial3D:
					var bm := orig_mat as BaseMaterial3D
					base_col = bm.albedo_color
					orig_metal = bm.metallic
					orig_rough = bm.roughness
					if bm.emission_enabled:
						em_col = bm.emission
						em_energy = clampf(bm.emission_energy_multiplier * 0.90, 0.0, 3.6)

				var cfg := _classify_hero_material(mat_name, base_col, orig_metal, orig_rough, em_energy)
				var fam := String(cfg["family"])

				var sm := ShaderMaterial.new()
				sm.shader = HERO_PBR_SHADER
				var t_alb := get_pbr_texture(fam + "_albedo")
				var t_nrm := get_pbr_texture(fam + "_normal")
				var t_orm := get_pbr_texture(fam + "_orm")
				if t_alb != null:
					sm.set_shader_parameter("detail_albedo_tex", t_alb)
				if t_nrm != null:
					sm.set_shader_parameter("detail_normal_tex", t_nrm)
				if t_orm != null:
					sm.set_shader_parameter("detail_orm_tex", t_orm)

				sm.set_shader_parameter("albedo_color", base_col)
				sm.set_shader_parameter("shadow_tint", shadow_tint)
				sm.set_shader_parameter("detail_blend", float(cfg["detail_blend"]))
				sm.set_shader_parameter("uv_scale", float(cfg["uv_scale"]))
				sm.set_shader_parameter("normal_strength", float(cfg["normal_strength"]))
				sm.set_shader_parameter("metallic_base", float(cfg["metallic"]))
				sm.set_shader_parameter("roughness_base", float(cfg["roughness"]))
				sm.set_shader_parameter("clearcoat_amount", float(cfg["clearcoat"]))
				sm.set_shader_parameter("clearcoat_rough", float(cfg["clearcoat_rough"]))
				sm.set_shader_parameter("fabric_sheen", float(cfg["fabric_sheen"]))
				sm.set_shader_parameter("rim_color", rim_color)
				sm.set_shader_parameter("rim_power", 3.6)
				# Restrained artistic silhouette rim (so PBR lighting leads, never plastic)
				sm.set_shader_parameter("rim_strength", clampf(rim_strength * 0.56 * float(cfg["rim_mult"]), 0.10, 0.48))
				sm.set_shader_parameter("emission_color", em_col)
				sm.set_shader_parameter("emission_energy", em_energy)
				sm.set_shader_parameter("flash_amount", 0.0)
				sm.set_shader_parameter("flash_color", Color(1.0, 0.72, 0.52, 1.0))

				mi.set_surface_override_material(si, sm)
				out_mats.append(sm)

	for child in node.get_children():
		_convert_hero_recursive(child, rim_color, rim_strength, shadow_tint, out_mats)
