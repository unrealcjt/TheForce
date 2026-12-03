shader_type canvas_item;
// 2026 电影级大招全屏冲击后处理着色器（Ultimate Screen FX）：
// 1. 以 3D 施法投影点为中心的 8 采样径向变焦动态模糊（Radial Zoom Blur）；
// 2. 扫过全屏的红/青色散空气冲击波环（Chromatic Shock Ring）；
// 3. 暗黑奇幻高对比度冲击帧（Dark-Fantasy Impact Punch，绝不刺眼闪白！）；
// 4. 影院级上下丝滑遮幅黑边 + 暗金发丝微光镶边。

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform vec2 epicenter_uv = vec2(0.5, 0.48);
uniform vec4 tint_color : source_color = vec4(0.56, 0.24, 0.96, 1.0);
uniform float radial_blur_strength : hint_range(0.0, 0.08) = 0.0;
uniform float shock_radius : hint_range(0.0, 1.8) = 0.0;
uniform float shock_strength : hint_range(0.0, 0.06) = 0.0;
uniform float impact_punch : hint_range(0.0, 1.0) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.0;
uniform float letterbox_amount : hint_range(0.0, 0.12) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 to_center = uv - epicenter_uv;
	// Aspect-corrected radial distance (~16:9)
	vec2 aspect_vec = vec2(to_center.x * 1.777, to_center.y);
	float dist = length(aspect_vec);
	vec2 dir = dist > 0.0005 ? normalize(to_center) : vec2(0.0);

	// 1. Expanding chromatic aberration shockwave ring
	float ring_band = exp(-pow((dist - shock_radius) * 11.5, 2.0)) * smoothstep(0.0, 0.08, shock_radius);
	vec2 shock_off = dir * (ring_band * shock_strength);

	vec3 col;
	if (radial_blur_strength > 0.0005 || (ring_band * shock_strength) > 0.0004) {
		// 8-tap radial zoom blur weighted toward outer edges for crisp center readability
		vec3 acc = vec3(0.0);
		float edge_w = smoothstep(0.06, 0.65, dist);
		vec2 blur_step = dir * (radial_blur_strength * edge_w);
		for (int i = 0; i < 8; i++) {
			float fi = float(i) / 7.0;
			vec2 suv = clamp(uv - blur_step * fi + shock_off, vec2(0.001), vec2(0.999));
			acc += texture(screen_tex, suv).rgb;
		}
		col = acc * 0.125;
		// Chromatic split along shockwave crest & impact punch
		float ca = ring_band * shock_strength * 0.85 + impact_punch * 0.008 * edge_w;
		if (ca > 0.0003) {
			float r_ch = texture(screen_tex, clamp(uv + dir * ca + shock_off, vec2(0.001), vec2(0.999))).r;
			float b_ch = texture(screen_tex, clamp(uv - dir * ca + shock_off, vec2(0.001), vec2(0.999))).b;
			col = vec3(mix(col.r, r_ch, 0.72), col.g, mix(col.b, b_ch, 0.72));
		}
	} else {
		col = texture(screen_tex, uv).rgb;
	}

	// 2. Dark-fantasy Impact Frame contrast punch (deep shadows + crisp highlights + elemental edge shimmer, NO white flash!)
	if (impact_punch > 0.001) {
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 desat = mix(col, vec3(luma), impact_punch * 0.42);
		vec3 contrasted = clamp((desat - 0.34) * (1.0 + impact_punch * 0.68) + 0.34, vec3(0.0), vec3(1.8));
		float rim_flash = smoothstep(0.32, 0.85, luma) * impact_punch * 0.32;
		col = mix(col, contrasted, impact_punch * 0.88) + tint_color.rgb * rim_flash;
	}

	// 3. Dramatic elemental edge vignette focusing the eye onto the ultimate
	if (vignette_strength > 0.001) {
		float vig = smoothstep(0.38, 1.18, length((uv - vec2(0.5)) * vec2(1.45, 1.15)));
		col *= mix(1.0, 0.42, vig * vignette_strength);
		col += tint_color.rgb * (vig * vignette_strength * 0.10);
	}

	// 4. Sleek cinematic widescreen letterbox bars with subtle antique-gold hairline border
	if (letterbox_amount > 0.001) {
		float edge_y = min(uv.y, 1.0 - uv.y);
		float bar_mask = 1.0 - smoothstep(letterbox_amount - 0.003, letterbox_amount + 0.002, edge_y);
		float gold_line = exp(-pow((edge_y - letterbox_amount) * 420.0, 2.0)) * smoothstep(0.0, 0.015, letterbox_amount);
		col = mix(col, vec3(0.012, 0.012, 0.018), bar_mask * 0.96);
		col += mix(vec3(0.85, 0.70, 0.36), tint_color.rgb, 0.35) * gold_line * 0.65;
	}

	COLOR = vec4(col, 1.0);
}
