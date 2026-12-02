shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// 精修次世代地面攻击预警环着色器：
// 克制、通透、高可读性（暗底衬托 + 锐利细线 + 同步前摇充能波），彻底告别刺眼光污染与简陋红方块！
uniform vec4 danger_color : source_color = vec4(0.95, 0.22, 0.14, 1.0);
uniform vec4 accent_color : source_color = vec4(1.0, 0.78, 0.36, 1.0);
uniform float fill_progress : hint_range(0.0, 1.0) = 0.5;
uniform float intensity : hint_range(0.0, 3.0) = 1.35;
uniform float spin_speed : hint_range(-5.0, 5.0) = 1.25;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.90;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float ang = atan(p.y, p.x);
	float t = TIME;
	float prog = clamp(fill_progress, 0.0, 1.0);

	// 1. 精细锐利的外圈警戒边界（极细双线，避免粗大发糊）
	float outer_rim = smoothstep(0.022, 0.004, abs(r - 0.96));
	float sub_rim = smoothstep(0.012, 0.003, abs(r - 0.90)) * 0.55;

	// 2. 精密 24 等分旋转警戒刻度 + 4 方向内指准星
	float rot_ang = ang + t * spin_speed;
	float ticks = smoothstep(0.70, 0.92, sin(rot_ang * 24.0)) * smoothstep(0.028, 0.006, abs(r - 0.93)) * 0.72;
	float cross_arrows = smoothstep(0.95, 0.995, cos((ang - t * spin_speed * 0.45) * 4.0)) * smoothstep(0.10, 0.015, abs(r - 0.83)) * 0.78;

	// 3. 同步前摇的由内向外充能波（通透而不遮挡地面纹理）
	float fill_radius = mix(0.08, 0.95, prog);
	float inner_fill = smoothstep(fill_radius + 0.015, fill_radius - 0.025, r);
	float wave_front = smoothstep(0.032, 0.004, abs(r - fill_radius)) * 1.15;

	// 细腻径向涟漪与低饱和暗色预警底面（保持地面石砖纹理可见）
	float subtle_ripple = (0.5 + 0.5 * sin(r * 24.0 - t * 8.0)) * 0.06;
	float base_zone = smoothstep(0.96, 0.78, r) * 0.14;
	float fill_zone = inner_fill * (0.12 + prog * 0.16 + subtle_ripple);

	// 临爆前（prog > 0.80）克制高热脉冲
	float imminent = smoothstep(0.80, 1.0, prog);
	float urgent_pulse = 1.0 + imminent * (0.28 + 0.25 * sin(t * 24.0));

	float line_energy = (outer_rim * 1.15 + sub_rim + ticks + cross_arrows + wave_front) * urgent_pulse;
	float alpha = clamp((base_zone + fill_zone + line_energy * 0.85) * alpha_scale, 0.0, 0.88);
	if (alpha < 0.01) {
		discard;
	}

	// 暗红深底 + 饱和危险色填充 + 亮金白锋锐线条
	float line_ratio = clamp(line_energy * 0.85, 0.0, 1.0);
	vec3 dark_floor_tint = danger_color.rgb * 0.42;
	vec3 line_col = mix(danger_color.rgb, accent_color.rgb, clamp(wave_front * 0.65 + imminent * 0.55 + cross_arrows * 0.35, 0.0, 1.0)) * intensity;
	vec3 col = mix(dark_floor_tint, line_col, line_ratio);

	ALBEDO = col;
	ALPHA = alpha;
}
