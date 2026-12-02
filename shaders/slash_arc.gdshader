shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// 精修次世代剑气刀光着色器（克制高对比质感，拒绝白片光污染！）：
// 采用 blend_mix 暗影衬底 + 饱和元素主色 + 极细白热锋刃线，呈现大片级锋利暗黑奇幻刀气质感。
uniform vec4 slash_color : source_color = vec4(0.22, 0.78, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(0.95, 0.98, 1.0, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.35;
uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;
uniform float hdr_intensity : hint_range(0.5, 4.0) = 1.75;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0 || r < 0.28) {
		discard;
	}

	float ang = atan(p.y, p.x);
	float a01 = (ang + 3.14159265) / 6.2831853;

	// 锐利扫光头尾推进
	float sweep_head = clamp(progress * 1.48 + 0.06, 0.05, 1.24);
	float sweep_tail = clamp(sweep_head - 0.62, 0.0, 1.0);
	float trail_mask = smoothstep(sweep_tail, sweep_head - 0.06, a01) * (1.0 - smoothstep(sweep_head - 0.025, sweep_head + 0.035, a01));
	float arc_env = smoothstep(0.06, 0.24, a01) * (1.0 - smoothstep(0.76, 0.96, a01));

	// 极坐标精细破风流纹
	float n_main = vnoise(vec2(a01 * 22.0 - progress * 5.5, r * 12.0));
	float n_fine = vnoise(vec2(a01 * 48.0 - progress * 10.0, r * 26.0));
	float streak = n_main * 0.60 + n_fine * 0.40;

	// 收窄为更优雅锋利的新月弧宽
	float taper = sin(clamp((a01 - 0.06) / 0.88, 0.0, 1.0) * 3.14159265);
	float crescent_w = (0.20 + streak * 0.07) * taper;
	float center_r = 0.78 + (n_main - 0.5) * 0.025;
	float dist_r = abs(r - center_r);

	// 暗黑边缘衬底（赋予剑气“实体斩裂感”，不再是糊成一团的荧光）
	float ink_backing = smoothstep(crescent_w * 1.25, crescent_w * 0.35, dist_r) * (0.55 + streak * 0.45);
	// 元素饱和主体带
	float elem_band = smoothstep(crescent_w * 0.85, crescent_w * 0.14, dist_r) * (0.55 + streak * 0.65);
	// 极细白热刀锋线
	float razor_edge = smoothstep(crescent_w * 0.18, 0.004, abs(r - (center_r + crescent_w * 0.32)));
	// 精细飞溅火花点
	float fine_flecks = smoothstep(0.84, 0.97, n_fine) * smoothstep(crescent_w * 1.45, 0.06, dist_r) * 0.9;

	float fade_out = 1.0 - smoothstep(0.55, 1.0, progress);
	float shape_alpha = clamp((ink_backing * 0.62 + elem_band * 0.78 + razor_edge * 1.15 + fine_flecks) * arc_env * max(trail_mask, 0.08) * fade_out, 0.0, 1.0);

	if (shape_alpha < 0.015) {
		discard;
	}

	// 暗影蓝黑底色 -> 高饱和元素中段 -> 极细白热锋刃
	vec3 dark_edge = slash_color.rgb * 0.18;
	vec3 body_col = mix(dark_edge, slash_color.rgb * hdr_intensity, clamp(elem_band, 0.0, 1.0));
	vec3 final_col = mix(body_col, core_color.rgb * (hdr_intensity * 1.35), clamp(razor_edge * 0.90 + fine_flecks * 0.55, 0.0, 1.0));

	ALBEDO = final_col;
	ALPHA = clamp(shape_alpha * alpha_scale * 0.92, 0.0, 1.0);
}
