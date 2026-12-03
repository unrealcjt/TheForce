shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 次世代体积湍流羽柱 / 暗烟等离子 / 衰败瘴气着色器（VFX v4.0）：
// 3D 顶点噪声实时翻涌形变（彻底打破几何柱/球轮廓）+ 深度软混合（零地面硬切线）+ 暗烟焦灰包覆高热芯。

uniform sampler2D cloud_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D voronoi_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec4 primary_color : source_color = vec4(0.56, 0.24, 0.96, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.98, 0.82, 0.55, 1.0);
uniform vec4 smoke_color : source_color = vec4(0.04, 0.04, 0.06, 1.0);
uniform float intensity : hint_range(0.0, 4.0) = 1.65;
uniform float scroll_speed : hint_range(-8.0, 8.0) = 2.0;
uniform float twist_amount : hint_range(-8.0, 8.0) = 2.2;
uniform float noise_scale : hint_range(0.5, 10.0) = 2.4;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.2;
uniform float edge_fade_v : hint_range(0.0, 0.5) = 0.22;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.68;
uniform float displacement_amp : hint_range(0.0, 0.65) = 0.18;
uniform float smoke_ratio : hint_range(0.0, 1.0) = 0.58;
uniform float soft_depth : hint_range(0.05, 2.5) = 0.65;

void vertex() {
	if (displacement_amp > 0.001) {
		float t = TIME * scroll_speed * 0.42;
		vec2 duv = vec2(UV.x * noise_scale * 0.85 + UV.y * twist_amount * 0.25, UV.y * noise_scale * 0.75 - t);
		float disp = textureLod(cloud_tex, duv, 0.0).r - 0.5;
		float edge_env = 1.0;
		if (edge_fade_v > 0.01) {
			edge_env = smoothstep(0.0, edge_fade_v, UV.y) * smoothstep(1.0, 1.0 - edge_fade_v * 0.6, UV.y);
		}
		VERTEX += NORMAL * (disp * displacement_amp * edge_env);
	}
}

void fragment() {
	float t = TIME * scroll_speed * 0.36;
	vec2 uv_a = vec2(UV.x * noise_scale + UV.y * twist_amount * 0.35, UV.y * noise_scale * 0.65 - t);
	vec2 uv_b = vec2(UV.x * noise_scale * 1.35 - UV.y * twist_amount * 0.25, UV.y * noise_scale * 0.85 - t * 1.4);

	vec4 c1 = texture(cloud_tex, uv_a);
	vec4 c2 = texture(cloud_tex, uv_b);
	vec4 vor = texture(voronoi_tex, uv_a * 1.15);

	// Billowy dark smoke volume + sharp ridged high-temperature energy veins
	float billow = smoothstep(0.24, 0.86, c1.r * 0.58 + c2.r * 0.42);
	float hot_veins = smoothstep(0.42, 0.92, c1.g * 0.52 + vor.r * 0.48) * (0.55 + 0.45 * c2.g);

	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Soft silhouette falloff so mesh sides NEVER show hard geometric tube edges!
	float edge_soft = smoothstep(0.04, 0.42, ndv);
	float fresnel = pow(1.0 - ndv, fresnel_power) * edge_soft;

	float v_fade = 1.0;
	if (edge_fade_v > 0.001) {
		v_fade = smoothstep(0.0, edge_fade_v, UV.y) * smoothstep(1.0, 1.0 - edge_fade_v, UV.y);
	}

	// Depth-soft intersection fade with arena stone & characters
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vp.xyz /= vp.w;
	float depth_diff = max(0.0, (-vp.z) - (-VERTEX.z));
	float d_fade = clamp(depth_diff / max(soft_depth, 0.001), 0.0, 1.0);

	float body_mask = (billow * smoke_ratio + hot_veins * 0.92 + fresnel * 0.35) * v_fade * edge_soft * d_fade;
	if (body_mask < 0.015) {
		discard;
	}

	// Dark-fantasy blackbody ramp: dark obsidian smoke -> saturated element -> white-gold incandescent vein core
	float heat = clamp(hot_veins * 1.15 + fresnel * 0.45 - billow * smoke_ratio * 0.32, 0.0, 1.0);
	vec3 dark_veil = mix(smoke_color.rgb, primary_color.rgb * 0.22, 0.42);
	vec3 mid_plasma = primary_color.rgb * intensity;
	vec3 hot_core = secondary_color.rgb * (intensity * 1.45);

	vec3 col = mix(dark_veil, mid_plasma, smoothstep(0.14, 0.62, heat));
	col = mix(col, hot_core, smoothstep(0.58, 0.96, heat));

	ALBEDO = col;
	ALPHA = clamp(body_mask * alpha_scale, 0.0, 0.88);
}
