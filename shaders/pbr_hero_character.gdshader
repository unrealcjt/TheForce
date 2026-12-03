shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// 2026 暗黑次世代英雄角色与 Boss PBR 着色器：
// 真实 GGX 锻钢/鎏金/黑曜石/织布材质微质感 + 清漆高光 + 克制暗景 Fresnel 艺术轮廓光 + 完整兼容受击闪白。

uniform sampler2D detail_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 albedo_color : source_color = vec4(0.28, 0.30, 0.36, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.06, 0.07, 0.12, 1.0);
uniform float detail_blend : hint_range(0.0, 1.0) = 0.45;
uniform float uv_scale : hint_range(0.25, 16.0) = 3.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.65;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.15;
uniform float roughness_base : hint_range(0.04, 1.0) = 0.52;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float clearcoat_rough : hint_range(0.02, 0.8) = 0.18;
uniform float fabric_sheen : hint_range(0.0, 1.0) = 0.0;

uniform vec4 rim_color : source_color = vec4(0.55, 0.72, 1.0, 1.0);
uniform float rim_power : hint_range(1.5, 8.0) = 3.6;
uniform float rim_strength : hint_range(0.0, 1.5) = 0.34;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 6.0) = 0.0;

// 兼容所有角色/Boss AI 脚本的受击闪白与充能脉冲接口
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.78, 0.56, 1.0);

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 d_alb = texture(detail_albedo_tex, uv).rgb;
	vec3 d_orm = texture(detail_orm_tex, uv).rgb;

	vec3 base_col = mix(albedo_color.rgb, albedo_color.rgb * (0.55 + d_alb * 0.62), detail_blend);
	base_col = mix(base_col, flash_color.rgb, flash_amount * 0.78);

	float rough_val = clamp(mix(roughness_base, roughness_base * (0.65 + d_orm.g * 0.65), detail_blend), 0.06, 0.96);
	float metal_val = clamp(metallic_base, 0.0, 1.0);
	float ao_val = mix(1.0, d_orm.r, detail_blend * 0.65);

	ALBEDO = base_col;
	ROUGHNESS = rough_val;
	METALLIC = metal_val;
	AO = ao_val;
	AO_LIGHT_AFFECT = 0.55;
	CLEARCOAT = clearcoat_amount;
	CLEARCOAT_ROUGHNESS = clearcoat_rough;
	if (normal_strength > 0.01) {
		NORMAL_MAP = texture(detail_normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}

	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, rim_power);
	// Soft velvet cloth grazing fuzz
	vec3 cloth_fuzz = base_col * pow(1.0 - ndotv, 2.2) * fabric_sheen * 0.28;
	vec3 hero_rim = rim_color.rgb * fresnel * rim_strength;
	vec3 flash_glow = flash_color.rgb * (flash_amount * 1.15);

	EMISSION = emission_color.rgb * emission_energy + hero_rim + cloth_fuzz + flash_glow;
}
