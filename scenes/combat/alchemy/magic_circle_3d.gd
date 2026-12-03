extends Node3D
## 2026 电影级三幕大招演武魔法阵（MagicCircle3D v5.0 — Ultimate Director）：
## - 第一幕 [0.00s..0.30s] 聚势真空（ACT I）：发射 "cast" 导演指令、镜头压近荷倾、空间螺旋抽吸流带向心坍缩、
##   地盘焦土星盘急剧展开、亚低音抽吸音效蓄力；
## - 第二幕 [0.30s..尾声] 爆发高潮（ACT II）：发射 "impact" 导演指令 + 0.062~0.085s 电影级顿帧 + 镜头瞬拉广角 +
##   屏幕放射模糊/色散震波/无白屏对比度冲击帧/暗金大招横幅 + 场景压暗（大招独占光影舞台）：
##   · 引力(G)：26m 冲天双极类星体喷流 + 10 块破土掀飞玄武岩板块 + 巨型引力透镜黑洞 + 3D 吸积漏斗涡流；
##   · 电磁(E)：天穹雷暴闪光 + 2.2x 巨型天裂雷枪直贯战区 + 0.45s 高频连环落雷；
##   · 强核(S)：6 根 6.5m 锻造熔岩封锁长枪自 18.5m 天穹依次砸落插地 + 熔岩火羽向心压缩 + 1.25s 二段核聚变超新星；
##   · 弱核(W)：暗墨幽绿深渊衰败瘴气羽流 + 3 道高速横切弯弧衰败风刃；
##   · 大统一(G+E+S+W)：42px 影院黑边 + 金白双极类星体光柱 + 4 层 1.42x 暗金冷银金属星盘 + 裂地巨岩 + 天裂神雷！
## - 第三幕 [最后 0.72s] 坍缩超新星（ACT III）：前 0.36s 奇点向心剧烈收束，随后发射 "collapse" 二段冲击波、
##   悬浮玄武岩四散炸飞、补发 22% 收尾伤害并干净退场。

const CIRCLE_SHADER: Shader = preload("res://shaders/magic_circle.gdshader")
const PILLAR_SHADER: Shader = preload("res://shaders/energy_vortex_pillar.gdshader")
const PARTICLE_GLOW_SHADER: Shader = preload("res://shaders/vfx_particle_glow.gdshader")
const DISTORTION_SHADER: Shader = preload("res://shaders/vfx_distortion_wave.gdshader")
const SLASH_SHADER: Shader = preload("res://shaders/slash_arc.gdshader")

const ACT_I_DURATION: float = 0.30
const ACT_III_WINDOW: float = 0.72
const ACT_III_DETONATE_BEFORE_END: float = 0.36

static var _cache_ready: bool = false
static var _m_plane: PlaneMesh = null
static var _m_vortex_quad: QuadMesh = null
static var _vortex_scale_curve: CurveTexture = null
static var _vortex_fade_grad: GradientTexture1D = null

@onready var ground_mesh: MeshInstance3D = $GroundDisc
@onready var pillar_mesh: MeshInstance3D = $EnergyPillar
@onready var spell_light: OmniLight3D = $SpellLight
@onready var vortex_particles: GPUParticles3D = $VortexParticles
@onready var fx_container: Node3D = $ManifestationRoot

var _recipe: Dictionary = {}
var _targets: Array[Node3D] = []
var _player: Node3D = null
var _elapsed: float = 0.0
var _duration: float = 4.5
var _tick_timer: float = 0.0
var _lightning_timer: float = 0.0
var _lightning_idx: int = 0
var _burst_fired: bool = false
var _material: ShaderMaterial = null
var _pillar_mat: ShaderMaterial = null

var _act_state: int = 0 # 0 = ACT_I_CAST, 1 = ACT_II_ERUPT, 2 = ACT_III_COLLAPSE
var _collapse_detonated: bool = false
var _pillar_active_elapsed: float = 0.0

var _has_g := false
var _has_e := false
var _has_s := false
var _has_w := false
var _is_unification := false

var _suction_streams: MeshInstance3D = null
var _suction_mat: ShaderMaterial = null
var _gravity_core: Node3D = null
var _gravity_funnel: MeshInstance3D = null
var _quasar_jet: MeshInstance3D = null
var _quasar_jet_mat: ShaderMaterial = null
var _gravity_rocks: Array[Node3D] = []
var _tectonic_slabs: Array[MeshInstance3D] = []
var _strong_plumes: Array[MeshInstance3D] = []
var _strong_spears: Array[MeshInstance3D] = []
var _strong_sun: MeshInstance3D = null
var _weak_plumes: Array[MeshInstance3D] = []
var _weak_blades: Array[MeshInstance3D] = []
var _unification_rings: Array[MeshInstance3D] = []


static func _ensure_shared_cache() -> void:
	if _cache_ready:
		return
	_cache_ready = true
	VfxMeshFactory.prewarm_all()

	_m_plane = PlaneMesh.new()
	_m_plane.size = Vector2(1.0, 1.0)

	_m_vortex_quad = QuadMesh.new()
	_m_vortex_quad.size = Vector2(0.24, 0.24)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.90, 0.0),
		Color(1.0, 0.96, 0.90, 0.92),
		Color(0.88, 0.82, 0.76, 0.55),
		Color(0.45, 0.40, 0.36, 0.0),
	])
	_vortex_fade_grad = GradientTexture1D.new()
	_vortex_fade_grad.gradient = grad

	var sc_curve := Curve.new()
	sc_curve.add_point(Vector2(0.0, 0.35))
	sc_curve.add_point(Vector2(0.25, 1.05))
	sc_curve.add_point(Vector2(1.0, 0.08))
	_vortex_scale_curve = CurveTexture.new()
	_vortex_scale_curve.curve = sc_curve


func setup(recipe: Dictionary, target_or_list: Variant, player_ref: Node3D) -> void:
	_ensure_shared_cache()
	_recipe = recipe.duplicate(true)
	_targets.clear()
	if target_or_list is Array:
		for t in target_or_list:
			if t is Node3D and is_instance_valid(t):
				_targets.append(t as Node3D)
	elif target_or_list is Node3D and is_instance_valid(target_or_list):
		_targets.append(target_or_list as Node3D)
	_player = player_ref
	_duration = maxf(2.0, float(_recipe.get("duration", 4.5)))
	_act_state = 0
	_collapse_detonated = false
	_pillar_active_elapsed = 0.0

	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(0.56, 0.24, 0.92))
	var sc: Color = _recipe.get("secondary_color", Color(0.92, 0.74, 0.36))

	var elems: Array = _recipe.get("elements", [])
	_is_unification = String(_recipe.get("id", "")) == "grand_unification"
	_has_g = _is_unification or elems.has("G")
	_has_e = _is_unification or elems.has("E")
	_has_s = _is_unification or elems.has("S")
	_has_w = _is_unification or elems.has("W")

	var vor_tex := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")

	# 1. 地面焦土灼刻炼金星盘（第一幕 0.26s 利落展开）
	if ground_mesh != null:
		ground_mesh.scale = Vector3(0.35, 1.0, 0.35)
		_material = ShaderMaterial.new()
		_material.shader = CIRCLE_SHADER
		_material.set_shader_parameter("primary_color", pc)
		_material.set_shader_parameter("secondary_color", sc)
		_material.set_shader_parameter("intensity", 1.82 if _is_unification else 1.56)
		_material.set_shader_parameter("spin_speed", 1.35 if bool(_recipe.get("delayed_burst", false)) else 0.85)
		_material.set_shader_parameter("alpha_scale", 0.94)
		if vor_tex != null:
			_material.set_shader_parameter("voronoi_tex", vor_tex)
		if cloud_tex != null:
			_material.set_shader_parameter("cloud_tex", cloud_tex)
		ground_mesh.material_override = _material
		var gtw := create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		gtw.tween_property(ground_mesh, "scale", Vector3(radius * 2.0, 1.0, radius * 2.0), 0.26)

	# 2. 有机外展湍流开阵气柱（第一幕先蓄力隐藏，第二幕爆发点亮）
	if pillar_mesh != null:
		pillar_mesh.mesh = VfxMeshFactory.get_vortex_plume_mesh()
		pillar_mesh.position = Vector3(0.0, 0.0, 0.0)
		pillar_mesh.scale = Vector3(radius * 0.46, 11.5, radius * 0.46)
		_pillar_mat = _make_volumetric_mat(pc, sc, Color(0.03, 0.03, 0.05), 1.85 if _is_unification else 1.58, 3.2, 2.8, 0.22, 0.0, 0.24, 0.52)
		pillar_mesh.material_override = _pillar_mat
		pillar_mesh.visible = false

	# 3. 氛围点光源（第一幕暗蓄，第二幕爆发照亮四周石面与角色金属边）
	if spell_light != null:
		spell_light.light_color = pc.lerp(sc, 0.35)
		spell_light.light_energy = 2.4
		spell_light.omni_range = radius * 3.0

	# 4. 纤细升腾余烬星尘粒子
	if vortex_particles != null:
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_radius = radius * 0.90
		pm.emission_ring_inner_radius = radius * 0.22
		pm.emission_ring_height = 0.26
		pm.emission_ring_axis = Vector3(0, 1, 0)
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 18.0
		pm.initial_velocity_min = 2.8
		pm.initial_velocity_max = 6.2
		pm.orbit_velocity_min = 0.56
		pm.orbit_velocity_max = 1.12
		pm.gravity = Vector3(0, 0.65, 0)
		pm.scale_min = 0.52
		pm.scale_max = 1.25
		pm.color_ramp = _vortex_fade_grad
		pm.scale_curve = _vortex_scale_curve
		vortex_particles.process_material = pm

		var vmat := ShaderMaterial.new()
		vmat.shader = PARTICLE_GLOW_SHADER
		vmat.set_shader_parameter("shape_mode", 0)
		vmat.set_shader_parameter("tint_color", pc.lerp(sc, 0.44))
		vmat.set_shader_parameter("core_color", Color(1.0, 0.96, 0.88, 1.0))
		vmat.set_shader_parameter("hdr_boost", 1.95)
		vmat.set_shader_parameter("billboard_camera", true)
		if cloud_tex != null:
			vmat.set_shader_parameter("cloud_tex", cloud_tex)

		var qm := _m_vortex_quad.duplicate() as QuadMesh
		qm.material = vmat
		vortex_particles.draw_pass_1 = qm
		vortex_particles.amount = 92 if _is_unification else 62
		vortex_particles.emitting = true

	# 5. 第一幕真空螺旋抽吸流带（挂在根节点上，第一幕急速向心收缩，呈现空气被抽干的蓄力张力！）
	_suction_streams = MeshInstance3D.new()
	_suction_streams.mesh = VfxMeshFactory.get_suction_stream_mesh()
	_suction_streams.position = Vector3(0.0, 2.35, 0.0)
	_suction_streams.scale = Vector3.ONE * (1.30 if _is_unification else 1.12)
	_suction_mat = _make_volumetric_mat(
		pc, sc, Color(0.03, 0.02, 0.05),
		1.85 if _is_unification else 1.55, 4.2, 4.6, 0.16, 0.78, 0.14, 0.42
	)
	_suction_streams.material_override = _suction_mat
	add_child(_suction_streams)

	# 6. 预先构建四大基本力宏大奇观，但在第一幕先压束在奇点内部，待 0.30s 第二幕雷霆炸开！
	_build_force_manifestations(radius, pc, sc)
	fx_container.scale = Vector3.ONE * 0.04
	fx_container.visible = false

	# 7. 第一幕导演信号 & 真空抽吸亚低音音效
	EventBus.ultimate_cinematic_requested.emit("cast", _recipe, global_position)
	AudioManager.play_sfx("ult_vacuum_suction", -2.0, 0.92 if _is_unification else 1.0, 0.02)

	# 8. 即时主角增益（零延迟手感）
	if _player != null and is_instance_valid(_player):
		var buff_dur := float(_recipe.get("weapon_buff_duration", 0.0))
		if buff_dur > 0.0 and _player.has_method("apply_weapon_buff"):
			_player.call("apply_weapon_buff", buff_dur, float(_recipe.get("weapon_damage_mult", 1.45)))
		var spd_boost := float(_recipe.get("player_speed_boost", 1.0))
		if spd_boost > 1.01 and _player.has_method("apply_speed_boost"):
			_player.call("apply_speed_boost", _duration, spd_boost)


func _build_force_manifestations(radius: float, _pc: Color, _sc: Color) -> void:
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
	var slash_tex := VfxMeshFactory.get_vfx_texture("vfx_slash_brush")
	var dome_mesh := VfxMeshFactory.get_subdivided_dome_mesh()
	var plume_mesh := VfxMeshFactory.get_vortex_plume_mesh()

	# [引力 G] 真实屏幕空间引力透镜黑洞 + 26m 冲天双极类星体喷流 + 3D 吸积漏斗 + 10 块裂地玄武岩板块 + 12 块绕轨碎石
	if _has_g:
		_gravity_core = Node3D.new()
		_gravity_core.position = Vector3(0.0, 2.75, 0.0)
		fx_container.add_child(_gravity_core)

		var bh := MeshInstance3D.new()
		bh.mesh = dome_mesh
		bh.scale = Vector3.ONE * (2.95 if _is_unification else 2.45)
		var bh_mat := ShaderMaterial.new()
		bh_mat.shader = DISTORTION_SHADER
		bh_mat.set_shader_parameter("fx_mode", 1) # Gravitational Lensing Black Hole!
		bh_mat.set_shader_parameter("primary_color", Color(0.58, 0.22, 0.98, 1.0))
		bh_mat.set_shader_parameter("secondary_color", Color(1.0, 0.86, 0.54, 1.0))
		bh_mat.set_shader_parameter("distortion_strength", 0.112 if _is_unification else 0.096)
		bh_mat.set_shader_parameter("rim_intensity", 2.05)
		bh_mat.set_shader_parameter("alpha_scale", 1.0)
		if cloud_tex != null:
			bh_mat.set_shader_parameter("cloud_tex", cloud_tex)
		bh.material_override = bh_mat
		_gravity_core.add_child(bh)

		# 26m 冲天双极类星体相对论喷流束（外层等离子漩涡 + 炽热内芯针束，贯穿黑洞核心直刺天穹！）
		_quasar_jet = MeshInstance3D.new()
		_quasar_jet.mesh = VfxMeshFactory.get_quasar_jet_mesh()
		_quasar_jet.position = Vector3(0.0, 0.0, 0.0)
		_quasar_jet.rotation = Vector3(0.05, 0.0, -0.04)
		var jet_p := Color(1.0, 0.82, 0.42) if _is_unification else Color(0.68, 0.30, 1.0)
		var jet_s := Color(1.0, 0.98, 0.90) if _is_unification else Color(1.0, 0.88, 0.62)
		_quasar_jet_mat = _make_volumetric_mat(
			jet_p, jet_s, Color(0.14, 0.06, 0.24) if not _is_unification else Color(0.24, 0.16, 0.06),
			3.85 if _is_unification else 3.45, 5.6, 3.6, 0.05, 0.92, 0.12, 0.05
		)
		_quasar_jet_mat.set_shader_parameter("noise_scale", 2.15)
		_quasar_jet_mat.set_shader_parameter("fresnel_power", 1.10)
		_quasar_jet.material_override = _quasar_jet_mat
		_gravity_core.add_child(_quasar_jet)

		# 炽白类星体核心等离子针束（确保 26m 天柱核心耀眼通透，绝不被暗烟遮暗！）
		var jet_core := MeshInstance3D.new()
		jet_core.mesh = VfxMeshFactory.get_quasar_jet_mesh()
		jet_core.scale = Vector3(0.36, 1.0, 0.36)
		var core_mat := _make_volumetric_mat(
			jet_s, Color(1.0, 0.99, 0.95), jet_p,
			4.0, 7.2, -2.4, 0.04, 0.96, 0.06, 0.0
		)
		core_mat.set_shader_parameter("noise_scale", 1.55)
		core_mat.set_shader_parameter("fresnel_power", 0.95)
		jet_core.material_override = core_mat
		_quasar_jet.add_child(jet_core)

		# 3D 立体吸积漏斗涡流
		_gravity_funnel = MeshInstance3D.new()
		_gravity_funnel.mesh = VfxMeshFactory.get_accretion_funnel_mesh()
		var f_sc := 1.72 if _is_unification else 1.42
		_gravity_funnel.scale = Vector3(f_sc, f_sc, f_sc)
		_gravity_funnel.rotation = Vector3(0.26, 0.0, 0.18)
		_gravity_funnel.material_override = _make_volumetric_mat(
			Color(0.56, 0.22, 0.96), Color(1.0, 0.82, 0.46), Color(0.03, 0.02, 0.06),
			1.95, 3.0, 4.2, 0.14, 0.80, 0.10, 0.46
		)
		_gravity_core.add_child(_gravity_funnel)

		# 1024px 雕刻黑曜石 PBR 玄武岩材质（真实岩纹法线 + 潮湿粗糙度 + 边缘冷高光，彻底告别纯色块！）
		var rock_mat := StandardMaterial3D.new()
		rock_mat.albedo_color = Color(0.54, 0.56, 0.64, 1.0)
		rock_mat.roughness = 0.72
		rock_mat.metallic = 0.26
		rock_mat.uv1_triplanar = true
		rock_mat.uv1_scale = Vector3(1.25, 1.25, 1.25)
		var rock_alb: Texture2D = load("res://assets/textures/pbr/obsidian_etched_albedo.png")
		var rock_nrm: Texture2D = load("res://assets/textures/pbr/obsidian_etched_normal.png")
		var rock_orm: Texture2D = load("res://assets/textures/pbr/obsidian_etched_orm.png")
		if rock_alb != null:
			rock_mat.albedo_texture = rock_alb
		if rock_nrm != null:
			rock_mat.normal_enabled = true
			rock_mat.normal_texture = rock_nrm
			rock_mat.normal_scale = 1.35
		if rock_orm != null:
			rock_mat.roughness_texture = rock_orm
			rock_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			rock_mat.ao_enabled = true
			rock_mat.ao_texture = rock_orm
			rock_mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		rock_mat.rim_enabled = true
		rock_mat.rim = 0.48
		rock_mat.rim_tint = 0.65
		rock_mat.emission_enabled = true
		rock_mat.emission = Color(0.86, 0.68, 0.34, 1.0) if _is_unification else Color(0.48, 0.20, 0.88, 1.0)
		rock_mat.emission_energy_multiplier = 0.06

		# 10 块巨型裂地玄武岩板块（第二幕从战区地面破土掀飞悬浮、绕奇点飞旋，第三幕向四周炸飞！）
		var slab_mesh := VfxMeshFactory.get_tectonic_slab_mesh()
		for i in range(10):
			var slab := MeshInstance3D.new()
			slab.mesh = slab_mesh
			slab.material_override = rock_mat
			var ang := float(i) * (TAU / 10.0) + randf_range(-0.18, 0.18)
			var orb_r := randf_range(radius * 0.48, radius * 0.94)
			var target_y := randf_range(1.35, 4.55)
			var sc_f := randf_range(0.78, 1.38)
			slab.scale = Vector3(sc_f, sc_f * randf_range(0.88, 1.32), sc_f)
			slab.position = Vector3(cos(ang) * orb_r, -1.35, sin(ang) * orb_r)
			slab.rotation = Vector3(randf_range(-0.55, 0.55), ang, randf_range(-0.55, 0.55))
			slab.set_meta("angle", ang)
			slab.set_meta("orbit_r", orb_r)
			slab.set_meta("target_y", target_y)
			slab.set_meta("cur_y", -1.35)
			slab.set_meta("erupt_delay", float(i) * 0.025)
			slab.set_meta("spin", Vector3(randf_range(0.7, 1.7), randf_range(1.1, 2.2), randf_range(0.5, 1.4)))
			slab.set_meta("blast_vel", Vector3.ZERO)
			fx_container.add_child(slab)
			_tectonic_slabs.append(slab)

		# 12 块小玄武岩碎石绕黑洞吸入
		var rock_mesh := VfxMeshFactory.get_rock_debris_mesh()
		for i in range(12):
			var rk := MeshInstance3D.new()
			rk.mesh = rock_mesh
			rk.material_override = rock_mat
			var sc_f := randf_range(0.55, 1.25)
			rk.scale = Vector3(sc_f, sc_f * randf_range(0.75, 1.25), sc_f)
			rk.set_meta("angle", float(i) * (TAU / 12.0))
			rk.set_meta("orbit_r", randf_range(radius * 0.30, radius * 0.74))
			rk.set_meta("orbit_y", randf_range(0.95, 3.65))
			rk.set_meta("blast_vel", Vector3.ZERO)
			fx_container.add_child(rk)
			_gravity_rocks.append(rk)

	# [强核力 S] 6 根 6.5m 锻造熔岩封锁长枪从天依次砸落插地 + 6 股暗烟熔岩火羽 + 沸腾太阳核
	if _has_s:
		var spear_mesh := VfxMeshFactory.get_orbital_spear_mesh()
		var spear_mat := StandardMaterial3D.new()
		spear_mat.albedo_color = Color(0.42, 0.34, 0.30, 1.0)
		spear_mat.metallic = 0.95
		spear_mat.roughness = 0.26
		spear_mat.uv1_triplanar = true
		spear_mat.uv1_scale = Vector3(1.5, 1.5, 1.5)
		var sp_alb: Texture2D = load("res://assets/textures/pbr/forged_metal_albedo.png")
		var sp_nrm: Texture2D = load("res://assets/textures/pbr/forged_metal_normal.png")
		var sp_orm: Texture2D = load("res://assets/textures/pbr/forged_metal_orm.png")
		if sp_alb != null:
			spear_mat.albedo_texture = sp_alb
		if sp_nrm != null:
			spear_mat.normal_enabled = true
			spear_mat.normal_texture = sp_nrm
			spear_mat.normal_scale = 1.25
		if sp_orm != null:
			spear_mat.roughness_texture = sp_orm
			spear_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		spear_mat.clearcoat_enabled = true
		spear_mat.clearcoat = 0.55
		spear_mat.rim_enabled = true
		spear_mat.rim = 0.55
		spear_mat.rim_tint = 0.85
		spear_mat.emission_enabled = true
		spear_mat.emission = Color(1.0, 0.36, 0.08, 1.0)
		spear_mat.emission_energy_multiplier = 0.92

		for i in range(6):
			var ang := float(i) * (TAU / 6.0) + 0.26
			var sp := MeshInstance3D.new()
			sp.mesh = spear_mesh
			sp.material_override = spear_mat
			var dist := radius * (0.94 if _is_unification else 0.76)
			sp.position = Vector3(cos(ang) * dist, 18.5, sin(ang) * dist)
			# Tilt slightly inward like a divine sealing cage pointing into the ground
			sp.rotation = Vector3(sin(ang) * 0.14, -ang, -cos(ang) * 0.14)
			sp.scale = Vector3(1.05, 1.08, 1.05)
			sp.visible = false
			sp.set_meta("ang", ang)
			sp.set_meta("dist", dist)
			fx_container.add_child(sp)
			_strong_spears.append(sp)

		var s_mat := _make_volumetric_mat(
			Color(0.98, 0.28, 0.08), Color(1.0, 0.88, 0.44), Color(0.04, 0.015, 0.01),
			2.65, 3.4, 2.8, 0.18, 0.86, 0.28, 0.56
		)
		s_mat.set_shader_parameter("noise_scale", 1.55)
		for i in range(6):
			var ang := float(i) * (TAU / 6.0)
			var pl := MeshInstance3D.new()
			pl.mesh = plume_mesh
			pl.material_override = s_mat
			pl.scale = Vector3(0.66, 5.2, 0.66)
			pl.position = Vector3(cos(ang) * radius * 0.82, 0.0, sin(ang) * radius * 0.82)
			pl.set_meta("ang", ang)
			pl.set_meta("start_r", radius * 0.82)
			fx_container.add_child(pl)
			_strong_plumes.append(pl)

		if bool(_recipe.get("delayed_burst", false)):
			_strong_sun = MeshInstance3D.new()
			_strong_sun.mesh = dome_mesh
			_strong_sun.position = Vector3(0.0, 2.15, 0.0)
			_strong_sun.material_override = _make_volumetric_mat(
				Color(1.0, 0.28, 0.08), Color(1.0, 0.92, 0.62), Color(0.08, 0.02, 0.01),
				2.55, 4.6, 2.4, 0.0, 0.90, 0.18, 0.34
			)
			fx_container.add_child(_strong_sun)

	# [弱核力 W] 5 股深度软混合暗墨幽绿衰败瘴气羽流 + 3 道高速横切衰败风刃
	if _has_w:
		var w_mat := _make_volumetric_mat(
			Color(0.16, 0.88, 0.48), Color(0.76, 0.98, 0.86), Color(0.02, 0.04, 0.03),
			1.58, 2.4, -3.4, 0.22, 0.76, 0.28, 0.80
		)
		for i in range(5):
			var ang := float(i) * (TAU / 5.0) + 0.3
			var dist := radius * (0.24 if i == 0 else 0.56)
			var wp := MeshInstance3D.new()
			wp.mesh = plume_mesh
			wp.material_override = w_mat
			wp.scale = Vector3(0.62, 5.4, 0.62)
			wp.position = Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
			wp.set_meta("phase", float(i) * 1.2)
			fx_container.add_child(wp)
			_weak_plumes.append(wp)

		var blade_mesh := VfxMeshFactory.get_curved_slash_mesh()
		if not _is_unification:
			for i in range(3):
				var wb := MeshInstance3D.new()
				wb.mesh = blade_mesh
				wb.position = Vector3(0.0, 1.05 + float(i) * 0.92, 0.0)
				var bsc := radius * (0.62 + float(i) * 0.12)
				wb.scale = Vector3(bsc, bsc * 0.72, bsc)
				wb.rotation = Vector3(0.12 * float(i - 1), float(i) * (TAU / 3.0), -0.10 * float(i - 1))
				var bmat := ShaderMaterial.new()
				bmat.shader = SLASH_SHADER
				bmat.set_shader_parameter("slash_color", Color(0.16, 0.88, 0.50, 1.0))
				bmat.set_shader_parameter("core_color", Color(0.84, 1.0, 0.92, 1.0))
				bmat.set_shader_parameter("hdr_intensity", 2.15)
				bmat.set_shader_parameter("distortion_strength", 0.024)
				bmat.set_shader_parameter("progress", 0.42)
				bmat.set_shader_parameter("alpha_scale", 0.82)
				if slash_tex != null:
					bmat.set_shader_parameter("slash_brush_tex", slash_tex)
				if cloud_tex != null:
					bmat.set_shader_parameter("cloud_tex", cloud_tex)
				wb.material_override = bmat
				wb.set_meta("speed", 4.6 + float(i) * 1.4)
				fx_container.add_child(wb)
				_weak_blades.append(wb)

	# [大统一奇点] 4 层 1.42x 宏伟暗金/冷银 PBR 金属倒角刻纹星盘环
	if _is_unification:
		var metal_albedos := [
			Color(0.84, 0.68, 0.34),
			Color(0.76, 0.82, 0.90),
			Color(0.86, 0.64, 0.30),
			Color(0.72, 0.80, 0.86),
		]
		var rune_emits := [
			Color(0.62, 0.28, 0.98),
			Color(0.24, 0.86, 1.0),
			Color(1.0, 0.38, 0.16),
			Color(0.24, 0.92, 0.56),
		]
		for i in range(4):
			var ring := MeshInstance3D.new()
			ring.mesh = VfxMeshFactory.get_filigree_ring_mesh(1.95 + float(i) * 0.68, 0.082)
			ring.position = Vector3(0.0, 2.85, 0.0)
			ring.rotation = Vector3(float(i) * 0.78, float(i) * 0.55, float(i) * 0.42)
			var rmat := StandardMaterial3D.new()
			rmat.albedo_color = metal_albedos[i].darkened(0.20)
			rmat.metallic = 0.96
			rmat.roughness = 0.18
			rmat.clearcoat_enabled = true
			rmat.clearcoat = 0.55
			rmat.emission_enabled = true
			rmat.emission = rune_emits[i]
			rmat.emission_energy_multiplier = 0.30
			ring.material_override = rmat
			fx_container.add_child(ring)
			_unification_rings.append(ring)


func _enter_act_ii() -> void:
	_act_state = 1
	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(0.56, 0.24, 0.92))
	var sc: Color = _recipe.get("secondary_color", Color(0.92, 0.74, 0.36))

	# 1. 发射第二幕大招高潮指令 + 电影级顿帧 + 亚低音冲击波
	EventBus.ultimate_cinematic_requested.emit("impact", _recipe, global_position)
	EventBus.combat_hitstop_requested.emit(0.085 if _is_unification else 0.062, 0.16)
	AudioManager.play_sfx("ult_impact_boom", -0.8, 0.90 if _is_unification else 1.0, 0.02)
	AudioManager.play_spell_cast(_recipe)

	# 2. 奇观根节点弹性炸开，点亮场景点光源与湍流开阵气柱
	fx_container.visible = true
	fx_container.scale = Vector3.ONE * 0.08
	var ftw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	ftw.tween_property(fx_container, "scale", Vector3.ONE, 0.24)

	if spell_light != null:
		spell_light.light_energy = 8.4 if _is_unification else 6.4

	if pillar_mesh != null and _pillar_mat != null:
		pillar_mesh.visible = true
		_pillar_active_elapsed = 0.0
		_pillar_mat.set_shader_parameter("alpha_scale", 0.64)

	if _quasar_jet != null:
		_quasar_jet.scale = Vector3(0.14, 0.25, 0.14)
		var jtw := create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		jtw.tween_property(_quasar_jet, "scale", Vector3(1.12, 1.0, 1.12), 0.22)

	# 3. 强核(S)：6 根锻造封锁长枪自天穹依次砸落插地！
	if _has_s and _strong_spears.size() > 0:
		for i in range(_strong_spears.size()):
			var sp := _strong_spears[i]
			if not is_instance_valid(sp):
				continue
			sp.visible = true
			var delay := float(i) * 0.045
			var target_pos := Vector3(sp.position.x, -0.35, sp.position.z)
			var stw := create_tween()
			if delay > 0.0:
				stw.tween_interval(delay)
			stw.tween_property(sp, "position", target_pos, 0.16).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
			stw.tween_callback(func() -> void:
				if not is_instance_valid(self) or not is_instance_valid(sp):
					return
				var hit_world := global_position + Vector3(sp.position.x, 0.12, sp.position.z)
				EventBus.combat_vfx_requested.emit("hit_sparks", hit_world, Color(1.0, 0.48, 0.14), 1.35)
				if i == 0 or i == 3:
					EventBus.combat_vfx_requested.emit("heavy_slam", hit_world, Color(1.0, 0.34, 0.08), 0.82)
					AudioManager.play_sfx("heavy_hit", -5.0, randf_range(0.84, 1.02), 0.03)
			)

	# 4. 电磁(E)：天穹雷暴强闪 + 2.2x 巨型天裂雷枪直劈中心 + 连环落雷！
	if _has_e:
		var bolt_col := Color(0.88, 0.82, 1.0, 1.0) if _is_unification else Color(0.30, 0.86, 1.0, 1.0)
		EventBus.storm_flash_requested.emit(bolt_col, 1.45)
		EventBus.combat_vfx_requested.emit("lightning_strike", global_position, bolt_col, 2.35 if _is_unification else 2.15)
		EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.10, 0), bolt_col, 1.15)
		AudioManager.play_sfx("spell_electric", -2.0, 0.78, 0.02)
		_strike_lightning_bolt()
		_lightning_timer = 0.0

	# 5. 开阵地面焦土冲击波 & 即时主爆发伤害（非 delayed_burst）
	_spawn_scorch_wave(pc, sc, 0.65, radius * 1.36, 0.88)
	if not bool(_recipe.get("delayed_burst", false)):
		_fire_burst()


func _enter_act_iii_collapse() -> void:
	_act_state = 2
	AudioManager.play_sfx("ult_implosion_collapse", -1.2, 0.92 if _is_unification else 1.0, 0.02)
	if vortex_particles != null:
		vortex_particles.emitting = false


func _detonate_act_iii_supernova() -> void:
	_collapse_detonated = true
	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(0.56, 0.24, 0.92))
	var sc: Color = _recipe.get("secondary_color", Color(0.92, 0.74, 0.36))

	EventBus.ultimate_cinematic_requested.emit("collapse", _recipe, global_position)
	EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.20, 0), pc, 1.32 if _is_unification else 1.05)
	_spawn_scorch_wave(pc, sc, 0.55, radius * 1.55, 0.62)

	# 坍缩超新星：将全部悬浮玄武岩板块与碎石向四周猛烈炸飞！
	for slab in _tectonic_slabs:
		if not is_instance_valid(slab):
			continue
		var dir := Vector3(slab.position.x, 0.0, slab.position.z)
		if dir.length_squared() < 0.01:
			dir = Vector3(1.0, 0.0, 0.0)
		dir = dir.normalized()
		slab.set_meta("blast_vel", dir * randf_range(12.5, 19.5) + Vector3(0.0, randf_range(5.0, 10.5), 0.0))

	for rk in _gravity_rocks:
		if not is_instance_valid(rk):
			continue
		var dir := Vector3(rk.position.x, 0.0, rk.position.z)
		if dir.length_squared() < 0.01:
			dir = Vector3(0.0, 0.0, 1.0)
		dir = dir.normalized()
		rk.set_meta("blast_vel", dir * randf_range(14.0, 22.0) + Vector3(0.0, randf_range(4.0, 9.0), 0.0))

	# 22% 坍缩终结补刀伤害
	var finisher_dmg := float(_recipe.get("burst_damage", 60.0)) * 0.22
	var pierce := float(_recipe.get("armor_pierce", 0.25))
	var breaks_armor := bool(_recipe.get("breaks_strong_armor", false))
	for tgt in _get_alive_targets():
		var dist := Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if dist <= radius + 1.35:
			if tgt.has_method("receive_magic_circle_hit"):
				tgt.call("receive_magic_circle_hit", _recipe, finisher_dmg, pierce, breaks_armor, 0.0, false)
			EventBus.combat_vfx_requested.emit("hit_sparks", tgt.global_position + Vector3(0, 1.25, 0), sc, 1.15)


func _process(delta: float) -> void:
	_elapsed += delta
	_tick_timer += delta
	_lightning_timer += delta

	var radius := float(_recipe.get("radius", 5.0))
	var collapse_start := maxf(ACT_I_DURATION + 0.25, _duration - ACT_III_WINDOW)
	var detonate_time := maxf(collapse_start + 0.16, _duration - ACT_III_DETONATE_BEFORE_END)

	# 阶段状态机推进：ACT I (0..0.30s) -> ACT II (爆发) -> ACT III (坍缩收尾)
	if _act_state == 0 and _elapsed >= ACT_I_DURATION:
		_enter_act_ii()
	if _act_state == 1 and _elapsed >= collapse_start:
		_enter_act_iii_collapse()
	if _act_state == 2 and not _collapse_detonated and _elapsed >= detonate_time:
		_detonate_act_iii_supernova()

	# 空间抽吸流带动画（第一幕急速向心收缩，第二幕仅引力/大统一持续旋转，其他法阵柔和散去）
	if _suction_streams != null and is_instance_valid(_suction_streams):
		if _act_state == 0:
			var u := clampf(_elapsed / ACT_I_DURATION, 0.0, 1.0)
			_suction_streams.rotation.y += delta * 7.8
			var sc := lerpf(1.30 if _is_unification else 1.12, 0.42, u * u)
			_suction_streams.scale = Vector3.ONE * sc
			if _suction_mat != null:
				_suction_mat.set_shader_parameter("alpha_scale", lerpf(0.65, 0.92, u))
		elif _act_state == 1:
			_suction_streams.rotation.y += delta * (4.6 if _has_g else 3.2)
			if _has_g:
				var breath := (1.12 if _is_unification else 0.96) + sin(_elapsed * 4.5) * 0.08
				_suction_streams.scale = _suction_streams.scale.lerp(Vector3.ONE * breath, minf(delta * 7.0, 1.0))
				if _suction_mat != null:
					_suction_mat.set_shader_parameter("alpha_scale", 0.62)
			else:
				var fade_out := clampf(1.0 - (_elapsed - ACT_I_DURATION) * 2.8, 0.0, 1.0)
				_suction_streams.visible = fade_out > 0.02
				if _suction_mat != null:
					_suction_mat.set_shader_parameter("alpha_scale", fade_out * 0.72)

	# 第二幕开阵湍流气柱渐消
	if _act_state >= 1 and _pillar_mat != null and pillar_mesh != null and pillar_mesh.visible:
		_pillar_active_elapsed += delta
		var a := maxf(0.0, 0.64 * (1.0 - _pillar_active_elapsed * 1.12))
		_pillar_mat.set_shader_parameter("alpha_scale", a)
		pillar_mesh.visible = a > 0.01

	if _act_state >= 1:
		_animate_manifestations(delta)

	# 电磁连环落雷（第二幕期间高频劈落并触发雷暴天光微闪）
	if _act_state == 1 and _has_e and _lightning_timer >= 0.45:
		_lightning_timer = 0.0
		_strike_lightning_bolt()

	# 强核延迟二段核聚变超新星（1.25s 压爆！）
	if _act_state >= 1 and bool(_recipe.get("delayed_burst", false)) and not _burst_fired and _elapsed >= 1.25:
		EventBus.ultimate_cinematic_requested.emit("impact", _recipe, global_position)
		_fire_burst()
		for sp in _strong_spears:
			if is_instance_valid(sp):
				sp.visible = false

	# 物理牵引与减速（第二幕起全力生效）
	if _act_state >= 1:
		var pull := float(_recipe.get("pull_strength", 0.0))
		var slow_f := float(_recipe.get("slow_factor", 1.0))
		for tgt in _get_alive_targets():
			var to_center := global_position - tgt.global_position
			to_center.y = 0.0
			var dist := to_center.length()
			if dist <= radius + 0.85:
				if pull > 0.1 and dist > 0.65 and tgt.has_method("apply_external_pull"):
					tgt.call("apply_external_pull", to_center.normalized() * pull * delta)
				if tgt.has_method("apply_slow_modifier"):
					tgt.call("apply_slow_modifier", slow_f, 0.25)

		if _tick_timer >= 0.55:
			_tick_timer = 0.0
			_apply_dot_tick()

	# 第三幕坍缩收束 + 终结淡出
	if _act_state == 2:
		if not _collapse_detonated:
			# 前 0.36s：奇点、类星体喷流、星盘环剧烈向心坍缩压束！
			var pinch_u := clampf((_elapsed - collapse_start) / maxf(detonate_time - collapse_start, 0.05), 0.0, 1.0)
			var pinch_sc := lerpf(1.0, 0.14, pinch_u * pinch_u)
			if _gravity_core != null and is_instance_valid(_gravity_core):
				_gravity_core.scale = Vector3.ONE * pinch_sc
			if _suction_streams != null and is_instance_valid(_suction_streams):
				_suction_streams.visible = true
				_suction_streams.scale = Vector3.ONE * lerpf(1.05, 0.18, pinch_u)
				_suction_streams.rotation.y += delta * 11.5
			for ring in _unification_rings:
				if is_instance_valid(ring):
					ring.scale = Vector3.ONE * pinch_sc
			if spell_light != null:
				spell_light.light_energy = lerpf(6.5, 11.5, pinch_u)
		else:
			# 后 0.36s：引爆后快速消隐退场（仅保留向四周炸飞的玄武岩板块飞出视野！）
			var fade := clampf((_duration - _elapsed) / maxf(_duration - detonate_time, 0.05), 0.0, 1.0)
			if _material != null:
				_material.set_shader_parameter("alpha_scale", fade * 0.94)
			if spell_light != null:
				spell_light.light_energy = lerpf(0.0, 6.2, fade)
			if _gravity_core != null and is_instance_valid(_gravity_core):
				_gravity_core.visible = false
			if _suction_streams != null and is_instance_valid(_suction_streams):
				_suction_streams.visible = false
			for ring in _unification_rings:
				if is_instance_valid(ring):
					ring.visible = false
			for pl in _strong_plumes:
				if is_instance_valid(pl):
					pl.scale = Vector3.ONE * maxf(0.05, fade)
			for wp in _weak_plumes:
				if is_instance_valid(wp):
					wp.scale = Vector3.ONE * maxf(0.05, fade)
			for wb in _weak_blades:
				if is_instance_valid(wb):
					wb.visible = false
			for slab in _tectonic_slabs:
				if is_instance_valid(slab):
					slab.scale = slab.scale.lerp(Vector3.ONE * 0.05, minf(delta * 4.5, 1.0))

	if _elapsed >= _duration:
		queue_free()


func _animate_manifestations(delta: float) -> void:
	var act2_t := maxf(0.0, _elapsed - ACT_I_DURATION)

	if _gravity_core != null and is_instance_valid(_gravity_core) and _gravity_core.visible:
		_gravity_core.position.y = 2.75 + sin(_elapsed * 2.6) * 0.20
	if _gravity_funnel != null and is_instance_valid(_gravity_funnel):
		_gravity_funnel.rotation.y += delta * 3.1
	if _quasar_jet != null and is_instance_valid(_quasar_jet):
		_quasar_jet.rotation.y -= delta * 2.8
		if _act_state == 1 and act2_t > 0.24:
			var pulse := 0.94 + sin(_elapsed * 12.0) * 0.08
			_quasar_jet.scale = Vector3(pulse, 1.0, pulse)

	# 10 块巨型裂地玄武岩板块：破土升空 -> 高速轨道飞旋 -> 第三幕引爆四散炸飞！
	for slab in _tectonic_slabs:
		if not is_instance_valid(slab):
			continue
		var blast_vel: Vector3 = slab.get_meta("blast_vel")
		if blast_vel.length_squared() > 0.01:
			blast_vel.y -= 16.0 * delta
			slab.set_meta("blast_vel", blast_vel)
			slab.position += blast_vel * delta
			var spv: Vector3 = slab.get_meta("spin")
			slab.rotation += spv * delta * 3.2
			continue

		var delay := float(slab.get_meta("erupt_delay"))
		var local_t := maxf(0.0, act2_t - delay)
		var erupt_u := clampf(local_t / 0.42, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - erupt_u, 3.0)
		var target_y := float(slab.get_meta("target_y"))
		var cur_y := lerpf(-1.35, target_y, eased) + sin(_elapsed * 2.8 + float(slab.get_meta("angle"))) * 0.24 * erupt_u
		var ang := float(slab.get_meta("angle")) + delta * (1.85 + 0.55 * erupt_u)
		slab.set_meta("angle", ang)
		var base_r := float(slab.get_meta("orbit_r"))
		var cur_r := base_r * (0.72 if _act_state == 2 else maxf(0.68, 1.0 - act2_t * 0.04))
		slab.position = Vector3(cos(ang) * cur_r, cur_y, sin(ang) * cur_r)
		var sp: Vector3 = slab.get_meta("spin")
		slab.rotation += sp * delta

	for rk in _gravity_rocks:
		if not is_instance_valid(rk):
			continue
		var bvel: Vector3 = rk.get_meta("blast_vel")
		if bvel.length_squared() > 0.01:
			bvel.y -= 18.0 * delta
			rk.set_meta("blast_vel", bvel)
			rk.position += bvel * delta
			rk.rotation += Vector3(delta * 4.5, delta * 5.2, delta * 3.8)
			continue
		var ang := float(rk.get_meta("angle")) + delta * 2.8
		rk.set_meta("angle", ang)
		var orb_r := maxf(1.15, float(rk.get_meta("orbit_r")) * (1.0 - act2_t * 0.07))
		var orb_y := float(rk.get_meta("orbit_y")) + sin(_elapsed * 3.2 + ang) * 0.28
		rk.position = Vector3(cos(ang) * orb_r, orb_y, sin(ang) * orb_r)
		rk.rotation += Vector3(delta * 2.1, delta * 2.9, delta * 1.5)

	if _strong_plumes.size() > 0:
		var compress_t := clampf(act2_t / 0.95, 0.0, 1.0)
		for pl in _strong_plumes:
			if not is_instance_valid(pl):
				continue
			var ang := float(pl.get_meta("ang")) + act2_t * 1.75
			var start_r := float(pl.get_meta("start_r"))
			var cur_r := lerpf(start_r, 0.65, compress_t * compress_t) if bool(_recipe.get("delayed_burst", false)) else start_r * 0.72
			pl.position = Vector3(cos(ang) * cur_r, 0.0, sin(ang) * cur_r)
			pl.visible = not (_burst_fired and bool(_recipe.get("delayed_burst", false)))
	if _strong_sun != null and is_instance_valid(_strong_sun):
		var ct := clampf(act2_t / 0.95, 0.0, 1.0)
		var s_val := lerpf(0.65, 2.55, ct * ct) + sin(_elapsed * 24.0) * 0.12
		_strong_sun.scale = Vector3.ONE * s_val
		_strong_sun.visible = not _burst_fired

	for wp in _weak_plumes:
		if not is_instance_valid(wp):
			continue
		var ph := float(wp.get_meta("phase"))
		var sc_y := 4.8 + 1.25 * sin(_elapsed * 3.8 + ph)
		var sc_xz := 0.58 + 0.12 * cos(_elapsed * 3.0 + ph)
		wp.scale = Vector3(sc_xz, sc_y, sc_xz)

	for wb in _weak_blades:
		if not is_instance_valid(wb) or not wb.visible:
			continue
		wb.rotation.y += delta * float(wb.get_meta("speed"))

	for i in range(_unification_rings.size()):
		var ring := _unification_rings[i]
		if not is_instance_valid(ring) or not ring.visible:
			continue
		ring.rotation.x += delta * (1.35 + float(i) * 0.48)
		ring.rotation.y += delta * (1.95 - float(i) * 0.34)
		ring.rotation.z += delta * (0.92 + float(i) * 0.38)


func _get_alive_targets() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for t in _targets:
		if t == null or not is_instance_valid(t):
			continue
		if t.has_method("is_alive"):
			if bool(t.call("is_alive")):
				alive.append(t)
		elif float(t.get("hp")) > 0.0:
			alive.append(t)
	return alive


func _strike_lightning_bolt() -> void:
	var radius := float(_recipe.get("radius", 5.0))
	var target_world := global_position + Vector3(randf_range(-radius * 0.48, radius * 0.48), 0.0, randf_range(-radius * 0.48, radius * 0.48))
	var in_range: Array[Node3D] = []
	for tgt in _get_alive_targets():
		var rel := tgt.global_position - global_position
		if Vector2(rel.x, rel.z).length() <= radius + 1.2:
			in_range.append(tgt)
	if in_range.size() > 0:
		var chosen := in_range[_lightning_idx % in_range.size()]
		_lightning_idx += 1
		target_world = Vector3(chosen.global_position.x, global_position.y, chosen.global_position.z)

	var bolt_col := Color(0.86, 0.80, 1.0, 1.0) if _is_unification else Color(0.28, 0.86, 1.0, 1.0)
	EventBus.storm_flash_requested.emit(bolt_col, 0.58 if _is_unification else 0.48)
	EventBus.combat_vfx_requested.emit("lightning_strike", target_world, bolt_col, 1.38 if _is_unification else 1.22)
	AudioManager.play_sfx("spell_electric", -5.2, randf_range(0.88, 1.16), 0.04)


func _spawn_fusion_nova(color: Color, secondary: Color, radius: float) -> void:
	var dome_mesh := VfxMeshFactory.get_subdivided_dome_mesh()
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")

	# 1. 顶点剧烈翻涌的暗烟熔岩聚变火球
	var inner_mi := MeshInstance3D.new()
	inner_mi.mesh = dome_mesh
	var inner_mat := _make_volumetric_mat(color, secondary, Color(0.06, 0.02, 0.015), 2.45, 4.8, 2.4, 0.0, 0.88, 0.28, 0.50)
	inner_mi.material_override = inner_mat
	fx_container.add_child(inner_mi)
	inner_mi.position = Vector3(0, 1.85, 0)

	# 2. 外层屏幕空间空气折射冲击波壳
	var outer_mi := MeshInstance3D.new()
	outer_mi.mesh = dome_mesh
	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = DISTORTION_SHADER
	outer_mat.set_shader_parameter("fx_mode", 0)
	outer_mat.set_shader_parameter("primary_color", Color(color.r, color.g, color.b, 1.0))
	outer_mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	outer_mat.set_shader_parameter("distortion_strength", 0.095)
	outer_mat.set_shader_parameter("rim_intensity", 1.85)
	outer_mat.set_shader_parameter("alpha_scale", 0.94)
	if cloud_tex != null:
		outer_mat.set_shader_parameter("cloud_tex", cloud_tex)
	outer_mi.material_override = outer_mat
	fx_container.add_child(outer_mi)
	outer_mi.position = Vector3(0, 1.85, 0)

	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(inner_mi, "scale", Vector3.ONE * (radius * 1.24), 0.44)
	tw.tween_property(outer_mi, "scale", Vector3.ONE * (radius * 1.90), 0.54)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(inner_mi):
			inner_mat.set_shader_parameter("alpha_scale", a)
	, 0.88, 0.0, 0.44)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(outer_mi):
			outer_mat.set_shader_parameter("alpha_scale", a)
	, 0.94, 0.0, 0.54)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(inner_mi):
			inner_mi.queue_free()
		if is_instance_valid(outer_mi):
			outer_mi.queue_free()
	)

	_spawn_scorch_wave(color, secondary, 0.70, radius * 1.78, 1.18)
	EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.15, 0), color, 1.48 if _is_unification else 1.24)
	AudioManager.play_sfx("spell_strong_burst", -0.8, 0.90 if _is_unification else 0.96, 0.03)
	EventBus.camera_shake_requested.emit(0.76 if _is_unification else 0.62)


func _spawn_scorch_wave(primary: Color, secondary: Color, start_scale: float, end_scale: float, duration: float) -> void:
	var vor_tex := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
	var disc := MeshInstance3D.new()
	disc.mesh = _m_plane
	var smat := ShaderMaterial.new()
	smat.shader = DISTORTION_SHADER
	smat.set_shader_parameter("fx_mode", 2)
	smat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	smat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	smat.set_shader_parameter("rim_intensity", 1.82)
	smat.set_shader_parameter("progress", 0.0)
	smat.set_shader_parameter("alpha_scale", 0.92)
	if vor_tex != null:
		smat.set_shader_parameter("voronoi_tex", vor_tex)
	if cloud_tex != null:
		smat.set_shader_parameter("cloud_tex", cloud_tex)
	disc.material_override = smat
	add_child(disc)
	disc.position = Vector3(0, 0.08, 0)
	disc.scale = Vector3(start_scale * 2.0, 1.0, start_scale * 2.0)

	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(disc, "scale", Vector3(end_scale * 2.0, 1.0, end_scale * 2.0), duration * 0.45)
	tw.tween_method(func(p: float) -> void:
		if is_instance_valid(disc):
			smat.set_shader_parameter("progress", p)
			smat.set_shader_parameter("alpha_scale", (1.0 - smoothstep(0.62, 1.0, p)) * 0.92)
	, 0.0, 1.0, duration)
	tw.chain().tween_callback(disc.queue_free)


func _make_volumetric_mat(
	primary: Color,
	secondary: Color,
	smoke_col: Color,
	intensity: float,
	scroll_speed: float,
	twist_amount: float,
	edge_fade_v: float,
	alpha_scale: float,
	displacement_amp: float,
	smoke_ratio: float
) -> ShaderMaterial:
	var cloud_tex := VfxMeshFactory.get_vfx_texture("vfx_fbm_cloud")
	var vor_tex := VfxMeshFactory.get_vfx_texture("vfx_voronoi_energy")
	var mat := ShaderMaterial.new()
	mat.shader = PILLAR_SHADER
	mat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	mat.set_shader_parameter("smoke_color", Color(smoke_col.r, smoke_col.g, smoke_col.b, 1.0))
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("scroll_speed", scroll_speed)
	mat.set_shader_parameter("twist_amount", twist_amount)
	mat.set_shader_parameter("edge_fade_v", edge_fade_v)
	mat.set_shader_parameter("alpha_scale", alpha_scale)
	mat.set_shader_parameter("displacement_amp", displacement_amp)
	mat.set_shader_parameter("smoke_ratio", smoke_ratio)
	mat.set_shader_parameter("soft_depth", 0.65)
	if cloud_tex != null:
		mat.set_shader_parameter("cloud_tex", cloud_tex)
	if vor_tex != null:
		mat.set_shader_parameter("voronoi_tex", vor_tex)
	return mat


func _fire_burst() -> void:
	_burst_fired = true
	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(1.0, 0.4, 0.2))
	var sc: Color = _recipe.get("secondary_color", Color(0.95, 0.92, 1.0))

	if _pillar_mat != null and pillar_mesh != null:
		_pillar_active_elapsed = 0.0
		_pillar_mat.set_shader_parameter("alpha_scale", 0.64)
		pillar_mesh.visible = true

	if bool(_recipe.get("delayed_burst", false)) or _is_unification:
		_spawn_fusion_nova(pc, sc, radius)
	else:
		_spawn_scorch_wave(pc, sc, 0.55, radius * 1.42, 0.78)

	var dmg := float(_recipe.get("burst_damage", 60.0))
	var pierce := float(_recipe.get("armor_pierce", 0.25))
	var breaks_armor := bool(_recipe.get("breaks_strong_armor", false))
	var convert_bonus := float(_recipe.get("convert_armor_bonus", 0.0))
	var hit_any := false
	for tgt in _get_alive_targets():
		var dist := Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if dist <= radius + 1.25:
			if tgt.has_method("receive_magic_circle_hit"):
				tgt.call("receive_magic_circle_hit", _recipe, dmg, pierce, breaks_armor, convert_bonus, true)
			EventBus.combat_vfx_requested.emit("hit_sparks", tgt.global_position + Vector3(0, 1.30, 0), pc, 1.35)
			hit_any = true
	if hit_any:
		EventBus.combat_hitstop_requested.emit(0.072 if _is_unification else 0.055, 0.24)


func _apply_dot_tick() -> void:
	var radius := float(_recipe.get("radius", 5.0))
	var dot := float(_recipe.get("dot_damage", 12.0)) * 0.55
	var pierce := float(_recipe.get("armor_pierce", 0.25))
	var breaks_armor := bool(_recipe.get("breaks_strong_armor", false))
	var sc: Color = _recipe.get("secondary_color", Color(0.3, 0.95, 0.6))
	for tgt in _get_alive_targets():
		var dist := Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if dist <= radius + 0.95:
			if tgt.has_method("receive_magic_circle_hit"):
				tgt.call("receive_magic_circle_hit", _recipe, dot, pierce, breaks_armor, 0.0, false)
			EventBus.combat_vfx_requested.emit("force_inject", tgt.global_position + Vector3(0, 1.2, 0), sc, 0.85)
