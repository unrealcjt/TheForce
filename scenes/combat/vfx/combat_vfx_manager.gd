extends Node3D
## 次世代零卡顿对象池 3D 战斗特效管理器（CombatVFXManager v3.0）：
## - 启动阶段（黑幕转场期间）预创建全部粒子池、刀光池、冲击波池、雷电骨架池与点光源池，并执行 2 帧 GPU Shader PSO 预热；
## - 战斗全程零 GPUParticles3D.new() / 零 ShaderMaterial.new() / 零纹理上传，彻底消除释放技能与命中时的帧率卡顿；
## - 克制高对比暗黑奇幻色调与低泛光动态光照，杜绝白片光污染。

const PARTICLE_GLOW_SHADER: Shader = preload("res://shaders/vfx_particle_glow.gdshader")
const PILLAR_SHADER: Shader = preload("res://shaders/energy_vortex_pillar.gdshader")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")
const SLASH_SHADER: Shader = preload("res://shaders/slash_arc.gdshader")
const CIRCLE_SHADER: Shader = preload("res://shaders/magic_circle.gdshader")
const MAGIC_CIRCLE_SCRIPT := preload("res://scenes/combat/alchemy/magic_circle_3d.gd")

# 共享不可变网格与曲线资源（全场只生成一次）
var _shared_quad: QuadMesh = null
var _shared_plane: PlaneMesh = null
var _shared_sphere: SphereMesh = null
var _shared_unit_cyl: CylinderMesh = null
var _shared_torus: TorusMesh = null
var _shared_fade_grad: GradientTexture1D = null
var _shared_scale_curve: CurveTexture = null

# 预分配对象池（全程复用，零运行时分配）
var _spark_pool: Array[Dictionary] = []
var _mote_pool: Array[Dictionary] = []
var _wisp_pool: Array[Dictionary] = []
var _shard_pool: Array[Dictionary] = []
var _flare_pool: Array[Dictionary] = []
var _ring_pool: Array[Dictionary] = []
var _dome_pool: Array[Dictionary] = []
var _slash_pool: Array[Dictionary] = []
var _light_pool: Array[Dictionary] = []
var _lightning_pool: Array[Dictionary] = []

var _spark_idx: int = 0
var _mote_idx: int = 0
var _wisp_idx: int = 0
var _shard_idx: int = 0
var _flare_idx: int = 0
var _ring_idx: int = 0
var _dome_idx: int = 0
var _slash_idx: int = 0
var _light_idx: int = 0
var _lightning_idx: int = 0

var _prewarm_node: Node3D = null
var _prewarm_frames: int = 0


func _ready() -> void:
	MAGIC_CIRCLE_SCRIPT._ensure_shared_cache()
	_build_shared_resources()
	_build_all_pools()
	_start_pipeline_prewarm()
	EventBus.combat_vfx_requested.connect(_on_vfx_requested)


func _build_shared_resources() -> void:
	_shared_quad = QuadMesh.new()
	_shared_quad.size = Vector2(1.0, 1.0)

	_shared_plane = PlaneMesh.new()
	_shared_plane.size = Vector2(2.0, 2.0)

	_shared_sphere = SphereMesh.new()
	_shared_sphere.radius = 0.6
	_shared_sphere.height = 1.2
	_shared_sphere.radial_segments = 20
	_shared_sphere.rings = 12

	_shared_unit_cyl = CylinderMesh.new()
	_shared_unit_cyl.top_radius = 1.0
	_shared_unit_cyl.bottom_radius = 1.0
	_shared_unit_cyl.height = 1.0
	_shared_unit_cyl.radial_segments = 6

	_shared_torus = TorusMesh.new()
	_shared_torus.inner_radius = 0.86
	_shared_torus.outer_radius = 1.0
	_shared_torus.rings = 24
	_shared_torus.ring_segments = 8

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.70, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.95),
		Color(1.0, 1.0, 1.0, 0.90),
		Color(0.85, 0.85, 0.85, 0.45),
		Color(0.6, 0.6, 0.6, 0.0),
	])
	_shared_fade_grad = GradientTexture1D.new()
	_shared_fade_grad.gradient = grad

	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.45))
	sc.add_point(Vector2(0.18, 1.05))
	sc.add_point(Vector2(1.0, 0.06))
	_shared_scale_curve = CurveTexture.new()
	_shared_scale_curve.curve = sc


func _build_all_pools() -> void:
	for _i in range(8):
		_spark_pool.append(_create_particle_entry(1, 28, 0.44, Vector2(0.08, 0.46), 7.8, -11.0, 1.85))
	for _i in range(6):
		_mote_pool.append(_create_particle_entry(0, 16, 0.42, Vector2(0.22, 0.22), 3.4, 1.4, 1.65))
	for _i in range(4):
		_wisp_pool.append(_create_particle_entry(2, 16, 0.62, Vector2(0.65, 0.65), 4.2, 1.2, 1.25))
	for _i in range(4):
		_shard_pool.append(_create_particle_entry(3, 22, 0.52, Vector2(0.20, 0.28), 7.2, -9.0, 1.80))

	for _i in range(8):
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_quad
		var smat := ShaderMaterial.new()
		smat.shader = PARTICLE_GLOW_SHADER
		smat.set_shader_parameter("shape_mode", 0)
		smat.set_shader_parameter("hdr_boost", 2.1)
		smat.set_shader_parameter("billboard_camera", true)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_flare_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.2, "s0": 0.2, "s1": 1.0, "col": Color.WHITE})

	for _i in range(8):
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_plane
		var smat := ShaderMaterial.new()
		smat.shader = TELEGRAPH_SHADER
		smat.set_shader_parameter("fill_progress", 0.95)
		smat.set_shader_parameter("intensity", 1.55)
		smat.set_shader_parameter("spin_speed", 3.2)
		smat.set_shader_parameter("alpha_scale", 0.85)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_ring_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.3, "s0": 0.3, "s1": 2.5, "flat": true})

	for _i in range(4):
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_sphere
		var smat := ShaderMaterial.new()
		smat.shader = PILLAR_SHADER
		smat.set_shader_parameter("intensity", 1.55)
		smat.set_shader_parameter("scroll_speed", 3.2)
		smat.set_shader_parameter("twist_amount", 2.0)
		smat.set_shader_parameter("fresnel_power", 2.5)
		smat.set_shader_parameter("edge_fade_v", 0.0)
		smat.set_shader_parameter("alpha_scale", 0.52)
		mi.material_override = smat
		mi.visible = false
		add_child(mi)
		_dome_pool.append({"node": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.3, "s0": 0.3, "s1": 2.4, "base_alpha": 0.52})

	for _i in range(6):
		var holder := Node3D.new()
		holder.visible = false
		add_child(holder)
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_plane
		var smat := ShaderMaterial.new()
		smat.shader = SLASH_SHADER
		smat.set_shader_parameter("core_color", Color(0.95, 0.98, 1.0, 1.0))
		smat.set_shader_parameter("hdr_intensity", 1.85)
		mi.material_override = smat
		holder.add_child(mi)
		_slash_pool.append({"holder": holder, "mesh": mi, "mat": smat, "active": false, "t": 0.0, "dur": 0.3, "base_scale": 2.0})

	for _i in range(4):
		var light := OmniLight3D.new()
		light.omni_range = 10.5
		light.visible = false
		add_child(light)
		_light_pool.append({"light": light, "active": false, "t": 0.0, "dur": 0.2, "energy": 3.5})

	for _i in range(3):
		_lightning_pool.append(_create_lightning_rig())


func _create_particle_entry(shape_mode: int, amount: int, lifetime: float, quad_size: Vector2, speed: float, grav_y: float, hdr_boost: float) -> Dictionary:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.94
	p.amount = amount
	p.lifetime = lifetime
	p.emitting = false

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.22
	pm.direction = Vector3(0, 0.65, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = speed * 0.42
	pm.initial_velocity_max = speed
	pm.damping_min = 1.8
	pm.damping_max = 3.8
	pm.gravity = Vector3(0, grav_y, 0)
	pm.scale_min = 0.55
	pm.scale_max = 1.25
	pm.color_ramp = _shared_fade_grad
	pm.scale_curve = _shared_scale_curve
	p.process_material = pm

	var smat := ShaderMaterial.new()
	smat.shader = PARTICLE_GLOW_SHADER
	smat.set_shader_parameter("shape_mode", shape_mode)
	smat.set_shader_parameter("tint_color", Color.WHITE)
	smat.set_shader_parameter("core_color", Color(1.0, 0.97, 0.90, 1.0))
	smat.set_shader_parameter("hdr_boost", hdr_boost)
	smat.set_shader_parameter("billboard_camera", true)

	var qm := QuadMesh.new()
	qm.size = quad_size
	qm.material = smat
	p.draw_pass_1 = qm

	add_child(p)
	p.global_position = Vector3(0.0, -40.0, 0.0)
	return {"node": p, "pm": pm, "mat": smat, "base_speed": speed, "hdr": hdr_boost}


func _create_lightning_rig() -> Dictionary:
	var holder := Node3D.new()
	holder.visible = false
	add_child(holder)

	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	core_mat.albedo_color = Color(0.92, 0.98, 1.0, 0.95)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.85, 0.95, 1.0)
	core_mat.emission_energy_multiplier = 2.4

	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = PILLAR_SHADER
	outer_mat.set_shader_parameter("primary_color", Color(0.22, 0.85, 1.0, 1.0))
	outer_mat.set_shader_parameter("secondary_color", Color(0.92, 0.98, 1.0, 1.0))
	outer_mat.set_shader_parameter("intensity", 2.0)
	outer_mat.set_shader_parameter("scroll_speed", -5.5)
	outer_mat.set_shader_parameter("edge_fade_v", 0.05)
	outer_mat.set_shader_parameter("alpha_scale", 0.72)

	var core_segs: Array[MeshInstance3D] = []
	var outer_segs: Array[MeshInstance3D] = []
	var fork_segs: Array[MeshInstance3D] = []
	for _i in range(8):
		var c := MeshInstance3D.new()
		c.mesh = _shared_unit_cyl
		c.material_override = core_mat
		holder.add_child(c)
		core_segs.append(c)

		var o := MeshInstance3D.new()
		o.mesh = _shared_unit_cyl
		o.material_override = outer_mat
		holder.add_child(o)
		outer_segs.append(o)

	for _i in range(4):
		var f := MeshInstance3D.new()
		f.mesh = _shared_unit_cyl
		f.material_override = outer_mat
		f.visible = false
		holder.add_child(f)
		fork_segs.append(f)

	return {
		"holder": holder,
		"core_mat": core_mat,
		"outer_mat": outer_mat,
		"core_segs": core_segs,
		"outer_segs": outer_segs,
		"fork_segs": fork_segs,
		"active": false,
		"t": 0.0,
		"dur": 0.24,
	}


func _start_pipeline_prewarm() -> void:
	# 在进入战场的黑幕转场期间，将所有 (Mesh × Shader) 组合短暂微缩放入视野预编译 Vulkan PSO，彻底消除首次出招卡顿！
	_prewarm_node = Node3D.new()
	_prewarm_node.position = Vector3(0.0, 1.0, 0.0)
	_prewarm_node.scale = Vector3.ONE * 0.002
	add_child(_prewarm_node)

	var combos := [
		[_shared_plane, CIRCLE_SHADER],
		[_shared_plane, TELEGRAPH_SHADER],
		[_shared_plane, SLASH_SHADER],
		[_shared_unit_cyl, PILLAR_SHADER],
		[_shared_sphere, PILLAR_SHADER],
		[_shared_torus, PILLAR_SHADER],
		[_shared_quad, PARTICLE_GLOW_SHADER],
	]
	for item in combos:
		var mi := MeshInstance3D.new()
		mi.mesh = item[0]
		var sm := ShaderMaterial.new()
		sm.shader = item[1]
		mi.material_override = sm
		_prewarm_node.add_child(mi)

	# 预热 4 种形状的 GPU 粒子计算管线（发射 1 帧极小微粒于地下不可见处）
	for pool in [_spark_pool, _mote_pool, _wisp_pool, _shard_pool]:
		if pool.size() > 0:
			var p := pool[0]["node"] as GPUParticles3D
			p.global_position = Vector3(0.0, -3.0, 0.0)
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

	for r in _ring_pool:
		if not bool(r["active"]):
			continue
		r["t"] = float(r["t"]) + delta
		var u := clampf(float(r["t"]) / maxf(float(r["dur"]), 0.01), 0.0, 1.0)
		var mi := r["node"] as MeshInstance3D
		if u >= 1.0:
			r["active"] = false
			mi.visible = false
		else:
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			var sc := lerpf(float(r["s0"]), float(r["s1"]), ease_u)
			mi.scale = Vector3(sc, 1.0, sc) if bool(r["flat"]) else Vector3.ONE * sc
			(r["mat"] as ShaderMaterial).set_shader_parameter("alpha_scale", (1.0 - u) * 0.82)

	for d in _dome_pool:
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
			var sc := float(s["base_scale"]) * (0.94 + u * 0.30)
			mi.scale = Vector3(sc, 1.0, sc)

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
		var holder := lb["holder"] as Node3D
		if u >= 1.0:
			lb["active"] = false
			holder.visible = false
		else:
			(lb["core_mat"] as StandardMaterial3D).albedo_color.a = (1.0 - u) * 0.95
			(lb["outer_mat"] as ShaderMaterial).set_shader_parameter("alpha_scale", (1.0 - u) * 0.72)


func _on_vfx_requested(vfx_type: String, world_pos: Vector3, color: Color, scale_val: float) -> void:
	match vfx_type:
		"hit_sparks":
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, color, scale_val, 1.75)
			_emit_pooled_particle(_mote_pool, "_mote_idx", world_pos, color.lightened(0.25), scale_val * 0.85, 1.55)
			_trigger_flare(world_pos, color, 0.22, 0.95 * scale_val, 0.16)
			_trigger_ring(world_pos, color, Color(1.0, 0.96, 0.88), 0.18, 1.45 * scale_val, 0.20, false)
			_trigger_light(world_pos, color, 2.8 * scale_val, 0.14)
		"parry_clash":
			var gold := Color(1.0, 0.84, 0.36, 1.0)
			var crimson := Color(0.98, 0.38, 0.16, 1.0)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, gold, scale_val * 1.25, 2.15)
			_emit_pooled_particle(_shard_pool, "_shard_idx", world_pos, crimson, scale_val, 1.85)
			_trigger_flare(world_pos, gold, 0.35, 1.95 * scale_val, 0.24)
			_trigger_ring(world_pos, gold, Color(1.0, 0.96, 0.82), 0.25, 3.2 * scale_val, 0.26, false)
			_trigger_ring(world_pos, crimson, gold, 0.25, 2.6 * scale_val, 0.24, true)
			_trigger_dome(world_pos, gold, crimson, 0.25, 1.65 * scale_val, 0.22, 0.45)
			_trigger_light(world_pos, gold, 4.8, 0.22)
		"perfect_dodge":
			_emit_pooled_particle(_mote_pool, "_mote_idx", world_pos, color, scale_val, 1.75)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos, color.lightened(0.2), scale_val * 0.85, 1.65)
			_trigger_ring(world_pos, color, Color(0.85, 1.0, 0.94), 0.25, 2.2 * scale_val, 0.24, true)
			_trigger_light(world_pos, color, 3.2, 0.18)
		"heavy_slam":
			var hot_c := color.lightened(0.35)
			_trigger_ring(world_pos + Vector3(0, 0.08, 0), color, hot_c, 0.55, 4.4 * scale_val, 0.44, true)
			_trigger_dome(world_pos + Vector3(0, 0.12, 0), color, hot_c, 0.45, 2.8 * scale_val, 0.34, 0.46)
			_emit_pooled_particle(_spark_pool, "_spark_idx", world_pos + Vector3(0, 0.30, 0), color, scale_val * 1.2, 1.95)
			_emit_pooled_particle(_wisp_pool, "_wisp_idx", world_pos + Vector3(0, 0.22, 0), hot_c, scale_val, 1.20)
			_trigger_light(world_pos + Vector3(0, 1.0, 0), color, 5.0, 0.28)
		"lightning_strike":
			_trigger_lightning(world_pos, color, scale_val)
		"force_inject":
			_emit_pooled_particle(_mote_pool, "_mote_idx", world_pos, color, scale_val * 0.85, 1.55)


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
	mi.scale = Vector3(2.0 * size_scale, 1.0, 2.0 * size_scale)
	mat.set_shader_parameter("slash_color", color)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("alpha_scale", 0.92)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = duration
	item["base_scale"] = 2.0 * size_scale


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


func _trigger_ring(pos: Vector3, primary: Color, accent: Color, s0: float, s1: float, dur: float, flat: bool) -> void:
	var item: Dictionary = _ring_pool[_ring_idx]
	_ring_idx = (_ring_idx + 1) % _ring_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.rotation_degrees.x = 0.0 if flat else 90.0
	mi.scale = Vector3(s0, 1.0, s0) if flat else Vector3.ONE * s0
	mi.visible = true
	mat.set_shader_parameter("danger_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("accent_color", Color(accent.r, accent.g, accent.b, 1.0))
	mat.set_shader_parameter("alpha_scale", 0.82)
	item["active"] = true
	item["t"] = 0.0
	item["dur"] = dur
	item["s0"] = s0
	item["s1"] = s1
	item["flat"] = flat


func _trigger_dome(pos: Vector3, primary: Color, secondary: Color, s0: float, s1: float, dur: float, base_alpha: float) -> void:
	var item: Dictionary = _dome_pool[_dome_idx]
	_dome_idx = (_dome_idx + 1) % _dome_pool.size()
	var mi := item["node"] as MeshInstance3D
	var mat := item["mat"] as ShaderMaterial
	mi.global_position = pos
	mi.scale = Vector3.ONE * s0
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
	var rig: Dictionary = _lightning_pool[_lightning_idx]
	_lightning_idx = (_lightning_idx + 1) % _lightning_pool.size()
	var holder := rig["holder"] as Node3D
	holder.global_position = ground_pos
	holder.visible = true

	var core_mat := rig["core_mat"] as StandardMaterial3D
	var outer_mat := rig["outer_mat"] as ShaderMaterial
	core_mat.albedo_color.a = 0.95
	outer_mat.set_shader_parameter("primary_color", Color(color.r, color.g, color.b, 1.0))
	outer_mat.set_shader_parameter("alpha_scale", 0.72)

	var core_segs: Array = rig["core_segs"]
	var outer_segs: Array = rig["outer_segs"]
	var fork_segs: Array = rig["fork_segs"]
	for f in fork_segs:
		(f as MeshInstance3D).visible = false

	var fork_used := 0
	var prev := Vector3(randf_range(-1.2, 1.2), 14.0, randf_range(-1.2, 1.2))
	for seg in range(8):
		var next := prev.lerp(Vector3(0, 0.15, 0), 1.0 / float(8 - seg))
		if seg < 7:
			next.x += randf_range(-0.72, 0.72)
			next.z += randf_range(-0.72, 0.72)
		_place_cyl_segment(core_segs[seg] as MeshInstance3D, prev, next, 0.042 * scale_val)
		_place_cyl_segment(outer_segs[seg] as MeshInstance3D, prev, next, 0.125 * scale_val)
		if seg >= 2 and seg <= 5 and fork_used < fork_segs.size() and randf() < 0.65:
			var fork_end := next + Vector3(randf_range(-2.0, 2.0), randf_range(-2.2, -0.7), randf_range(-2.0, 2.0))
			var fseg := fork_segs[fork_used] as MeshInstance3D
			fseg.visible = true
			_place_cyl_segment(fseg, next, fork_end, 0.065 * scale_val)
			fork_used += 1
		prev = next

	rig["active"] = true
	rig["t"] = 0.0
	rig["dur"] = 0.24

	_trigger_ring(ground_pos + Vector3(0, 0.06, 0), color, Color(0.95, 0.98, 1.0), 0.35, 2.6 * scale_val, 0.30, true)
	_emit_pooled_particle(_spark_pool, "_spark_idx", ground_pos + Vector3(0, 0.45, 0), color, scale_val, 2.0)
	_trigger_flare(ground_pos + Vector3(0, 0.55, 0), color, 0.3, 1.65 * scale_val, 0.20)
	_trigger_light(ground_pos + Vector3(0, 1.4, 0), color, 5.2, 0.20)


func _place_cyl_segment(mi: MeshInstance3D, p0: Vector3, p1: Vector3, radius: float) -> void:
	var diff := p1 - p0
	var seg_len := maxf(diff.length(), 0.01)
	mi.position = (p0 + p1) * 0.5
	mi.quaternion = Quaternion(Vector3.UP, diff / seg_len)
	mi.scale = Vector3(radius, seg_len, radius)
