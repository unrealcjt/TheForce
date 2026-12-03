shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 次世代焦土灼刻炼金法阵着色器（VFX v4.0）：
// 采用 blend_mix 暗炭灼烧地痕衬底 + 焦散熔岩脉络 + 精工暗金/元素蚀刻星盘，
// 与暗黑写实 PBR 地面浑然一体，不再是漂浮的半透明卡通荧光贴纸！

uniform sampler2D voronoi_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 primary_color : source_color = vec4(0.56, 0.24, 0.92, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.92, 0.74, 0.36, 1.0);
uniform float intensity : hint_range(0.0, 3.5) = 1.55;
uniform float fill_progress : hint_range(0.0, 1.0) = 1.0;
uniform float spin_speed : hint_range(-4.0, 4.0) = 0.75;
uniform float pulse_speed : hint_range(0.0, 10.0) = 2.4;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.92;

float poly_ring(float r, float ang, float sides, float radius) {
	float seg = 6.2831853 / sides;
	float a = mod(ang + seg * 0.5, seg) - seg * 0.5;
	float pr = radius / max(0.35, cos(a));
	return smoothstep(0.011, 0.0025, abs(r - pr));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float ang = atan(p.y, p.x);
	float t = TIME;
	float ang_outer = ang + t * spin_speed * 0.65;
	float ang_mid = ang - t * (spin_speed * 0.95);
	float ang_inner = ang + t * (spin_speed * 1.45);

	// 1. Hairline forged-gold engraved astrolabe rings
	float outer_ring = smoothstep(0.013, 0.0025, abs(r - 0.96));
	float outer_ring2 = smoothstep(0.008, 0.002, abs(r - 0.90)) * 0.72;
	float mid_ring = smoothstep(0.010, 0.0025, abs(r - 0.65));
	float inner_ring = smoothstep(0.009, 0.002, abs(r - 0.34));

	// 2. Micro-precision 48 astrolabe ticks + 12 zodiac markers
	float fine_ticks = smoothstep(0.70, 0.93, sin(ang_outer * 48.0)) * smoothstep(0.020, 0.003, abs(r - 0.93)) * 0.75;
	float rune_band = smoothstep(0.74, 0.95, sin(ang_mid * 12.0)) * smoothstep(0.028, 0.005, abs(r - 0.77)) * 0.72;
	float inner_ticks = smoothstep(0.76, 0.96, cos(ang_inner * 16.0)) * smoothstep(0.020, 0.004, abs(r - 0.46)) * 0.60;

	// 3. Counter-rotating hexagram & outer octagon engraving
	float hex_a = poly_ring(r, ang_outer, 6.0, 0.56);
	float hex_b = poly_ring(r, ang_mid + 0.523598, 6.0, 0.56);
	float oct_outer = poly_ring(r, ang_outer * 0.5, 8.0, 0.79) * 0.52;

	// 4. Real scorched-ground fissure caustics & dark charred vignette grounding circle into stone!
	vec4 vor = texture(voronoi_tex, UV * 2.2 + vec2(t * 0.02, -t * 0.015));
	vec4 cld = texture(cloud_tex, UV * 1.8 - vec2(t * 0.04, t * 0.03));
	float scorch_base = smoothstep(0.99, 0.42, r) * (0.28 + 0.34 * cld.r);
	float molten_fissures = vor.g * smoothstep(0.94, 0.16, r) * (0.35 + 0.65 * cld.g) * 0.55;

	float norm_ang = (ang + 3.14159265) / 6.2831853;
	float arc_mask = smoothstep(norm_ang - 0.012, norm_ang + 0.012, fill_progress + 0.012);

	float line_sum = outer_ring * 1.1 + outer_ring2 + mid_ring * 0.85 + inner_ring * 0.78
		+ fine_ticks + rune_band + inner_ticks + (hex_a + hex_b) * 0.62 + oct_outer;
	float sigil = clamp(line_sum, 0.0, 1.35) * arc_mask;
	float glow_energy = clamp(sigil * 0.92 + molten_fissures * arc_mask, 0.0, 1.25);

	float pulse = 0.92 + 0.08 * sin(t * pulse_speed);
	float alpha = clamp((scorch_base * 0.62 * arc_mask + glow_energy * 0.88) * alpha_scale * pulse, 0.0, 0.94);
	if (alpha < 0.01) {
		discard;
	}

	// Grounded dark charred stone base -> molten elemental fissures -> antique forged gold/elemental sigil lines
	vec3 charred_stone = vec3(0.018, 0.018, 0.024);
	float cmix = 0.5 + 0.5 * sin(ang_outer * 2.0 + r * 4.5 - t * 1.1);
	vec3 elem_col = mix(primary_color.rgb, secondary_color.rgb, cmix);
	vec3 gilded_line = mix(elem_col, vec3(1.0, 0.92, 0.74), clamp((line_sum - 0.85) * 0.45, 0.0, 0.52));

	vec3 col = mix(charred_stone, elem_col * (intensity * 0.85), smoothstep(0.05, 0.55, molten_fissures * arc_mask));
	col = mix(col, gilded_line * intensity * pulse, smoothstep(0.08, 0.72, sigil));

	ALBEDO = col;
	ALPHA = alpha;
}
