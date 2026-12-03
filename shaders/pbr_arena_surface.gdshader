shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// 2026 次世代场景三平面 PBR 着色器：
// 完整走 Godot Forward+ 原生 GGX 高光 / SSAO / SSIL / SSR / 级联软阴影 / 体积雾，
// 叠加世界三平面 1024px 纹理、宏观风化扰动、雨湿反光水洼与动态雨滴涟漪法线。

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tex_blend : hint_range(0.0, 1.0) = 0.88;
uniform float triplanar_scale : hint_range(0.04, 4.0) = 0.34;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.05;
uniform float roughness_scale : hint_range(0.1, 2.0) = 1.0;
uniform float roughness_bias : hint_range(-0.5, 0.5) = 0.0;
uniform float metallic_scale : hint_range(0.0, 2.0) = 1.0;
uniform float metallic_bias : hint_range(0.0, 1.0) = 0.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.82;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float clearcoat_rough : hint_range(0.02, 0.8) = 0.14;

uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float puddle_strength : hint_range(0.0, 1.0) = 0.0;
uniform float rain_ripples : hint_range(0.0, 1.0) = 0.0;
uniform float moss_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 moss_color : source_color = vec3(0.09, 0.14, 0.09);

uniform vec3 emission_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float emission_energy : hint_range(0.0, 6.0) = 0.0;
uniform vec3 rim_color : source_color = vec3(0.35, 0.45, 0.68);
uniform float rim_strength : hint_range(0.0, 0.6) = 0.08;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float macro_fbm(vec2 p) {
	float v = 0.0;
	v += 0.55 * vnoise2(p);
	v += 0.30 * vnoise2(p * 2.13 + vec2(4.7, 9.2));
	v += 0.15 * vnoise2(p * 4.41 + vec2(11.3, 2.8));
	return v;
}

vec2 rain_ripple_normal(vec2 wp, float t) {
	vec2 cell_uv = wp * 1.45;
	vec2 id = floor(cell_uv);
	vec2 gv = fract(cell_uv) - 0.5;
	float rnd = hash21(id);
	float phase = fract(t * (0.85 + rnd * 0.45) + rnd * 6.28);
	vec2 center = (vec2(hash21(id + 7.1), hash21(id + 19.3)) - 0.5) * 0.42;
	vec2 d = gv - center;
	float dist = length(d);
	float radius = phase * 0.48;
	float ring = sin((dist - radius) * 44.0) * exp(-abs(dist - radius) * 18.0) * (1.0 - phase);
	vec2 dir = dist > 0.001 ? d / dist : vec2(0.0);
	return dir * ring * 0.24;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 blend = pow(abs(wn), vec3(4.2));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);

	vec2 uv_x = v_world_pos.zy * triplanar_scale;
	vec2 uv_y = v_world_pos.xz * triplanar_scale;
	vec2 uv_z = v_world_pos.xy * triplanar_scale;

	// Triplanar Albedo & ORM
	vec3 alb_t = texture(albedo_tex, uv_x).rgb * blend.x
		+ texture(albedo_tex, uv_y).rgb * blend.y
		+ texture(albedo_tex, uv_z).rgb * blend.z;
	vec3 orm_t = texture(orm_tex, uv_x).rgb * blend.x
		+ texture(orm_tex, uv_y).rgb * blend.y
		+ texture(orm_tex, uv_z).rgb * blend.z;

	// Triplanar UDN world-space normal perturbation
	vec3 nx = texture(normal_tex, uv_x).xyz * 2.0 - 1.0;
	vec3 ny = texture(normal_tex, uv_y).xyz * 2.0 - 1.0;
	vec3 nz = texture(normal_tex, uv_z).xyz * 2.0 - 1.0;
	nx.xy *= normal_strength;
	ny.xy *= normal_strength;
	nz.xy *= normal_strength;

	vec3 wn_x = vec3(wn.x, wn.y + nx.y, wn.z + nx.x);
	vec3 wn_y = vec3(wn.x + ny.x, wn.y, wn.z + ny.y);
	vec3 wn_z = vec3(wn.x + nz.x, wn.y + nz.y, wn.z);
	vec3 world_n = normalize(wn_x * blend.x + wn_y * blend.y + wn_z * blend.z);

	// Macro non-repeating weathering variation
	float macro = macro_fbm(v_world_pos.xz * 0.14 + vec2(v_world_pos.y * 0.09));
	float grime = smoothstep(0.20, 0.80, macro);

	// Avoid crushing dark PBR textures when multiplied by dark base tint:
	// lift tint chromatically while preserving rich dark-fantasy tonal range.
	vec3 lifted_tint = mix(vec3(1.0), clamp(albedo_tint.rgb * 2.15, vec3(0.24), vec3(1.45)), 0.72);
	vec3 base_col = mix(albedo_tint.rgb, alb_t * lifted_tint, tex_blend);
	base_col *= mix(0.84, 1.15, grime);

	float ao_val = mix(1.0, orm_t.r, ao_strength);
	float rough_val = clamp(orm_t.g * roughness_scale + roughness_bias + (grime - 0.5) * 0.09, 0.10, 0.98);
	float metal_val = clamp(max(orm_t.b * metallic_scale, metallic_bias), 0.0, 1.0);

	// Moss / lichen on upward faces
	float up_mask = smoothstep(0.62, 0.90, wn.y);
	if (moss_strength > 0.01) {
		float m_noise = macro_fbm(v_world_pos.xz * 0.32 + vec2(17.2, 5.4));
		float moss = up_mask * smoothstep(0.44, 0.78, m_noise) * moss_strength;
		base_col = mix(base_col, moss_color * (0.85 + 0.45 * m_noise), moss);
		rough_val = mix(rough_val, 0.86, moss);
	}

	// Organic feathered rain-wetness & reflective puddles (feeds Forward+ SSR with ZERO hard mesh edges)
	float puddle = 0.0;
	if (puddle_strength > 0.01 && up_mask > 0.4) {
		float p_noise = macro_fbm(v_world_pos.xz * 0.17 + vec2(3.1, 8.7));
		puddle = smoothstep(0.58 - puddle_strength * 0.22, 0.74 - puddle_strength * 0.16, p_noise) * smoothstep(0.84, 0.96, wn.y) * puddle_strength;
	}
	float eff_wet = clamp(wetness * (0.55 + 0.45 * up_mask) + puddle, 0.0, 1.0);
	if (eff_wet > 0.01) {
		base_col *= mix(1.0, 0.72, eff_wet * (1.0 - metal_val * 0.8));
		rough_val = mix(rough_val, 0.24, wetness * 0.68);
		rough_val = mix(rough_val, 0.08, puddle);
		vec3 flat_n = vec3(0.0, 1.0, 0.0);
		if (rain_ripples > 0.01 && puddle > 0.05) {
			vec2 rip = rain_ripple_normal(v_world_pos.xz, TIME) + rain_ripple_normal(v_world_pos.xz * 1.6 + vec2(5.2, 3.7), TIME * 1.15);
			flat_n = normalize(vec3(rip.x * rain_ripples, 1.0, rip.y * rain_ripples));
		}
		world_n = normalize(mix(world_n, flat_n, puddle * 0.90));
	}

	ALBEDO = base_col;
	ROUGHNESS = rough_val;
	METALLIC = metal_val;
	AO = ao_val;
	AO_LIGHT_AFFECT = 0.60;
	CLEARCOAT = clamp(clearcoat_amount + puddle * 0.55, 0.0, 1.0);
	CLEARCOAT_ROUGHNESS = mix(clearcoat_rough, 0.06, puddle);
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

	// Subtle moonlight grazing catch + controlled HDR emission for SSIL bounce
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	EMISSION = emission_color * emission_energy + rim_color * fresnel * rim_strength * (0.45 + 0.55 * eff_wet);
}
