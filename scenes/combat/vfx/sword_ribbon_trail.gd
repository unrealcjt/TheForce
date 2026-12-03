class_name SwordRibbonTrail
extends MeshInstance3D
## 零分配真剑尖 3D 动态流光拖尾（SwordRibbonTrail）：
## 挂载在真实 Weapon.R 骨骼的 BladeBase 与 BladeTip 锚点上，每帧记录剑刃在世界空间中的真实扫掠弧线，
## 用 ImmediateMesh 动态构建平滑渐隐的冷钢+元素刃带，配合破风刀气彻底凸显现代动作剑招的流畅轨迹！

const MAX_POINTS: int = 18
const SAMPLE_INTERVAL: float = 0.011
const POINT_LIFETIME: float = 0.19

var _base_node: Node3D = null
var _tip_node: Node3D = null
var _imm: ImmediateMesh = null
var _mat: StandardMaterial3D = null

var _emitting: bool = false
var _trail_color: Color = Color(0.28, 0.86, 1.0, 1.0)
var _sample_accum: float = 0.0

# Ring-like sliding sample buffer (kept compact <= 18 pairs)
var _bases: Array[Vector3] = []
var _tips: Array[Vector3] = []
var _ages: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_imm = ImmediateMesh.new()
	mesh = _imm
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.vertex_color_use_as_albedo = true
	_mat.no_depth_test = false
	material_override = _mat


func bind_blade_sockets(model_root: Node3D) -> void:
	if model_root == null:
		return
	_base_node = model_root.find_child("BladeBase", true, false) as Node3D
	_tip_node = model_root.find_child("BladeTip", true, false) as Node3D


func set_trail_active(active: bool, col: Color = Color(0.28, 0.86, 1.0, 1.0)) -> void:
	if active and not _emitting:
		# Fresh swing: drop stale positions from previous slash so there's zero teleport streak!
		_bases.clear()
		_tips.clear()
		_ages.clear()
		_sample_accum = SAMPLE_INTERVAL
	_emitting = active
	_trail_color = col


func _process(delta: float) -> void:
	if _imm == null:
		return

	# Age existing ribbon slices and trim expired tail
	var i := 0
	while i < _ages.size():
		_ages[i] += delta
		if _ages[i] >= POINT_LIFETIME:
			_ages.remove_at(i)
			_bases.remove_at(i)
			_tips.remove_at(i)
		else:
			i += 1

	# Sample real world-space blade hilt & tip while swinging
	if _emitting and _base_node != null and _tip_node != null and is_instance_valid(_base_node) and is_instance_valid(_tip_node):
		_sample_accum += delta
		if _sample_accum >= SAMPLE_INTERVAL:
			_sample_accum = 0.0
			var bp := _base_node.global_position
			var tp := _tip_node.global_position
			if _tips.is_empty() or _tips[_tips.size() - 1].distance_squared_to(tp) > 0.0012:
				_bases.append(bp)
				_tips.append(tp)
				_ages.append(0.0)
				if _bases.size() > MAX_POINTS:
					_bases.remove_at(0)
					_tips.remove_at(0)
					_ages.remove_at(0)

	_rebuild_mesh()


func _rebuild_mesh() -> void:
	_imm.clear_surfaces()
	var cnt := _bases.size()
	if cnt < 2:
		return

	_imm.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var hot_core := _trail_color.lerp(Color(1.0, 0.98, 0.92), 0.55)
	for idx in range(cnt):
		var life_t := clampf(1.0 - (_ages[idx] / POINT_LIFETIME), 0.0, 1.0)
		var pos_t := float(idx) / float(cnt - 1)
		var alpha := life_t * life_t * sin(pos_t * PI * 0.82 + 0.18) * 0.72
		var base_c := Color(_trail_color.r * 0.45, _trail_color.g * 0.45, _trail_color.b * 0.45, alpha * 0.18)
		var tip_c := Color(hot_core.r * 1.45, hot_core.g * 1.45, hot_core.b * 1.45, alpha)

		# Slightly pull inner edge toward tip for crisp tapering scythe silhouette
		var inner_p := _bases[idx].lerp(_tips[idx], 0.24 + (1.0 - life_t) * 0.42)
		_imm.surface_set_color(base_c)
		_imm.surface_add_vertex(inner_p)
		_imm.surface_set_color(tip_c)
		_imm.surface_add_vertex(_tips[idx])
	_imm.surface_end()
