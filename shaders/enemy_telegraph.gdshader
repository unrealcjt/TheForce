shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 暗黑写实地面攻击预警着色器（VFX v4.0）：
// 暗炭裂地焦纹底面 + 精工金属计时细环 + 清晰的同步前摇充能前锋（高战术可读性，融入 PBR 暗黑地面）。

uniform sampler2D voronoi_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 danger_color : source_color = vec4(0.92, 0.20, 0.12, 1.0);
uniform vec4 accent_color : source_color = vec4(1.0, 0.78, 0.38, 1.0);
uniform float fill_progress : hint_range(0.0, 1.0) = 0.5;
uniform float intensity : hint_range(0.0, 3.0) = 1.45;
uniform float spin_speed : hint_range(-5.0, 5.0) = 1.05;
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
	vec4 vor = texture(voronoi_tex, UV * 2.1);

	// 1. Razor-sharp dark-gold & crimson outer boundary
	float outer_rim = smoothstep(0.017, 0.003, abs(r - 0.965));
	float sub_rim = smoothstep(0.009, 0.0025, abs(r - 0.915)) * 0.52;

	// 2. Subtle precision ticks & cardinal sighting lines
	float rot_ang = ang + t * spin_speed;
	float ticks = smoothstep(0.76, 0.95, sin(rot_ang * 24.0)) * smoothstep(0.022, 0.004, abs(r - 0.94)) * 0.68;
	float cross_ticks = smoothstep(0.97, 0.996, cos((ang - t * spin_speed * 0.35) * 4.0)) * smoothstep(0.08, 0.012, abs(r - 0.85)) * 0.72;

	// 3. Synchronized molten fissure wave expanding from center
	float fill_radius = mix(0.08, 0.96, prog);
	float inner_fill = smoothstep(fill_radius + 0.015, fill_radius - 0.025, r);
	float wave_front = smoothstep(0.026, 0.003, abs(r - fill_radius)) * 1.18;
	float molten_cracks = vor.g * inner_fill * (0.28 + prog * 0.55);

	float dark_zone = smoothstep(0.97, 0.75, r) * (0.16 + inner_fill * 0.14);
	float imminent = smoothstep(0.80, 1.0, prog);
	float urgent_pulse = 1.0 + imminent * (0.26 + 0.22 * sin(t * 24.0));

	float line_energy = (outer_rim * 1.12 + sub_rim + ticks + cross_ticks + wave_front + molten_cracks * 0.68) * urgent_pulse;
	float alpha = clamp((dark_zone + line_energy * 0.82) * alpha_scale, 0.0, 0.90);
	if (alpha < 0.01) {
		discard;
	}

	vec3 dark_scorch = mix(vec3(0.025, 0.012, 0.014), danger_color.rgb * 0.28, 0.45);
	vec3 hot_line = mix(danger_color.rgb, accent_color.rgb, clamp(wave_front * 0.68 + imminent * 0.52 + cross_ticks * 0.40, 0.0, 1.0)) * intensity;
	ALBEDO = mix(dark_scorch, hot_line, clamp(line_energy * 0.82, 0.0, 1.0));
	ALPHA = alpha;
}
