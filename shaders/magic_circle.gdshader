shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 精修次世代星轨炼金魔法阵着色器（丝绸金丝浮雕质感，拒绝白茫茫过曝！）：
// 极细高精星盘刻度、双六芒炼金几何、深邃以太纹理与克制中心高光。
uniform vec4 primary_color : source_color = vec4(0.56, 0.24, 0.92, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.24, 0.92, 0.48, 1.0);
uniform float intensity : hint_range(0.0, 3.5) = 1.45;
uniform float fill_progress : hint_range(0.0, 1.0) = 1.0;
uniform float spin_speed : hint_range(-4.0, 4.0) = 0.85;
uniform float pulse_speed : hint_range(0.0, 10.0) = 2.6;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.90;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.3);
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

float poly_ring(float r, float ang, float sides, float radius) {
	float seg = 6.2831853 / sides;
	float a = mod(ang + seg * 0.5, seg) - seg * 0.5;
	float pr = radius / max(0.35, cos(a));
	return smoothstep(0.013, 0.003, abs(r - pr));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float ang = atan(p.y, p.x);
	float t = TIME;
	float ang_outer = ang + t * spin_speed;
	float ang_mid = ang - t * (spin_speed * 1.30);
	float ang_inner = ang + t * (spin_speed * 1.90);

	// 1. 极细精密金丝同心星盘环（清晰锐利，绝不糊成光团）
	float outer_ring = smoothstep(0.016, 0.003, abs(r - 0.96));
	float outer_ring2 = smoothstep(0.010, 0.0025, abs(r - 0.89)) * 0.70;
	float mid_ring = smoothstep(0.013, 0.003, abs(r - 0.66));
	float inner_ring = smoothstep(0.012, 0.003, abs(r - 0.36));

	// 2. 精密 48 等分微米级刻度 + 12 宫星辰节点
	float fine_ticks = smoothstep(0.65, 0.90, sin(ang_outer * 48.0)) * smoothstep(0.022, 0.004, abs(r - 0.925)) * 0.72;
	float rune_band = smoothstep(0.68, 0.92, sin(ang_mid * 12.0)) * smoothstep(0.032, 0.006, abs(r - 0.77)) * 0.70;
	float inner_ticks = smoothstep(0.72, 0.94, cos(ang_inner * 16.0)) * smoothstep(0.024, 0.005, abs(r - 0.48)) * 0.58;

	// 3. 逆向双六芒星 + 外接八边形精密线框
	float hex_a = poly_ring(r, ang_outer, 6.0, 0.56);
	float hex_b = poly_ring(r, ang_mid + 0.523598, 6.0, 0.56);
	float oct_outer = poly_ring(r, ang_outer * 0.5, 8.0, 0.78) * 0.55;

	// 4. 克制的流动以太丝络（保留大量暗部负空间衬托符文线条！）
	float swirl_n = vnoise(vec2(ang * 3.0 + r * 5.0 - t * 1.5, r * 6.0 - t * 1.8));
	float ether_veins = smoothstep(0.58, 0.92, swirl_n) * smoothstep(0.92, 0.24, r) * 0.15;

	float norm_ang = (ang + 3.14159265) / 6.2831853;
	float arc_mask = smoothstep(norm_ang - 0.012, norm_ang + 0.012, fill_progress + 0.012);

	float core_glow = exp(-r * 5.2) * 0.26;
	float line_sum = outer_ring * 1.05 + outer_ring2 + mid_ring * 0.85 + inner_ring * 0.78
		+ fine_ticks + rune_band + inner_ticks + (hex_a + hex_b) * 0.65 + oct_outer;

	float pattern = clamp(line_sum, 0.0, 1.35) * arc_mask;
	float color_mix = 0.5 + 0.5 * sin(ang_outer * 2.0 + r * 4.5 - t * 1.2);
	vec3 col = mix(primary_color.rgb, secondary_color.rgb, color_mix);
	// 仅在极细交点处点亮一丝温暖金白高光，不冲淡饱和度
	col += vec3(0.95, 0.92, 0.86) * clamp((line_sum - 1.15) * 0.28, 0.0, 0.42);

	float pulse = 0.90 + 0.10 * sin(t * pulse_speed);
	float alpha = clamp((pattern * 0.82 + core_glow + ether_veins * arc_mask) * alpha_scale * pulse, 0.0, 0.90);
	if (alpha < 0.008) {
		discard;
	}
	ALBEDO = col * intensity * pulse;
	ALPHA = alpha;
}
