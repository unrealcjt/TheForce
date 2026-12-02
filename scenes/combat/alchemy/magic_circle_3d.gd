extends Node3D
## 精修次世代 3D 炼金魔法阵与四大基本力终极奇观（MagicCircle3D v3.0）：
## - 克制高质感亮度与暗部负空间对比（杜绝过曝白片光污染，每一条星盘刻度与螺旋流丝都清晰锐利）；
## - 静态缓存全部网格与粒子曲线贴图资源，大幅削减施法瞬间的 GPU 管线与内存分配，保障丝滑帧率！

const CIRCLE_SHADER: Shader = preload("res://shaders/magic_circle.gdshader")
const PILLAR_SHADER: Shader = preload("res://shaders/energy_vortex_pillar.gdshader")
const PARTICLE_GLOW_SHADER: Shader = preload("res://shaders/vfx_particle_glow.gdshader")
const TELEGRAPH_SHADER: Shader = preload("res://shaders/enemy_telegraph.gdshader")

# 静态共享不可变 GPU 资源（全场只生成一次，避免施法卡顿）
static var _cache_ready: bool = false
static var _m_plane: PlaneMesh = null
static var _m_sphere: SphereMesh = null
static var _m_octa: SphereMesh = null
static var _m_cyl_s: CylinderMesh = null
static var _m_cyl_w: CylinderMesh = null
static var _m_torus_pool: Array[TorusMesh] = []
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

var _has_g := false
var _has_e := false
var _has_s := false
var _has_w := false
var _is_unification := false

var _elevated_sigil: MeshInstance3D = null
var _gravity_core: Node3D = null
var _gravity_disk: MeshInstance3D = null
var _gravity_crystals: Array[Node3D] = []
var _strong_pillars: Array[MeshInstance3D] = []
var _strong_sun: MeshInstance3D = null
var _weak_pillars: Array[MeshInstance3D] = []
var _unification_rings: Array[MeshInstance3D] = []


static func _ensure_shared_cache() -> void:
	if _cache_ready:
		return
	_cache_ready = true

	_m_plane = PlaneMesh.new()
	_m_plane.size = Vector2(1.0, 1.0)

	_m_sphere = SphereMesh.new()
	_m_sphere.radius = 0.56
	_m_sphere.height = 1.12
	_m_sphere.radial_segments = 20
	_m_sphere.rings = 12

	_m_octa = SphereMesh.new()
	_m_octa.radial_segments = 4
	_m_octa.rings = 1
	_m_octa.radius = 0.16
	_m_octa.height = 0.42

	_m_cyl_s = CylinderMesh.new()
	_m_cyl_s.top_radius = 0.08
	_m_cyl_s.bottom_radius = 0.22
	_m_cyl_s.height = 4.4
	_m_cyl_s.radial_segments = 12

	_m_cyl_w = CylinderMesh.new()
	_m_cyl_w.top_radius = 0.20
	_m_cyl_w.bottom_radius = 0.40
	_m_cyl_w.height = 5.0
	_m_cyl_w.radial_segments = 12

	_m_torus_pool.clear()
	for i in range(4):
		var tor := TorusMesh.new()
		tor.inner_radius = 1.45 + float(i) * 0.50
		tor.outer_radius = 1.60 + float(i) * 0.50
		tor.rings = 36
		tor.ring_segments = 10
		_m_torus_pool.append(tor)

	_m_vortex_quad = QuadMesh.new()
	_m_vortex_quad.size = Vector2(0.24, 0.24)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.88),
		Color(0.90, 0.90, 0.90, 0.55),
		Color(0.75, 0.75, 0.75, 0.0),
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
	_duration = float(_recipe.get("duration", 4.5))
	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(0.56, 0.24, 0.92))
	var sc: Color = _recipe.get("secondary_color", Color(0.24, 0.92, 0.48))

	var elems: Array = _recipe.get("elements", [])
	_is_unification = String(_recipe.get("id", "")) == "grand_unification"
	_has_g = _is_unification or elems.has("G")
	_has_e = _is_unification or elems.has("E")
	_has_s = _is_unification or elems.has("S")
	_has_w = _is_unification or elems.has("W")

	# 1. 地面精密星盘主法阵（清晰细腻的金丝浮雕质感，拒绝过曝泛白）
	if ground_mesh != null:
		ground_mesh.scale = Vector3(0.4, 1.0, 0.4)
		_material = ground_mesh.material_override as ShaderMaterial
		if _material != null:
			_material = _material.duplicate() as ShaderMaterial
			ground_mesh.material_override = _material
			_material.set_shader_parameter("primary_color", pc)
			_material.set_shader_parameter("secondary_color", sc)
			_material.set_shader_parameter("intensity", 1.72 if _is_unification else 1.42)
			_material.set_shader_parameter("spin_speed", 1.45 if bool(_recipe.get("delayed_burst", false)) else 0.95)
			_material.set_shader_parameter("alpha_scale", 0.90)
		var gtw := create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		gtw.tween_property(ground_mesh, "scale", Vector3(radius * 2.0, 1.0, radius * 2.0), 0.24)

	# 1b. 单层精致悬浮立体投影环（保留干净空间层次，不叠加白雾）
	_elevated_sigil = MeshInstance3D.new()
	_elevated_sigil.mesh = _m_plane
	var hmat := ShaderMaterial.new()
	hmat.shader = CIRCLE_SHADER
	hmat.set_shader_parameter("primary_color", sc)
	hmat.set_shader_parameter("secondary_color", pc)
	hmat.set_shader_parameter("intensity", 1.25 if _is_unification else 1.05)
	hmat.set_shader_parameter("spin_speed", -1.40)
	hmat.set_shader_parameter("alpha_scale", 0.42)
	_elevated_sigil.material_override = hmat
	_elevated_sigil.position = Vector3(0.0, 0.58, 0.0)
	_elevated_sigil.scale = Vector3(0.3, 1.0, 0.3)
	fx_container.add_child(_elevated_sigil)
	var htw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	htw.tween_property(_elevated_sigil, "scale", Vector3(radius * 1.28, 1.0, radius * 1.28), 0.30)

	# 2. 通透克制的螺旋能量光柱（高对比流丝，不糊眼）
	if pillar_mesh != null:
		pillar_mesh.scale = Vector3(radius * 0.46, 11.0, radius * 0.46)
		pillar_mesh.position.y = 5.5
		_pillar_mat = _make_plasma_mat(pc, sc, 1.75 if _is_unification else 1.45, 3.2, 3.0, 2.2, 0.25, 0.50)
		pillar_mesh.material_override = _pillar_mat

	# 3. 柔和氛围点光源（恰到好处地勾勒角色与石砖边缘光）
	if spell_light != null:
		spell_light.light_color = pc.lerp(sc, 0.35)
		spell_light.light_energy = 6.2 if _is_unification else 4.6
		spell_light.omni_range = radius * 2.4

	# 4. 纤细升腾星尘粒子（复用共享曲线贴图与网格，零纹理上传）
	if vortex_particles != null:
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_radius = radius * 0.86
		pm.emission_ring_inner_radius = radius * 0.25
		pm.emission_ring_height = 0.22
		pm.emission_ring_axis = Vector3(0, 1, 0)
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 15.0
		pm.initial_velocity_min = 2.4
		pm.initial_velocity_max = 5.2
		pm.orbit_velocity_min = 0.42
		pm.orbit_velocity_max = 0.85
		pm.gravity = Vector3(0, 0.55, 0)
		pm.scale_min = 0.55
		pm.scale_max = 1.25
		pm.color_ramp = _vortex_fade_grad
		pm.scale_curve = _vortex_scale_curve
		vortex_particles.process_material = pm

		var vmat := ShaderMaterial.new()
		vmat.shader = PARTICLE_GLOW_SHADER
		vmat.set_shader_parameter("shape_mode", 0)
		vmat.set_shader_parameter("tint_color", pc.lerp(sc, 0.45))
		vmat.set_shader_parameter("core_color", Color(1.0, 0.97, 0.92, 1.0))
		vmat.set_shader_parameter("hdr_boost", 1.75)
		vmat.set_shader_parameter("billboard_camera", true)

		var qm := _m_vortex_quad.duplicate() as QuadMesh
		qm.material = vmat
		vortex_particles.draw_pass_1 = qm
		vortex_particles.amount = 76 if _is_unification else 52
		vortex_particles.emitting = true

	# 5. 构建对应基本力的精修 3D 物理奇观
	_build_force_manifestations(radius, pc, sc)
	_spawn_shockwave_disc(pc, sc, 0.5, radius * 1.25, 0.44)
	EventBus.camera_shake_requested.emit(0.45 if _is_unification else 0.28)
	AudioManager.play_spell_cast(_recipe)

	# 6. 即时主角增益
	if _player != null and is_instance_valid(_player):
		var buff_dur := float(_recipe.get("weapon_buff_duration", 0.0))
		if buff_dur > 0.0 and _player.has_method("apply_weapon_buff"):
			_player.call("apply_weapon_buff", buff_dur, float(_recipe.get("weapon_damage_mult", 1.45)))
		var spd_boost := float(_recipe.get("player_speed_boost", 1.0))
		if spd_boost > 1.01 and _player.has_method("apply_speed_boost"):
			_player.call("apply_speed_boost", _duration, spd_boost)

	if not bool(_recipe.get("delayed_burst", false)):
		_fire_burst()


func _build_force_manifestations(radius: float, _pc: Color, _sc: Color) -> void:
	# [引力 G] 深邃漆黑事件视界 + 克制紫金菲涅尔光环 + 精细吸积星盘 + 10 枚八面体黑曜浮晶
	if _has_g:
		_gravity_core = Node3D.new()
		_gravity_core.position = Vector3(0.0, 2.65, 0.0)
		fx_container.add_child(_gravity_core)

		var bh := MeshInstance3D.new()
		bh.mesh = _m_sphere
		bh.scale = Vector3.ONE * (1.22 if _is_unification else 1.0)
		var bh_mat := StandardMaterial3D.new()
		bh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bh_mat.albedo_color = Color(0.01, 0.005, 0.025, 1.0)
		bh.material_override = bh_mat
		_gravity_core.add_child(bh)

		var halo := MeshInstance3D.new()
		halo.mesh = _m_sphere
		halo.scale = Vector3.ONE * (1.62 if _is_unification else 1.38)
		halo.material_override = _make_plasma_mat(Color(0.58, 0.22, 0.96), Color(0.92, 0.72, 1.0), 1.65, 2.8, 2.6, 2.6, 0.0, 0.56)
		_gravity_core.add_child(halo)

		_gravity_disk = MeshInstance3D.new()
		_gravity_disk.mesh = _m_plane
		var d_sz := 4.0 if _is_unification else 3.2
		_gravity_disk.scale = Vector3(d_sz, 1.0, d_sz)
		_gravity_disk.rotation = Vector3(0.42, 0.0, 0.26)
		var dmat := ShaderMaterial.new()
		dmat.shader = CIRCLE_SHADER
		dmat.set_shader_parameter("primary_color", Color(0.64, 0.24, 0.98, 1.0))
		dmat.set_shader_parameter("secondary_color", Color(0.96, 0.74, 0.42, 1.0))
		dmat.set_shader_parameter("intensity", 1.65)
		dmat.set_shader_parameter("spin_speed", 3.0)
		dmat.set_shader_parameter("alpha_scale", 0.82)
		_gravity_disk.material_override = dmat
		_gravity_core.add_child(_gravity_disk)

		var crystal_mat := StandardMaterial3D.new()
		crystal_mat.albedo_color = Color(0.14, 0.11, 0.22, 1.0)
		crystal_mat.emission_enabled = true
		crystal_mat.emission = Color(0.58, 0.26, 0.96, 1.0)
		crystal_mat.emission_energy_multiplier = 1.35
		for i in range(10):
			var st := MeshInstance3D.new()
			st.mesh = _m_octa
			st.material_override = crystal_mat
			var sc_f := randf_range(0.75, 1.35)
			st.scale = Vector3.ONE * sc_f
			st.set_meta("angle", float(i) * (TAU / 10.0))
			st.set_meta("orbit_r", randf_range(radius * 0.36, radius * 0.78))
			st.set_meta("orbit_y", randf_range(0.75, 3.4))
			fx_container.add_child(st)
			_gravity_crystals.append(st)

	# [强核力 S] 6 道炽红熔岩螺旋约束柱 + 中心聚变核
	if _has_s:
		var s_mat := _make_plasma_mat(Color(0.98, 0.24, 0.10), Color(1.0, 0.78, 0.30), 1.75, 3.8, 3.2, 2.0, 0.20, 0.56)
		for i in range(6):
			var ang := float(i) * (TAU / 6.0)
			var pil := MeshInstance3D.new()
			pil.mesh = _m_cyl_s
			pil.material_override = s_mat
			pil.position = Vector3(cos(ang) * radius * 0.82, 2.2, sin(ang) * radius * 0.82)
			pil.set_meta("ang", ang)
			pil.set_meta("start_r", radius * 0.82)
			fx_container.add_child(pil)
			_strong_pillars.append(pil)

		if bool(_recipe.get("delayed_burst", false)):
			_strong_sun = MeshInstance3D.new()
			_strong_sun.mesh = _m_sphere
			_strong_sun.position = Vector3(0.0, 1.95, 0.0)
			_strong_sun.material_override = _make_plasma_mat(Color(1.0, 0.32, 0.10), Color(1.0, 0.90, 0.55), 2.15, 4.4, 2.2, 1.8, 0.0, 0.72)
			fx_container.add_child(_strong_sun)

	# [弱核力 W] 5 道幽绿量子衰变螺旋能量柱
	if _has_w:
		var w_mat := _make_plasma_mat(Color(0.16, 0.92, 0.48), Color(0.70, 0.98, 0.84), 1.52, 2.6, -3.6, 2.1, 0.24, 0.48)
		for i in range(5):
			var ang := float(i) * (TAU / 5.0) + 0.3
			var dist := radius * (0.26 if i == 0 else 0.56)
			var wp := MeshInstance3D.new()
			wp.mesh = _m_cyl_w
			wp.material_override = w_mat
			wp.position = Vector3(cos(ang) * dist, 2.5, sin(ang) * dist)
			wp.set_meta("phase", float(i) * 1.2)
			fx_container.add_child(wp)
			_weak_pillars.append(wp)

	# [电磁力 E] 立即劈下第一道多分支落雷
	if _has_e:
		_strike_lightning_bolt()

	# [大统一奇点] 四色基本力同心行星星环陀螺仪（高对比体积流光环，绝不过曝）
	if _is_unification:
		var ring_cols := [
			[Color(0.62, 0.26, 0.98), Color(0.92, 0.84, 1.0)],
			[Color(0.18, 0.84, 0.98), Color(0.88, 0.96, 1.0)],
			[Color(0.98, 0.32, 0.14), Color(1.0, 0.84, 0.42)],
			[Color(0.20, 0.92, 0.50), Color(0.82, 0.98, 0.88)],
		]
		for i in range(4):
			var ring := MeshInstance3D.new()
			ring.mesh = _m_torus_pool[i]
			ring.position = Vector3(0.0, 2.8, 0.0)
			ring.rotation = Vector3(float(i) * 0.78, float(i) * 0.55, float(i) * 0.42)
			ring.material_override = _make_plasma_mat(ring_cols[i][0], ring_cols[i][1], 1.85, 3.2, 3.6, 1.8, 0.0, 0.68)
			fx_container.add_child(ring)
			_unification_rings.append(ring)


func _process(delta: float) -> void:
	_elapsed += delta
	_tick_timer += delta
	_lightning_timer += delta

	var radius := float(_recipe.get("radius", 5.0))

	if _pillar_mat != null:
		var a := maxf(0.0, 0.50 * (1.0 - _elapsed * 1.35))
		_pillar_mat.set_shader_parameter("alpha_scale", a)
		pillar_mesh.visible = a > 0.01

	_animate_manifestations(delta)

	if _has_e and _elapsed < _duration - 0.5 and _lightning_timer >= 0.65:
		_lightning_timer = 0.0
		_strike_lightning_bolt()

	if bool(_recipe.get("delayed_burst", false)) and not _burst_fired and _elapsed >= 1.15:
		_fire_burst()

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

	if _elapsed > _duration - 0.75:
		var fade := clampf((_duration - _elapsed) / 0.75, 0.0, 1.0)
		if _material != null:
			_material.set_shader_parameter("alpha_scale", fade * 0.90)
		if spell_light != null:
			spell_light.light_energy = lerpf(0.0, 5.2, fade)
		if vortex_particles != null:
			vortex_particles.emitting = false
		fx_container.scale = Vector3.ONE * maxf(0.05, fade)

	if _elapsed >= _duration:
		queue_free()


func _animate_manifestations(delta: float) -> void:
	if _elevated_sigil != null and is_instance_valid(_elevated_sigil):
		_elevated_sigil.position.y = 0.58 + sin(_elapsed * 2.8) * 0.10

	if _gravity_core != null:
		_gravity_core.position.y = 2.65 + sin(_elapsed * 2.8) * 0.20
	if _gravity_disk != null:
		_gravity_disk.rotation.y += delta * 2.0
	for st in _gravity_crystals:
		var ang := float(st.get_meta("angle")) + delta * 2.6
		st.set_meta("angle", ang)
		var orb_r := maxf(0.95, float(st.get_meta("orbit_r")) * (1.0 - _elapsed * 0.08))
		var orb_y := float(st.get_meta("orbit_y")) + sin(_elapsed * 3.4 + ang) * 0.30
		st.position = Vector3(cos(ang) * orb_r, orb_y, sin(ang) * orb_r)
		st.rotation += Vector3(delta * 2.4, delta * 3.1, delta * 1.6)

	if _strong_pillars.size() > 0:
		var compress_t := clampf(_elapsed / 1.15, 0.0, 1.0)
		for pil in _strong_pillars:
			if not is_instance_valid(pil):
				continue
			var ang := float(pil.get_meta("ang")) + _elapsed * 1.7
			var start_r := float(pil.get_meta("start_r"))
			var cur_r := lerpf(start_r, 0.62, compress_t * compress_t) if bool(_recipe.get("delayed_burst", false)) else start_r * 0.72
			pil.position = Vector3(cos(ang) * cur_r, 2.2, sin(ang) * cur_r)
			pil.visible = not (_burst_fired and bool(_recipe.get("delayed_burst", false)))
	if _strong_sun != null and is_instance_valid(_strong_sun):
		var ct := clampf(_elapsed / 1.15, 0.0, 1.0)
		var s_val := lerpf(0.45, 1.95, ct * ct) + sin(_elapsed * 22.0) * 0.10
		_strong_sun.scale = Vector3.ONE * s_val
		_strong_sun.visible = not _burst_fired

	for wp in _weak_pillars:
		if not is_instance_valid(wp):
			continue
		var ph := float(wp.get_meta("phase"))
		var sc_y := 0.80 + 0.36 * sin(_elapsed * 4.4 + ph)
		var sc_xz := 0.88 + 0.16 * cos(_elapsed * 3.5 + ph)
		wp.scale = Vector3(sc_xz, sc_y, sc_xz)

	for i in range(_unification_rings.size()):
		var ring := _unification_rings[i]
		if not is_instance_valid(ring):
			continue
		ring.rotation.x += delta * (1.5 + float(i) * 0.55)
		ring.rotation.y += delta * (2.2 - float(i) * 0.38)
		ring.rotation.z += delta * (1.0 + float(i) * 0.45)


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
	var target_world := global_position + Vector3(randf_range(-radius * 0.45, radius * 0.45), 0.0, randf_range(-radius * 0.45, radius * 0.45))
	var in_range: Array[Node3D] = []
	for tgt in _get_alive_targets():
		var rel := tgt.global_position - global_position
		if Vector2(rel.x, rel.z).length() <= radius + 1.2:
			in_range.append(tgt)
	if in_range.size() > 0:
		var chosen := in_range[_lightning_idx % in_range.size()]
		_lightning_idx += 1
		target_world = Vector3(chosen.global_position.x, global_position.y, chosen.global_position.z)

	var bolt_col := Color(0.86, 0.78, 1.0, 1.0) if _is_unification else Color(0.22, 0.84, 1.0, 1.0)
	EventBus.combat_vfx_requested.emit("lightning_strike", target_world, bolt_col, 1.15 if _is_unification else 1.0)
	AudioManager.play_sfx("spell_electric", -6.0, randf_range(0.92, 1.18), 0.04)


func _spawn_fusion_nova(color: Color, secondary: Color, radius: float) -> void:
	var inner_mi := MeshInstance3D.new()
	inner_mi.mesh = _m_sphere
	var inner_mat := _make_plasma_mat(color.lightened(0.30), Color(1.0, 0.94, 0.82), 2.15, 4.5, 2.0, 1.5, 0.0, 0.68)
	inner_mi.material_override = inner_mat
	fx_container.add_child(inner_mi)
	inner_mi.position = Vector3(0, 1.75, 0)

	var outer_mi := MeshInstance3D.new()
	outer_mi.mesh = _m_sphere
	var outer_mat := _make_plasma_mat(color, secondary, 1.65, 3.6, 3.2, 2.4, 0.0, 0.54)
	outer_mi.material_override = outer_mat
	fx_container.add_child(outer_mi)
	outer_mi.position = Vector3(0, 1.75, 0)

	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(inner_mi, "scale", Vector3.ONE * (radius * 1.05), 0.40)
	tw.tween_property(outer_mi, "scale", Vector3.ONE * (radius * 1.55), 0.50)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(inner_mi):
			inner_mat.set_shader_parameter("alpha_scale", a)
	, 0.68, 0.0, 0.40)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(outer_mi):
			outer_mat.set_shader_parameter("alpha_scale", a)
	, 0.54, 0.0, 0.50)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(inner_mi):
			inner_mi.queue_free()
		if is_instance_valid(outer_mi):
			outer_mi.queue_free()
	)

	_spawn_shockwave_disc(color, secondary, 0.55, radius * 1.65, 0.50)
	EventBus.combat_vfx_requested.emit("heavy_slam", global_position + Vector3(0, 0.20, 0), color, 1.30 if _is_unification else 1.08)
	AudioManager.play_sfx("spell_strong_burst", -1.2, 0.94 if _is_unification else 1.0, 0.03)
	EventBus.camera_shake_requested.emit(0.68 if _is_unification else 0.55)


func _spawn_shockwave_disc(primary: Color, secondary: Color, start_scale: float, end_scale: float, duration: float) -> void:
	var disc := MeshInstance3D.new()
	disc.mesh = _m_plane
	var smat := ShaderMaterial.new()
	smat.shader = TELEGRAPH_SHADER
	smat.set_shader_parameter("danger_color", Color(primary.r, primary.g, primary.b, 1.0))
	smat.set_shader_parameter("accent_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	smat.set_shader_parameter("fill_progress", 0.95)
	smat.set_shader_parameter("intensity", 1.55)
	smat.set_shader_parameter("spin_speed", 3.6)
	smat.set_shader_parameter("alpha_scale", 0.78)
	disc.material_override = smat
	add_child(disc)
	disc.position = Vector3(0, 0.12, 0)
	disc.scale = Vector3(start_scale * 2.0, 1.0, start_scale * 2.0)

	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(disc, "scale", Vector3(end_scale * 2.0, 1.0, end_scale * 2.0), duration)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(disc):
			smat.set_shader_parameter("alpha_scale", a)
	, 0.78, 0.0, duration)
	tw.chain().tween_callback(disc.queue_free)


func _make_plasma_mat(
	primary: Color,
	secondary: Color,
	intensity: float,
	scroll_speed: float,
	twist_amount: float,
	fresnel_power: float,
	edge_fade_v: float,
	alpha_scale: float
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PILLAR_SHADER
	mat.set_shader_parameter("primary_color", Color(primary.r, primary.g, primary.b, 1.0))
	mat.set_shader_parameter("secondary_color", Color(secondary.r, secondary.g, secondary.b, 1.0))
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("scroll_speed", scroll_speed)
	mat.set_shader_parameter("twist_amount", twist_amount)
	mat.set_shader_parameter("fresnel_power", fresnel_power)
	mat.set_shader_parameter("edge_fade_v", edge_fade_v)
	mat.set_shader_parameter("alpha_scale", alpha_scale)
	return mat


func _fire_burst() -> void:
	_burst_fired = true
	var radius := float(_recipe.get("radius", 5.0))
	var pc: Color = _recipe.get("primary_color", Color(1.0, 0.4, 0.2))
	var sc: Color = _recipe.get("secondary_color", Color(0.95, 0.92, 1.0))

	if _pillar_mat != null:
		_pillar_mat.set_shader_parameter("alpha_scale", 0.56)
		pillar_mesh.visible = true

	if bool(_recipe.get("delayed_burst", false)) or _is_unification:
		_spawn_fusion_nova(pc, sc, radius)
	else:
		_spawn_shockwave_disc(pc, sc, 0.4, radius * 1.35, 0.40)

	var dmg := float(_recipe.get("burst_damage", 60.0))
	var pierce := float(_recipe.get("armor_pierce", 0.25))
	var breaks_armor := bool(_recipe.get("breaks_strong_armor", false))
	var convert_bonus := float(_recipe.get("convert_armor_bonus", 0.0))
	var hit_any := false
	for tgt in _get_alive_targets():
		var dist := Vector2(tgt.global_position.x - global_position.x, tgt.global_position.z - global_position.z).length()
		if dist <= radius + 1.2:
			if tgt.has_method("receive_magic_circle_hit"):
				tgt.call("receive_magic_circle_hit", _recipe, dmg, pierce, breaks_armor, convert_bonus, true)
			EventBus.combat_vfx_requested.emit("hit_sparks", tgt.global_position + Vector3(0, 1.30, 0), pc, 1.25)
			hit_any = true
	if hit_any:
		EventBus.combat_hitstop_requested.emit(0.065 if _is_unification else 0.050, 0.30)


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
