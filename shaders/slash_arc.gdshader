shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 次世代 3D 立体刀气着色器（VFX v4.0）：
// 适配 VfxMeshFactory.get_curved_slash_mesh() 立体扭转弧面（UV.x=弧长 0..1, UV.y=内到外刃 0..1）：
// 屏幕空间空气撕裂折射 + 破风纤维笔触贴图 + 暗黑焦烟衬底 + 黑体白热锋刃 + 深度软融。

uniform sampler2D slash_brush_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec4 slash_color : source_color = vec4(0.24, 0.76, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.35;
uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;
uniform float hdr_intensity : hint_range(0.5, 4.0) = 1.95;
uniform float distortion_strength : hint_range(0.0, 0.08) = 0.026;
uniform float soft_depth : hint_range(0.05, 2.0) = 0.35;

void fragment() {
	float u = UV.x;
	float v = UV.y;

	// High-speed sweep window advancing along 3D curved arc
	float head = clamp(progress * 1.45 + 0.08, 0.06, 1.28);
	float tail = clamp(head - 0.72, 0.0, 1.0);
	float sweep_mask = smoothstep(tail, head - 0.08, u) * (1.0 - smoothstep(head - 0.03, head + 0.04, u));
	if (sweep_mask < 0.005) {
		discard;
	}

	// Sample organic torn wind-brush + scrolling turbulent erosion
	vec4 brush = texture(slash_brush_tex, vec2(u, v));
	vec4 cloud = texture(cloud_tex, vec2(u * 2.1 - progress * 1.6, v * 1.5));
	float erode_thresh = smoothstep(0.45, 1.0, progress) * 0.72;
	float erosion = smoothstep(erode_thresh, erode_thresh + 0.22, cloud.r * 0.55 + pow(brush.r, 0.62) * 0.68);

	float fade_out = 1.0 - smoothstep(0.58, 1.0, progress);
	float smoke_wake = pow(brush.a, 0.72) * (0.62 + 0.48 * cloud.r) * sweep_mask * fade_out;
	float plasma_body = pow(brush.r, 0.65) * erosion * sweep_mask * fade_out * 1.35;
	float razor_edge = pow(brush.g, 0.70) * smoothstep(erode_thresh * 0.5, erode_thresh * 0.5 + 0.16, cloud.g + 0.45) * sweep_mask * fade_out * 1.45;
	float spark_flecks = brush.b * step(0.28, cloud.b) * sweep_mask * fade_out * 1.55;

	// Depth-soft intersection fade (zero harsh clipping against floor or Boss armor)
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vp.xyz /= vp.w;
	float depth_diff = max(0.0, (-vp.z) - (-VERTEX.z));
	float d_fade = clamp(depth_diff / max(soft_depth, 0.001), 0.18, 1.0);

	float total_vis = clamp((smoke_wake * 0.72 + plasma_body * 0.85 + razor_edge * 1.25 + spark_flecks) * d_fade, 0.0, 1.0);
	if (total_vis < 0.012) {
		discard;
	}

	// Screen-space air-rip refraction along leading kinetic shock front
	vec2 ref_dir = vec2(cloud.g - 0.5, cloud.r - 0.5) * 2.0 + NORMAL.xy * 0.65;
	vec2 ref_uv = clamp(SCREEN_UV + ref_dir * distortion_strength * (plasma_body + razor_edge) * d_fade, vec2(0.002), vec2(0.998));
	vec3 refracted_bg = texture(screen_tex, ref_uv).rgb;

	// Dark-fantasy realistic color ramp:
	// Charred obsidian-ash smoke backing -> rich saturated elemental energy -> incandescent blackbody razor tip
	vec3 ash_dark = mix(vec3(0.025, 0.028, 0.042), slash_color.rgb * 0.16, 0.55);
	vec3 elem_mid = slash_color.rgb * hdr_intensity;
	vec3 hot_tip = core_color.rgb * (hdr_intensity * 1.48);

	float energy_heat = clamp(plasma_body * 0.85 + razor_edge * 1.35 + spark_flecks * 0.9, 0.0, 1.0);
	vec3 fx_col = mix(ash_dark, elem_mid, smoothstep(0.08, 0.62, energy_heat));
	fx_col = mix(fx_col, hot_tip, smoothstep(0.55, 0.96, razor_edge + spark_flecks * 0.65));

	// Composite refracted air-rip behind smoke/plasma
	float refract_zone = clamp((plasma_body * 0.45 + smoke_wake * 0.60) * d_fade * alpha_scale, 0.0, 1.0);
	vec3 final_col = mix(refracted_bg, fx_col, clamp(smoke_wake * 0.68 + energy_heat * 0.88, 0.0, 1.0));

	ALBEDO = final_col;
	ALPHA = clamp(max(total_vis, refract_zone) * alpha_scale * 0.94, 0.0, 1.0);
}
