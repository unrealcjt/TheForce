extends Node3D
## 2026 电影级零卡顿对象池 3D 战斗特效管理器（CombatVFXManager v4.0）：
## - 彻底移除全部六边形圆柱拼接闪电、警戒环冒充冲击波、硬切球壳与平纸片刀光；
## - 集成 GPUParticlesCollisionBox3D 地面物理碰撞器，受击/弹反/重砸火星真实弹地飞溅并按黑体热辐射冷却；
## - 集成屏幕空间折射空气震波（vfx_distortion_wave）、焦土龟裂贴花、深度软体积暗烟、3D 立体扭转刀光带与连续分支闪电带；
## - 战斗全程零节点分配 + 启动黑幕期 3 帧 Vulkan PSO 预热，兼顾电影级画质与丝滑帧率。

const PARTICLE_GLOW_SHADER: Shader = preload("res://shaders/vfx_particle_glow.gdshader")
const PILLAR_SHADER: Shader = preload("res://shaders/energy_vortex_pillar.gdshader")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const SLASH_SHADER: Shader = preload("res://shaders/slash_arc.gdshader")
const CIRCLE_SHADER: Shader = preload("res://shaders/magic_circle.gdshader")
const DISTORTION_SHADER: Shader = preload("res://shaders/vfx_distortion_wave.gdshader")
const LIGHTNING_SHADER: Shader = preload("res://shaders/vfx_lightning_arc.gdshader")
const MAGIC_CIRCLE_SCRIPT := preload("res://scenes/combat/alchemy/magic_circle_3d.gd")

# 共享不可变网格与曲线资源（全场只生成一次）
var _shared_quad: QuadMesh = null
var _shared_plane: PlaneMesh = null
var _shared_fade_grad: GradientTexture1D = null
var _shared_spark_grad: GradientTexture1D = null
var _shared_smoke_grad: GradientTexture1D = null
var _shared_scale_curve: CurveTexture = null
var _shared_smoke_curve: CurveTexture = null

# 预分配对象池（全程复用，零运行时分配）
var _spark_pool: Array[Dictionary] = []
var _mote_pool: Array[Dictionary] = []
var _smoke_pool: Array[Dictionary] = []
var _shard_pool: Array[Dictionary] = []
var _flare_pool: Array[Dictionary] = []
var _scorch_pool: Array[Dictionary] = []
var _skirt_pool: Array[Dictionary] = []
var _distortion_pool: Array[Dictionary] = []
var _slash_pool: Array[Dictionary] = []
var _light_pool: Array[Dictionary] = []
var _lightning_pool: Array[Dictionary] = []

var _spark_idx: int = 0
var _mote_idx: int = 0
var _smoke_idx: int = 0
var _shard_idx: int = 0
var _flare_idx: int = 0
var _scorch_idx: int = 0
var _skirt_idx: int = 0
var _distortion_idx: int = 0
var _slash_idx: int = 0
var _light_idx: int = 0
var _lightning_idx: int = 0

var _prewarm_node: Node3D = null
var _prewarm_frames: int = 0


func _ready() -> void:
	VfxMeshFactory.prewarm_all()
	MAGIC_CIRCLE_SCRIPT._ensure_shared_cache()
	_build_shared_resources()
	_build_floor_collider()
	_build_all_pools()
	_start_pipeline_prewarm()
	EventBus.combat_vfx_requested.connect(_on_vfx_requested)


func _build_floor_collider() -> void:
	# 让弹反、重劈与爆破飞溅的炽热金属火星真实砸在战区石面上反弹滑行！
	var floor_col := GPUParticlesCollisionBox3D.new()
	floor_col.name = "VfxGroundParticleCollider"
	floor_col.size = Vector3(84.0, 1.0, 84.0)
	floor_col.position = Vector3(0.0, -0.48, 0.0)
	add_child(floor_col)


func _build_shared_resources() -> void:
	_shared_quad = QuadMesh.new()
	_shared_quad.size = Vector2(1.0, 1.0)

	_shared_plane = PlaneMesh.new()
	_shared_plane.size = Vector2(2.0, 2.0)

	# 通用余烬渐变
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.20, 0.68, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.96),
		Color(1.0, 0.96, 0.90, 0.90),
		Color(0.82, 0.76, 0.72, 0.45),
		Color(0.40, 0.35, 0.32, 0.0),
	])
	_shared_fade_grad = GradientTexture1D.new()
	_shared_fade_grad.gradient = grad

	# 黑体冷却火星渐变（白热 -> 炽金 -> 暗橙余烬 -> 熄灭）
	var sgrad := Gradient.new()
	sgrad.offsets = PackedFloat32Array([0.0, 0.16, 0.52, 0.84, 1.0])
	sgrad.colors = PackedColorArray([
		Color(1.0, 0.98, 0.92, 1.0),
		Color(1.0, 0.88, 0.68, 0.96),
		Color(0.95, 0.62, 0.32, 0.72),
		Color(0.62, 0.24, 0.10, 0.30),
		Color(0.20, 0.08, 0.04, 0.0),
	])
	_shared_spark_grad = GradientTexture1D.new()
	_shared_spark_grad.gradient = sgrad

	# 体积暗烟消散渐变
	var smgrad := Gradient.new()
	smgrad.offsets = PackedFloat32Array([0.0, 0.18, 0.62, 1.0])
	smgrad.colors = PackedColorArray([
		Color(0.95, 0.95, 0.95, 0.0),
		Color(0.85, 0.85, 0.88, 0.78),
		Color(0.65, 0.65, 0.70, 0.46),
		Color(0.45, 0.45, 0.50, 0.0),
	])
	_shared_smoke_grad = GradientTexture1D.new()
	_shared_smoke_grad.gradient = smgrad

	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.50))
	sc.add_point(Vector2(0.16, 1.08))
	sc.add_point(Vector2(1.0, 0.08))
	_shared_scale_curve = CurveTexture.new()
	_shared_scale_curve.curve = sc

	var smc := Curve.new()
	smc.add_point(Vector2(0.0, 0.45))
	smc.add_point(Vector2(0.35, 1.25))
	smc.add_point(Vector2(1.0, 2.15))
	_shared_smoke_curve = CurveTexture.new()
	_shared_smoke_curve.curve = smc


func _build_all_pools() -> void:
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
	var vor_tex := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
	var slash_tex := VfxMeshFactory.get_vfx_texture("vfx_slash_brush")
	var light_tex := VfxMeshFactory.get_vfx_texture("vfx_lightning_sheet")

	# 1. 速度拉伸 + 物理弹地黑体火星池 (8)
	for _i in range(8):
		_spark_pool.append(_create_particle_entry(1, 32, 0.58, Vector2(0.065, 0.44), 8.6, -15.5, 2.15, true, cloud_tex))
	# 2. 精密余烬光点池 (6)
	for _i in range(6):
		_mote_pool.append(_create_particle_entry(0, 18, 0.48, Vector2(0.20, 0.20), 3.2, 1.1, 1.75, false, cloud_tex))
	# 3. 深度软体积暗黑冲击烟尘池 (5)
	for _i in range(5):
		_smoke_pool.append(_create_particle_entry(2, 14, 0.85, Vector2(1.05, 1.05), 3.8, 0.9, 1.25, false, cloud_tex))
	# 4. 锋利金属/黑曜石碎片池 (4)
	for _i in range(4):
		_shard_pool.append(_create_particle_entry(3, 20, 0.62, Vector2(0.18, 0.26), 7.6, -13.5, 1.85, true, cloud_tex))

	# 5. 瞬时微芒星闪池 (6)
	for _i in range(6):
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_quad
		var smat := ShaderMaterial.new()
		smat.shader = PARTICLE_GLOW_SHADER
		smat.set_shader_parameter("shape_mode", 0)
		smat.set_shader_parameter("hdr_boost", 2.15)
		smat.set_shader_parameter("billboard_camera", true)
		smat.set_shader_parameter("soft_depth", 0.30)
		if cloud_tex != null:
			smat.set_shader_parameter("cloud_tex", cloud_tex)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_flare_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.16, "s0": 0.2, "s1": 0.9, "col": Color.WHITE})

	# 6. 地面焦土裂纹冲击贴花池 (6) — 彻底取代用警戒环当冲击波！
	for _i in range(6):
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_plane
		var smat := ShaderMaterial.new()
		smat.shader = DISTORTION_SHADER
		smat.set_shader_parameter("fx_mode", 2)
		smat.set_shader_parameter("rim_intensity", 1.85)
		smat.set_shader_parameter("alpha_scale", 0.90)
		if vor_tex != null:
			smat.set_shader_parameter("voronoi_tex", vor_tex)
		if cloud_tex != null:
			smat.set_shader_parameter("cloud_tex", cloud_tex)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_scorch_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.85, "s0": 0.5, "s1": 3.0})

	# 7. 3D 贴地冲击气浪烟裙池 (4)
	var skirt_mesh := VfxMeshFactory.get_shock_skirt_mesh()
	for _i in range(4):
		var mi := MeshInstance3D.new()
		mi.mesh = skirt_mesh
		var smat := ShaderMaterial.new()
		smat.shader = PILLAR_SHADER
		smat.set_shader_parameter("intensity", 1.50)
		smat.set_shader_parameter("scroll_speed", 3.4)
		smat.set_shader_parameter("twist_amount", 1.2)
		smat.set_shader_parameter("noise_scale", 2.8)
		smat.set_shader_parameter("edge_fade_v", 0.25)
		smat.set_shader_parameter("displacement_amp", 0.10)
		smat.set_shader_parameter("smoke_ratio", 0.72)
		smat.set_shader_parameter("soft_depth", 0.45)
		if cloud_tex != null:
			smat.set_shader_parameter("cloud_tex", cloud_tex)
		if vor_tex != null:
			smat.set_shader_parameter("voronoi_tex", vor_tex)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_skirt_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.42, "s0": 0.6, "s1": 4.2, "base_alpha": 0.75})

	# 8. 屏幕空间空气折射冲击波壳池 (5)
	var dome_mesh := VfxMeshFactory.get_subdivided_dome_mesh()
	for _i in range(5):
		var mi := MeshInstance3D.new()
		mi.mesh = dome_mesh
		var smat := ShaderMaterial.new()
		smat.shader = DISTORTION_SHADER
		smat.set_shader_parameter("fx_mode", 0)
		smat.set_shader_parameter("distortion_strength", 0.052)
		smat.set_shader_parameter("rim_intensity", 1.45)
		smat.set_shader_parameter("soft_depth", 0.55)
		if cloud_tex != null:
			smat.set_shader_parameter("cloud_tex", cloud_tex)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_distortion_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.30, "s0": 0.35, "s1": 3.0, "base_alpha": 0.90})

	# 9. 3D 立体弯曲扭转刀光带池 (6)
	var slash_mesh := VfxMeshFactory.get_curved_slash_mesh()
	for _i in range(6):
		var holder := Node3D.new()
		holder.visible = false
		add_child(holder)
		var mi := MeshInstance3D.new()
		mi.mesh = slash_mesh
		var smat := ShaderMaterial.new()
		smat.shader = SLASH_SHADER
		smat.set_shader_parameter("core_color", Color(1.0, 0.96, 0.88, 1.0))
		smat.set_shader_parameter("hdr_intensity", 2.55)
		smat.set_shader_parameter("distortion_strength", 0.032)
		if slash_tex != null:
			smat.set_shader_parameter("slash_brush_tex", slash_tex)
		if cloud_tex != null:
			smat.set_shader_parameter("cloud_tex", cloud_tex)
		mi.material_override = smat
		holder.add_child(mi)
		_slash_pool.append({"holder": holder, "mesh": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.28, "base_scale": 1.35})

	# 10. 瞬态动态补光池 (4)
	for _i in range(4):
		var light := OmniLight3D.new()
		light.omni_range = 11.5
		light.visible = false
		add_child(light)
		_light_pool.append({"light": light, "active": false, "t": 0.0, "dur": 0.22, "energy": 3.8})

	# 11. 连续交叉分叉高压闪电带池 (4) — 零圆柱拼接！
	var bolt_mesh := VfxMeshFactory.get_lightning_ribbon_mesh()
	for _i in range(4):
		var mi := MeshInstance3D.new()
		mi.mesh = bolt_mesh
		var lmat := ShaderMaterial.new()
		lmat.shader = LIGHTNING_SHADER
		lmat.set_shader_parameter("arc_color", Color(0.24, 0.78, 1.0, 1.0))
		lmat.set_shader_parameter("core_color", Color(0.95, 0.98, 1.0, 1.0))
		lmat.set_shader_parameter("intensity", 2.65)
		if light_tex != null:
			lmat.set_shader_parameter("lightning_tex", light_tex)
		mi.material_override = lmat
		mi.visible = false
		add_child(mi)
		_lightning_pool.append({"node": mi, "mat": lmat, "active": false, "t": 0.0, "dur": 0.28})


func _create_particle_entry(shape_mode: int, amount: int, lifetime: float, quad_size: Vector2,
		speed: float, grav_y: float, hdr_boost: float, bounce_floor: bool, cloud_tex: Texture2D) -> Dictionary:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.94 if shape_mode != 2 else 0.88
	p.amount = amount
	p.lifetime = lifetime
	p.emitting = false

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.28 if shape_mode != 2 else 0.55
	pm.direction = Vector3(0, 0.55, 0)
	pm.spread = 150.0 if shape_mode == 1 else 180.0
	pm.initial_velocity_min = speed * 0.42
	pm.initial_velocity_max = speed
	pm.damping_min = 1.4 if bounce_floor else 2.2
	pm.damping_max = 3.0 if bounce_floor else 4.2
	pm.gravity = Vector3(0, grav_y, 0)
	pm.scale_min = 0.55
	pm.scale_max = 1.25
	if shape_mode == 1:
		pm.particle_flag_align_y = true
		pm.color_ramp = _shared_spark_grad
		pm.scale_curve = _shared_scale_curve
	elif shape_mode == 2:
		pm.color_ramp = _shared_smoke_grad
		pm.scale_curve = _shared_smoke_curve
		pm.angle_min = -180.0
		pm.angle_max = 180.0
	else:
		pm.color_ramp = _shared_fade_grad
		pm.scale_curve = _shared_scale_curve

	if bounce_floor:
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		pm.collision_bounce = 0.46
		pm.collision_friction = 0.28

	p.process_material = pm

	var smat := ShaderMaterial.new()
	smat.shader = PARTICLE_GLOW_SHADER
	smat.set_shader_parameter("shape_mode", shape_mode)
	smat.set_shader_parameter("tint_color", Color.WHITE)
	smat.set_shader_parameter("core_color", Color(1.0, 0.96, 0.86, 1.0))
	smat.set_shader_parameter("hdr_boost", hdr_boost)
	# Velocity-aligned sparks use Godot's native align_y orientation rather than flat camera billboard
	smat.set_shader_parameter("billboard_camera", shape_mode != 1)
	smat.set_shader_parameter("soft_depth", 0.65 if shape_mode == 2 else 0.18)
	if cloud_tex != null:
		smat.set_shader_parameter("cloud_tex", cloud_tex)

	var qm := QuadMesh.new()
	qm.size = quad_size
	qm.material = smat
	p.draw_pass_1 = qm

	add_child(p)
	p.global_position = Vector3(0.0, -40.0, 0.0)
	return {"node": p, "pm": pm, "mat": smat, "base_speed": speed, "hdr": hdr_boost}


func _start_pipeline_prewarm() -> void:
	_prewarm_node = Node3D.new()
	_prewarm_node.position = Vector3(0.0, 1.0, 0.0)
	_prewarm_node.scale = Vector3.ONE * 0.002
	add_child(_prewarm_node)

	var combos := [
		[_shared_plane, CIRCLE_SHADER],
		[_shared_plane, TELEGRAPH_SHADER],
		[_shared_plane, DISTORTION_SHADER],
		[VfxMeshFactory.get_curved_slash_mesh(), SLASH_SHADER],
		[VfxMeshFactory.get_vortex_plume_mesh(), PILLAR_SHADER],
		[VfxMeshFactory.get_shock_skirt_mesh(), PILLAR_SHADER],
		[VfxMeshFactory.get_accretion_funnel_mesh(), PILLAR_SHADER],
		[VfxMeshFactory.get_quasar_jet_mesh(), PILLAR_SHADER],
		[VfxMeshFactory.get_suction_stream_mesh(), PILLAR_SHADER],
		[VfxMeshFactory.get_subdivided_dome_mesh(), DISTORTION_SHADER],
		[VfxMeshFactory.get_lightning_ribbon_mesh(), LIGHTNING_SHADER],
		[_shared_quad, PARTICLE_GLOW_SHADER],
	]
	for item in combos:
		var mi := MeshInstance3D.new()
		mi.mesh = item[0]
		var sm := ShaderMaterial.new()
		sm.shader = item[1]
		mi.material_override = sm
		_prewarm_node.add_child(mi)
	for pbr_mesh in [VfxMeshFactory.get_tectonic_slab_mesh(), VfxMeshFactory.get_orbital_spear_mesh()]:
		var pmi := MeshInstance3D.new()
		pmi.mesh = pbr_mesh
		pmi.material_override = StandardMaterial3D.new()
		_prewarm_node.add_child(pmi)

	for pool in [_spark_pool, _mote_pool, _smoke_pool, _shard_pool]:
		if pool.size() > 0:
			var p := pool[0]["node"] as GPUParticles3D
			p.global_position = Vector3(0.0, -4.0, 0.0)
			p.restart()
			p.emitting = true
	_prewarm_frames = 3


func _process(delta: float) -> void:
	if _prewarm_frames > 0:
		_prewarm_frames -= 1
		if _prewarm_frames == 0 and _prewarm_node != null:
			_prewarm_node.queue_free()
			_prewarm_node = null

	for f in _flare_pool:
		if not bool(f["active"]):
			continue
		f["t"] = float(f["t"]) + delta
		var u := clampf(float(f["t"]) / maxf(float(f["dur"]), 0.01), 0.0, 1.0)
		var mi := f["node"] as MeshInstance3D
		if u >= 1.0:
			f["active"] = false
			mi.visible = false
		else:
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			mi.scale = Vector3.ONE * lerpf(float(f["s0"]), float(f["s1"]), ease_u)
			var c: Color = f["col"]
			(f["mat"] as ShaderMaterial).set_shader_parameter("tint_color", Color(c.r, c.g, c.b, 1.0 - u))

	for sc_item in _scorch_pool:
		if not bool(sc_item["active"]):
			continue
		sc_item["t"] = float(sc_item["t"]) + delta
		var u := clampf(float(sc_item["t"]) / maxf(float(sc_item["dur"]), 0.01), 0.0, 1.0)
		var mi := sc_item["node"] as MeshInstance3D
		if u >= 1.0:
			sc_item["active"] = false
			mi.visible = false
		else:
			var expand_u := 1.0 - pow(1.0 - minf(u * 2.4, 1.0), 3.0)
			var sc := lerpf(float(sc_item["s0"]), float(sc_item["s1"]), expand_u)
			mi.scale = Vector3(sc, 1.0, sc)
			var mat := sc_item["mat"] as ShaderMaterial
			mat.set_shader_parameter("progress", u)
			mat.set_shader_parameter("alpha_scale", (1.0 - smoothstep(0.62, 1.0, u)) * 0.92)

	for sk in _skirt_pool:
		if not bool(sk["active"]):
			continue
		sk["t"] = float(sk["t"]) + delta
		var u := clampf(float(sk["t"]) / maxf(float(sk["dur"]), 0.01), 0.0, 1.0)
		var mi := sk["node"] as MeshInstance3D
		if u >= 1.0:
			sk["active"] = false
			mi.visible = false
		else:
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			var sc := lerpf(float(sk["s0"]), float(sk["s1"]), ease_u)
			mi.scale = Vector3(sc, lerpf(1.35, 0.55, ease_u), sc)
			(sk["mat"] as ShaderMaterial).set_shader_parameter("alpha_scale", (1.0 - u) * float(sk["base_alpha"]))

	for d in _distortion_pool:
		if not bool(d["active"]):
			continue
		d["t"] = float(d["t"]) + delta
		var u := clampf(float(d["t"]) / maxf(float(d["dur"]), 0.01), 0.0, 1.0)
		var mi := d["node"] as MeshInstance3D
		if u >= 1.0:
			d["active"] = false
			mi.visible = false
		else:
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			mi.scale = Vector3.ONE * lerpf(float(d["s0"]), float(d["s1"]), ease_u)
			(d["mat"] as ShaderMaterial).set_shader_parameter("alpha_scale", (1.0 - u) * float(d["base_alpha"]))

	for s in _slash_pool:
		if not bool(s["active"]):
			continue
		s["t"] = float(s["t"]) + delta
		var u := clampf(float(s["t"]) / maxf(float(s["dur"]), 0.01), 0.0, 1.0)
		var holder := s["holder"] as Node3D
		if u >= 1.0:
			s["active"] = false
			holder.visible = false
		else:
			var mi := s["mesh"] as MeshInstance3D
			var mat := s["mat"] as ShaderMaterial
			mat.set_shader_parameter("progress", u)
			var sc := float(s["base_scale"]) * (0.94 + u * 0.26)
			mi.scale = Vector3(sc, sc, sc)

	for lt in _light_pool:
		if not bool(lt["active"]):
			continue
		lt["t"] = float(lt["t"]) + delta
		var u := clampf(float(lt["t"]) / maxf(float(lt["dur"]), 0.01), 0.0, 1.0)
		var light := lt["light"] as OmniLight3D
		if u >= 1.0:
			lt["active"] = false
			light.visible = false
		else:
			light.light_energy = float(lt["energy"]) * (1.0 - u)

	for lb in _lightning_pool:
		if not bool(lb["active"]):
			continue
		lb["t"] = float(lb["t"]) + delta
		var u := clampf(float(lb["t"]) / maxf(float(lb["dur"]), 0.01), 0.0, 1.0)
		var mi := lb["node"] as MeshInstance3D
		if u >= 1.0:
			lb["active"] = false
			mi.visible = false
		else:
			var mat := lb["mat"] as ShaderMaterial
			mat.set_shader_parameter("strike_progress", u)
			mat.set_shader_parameter("alpha_scale", 1.0 - smoothstep(0.38, 1.0, u))


func _on_vfx_requested(vfx_type: String, world_pos: Vector3, color: Color, scale_val: float) -> void:
	match vfx_type:
		"hit_sparks":
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, color, scale_val, 2.05)
			_emit_pooled_particle(_smoke_pool, "_smoke_idx", world_pos, color, scale_val * 0.55, 0.95)
			_trigger_flare(world_pos, color, 0.20, 0.85 * scale_val, 0.14)
			_trigger_distortion(world_pos, color, Color(1.0, 0.95, 0.85), 0.20, 1.35 * scale_val, 0.18, 0.55, 0.032)
			_trigger_light(world_pos, color, 3.0 * scale_val, 0.14)
		"parry_clash":
			var gold := Color(1.0, 0.82, 0.34, 1.0)
			var amber := Color(1.0, 0.44, 0.14, 1.0)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, gold, scale_val * 1.35, 2.35)
			_emit_pooled_particle(_shard_pool, "_shard_idx", world_pos, amber, scale_val, 1.95)
			_emit_pooled_particle(_smoke_pool, "_smoke_idx", world_pos, gold, scale_val * 0.72, 1.05)
			_trigger_flare(world_pos, gold, 0.28, 1.75 * scale_val, 0.20)
			_trigger_distortion(world_pos, gold, Color(1.0, 0.96, 0.86), 0.28, 2.8 * scale_val, 0.26, 0.95, 0.068)
			_trigger_light(world_pos, gold, 5.2, 0.22)
		"perfect_dodge":
			_emit_pooled_particle(_mote_pool, "_mote_idx", world_pos, color, scale_val, 1.80)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, color.lightened(0.18), scale_val * 0.85, 1.85)
			_trigger_distortion(world_pos, color, Color(0.85, 1.0, 0.94), 0.24, 2.1 * scale_val, 0.22, 0.72, 0.044)
			_trigger_light(world_pos, color, 3.2, 0.18)
		"heavy_slam":
			var hot_c := color.lightened(0.32)
			_trigger_scorch(world_pos + Vector3(0, 0.04, 0), color, hot_c, 0.7, 3.8 * scale_val, 1.10)
			_trigger_skirt(world_pos + Vector3(0, 0.03, 0), color, hot_c, 0.65, 4.4 * scale_val, 0.44, 0.78)
			_trigger_distortion(world_pos + Vector3(0, 0.35, 0), color, hot_c, 0.45, 3.6 * scale_val, 0.34, 0.88, 0.065)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos + Vector3(0, 0.30, 0), color, scale_val * 1.25, 2.15)
			_emit_pooled_particle(_smoke_pool, "_smoke_idx", world_pos + Vector3(0, 0.35, 0), color, scale_val * 1.15, 1.15)
			_emit_pooled_particle(_shard_pool, "_shard_idx", world_pos + Vector3(0, 0.25, 0), color, scale_val * 1.05, 1.75)
			_trigger_light(world_pos + Vector3(0, 1.1, 0), color, 5.2, 0.28)
		"lightning_strike":
			_trigger_lightning(world_pos, color, scale_val)
		"force_inject":
			_emit_pooled_particle(_mote_pool, "_mote_idx", world_pos, color, scale_val * 0.85, 1.65)


func spawn_world_slash(world_pos: Vector3, yaw: float, tilt_rot: Vector3, color: Color, size_scale: float = 1.0, duration: float = 0.28) -> void:
	var item: Dictionary = _slash_pool[_slash_idx]
	_slash_idx = (_slash_idx + 1) % _slash_pool.size()
	var holder := item["holder"] as Node3D
	var mi := item["mesh"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	holder.global_position = world_pos
	holder.rotation = Vector3(0.0, yaw, 0.0)
	holder.visible = true
	mi.rotation = tilt_rot
	var bsc := 1.42 * size_scale
	mi.scale = Vector3(bsc, bsc, bsc)
	mat.set_shader_parameter("slash_color", color)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("alpha_scale", 0.94)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = duration
	item["base_scale"] = bsc


func _emit_pooled_particle(pool: Array[Dictionary], idx_prop: String, pos: Vector3, color: Color, scale_val: float, hdr: float) -> void:
	var idx := int(get(idx_prop))
	set(idx_prop, (idx + 1) % pool.size())
	var entry: Dictionary = pool[idx]
	var p := entry["node"] as GPUParticles3D
	var pm := entry["pm"] as ParticleProcessMaterial
	var mat := entry["mat"] as ShaderMaterial
	var base_spd := float(entry["base_speed"])
	p.global_position = pos
	pm.initial_velocity_min = base_spd * 0.42 * scale_val
	pm.initial_velocity_max = base_spd * scale_val
	mat.set_shader_parameter("tint_color", Color(color.r, color.g, color.b, 0.95))
	mat.set_shader_parameter("hdr_boost", hdr)
	p.restart()
	p.emitting = true


func _trigger_flare(pos: Vector3, color: Color, s0: float, s1: float, dur: float) -> void:
	var item: Dictionary = _flare_pool[_flare_idx]
	_flare_idx = (_flare_idx + 1) % _flare_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.scale = Vector3.ONE * s0
	mi.visible = true
	mat.set_shader_parameter("tint_color", Color(color.r, color.g, color.b, 1.0))
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["s0"] = s0
	item["s1"] = s1
	item["col"] = color


func _trigger_scorch(pos: Vector3, primary: Color, secondary: Color, s0: float, s1: float, dur: float) -> void:
	var item: Dictionary = _scorch_pool[_scorch_idx]
	_scorch_idx = (_scorch_idx + 1) % _scorch_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.rotation.y = randf() * TAU
	mi.scale = Vector3(s0, 1.0, s0)
	mi.visible = true
	mat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("alpha_scale", 0.92)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["s0"] = s0
	item["s1"] = s1


func _trigger_skirt(pos: Vector3, primary: Color, secondary: Color, s0: float, s1: float, dur: float, base_alpha: float) -> void:
	var item: Dictionary = _skirt_pool[_skirt_idx]
	_skirt_idx = (_skirt_idx + 1) % _skirt_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.rotation.y = randf() * TAU
	mi.scale = Vector3(s0, 1.35, s0)
	mi.visible = true
	mat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	mat.set_shader_parameter("alpha_scale", base_alpha)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["s0"] = s0
	item["s1"] = s1
	item["base_alpha"] = base_alpha


func _trigger_distortion(pos: Vector3, primary: Color, secondary: Color, s0: float, s1: float, dur: float, base_alpha: float, dist_str: float) -> void:
	var item: Dictionary = _distortion_pool[_distortion_idx]
	_distortion_idx = (_distortion_idx + 1) % _distortion_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.scale = Vector3.ONE * s0
	mi.visible = true
	mat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	mat.set_shader_parameter("distortion_strength", dist_str)
	mat.set_shader_parameter("alpha_scale", base_alpha)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["s0"] = s0
	item["s1"] = s1
	item["base_alpha"] = base_alpha


func _trigger_light(pos: Vector3, color: Color, energy: float, dur: float) -> void:
	var item: Dictionary = _light_pool[_light_idx]
	_light_idx = (_light_idx + 1) % _light_pool.size()
	var light := item["light"] as OmniLight3D
	light.global_position = pos
	light.light_color = color
	light.light_energy = energy
	light.visible = true
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["energy"] = energy


func _trigger_lightning(ground_pos: Vector3, color: Color, scale_val: float) -> void:
	var item: Dictionary = _lightning_pool[_lightning_idx]
	_lightning_idx = (_lightning_idx + 1) % _lightning_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = ground_pos
	mi.rotation.y = randf() * TAU
	mi.scale = Vector3(scale_val, maxf(1.0, scale_val * 0.72), scale_val)
	mi.visible = true
	mat.set_shader_parameter("arc_color", Color(color.r, color.g, color.b, 1.0))
	mat.set_shader_parameter("seed_offset", randf_range(0.0, 90.0))
	mat.set_shader_parameter("strike_progress", 0.0)
	mat.set_shader_parameter("alpha_scale", 1.0)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = 0.38 if scale_val >= 1.65 else 0.28

	# 电离焦土裂痕 + 空气冲击折射 + 弹地电火花 + 暗黑臭氧烟尘
	_trigger_scorch(ground_pos + Vector3(0, 0.04, 0), color, Color(0.95, 0.98, 1.0), 0.45, 2.4 * scale_val, 0.75)
	_trigger_distortion(ground_pos + Vector3(0, 0.40, 0), color, Color(0.92, 0.98, 1.0), 0.35, 2.3 * scale_val, 0.24, 0.82, 0.052)
	_emit_pooled_particle(_spark_pool, "_spark_idx", ground_pos + Vector3(0, 0.45, 0), color, scale_val * 1.15, 2.25)
	_emit_pooled_particle(_smoke_pool, "_smoke_idx", ground_pos + Vector3(0, 0.35, 0), color, scale_val * 0.75, 1.05)
	_trigger_flare(ground_pos + Vector3(0, 0.55, 0), color, 0.25, 1.45 * scale_val, 0.18)
	_trigger_light(ground_pos + Vector3(0, 1.4, 0), color, 5.4, 0.22)
