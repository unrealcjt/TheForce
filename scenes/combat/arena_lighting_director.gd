extends Node3D
## 电影级 Forward+ 五场地光影与画质导演：
## - 为 5 个战斗场地独立配置定制天穹（风暴云/星海/残月/极光）、4-Split 软阴影主光、
##   实用灯具光阵（提灯/煤气路灯/星灯/尖塔穹顶丁达尔光束/四力信标）、体积雾与 ReflectionProbe。
## - 完整调度 Forward+ SSAO / SSIL / SSR / Volumetric Fog / ACES 电影调色，
##   支持「平衡 / 高画质 / 极致电影」三档热切换并持久化至 user://theforce_graphics.json。

const SKY_SHADER: Shader = preload("res://shaders/dark_fantasy_sky.gdshader")
const GRAPHICS_CONFIG_PATH := "user://theforce_graphics.json"
const QUALITY_ORDER := ["balanced", "high", "ultra"]
const QUALITY_LABELS := {
	"balanced": "性能平衡",
	"high": "高画质",
	"ultra": "极致电影",
}

@export var world_env_path: NodePath = NodePath("../WorldEnvironment")
@export var key_light_path: NodePath = NodePath("../KeyLight")
@export var rim_light_path: NodePath = NodePath("../RimFillLight")
@export var reflection_probe_path: NodePath = NodePath("../ArenaReflectionProbe")
@export var practical_lights_path: NodePath = NodePath("../PracticalLightsRoot")
@export var fog_volumes_path: NodePath = NodePath("../FogVolumesRoot")
@export var rain_particles_path: NodePath = NodePath("../RainParticles")
@export var ambient_motes_path: NodePath = NodePath("../AnomalyFloatingPebbles")

var _world_env: WorldEnvironment = null
var _key_light: DirectionalLight3D = null
var _rim_light: DirectionalLight3D = null
var _probe: ReflectionProbe = null
var _lights_root: Node3D = null
var _fog_root: Node3D = null
var _rain_particles: GPUParticles3D = null
var _ambient_motes: GPUParticles3D = null

var _sky_mat: ShaderMaterial = null
var _current_mood: String = "mine_rain"
var _quality_preset: String = "high"
var _animated_lights: Array[Dictionary] = []
var _time: float = 0.0
var _base_key_energy: float = 2.15
var _base_exposure: float = 1.04
var _base_amb_energy: float = 0.58
var _base_amb_color: Color = Color(0.24, 0.30, 0.48)
var _ult_duck_amount: float = 0.0
var _ult_duck_target: float = 0.0
var _ult_duck_timer: float = 0.0
var _ult_tint_color: Color = Color(0.56, 0.24, 0.96)
var _storm_flash_val: float = 0.0
var _storm_flash_col: Color = Color(0.45, 0.88, 1.0)


func _ready() -> void:
	_resolve_nodes()
	_load_graphics_preset()
	_ensure_sky_material()
	EventBus.graphics_quality_changed.connect(set_quality_preset)
	EventBus.ultimate_cinematic_requested.connect(_on_ultimate_cinematic)
	EventBus.storm_flash_requested.connect(trigger_storm_flash)


func _resolve_nodes() -> void:
	_world_env = get_node_or_null(world_env_path) as WorldEnvironment
	_key_light = get_node_or_null(key_light_path) as DirectionalLight3D
	_rim_light = get_node_or_null(rim_light_path) as DirectionalLight3D
	_probe = get_node_or_null(reflection_probe_path) as ReflectionProbe
	_lights_root = get_node_or_null(practical_lights_path) as Node3D
	_fog_root = get_node_or_null(fog_volumes_path) as Node3D
	_rain_particles = get_node_or_null(rain_particles_path) as GPUParticles3D
	_ambient_motes = get_node_or_null(ambient_motes_path) as GPUParticles3D


func _ensure_sky_material() -> void:
	if _world_env == null or _world_env.environment == null:
		return
	var env := _world_env.environment
	if env.sky == null:
		env.sky = Sky.new()
	if env.sky.sky_material is ShaderMaterial and (env.sky.sky_material as ShaderMaterial).shader == SKY_SHADER:
		_sky_mat = env.sky.sky_material as ShaderMaterial
	else:
		_sky_mat = ShaderMaterial.new()
		_sky_mat.shader = SKY_SHADER
		env.sky.sky_material = _sky_mat


func get_quality_preset() -> String:
	return _quality_preset


static func get_quality_label(preset: String) -> String:
	return String(QUALITY_LABELS.get(preset, "高画质"))


static func get_next_quality_preset(current: String) -> String:
	var idx := QUALITY_ORDER.find(current)
	if idx < 0:
		return "high"
	return QUALITY_ORDER[(idx + 1) % QUALITY_ORDER.size()]


func set_quality_preset(preset: String) -> void:
	if not QUALITY_ORDER.has(preset):
		preset = "high"
	_quality_preset = preset
	_save_graphics_preset()
	_apply_quality_settings()
	_refresh_reflection_probe()


func _load_graphics_preset() -> void:
	if not FileAccess.file_exists(GRAPHICS_CONFIG_PATH):
		_quality_preset = "high"
		return
	var raw := FileAccess.get_file_as_string(GRAPHICS_CONFIG_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		var p := String((parsed as Dictionary).get("quality_preset", "high"))
		if QUALITY_ORDER.has(p):
			_quality_preset = p


func _save_graphics_preset() -> void:
	var f := FileAccess.open(GRAPHICS_CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"quality_preset": _quality_preset}))


func get_mood_accent_rim(mood: String) -> Color:
	match mood:
		"apex_core":
			return Color(0.68, 0.84, 1.0, 1.0)
		"spire_sanctum":
			return Color(0.28, 0.84, 1.0, 1.0)
		"observatory_starlight":
			return Color(0.66, 0.48, 1.0, 1.0)
		"bridge_mist":
			return Color(0.36, 0.78, 0.68, 1.0)
		_:
			return Color(0.46, 0.54, 0.82, 1.0)


func apply_mood(mood: String) -> void:
	_resolve_nodes()
	_ensure_sky_material()
	_current_mood = mood
	_clear_dynamic_nodes()

	match mood:
		"bridge_mist":
			_setup_bridge_mist()
		"observatory_starlight":
			_setup_observatory_starlight()
		"spire_sanctum":
			_setup_spire_sanctum()
		"apex_core":
			_setup_apex_core()
		_:
			_setup_mine_rain()

	_apply_quality_settings()
	_refresh_reflection_probe()


func _clear_dynamic_nodes() -> void:
	_animated_lights.clear()
	if _lights_root != null:
		for c in _lights_root.get_children():
			c.queue_free()
	if _fog_root != null:
		for c in _fog_root.get_children():
			c.queue_free()


func _set_sky(params: Dictionary) -> void:
	if _sky_mat == null:
		return
	for k in params.keys():
		_sky_mat.set_shader_parameter(String(k), params[k])


func _configure_dir_lights(key_rot_deg: Vector3, key_col: Color, key_energy: float,
		rim_rot_deg: Vector3, rim_col: Color, rim_energy: float) -> void:
	_base_key_energy = key_energy
	if _key_light != null:
		_key_light.rotation_degrees = key_rot_deg
		_key_light.light_color = key_col
		_key_light.light_energy = key_energy
		_key_light.shadow_enabled = true
		_key_light.shadow_bias = 0.04
		_key_light.shadow_normal_bias = 1.65
		_key_light.shadow_blur = 1.35
		_key_light.directional_shadow_max_distance = 78.0
		_key_light.directional_shadow_fade_start = 0.82
		_key_light.light_volumetric_fog_energy = 1.25
	if _rim_light != null:
		_rim_light.rotation_degrees = rim_rot_deg
		_rim_light.light_color = rim_col
		_rim_light.light_energy = rim_energy
		_rim_light.light_specular = 0.22
		_rim_light.shadow_enabled = false
		_rim_light.light_volumetric_fog_energy = 0.4


func _add_omni(pos: Vector3, color: Color, energy: float, rng: float,
		cast_shadow: bool = false, atten: float = 1.35, fog_energy: float = 1.1,
		anim_mode: String = "", anim_amp: float = 0.0, anim_speed: float = 5.0) -> OmniLight3D:
	if _lights_root == null:
		return null
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = atten
	l.shadow_enabled = cast_shadow
	l.shadow_bias = 0.06
	l.shadow_blur = 1.5
	l.light_volumetric_fog_energy = fog_energy
	_lights_root.add_child(l)
	if not anim_mode.is_empty():
		_animated_lights.append({
			"node": l,
			"base": energy,
			"mode": anim_mode,
			"amp": anim_amp,
			"speed": anim_speed,
			"phase": float(_animated_lights.size()) * 1.73,
		})
	return l


func _add_spot(pos: Vector3, target: Vector3, color: Color, energy: float, rng: float,
		angle_deg: float, cast_shadow: bool = true, fog_energy: float = 1.8) -> SpotLight3D:
	if _lights_root == null:
		return null
	var s := SpotLight3D.new()
	s.position = pos
	s.light_color = color
	s.light_energy = energy
	s.spot_range = rng
	s.spot_angle = angle_deg
	s.spot_angle_attenuation = 1.4
	s.spot_attenuation = 1.2
	s.shadow_enabled = cast_shadow
	s.shadow_bias = 0.05
	s.shadow_blur = 1.6
	s.light_volumetric_fog_energy = fog_energy
	_lights_root.add_child(s)
	s.look_at(target, Vector3.UP if absf((target - pos).normalized().y) < 0.98 else Vector3.FORWARD)
	return s


func _add_fog_volume(pos: Vector3, size: Vector3, density: float, albedo: Color, emission: Color = Color.BLACK) -> void:
	if _fog_root == null:
		return
	var fv := FogVolume.new()
	fv.position = pos
	fv.size = size
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var fm := FogMaterial.new()
	fm.density = density
	fm.albedo = albedo
	fm.emission = emission
	fm.edge_fade = 0.42
	fv.material = fm
	_fog_root.add_child(fv)


func _configure_motes(pos: Vector3, tint: Color, core: Color, emitting: bool = true) -> void:
	if _ambient_motes == null:
		return
	_ambient_motes.position = pos
	_ambient_motes.emitting = emitting
	var qm := _ambient_motes.draw_pass_1 as QuadMesh
	if qm != null and qm.material is ShaderMaterial:
		var sm := qm.material as ShaderMaterial
		sm.set_shader_parameter("tint_color", tint)
		sm.set_shader_parameter("core_color", core)


func _configure_base_env(exposure: float, amb_col: Color, amb_energy: float,
		fog_col: Color, fog_dens: float, vfog_dens: float, vfog_albedo: Color, vfog_em: Color,
		contrast: float = 1.07, sat: float = 1.05) -> void:
	_base_exposure = exposure
	_base_amb_color = amb_col
	_base_amb_energy = amb_energy
	if _world_env == null or _world_env.environment == null:
		return
	var env := _world_env.environment
	env.background_mode = Environment.BG_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = exposure
	env.tonemap_white = 7.5
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72
	env.ambient_light_color = amb_col
	env.ambient_light_energy = amb_energy
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_light_color = fog_col
	env.fog_density = fog_dens
	env.volumetric_fog_density = vfog_dens
	env.volumetric_fog_albedo = vfog_albedo
	env.volumetric_fog_emission = vfog_em
	env.volumetric_fog_emission_energy = 0.14
	env.volumetric_fog_anisotropy = 0.58
	env.volumetric_fog_length = 74.0
	env.volumetric_fog_detail_spread = 1.8
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = contrast
	env.adjustment_saturation = sat
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.36
	env.glow_intensity = 0.48
	env.glow_strength = 0.78
	env.glow_bloom = 0.04


# ---------------------------------------------------------------------------
# 5 Distinct Cinematographic Arena Moods
# ---------------------------------------------------------------------------
func _setup_mine_rain() -> void:
	_set_sky({
		"zenith_color": Vector3(0.015, 0.022, 0.052),
		"mid_sky_color": Vector3(0.048, 0.062, 0.125),
		"horizon_color": Vector3(0.125, 0.132, 0.215),
		"ground_color": Vector3(0.016, 0.018, 0.028),
		"moon_direction": Vector3(-0.34, 0.42, -0.84),
		"moon_color": Vector3(0.80, 0.88, 1.0),
		"moon_size": 0.044,
		"moon_halo_strength": 0.95,
		"moon_crescent": 0.30,
		"cloud_density": 0.74,
		"cloud_speed": 0.024,
		"cloud_dark_color": Vector3(0.026, 0.032, 0.062),
		"cloud_lit_color": Vector3(0.28, 0.35, 0.54),
		"star_density": 0.25,
		"nebula_strength": 0.10,
		"aurora_strength": 0.14,
		"aurora_color": Vector3(0.42, 0.24, 0.78),
		"sky_exposure": 1.05,
	})
	_configure_base_env(
		1.04, Color(0.24, 0.30, 0.48), 0.58,
		Color(0.09, 0.11, 0.18), 0.012,
		0.016, Color(0.26, 0.32, 0.48), Color(0.03, 0.04, 0.08),
		1.08, 1.06
	)
	_configure_dir_lights(
		Vector3(-42.0, 28.0, 0.0), Color(0.74, 0.84, 1.0), 2.15,
		Vector3(-24.0, -142.0, 0.0), Color(0.62, 0.40, 0.92), 0.62
	)
	# Shed porch amber lantern (hero shadow), Tunnel lamp (hero shadow), moonlight shaft, Spire beacon
	_add_omni(Vector3(-9.2, 2.75, -8.8), Color(1.0, 0.64, 0.26), 7.2, 19.5, true, 1.35, 1.6, "flicker", 0.75, 7.2)
	_add_omni(Vector3(8.5, 2.75, -12.6), Color(1.0, 0.60, 0.24), 6.4, 18.0, true, 1.35, 1.5, "flicker", 0.65, 6.4)
	_add_spot(Vector3(-3.0, 19.0, 4.0), Vector3(0.0, 0.0, -2.5), Color(0.68, 0.80, 1.0), 5.5, 32.0, 46.0, false, 1.8)
	_add_omni(Vector3(12.2, 2.2, -3.2), Color(1.0, 0.58, 0.28), 2.4, 10.0, false, 1.5, 0.8, "flicker", 0.3, 5.5)
	_add_omni(Vector3(2.5, 62.0, -68.0), Color(0.64, 0.30, 1.0), 24.0, 68.0, false, 1.0, 2.4, "pulse", 5.0, 1.8)
	_add_fog_volume(Vector3(0.0, 1.4, -3.0), Vector3(44.0, 4.2, 44.0), 0.022, Color(0.22, 0.28, 0.42), Color(0.02, 0.025, 0.05))
	if _rain_particles != null:
		_rain_particles.emitting = true
	_configure_motes(Vector3(-11.4, 1.4, -10.0), Color(0.66, 0.36, 1.0, 0.88), Color(0.96, 0.92, 1.0, 1.0), true)


func _setup_bridge_mist() -> void:
	_set_sky({
		"zenith_color": Vector3(0.020, 0.042, 0.058),
		"mid_sky_color": Vector3(0.058, 0.105, 0.125),
		"horizon_color": Vector3(0.165, 0.225, 0.220),
		"ground_color": Vector3(0.024, 0.040, 0.048),
		"moon_direction": Vector3(0.28, 0.32, -0.90),
		"moon_color": Vector3(0.96, 0.88, 0.72),
		"moon_size": 0.052,
		"moon_halo_strength": 1.10,
		"moon_crescent": 0.15,
		"cloud_density": 0.68,
		"cloud_speed": 0.016,
		"cloud_dark_color": Vector3(0.036, 0.062, 0.072),
		"cloud_lit_color": Vector3(0.36, 0.46, 0.44),
		"star_density": 0.28,
		"nebula_strength": 0.08,
		"aurora_strength": 0.22,
		"aurora_color": Vector3(0.20, 0.74, 0.56),
		"sky_exposure": 1.06,
	})
	_configure_base_env(
		1.06, Color(0.24, 0.38, 0.40), 0.62,
		Color(0.11, 0.17, 0.18), 0.016,
		0.024, Color(0.28, 0.42, 0.42), Color(0.03, 0.06, 0.06),
		1.06, 1.04
	)
	_configure_dir_lights(
		Vector3(-34.0, -24.0, 0.0), Color(0.86, 0.88, 0.78), 1.95,
		Vector3(-22.0, 156.0, 0.0), Color(0.24, 0.76, 0.64), 0.68
	)
	# 4 Wrought-iron gas streetlamps aligned with BridgeStreetLamps
	_add_omni(Vector3(-7.7, 4.35, -10.0), Color(1.0, 0.72, 0.32), 6.8, 19.0, true, 1.35, 1.8, "flicker", 0.55, 6.2)
	_add_omni(Vector3(7.7, 4.35, -10.0), Color(1.0, 0.72, 0.32), 6.8, 19.0, true, 1.35, 1.8, "flicker", 0.55, 5.8)
	_add_omni(Vector3(-7.7, 4.35, 6.0), Color(1.0, 0.70, 0.30), 5.6, 17.0, false, 1.4, 1.4, "flicker", 0.45, 6.9)
	_add_omni(Vector3(7.7, 4.35, 6.0), Color(1.0, 0.70, 0.30), 5.6, 17.0, false, 1.4, 1.4, "flicker", 0.45, 7.1)
	# Canyon abyss emerald decay glow + distant Spire
	_add_omni(Vector3(0.0, -5.8, -2.0), Color(0.22, 0.86, 0.66), 9.5, 28.0, false, 1.15, 2.2, "pulse", 1.8, 1.5)
	_add_omni(Vector3(4.0, 58.0, -74.0), Color(0.60, 0.30, 1.0), 22.0, 68.0, false, 1.0, 2.2, "pulse", 4.5, 1.7)
	# Thick rolling gorge mist below & hugging bridge edges
	_add_fog_volume(Vector3(0.0, -3.5, 0.0), Vector3(68.0, 11.0, 78.0), 0.048, Color(0.22, 0.38, 0.38), Color(0.03, 0.08, 0.07))
	if _rain_particles != null:
		_rain_particles.emitting = false
	_configure_motes(Vector3(0.0, 1.6, -6.0), Color(0.26, 0.88, 0.68, 0.86), Color(0.86, 1.0, 0.94, 1.0), true)


func _setup_observatory_starlight() -> void:
	_set_sky({
		"zenith_color": Vector3(0.014, 0.016, 0.062),
		"mid_sky_color": Vector3(0.048, 0.044, 0.145),
		"horizon_color": Vector3(0.145, 0.115, 0.255),
		"ground_color": Vector3(0.018, 0.016, 0.042),
		"moon_direction": Vector3(0.12, 0.56, -0.82),
		"moon_color": Vector3(0.88, 0.92, 1.0),
		"moon_size": 0.062,
		"moon_halo_strength": 1.20,
		"moon_crescent": 0.42,
		"cloud_density": 0.34,
		"cloud_speed": 0.010,
		"cloud_dark_color": Vector3(0.035, 0.032, 0.088),
		"cloud_lit_color": Vector3(0.38, 0.36, 0.68),
		"star_density": 0.92,
		"nebula_strength": 0.78,
		"nebula_color_a": Vector3(0.38, 0.16, 0.68),
		"nebula_color_b": Vector3(0.16, 0.42, 0.78),
		"aurora_strength": 0.28,
		"aurora_color": Vector3(0.56, 0.32, 0.92),
		"sky_exposure": 1.10,
	})
	_configure_base_env(
		1.06, Color(0.28, 0.26, 0.54), 0.62,
		Color(0.10, 0.09, 0.20), 0.008,
		0.011, Color(0.32, 0.28, 0.56), Color(0.04, 0.03, 0.09),
		1.08, 1.08
	)
	_configure_dir_lights(
		Vector3(-48.0, -14.0, 0.0), Color(0.82, 0.86, 1.0), 2.25,
		Vector3(-25.0, 162.0, 0.0), Color(0.72, 0.42, 1.0), 0.72
	)
	# Theatrical silver moonbeam hitting the central gilded compass rose
	_add_spot(Vector3(0.0, 22.0, -3.5), Vector3(0.0, 0.0, -1.0), Color(0.84, 0.88, 1.0), 9.5, 34.0, 44.0, true, 2.0)
	# GrandArmillaryA celestial heart beacon
	_add_omni(Vector3(0.0, 11.2, -16.5), Color(0.74, 0.64, 1.0), 11.5, 28.0, false, 1.2, 2.2, "pulse", 2.2, 2.0)
	# 6 Colonnade brass star-lanterns (warm gilded light contrasting cool starlight)
	for i in range(0, 12, 2):
		var ang := (float(i) / 12.0) * TAU
		var lx := cos(ang) * 16.5
		var lz := -sin(ang) * 16.5
		_add_omni(Vector3(lx, 4.65, lz), Color(1.0, 0.80, 0.48), 4.6, 15.0, (i == 0), 1.4, 1.2, "flicker", 0.35, 4.2 + float(i) * 0.4)
	_add_fog_volume(Vector3(0.0, 1.8, -4.0), Vector3(42.0, 5.5, 42.0), 0.015, Color(0.28, 0.24, 0.52), Color(0.04, 0.02, 0.08))
	if _rain_particles != null:
		_rain_particles.emitting = false
	_configure_motes(Vector3(0.0, 2.4, -8.5), Color(0.74, 0.52, 1.0, 0.90), Color(1.0, 0.96, 1.0, 1.0), true)


func _setup_spire_sanctum() -> void:
	_set_sky({
		"zenith_color": Vector3(0.010, 0.024, 0.048),
		"mid_sky_color": Vector3(0.026, 0.068, 0.115),
		"horizon_color": Vector3(0.065, 0.155, 0.215),
		"ground_color": Vector3(0.012, 0.018, 0.032),
		"moon_direction": Vector3(0.0, 0.94, -0.34),
		"moon_color": Vector3(0.54, 0.92, 1.0),
		"moon_size": 0.055,
		"moon_halo_strength": 1.15,
		"moon_crescent": 0.0,
		"cloud_density": 0.22,
		"cloud_speed": 0.012,
		"cloud_dark_color": Vector3(0.022, 0.048, 0.082),
		"cloud_lit_color": Vector3(0.24, 0.62, 0.78),
		"star_density": 0.55,
		"nebula_strength": 0.35,
		"nebula_color_a": Vector3(0.10, 0.38, 0.68),
		"nebula_color_b": Vector3(0.22, 0.64, 0.72),
		"aurora_strength": 0.32,
		"aurora_color": Vector3(0.24, 0.84, 1.0),
		"sky_exposure": 0.96,
	})
	_configure_base_env(
		1.02, Color(0.16, 0.30, 0.44), 0.52,
		Color(0.06, 0.11, 0.18), 0.010,
		0.018, Color(0.20, 0.42, 0.56), Color(0.02, 0.06, 0.09),
		1.10, 1.08
	)
	_configure_dir_lights(
		Vector3(-62.0, 12.0, 0.0), Color(0.68, 0.92, 1.0), 1.95,
		Vector3(-22.0, -160.0, 0.0), Color(0.95, 0.62, 0.34), 0.62
	)
	# Cathedral Oculus dramatic cyan god-ray spotlight
	_add_spot(Vector3(0.0, 27.5, -1.0), Vector3(0.0, 0.0, -1.0), Color(0.42, 0.90, 1.0), 15.0, 38.0, 38.0, true, 2.6)
	# SpireCoreGate glowing cyan portal light (hero shadow)
	_add_omni(Vector3(0.0, 8.2, -18.0), Color(0.28, 0.88, 1.0), 10.5, 26.0, true, 1.25, 2.2, "pulse", 2.0, 2.4)
	# 4-Force perimeter conduit lights for vivid SSIL bounce on obsidian floor
	_add_omni(Vector3(12.5, 3.2, -12.5), Color(0.64, 0.34, 1.0), 4.4, 17.0, false, 1.4, 1.2, "pulse", 0.6, 2.1)
	_add_omni(Vector3(-12.5, 3.2, -12.5), Color(0.24, 0.88, 1.0), 4.4, 17.0, false, 1.4, 1.2, "pulse", 0.6, 2.5)
	_add_omni(Vector3(-12.5, 3.2, 12.5), Color(1.0, 0.34, 0.22), 4.4, 17.0, false, 1.4, 1.2, "pulse", 0.6, 1.9)
	_add_omni(Vector3(12.5, 3.2, 12.5), Color(0.28, 0.94, 0.64), 4.4, 17.0, false, 1.4, 1.2, "pulse", 0.6, 2.3)
	_add_fog_volume(Vector3(0.0, 7.0, -2.0), Vector3(38.0, 18.0, 38.0), 0.018, Color(0.18, 0.40, 0.56), Color(0.02, 0.07, 0.11))
	if _rain_particles != null:
		_rain_particles.emitting = false
	_configure_motes(Vector3(0.0, 3.0, -8.0), Color(0.28, 0.88, 1.0, 0.88), Color(0.92, 0.98, 1.0, 1.0), true)


func _setup_apex_core() -> void:
	_set_sky({
		"zenith_color": Vector3(0.012, 0.014, 0.048),
		"mid_sky_color": Vector3(0.042, 0.046, 0.135),
		"horizon_color": Vector3(0.165, 0.135, 0.285),
		"ground_color": Vector3(0.015, 0.016, 0.045),
		"moon_direction": Vector3(0.0, 0.44, -0.90),
		"moon_color": Vector3(1.0, 0.94, 0.82),
		"moon_size": 0.072,
		"moon_halo_strength": 1.35,
		"moon_crescent": 0.0,
		"cloud_density": 0.42,
		"cloud_speed": 0.014,
		"cloud_dark_color": Vector3(0.032, 0.030, 0.088),
		"cloud_lit_color": Vector3(0.46, 0.42, 0.68),
		"star_density": 0.98,
		"nebula_strength": 1.15,
		"nebula_color_a": Vector3(0.48, 0.18, 0.72),
		"nebula_color_b": Vector3(0.16, 0.58, 0.82),
		"aurora_strength": 0.48,
		"aurora_color": Vector3(0.68, 0.56, 1.0),
		"sky_exposure": 1.12,
	})
	_configure_base_env(
		1.06, Color(0.28, 0.30, 0.52), 0.64,
		Color(0.11, 0.10, 0.22), 0.007,
		0.013, Color(0.36, 0.34, 0.62), Color(0.05, 0.04, 0.10),
		1.09, 1.08
	)
	_configure_dir_lights(
		Vector3(-46.0, 16.0, 0.0), Color(0.96, 0.92, 0.84), 2.30,
		Vector3(-24.0, -154.0, 0.0), Color(0.46, 0.78, 1.0), 0.78
	)
	# Grand Unification zenith spotlight + celestial core heart
	_add_spot(Vector3(0.0, 26.0, -4.0), Vector3(0.0, 0.0, -1.0), Color(1.0, 0.95, 0.84), 13.5, 40.0, 48.0, true, 2.3)
	_add_omni(Vector3(0.0, 12.2, -18.5), Color(0.94, 0.95, 1.0), 17.0, 38.0, true, 1.15, 2.6, "pulse", 3.2, 2.2)
	# 4 Elemental Obelisk beacons (G/E/S/W)
	_add_omni(Vector3(16.4, 7.2, -16.4), Color(0.66, 0.34, 1.0), 7.2, 24.0, false, 1.3, 1.6, "pulse", 1.2, 1.9)
	_add_omni(Vector3(-16.4, 7.2, -16.4), Color(0.24, 0.88, 1.0), 7.2, 24.0, false, 1.3, 1.6, "pulse", 1.2, 2.3)
	_add_omni(Vector3(-16.4, 7.2, 16.4), Color(1.0, 0.34, 0.22), 7.2, 24.0, false, 1.3, 1.6, "pulse", 1.2, 2.1)
	_add_omni(Vector3(16.4, 7.2, 16.4), Color(0.28, 0.94, 0.64), 7.2, 24.0, false, 1.3, 1.6, "pulse", 1.2, 2.5)
	_add_fog_volume(Vector3(0.0, -1.5, -2.0), Vector3(54.0, 7.5, 54.0), 0.022, Color(0.30, 0.28, 0.56), Color(0.05, 0.04, 0.12))
	if _rain_particles != null:
		_rain_particles.emitting = false
	_configure_motes(Vector3(0.0, 3.6, -9.0), Color(0.86, 0.92, 1.0, 0.90), Color(1.0, 0.96, 0.84, 1.0), true)


func _apply_quality_settings() -> void:
	if _world_env == null or _world_env.environment == null:
		return
	var env := _world_env.environment
	match _quality_preset:
		"ultra":
			env.ssao_enabled = true
			env.ssao_radius = 1.2
			env.ssao_intensity = 2.0
			env.ssao_power = 1.6
			env.ssao_light_affect = 0.35
			env.ssil_enabled = true
			env.ssil_radius = 5.2
			env.ssil_intensity = 1.05
			env.ssr_enabled = true
			env.ssr_max_steps = 48
			env.ssr_fade_in = 0.14
			env.ssr_fade_out = 2.0
			env.ssr_depth_tolerance = 0.24
			env.volumetric_fog_enabled = true
			env.fog_enabled = false
			if _key_light != null:
				_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			if _fog_root != null:
				_fog_root.visible = true
			if _rain_particles != null:
				_rain_particles.amount = 340
		"balanced":
			env.ssao_enabled = true
			env.ssao_radius = 0.95
			env.ssao_intensity = 1.4
			env.ssao_power = 1.4
			env.ssao_light_affect = 0.28
			env.ssil_enabled = false
			env.ssr_enabled = false
			env.volumetric_fog_enabled = false
			env.fog_enabled = true
			if _key_light != null:
				_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			if _fog_root != null:
				_fog_root.visible = false
			if _rain_particles != null:
				_rain_particles.amount = 160
		_:
			# "high" (default desktop next-gen balanced)
			env.ssao_enabled = true
			env.ssao_radius = 1.1
			env.ssao_intensity = 1.85
			env.ssao_power = 1.55
			env.ssao_light_affect = 0.32
			env.ssil_enabled = true
			env.ssil_radius = 4.6
			env.ssil_intensity = 0.90
			env.ssr_enabled = true
			env.ssr_max_steps = 28
			env.ssr_fade_in = 0.16
			env.ssr_fade_out = 2.0
			env.ssr_depth_tolerance = 0.25
			env.volumetric_fog_enabled = true
			env.fog_enabled = false
			if _key_light != null:
				_key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			if _fog_root != null:
				_fog_root.visible = true
			if _rain_particles != null:
				_rain_particles.amount = 260


func _refresh_reflection_probe() -> void:
	if _probe == null:
		return
	_probe.interior = (_current_mood == "spire_sanctum")
	_probe.box_projection = true
	_probe.intensity = 1.08 if _current_mood != "mine_rain" else 0.96
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE


func _on_ultimate_cinematic(phase: String, recipe: Dictionary, _world_pos: Vector3) -> void:
	var pc: Color = recipe.get("primary_color", Color(0.56, 0.24, 0.96))
	var is_uni := String(recipe.get("id", "")) == "grand_unification"
	match phase:
		"cast":
			trigger_ultimate_lighting(pc, 1.55 if is_uni else 1.15, is_uni)
		"impact":
			trigger_ultimate_lighting(pc, 1.65 if is_uni else 1.20, is_uni)
		"collapse":
			trigger_ultimate_lighting(pc, 0.72, is_uni)


func trigger_ultimate_lighting(primary_col: Color, duration: float = 1.25, is_unification: bool = false) -> void:
	_ult_tint_color = primary_col
	_ult_duck_target = 0.78 if is_unification else 0.62
	_ult_duck_timer = maxf(_ult_duck_timer, duration)


func trigger_storm_flash(flash_col: Color, strength: float = 1.0) -> void:
	_storm_flash_col = flash_col
	_storm_flash_val = maxf(_storm_flash_val, clampf(strength, 0.0, 2.0))


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.05)
	_time += delta

	# 大招全场压暗聚光 & 雷暴闪光动态混合
	if _ult_duck_timer > 0.0:
		_ult_duck_timer = maxf(0.0, _ult_duck_timer - real_dt)
		_ult_duck_amount = lerpf(_ult_duck_amount, _ult_duck_target, clampf(real_dt * 11.0, 0.0, 1.0))
	else:
		_ult_duck_amount = lerpf(_ult_duck_amount, 0.0, clampf(real_dt * 2.6, 0.0, 1.0))
	_storm_flash_val = maxf(0.0, _storm_flash_val - real_dt * 6.5)

	if _key_light != null:
		var duck_mult := 1.0 - _ult_duck_amount * 0.72
		_key_light.light_energy = _base_key_energy * duck_mult + _storm_flash_val * 1.9
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		env.tonemap_exposure = _base_exposure * (1.0 - _ult_duck_amount * 0.24) + _storm_flash_val * 0.14
		env.ambient_light_energy = _base_amb_energy * (1.0 - _ult_duck_amount * 0.65) + _storm_flash_val * 0.45
		env.ambient_light_color = _base_amb_color.lerp(_ult_tint_color * 0.55, _ult_duck_amount * 0.65).lerp(_storm_flash_col, clampf(_storm_flash_val * 0.45, 0.0, 0.75))

	for entry in _animated_lights:
		var lnode := entry["node"] as Light3D
		if lnode == null or not is_instance_valid(lnode):
			continue
		var base_e := float(entry["base"])
		var amp := float(entry["amp"])
		var spd := float(entry["speed"])
		var ph := float(entry["phase"])
		var e_val := base_e
		if String(entry["mode"]) == "flicker":
			e_val = base_e + sin(_time * spd + ph) * amp * 0.65 + cos(_time * spd * 1.83 + ph * 1.7) * amp * 0.35
		else:
			e_val = base_e + sin(_time * spd + ph) * amp
		lnode.light_energy = e_val * (1.0 - _ult_duck_amount * 0.52)
