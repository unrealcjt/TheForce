class_name GltfModelLoader
extends RefCounted
## 通用 GLB 加载与三渲二着色器转换器：
## 优先加载 Godot 已导入的 PackedScene；若在无头测试或首次未导入环境下运行，则自动通过 GLTFDocument 实时解析 .glb。

const TOON_SHADER: Shader = preload("res://shaders/cel_toon_3d.gdshader")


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


static func apply_cel_shading(root: Node, rim_color: Color, rim_strength: float = 0.52, shadow_tint: Color = Color(0.07, 0.07, 0.13, 1.0)) -> Array[ShaderMaterial]:
	var created_mats: Array[ShaderMaterial] = []
	_convert_recursive(root, rim_color, rim_strength, shadow_tint, created_mats)
	return created_mats


static func _convert_recursive(node: Node, rim_color: Color, rim_strength: float, shadow_tint: Color, out_mats: Array[ShaderMaterial]) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var surf_count := mi.mesh.get_surface_count()
			for si in range(surf_count):
				var orig_mat := mi.get_active_material(si)
				var base_col := Color(0.32, 0.34, 0.40, 1.0)
				var em_col := Color(0.0, 0.0, 0.0, 1.0)
				var em_energy := 0.0

				if orig_mat is BaseMaterial3D:
					var bm := orig_mat as BaseMaterial3D
					base_col = bm.albedo_color
					if bm.emission_enabled:
						em_col = bm.emission
						em_energy = bm.emission_energy_multiplier

				var sm := ShaderMaterial.new()
				sm.shader = TOON_SHADER
				sm.set_shader_parameter("albedo_color", base_col)
				sm.set_shader_parameter("shadow_tint", shadow_tint)
				sm.set_shader_parameter("rim_color", rim_color)
				sm.set_shader_parameter("rim_power", 3.0)
				sm.set_shader_parameter("rim_strength", rim_strength)
				sm.set_shader_parameter("emission_color", em_col)
				sm.set_shader_parameter("emission_energy", em_energy)
				sm.set_shader_parameter("flash_amount", 0.0)
				sm.set_shader_parameter("flash_color", Color(1.0, 0.45, 0.35, 1.0))

				mi.set_surface_override_material(si, sm)
				out_mats.append(sm)

	for child in node.get_children():
		_convert_recursive(child, rim_color, rim_strength, shadow_tint, out_mats)
